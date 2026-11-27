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

    // MARK: widgets de 2026-10-31 (una plantilla por widget, como `leer`)

    /// Lista Jinja con las entidades del manifiesto (JSON: Jinja acepta comillas dobles).
    private static func jinja(_ v: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: v)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    private static func plantilla(_ c: Cliente, _ tpl: String) async -> [String: Any]? {
        guard let d = try? await pedir(c, "api/template", cuerpo: ["template": tpl]) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }

    private static func num(_ e: String?) -> String { e.map { "states('\($0)')|float(none)" } ?? "none" }

    static func leerEnergia(_ s: Sitio) async -> EnergiaSitio? {
        guard let c = await conectar(s), let r = await resumen(s, c) else { return nil }
        let consumos = (r.consumos ?? []).map { [$0.n, $0.e] as [Any] }
        let tpl = "{% set ns = namespace(l=[]) %}{% for it in \(jinja(consumos)) %}"
            + "{% set ns.l = ns.l + [[it[0], it[1] | map('states') | map('float', 0) | sum]] %}{% endfor %}"
            + "{{ {'w': \(num(r.potencia)), 'kwh': \(num(r.kwh_hoy)), 'clp': \(num(r.gasto_hoy)), "
            + "'kwh_mes': \(num(r.kwh_mes)), 'clp_mes': \(num(r.gasto_mes)), 'precio': \(num(r.precio)), "
            + "'curva': \(r.curva.map { "state_attr('\($0)', 'kwh')" } ?? "none"), "
            + "'base': \(r.base.map { "states('\($0)') | float(none)" } ?? "none"), "
            + "'top': (ns.l | selectattr(1, 'gt', 5) | sort(attribute=1, reverse=true) | list)[:3]} | tojson }}"
        guard let j = await plantilla(c, tpl) else { return nil }
        let n = { (k: String) in j[k] as? Double }
        let top = (j["top"] as? [[Any]] ?? []).compactMap { x -> EquipoW? in
            guard x.count == 2, let nom = x[0] as? String, let w = x[1] as? Double else { return nil }
            return EquipoW(nombre: nom, w: w, color: r.consumos?.first { $0.n == nom }?.c)
        }
        return EnergiaSitio(id: s.id, nombre: s.nombre, w: n("w"), kwh: n("kwh"), clp: n("clp"), kwhMes: n("kwh_mes"),
                            clpMes: n("clp_mes"), precio: n("precio"),
                            curva: EnergiaSitio.mediasHoras((j["curva"] as? [Double]) ?? []), top: top,
                            base: n("base"))
    }

    static func leerHumedad(_ s: Sitio) async -> HumedadSitio? {
        guard let c = await conectar(s), let r = await resumen(s, c) else { return nil }
        let d = r.deshumidificador
        let tpl = "{% set ns = namespace(l=[]) %}{% for p in \(jinja(r.humedades ?? [])) %}"
            + "{% set v = states(p[1]) | float(none) %}{% if v is not none %}{% set ns.l = ns.l + [[p[0], v]] %}{% endif %}{% endfor %}"
            + "{{ {'prom': \(num(r.hum)), 'piezas': ns.l | sort(attribute=1, reverse=true), "
            + "'deshum': \(d.map { "states('\($0)')" } ?? "none"), "
            + "'meta': \(d.map { "state_attr('\($0)', 'humidity')" } ?? "none"), "
            + "'w': \(num(r.deshum_w)), "
            + "'motivo': \(r.deshum_motivo.map { "states('\($0)')" } ?? "none"), "
            + "'clave': \(r.deshum_motivo.map { "state_attr('\($0)', 'clave')" } ?? "none"), "
            + "'control': \(r.deshum_control.map { "states('\($0)') | float(none)" } ?? "none"), "
            + "'pieza': \(r.deshum_control.map { "state_attr('\($0)', 'pieza')" } ?? "none"), "
            + "'techo': \(r.deshum_techo.map { "states('\($0)') | float(none)" } ?? "none"), "
            + "'ciclos': \(r.deshum_ciclos.map { "states('\($0)') | float(none)" } ?? "none"), "
            + "'litros': \(r.deshum_litros.map { "states('\($0)') | float(none)" } ?? "none"), "
            + "'clp_mes': \(r.deshum_kwh_mes.map { "(states('\($0)')|float(0)) * (\(num(r.precio))|float(0))" } ?? "none")} | tojson }}"
        guard let j = await plantilla(c, tpl) else { return nil }
        let piezas = (j["piezas"] as? [[Any]] ?? []).compactMap { x -> (String, Double)? in
            guard x.count == 2, let nom = x[0] as? String, let v = x[1] as? Double else { return nil }
            return (nom, v)
        }
        return HumedadSitio(id: s.id, nombre: s.nombre, promedio: j["prom"] as? Double,
                            piezas: piezas.map { PiezaValor(nombre: $0.0, valor: $0.1) },
                            deshum: j["deshum"] as? String, meta: (j["meta"] as? NSNumber)?.doubleValue,
                            deshumW: j["w"] as? Double, clpMes: (j["clp_mes"] as? NSNumber)?.doubleValue,
                            motivo: j["motivo"] as? String, clave: j["clave"] as? String,
                            control: (j["control"] as? NSNumber)?.doubleValue, piezaControl: j["pieza"] as? String,
                            techo: (j["techo"] as? NSNumber)?.doubleValue,
                            ciclos: (j["ciclos"] as? NSNumber)?.doubleValue, litros: (j["litros"] as? NSNumber)?.doubleValue)
    }

    /// El Audi (solo Terralta tiene `auto_*` en el resumen); sin ubicación a propósito (es del dueño).
    /// `cual`: «q6» (el Audi, con el wallbox) o «edge» (Ford Edge ST: `carga` = % de bencina, sin wallbox; 2026-11-15)
    static func leerAuto(_ cual: String = "q6") async -> AutoEstado? {
        let s = Sitio.terralta
        let edge = cual == "edge"
        guard let c = await conectar(s), let r = await resumen(s, c, exigir: { (edge ? $0.edge_carga : $0.auto_carga) != nil })
        else { return nil }
        let (carga, autonomia, marcha, lect, consumo) = edge
            ? (r.edge_carga, r.edge_autonomia, r.edge_marcha, r.edge_lectura, r.edge_consumo)
            : (r.auto_carga, r.auto_autonomia, r.auto_marcha, r.auto_lectura, r.auto_consumo)
        guard carga != nil else { return nil }
        let tpl = "{{ {'carga': \(num(carga)), 'autonomia': \(num(autonomia)), "
            + "'marcha': \(marcha.map { "is_state('\($0)', 'on')" } ?? "false"), 'wb': \(edge ? "none" : num(r.wallbox)), "
            + "'lectura': \(lect.map { "states('\($0)')" } ?? "none"), 'consumo': \(num(consumo))} | tojson }}"
        guard let j = await plantilla(c, tpl) else { return nil }
        let lectura = (j["lectura"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        return AutoEstado(carga: j["carga"] as? Double, autonomia: j["autonomia"] as? Double,
                          enMarcha: j["marcha"] as? Bool ?? false, wallboxW: j["wb"] as? Double,
                          lectura: lectura, consumo: j["consumo"] as? Double)
    }

    /// Un A/C de Terralta (`resumen.aires`: [clave, nombre, estado, climate, W]; 2026-11-27, app 1.14.0)
    static func leerAire(_ id: String) async -> AireEstado? {
        let s = Sitio.terralta
        guard let c = await conectar(s), let r = await resumen(s, c, exigir: { $0.aires != nil }),
              let f = r.aires?.first(where: { $0.first == id }), f.count >= 5 else { return nil }
        let (est, ac) = (f[2], f[3])
        let tpl = "{{ {'clave': state_attr('\(est)', 'clave'), 'temp': state_attr('\(est)', 'temperatura') | float(none), "
            + "'consigna': state_attr('\(est)', 'consigna') | float(none), 'umbral': state_attr('\(est)', 'umbral') | float(none), "
            + "'modo': state_attr('\(est)', 'modo'), 'sp': state_attr('\(ac)', 'temperature') | float(none), "
            + "'fan': state_attr('\(ac)', 'fan_mode'), 'preset': state_attr('\(ac)', 'preset_mode'), "
            + "'w': \(num(f[4])), 'ext': \(num(r.exterior)), "
            + "'pausa': \(f.count > 5 && !f[5].isEmpty ? "state_attr('\(f[5])', 'timestamp') | float(none)" : "none")} | tojson }}"
        guard let j = await plantilla(c, tpl) else { return nil }
        let n = { (k: String) in (j[k] as? NSNumber)?.doubleValue }
        return AireEstado(id: id, nombre: f[1], climate: ac, clave: j["clave"] as? String, temp: n("temp"),
                          consigna: n("consigna"), umbral: n("umbral"), smart: (j["modo"] as? String) != "Manual",
                          sp: n("sp"), ventilador: j["fan"] as? String, preset: j["preset"] as? String,
                          w: n("w"), exterior: n("ext"),
                          pausaHasta: n("pausa").map { Date(timeIntervalSince1970: $0) })
    }

    /// Los dos A/C y la unidad exterior en una sola lectura (widget mediano, 1.15.0)
    static func leerAires() async -> AiresEstado? {
        let s = Sitio.terralta
        guard let c = await conectar(s), let r = await resumen(s, c, exigir: { $0.aire_unidad_w != nil }),
              let filas = r.aires, !filas.isEmpty else { return nil }
        let partes = filas.filter { $0.count >= 5 }.map { f -> String in
            let (est, ac) = (f[2], f[3])
            return "{'clave': state_attr('\(est)', 'clave'), 'temp': state_attr('\(est)', 'temperatura') | float(none), "
                + "'consigna': state_attr('\(est)', 'consigna') | float(none), 'umbral': state_attr('\(est)', 'umbral') | float(none), "
                + "'modo': state_attr('\(est)', 'modo'), 'sp': state_attr('\(ac)', 'temperature') | float(none), "
                + "'fan': state_attr('\(ac)', 'fan_mode'), 'preset': state_attr('\(ac)', 'preset_mode'), 'w': \(num(f[4])), "
                + "'pausa': \(f.count > 5 && !f[5].isEmpty ? "state_attr('\(f[5])', 'timestamp') | float(none)" : "none")}"
        }
        let tpl = "{{ {'w': \(num(r.aire_unidad_w)), 'ext': \(num(r.exterior)), 'eq': [" + partes.joined(separator: ", ") + "]} | tojson }}"
        guard let j = await plantilla(c, tpl), let eq = j["eq"] as? [[String: Any]] else { return nil }
        let n = { (d: [String: Any], k: String) in (d[k] as? NSNumber)?.doubleValue }
        let ext = (j["ext"] as? NSNumber)?.doubleValue
        let equipos = zip(filas.filter { $0.count >= 5 }, eq).map { f, d in
            AireEstado(id: f[0], nombre: f[1], climate: f[3], clave: d["clave"] as? String, temp: n(d, "temp"),
                       consigna: n(d, "consigna"), umbral: n(d, "umbral"), smart: (d["modo"] as? String) != "Manual",
                       sp: n(d, "sp"), ventilador: d["fan"] as? String, preset: d["preset"] as? String, w: n(d, "w"), exterior: ext,
                       pausaHasta: n(d, "pausa").map { Date(timeIntervalSince1970: $0) })
        }
        return AiresEstado(equipos: equipos, unidadW: (j["w"] as? NSNumber)?.doubleValue, exterior: ext)
    }

    static func leerCasa(_ s: Sitio) async -> CasaEstado? {
        guard let c = await conectar(s), let r = await resumen(s, c) else { return nil }
        let tpl = "{{ {'alarma': \(r.alarma.map { "states('\($0)')" } ?? "none"), "
            + "'casa': \(r.personas.map { "states('\($0)')|int(none)" } ?? "none"), "
            + "'luces': \(r.luces.map { "states('\($0)')|int(none)" } ?? "none"), "
            + "'ventanas': \(r.ventanas.map { "states('\($0)')|int(none)" } ?? "none"), "
            + "'puerta': \(r.puerta.map { "is_state('\($0)', 'on')" } ?? "none"), "
            + "'temp': \(num(r.temp)), 'hum': \(num(r.hum))} | tojson }}"
        guard let j = await plantilla(c, tpl) else { return nil }
        let i = { (k: String) in (j[k] as? NSNumber)?.intValue }
        return CasaEstado(id: s.id, nombre: s.nombre, alarma: j["alarma"] as? String, personas: i("casa"),
                          luces: i("luces"), ventanas: i("ventanas"), puertaAbierta: j["puerta"] as? Bool,
                          temp: j["temp"] as? Double, hum: j["hum"] as? Double)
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
        // widgets de 2026-10-31: energía, humedad, auto y casa
        let kwh_mes, gasto_mes, curva, deshumidificador, deshum_w, deshum_kwh_mes: String?
        let deshum_motivo, deshum_control, deshum_techo: String?   // widget Humedad por programa (1.0.7)
        let base, deshum_ciclos, deshum_litros: String?   // 1.12.0: Always On al pie de la curva; ciclos y litros de hoy
        let temp, hum, ventanas, luces, puerta: String?
        let auto_carga, auto_autonomia, auto_marcha, auto_lectura, auto_consumo: String?
        let edge_carga, edge_autonomia, edge_marcha, edge_lectura, edge_consumo: String?   // Ford Edge ST (2026-11-15)
        let aires: [[String]]?          // widgets A/C (1.14.0): [clave, nombre, estado, climate, W]
        let exterior: String?
        let aire_unidad_w: String?      // widget mediano A/C (1.15.0): W de la unidad exterior (una para los dos)
        let humedades: [[String]]?
        let consumos: [Consumo]?
    }
    /// `[nombre, [sensores de W]]` del manifiesto (la distribución de Energía).
    private struct Consumo: Codable {
        let n: String, e: [String]
        var c: String? = nil   // color del rubro (1.12.0; los manifiestos viejos traen solo [n, e])
        init(from d: Decoder) throws {
            var x = try d.unkeyedContainer()
            n = try x.decode(String.self)
            e = try x.decode([String].self)
            c = x.isAtEnd ? nil : try? x.decodeIfPresent(String.self)
        }
        func encode(to enc: Encoder) throws {
            var x = enc.unkeyedContainer()
            try x.encode(n); try x.encode(e); try x.encode(c)
        }
    }
    private struct SoloResumen: Decodable { let resumen: Resumen }

    /// `exigir`: la copia guardada no sirve si le falta este dato (2026-11-16: el widget del Edge quedaba «Sin datos» hasta
    /// 24 h porque la copia era anterior a las claves `edge_*`)
    private static func resumen(_ s: Sitio, _ c: Cliente, exigir: ((Resumen) -> Bool)? = nil) async -> Resumen? {
        let clave = "resumen8.\(s.id)"   // 8: + base, deshum_ciclos/litros; 7: + deshum_motivo/control/techo (6: + edge_*; 5: + deshum_kwh_mes; 4: widgets)
        if let d = compartidos.data(forKey: clave), let r = try? JSONDecoder().decode(Resumen.self, from: d),
           Date().timeIntervalSince1970 - compartidos.double(forKey: clave + ".t") < 86_400,
           r.base != nil,   // 1.12.1: una copia anterior a la base (manifiesto viejo) no sirve: el widget 1.12.0 guardó una
           exigir.map({ $0(r) }) ?? true { return r }
        // sin caché de URLSession: HA sirve /local con max-age de 31 días (los widgets de la 0.19.0 leían uno viejo sin
        // las claves nuevas); la app hace lo mismo en Casa.swift
        var pedido = URLRequest(url: c.base.appendingPathComponent("local/hogar-app/manifest.json"))
        pedido.cachePolicy = .reloadIgnoringLocalCacheData
        guard let bajada = try? await c.sesion.data(for: pedido),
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
