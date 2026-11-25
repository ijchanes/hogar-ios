import SwiftUI
import CoreLocation
import CoreBluetooth
import UserNotifications

// Más → capa de gestión (2026-11-15, pedido del dueño: «app 360», estilo del «More» de Homey). Tres grupos:
//   La casa (gestión; lo que modifica, solo administrador) · Este iPhone · Ayuda. Toda acción queda en la Actividad («🛠 …»).

/// Fila estilo Homey: ícono blanco sobre un círculo de color + título (+ detalle a la derecha).
struct FilaMas: View {
    let titulo: String
    let icono: String
    let color: Color
    var detalle: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            // 1.7.0: el círculo teñido de toda la app (antes, ícono blanco sobre círculo sólido)
            Icono(nombre: icono, tam: 17).foregroundStyle(color)
                .frame(width: 32, height: 32).background(color.opacity(0.16), in: Circle())
            Text(titulo).foregroundStyle(.primary)
            Spacer()
            if let detalle { Text(detalle).font(.subheadline).foregroundStyle(.secondary) }
        }
        // toda la fila es tocable, no solo el texto (2026-11-15, pedido del dueño)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Los tres grupos de gestión que van bajo la grilla de «Más».
struct GruposGestion: View {
    @Environment(Casa.self) private var casa
    /// secciones que no están en la barra de abajo (sin las que viven dentro de otra: `Pestanas.fueraDeMas`)
    var enLaCasa: [Destino] = []
    var irA: (String) -> Void = { _ in }
    var abrirAjustes: () -> Void

    static let colores = ["camaras": "#5E5CE6", "musica": "purple", "actividad": "blue", "auto": "blue",
                          "noc": "indigo", "seguridad": "red", "clima": "teal", "luces": "amber", "energia": "amber",
                          "homelab": "indigo", "habitaciones": "orange", "inicio": "blue"]

    var body: some View {
        VStack(spacing: 18) {
            presencia
            if !enLaCasa.isEmpty {
                grupo {
                    ForEach(enLaCasa) { d in
                        Button { irA(d.id) } label: { FilaMas(titulo: d.nombre, icono: d.icono, color: .hogar(Self.colores[d.id] ?? "blue")) }
                    }
                }
            }
            grupo {
                NavigationLink { DispositivosView() } label: { FilaMas(titulo: "Dispositivos", icono: "mdi:view-grid-outline", color: .hogar("blue")) }
                if casa.esAdmin {
                    NavigationLink { IntegracionesView() } label: { FilaMas(titulo: "Integraciones", icono: "mdi:puzzle-outline", color: .hogar("purple")) }
                    NavigationLink { AutomatizacionesView() } label: { FilaMas(titulo: "Automatizaciones", icono: "mdi:robot-outline", color: .hogar("indigo")) }
                    NavigationLink { SeguridadAvisosView() } label: { FilaMas(titulo: "Seguridad y avisos", icono: "mdi:bell-ring-outline", color: .hogar("red")) }
                    NavigationLink { VariablesView() } label: { FilaMas(titulo: "Variables", icono: "mdi:tune-variant", color: .hogar("green")) }
                }
                NavigationLink { PantallasView() } label: { FilaMas(titulo: "Pantallas", icono: "mdi:view-dashboard-outline", color: .hogar("blue")) }
                if casa.esAdmin {
                    NavigationLink { FamiliaView() } label: { FilaMas(titulo: "Familia", icono: "mdi:account-group-outline", color: .hogar("orange")) }
                    NavigationLink { RespaldosView() } label: { FilaMas(titulo: "Respaldos", icono: "mdi:backup-restore", color: .hogar("teal")) }
                    NavigationLink { ServidorCasaView() } label: { FilaMas(titulo: "Servidor y habitaciones", icono: "mdi:cog-outline", color: .gray) }
                }
            }
            grupo {
                Button(action: abrirAjustes) { FilaMas(titulo: "Ajustes de este iPhone", icono: "mdi:cellphone-cog", color: .hogar("amber")) }
                NavigationLink { PermisosView() } label: { FilaMas(titulo: "Permisos", icono: "mdi:hand-back-right-outline", color: .hogar("blue")) }
            }
            grupo {
                NavigationLink { DiagnosticoView() } label: { FilaMas(titulo: "Diagnóstico", icono: "mdi:stethoscope", color: .hogar("#5E5CE6")) }
                NavigationLink { NovedadesView() } label: { FilaMas(titulo: "Novedades", icono: "mdi:new-box", color: .hogar("pink")) }
            }
        }
        .buttonStyle(.tocable)
    }

    /// Arriba, como el «Set Home/Away» de Homey: quién está en casa → la hoja de presencia
    @ViewBuilder private var presencia: some View {
        if let pe = casa.e(casa.manifiesto?.resumen.personas) {
            let n = Int(pe.numero ?? 0)
            NavigationLink { PresenciaView() } label: {
                HStack(spacing: 12) {
                    Image(systemName: n > 0 ? "house.fill" : "figure.walk")
                        .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background((n > 0 ? Color.hogar("green") : Color.hogar("indigo")).gradient, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n == 0 ? "Casa vacía" : n == 1 ? "1 persona en casa" : "\(n) personas en casa").font(.headline).foregroundStyle(.primary)
                        Text("Llegadas y salidas por la ubicación de cada teléfono").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.tocable)
        }
    }

    private func grupo<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 0) {
            _VariadicView.Tree(Separadas()) { c() }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Filas con separador entre ellas (como una List agrupada, dentro de un ScrollView).
    struct Separadas: _VariadicView_MultiViewRoot {
        func body(children: _VariadicView.Children) -> some View {
            let ultimo = children.last?.id
            ForEach(children) { ch in
                ch.padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
                if ch.id != ultimo { Divider().padding(.leading, 58) }
            }
        }
    }
}

// MARK: integraciones

struct IntegracionesView: View {
    @Environment(Casa.self) private var casa
    @State private var ints: [Casa.Integracion] = []
    @State private var dispositivos: [String: Int] = [:]
    /// ayudantes creados desde la UI (cada sensor de Powercalc o plantilla es una entrada): van aparte
    static let ayudantes: Set<String> = ["template", "powercalc", "utility_meter", "derivative", "group", "integration", "min_max",
                                          "statistics", "threshold", "trend", "filter", "switch_as_x", "times_of_the_day", "tod",
                                          "history_stats", "random", "counter", "schedule", "generic_thermostat", "generic_hygrostat"]

    struct Grupo: Identifiable {
        let id: String
        let nombre: String
        let entradas: [Casa.Integracion]
        var problemas: Int { entradas.filter { !$0.deshabilitada && $0.estado != "loaded" }.count }
    }

    var body: some View {
        let grupos = Dictionary(grouping: ints, by: \.dominio).map { d, es in
            Grupo(id: d, nombre: Self.conocido(d) ?? (es.count == 1 && !es[0].titulo.isEmpty ? es[0].titulo : Self.nombre(d)), entradas: es)
        }.sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
        let mal = grupos.filter { $0.problemas > 0 }
        let normales = grupos.filter { $0.problemas == 0 && !Self.ayudantes.contains($0.id) }
        let ayud = grupos.filter { $0.problemas == 0 && Self.ayudantes.contains($0.id) }
        List {
            if !mal.isEmpty { Section("Con problemas") { ForEach(mal) { fila($0) } } }
            Section("Funcionando (\(normales.count))") { ForEach(normales) { fila($0) } }
            if !ayud.isEmpty { Section("Ayudantes (\(ayud.reduce(0) { $0 + $1.entradas.count }))") { ForEach(ayud) { fila($0) } } }
        }
        .navigationTitle("Integraciones")
        .task { await cargar() }
        .refreshable { await cargar() }
    }

    static func conocido(_ d: String) -> String? { let n = nombre(d); return n == d.replacingOccurrences(of: "_", with: " ").capitalized ? nil : n }

    static func nombre(_ d: String) -> String {
        ["template": "Plantillas", "powercalc": "Powercalc", "utility_meter": "Contadores", "group": "Grupos", "mqtt": "MQTT",
         "mobile_app": "App de HA (teléfonos)", "esphome": "ESPHome", "matter": "Matter", "unifi": "UniFi Network",
         "unifiprotect": "UniFi Protect", "sonos": "Sonos", "shelly": "Shelly", "apple_tv": "Apple TV y HomePod", "cast": "Google Cast",
         "smartthings": "SmartThings", "netatmo": "Netatmo", "aegis_ajax": "Ajax", "truenas_ce": "TrueNAS", "nut": "UPS (NUT)",
         "met": "Pronóstico (met.no)", "plex": "Plex", "roomba": "Roomba", "xiaomi_miot": "Xiaomi", "ollama": "Ollama",
         "samsungtv": "Samsung TV", "dlna_dmr": "DLNA", "homekit_controller": "HomeKit", "ipp": "Impresoras (IPP)", "brother": "Brother",
         "backup": "Respaldos", "analytics": "Analytics"][d] ?? d.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private func cargar() async {
        ints = await casa.integraciones()
        var n: [String: Int] = [:]
        for d in await casa.dispositivos() { for e in d.entradas { n[e, default: 0] += 1 } }
        dispositivos = n
    }

    private func fila(_ g: Grupo) -> some View {
        let nd = g.entradas.reduce(0) { $0 + (dispositivos[$1.id] ?? 0) }
        let off = g.entradas.allSatisfy(\.deshabilitada)
        return NavigationLink { EntradasIntegracion(grupo: g, dispositivos: dispositivos, recargar: cargar) } label: {
            HStack {
                Circle().fill(off ? Color.gray : g.problemas > 0 ? Color.hogar("red") : Color.hogar("green")).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.nombre).lineLimit(1)
                    Text([g.entradas.count > 1 ? "\(g.entradas.count) entradas" : nil, nd > 0 ? "\(nd) dispositivos" : nil,
                          g.problemas > 0 ? "\(g.problemas) con error" : nil, off ? "deshabilitada" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(g.problemas > 0 ? Color.hogar("red") : .secondary)
                }
            }
        }
    }
}

struct EntradasIntegracion: View {
    @Environment(Casa.self) private var casa
    let grupo: IntegracionesView.Grupo
    let dispositivos: [String: Int]
    var recargar: () async -> Void

    var body: some View {
        List {
            ForEach(grupo.entradas.sorted { $0.titulo < $1.titulo }) { i in
                let ok = i.estado == "loaded"
                HStack {
                    Circle().fill(i.deshabilitada ? Color.gray : ok ? Color.hogar("green") : Color.hogar("red")).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.titulo.isEmpty ? i.dominio : i.titulo)
                        Text([dispositivos[i.id].map { "\($0) dispositivos" }, i.deshabilitada ? "deshabilitada" : ok ? nil : (i.razon ?? Self.estado(i.estado))]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(ok || i.deshabilitada ? Color.secondary : Color.hogar("red"))
                    }
                    Spacer()
                    if !i.deshabilitada {
                        Button("Recargar") { Task { await casa.recargarIntegracion(i); try? await Task.sleep(for: .seconds(3)); await recargar() } }
                            .botonVidrio().controlSize(.small)
                    }
                }
            }
        }
        .navigationTitle(grupo.nombre)
    }

    static func estado(_ s: String) -> String {
        ["setup_error": "Error al iniciar", "setup_retry": "Reintentando", "not_loaded": "Sin cargar", "failed_unload": "Error al descargar",
         "migration_error": "Error de migración"][s] ?? s
    }
}

// MARK: automatizaciones

struct AutomatizacionesView: View {
    @Environment(Casa.self) private var casa
    @State private var autos: [Casa.Estado] = []
    @State private var flujos: [Casa.Estado] = []
    @State private var buscar = ""

    var body: some View {
        List {
            if !flujos.isEmpty && buscar.isEmpty {
                Section("Flujos (un toque los ejecuta)") {
                    ForEach(flujos) { f in
                        Button { casa.servicio("script", "turn_on", entidad: f.id); casa.registrarCambio("Flujo ejecutado: \(f.nombre)") } label: {
                            Label(f.nombre, systemImage: "play.circle.fill")
                        }
                    }
                }
            }
            let xs = autos.filter { buscar.isEmpty || $0.nombre.localizedCaseInsensitiveContains(buscar) }
            Section("Automatizaciones (\(xs.filter { $0.estado == "on" }.count) activas de \(xs.count))") {
                ForEach(xs) { a in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.nombre).lineLimit(2)
                            Text(ultima(a)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { a.estado == "on" }, set: { _ in
                            casa.alternarAutomatizacion(a.id)
                            Task { try? await Task.sleep(for: .seconds(1)); await cargar() }
                        }))
                        .labelsHidden()
                    }
                    .contextMenu {
                        Button("Ejecutar ahora", systemImage: "play") { casa.ejecutarAutomatizacion(a.id) }
                    }
                }
            }
        }
        .searchable(text: $buscar, prompt: "Buscar")
        .navigationTitle("Automatizaciones")
        .task { await cargar() }
        .refreshable { await cargar() }
    }

    private func cargar() async {
        let xs = await casa.estados(["automation", "script"])
        autos = xs.filter { $0.id.hasPrefix("automation.") }.sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
        flujos = xs.filter { $0.id.hasPrefix("script.flujo_") }.sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
    }

    private func ultima(_ a: Casa.Estado) -> String {
        guard let s = a.attrs["last_triggered"] as? String, let f = Casa.fecha(s) else { return a.estado == "on" ? "Activa · nunca corrió" : "Desactivada" }
        return (a.estado == "on" ? "Activa" : "Desactivada") + " · corrió " + f.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }
}

// MARK: seguridad y avisos

struct SeguridadAvisosView: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        let cats = casa.manifiesto?.avisos ?? []
        let push = cats.filter { (casa.e($0.e)?.estado ?? ($0.def ? "on" : "off")) == "on" }.count
        List {
            Section {
                NavigationLink { SeguridadView() } label: { FilaMas(titulo: "Alarma, agua, detectores y cámaras", icono: "mdi:shield-home", color: .hogar("green")) }
            }
            Section {
                ForEach(cats) { c in
                    let on = (casa.e(c.e)?.estado ?? (c.def ? "on" : "off")) == "on"
                    Toggle(isOn: Binding(get: { on }, set: { v in casa.fijarVariable(c.e, v, texto: v ? "push al iPhone" : "solo Actividad") })) {
                        HStack(spacing: 12) {
                            Icono(nombre: c.icono, tam: 20).foregroundStyle(on ? Color.hogar("blue") : .secondary).frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(c.nombre)
                                    if on != c.def { Text("cambiado").font(.caption2).padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Color.hogar("amber").opacity(0.2), in: Capsule()).foregroundStyle(Color.hogar("amber")) }
                                }
                                Text(c.desc).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(!casa.esAdmin)
                }
            } header: {
                Text("Llega al iPhone (\(push) de \(cats.count))")
            } footer: {
                NotaInfo(texto: "Encendido = push a la app; apagado = solo en Actividad → Avisos, con el mismo título y texto. Se aplica al instante, en los dos sentidos. Nunca alertas críticas de iOS.")
            }
            if cats.contains(where: { (casa.e($0.e)?.estado ?? ($0.def ? "on" : "off")) == "on" ? !$0.def : $0.def }) && casa.esAdmin {
                Section {
                    Button("Volver a la política original") {
                        for c in cats { casa.fijarVariable(c.e, c.def, texto: c.def ? "push al iPhone" : "solo Actividad") }
                    }
                }
            }
        }
        .navigationTitle("Seguridad y avisos")
        .task { await casa.suscribirExtra(cats.map(\.e)) }
    }
}

// MARK: variables

struct VariablesView: View {
    @Environment(Casa.self) private var casa
    @State private var xs: [Casa.Estado] = []
    @State private var buscar = ""
    /// helpers internos del Hogar que no son ajustes de la casa
    static let internos = ["input_number.hogar_orden_", "input_text.hogar_secciones_", "input_boolean.hogar_avisos", "input_boolean.avisos_push_"]

    var body: some View {
        let ys = xs.filter { buscar.isEmpty || $0.nombre.localizedCaseInsensitiveContains(buscar) }
        List {
            seccion("Interruptores", ys.filter { $0.id.hasPrefix("input_boolean.") })
            seccion("Números", ys.filter { $0.id.hasPrefix("input_number.") })
            seccion("Opciones", ys.filter { $0.id.hasPrefix("input_select.") })
            seccion("Textos", ys.filter { $0.id.hasPrefix("input_text.") })
        }
        .searchable(text: $buscar, prompt: "Buscar")
        .navigationTitle("Variables")
        .task { await cargar() }
        .refreshable { await cargar() }
    }

    private func cargar() async {
        xs = await casa.estados(["input_boolean", "input_number", "input_select", "input_text"])
            .filter { v in !Self.internos.contains { v.id.hasPrefix($0) } }
            .sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
    }

    @ViewBuilder private func seccion(_ t: String, _ vs: [Casa.Estado]) -> some View {
        if !vs.isEmpty { Section(t) { ForEach(vs) { FilaVariable(v: $0, alCambiar: { Task { try? await Task.sleep(for: .seconds(1)); await cargar() } }) } } }
    }
}

struct FilaVariable: View {
    @Environment(Casa.self) private var casa
    let v: Casa.Estado
    var alCambiar: () -> Void

    var body: some View {
        let dom = v.id.split(separator: ".").first ?? ""
        switch dom {
        case "input_boolean":
            Toggle(v.nombre, isOn: Binding(get: { v.estado == "on" }, set: { casa.fijarVariable(v.id, $0, texto: $0 ? "Sí" : "No"); alCambiar() }))
        case "input_number":
            let paso = (v.attrs["step"] as? Double) ?? 1, mn = (v.attrs["min"] as? Double) ?? 0, mx = (v.attrs["max"] as? Double) ?? 100
            let x = Double(v.estado) ?? mn
            let u = v.attrs["unit_of_measurement"] as? String ?? ""
            Stepper(value: Binding(get: { x }, set: { n in casa.fijarVariable(v.id, n, texto: "\(Fmt.num(n, paso < 1 ? 1 : 0)) \(u)"); alCambiar() }),
                    in: mn...max(mx, mn + paso), step: paso) {
                VStack(alignment: .leading) {
                    Text(v.nombre).lineLimit(2)
                    Text("\(Fmt.num(x, paso < 1 ? 1 : 0)) \(u)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        case "input_select":
            Picker(v.nombre, selection: Binding(get: { v.estado }, set: { casa.fijarVariable(v.id, $0, texto: $0); alCambiar() })) {
                ForEach((v.attrs["options"] as? [String]) ?? [], id: \.self) { Text($0).tag($0) }
            }
        default:
            Button { editar() } label: {
                HStack { Text(v.nombre); Spacer(); Text(v.estado).foregroundStyle(.secondary).lineLimit(1) }
            }
            .foregroundStyle(.primary)
        }
    }

    private func editar() {
        let a = UIAlertController(title: v.nombre, message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = v.estado }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        a.addAction(UIAlertAction(title: "Guardar", style: .default) { _ in
            let t = a.textFields?.first?.text ?? ""
            casa.fijarVariable(v.id, t, texto: t); alCambiar()
        })
        Presentador.arriba()?.present(a, animated: true)
    }
}

// MARK: pantallas

struct PantallasView: View {
    var body: some View {
        List {
            Section {
                NavigationLink { EditarCajonView() } label: { FilaMas(titulo: "Menú de abajo", icono: "mdi:dock-bottom", color: .hogar("blue")) }
                if UIDevice.current.userInterfaceIdiom == .pad {
                    NavigationLink { AjustesPared() } label: { FilaMas(titulo: "Panel de pared", icono: "mdi:tablet", color: .hogar("indigo")) }
                }
            } footer: {
                NotaInfo(texto: "El orden de los bloques del Inicio y de las secciones de Piezas se cambia en cada pantalla con «Personalizar» / «Ordenar». Lo escondido con «Esconder» vuelve en Ajustes de este iPhone → Escondidos.")
            }
        }
        .navigationTitle("Pantallas")
    }
}

// MARK: familia

struct FamiliaView: View {
    @Environment(Casa.self) private var casa
    @State private var personas: [Casa.Estado] = []
    @State private var usuarios: [Casa.Usuario] = []

    var body: some View {
        List {
            Section("Personas") {
                ForEach(personas) { p in
                    HStack(spacing: 12) {
                        Group {
                            if let f = p.attrs["entity_picture"] as? String { ImagenHA(ruta: f) } else { Color.hogar("indigo") }
                        }
                        .frame(width: 36, height: 36).clipShape(Circle())
                        VStack(alignment: .leading) {
                            Text(p.nombre)
                            Text(p.estado == "home" ? "En casa" : p.estado == "not_home" ? "Fuera" : p.estado.capitalized)
                                .font(.caption).foregroundStyle(p.estado == "home" ? Color.hogar("green") : .secondary)
                        }
                        Spacer()
                        if let c = p.cambio { Text(c.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(.secondary) }
                    }
                }
            }
            Section {
                ForEach(usuarios) { u in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(u.nombre)
                            Text([u.usuario, u.admin ? "Administrador" : "Usuario", u.local ? "solo en casa" : nil, u.activo ? nil : "desactivado"]
                                    .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if u.admin { Image(systemName: "crown.fill").foregroundStyle(Color.hogar("amber")) }
                    }
                }
            } header: { Text("Usuarios de Home Assistant") } footer: {
                NotaInfo(texto: "La gestión de la casa en la app es solo para administradores. Crear usuarios o cambiar su rol sigue en Home Assistant (Ajustes → Personas).")
            }
        }
        .navigationTitle("Familia")
        .task {
            personas = await casa.estados(["person"]).sorted { $0.nombre < $1.nombre }
            usuarios = await casa.usuarios()
        }
    }
}

// MARK: respaldos

struct RespaldosView: View {
    @Environment(Casa.self) private var casa
    @State private var lista: [Casa.Respaldo] = []
    @State private var ultimo: Date?
    @State private var fallo = false
    @State private var enviado = false

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: fallo ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                        .foregroundStyle(fallo ? Color.hogar("red") : Color.hogar("green")).font(.title2)
                    VStack(alignment: .leading) {
                        Text(fallo ? "El último respaldo automático falló" : "Respaldos al día").font(.headline)
                        Text(ultimo.map { "Último: \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Sin respaldos").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button(enviado ? "Respaldo en curso…" : "Respaldar ahora") {
                    Presentador.confirmar("Respaldar ahora", "Crea un respaldo completo con la configuración automática (local + NAS).", boton: "Respaldar") {
                        Task { enviado = await casa.respaldarAhora() }
                    }
                }
                .disabled(enviado)
            } footer: {
                NotaInfo(texto: "Diario y cifrado: 3 copias en HA y 14 en el NAS; el NAS sube la carpeta a Google Drive a las 05:40.")
            }
            Section("Respaldos (\(lista.count))") {
                ForEach(lista) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.fecha?.formatted(date: .abbreviated, time: .shortened) ?? r.nombre)
                        Text("\(Fmt.num(r.tamanoMB, 0)) MB · \(r.lugares.joined(separator: ", "))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Respaldos")
        .task { await cargar() }
        .refreshable { await cargar() }
    }

    private func cargar() async {
        let r = await casa.respaldos()
        lista = r.lista; ultimo = r.ultimo; fallo = r.fallo
    }
}

// MARK: servidor

struct ServidorCasaView: View {
    @Environment(Casa.self) private var casa
    @State private var version: String?
    @State private var cpu: Double?
    @State private var ram: Double?
    @State private var disco: (Double, Double)?
    @State private var updates: [Casa.Estado] = []
    @State private var reparaciones: [Casa.Reparacion] = []
    @State private var errores: [Casa.ErrorLog] = []

    var body: some View {
        List {
            Section("Salud") {
                dato("Versión", version.map { "Home Assistant \($0)" } ?? "–")
                dato("CPU", cpu.map { "\(Fmt.num($0, 1)) %" } ?? "–")
                dato("Memoria", ram.map { "\(Fmt.num($0, 1)) %" } ?? "–")
                if let (u, t) = disco { dato("Disco", "\(Fmt.num(u, 1)) de \(Fmt.num(t, 0)) GB") }
            }
            Section {
                NavigationLink { HabitacionesGestion() } label: { FilaMas(titulo: "Habitaciones", icono: "mdi:floor-plan", color: .hogar("orange"), detalle: "\(casa.areasHA.count)") }
            } footer: { NotaInfo(texto: "Un área nueva aparece como pieza en la app en unos 5 minutos; renombrar un área renombra su pieza.") }
            Section("Actualizaciones (\(updates.count))") {
                if updates.isEmpty { Text("Todo al día").foregroundStyle(.secondary) }
                ForEach(updates) { u in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(u.attrs["title"] as? String ?? u.nombre)
                            Text("\(u.attrs["installed_version"] as? String ?? "?") → \(u.attrs["latest_version"] as? String ?? "?")").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if (u.attrs["in_progress"] as? Bool) == true { ProgressView() } else {
                            Button("Instalar") {
                                Presentador.confirmar("Instalar \(u.attrs["title"] as? String ?? u.nombre)", "Puede reiniciar el componente o Home Assistant.", boton: "Instalar") {
                                    casa.instalar(u.id)
                                }
                            }
                            .botonVidrio(true).controlSize(.small)
                        }
                    }
                }
            }
            if !reparaciones.isEmpty {
                Section("Reparaciones pendientes (\(reparaciones.count))") {
                    ForEach(reparaciones) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.clave.replacingOccurrences(of: "_", with: " ").capitalized).lineLimit(2)
                            Text("\(r.dominio) · \(["error": "error", "critical": "crítica", "warning": "aviso"][r.severidad] ?? r.severidad)")
                                .font(.caption).foregroundStyle(r.severidad == "warning" ? Color.secondary : Color.hogar("red"))
                        }
                    }
                }
            }
            Section("Errores recientes (\(errores.count))") {
                if errores.isEmpty { Text("Sin errores").foregroundStyle(.secondary) }
                ForEach(errores.prefix(20)) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.mensaje).font(.footnote).lineLimit(3)
                        Text("\(e.cuando.formatted(.relative(presentation: .named))) · \(e.origen.split(separator: "/").suffix(2).joined(separator: "/"))\(e.veces > 1 ? " · ×\(e.veces)" : "")")
                            .font(.caption2).foregroundStyle(e.nivel == "ERROR" || e.nivel == "CRITICAL" ? Color.hogar("red") : .secondary)
                    }
                }
            }
            Section {
                Button("Recargar automatizaciones") { casa.recargar("automation", "automatizaciones") }
                Button("Recargar scripts") { casa.recargar("script", "scripts") }
                Button("Recargar plantillas") { casa.recargar("template", "plantillas") }
                Button("Recargar toda la configuración YAML") { casa.recargar("homeassistant", "toda la configuración YAML") }
                Button("Reiniciar Home Assistant", role: .destructive) {
                    Presentador.confirmar("Reiniciar Home Assistant", "La casa queda sin automatizaciones ~1 minuto. La VM y el NAS no se tocan.", boton: "Reiniciar") {
                        casa.reiniciarHA()
                    }
                }
            } header: { Text("Mantenimiento") } footer: { NotaInfo(texto: "Solo Home Assistant: la VM y el NAS no se reinician desde la app.") }
        }
        .navigationTitle("Servidor")
        .task { await cargar() }
        .refreshable { await cargar() }
    }

    private func cargar() async {
        async let core = casa.supervisor("/core/info")
        async let stats = casa.supervisor("/core/stats")
        async let host = casa.supervisor("/host/info")
        async let ups = casa.estados(["update"])
        async let rep = casa.reparaciones()
        async let err = casa.errores()
        version = await core?["version"] as? String
        let s = await stats
        cpu = s?["cpu_percent"] as? Double; ram = s?["memory_percent"] as? Double
        if let h = await host, let u = h["disk_used"] as? Double, let t = h["disk_total"] as? Double { disco = (u, t) }
        updates = await ups.filter { $0.estado == "on" && ($0.attrs["skipped_version"] == nil || $0.attrs["skipped_version"] is NSNull) }
        reparaciones = await rep
        errores = await err
    }

    private func dato(_ t: String, _ v: String) -> some View { HStack { Text(t); Spacer(); Text(v).foregroundStyle(.secondary).monospacedDigit() } }
}

// MARK: habitaciones (áreas de HA)

struct HabitacionesGestion: View {
    @Environment(Casa.self) private var casa
    @State private var areas: [Casa.Area] = []
    @State private var disp: [Casa.Dispositivo] = []

    var body: some View {
        List {
            ForEach(areas) { a in
                NavigationLink { AreaGestion(area: a, alCambiar: { await cargar() }) } label: {
                    HStack(spacing: 12) {
                        Icono(nombre: a.icono ?? "mdi:door", tam: 20).foregroundStyle(Color.hogar("orange")).frame(width: 26)
                        VStack(alignment: .leading) {
                            Text(a.nombre)
                            Text("\(disp.filter { $0.area == a.id }.count) dispositivos\(a.etiquetas.contains("sin_pieza") ? " · sin pieza en la app" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Habitaciones")
        .toolbar { Button("Nueva", systemImage: "plus") { nueva() } }
        .task { await cargar() }
        .refreshable { await cargar() }
    }

    private func cargar() async {
        areas = await casa.areas()
        disp = await casa.dispositivos().filter { !$0.servicio }
    }

    private func nueva() {
        let a = UIAlertController(title: "Habitación nueva", message: "Se crea como área en Home Assistant y aparece como pieza en unos minutos.", preferredStyle: .alert)
        a.addTextField { $0.placeholder = "Nombre"; $0.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        a.addAction(UIAlertAction(title: "Crear", style: .default) { _ in
            let n = a.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            if !n.isEmpty { Task { await casa.crearArea(n, icono: nil); await cargar() } }
        })
        Presentador.arriba()?.present(a, animated: true)
    }
}

struct AreaGestion: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    @State var area: Casa.Area
    var alCambiar: () async -> Void
    @State private var disp: [Casa.Dispositivo] = []
    @State private var iconos = false

    var body: some View {
        List {
            Section {
                Button { renombrar() } label: { HStack { Text("Nombre"); Spacer(); Text(area.nombre).foregroundStyle(.secondary) } }
                Button { iconos = true } label: {
                    HStack { Text("Ícono"); Spacer(); Icono(nombre: area.icono ?? "mdi:door", tam: 20).foregroundStyle(Color.hogar("orange")) }
                }
                Toggle("Mostrar como pieza en la app", isOn: Binding(get: { !area.etiquetas.contains("sin_pieza") }, set: { _ in
                    Task {
                        await casa.alternarSinPieza(area)
                        if area.etiquetas.contains("sin_pieza") { area.etiquetas.removeAll { $0 == "sin_pieza" } } else { area.etiquetas.append("sin_pieza") }
                        await alCambiar()
                    }
                }))
            }
            .foregroundStyle(.primary)
            Section("Dispositivos (\(disp.count))") {
                ForEach(disp) { d in
                    HStack {
                        VStack(alignment: .leading) { Text(d.nombre); Text(d.integracion ?? "").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Menu("Mover") {
                            ForEach(casa.areasHA.filter { $0.id != area.id }, id: \.id) { a in
                                Button(a.nombre) { Task { await casa.actualizarDispositivo(d, area: .some(a.id)); await cargar() } }
                            }
                        }
                        .font(.caption)
                    }
                }
            }
            Section {
                Button("Borrar habitación", role: .destructive) {
                    Presentador.confirmar("Borrar «\(area.nombre)»", "Sus dispositivos quedan sin habitación. Se borra el área en Home Assistant.", boton: "Borrar") {
                        Task { await casa.borrarArea(area); await alCambiar(); cerrar() }
                    }
                }
            }
        }
        .navigationTitle(area.nombre)
        .task { await cargar() }
        .sheet(isPresented: $iconos) { SelectorIconoArea(actual: area.icono) { i in Task { await casa.actualizarArea(area, icono: .some(i)); area.icono = i; await alCambiar() } } }
    }

    private func cargar() async { disp = await casa.dispositivos().filter { $0.area == area.id && !$0.servicio }.sorted { $0.nombre < $1.nombre } }

    private func renombrar() {
        let a = UIAlertController(title: "Renombrar habitación", message: "También renombra su pieza en la app.", preferredStyle: .alert)
        a.addTextField { $0.text = area.nombre; $0.clearButtonMode = .whileEditing }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        a.addAction(UIAlertAction(title: "Guardar", style: .default) { _ in
            let n = a.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            if !n.isEmpty, n != area.nombre { Task { if await casa.actualizarArea(area, nombre: n) { area.nombre = n; await alCambiar() } } }
        })
        Presentador.arriba()?.present(a, animated: true)
    }
}

/// Íconos de habitación (las mismas categorías del selector de entidades).
struct SelectorIconoArea: View {
    @Environment(\.dismiss) private var cerrar
    let actual: String?
    var elegir: (String?) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(SelectorIcono.categorias, id: \.0) { cat, iconos in
                        Text(cat).font(.headline)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                            ForEach(iconos, id: \.self) { i in
                                Button { elegir(i); cerrar() } label: {
                                    Icono(nombre: i, tam: 24).frame(width: 44, height: 44)
                                        .background(i == actual ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.tocable)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Ícono").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .primaryAction) { Button("Sin ícono") { elegir(nil); cerrar() } }
            }
        }
    }
}

// MARK: permisos

struct PermisosView: View {
    @State private var notif: UNAuthorizationStatus = .notDetermined
    private let ubic = CLLocationManager().authorizationStatus

    var body: some View {
        List {
            Section {
                fila("Ubicación «siempre»", "Geocerca de llegada/salida y GPS del auto",
                     ubic == .authorizedAlways ? .ok : ubic == .authorizedWhenInUse ? .parcial("Solo al usar la app") : .falta)
                fila("Notificaciones", "Avisos de la casa (push)", notif == .authorized || notif == .provisional ? .ok : .falta)
                fila("Bluetooth", "Lectura del auto por el adaptador OBD", CBManager.authorization == .allowedAlways ? .ok : .falta)
                fila("Actualización en segundo plano", "Widgets y la cola de lecturas del auto",
                     UIApplication.shared.backgroundRefreshStatus == .available ? .ok : .falta)
            } footer: { NotaInfo(texto: "Si falta uno, la geocerca, los avisos o el auto dejan de funcionar sin otro aviso.") }
            Section { Button("Abrir Ajustes de iOS") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } }
        }
        .navigationTitle("Permisos")
        .task { notif = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
    }

    enum Estado { case ok, falta, parcial(String) }

    private func fila(_ t: String, _ x: String, _ e: Estado) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) { Text(t); Text(x).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            switch e {
            case .ok: Label("Permitido", systemImage: "checkmark.circle.fill").labelStyle(.iconOnly).foregroundStyle(Color.hogar("green"))
            case .falta: Text("Falta").font(.caption.weight(.semibold)).foregroundStyle(Color.hogar("red"))
            case .parcial(let s): Text(s).font(.caption).foregroundStyle(Color.hogar("amber"))
            }
        }
    }
}

// MARK: diagnóstico y novedades

struct DiagnosticoView: View {
    @Environment(Casa.self) private var casa
    private let auto = AutoQ6.compartido

    var body: some View {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        List {
            Section("App") {
                dato("Versión", "\(v) (\(b))")
                dato("Casa", casa.sitio.nombre)
                dato("Usuario", "\(casa.usuario ?? "–")\(casa.esAdmin ? " · administrador" : "")")
                dato("Conexión", casa.remoto ? "Fuera de casa (Cloudflare)" : "En casa (red local)")
                dato("Estado", fase)
            }
            Section("Auto por Bluetooth") {
                dato("Lector", auto.estado)
                dato("Lecturas por enviar", "\(auto.porEnviar)")
                if let e = auto.ultimoError { Text(e).font(.caption).foregroundStyle(Color.hogar("red")) }
            }
        }
        .navigationTitle("Diagnóstico")
    }

    private var fase: String {
        switch casa.fase {
        case .conectada: "Conectada"
        case .conectando: "Conectando…"
        case .iniciando: "Iniciando"
        case .sinSesion: "Sin sesión"
        case .error(let s): "Error: \(s)"
        }
    }

    private func dato(_ t: String, _ x: String) -> some View { HStack { Text(t); Spacer(); Text(x).foregroundStyle(.secondary).multilineTextAlignment(.trailing) } }
}

struct NovedadesView: View {
    @Environment(Casa.self) private var casa

    /// 1.0.3 (lo ve la familia): el texto del README en viñetas —una por «- », las líneas siguientes se juntan con la suya—,
    /// sin las viñetas «(Técnico)»; quien no es administrador ve solo desde la 1.0 (lo anterior era técnico)
    static func vinetas(_ t: String) -> [String] {
        var out: [String] = []
        for l in t.split(separator: "\n", omittingEmptySubsequences: true).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if l.hasPrefix("- ") { out.append(String(l.dropFirst(2))) }
            else if !out.isEmpty { out[out.count - 1] += " " + l } else { out.append(l) }
        }
        return out.filter { !$0.hasPrefix("(Técnico)") && !$0.hasPrefix("Capturas:") }
    }

    var body: some View {
        let todas = casa.manifiesto?.novedades ?? []
        let ns = casa.esAdmin ? todas : todas.filter { (Int($0.v.split(separator: ".").first ?? "0") ?? 0) >= 1 }
        List {
            ForEach(ns, id: \.v) { n in
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(n.titulo.isEmpty ? "Versión \(n.v)" : n.titulo).font(.headline)
                        ForEach(Array(Self.vinetas(n.texto).enumerated()), id: \.offset) { _, v in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(Color.accentColor).frame(width: 5, height: 5).offset(y: -2)
                                Text(.init(v)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Versión \(n.v) · \(n.fecha)")
                }
            }
        }
        .navigationTitle("Novedades")
    }
}
