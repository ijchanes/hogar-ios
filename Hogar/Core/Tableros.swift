import Foundation

/// 1.55.0 (2026-12-07, dueño: «dame la posibilidad de editar nombre, posiciones, tableros… como lo tiene Home Assistant:
/// jerárquicamente desde el empalme a los dispositivos que van reportando aguas abajo»): los tableros de la casa como un árbol.
/// Semilla en el manifiesto (`tablero.arbol`, stacks/ha_dashboards/tablero_arbol.py); lo editado vive en HA
/// (`frontend/system_data` clave `hogar_tableros`, compartido, escribe solo un administrador) y al guardar se sincroniza el
/// «dispositivo aguas arriba» (`included_in_stat`) de Energía de HA.
struct ArbolT: Codable, Hashable {
    var v: Int = 1
    var nodos: [NodoT]

    /// Tipos de nodo. Los módulos DIN se dibujan en los rieles de su tablero.
    static let din: [String] = ["mcb", "dif", "shelly", "rele", "resp", "gen", "pil", "red", "fut", "libre"]
    static let nombreTipo: [String: String] = [
        "empalme": "Empalme", "tablero": "Tablero", "equipo": "Equipo", "grupo": "Grupo (solo Energía de HA)",
        "mcb": "Automático", "dif": "Diferencial / RCBO", "shelly": "Medidor", "rele": "Contactor / protección",
        "resp": "Respaldo", "gen": "General / bornera", "pil": "Piloto", "red": "Red", "fut": "Futuro", "libre": "Espacio libre",
    ]
    /// abreviatura del tipo para la cápsula de las filas
    static let siglaTipo: [String: String] = [
        "dif": "DIF", "mcb": "AUT", "shelly": "MED", "rele": "K", "resp": "RESP", "equipo": "EQ", "grupo": "GR",
        "tablero": "TAB", "empalme": "EMP", "gen": "GEN",
    ]
    static let iconoTipo: [String: String] = [
        "empalme": "bolt.horizontal.circle", "tablero": "square.grid.3x3.topleft.filled", "equipo": "powerplug",
        "grupo": "square.stack.3d.up", "mcb": "switch.2", "dif": "shield.lefthalf.filled", "shelly": "gauge.with.needle",
        "rele": "bolt.shield", "resp": "battery.100.bolt", "gen": "rectangle.split.3x1", "pil": "lightbulb.min",
        "red": "network", "fut": "plus.square.dashed", "libre": "square.dashed",
    ]

    // MARK: consultas

    func nodo(_ id: String?) -> NodoT? { id.flatMap { i in nodos.first { $0.id == i } } }
    func hijos(_ id: String?) -> [NodoT] { nodos.filter { $0.p == id } }
    var raices: [NodoT] { nodos.filter { $0.p == nil || nodo($0.p) == nil } }

    /// del nodo hacia arriba (sin el nodo)
    func ancestros(_ id: String) -> [NodoT] {
        var out: [NodoT] = [], visto = Set<String>(), p = nodo(id)?.p
        while let i = p, let n = nodo(i), !visto.contains(i) { out.append(n); visto.insert(i); p = n.p }
        return out
    }
    func descendientes(_ id: String) -> [NodoT] {
        var out: [NodoT] = [], cola = [id]
        while let i = cola.popLast() { let hs = hijos(i); out += hs; cola += hs.map(\.id) }
        return out
    }
    /// el tablero donde vive un módulo (el primer ancestro tablero)
    func tableroDe(_ id: String) -> NodoT? { ancestros(id).first { $0.t == "tablero" } }
    /// recorrido en profundidad con nivel; `ordenado` = por tipo (1.55.2: diferenciales, luego automáticos por número,
    /// medidores, equipos), estable dentro de cada tipo
    func recorrido(desde: String? = nil, nivel: Int = 0, ordenado: Bool = false, filtro: (NodoT) -> Bool = { _ in true }) -> [(NodoT, Int)] {
        let base = desde == nil ? raices : (ordenado ? hijosOrdenados(desde) : hijos(desde))
        return base.filter(filtro).flatMap { n in [(n, nivel)] + recorrido(desde: n.id, nivel: nivel + 1, ordenado: ordenado, filtro: filtro) }
    }
    static let ordenTipo: [String: Int] = ["empalme": 0, "tablero": 1, "gen": 2, "rele": 3, "dif": 4, "mcb": 5, "resp": 6,
                                           "shelly": 7, "red": 8, "fut": 9, "equipo": 10, "grupo": 11, "pil": 12, "libre": 13]
    func hijosOrdenados(_ id: String?) -> [NodoT] {
        hijos(id).enumerated().sorted { x, y in
            let (a, b) = (x.element, y.element)
            let ta = Self.ordenTipo[a.t] ?? 20, tb = Self.ordenTipo[b.t] ?? 20
            if ta != tb { return ta < tb }
            if let na = a.num.flatMap({ Int($0) }), let nb = b.num.flatMap({ Int($0) }), na != nb { return na < nb }
            return x.offset < y.offset
        }.map(\.element)
    }
    var tableros: [NodoT] { recorrido().map(\.0).filter { $0.t == "tablero" } }
    /// riel y posición de un módulo dentro de su tablero
    func ubicacion(_ id: String) -> (tablero: String, riel: Int, pos: Int)? {
        for t in nodos where t.t == "tablero" {
            for (ri, r) in (t.rieles ?? []).enumerated() { if let i = r.m.firstIndex(of: id) { return (t.id, ri, i) } }
        }
        return nil
    }

    // MARK: cambios

    mutating func set(_ n: NodoT) { if let i = nodos.firstIndex(where: { $0.id == n.id }) { nodos[i] = n } }

    /// cambia el padre (no a sí mismo ni a un descendiente); queda último entre sus nuevos hermanos
    mutating func mover(_ id: String, aPadre p: String?) {
        guard id != p, !descendientes(id).contains(where: { $0.id == p }), var n = nodo(id) else { return }
        n.p = p
        nodos.removeAll { $0.id == id }
        let ultimo = nodos.lastIndex { $0.p == p } ?? nodos.lastIndex { $0.id == p } ?? (nodos.count - 1)
        nodos.insert(n, at: min(nodos.count, ultimo + 1))
        // 1.55.2: los módulos que cambian de tablero se van a un riel del tablero nuevo (junto a su padre si está en uno)
        for m in [n] + descendientes(id) where m.esDin {
            guard let nuevo = tableroDe(m.id) else { quitarDeRieles(m.id); continue }
            if let ub = ubicacion(m.id), ub.tablero == nuevo.id { continue }
            if let up = ubicacion(m.p ?? ""), up.tablero == nuevo.id {
                ubicar(m.id, tablero: nuevo.id, riel: up.riel, pos: up.pos + 1 + hijos(m.p).filter { ubicacion($0.id)?.riel == up.riel && $0.id != m.id }.count)
            } else {
                ubicar(m.id, tablero: nuevo.id, riel: 0, pos: nil)
            }
        }
    }
    /// ¿se puede soltar `id` dentro de `destino`?
    func puedeColgar(_ id: String, de destino: String) -> Bool {
        guard id != destino, let d = nodo(destino), !["libre", "pil"].contains(d.t) else { return false }
        return !descendientes(id).contains { $0.id == destino } && nodo(id)?.p != destino
    }
    /// sube o baja entre sus hermanos
    mutating func correr(_ id: String, _ d: Int) {
        guard let n = nodo(id) else { return }
        let hs = hijos(n.p).map(\.id)
        guard let k = hs.firstIndex(of: id), hs.indices.contains(k + d),
              let a = nodos.firstIndex(where: { $0.id == id }), let b = nodos.firstIndex(where: { $0.id == hs[k + d] }) else { return }
        nodos.swapAt(a, b)
    }
    /// borra el nodo; sus hijos pasan a su padre y sale de los rieles
    mutating func borrar(_ id: String) {
        guard let n = nodo(id) else { return }
        for i in nodos.indices where nodos[i].p == id { nodos[i].p = n.p }
        nodos.removeAll { $0.id == id }
        quitarDeRieles(id)
    }
    mutating func quitarDeRieles(_ id: String) {
        for i in nodos.indices where nodos[i].rieles != nil {
            for r in nodos[i].rieles!.indices { nodos[i].rieles![r].m.removeAll { $0 == id } }
        }
    }
    /// pone un módulo en un riel de un tablero (pos nil = al final)
    mutating func ubicar(_ id: String, tablero: String, riel: Int, pos: Int?) {
        quitarDeRieles(id)
        guard let i = nodos.firstIndex(where: { $0.id == tablero }) else { return }
        var rs = nodos[i].rieles ?? []
        while rs.count <= riel { rs.append(.init(n: "Riel \(rs.count + 1)", m: [])) }
        let p = min(max(0, pos ?? rs[riel].m.count), rs[riel].m.count)
        rs[riel].m.insert(id, at: p)
        nodos[i].rieles = rs
    }
    mutating func agregar(_ n: NodoT, despuesDe: String? = nil) {
        if let d = despuesDe, let i = nodos.firstIndex(where: { $0.id == d }) { nodos.insert(n, at: i + 1) } else { nodos.append(n) }
    }
    static func idNuevo() -> String { "n" + String(UUID().uuidString.prefix(8)).lowercased() }
}

struct NodoT: Codable, Hashable, Identifiable {
    var id: String
    var p: String?
    var t: String
    var n: String
    var sub, cal, num, nota, plan, corte: String?
    var a: Int?
    var w, kwh: [String]?
    var ha, nunca, vacante: Bool?
    var rieles: [Riel]?
    struct Riel: Codable, Hashable { var n: String; var m: [String] }

    var esDin: Bool { ArbolT.din.contains(t) }
    var ancho: Int { max(1, a ?? 1) }
    var ws: [String] { w ?? [] }
    var kwhs: [String] { kwh ?? [] }
    /// rótulo corto para el dibujo y las filas: «17», «E2»; si no, el calibre
    var rotulo: String { num ?? (cal?.components(separatedBy: " ").first ?? "") }
}

/// Valores en vivo del árbol (W): lo propio si tiene medidor; si no, la suma de lo medido debajo. Los grupos no suman.
@MainActor struct ValoresT {
    let arbol: ArbolT
    let lectura: (String) -> Double?
    let caidaE: (String) -> Bool

    func propio(_ n: NodoT) -> Double? {
        let vs = n.ws.compactMap(lectura)
        return vs.isEmpty ? nil : vs.reduce(0, +)
    }
    func valor(_ n: NodoT) -> Double? {
        if !n.ws.isEmpty { return propio(n) }
        let vs = arbol.hijos(n.id).filter { $0.t != "grupo" }.compactMap(valor)
        return vs.isEmpty ? nil : vs.reduce(0, +)
    }
    func completo(_ n: NodoT) -> Bool { !n.ws.isEmpty }
    /// lo medido debajo de un nodo con medidor propio
    func debajo(_ n: NodoT) -> Double? {
        let vs = arbol.hijos(n.id).filter { $0.t != "grupo" }.compactMap(valor)
        return vs.isEmpty ? nil : vs.reduce(0, +)
    }
    /// medidor − lo medido debajo (como el «sin seguimiento» de Energía de HA)
    func sinIdentificar(_ n: NodoT) -> Double? {
        guard let p = propio(n), let d = debajo(n) else { return nil }
        return max(0, p - d)
    }
    /// sin señal: tiene medidores y ninguno responde
    func caido(_ n: NodoT) -> Bool { !n.ws.isEmpty && n.ws.allSatisfy(caidaE) }
    /// tiene algo medido (propio o debajo)
    func medido(_ n: NodoT) -> Bool { valor(n) != nil }
    /// todas las entidades W del subárbol (para suscribirse)
    static func entidades(_ a: ArbolT) -> [String] { Array(Set(a.nodos.flatMap(\.ws))) }
}

extension Casa {
    enum LecturaTableros { case editado(ArbolT), sinEdiciones, fallo }
    /// Lo editado en HA. `fallo` = no se pudo leer (sin conexión aún): NO es lo mismo que «sin ediciones»; editar sobre la
    /// semilla en ese caso pisaría lo guardado (1.55.1)
    func leerTableros() async -> LecturaTableros {
        guard let r = try? await comando(["type": "frontend/get_system_data", "key": "hogar_tableros"]) as? [String: Any] else { return .fallo }
        guard let v = r["value"] as? [String: Any], v["nodos"] != nil else { return .sinEdiciones }
        guard let d = try? JSONSerialization.data(withJSONObject: v), let a = try? JSONDecoder().decode(ArbolT.self, from: d) else { return .fallo }
        return .editado(a)
    }

    /// Guarda el árbol en HA (compartido) y sincroniza Energía de HA. Devuelve el resumen de la sincronización o lanza.
    func guardarTableros(_ a: ArbolT, sincronizarEnergia: Bool = true) async throws -> String {
        let d = try JSONEncoder().encode(a)
        let obj = try JSONSerialization.jsonObject(with: d)
        _ = try await comando(["type": "frontend/set_system_data", "key": "hogar_tableros", "value": obj])
        registrarCambio("Tableros eléctricos editados (\(a.nodos.count) nodos)")
        guard sincronizarEnergia else { return "Guardado" }
        return try await sincronizarEnergiaHA(a)
    }

    /// Energía de HA: cada dispositivo cuyo kWh está en el árbol toma como «aguas arriba» el ancestro más cercano que también
    /// es dispositivo; los nodos marcados `ha` con kWh se agregan como dispositivos. Lo que no está en el árbol no se toca.
    /// La primera vez guarda las preferencias previas en `frontend/system_data` «hogar_tableros_energia_previa».
    func sincronizarEnergiaHA(_ a: ArbolT) async throws -> String {
        guard let prefs = try await comando(["type": "energy/get_prefs"]) as? [String: Any],
              var devs = prefs["device_consumption"] as? [[String: Any]] else { return "Energía de HA sin preferencias" }
        if let r = try? await comando(["type": "frontend/get_system_data", "key": "hogar_tableros_energia_previa"]) as? [String: Any],
           r["value"] == nil || r["value"] is NSNull {
            _ = try? await comando(["type": "frontend/set_system_data", "key": "hogar_tableros_energia_previa",
                                    "value": ["fecha": ISO8601DateFormatter().string(from: Date()), "device_consumption": devs] as [String: Any]])
        }
        var agregados = 0
        let stat = { (d: [String: Any]) in d["stat_consumption"] as? String ?? "" }
        // agregar los marcados
        for n in a.nodos where n.ha == true {
            guard let k = n.kwhs.first, !devs.contains(where: { stat($0) == k }) else { continue }
            var d: [String: Any] = ["stat_consumption": k, "name": n.n]
            if let w = n.ws.first { d["stat_rate"] = w }
            devs.append(d); agregados += 1
        }
        let enHA = Set(devs.map(stat))
        // nodo de cada kWh (el más alto si se repite)
        var nodoDe: [String: NodoT] = [:]
        for (n, _) in a.recorrido() { for k in n.kwhs where nodoDe[k] == nil && enHA.contains(k) { nodoDe[k] = n } }
        var ubicados = 0
        for i in devs.indices {
            guard let n = nodoDe[stat(devs[i])] else { continue }
            let arriba = a.ancestros(n.id).lazy.compactMap { $0.kwhs.first(where: enHA.contains) }.first
            if let arriba { devs[i]["included_in_stat"] = arriba; ubicados += 1 } else { devs[i].removeValue(forKey: "included_in_stat") }
        }
        // el de arriba antes que los suyos (orden estable)
        var orden: [[String: Any]] = [], puestos = Set<String>()
        func poner(_ d: [String: Any], _ prof: Int = 0) {
            guard !puestos.contains(stat(d)), prof < 20 else { return }
            if let up = d["included_in_stat"] as? String, let pd = devs.first(where: { stat($0) == up }) { poner(pd, prof + 1) }
            orden.append(d); puestos.insert(stat(d))
        }
        devs.forEach { poner($0) }
        _ = try await comando(["type": "energy/save_prefs", "device_consumption": orden])
        return "Energía de HA: \(ubicados) con aguas arriba" + (agregados > 0 ? " · \(agregados) agregados" : "")
    }
}
