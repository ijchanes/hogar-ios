import Foundation

/// Lo que muestran el widget y la Live Activity de cada casa (2026-10-23). Las claves cortas son también las del
/// `content-state` que manda el servicio de push (hogar-push): cambiarlas aquí exige cambiarlas allá.
struct LecturaSitio: Codable, Hashable, Identifiable {
    var id: String
    var nombre: String
    var w: Double?          // consumo del depto ahora (resumen.potencia del manifiesto)
    var kwh: Double?        // kWh de hoy
    var clp: Double?        // gasto de hoy
    var wb: Double?         // Wallbox (W), solo donde hay
    var alarma: String?     // estado del alarm_control_panel (armed_away, disarmed…)
    var casa: Int?          // personas en casa
}

/// Lectura liviana de los dos HA por REST, sin WebSocket, para la extensión de widgets y la Live Activity. Qué leer lo
/// dice el `resumen` del manifiesto público (`/local/hogar-app/manifest.json`, sin entidades escritas aquí); la sesión
/// es el refresh token que dejó la app en el llavero compartido y, fuera de casa, el certificado mTLS.
enum Lector {
    static let grupo = "group.cl.terralta.hogar"
    static var compartidos: UserDefaults { UserDefaults(suiteName: grupo) ?? .standard }

    static let ejemplo = [LecturaSitio(id: "terralta", nombre: "Terralta", w: 897, kwh: 12.4, clp: 1890, wb: 0,
                                       alarma: "disarmed", casa: 2),
                          LecturaSitio(id: "marbella", nombre: "Marbella", w: 271, kwh: 3.1, clp: 483, wb: nil,
                                       alarma: "armed_away", casa: 0)]

    /// Los sitios con sesión iniciada, en el orden de `Sitio.todos`.
    static func leerTodo() async -> [LecturaSitio] {
        await withTaskGroup(of: (Int, LecturaSitio?).self) { g in
            for (i, s) in Sitio.todos.enumerated() { g.addTask { (i, await leer(s)) } }
            var r: [(Int, LecturaSitio)] = []
            for await (i, l) in g { if let l { r.append((i, l)) } }
            return r.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    static func leer(_ s: Sitio) async -> LecturaSitio? {
        guard let c = await conectar(s), let res = await resumen(s, c) else { return nil }
        // una sola plantilla con todo (un pedido en vez de uno por entidad)
        func num(_ e: String?) -> String { e.map { "states('\($0)')|float(none)" } ?? "none" }
        let tpl = "{{ {'w': \(num(res.potencia)), 'kwh': \(num(res.kwh_hoy)), 'clp': \(num(res.gasto_hoy)), "
            + "'wb': \(num(res.wallbox)), 'alarma': \(res.alarma.map { "states('\($0)')" } ?? "none"), "
            + "'casa': \(res.personas.map { "states('\($0)')|int(none)" } ?? "none")} | tojson }}"
        guard let d = try? await pedir(c, "api/template", cuerpo: ["template": tpl]),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        let n = { (k: String) in j[k] as? Double }
        return LecturaSitio(id: s.id, nombre: s.nombre, w: n("w"), kwh: n("kwh"), clp: n("clp"), wb: n("wb"),
                            alarma: j["alarma"] as? String, casa: (j["casa"] as? NSNumber)?.intValue)
    }

    /// Sesión del Wallbox para la Live Activity (sitio con `resumen.wallbox`); nil si el sitio no tiene o no responde.
    static func leerWallbox(_ s: Sitio) async -> WallboxAtributos.ContentState? {
        guard let c = await conectar(s), let res = await resumen(s, c), let wb = res.wallbox else { return nil }
        func num(_ e: String?) -> String { e.map { "states('\($0)')|float(none)" } ?? "none" }
        let tpl = "{{ {'w': \(num(wb)), 'kwh': \(num(res.wallbox_kwh)), 'km': \(num(res.wallbox_km)), "
            + "'precio': \(num(res.precio)), 'estado': \(res.wallbox_estado.map { "states('\($0)')" } ?? "none")} | tojson }}"
        guard let d = try? await pedir(c, "api/template", cuerpo: ["template": tpl]),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        let n = { (k: String) in j[k] as? Double }
        let clp = n("kwh").flatMap { k in n("precio").map { (k * $0).rounded() } }
        return .init(w: n("w"), kwh: n("kwh"), km: n("km"), clp: clp, estado: j["estado"] as? String,
                     t: Date().timeIntervalSince1970)
    }

    /// Corre un script del paquete Hogar en el HA del sitio, que reemite su evento (2026-10-23). No se usa
    /// POST /api/events: HA lo exige de un administrador y Antonia y Francisca no lo son.
    @discardableResult
    static func script(_ nombre: String, datos: [String: Any], sitio: Sitio) async -> Bool {
        guard let c = await conectar(sitio) else { return false }
        return (try? await pedir(c, "api/services/script/\(nombre)", cuerpo: datos)) != nil
    }

    // MARK: última lectura (si no hay red, el widget muestra la anterior marcada como vieja)

    static func guardarUltima(_ l: [LecturaSitio]) {
        compartidos.set(try? JSONEncoder().encode(l), forKey: "ultima")
        compartidos.set(Date().timeIntervalSince1970, forKey: "ultima.t")
    }

    static func ultima() -> ([LecturaSitio], Date?) {
        let l = compartidos.data(forKey: "ultima").flatMap { try? JSONDecoder().decode([LecturaSitio].self, from: $0) }
        let t = compartidos.double(forKey: "ultima.t")
        return (l ?? [], t > 0 ? Date(timeIntervalSince1970: t) : nil)
    }

    // MARK: red

    private struct Cliente { let base: URL; let sesion: URLSession; let token: String }

    private static func conectar(_ s: Sitio) async -> Cliente? {
        guard let refresh = Llavero.texto("refresh.\(s.id)") else { return nil }
        let (sesion, _) = Red.sesion(identidad: Llavero.identidadGuardada(), espera: 8)
        let base = await Red.responde(s.local, sesion: sesion) ? s.local : s.remota
        guard let t = try? await Auth.refrescar(base: base, refresh: refresh, sesion: sesion) else {
            sesion.finishTasksAndInvalidate()
            return nil
        }
        return Cliente(base: base, sesion: sesion, token: t.access)
    }

    private static func pedir(_ c: Cliente, _ ruta: String, cuerpo: [String: Any]) async throws -> Data {
        var r = URLRequest(url: c.base.appendingPathComponent(ruta))
        r.httpMethod = "POST"
        r.setValue("Bearer \(c.token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: cuerpo)
        let (d, resp) = try await c.sesion.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return d
    }

    /// Entidades del resumen del manifiesto, guardadas un día en el grupo compartido.
    private struct Resumen: Codable {
        let potencia, kwh_hoy, gasto_hoy, wallbox, alarma, personas: String?
        let precio, wallbox_kwh, wallbox_km, wallbox_estado: String?   // Live Activity del Wallbox (2026-10-24)
    }
    private struct SoloResumen: Decodable { let resumen: Resumen }

    private static func resumen(_ s: Sitio, _ c: Cliente) async -> Resumen? {
        let clave = "resumen2.\(s.id)"   // 2: con las entidades del Wallbox
        if let d = compartidos.data(forKey: clave), let r = try? JSONDecoder().decode(Resumen.self, from: d),
           Date().timeIntervalSince1970 - compartidos.double(forKey: clave + ".t") < 86_400 { return r }
        guard let bajada = try? await c.sesion.data(from: c.base.appendingPathComponent("local/hogar-app/manifest.json")),
              (bajada.1 as? HTTPURLResponse)?.statusCode == 200,
              let r = try? JSONDecoder().decode(SoloResumen.self, from: bajada.0).resumen else { return nil }
        compartidos.set(try? JSONEncoder().encode(r), forKey: clave)
        compartidos.set(Date().timeIntervalSince1970, forKey: clave + ".t")
        return r
    }
}

/// Formatos comunes del widget y la Live Activity.
enum Formato {
    static func potencia(_ w: Double?) -> String {
        guard let w else { return "—" }
        return w >= 1000 ? String(format: "%.1f kW", w / 1000).replacingOccurrences(of: ".", with: ",") : "\(Int(w.rounded())) W"
    }

    static func pesos(_ v: Double?) -> String {
        guard let v else { return "—" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "es_CL")
        f.maximumFractionDigits = 0
        return "$" + (f.string(from: NSNumber(value: v)) ?? "\(Int(v))")
    }

    static func kwh(_ v: Double?) -> String {
        v.map { String(format: "%.1f kWh", $0).replacingOccurrences(of: ".", with: ",") } ?? "—"
    }

    static func armada(_ a: String?) -> Bool { a?.hasPrefix("armed") == true || a == "triggered" }
}
