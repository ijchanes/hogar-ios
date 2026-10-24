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

    var encendida: Bool { !Activity<ConsumoAtributos>.activities.isEmpty }
    var permitida: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Al abrir la app: retoma la observación de tokens de la actividad viva y del push-to-start.
    func arrancar() {
        Activity<ConsumoAtributos>.activities.forEach(observar)
        // las que enciende hogar-push por push-to-start (al renovarla a las 8 h): iOS despierta la app y llegan aquí
        Task { for await a in Activity<ConsumoAtributos>.activityUpdates { observar(a) } }
        Activity<WallboxAtributos>.activities.forEach(observarWallbox)
        Task { for await a in Activity<WallboxAtributos>.activityUpdates { observarWallbox(a) } }
        if #available(iOS 17.2, *), !inicioObservado {
            inicioObservado = true
            Task { for await t in Activity<ConsumoAtributos>.pushToStartTokenUpdates { await registrar("inicio", t) } }
            Task { for await t in Activity<WallboxAtributos>.pushToStartTokenUpdates { await registrar("inicio_wb", t) } }
        }
        Task { await reportarPreferencia(wallboxAuto) }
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

    private func registrar(_ tipo: String, _ token: Data) async {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        guard Lector.compartidos.string(forKey: "apns.\(tipo)") != hex
              || Lector.compartidos.double(forKey: "apns.\(tipo).t") < Date().timeIntervalSince1970 - 86_400 else { return }
        if await Lector.script("hogar_app_push_token", datos: ["tipo": tipo, "token": hex, "dispositivo": dispositivo],
                               sitio: .terralta) {
            Lector.compartidos.set(hex, forKey: "apns.\(tipo)")
            Lector.compartidos.set(Date().timeIntervalSince1970, forKey: "apns.\(tipo).t")
        }
    }
}
