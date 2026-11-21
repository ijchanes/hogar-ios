import SwiftUI

/// Dispositivos por tipo (2026-11-15, pedido del dueño: «un clasificador por tipo de dispositivo», en Más). La unidad es el
/// DISPOSITIVO de HA (como Homey), con su entidad principal; lo que no tiene dispositivo y la app conoce (plantas, autos) va
/// como «virtual». Tocar = su tarjeta completa (`DetalleInteligente`); mantener = renombrar, mover de habitación, ficha técnica
/// (solo administrador). Selección múltiple para mover varios a una habitación.
struct DispositivosView: View {
    @Environment(Casa.self) private var casa
    @State private var items: [ItemDispositivo] = []
    @State private var cargando = true

    var body: some View {
        ScrollView {
            if cargando && items.isEmpty {
                ProgressView("Leyendo dispositivos…").padding(.top, 60)
            } else {
                let problemas = items.filter(\.problema)
                VStack(spacing: 14) {
                    // 1.0.1: abre con su cifra, como cada sección
                    let sinPieza = items.filter { $0.area == nil && !$0.virtual }.count
                    Heroe(etiqueta: "Dispositivos", icono: problemas.isEmpty ? "mdi:check-circle" : "mdi:alert-circle",
                          color: problemas.isEmpty ? .hogar("green") : .hogar("red"),
                          cifra: problemas.isEmpty ? "Todo en línea" : problemas.count == 1 ? "1 con problemas" : "\(problemas.count) con problemas",
                          detalle: "\(items.count) en total") {
                        if sinPieza > 0 { Text("\(sinPieza) sin habitación").font(.caption).foregroundStyle(.secondary) }
                    }
                    GrillaFichasLayout(espacio: FilaMedidas.espacio) {
                        ForEach(CategoriaDisp.allCases) { c in
                            let xs = items.filter { $0.categoria == c }
                            if !xs.isEmpty {
                                NavigationLink { ListaDispositivos(titulo: c.nombre, items: xs, recargar: cargar) } label: {
                                    TarjetaCategoria(c: c, total: xs.count, problemas: xs.filter(\.problema).count)
                                }
                                .buttonStyle(.tocable)
                            }
                        }
                    }
                    if !problemas.isEmpty {
                        NavigationLink { ListaDispositivos(titulo: "Con problemas", items: problemas, recargar: cargar) } label: {
                            Label("Ver los \(problemas.count) con problemas", systemImage: "exclamationmark.triangle.fill")
                                .frame(maxWidth: .infinity).padding(12)
                                .background(Color.hogar("red").opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(Color.hogar("red"))
                        }
                        .buttonStyle(.tocable)
                    }
                    // sin señal hace ≥ 7 días en integraciones locales (WiZ, HomeKit, Matter…): ¿retirarlos? (2026-11-21, huerfanos.py)
                    if let r = casa.e("sensor.hogar_retirar"), (r.numero ?? 0) > 0 {
                        NavigationLink { RetirarView() } label: {
                            Label("¿Retirar \(Int(r.numero ?? 0)) sin señal hace más de una semana?", systemImage: "trash.slash")
                                .frame(maxWidth: .infinity).padding(12)
                                .background(Color.hogar("amber").opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(Color.hogar("amber"))
                        }
                        .buttonStyle(.tocable)
                    }
                    // Pilas y Movimiento (2026-11-15): salieron de «Más»; viven aquí
                    HStack(spacing: 10) {
                        NavigationLink { BateriasView() } label: { atajo("Pilas", "battery.50percent", .hogar("green")) }
                        NavigationLink { MovimientoView() } label: { atajo("Últimas detecciones", "figure.walk.motion", .hogar("indigo")) }
                    }
                    .buttonStyle(.tocable)
                    NavigationLink { ListaDispositivos(titulo: "Todos", items: items, recargar: cargar) } label: {
                        Label("Todos, por habitación", systemImage: "list.bullet").frame(maxWidth: .infinity).padding(12)
                            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.tocable)
                }
                .padding()
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Dispositivos")
        .refreshable { await cargar() }
        .task { if items.isEmpty { await cargar() } }
    }

    private func atajo(_ t: String, _ sf: String, _ c: Color) -> some View {
        Label { Text(t).lineLimit(1).minimumScaleFactor(0.85) } icon: { Image(systemName: sf).foregroundStyle(c) }
            .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }

    private func resumen(_ v: String, _ t: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.title2.bold()).foregroundStyle(c).monospacedDigit()
            Text(t).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    func cargar() async {
        cargando = true
        items = await ItemDispositivo.leer(casa)
        cargando = false
    }
}

struct TarjetaCategoria: View {
    let c: CategoriaDisp
    let total, problemas: Int

    var body: some View {
        // 1.0.1: la fila de toda la app (círculo tenue, nombre / cuántos; los problemas con ⚠ en rojo, corto)
        HStack(spacing: FilaMedidas.espacio) {
            CirculoFila(icono: c.icono, color: c.color)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.nombre).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.85)
                HStack(spacing: 4) {
                    Text("\(total)").foregroundStyle(.secondary)
                    if problemas > 0 { Text("· ⚠ \(problemas)").foregroundStyle(Color.hogar("red")) }
                }
                .font(.caption).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: FilaMedidas.contenido)
        .padding(.horizontal, FilaMedidas.margenH).padding(.vertical, FilaMedidas.margenV)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous))
    }
}

// MARK: lista

struct ListaDispositivos: View {
    @Environment(Casa.self) private var casa
    let titulo: String
    let items: [ItemDispositivo]
    var recargar: () async -> Void
    @State private var filtro = 0
    @State private var buscar = ""
    @State private var seleccion = Set<String>()
    @State private var seleccionando = false

    private var visibles: [ItemDispositivo] {
        items.filter { i in
            (filtro == 0 || (filtro == 1 && i.problema) || (filtro == 2 && i.area == nil && !i.virtual))
                && (buscar.isEmpty || i.nombre.localizedCaseInsensitiveContains(buscar) || (i.areaNombre ?? "").localizedCaseInsensitiveContains(buscar))
        }
    }

    var body: some View {
        let grupos = Dictionary(grouping: visibles) { $0.areaNombre ?? "Sin habitación" }
        List(selection: seleccionando ? $seleccion : .constant(Set<String>())) {
            Section {
                Picker("Filtro", selection: $filtro) {
                    Text("Todos").tag(0); Text("Con problemas").tag(1); Text("Sin habitación").tag(2)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            ForEach(grupos.keys.sorted { ($0 == "Sin habitación" ? 1 : 0, $0) < ($1 == "Sin habitación" ? 1 : 0, $1) }, id: \.self) { g in
                Section(g) {
                    ForEach(grupos[g]!.sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }) { i in
                        FilaDispositivo(i: i, recargar: recargar).tag(i.id)
                    }
                }
            }
        }
        .environment(\.editMode, .constant(seleccionando ? .active : .inactive))
        .searchable(text: $buscar, prompt: "Buscar por nombre o habitación")
        .navigationTitle(titulo)
        .refreshable { await recargar() }
        .toolbar {
            if casa.esAdmin {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(seleccionando ? "Listo" : "Seleccionar") { seleccionando.toggle(); seleccion = [] }
                }
                if seleccionando && !seleccion.isEmpty {
                    ToolbarItem(placement: .bottomBar) {
                        Menu("Mover \(seleccion.count) a…") {
                            ForEach(casa.areasHA, id: \.id) { a in
                                Button(a.nombre) { mover(a.id) }
                            }
                            Button("Sin habitación", role: .destructive) { mover(nil) }
                        }
                    }
                }
            }
        }
    }

    private func mover(_ area: String?) {
        let xs = items.filter { seleccion.contains($0.id) }.compactMap(\.dispositivo)
        Task {
            for d in xs { await casa.actualizarDispositivo(d, area: .some(area)) }
            seleccion = []; seleccionando = false
            await recargar()
        }
    }
}

struct FilaDispositivo: View {
    @Environment(Casa.self) private var casa
    let i: ItemDispositivo
    var recargar: () async -> Void

    var body: some View {
        Button { abrir() } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    Icono(nombre: i.icono, tam: 20).foregroundStyle(i.categoria.color)
                        .frame(width: 34, height: 34).background(i.categoria.color.opacity(0.14), in: Circle())
                    Circle().fill(i.salud).frame(width: 9, height: 9)
                        .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.nombre).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                    Text(i.estado).font(.caption).foregroundStyle(i.caido ? Color.hogar("red") : .secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let b = i.bateria {
                    Label("\(Int(b)) %", systemImage: b <= 20 ? "battery.25percent" : "battery.75percent")
                        .labelStyle(.titleAndIcon).font(.caption2)
                        .foregroundStyle(b <= 20 ? Color.hogar("red") : .secondary)
                }
            }
        }
        .buttonStyle(.tocable)
        .contextMenu {
            Button("Abrir", systemImage: "rectangle.portrait.and.arrow.right") { abrir() }
            if let d = i.dispositivo {
                Button("Ficha técnica", systemImage: "info.circle") {
                    Presentador.hoja(casa) { FichaDispositivo(d: d, entidades: i.entidades, principal: i.principal) }
                }
                if casa.esAdmin {
                    Button("Renombrar", systemImage: "pencil") { renombrar(d) }
                    Menu("Mover a…") {
                        ForEach(casa.areasHA, id: \.id) { a in
                            Button(a.nombre) { Task { await casa.actualizarDispositivo(d, area: .some(a.id)); await recargar() } }
                        }
                    }
                }
            }
        }
    }

    private func abrir() {
        guard let p = i.principal else { return }
        Presentador.hoja(casa) { DetalleInteligente(entidad: p) }
    }

    private func renombrar(_ d: Casa.Dispositivo) {
        let a = UIAlertController(title: "Renombrar dispositivo", message: d.nombreOriginal, preferredStyle: .alert)
        a.addTextField { $0.text = d.nombre; $0.clearButtonMode = .whileEditing; $0.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        a.addAction(UIAlertAction(title: "Nombre original", style: .default) { _ in
            Task { await casa.actualizarDispositivo(d, nombre: .some(nil)); await recargar() }
        })
        a.addAction(UIAlertAction(title: "Guardar", style: .default) { _ in
            let n = a.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            if !n.isEmpty { Task { await casa.actualizarDispositivo(d, nombre: .some(n)); await recargar() } }
        })
        Presentador.arriba()?.present(a, animated: true)
    }
}

/// Ficha técnica: integración, modelo, firmware, habitación y todas sus entidades con su estado.
struct FichaDispositivo: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let d: Casa.Dispositivo
    let entidades: [(id: String, estado: String)]
    let principal: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    fila("Habitación", d.area.flatMap { id in casa.areasHA.first { $0.id == id }?.nombre } ?? "Sin habitación")
                    fila("Integración", d.integracion ?? "–")
                    fila("Fabricante", d.fabricante ?? "–")
                    fila("Modelo", d.modelo ?? "–")
                    if let f = d.firmware { fila("Firmware", f) }
                    if d.nombre != d.nombreOriginal { fila("Nombre original", d.nombreOriginal) }
                }
                if let p = principal {
                    Section { Button("Abrir sus controles") { cerrar(); Presentador.hoja(casa) { DetalleInteligente(entidad: p) } } }
                }
                Section("Entidades (\(entidades.count))") {
                    ForEach(entidades, id: \.id) { e in
                        Button { Presentador.hoja(casa) { DetalleInteligente(entidad: e.id) } } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(casa.registro[e.id]?.nombre ?? e.id.split(separator: ".").last.map(String.init) ?? e.id).font(.footnote)
                                    Text(e.id).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(e.estado).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle(d.nombre).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
    }

    private func fila(_ t: String, _ v: String) -> some View {
        HStack { Text(t); Spacer(); Text(v).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
    }
}

// MARK: clasificación

enum CategoriaDisp: String, CaseIterable, Identifiable {
    case luces, enchufes, clima, aperturas, presencia, seguridad, ambiente, energia, multimedia, camaras, plantas, autos,
         aspiradoras, red, otros
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .luces: "Luces"
        case .enchufes: "Enchufes"
        case .clima: "Clima"
        case .aperturas: "Puertas y ventanas"
        case .presencia: "Movimiento"
        case .seguridad: "Seguridad"
        case .ambiente: "Ambiente"
        case .energia: "Medidores"
        case .multimedia: "Música y TV"
        case .camaras: "Cámaras y timbre"
        case .plantas: "Plantas"
        case .autos: "Autos"
        case .aspiradoras: "Aspiradoras"
        case .red: "Red y servidores"
        case .otros: "Otros"
        }
    }
    var icono: String {
        switch self {
        case .luces: "mdi:lightbulb-group"
        case .enchufes: "mdi:power-socket-eu"
        case .clima: "mdi:thermostat"
        case .aperturas: "mdi:door-open"
        case .presencia: "mdi:motion-sensor"
        case .seguridad: "mdi:shield-home"
        case .ambiente: "mdi:molecule-co2"
        case .energia: "mdi:lightning-bolt"
        case .multimedia: "mdi:speaker"
        case .camaras: "mdi:cctv"
        case .plantas: "mdi:sprout"
        case .autos: "mdi:car"
        case .aspiradoras: "mdi:robot-vacuum"
        case .red: "mdi:server-network"
        case .otros: "mdi:dots-horizontal-circle-outline"
        }
    }
    var color: Color {
        switch self {
        case .luces: .hogar("amber")
        case .enchufes: .hogar("orange")
        case .clima: .hogar("teal")
        case .aperturas: .hogar("blue")
        case .presencia: .hogar("indigo")
        case .seguridad: .hogar("red")
        case .ambiente: .hogar("green")
        case .energia: .hogar("#FFB300")
        case .multimedia: .hogar("purple")
        case .camaras: .hogar("#5E5CE6")
        case .plantas: .hogar("green")
        case .autos: .hogar("blue")
        case .aspiradoras: .hogar("teal")
        case .red: .hogar("indigo")
        case .otros: .gray
        }
    }
}

struct ItemDispositivo: Identifiable {
    let id: String
    let nombre: String
    let categoria: CategoriaDisp
    let icono: String
    let principal: String?
    let area: String?
    let areaNombre: String?
    let estado: String
    let caido: Bool
    let bateria: Double?
    let atencion: Bool
    let virtual: Bool
    let dispositivo: Casa.Dispositivo?
    let entidades: [(id: String, estado: String)]

    var problema: Bool { caido || (bateria ?? 100) <= 20 }
    var salud: Color { caido ? .hogar("red") : problema || atencion ? .hogar("amber") : .hogar("green") }

    static let prioridad = ["light", "climate", "humidifier", "fan", "media_player", "vacuum", "camera", "alarm_control_panel", "valve",
                            "lock", "cover", "switch", "binary_sensor", "sensor", "device_tracker", "event", "update"]
    static let integracionesRed = ["unifi", "truenas_ce", "glances", "beszel", "system_monitor", "uptime_kuma", "speedtestdotnet", "mqtt"]

    @MainActor
    static func leer(_ casa: Casa) async -> [ItemDispositivo] {
        await casa.cargarRegistro()
        let devs = await casa.dispositivos()
        let crudo = (try? await casa.comando(["type": "get_states"])) as? [[String: Any]] ?? []
        var st: [String: (String, [String: Any])] = [:]
        for s in crudo { if let id = s["entity_id"] as? String { st[id] = (s["state"] as? String ?? "", s["attributes"] as? [String: Any] ?? [:]) } }
        var porDev: [String: [String]] = [:]
        for (id, r) in casa.registro { if let d = r.dispositivo { porDev[d, default: []].append(id) } }
        let areaNom = Dictionary(casa.areasHA.map { ($0.id, $0.nombre) }, uniquingKeysWith: { a, _ in a })
        var out: [ItemDispositivo] = []
        let plantas = Set((casa.manifiesto?.plantas ?? []).flatMap { [$0.e, $0.suelo, $0.temp, $0.hum, $0.bateria] })
        // fuera: clientes de UniFi (celulares y notebooks de paso: sin modelo; los equipos de red sí lo tienen) y sesiones de
        // Plex (un media_player por cliente que reprodujo alguna vez): no son aparatos de la casa (mismo criterio que
        // sensor.hogar_dispositivos_caidos)
        for d in devs where !d.servicio && !(d.dominio == "unifi" && (d.modelo ?? "").isEmpty) && !(d.dominio == "plex" && d.nombre.hasPrefix("Plex (")) {
            let ents = (porDev[d.id] ?? []).filter { st[$0] != nil }.sorted()
            guard !ents.isEmpty, !ents.contains(where: plantas.contains) else { continue }
            let utiles = ents.filter { !(casa.registro[$0]?.categoria ?? false) && !(casa.registro[$0]?.oculta ?? false) }
            let base = utiles.isEmpty ? ents : utiles
            let principal = prioridad.lazy.compactMap { dom in base.first { $0.hasPrefix(dom + ".") } }.first ?? base.first
            let (estado, attrs) = principal.flatMap { st[$0] } ?? ("", [:])
            let caido = ents.allSatisfy { ["unavailable", "unknown"].contains(st[$0]?.0 ?? "") } && ents.contains { st[$0]?.0 == "unavailable" }
            let bat = ents.first { st[$0]?.1["device_class"] as? String == "battery" && $0.hasPrefix("sensor.") }.flatMap { Double(st[$0]?.0 ?? "") }
            let cat = categoria(principal ?? "", attrs, d)
            let area = d.area ?? principal.flatMap { casa.area($0) }
            out.append(ItemDispositivo(id: d.id, nombre: d.nombre, categoria: cat, icono: principal.map { casa.registro[$0]?.icono ?? (attrs["icon"] as? String) ?? cat.icono } ?? cat.icono,
                                       principal: principal, area: area, areaNombre: area.flatMap { areaNom[$0] },
                                       estado: caido ? "Sin respuesta" : texto(principal ?? "", estado, attrs),
                                       caido: caido, bateria: bat,
                                       atencion: cat == .aperturas && estado == "on", virtual: false, dispositivo: d,
                                       entidades: ents.map { ($0, st[$0]?.0 ?? "") }))
        }
        for p in casa.manifiesto?.plantas ?? [] {
            let (e, a) = st[p.e] ?? ("", [:])
            out.append(ItemDispositivo(id: p.e, nombre: p.nombre, categoria: .plantas, icono: p.icono, principal: p.e,
                                       area: casa.area(p.e), areaNombre: casa.area(p.e).flatMap { areaNom[$0] },
                                       estado: a["texto"] as? String ?? e, caido: e == "sin_senal", bateria: Double(st[p.bateria]?.0 ?? ""),
                                       atencion: e == "regar" || e == "exceso", virtual: true, dispositivo: nil,
                                       entidades: [p.e, p.suelo, p.temp, p.hum, p.bateria].map { ($0, st[$0]?.0 ?? "") }))
        }
        for a in casa.autos {
            let id = a.ubicacion ?? a.carga ?? ""
            guard !id.isEmpty else { continue }
            let marcha = st[a.en_linea ?? ""]?.0 == "on"
            out.append(ItemDispositivo(id: "auto-\(a.id ?? id)", nombre: a.nombre, categoria: .autos, icono: "mdi:car", principal: id,
                                       area: nil, areaNombre: "Autos", estado: marcha ? "En marcha" : "Estacionado", caido: false,
                                       bateria: nil, atencion: false, virtual: true, dispositivo: nil, entidades: []))
        }
        return out
    }

    static func categoria(_ id: String, _ a: [String: Any], _ d: Casa.Dispositivo) -> CategoriaDisp {
        let dom = id.split(separator: ".").first.map(String.init) ?? ""
        let dc = a["device_class"] as? String ?? ""
        switch dom {
        case "light": return .luces
        case "switch": return .enchufes
        case "climate", "humidifier", "fan", "water_heater": return .clima
        case "media_player", "remote": return .multimedia
        case "camera": return .camaras
        case "vacuum", "lawn_mower": return .aspiradoras
        case "alarm_control_panel", "valve", "siren", "lock": return .seguridad
        case "cover": return .aperturas
        case "binary_sensor":
            if ["door", "window", "opening", "garage_door"].contains(dc) { return .aperturas }
            if ["motion", "occupancy", "presence"].contains(dc) { return .presencia }
            if ["smoke", "carbon_monoxide", "moisture", "gas", "safety", "tamper", "vibration", "heat", "problem"].contains(dc) { return .seguridad }
        case "sensor":
            if ["power", "energy", "voltage", "current", "apparent_power", "power_factor"].contains(dc) { return .energia }
            if ["temperature", "humidity", "carbon_dioxide", "pm25", "pm10", "volatile_organic_compounds", "illuminance", "pressure",
                "atmospheric_pressure", "aqi", "moisture", "sound_pressure"].contains(dc) { return .ambiente }
        case "event": if dc == "doorbell" { return .camaras }
        default: break
        }
        if let p = d.integracion?.lowercased(), integracionesRed.contains(where: { p.contains($0.replacingOccurrences(of: "_", with: " ")) || p.contains($0) }) {
            return .red
        }
        let fab = (d.fabricante ?? "").lowercased()
        if ["ubiquiti", "truenas", "synology", "orico"].contains(where: fab.contains) { return .red }
        return .otros
    }

    static func texto(_ id: String, _ s: String, _ a: [String: Any]) -> String {
        let dom = id.split(separator: ".").first.map(String.init) ?? ""
        let dc = a["device_class"] as? String ?? ""
        if s == "unavailable" { return "Sin respuesta" }
        if s == "unknown" { return "Sin dato" }
        switch dom {
        case "light":
            if s == "on", let b = a["brightness"] as? Double { return "Encendida · \(Int((b / 255 * 100).rounded())) %" }
            return s == "on" ? "Encendida" : "Apagada"
        case "switch", "fan", "humidifier": return s == "on" ? "Encendido" : "Apagado"
        case "climate":
            let modos = ["off": "Apagado", "heat": "Calor", "cool": "Frío", "auto": "Automático", "heat_cool": "Automático", "dry": "Seco", "fan_only": "Ventilador"]
            let t = (a["current_temperature"] as? Double).map { " · \(Fmt.num($0, 1))°" } ?? ""
            return (modos[s] ?? s) + t
        case "media_player":
            return ["playing": "Sonando", "paused": "En pausa", "idle": "En espera", "standby": "En espera", "off": "Apagado", "on": "Encendido"][s] ?? s
        case "vacuum":
            return ["cleaning": "Limpiando", "docked": "En la base", "returning": "Volviendo", "idle": "En pausa", "paused": "En pausa", "error": "Error"][s] ?? s
        case "camera": return "En línea"
        case "valve": return ["open": "Abierta", "closed": "Cerrada", "opening": "Abriendo", "closing": "Cerrando"][s] ?? s
        case "alarm_control_panel":
            return ["disarmed": "Desarmada", "armed_away": "Armada (fuera)", "armed_home": "Armada (en casa)", "armed_night": "Armada (noche)", "triggered": "¡Disparada!"][s] ?? s
        case "binary_sensor":
            if ["door", "window", "opening", "garage_door"].contains(dc) { return s == "on" ? "Abierta" : "Cerrada" }
            if ["motion", "occupancy", "presence"].contains(dc) { return s == "on" ? "Detecta" : "Sin movimiento" }
            if ["smoke", "carbon_monoxide", "moisture", "gas", "heat"].contains(dc) { return s == "on" ? "¡Alerta!" : "Todo bien" }
            if dc == "connectivity" { return s == "on" ? "Conectado" : "Desconectado" }
            return s == "on" ? "Activo" : "Inactivo"
        case "sensor":
            if let v = Double(s) { return "\(Fmt.num(v, abs(v) < 10 ? 1 : 0)) \(a["unit_of_measurement"] as? String ?? "")".trimmingCharacters(in: .whitespaces) }
            return s
        case "device_tracker": return s == "home" ? "En casa" : s == "not_home" ? "Fuera" : s
        default: return s
        }
    }
}


/// Dispositivos que su integración local ya no informa hace ≥ 7 días (sensor.hogar_retirar de ha_automations/huerfanos.py).
/// Las integraciones de controlador (UniFi, Protect, TrueNAS…) se limpian solas de noche; las locales (WiZ, HomeKit, Matter…)
/// pueden ser un equipo apagado o cortado en la pared: se retiran solo si el usuario confirma.
struct RetirarView: View {
    @Environment(Casa.self) private var casa
    @State private var hechos: Set<String> = []

    var body: some View {
        let l = ((casa.e("sensor.hogar_retirar")?.attrs["dispositivos"] as? [[String: Any]]) ?? [])
            .filter { (($0["dias"] as? NSNumber)?.doubleValue ?? 0) >= 7 && !hechos.contains($0["id"] as? String ?? "") }
        List {
            Section {
                ForEach(l.indices, id: \.self) { i in
                    let d = l[i]
                    let nombre = d["nombre"] as? String ?? "–"
                    let dias = Int((d["dias"] as? NSNumber)?.doubleValue ?? 0)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(nombre)
                            Text([d["integracion"] as? String, d["area"] as? String, "sin señal hace \(dias) días"]
                                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Retirar", role: .destructive) {
                            Presentador.confirmar("¿Retirar \(nombre)?",
                                                  "Se borra de Home Assistant y de la app. Si el equipo vuelve a conectarse, la integración lo agrega de nuevo.",
                                                  boton: "Retirar") { Task { await retirar(d) } }
                        }
                        .buttonStyle(.bordered).tint(.red)
                    }
                }
            } footer: {
                NotaInfo(texto: "Equipos que su integración dejó de informar hace más de una semana. Puede ser algo que sacaste o un equipo apagado desde la pared: revisa antes de retirarlo.")
            }
        }
        .navigationTitle("¿Retirar?")
        .overlay { if l.isEmpty { ContentUnavailableView("Nada por retirar", systemImage: "checkmark.circle") } }
    }

    private func retirar(_ d: [String: Any]) async {
        guard let id = d["id"] as? String else { return }
        for e in (d["entidades"] as? [String]) ?? [] {
            _ = try? await casa.comando(["type": "config/entity_registry/remove", "entity_id": e])
        }
        if !id.contains("."), let devs = try? await casa.comando(["type": "config/device_registry/list"]) as? [[String: Any]],
           let dv = devs.first(where: { $0["id"] as? String == id }) {
            for c in (dv["config_entries"] as? [String]) ?? [] {
                _ = try? await casa.comando(["type": "config/device_registry/remove_config_entry", "device_id": id, "config_entry_id": c])
            }
        }
        hechos.insert(id)
        casa.registrarCambio("retiró \(d["nombre"] as? String ?? id) (\(d["integracion"] as? String ?? "")): sin señal hace más de una semana")
    }
}
