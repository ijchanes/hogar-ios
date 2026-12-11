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
        guard let c = await conectar(s), let res = await resumen(s, c),
              let e = await estados(c, [res.potencia, res.kwh_hoy, res.gasto_hoy, res.wallbox, res.alarma, res.personas])
        else { return nil }
        return LecturaSitio(id: s.id, nombre: s.nombre, w: e.f(res.potencia), kwh: e.f(res.kwh_hoy), clp: e.f(res.gasto_hoy),
                            wb: e.f(res.wallbox), alarma: e.s(res.alarma), casa: e.i(res.personas))
    }

    /// Sesión del Wallbox para la Live Activity (sitio con `resumen.wallbox`); nil si el sitio no tiene o no responde.
    static func leerWallbox(_ s: Sitio) async -> WallboxAtributos.ContentState? {
        guard let c = await conectar(s), let res = await resumen(s, c), let wb = res.wallbox,
              let e = await estados(c, [wb, res.wallbox_kwh, res.wallbox_km, res.precio, res.wallbox_estado]) else { return nil }
        let kwh = e.f(res.wallbox_kwh)
        let clp = kwh.flatMap { k in e.f(res.precio).map { (k * $0).rounded() } }
        return .init(w: e.f(wb), kwh: kwh, km: e.f(res.wallbox_km), clp: clp, estado: e.s(res.wallbox_estado),
                     t: Date().timeIntervalSince1970)
    }

    /// Corre un script del paquete Hogar en el HA del sitio, que reemite su evento (2026-10-23). No se usa
    /// POST /api/events: HA lo exige de un administrador y Antonia y Francisca no lo son.
    @discardableResult
    static func script(_ nombre: String, datos: [String: Any], sitio: Sitio) async -> Bool {
        guard let c = await conectar(sitio) else { return false }
        return (try? await pedir(c, "api/services/script/\(nombre)", cuerpo: datos)) != nil
    }

    // MARK: widgets de 2026-10-31

    static func leerEnergia(_ s: Sitio) async -> EnergiaSitio? {
        guard let c = await conectar(s), let r = await resumen(s, c) else { return nil }
        let consumos = r.consumos ?? []
        guard let e = await estados(c, [r.potencia, r.kwh_hoy, r.gasto_hoy, r.kwh_mes, r.gasto_mes, r.precio, r.curva, r.base]
                                       + consumos.flatMap(\.e)) else { return nil }
        // los 3 rubros que más consumen ahora (> 5 W), como sumaba la plantilla
        let top = consumos.map { (n: $0.n, w: $0.e.reduce(0) { $0 + e.f0($1) }, c: $0.c) }
            .filter { $0.w > 5 }.sorted { $0.w > $1.w }.prefix(3)
            .map { EquipoW(nombre: $0.n, w: $0.w, color: $0.c) }
        let curva = (e.a(r.curva, "kwh") as? [NSNumber])?.map(\.doubleValue) ?? []   // con un null, vacía (como antes)
        return EnergiaSitio(id: s.id, nombre: s.nombre, w: e.f(r.potencia), kwh: e.f(r.kwh_hoy), clp: e.f(r.gasto_hoy),
                            kwhMes: e.f(r.kwh_mes), clpMes: e.f(r.gasto_mes), precio: e.f(r.precio),
                            curva: EnergiaSitio.mediasHoras(curva), top: Array(top), base: e.f(r.base))
    }

    static func leerHumedad(_ s: Sitio) async -> HumedadSitio? {
        guard let c = await conectar(s), let r = await resumen(s, c) else { return nil }
        let d = r.deshumidificador
        let filas = (r.humedades ?? []).filter { $0.count >= 2 }
        guard let e = await estados(c, [r.hum, d, r.deshum_w, r.deshum_motivo, r.deshum_control, r.deshum_techo,
                                        r.deshum_ciclos, r.deshum_litros, r.deshum_kwh_mes, r.precio] + filas.map { $0[1] })
        else { return nil }
        let piezas = filas.compactMap { p in e.f(p[1]).map { PiezaValor(nombre: p[0], valor: $0) } }
            .sorted { $0.valor > $1.valor }
        return HumedadSitio(id: s.id, nombre: s.nombre, promedio: e.f(r.hum), piezas: piezas,
                            deshum: e.s(d), meta: e.af(d, "humidity"), deshumW: e.f(r.deshum_w),
                            clpMes: r.deshum_kwh_mes.map { e.f0($0) * e.f0(r.precio) },
                            motivo: e.s(r.deshum_motivo), clave: e.astr(r.deshum_motivo, "clave"),
                            control: e.f(r.deshum_control), piezaControl: e.astr(r.deshum_control, "pieza"),
                            techo: e.f(r.deshum_techo), ciclos: e.f(r.deshum_ciclos), litros: e.f(r.deshum_litros))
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
        guard carga != nil, let e = await estados(c, [carga, autonomia, marcha, lect, consumo, edge ? nil : r.wallbox])
        else { return nil }
        let lectura = e.s(lect).flatMap { ISO8601DateFormatter().date(from: $0) }
        return AutoEstado(carga: e.f(carga), autonomia: e.f(autonomia), enMarcha: e.on(marcha) ?? false,
                          wallboxW: edge ? nil : e.f(r.wallbox), lectura: lectura, consumo: e.f(consumo))
    }

    /// Un A/C con su estado de clima ([clave, nombre, estado, climate, W, pausa?]) leído de `e`
    private static func aire(_ f: [String], _ e: Estados, exterior: Double?) -> AireEstado {
        let (est, ac) = (f[2], f[3])
        let pausa = f.count > 5 && !f[5].isEmpty ? e.af(f[5], "timestamp") : nil
        return AireEstado(id: f[0], nombre: f[1], climate: ac, clave: e.astr(est, "clave"), temp: e.af(est, "temperatura"),
                          consigna: e.af(est, "consigna"), umbral: e.af(est, "umbral"), smart: e.astr(est, "modo") != "Manual",
                          sp: e.af(ac, "temperature"), ventilador: e.astr(ac, "fan_mode"), preset: e.astr(est, "preset") ?? e.astr(ac, "preset_mode"),   // 2026-12-11: wind free = switch, HA lo pone en el estado
                          w: e.f(f[4]), exterior: exterior, pausaHasta: pausa.map { Date(timeIntervalSince1970: $0) })
    }

    private static func entidadesAire(_ f: [String]) -> [String?] { [f[2], f[3], f[4], f.count > 5 ? f[5] : nil] }

    /// Un A/C de Terralta (`resumen.aires`: [clave, nombre, estado, climate, W]; 2026-11-27, app 1.14.0)
    static func leerAire(_ id: String) async -> AireEstado? {
        let s = Sitio.terralta
        guard let c = await conectar(s), let r = await resumen(s, c, exigir: { $0.aires != nil }),
              let f = r.aires?.first(where: { $0.first == id }), f.count >= 5,
              let e = await estados(c, entidadesAire(f) + [r.exterior]) else { return nil }
        return aire(f, e, exterior: e.f(r.exterior))
    }

    /// Los dos A/C y la unidad exterior en una sola lectura (widget mediano, 1.15.0)
    static func leerAires() async -> AiresEstado? {
        let s = Sitio.terralta
        guard let c = await conectar(s), let r = await resumen(s, c, exigir: { $0.aire_unidad_w != nil }),
              let filas = r.aires?.filter({ $0.count >= 5 }), !filas.isEmpty,
              let e = await estados(c, filas.flatMap(entidadesAire) + [r.aire_unidad_w, r.exterior]) else { return nil }
        let ext = e.f(r.exterior)
        return AiresEstado(equipos: filas.map { aire($0, e, exterior: ext) }, unidadW: e.f(r.aire_unidad_w), exterior: ext)
    }

    /// 1.60.0 (idea 3, el otro sitio en miniatura): el manifiesto crudo del sitio (la app lo decodifica) y el estado de una
    /// lista de entidades, con la misma conexión de los widgets (refresh token del llavero, local o Cloudflare con mTLS)
    static func manifiestoCrudo(_ s: Sitio) async -> Data? {
        guard let c = await conectar(s) else { return nil }
        var pedido = URLRequest(url: c.base.appendingPathComponent("local/hogar-app/manifest.json"))
        pedido.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (d, r) = try? await c.sesion.data(for: pedido), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return d
    }

    static func estadosDe(_ s: Sitio, _ ids: [String]) async -> [String: String]? {
        guard let c = await conectar(s), let e = await estados(c, ids) else { return nil }
        return e.m.mapValues(\.estado)
    }

    static func leerCasa(_ s: Sitio) async -> CasaEstado? {
        guard let c = await conectar(s), let r = await resumen(s, c),
              let e = await estados(c, [r.alarma, r.personas, r.luces, r.ventanas, r.puerta, r.temp, r.hum]) else { return nil }
        return CasaEstado(id: s.id, nombre: s.nombre, alarma: e.s(r.alarma), personas: e.i(r.personas),
                          luces: e.i(r.luces), ventanas: e.i(r.ventanas), puertaAbierta: e.on(r.puerta),
                          temp: e.f(r.temp), hum: e.f(r.hum))
    }

    // MARK: estados (2026-12-04): GET /api/states/<id>, permitido a cualquier usuario. Antes era POST /api/template, que
    // HA exige de un administrador: los widgets de Antonia y Francisca quedaban sin datos y HA anotaba
    // «Login attempt failed» en cada actualización. Los cálculos que hacía la plantilla se hacen aquí.

    private struct Estados {
        var m: [String: (estado: String, attrs: [String: Any])] = [:]
        /// `states(e)`; nil si no hay entidad o HA no la tiene
        func s(_ e: String?) -> String? { e.flatMap { m[$0]?.estado } }
        /// `states(e) | float(none)`
        func f(_ e: String?) -> Double? { s(e).flatMap { Double($0) }.flatMap { $0.isFinite ? $0 : nil } }
        /// `states(e) | float(0)`
        func f0(_ e: String?) -> Double { f(e) ?? 0 }
        /// `states(e) | int(none)`
        func i(_ e: String?) -> Int? { f(e).map { Int($0) } }
        /// `is_state(e, 'on')`; nil si el manifiesto no trae la entidad
        func on(_ e: String?) -> Bool? { e.map { m[$0]?.estado == "on" } }
        func a(_ e: String?, _ k: String) -> Any? { e.flatMap { m[$0]?.attrs[k] } }
        /// `state_attr(e, k) | float(none)`
        func af(_ e: String?, _ k: String) -> Double? {
            switch a(e, k) {
            case let n as NSNumber: return n.doubleValue
            case let t as String: return Double(t)
            default: return nil
            }
        }
        func astr(_ e: String?, _ k: String) -> String? { a(e, k) as? String }
    }

    /// Lee las entidades en paralelo. Una entidad que HA no tiene (404) queda sin valor, como en la plantilla; cualquier
    /// otro error (red, 401) anula la lectura entera para que el widget muestre la última buena.
    private static func estados(_ c: Cliente, _ ids: [String?]) async -> Estados? {
        let unicos = Set(ids.compactMap { $0 }.filter { !$0.isEmpty })
        return await withTaskGroup(of: (String, (String, [String: Any])?, Bool).self) { g in
            for id in unicos {
                g.addTask {
                    var q = URLRequest(url: c.base.appendingPathComponent("api/states/\(id)"))
                    q.setValue("Bearer \(c.token)", forHTTPHeaderField: "Authorization")
                    guard let res = try? await c.sesion.data(for: q) else { return (id, nil, false) }
                    switch (res.1 as? HTTPURLResponse)?.statusCode {
                    case 200:
                        guard let j = try? JSONSerialization.jsonObject(with: res.0) as? [String: Any],
                              let est = j["state"] as? String else { return (id, nil, false) }
                        return (id, (est, j["attributes"] as? [String: Any] ?? [:]), true)
                    case 404: return (id, nil, true)
                    default: return (id, nil, false)
                    }
                }
            }
            var r = Estados()
            for await (id, v, ok) in g {
                guard ok else { g.cancelAll(); return nil }
                if let v { r.m[id] = v }
            }
            return r
        }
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
