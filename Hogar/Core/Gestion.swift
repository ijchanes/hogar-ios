import Foundation

/// Capa de gestión (2026-11-15, pedido del dueño: «que sea una app 360, no solo visualizador»). Todo lo que la app cambia en HA
/// pasa por aquí: áreas, dispositivos, integraciones, automatizaciones, variables, actualizaciones, respaldos, reinicios.
/// - Solo administradores (`casa.esAdmin`; hoy solo Ignacio): las vistas esconden lo que modifica. HA no limita servicios por usuario:
///   la barrera real es no ofrecerlo.
/// - Todo cambio queda en la Actividad («🛠 …», logbook sobre `input_boolean.hogar_avisos`): quién tocó qué.
/// - Lo que se renombra o se muda de área vuelve solo al repo (timer `hogar-areas`, ≤ 5 min) y un área nueva se vuelve pieza
///   (`hogar_sitios.piezas_de_areas`).
extension Casa {
    // MARK: modelos

    struct Area: Identifiable, Hashable {
        let id: String
        var nombre: String
        var icono: String?
        var etiquetas: [String]
    }

    struct Dispositivo: Identifiable, Hashable {
        let id: String
        let nombre: String
        let nombreOriginal: String
        let fabricante, modelo, firmware, area, integracion: String?
        /// dominio de la integración (unifi, plex…): filtra clientes de red y sesiones de Plex del clasificador
        let dominio: String?
        let entradas: [String]
        let servicio: Bool   // entry_type service: no es un aparato (integraciones de nube, el propio HA)
    }

    struct Integracion: Identifiable, Hashable {
        let id: String
        let dominio, titulo, estado: String
        let deshabilitada: Bool
        let razon: String?
    }

    struct Reparacion: Identifiable, Hashable {
        let id: String
        let dominio, clave: String
        let severidad: String
        let ignorada: Bool
        let creada: Date?
    }

    struct ErrorLog: Identifiable, Hashable {
        let id = UUID()
        let nivel, origen, mensaje: String
        let cuando: Date
        let veces: Int
    }

    struct Usuario: Identifiable, Hashable {
        let id: String
        let nombre: String
        let usuario: String?
        let admin, activo, dueno, local: Bool
    }

    struct Respaldo: Identifiable, Hashable {
        let id: String
        let nombre: String
        let fecha: Date?
        let tamanoMB: Double
        let lugares: [String]
    }

    // MARK: áreas

    func areas() async -> [Area] {
        let r = (try? await comando(["type": "config/area_registry/list"])) as? [[String: Any]] ?? []
        return r.compactMap { a in
            guard let id = a["area_id"] as? String else { return nil }
            return Area(id: id, nombre: a["name"] as? String ?? id, icono: a["icon"] as? String, etiquetas: a["labels"] as? [String] ?? [])
        }.sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
    }

    @discardableResult
    func crearArea(_ nombre: String, icono: String?) async -> Bool {
        var m: [String: Any] = ["type": "config/area_registry/create", "name": nombre]
        if let icono { m["icon"] = icono }
        let ok = (try? await comando(m)) != nil
        if ok { registrarCambio("Habitación nueva: \(nombre)") }
        return ok
    }

    @discardableResult
    func actualizarArea(_ a: Area, nombre: String? = nil, icono: String?? = nil, etiquetas: [String]? = nil) async -> Bool {
        var m: [String: Any] = ["type": "config/area_registry/update", "area_id": a.id]
        if let nombre { m["name"] = nombre }
        if let icono { m["icon"] = icono ?? NSNull() }
        if let etiquetas { m["labels"] = etiquetas }
        let ok = (try? await comando(m)) != nil
        if ok, let nombre, nombre != a.nombre { registrarCambio("Habitación «\(a.nombre)» → «\(nombre)»") }
        return ok
    }

    @discardableResult
    func borrarArea(_ a: Area) async -> Bool {
        let ok = (try? await comando(["type": "config/area_registry/delete", "area_id": a.id])) != nil
        if ok { registrarCambio("Habitación borrada: \(a.nombre)") }
        return ok
    }

    // MARK: dispositivos

    func dispositivos() async -> [Dispositivo] {
        let r = (try? await comando(["type": "config/device_registry/list"])) as? [[String: Any]] ?? []
        let ints = await integraciones()
        let dominio = Dictionary(ints.map { ($0.id, $0.titulo.isEmpty ? $0.dominio : $0.titulo) }, uniquingKeysWith: { a, _ in a })
        let dom = Dictionary(ints.map { ($0.id, $0.dominio) }, uniquingKeysWith: { a, _ in a })
        return r.compactMap { d in
            guard let id = d["id"] as? String, d["disabled_by"] is NSNull || d["disabled_by"] == nil else { return nil }
            let orig = d["name"] as? String ?? ""
            let entradas = d["config_entries"] as? [String] ?? []
            return Dispositivo(id: id, nombre: (d["name_by_user"] as? String) ?? orig, nombreOriginal: orig,
                               fabricante: d["manufacturer"] as? String, modelo: d["model"] as? String,
                               firmware: d["sw_version"] as? String, area: d["area_id"] as? String,
                               integracion: entradas.first.flatMap { dominio[$0] }, dominio: entradas.first.flatMap { dom[$0] },
                               entradas: entradas,
                               servicio: d["entry_type"] as? String == "service")
        }
    }

    @discardableResult
    func actualizarDispositivo(_ d: Dispositivo, nombre: String?? = nil, area: String?? = nil) async -> Bool {
        var m: [String: Any] = ["type": "config/device_registry/update", "device_id": d.id]
        if let nombre { m["name_by_user"] = nombre ?? NSNull() }
        if let area { m["area_id"] = area ?? NSNull() }
        let ok = (try? await comando(m)) != nil
        if ok {
            if let n = nombre { registrarCambio("Dispositivo «\(d.nombre)» → «\(n ?? d.nombreOriginal)»") }
            if let a = area { registrarCambio("«\(d.nombre)» movido a \(a.flatMap { id in areasHA.first { $0.id == id }?.nombre } ?? "sin habitación")") }
            cargaRegistroInvalida()
        }
        return ok
    }

    // MARK: integraciones

    func integraciones() async -> [Integracion] {
        let r = (try? await comando(["type": "config_entries/get"])) as? [[String: Any]] ?? []
        return r.compactMap { e in
            // las «ignoradas» son descubrimientos descartados a propósito (la Roomba de Marbella vista desde Terralta): no son integraciones
            guard let id = e["entry_id"] as? String, e["source"] as? String != "ignore" else { return nil }
            let titulo = (e["title"] as? String ?? "").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
            return Integracion(id: id, dominio: e["domain"] as? String ?? "", titulo: titulo,
                               estado: e["state"] as? String ?? "", deshabilitada: !(e["disabled_by"] is NSNull || e["disabled_by"] == nil),
                               razon: e["reason"] as? String)
        }
    }

    func recargarIntegracion(_ i: Integracion) async {
        _ = try? await comando(["type": "call_service", "domain": "homeassistant", "service": "reload_config_entry",
                                "service_data": ["entry_id": i.id]])
        registrarCambio("Integración recargada: \(i.titulo.isEmpty ? i.dominio : i.titulo)")
    }

    // MARK: servidor

    func reparaciones() async -> [Reparacion] {
        let r = (try? await comando(["type": "repairs/list_issues"])) as? [String: Any]
        return ((r?["issues"] as? [[String: Any]]) ?? []).compactMap { i in
            guard let id = i["issue_id"] as? String else { return nil }
            return Reparacion(id: id, dominio: i["domain"] as? String ?? "", clave: i["translation_key"] as? String ?? id,
                              severidad: i["severity"] as? String ?? "", ignorada: (i["ignored"] as? Bool) ?? false,
                              creada: (i["created"] as? String).flatMap(Casa.fecha))
        }.filter { !$0.ignorada }
    }

    func errores() async -> [ErrorLog] {
        let r = (try? await comando(["type": "system_log/list"])) as? [[String: Any]] ?? []
        return r.compactMap { e in
            let msg = (e["message"] as? [String])?.first ?? e["message"] as? String ?? ""
            let src = (e["source"] as? [Any])?.first as? String ?? e["name"] as? String ?? ""
            let t = (e["timestamp"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date()
            return ErrorLog(nivel: e["level"] as? String ?? "", origen: src, mensaje: msg, cuando: t, veces: e["count"] as? Int ?? 1)
        }.sorted { $0.cuando > $1.cuando }
    }

    /// `supervisor/api` (solo admin): /core/stats, /host/info, /core/info…
    func supervisor(_ endpoint: String) async -> [String: Any]? {
        (try? await comando(["type": "supervisor/api", "endpoint": endpoint, "method": "get"])) as? [String: Any]
    }

    func reiniciarHA() {
        registrarCambio("Home Assistant reiniciado desde la app")
        servicio("homeassistant", "restart")
    }

    func recargar(_ dominio: String, _ nombre: String) {
        servicio(dominio, dominio == "homeassistant" ? "reload_all" : "reload")
        registrarCambio("Recargado: \(nombre)")
    }

    func instalar(_ actualizacion: String) {
        servicio("update", "install", entidad: actualizacion)
        registrarCambio("Actualización instalada: \(e(actualizacion)?.nombre ?? actualizacion)")
    }

    // MARK: respaldos (integración backup de HA)

    func respaldos() async -> (lista: [Respaldo], ultimo: Date?, fallo: Bool) {
        guard let r = (try? await comando(["type": "backup/info"])) as? [String: Any] else { return ([], nil, false) }
        let lista = ((r["backups"] as? [[String: Any]]) ?? []).compactMap { b -> Respaldo? in
            guard let id = b["backup_id"] as? String else { return nil }
            let agentes = (b["agents"] as? [String: Any]) ?? [:]
            let tam = agentes.values.compactMap { ($0 as? [String: Any])?["size"] as? Double }.max() ?? (b["size"] as? Double ?? 0)
            let lugares = agentes.keys.map { k in
                k == "hassio.local" || k == "backup.local" ? "Local" : k.contains("nas") ? "NAS" : k.replacingOccurrences(of: "hassio.", with: "")
            }.sorted()
            return Respaldo(id: id, nombre: b["name"] as? String ?? id, fecha: (b["date"] as? String).flatMap(Casa.fecha),
                            tamanoMB: tam / 1_048_576, lugares: lugares)
        }.sorted { ($0.fecha ?? .distantPast) > ($1.fecha ?? .distantPast) }
        let ok = (r["last_completed_automatic_backup"] as? String).flatMap(Casa.fecha)
        let intento = (r["last_attempted_automatic_backup"] as? String).flatMap(Casa.fecha)
        return (lista, ok ?? lista.first?.fecha, intento != nil && ok != nil && intento! > ok!.addingTimeInterval(60))
    }

    func respaldarAhora() async -> Bool {
        let ok = (try? await comando(["type": "backup/generate_with_automatic_settings"])) != nil
        if ok { registrarCambio("Respaldo iniciado desde la app") }
        return ok
    }

    // MARK: usuarios

    func usuarios() async -> [Usuario] {
        let r = (try? await comando(["type": "config/auth/list"])) as? [[String: Any]] ?? []
        return r.compactMap { u in
            guard let id = u["id"] as? String, !((u["system_generated"] as? Bool) ?? false) else { return nil }
            let grupos = u["group_ids"] as? [String] ?? []
            return Usuario(id: id, nombre: u["name"] as? String ?? "", usuario: u["username"] as? String,
                           admin: grupos.contains("system-admin"), activo: (u["is_active"] as? Bool) ?? true,
                           dueno: (u["is_owner"] as? Bool) ?? false, local: (u["local_only"] as? Bool) ?? false)
        }.sorted { ($0.admin ? 0 : 1, $0.nombre) < ($1.admin ? 0 : 1, $1.nombre) }
    }

    // MARK: automatizaciones y variables

    func alternarAutomatizacion(_ id: String) {
        let on = e(id)?.estado == "on"
        servicio("automation", on ? "turn_off" : "turn_on", entidad: id)
        registrarCambio("Automatización \(on ? "desactivada" : "activada"): \(e(id)?.nombre ?? id)")
    }

    func ejecutarAutomatizacion(_ id: String) {
        servicio("automation", "trigger", entidad: id, datos: ["skip_condition": true])
        registrarCambio("Automatización ejecutada a mano: \(e(id)?.nombre ?? id)")
    }

    func fijarVariable(_ id: String, _ valor: Any, texto: String) {
        let dom = String(id.split(separator: ".").first ?? "")
        switch dom {
        case "input_boolean": servicio(dom, (valor as? Bool) == true ? "turn_on" : "turn_off", entidad: id)
        case "input_number": servicio(dom, "set_value", entidad: id, datos: ["value": valor])
        case "input_select": servicio(dom, "select_option", entidad: id, datos: ["option": valor])
        case "input_text": servicio(dom, "set_value", entidad: id, datos: ["value": valor])
        default: return
        }
        registrarCambio("\(e(id)?.nombre ?? id) → \(texto)")
    }

    // MARK: estados sueltos (get_states: lo que la app no suscribe, p. ej. todas las automatizaciones)

    struct Estado: Identifiable {
        let id: String
        let estado: String
        let attrs: [String: Any]
        let cambio: Date?
        var nombre: String { attrs["friendly_name"] as? String ?? id }
    }

    func estados(_ dominios: Set<String>) async -> [Estado] {
        let r = (try? await comando(["type": "get_states"])) as? [[String: Any]] ?? []
        return r.compactMap { s in
            guard let id = s["entity_id"] as? String, dominios.contains(String(id.split(separator: ".").first ?? "")) else { return nil }
            return Estado(id: id, estado: s["state"] as? String ?? "", attrs: s["attributes"] as? [String: Any] ?? [:],
                          cambio: (s["last_changed"] as? String).flatMap(Casa.fecha))
        }
    }

    // MARK: etiquetas de área

    /// Pone o quita «Sin pieza» (label `sin_pieza`) a un área: un área con la etiqueta no se vuelve pieza de la app.
    func alternarSinPieza(_ a: Area) async {
        let todas = (try? await comando(["type": "config/label_registry/list"])) as? [[String: Any]] ?? []
        if !todas.contains(where: { $0["label_id"] as? String == "sin_pieza" }) {
            _ = try? await comando(["type": "config/label_registry/create", "name": "Sin pieza", "icon": "mdi:eye-off-outline", "color": "grey"])
        }
        var ls = a.etiquetas
        if ls.contains("sin_pieza") { ls.removeAll { $0 == "sin_pieza" } } else { ls.append("sin_pieza") }
        await actualizarArea(a, etiquetas: ls)
        registrarCambio("Habitación «\(a.nombre)» \(ls.contains("sin_pieza") ? "sin pieza en la app" : "vuelve como pieza")")
    }

    // MARK: registro de cambios

    /// «🛠 Ignacio: <qué>» en la Actividad (pestaña Avisos), para saber quién cambió qué.
    func registrarCambio(_ que: String) {
        servicio("logbook", "log", datos: ["name": "🛠 \(usuario ?? "App")", "message": que, "entity_id": "input_boolean.hogar_avisos"])
    }

    nonisolated static func fecha(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
