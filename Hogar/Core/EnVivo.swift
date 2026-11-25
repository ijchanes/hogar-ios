import ActivityKit
import UIKit
import WidgetKit

/// Enciende y apaga la Live Activity «Consumo en vivo» (2026-10-23) y reporta sus tokens de push a HA Terralta con el
/// script `hogar_app_push_token`, que reemite el evento `hogar_push_token` ({tipo: actividad|inicio, token, dispositivo}), que escucha el servicio hogar-push.
/// Mientras la app está abierta la actualiza ella misma; cerrada, solo por push.
/// Desde 2026-10-24 también «Wallbox cargando» (`WallboxAtributos`): tokens `actividad_wb` / `inicio_wb` y la preferencia
/// `wb_si` / `wb_no` (hogar-push solo la enciende en los teléfonos que dijeron que sí).
@MainActor
final class EnVivo {
    static let shared = EnVivo()
    private var observando = Set<String>()
    private var inicioObservado = false

    /// Ajustes → «Wallbox al cargar» (por omisión, sí). Se guarda en el grupo compartido.
    var wallboxAuto: Bool {
        get { Lector.compartidos.object(forKey: "wallbox.auto") as? Bool ?? true }
        set {
            Lector.compartidos.set(newValue, forKey: "wallbox.auto")
            Task {
                await reportarPreferencia(newValue)
                if newValue { await encenderWallboxSiCarga() } else { await apagarWallbox() }
            }
        }
    }
    var wallboxEncendida: Bool { !Activity<WallboxAtributos>.activities.isEmpty }

    /// Ajustes → «Alerta de nivel del auto» (por omisión, sí): Live Activity «Nivel bajo» (bencina del Edge, batería del Q6).
    var nivelAuto: Bool {
        get { Lector.compartidos.object(forKey: "nivel.auto") as? Bool ?? true }
        set {
            Lector.compartidos.set(newValue, forKey: "nivel.auto")
            Task { await reportarPreferenciaNivel(newValue); if !newValue { await apagarNivel() } }
        }
    }

    var encendida: Bool { !Activity<ConsumoAtributos>.activities.isEmpty }
    var permitida: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Al abrir la app: retoma la observación de tokens de la actividad viva y del push-to-start.
    func arrancar() {
        Activity<ConsumoAtributos>.activities.forEach(observar)
        // las que enciende hogar-push por push-to-start (al renovarla a las 8 h): iOS despierta la app y llegan aquí
        Task { for await a in Activity<ConsumoAtributos>.activityUpdates { observar(a) } }
        Activity<WallboxAtributos>.activities.forEach(observarWallbox)
        Task { for await a in Activity<WallboxAtributos>.activityUpdates { observarWallbox(a) } }
        Activity<NivelAutoAtributos>.activities.forEach(observarNivel)
        Task { for await a in Activity<NivelAutoAtributos>.activityUpdates { observarNivel(a) } }
        if #available(iOS 17.2, *), !inicioObservado {
            inicioObservado = true
            Task { for await t in Activity<ConsumoAtributos>.pushToStartTokenUpdates { await registrar("inicio", t) } }
            Task { for await t in Activity<WallboxAtributos>.pushToStartTokenUpdates { await registrar("inicio_wb", t) } }
            Task { for await t in Activity<NivelAutoAtributos>.pushToStartTokenUpdates { await registrar("inicio_nivel", t) } }
        }
        Task { await reportarPreferencia(wallboxAuto); await reportarPreferenciaNivel(nivelAuto) }
    }

    func encender() async throws {
        let l = await Lector.leerTodo()
        let a = try Activity.request(attributes: ConsumoAtributos(), content: contenido(l), pushType: .token)
        observar(a)
    }

    func apagar() async {
        for a in Activity<ConsumoAtributos>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        await Lector.script("hogar_app_push_token", datos: ["tipo": "apagada", "dispositivo": dispositivo], sitio: .terralta)
    }

    /// Al volver a la app: lectura fresca para la actividad y los widgets.
    func actualizar() async {
        WidgetCenter.shared.reloadAllTimelines()
        await encenderWallboxSiCarga()
        guard let a = Activity<ConsumoAtributos>.activities.first else { return }
        let l = await Lector.leerTodo()
        guard !l.isEmpty else { return }
        Lector.guardarUltima(l)
        await a.update(contenido(l))
    }

    // MARK: Wallbox cargando

    /// Con la app abierta y el auto cargando, la enciende ella misma (sin esperar el push-to-start de hogar-push);
    /// si ya está, la pone al día.
    func encenderWallboxSiCarga() async {
        let s = Sitio.terralta   // el único con Wallbox
        guard wallboxAuto, permitida, let l = await Lector.leerWallbox(s) else { return }
        let contenido = ActivityContent(state: l, staleDate: Date().addingTimeInterval(10 * 60))
        if let a = Activity<WallboxAtributos>.activities.first {
            if a.content.state.estado != "Terminada" { await a.update(contenido) }
            return
        }
        guard (l.w ?? 0) >= 200 else { return }
        let inicio = Date().addingTimeInterval(-60).timeIntervalSince1970   // hogar-push la arma tras 60 s sobre el umbral
        if let a = try? Activity.request(attributes: WallboxAtributos(inicio: inicio, sitio: s.nombre), content: contenido,
                                         pushType: .token) {
            observarWallbox(a)
        }
    }

    func apagarWallbox() async {
        for a in Activity<WallboxAtributos>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    }

    private func observarWallbox(_ a: Activity<WallboxAtributos>) {
        guard observando.insert(a.id).inserted else { return }
        Task { for await t in a.pushTokenUpdates { await registrar("actividad_wb", t) } }
    }

    // MARK: Nivel bajo (2026-11-13)

    /// Con la app abierta: enciende la alerta de los autos bajo su umbral (si no está descartada) y quita la de los que ya
    /// subieron del `rearmar`. Cerrada, la enciende y actualiza hogar-push por push-to-start.
    func sincronizarNivel(_ autos: [(a: Manifiesto.Auto, nivel: Double?, km: Double?, descartada: Bool)]) async {
        guard nivelAuto, permitida else { return }
        for (a, nivel, km, descartada) in autos {
            guard let id = a.id, let al = a.alerta, let n = nivel, let x = al.porKm ? km : nivel else { continue }
            let porKm = al.porKm
            let viva = Activity<NivelAutoAtributos>.activities.first { $0.attributes.auto == id }
            if x >= al.umbralRearmar { if let v = viva { await v.end(nil, dismissalPolicy: .immediate) }; continue }
            guard x < al.umbralBajo, !descartada else { continue }
            let c = ActivityContent(state: NivelAutoAtributos.ContentState(nivel: n, km: km, t: Date().timeIntervalSince1970),
                                    staleDate: Date().addingTimeInterval(8 * 3600))
            if let v = viva { await v.update(c); continue }
            // el widget compara `umbral` con el %: por autonomía va el % con que entró en reserva
            let atr = NivelAutoAtributos(auto: id, nombre: a.nombre, gasolina: a.tipo == "gasolina", titulo: al.titulo,
                                         umbral: porKm ? n : al.bajo, inicio: Date().timeIntervalSince1970)
            if let nueva = try? Activity.request(attributes: atr, content: c, pushType: .token) { observarNivel(nueva) }
        }
    }

    /// «Descartar» en la app: se quita de la pantalla de bloqueo y hogar-push no la vuelve a encender hasta que el nivel suba
    func descartarNivel(_ id: String) async {
        for a in Activity<NivelAutoAtributos>.activities where a.attributes.auto == id { await a.end(nil, dismissalPolicy: .immediate) }
        _ = await Lector.script("hogar_app_push_token", datos: ["tipo": "nivel_descartado", "auto": id, "dispositivo": dispositivo], sitio: .terralta)
    }

    func apagarNivel() async {
        for a in Activity<NivelAutoAtributos>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    }

    /// El token de cada actividad (una por auto); si la actividad termina sin que la app la haya cerrado (la quitaron de la
    /// pantalla de bloqueo), se avisa a hogar-push para que no la vuelva a encender
    private func observarNivel(_ a: Activity<NivelAutoAtributos>) {
        guard observando.insert(a.id).inserted else { return }
        let id = a.attributes.auto
        Task { for await t in a.pushTokenUpdates { await registrar("actividad_nivel", t, auto: id) } }
        Task {
            for await e in a.activityStateUpdates where e == .dismissed {
                _ = await Lector.script("hogar_app_push_token", datos: ["tipo": "nivel_descartado", "auto": id, "dispositivo": dispositivo], sitio: .terralta)
            }
        }
    }

    private func reportarPreferenciaNivel(_ si: Bool) async {
        let tipo = si ? "nivel_si" : "nivel_no"
        guard Lector.compartidos.string(forKey: "apns.nivel.pref") != tipo
              || Lector.compartidos.double(forKey: "apns.nivel.pref.t") < Date().timeIntervalSince1970 - 86_400 else { return }
        if await Lector.script("hogar_app_push_token", datos: ["tipo": tipo, "dispositivo": dispositivo], sitio: .terralta) {
            Lector.compartidos.set(tipo, forKey: "apns.nivel.pref")
            Lector.compartidos.set(Date().timeIntervalSince1970, forKey: "apns.nivel.pref.t")
        }
    }

    private func reportarPreferencia(_ si: Bool) async {
        let tipo = si ? "wb_si" : "wb_no"
        guard Lector.compartidos.string(forKey: "apns.wb.pref") != tipo
              || Lector.compartidos.double(forKey: "apns.wb.pref.t") < Date().timeIntervalSince1970 - 86_400 else { return }
        if await Lector.script("hogar_app_push_token", datos: ["tipo": tipo, "dispositivo": dispositivo], sitio: .terralta) {
            Lector.compartidos.set(tipo, forKey: "apns.wb.pref")
            Lector.compartidos.set(Date().timeIntervalSince1970, forKey: "apns.wb.pref.t")
        }
    }

    private func contenido(_ l: [LecturaSitio]) -> ActivityContent<ConsumoAtributos.ContentState> {
        ActivityContent(state: .init(sitios: l, t: Date().timeIntervalSince1970),
                        staleDate: Date().addingTimeInterval(10 * 60))
    }

    private func observar(_ a: Activity<ConsumoAtributos>) {
        guard observando.insert(a.id).inserted else { return }
        Task { for await t in a.pushTokenUpdates { await registrar("actividad", t) } }
    }

    private var dispositivo: String { UIDevice.current.identifierForVendor?.uuidString ?? "desconocido" }

    private func registrar(_ tipo: String, _ token: Data, auto: String? = nil) async {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        let clave = auto.map { "\(tipo).\($0)" } ?? tipo
        guard Lector.compartidos.string(forKey: "apns.\(clave)") != hex
              || Lector.compartidos.double(forKey: "apns.\(clave).t") < Date().timeIntervalSince1970 - 86_400 else { return }
        var datos: [String: Any] = ["tipo": tipo, "token": hex, "dispositivo": dispositivo]
        if let auto { datos["auto"] = auto }
        if await Lector.script("hogar_app_push_token", datos: datos, sitio: .terralta) {
            Lector.compartidos.set(hex, forKey: "apns.\(clave)")
            Lector.compartidos.set(Date().timeIntervalSince1970, forKey: "apns.\(clave).t")
        }
    }
}
