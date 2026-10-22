import Foundation
import Observation

/// Estado de la app: sitio elegido, conexión, manifiesto y estados de las entidades (en vivo).
@MainActor @Observable
final class Casa {
    enum Fase: Equatable { case iniciando, sinSesion, conectando, conectada, error(String) }

    private(set) var sitio: Sitio
    private(set) var fase: Fase = .iniciando
    private(set) var manifiesto: Manifiesto?
    private(set) var estados: [String: Entidad] = [:]
    private(set) var plantillas: [String: String] = [:]
    private(set) var remoto = false              // conectado por Cloudflare (fuera de casa)

    @ObservationIgnored private var conexion: Conexion?
    @ObservationIgnored private var sesion: URLSession
    @ObservationIgnored private var delegado: DelegadoTLS
    @ObservationIgnored private var base: URL
    @ObservationIgnored private var tokens: Auth.Tokens?
    @ObservationIgnored private var subsPlantilla: [String: Int] = [:]
    @ObservationIgnored private var reintento: Task<Void, Never>?
    @ObservationIgnored private var intentos = 0
    @ObservationIgnored private var extras = Set<String>()

    init() {
        let s = Sitio.porId(UserDefaults.standard.string(forKey: "sitio"))
        sitio = s
        base = s.local
        (sesion, delegado) = Red.sesion(identidad: Llavero.identidadGuardada())
    }

    private var cuentaToken: String { "refresh.\(sitio.id)" }
    var tieneSesion: Bool { Llavero.texto(cuentaToken) != nil }

    // MARK: ciclo de vida

    func arrancar() async {
        #if DEBUG
        // pruebas en el simulador (mac.sh simulador): token de larga duración por entorno, sin login
        if let t = ProcessInfo.processInfo.environment["HOGAR_LLAT"], !t.isEmpty {
            tokens = Auth.Tokens(access: t, refresh: "", vence: .distantFuture)
            await conectar()
            return
        }
        #endif
        guard tieneSesion else { fase = .sinSesion; return }
        await conectar()
    }

    func cambiarSitio(_ s: Sitio) async {
        guard s != sitio else { return }
        desconectar()
        sitio = s
        UserDefaults.standard.set(s.id, forKey: "sitio")
        manifiesto = nil
        estados = [:]
        plantillas = [:]
        extras = []
        await arrancar()
    }

    func iniciarSesion(usuario: String, clave: String) async throws {
        fase = .conectando
        base = await elegirBase()
        do {
            let t = try await Auth.login(base: base, usuario: usuario, clave: clave, sesion: sesion)
            Llavero.guardar(texto: t.refresh, cuenta: cuentaToken)
            tokens = t
        } catch {
            fase = .sinSesion
            throw error
        }
        await conectar()
    }

    func cerrarSesion() {
        desconectar()
        Llavero.borrar(cuentaToken)
        tokens = nil
        fase = .sinSesion
    }

    /// Tras importar o borrar el certificado: sesión HTTP nueva con la identidad vigente.
    func recargarCertificado() async {
        desconectar()
        (sesion, delegado) = Red.sesion(identidad: Llavero.identidadGuardada())
        await arrancar()
    }

    /// Volver de segundo plano: si la conexión murió, reconectar sin esperar el reintento.
    func activa() async {
        if conexion == nil, tieneSesion, fase != .conectando { await conectar() }
    }

    // MARK: conexión

    private func elegirBase() async -> URL {
        if await Red.responde(sitio.local, sesion: sesion) { remoto = false; return sitio.local }
        remoto = true
        return sitio.remota
    }

    private func conectar() async {
        reintento?.cancel()
        fase = .conectando
        do {
            base = await elegirBase()
            if tokens == nil || tokens!.vence < Date() {
                guard let r = Llavero.texto(cuentaToken) else { fase = .sinSesion; return }
                tokens = try await Auth.refrescar(base: base, refresh: r, sesion: sesion)
            }
            let c = Conexion(base: base, sesion: sesion)
            c.alCerrar = { [weak self] in Task { @MainActor in self?.cayo() } }
            try await c.conectar(token: tokens!.access)
            conexion = c
            try await cargarManifiesto()
            try await suscribirEntidades()
            subsPlantilla = [:]
            for t in plantillas.keys { await suscribirPlantilla(t) }
            if !extras.isEmpty {   // las suscripciones mueren con la conexión: volver a pedir los favoritos
                _ = try? await c.suscribir(["type": "subscribe_entities", "entity_ids": Array(extras)]) { [weak self] ev in
                    Task { @MainActor in self?.aplicar(ev) }
                }
            }
            intentos = 0
            fase = .conectada
        } catch Auth.Falla.credenciales {
            cerrarSesion()       // el refresh token fue revocado en HA
        } catch {
            fase = .error(error.localizedDescription)
            programarReintento()
        }
    }

    private func desconectar() {
        reintento?.cancel()
        conexion?.alCerrar = nil
        conexion?.cerrar()
        conexion = nil
        subsPlantilla = [:]
    }

    private func cayo() {
        conexion = nil
        subsPlantilla = [:]
        if fase == .conectada { fase = .error("Reconectando…") }
        programarReintento()
    }

    private func programarReintento() {
        reintento?.cancel()
        intentos += 1
        let espera = min(30.0, pow(2.0, Double(min(intentos, 5))))
        reintento = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(espera * 1e9))
            guard !Task.isCancelled else { return }
            await self?.conectar()
        }
    }

    private func cargarManifiesto() async throws {
        var r = URLRequest(url: base.appendingPathComponent("local/hogar-app/manifest.json"))
        r.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await sesion.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw Conexion.Falla.ha("Falta el manifiesto de la app en HA (ha_dashboards/hogar_app.py).")
        }
        manifiesto = try JSONDecoder().decode(Manifiesto.self, from: data)
    }

    private func suscribirEntidades() async throws {
        guard let c = conexion, let m = manifiesto else { return }
        try await c.suscribir(["type": "subscribe_entities", "entity_ids": m.entidades]) { [weak self] ev in
            Task { @MainActor in self?.aplicar(ev) }
        }
    }

    private func aplicar(_ ev: [String: Any]) {
        var nuevos = estados
        if let a = ev["a"] as? [String: [String: Any]] {
            for (id, c) in a { nuevos[id] = Entidad(id: id, comprimida: c) }
        }
        if let c = ev["c"] as? [String: [String: Any]] {
            for (id, diff) in c { nuevos[id]?.aplicar(diff) }
        }
        if let r = ev["r"] as? [String] { r.forEach { nuevos[$0] = nil } }
        estados = nuevos
    }

    // MARK: lectura

    func e(_ id: String?) -> Entidad? { id.flatMap { estados[$0] } }

    /// Plantilla Jinja renderizada por HA (las fichas del Homelab). Llamar `suscribirPlantilla` en `.task` de la vista.
    func plantilla(_ t: String) -> String? { t.contains("{") ? plantillas[t] : t }

    func suscribirPlantilla(_ t: String) async {
        guard t.contains("{"), subsPlantilla[t] == nil, let c = conexion else { return }
        subsPlantilla[t] = -1
        if plantillas[t] == nil { plantillas[t] = "" }
        do {
            let id = try await c.suscribir(["type": "render_template", "template": t, "report_errors": false]) { [weak self] ev in
                let r: String
                switch ev["result"] {
                case let t as String: r = t
                case let x? where JSONSerialization.isValidJSONObject(x):
                    r = (try? JSONSerialization.data(withJSONObject: x)).map { String(decoding: $0, as: UTF8.self) } ?? ""
                case let x?: r = "\(x)"
                default: r = ""
                }
                Task { @MainActor in self?.plantillas[t] = r }
            }
            subsPlantilla[t] = id
        } catch {
            subsPlantilla[t] = nil
        }
    }

    /// Plantilla que devuelve una lista JSON (baterías, movimiento, favoritos…), ya decodificada.
    func lista(_ t: String) -> [Any]? {
        guard let r = plantillas[t], let d = r.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [Any]
    }

    /// Suscribe entidades que no vienen en el manifiesto (favoritos de la etiqueta «Favorito»).
    func suscribirExtra(_ ids: [String]) async {
        let nuevos = ids.filter { estados[$0] == nil && !extras.contains($0) && !(manifiesto?.entidades.contains($0) ?? false) }
        guard !nuevos.isEmpty, let c = conexion else { return }
        nuevos.forEach { extras.insert($0) }
        _ = try? await c.suscribir(["type": "subscribe_entities", "entity_ids": nuevos]) { [weak self] ev in
            Task { @MainActor in self?.aplicar(ev) }
        }
    }

    /// GET autenticado contra HA (imágenes de cámaras, carátulas): pasa por la misma sesión (mTLS fuera de casa).
    func datos(_ ruta: String) async -> Data? {
        guard let t = tokens?.access, let url = URL(string: ruta, relativeTo: base) else { return nil }
        var r = URLRequest(url: url)
        r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        r.timeoutInterval = 10
        guard let (d, resp) = try? await sesion.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return d
    }

    /// Video en vivo (HLS) de una cámara. Solo en la red local: AVPlayer no presenta el certificado de cliente de Cloudflare.
    func hls(_ camara: String) async -> URL? {
        guard !remoto, let c = conexion else { return nil }
        let r = try? await c.comando(["type": "camera/stream", "entity_id": camara, "format": "hls"])
        guard let u = (r as? [String: Any])?["url"] as? String else { return nil }
        return URL(string: u, relativeTo: base)?.absoluteURL
    }

    struct Evento: Identifiable {
        let id = UUID()
        let entidad: String
        let estado: String
        let cuando: Date
        let nombre: String
        let mensaje: String?
    }

    /// Registro (logbook) de las entidades en las últimas `horas`.
    func registro(_ ids: [String], horas: Double) async -> [Evento] {
        guard let c = conexion, !ids.isEmpty else { return [] }
        let f = ISO8601DateFormatter()
        let r = try? await c.comando(["type": "logbook/get_events", "entity_ids": ids,
                                      "start_time": f.string(from: Date().addingTimeInterval(-horas * 3600))])
        return ((r as? [[String: Any]]) ?? []).compactMap { x in
            guard let e = x["entity_id"] as? String, let w = x["when"] as? Double else { return nil }
            return Evento(entidad: e, estado: x["state"] as? String ?? "", cuando: Date(timeIntervalSince1970: w),
                          nombre: x["name"] as? String ?? e, mensaje: x["message"] as? String)
        }.sorted { $0.cuando > $1.cuando }
    }

    /// Volver a bajar el manifiesto (tirar hacia abajo para actualizar).
    func recargar() async {
        guard conexion != nil else { await conectar(); return }
        try? await cargarManifiesto()
        try? await suscribirEntidades()
    }

    /// Piezas principales en el orden de los input_number.hogar_orden_* (el mismo del Hogar web).
    var piezasOrdenadas: [Manifiesto.Pieza] {
        (manifiesto?.principales ?? []).enumerated()
            .sorted { (e($0.element.orden)?.numero ?? Double(100 + $0.offset)) < (e($1.element.orden)?.numero ?? Double(100 + $1.offset)) }
            .map(\.element)
    }

    // MARK: acciones

    func servicio(_ dominio: String, _ servicio: String, entidad: String? = nil, datos: [String: Any] = [:]) {
        guard let c = conexion else { return }
        var m: [String: Any] = ["type": "call_service", "domain": dominio, "service": servicio, "service_data": datos]
        if let entidad { m["target"] = ["entity_id": entidad] }
        Task { try? await c.comando(m) }
    }

    func alternar(_ id: String) {
        let dom = String(id.split(separator: ".").first ?? "")
        switch dom {
        case "light", "switch", "fan", "input_boolean", "humidifier":
            servicio(dom, "toggle", entidad: id)
        case "media_player":
            servicio(dom, "media_play_pause", entidad: id)
        case "scene", "script":
            servicio(dom, "turn_on", entidad: id)
        default:
            servicio("homeassistant", "toggle", entidad: id)
        }
    }

    // MARK: estadísticas (recorder)

    struct Punto: Identifiable { let id = UUID(); let t: Date; let v: Double }

    /// Serie de estadísticas: `tipo` = "mean" (potencia, temperatura) o "change" (energía por período).
    func estadisticas(_ ids: [String], desde: Date, periodo: String, tipo: String) async -> [String: [Punto]] {
        guard let c = conexion else { return [:] }
        let f = ISO8601DateFormatter()
        let r = try? await c.comando(["type": "recorder/statistics_during_period", "start_time": f.string(from: desde),
                                      "statistic_ids": ids, "period": periodo, "types": [tipo]])
        guard let d = r as? [String: [[String: Any]]] else { return [:] }
        return d.mapValues { filas in
            filas.compactMap { x in
                guard let ms = x["start"] as? Double, let v = x[tipo] as? Double else { return nil }
                return Punto(t: Date(timeIntervalSince1970: ms / 1000), v: v)
            }
        }
    }

    /// kWh de hoy de cada estadística (cambio desde la medianoche).
    func cambioDeHoy(_ ids: [String]) async -> [String: Double] {
        guard let c = conexion else { return [:] }
        return await withTaskGroup(of: (String, Double).self) { g in
            for id in ids {
                g.addTask {
                    let r = try? await c.comando(["type": "recorder/statistic_during_period", "statistic_id": id,
                                                  "calendar": ["period": "day"], "types": ["change"]])
                    return (id, max(0, ((r as? [String: Any])?["change"] as? Double) ?? 0))
                }
            }
            var out: [String: Double] = [:]
            for await (id, v) in g { out[id] = v }
            return out
        }
    }
}
