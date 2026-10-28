import SwiftUI

/// Los 3 servidores (HA, NAS, MS-01) + la fila del UPS, desde el manifiesto: barras = entidades en vivo, fichas =
/// plantillas Jinja que HA renderiza (las mismas del resumen del dashboard Homelab).
struct HomelabView: View {
    var body: some View { NavigationStack { HomelabContenido() } }
}

struct HomelabContenido: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EstadoConexion()
                    ForEach(casa.manifiesto?.homelab ?? [], id: \.self) { s in
                        if s.titulo.isEmpty {
                            ForEach(s.fichas, id: \.self) { FichaPlantilla(ficha: $0, ancha: true) }
                        } else {
                            ServidorView(servidor: s)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Homelab")
        }
    }
}

struct ServidorView: View {
    @Environment(Casa.self) private var casa
    let servidor: Manifiesto.Servidor
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        Seccion(titulo: servidor.titulo, icono: servidor.icono) {
            Tarjeta {
                VStack(spacing: 12) {
                    ForEach(servidor.barras, id: \.self) { b in
                        let v = casa.e(b.e)?.numero
                        BarraValor(nombre: b.n, texto: v.map { "\(Fmt.num($0, b.dec ?? 0)) \(b.unidad)" } ?? "–",
                                   fraccion: (v ?? 0) / 100, color: .hogar(b.color))
                    }
                }
            }
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(servidor.fichas, id: \.self) { FichaPlantilla(ficha: $0) }
            }
        }
    }
}

struct FichaPlantilla: View {
    @Environment(Casa.self) private var casa
    let ficha: Manifiesto.Servidor.Ficha
    var ancha = false

    var body: some View {
        let color = Color.hogar(casa.plantilla(ficha.c))
        Tarjeta(padding: 12) {
            HStack(spacing: 12) {
                Icono(nombre: casa.plantilla(ficha.i) ?? "mdi:circle-outline", tam: 20)
                    .foregroundStyle(color).frame(width: 36, height: 36)
                    .background(color.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(casa.plantilla(ficha.p) ?? " ").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(casa.plantilla(ficha.s) ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(ancha ? 2 : 1)
                }
                Spacer(minLength: 0)
            }
        }
        .task {
            for t in [ficha.p, ficha.s, ficha.i, ficha.c] { await casa.suscribirPlantilla(t) }
        }
    }
}

/// Pestaña Homelab: la vista «homelab» del Hogar web (resumen de los servidores, cada uno lleva a su detalle).
/// Cada sitio muestra solo su propio HA: Terralta, la VM 100 (ya viene en el resumen del web); Marbella, su HA
/// (equipo físico) con la misma tarjeta, al comienzo (2026-10-22, corrección del dueño: nada de la otra casa).
struct HomelabTab: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        if casa.vistas["homelab"] != nil {
            VistaGenerica(clave: "homelab", cabeza: casa.sitio == .marbella ? AnyView(ServidorHA()) : nil)
        } else {
            HomelabContenido()
        }
    }
}

/// Tarjeta del Home Assistant del sitio con la misma forma que la de la VM 100 de Terralta: CPU · RAM · Disco · Salud y
/// Estado · Respaldo · Uptime · Add-ons. Los datos los calcula el HA (una plantilla en vivo por la conexión abierta).
struct ServidorHA: View {
    @Environment(Casa.self) private var casa
    @State private var addons = false

    static let plantilla = """
    {% set c = 'sensor.hogar_dispositivos_caidos' %}{% set r = states.binary_sensor | selectattr('entity_id', 'search', '_running$') | list %}\
    {{ {"cpu": states('sensor.system_monitor_processor_use') | float(-1), "ram": states('sensor.system_monitor_memory_usage') | float(-1), \
    "disco": states('sensor.system_monitor_disk_usage') | float(-1), "salud": states('sensor.system_ha_global_health_score') | float(-1), \
    "caidos": states(c) | int(0), "total": state_attr(c, 'total') | int(0), "detalle": state_attr(c, 'detalle') or [], \
    "respaldo": as_timestamp(states('sensor.backup_last_successful_automatic_backup'), 0), \
    "arranque": as_timestamp(states('sensor.system_monitor_last_boot'), 0), \
    "addons_on": r | selectattr('state', 'eq', 'on') | list | count, "addons": r | count, \
    "version": state_attr('update.home_assistant_core_update', 'installed_version')} | tojson }}
    """

    var body: some View {
        let d = casa.plantilla(Self.plantilla).flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Icono(nombre: "mdi:home-assistant", tam: 19).foregroundStyle(.secondary)
                Text("Home Assistant · \(casa.sitio.nombre)").font(.title3.weight(.semibold))
                if let v = d?["version"] as? String { Text(v).font(.caption).foregroundStyle(.secondary) }
                Spacer()
            }
            .padding(.horizontal, 4)
            if let d {
                Tarjeta {
                    VStack(spacing: 12) {
                        barra("CPU", d["cpu"], "#3b82f6")
                        barra("RAM", d["ram"], "#8b5cf6")
                        barra("Disco", d["disco"], "#06b6d4")
                        barra("Salud", d["salud"], "#10b981")
                    }
                }
                let caidos = (d["caidos"] as? Int) ?? 0
                let resp = (d["respaldo"] as? Double).map { Date(timeIntervalSince1970: $0) }
                let respOK = resp.map { Date().timeIntervalSince($0) < 36 * 3600 } ?? false
                let arranque = (d["arranque"] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
                let on = (d["addons_on"] as? Int) ?? 0, tot = (d["addons"] as? Int) ?? 0
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ficha("mdi:devices", "\(caidos) caídos de \((d["total"] as? Int) ?? 0)", "Estado · dispositivos", caidos == 0 ? "green" : "red")
                    ficha("mdi:shield-check", resp.map { "OK · \(Self.fecha.string(from: $0))" } ?? "—",
                          "Respaldo", respOK ? "green" : "red")
                    ficha("mdi:clock-check-outline", arranque.map { Self.uptime($0) } ?? "—", "Uptime", "blue")
                    Button { addons = true } label: {
                        ficha("mdi:puzzle", "\(on)/\(tot)", "Add-ons", on == tot ? "green" : "red")
                    }
                    .buttonStyle(.plain)
                }
                // cuáles y de qué integración (2026-10-24, pedido del dueño: «veo cuántos, no cuál»)
                if let caidas = d["detalle"] as? [[String: Any]], !caidas.isEmpty {
                    Tarjeta(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(caidas.indices, id: \.self) { i in Self.filaCaido(caidas[i]) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                Tarjeta(padding: 12) {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .task { await casa.suscribirPlantilla(Self.plantilla) }
        .sheet(isPresented: $addons) { AddonsHoja(abierta: $addons) }
    }

    private func barra(_ n: String, _ v: Any?, _ color: String) -> some View {
        let x = (v as? Double).flatMap { $0 >= 0 ? $0 : nil }
        return BarraValor(nombre: n, texto: x.map { "\(Fmt.num($0, n == "CPU" ? 2 : 0)) %" } ?? "–", fraccion: (x ?? 0) / 100, color: .hogar(color))
    }

    private func ficha(_ i: String, _ p: String, _ s: String, _ c: String) -> some View {
        Tarjeta(padding: 10) {
            HStack(spacing: 10) {
                Icono(nombre: i, tam: 19).foregroundStyle(Color.hogar(c)).frame(width: 36, height: 36)
                    .background(Color.hogar(c).opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(p).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 40)
        }
    }

    /// «⛔ Bodega · Ajax · Bodega · hace 2 h»
    static func filaCaido(_ d: [String: Any]) -> some View {
        let desde = (d["desde"] as? String).flatMap { ISO8601DateFormatter.conFraccion($0) }
        let area = (d["area"] as? String) ?? ""
        let resto = [(d["integracion"] as? String) ?? "", area, desde.map { "hace " + Self.hace($0) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Icono(nombre: "mdi:lan-disconnect", tam: 15).foregroundStyle(Color.hogar("red"))
            VStack(alignment: .leading, spacing: 1) {
                Text((d["nombre"] as? String) ?? "–").font(.subheadline.weight(.semibold))
                Text(resto).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    static func hace(_ d: Date) -> String {
        let m = max(0, Int(Date().timeIntervalSince(d)) / 60)
        return m < 60 ? "\(m) min" : (m < 1440 ? "\(m / 60) h" : "\(m / 1440) d")
    }

    static let fecha: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd/MM HH:mm"; return f }()

    static func uptime(_ d: Date) -> String {
        let s = Int(Date().timeIntervalSince(d))
        let dias = s / 86400, h = (s % 86400) / 3600
        return dias > 0 ? "\(dias) d \(h) h" : "\(h) h"
    }
}

// MARK: entidades caídas (2026-10-28, pedido del dueño: lista de auditoría, sin gráficos ni resúmenes)

/// Entidades `unavailable` y `restored` (la integración ya no las informa) con su integración, dispositivo y desde
/// cuándo. La calcula HA con una plantilla en vivo (HA la limita a 1 vez por minuto por recorrer todos los estados).
/// Compacta (resumen de Homelab): las 8 más recientes y «Ver todas» abre la lista completa por integración.
struct EntidadesCaidas: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    var compacta = true
    @State private var todas = false

    struct Caida: Identifiable {
        let id, nombre, integracion, dispositivo: String
        let desde: Date?
        let huerfana: Bool
    }

    static let plantilla = """
    {% set ns = namespace(l=[]) %}{% for s in states %}{% set r = s.attributes.restored is defined %}\
    {% if s.state == 'unavailable' or r %}{% set ce = config_entry_id(s.entity_id) %}{% set d = device_id(s.entity_id) %}\
    {% set ns.l = ns.l + [{'e': s.entity_id, 'n': s.name, 'i': (config_entry_attr(ce, 'domain') if ce else s.domain) | string, \
    'dv': ((device_attr(d, 'name_by_user') or device_attr(d, 'name')) if d else '') or '', 'c': s.last_changed.isoformat(), 'r': r}] %}\
    {% endif %}{% endfor %}{{ ns.l | tojson }}
    """

    static func lista(_ casa: Casa) -> [Caida]? {
        guard let t = casa.plantilla(plantilla), let d = t.data(using: .utf8),
              let xs = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return nil }
        return xs.map { x in
            let i = (x["i"] as? String) ?? ""
            return Caida(id: (x["e"] as? String) ?? "", nombre: (x["n"] as? String) ?? "", integracion: nombreIntegracion(i, casa),
                         dispositivo: (x["dv"] as? String) ?? "", desde: (x["c"] as? String).flatMap { ISO8601DateFormatter.conFraccion($0) },
                         huerfana: (x["r"] as? Bool) ?? false)
        }
        .sorted { ($0.desde ?? .distantPast) > ($1.desde ?? .distantPast) }
    }

    /// «shelly» → «Shelly» (nombres de hogar_paquete.INTEGRACIONES vía el manifiesto; lo demás, el dominio legible)
    static func nombreIntegracion(_ d: String, _ casa: Casa) -> String {
        casa.manifiesto?.integraciones?[d] ?? d.replacingOccurrences(of: "_", with: " ").capitalized
    }

    var body: some View {
        let l = Self.lista(casa)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Icono(nombre: "mdi:lan-disconnect", tam: 19).foregroundStyle(.secondary)
                Text("Entidades caídas").font(.title3.weight(.semibold))
                if let l { Text("\(l.count)").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.hogar(l.isEmpty ? "green" : "red"), in: Capsule()) }
                Spacer()
            }
            .padding(.horizontal, 4)
            Tarjeta(padding: 12) {
                if let l {
                    if l.isEmpty {
                        Label("Todas las entidades responden", systemImage: "checkmark.circle.fill").foregroundStyle(Color.hogar("green"))
                    } else {
                        let vistas = compacta ? Array(l.prefix(8)) : l
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(vistas) { c in
                                Button { nav.entidad = c.id } label: { Self.fila(c) }.buttonStyle(.plain)
                                if c.id != vistas.last?.id { Divider().padding(.leading, 30) }
                            }
                            if compacta && l.count > vistas.count {
                                Button { todas = true } label: {
                                    Text("Ver las \(l.count) por integración").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered).padding(.top, 10)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .task { await casa.suscribirPlantilla(Self.plantilla) }
        .sheet(isPresented: $todas) {
            NavigationStack { CaidasPorIntegracion().toolbar { Button("Listo") { todas = false } } }
                .environment(nav)
        }
    }

    /// «⛔ Sensor X · Shelly · Enchufe living · hace 2 h»
    static func fila(_ c: Caida) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Icono(nombre: c.huerfana ? "mdi:ghost-outline" : "mdi:lan-disconnect", tam: 16)
                .foregroundStyle(Color.hogar(c.huerfana ? "amber" : "red")).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.nombre.isEmpty ? c.id : c.nombre).font(.subheadline.weight(.semibold)).lineLimit(1)
                let dv = c.nombre.localizedCaseInsensitiveContains(c.dispositivo) ? "" : c.dispositivo
                Text([c.integracion, dv, c.huerfana ? "ya no la informa" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let d = c.desde { Text(Fmt.hace(d)).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

/// Lista completa de entidades caídas, agrupada por integración (las de más caídas primero).
struct CaidasPorIntegracion: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav

    var body: some View {
        let l = EntidadesCaidas.lista(casa) ?? []
        let grupos = Dictionary(grouping: l, by: \.integracion).sorted { $0.value.count > $1.value.count }
        List {
            if l.isEmpty { Text("Todas las entidades responden.").foregroundStyle(.secondary) }
            ForEach(grupos, id: \.key) { g in
                Section("\(g.key) · \(g.value.count)") {
                    ForEach(g.value) { c in
                        Button { nav.entidad = c.id } label: { EntidadesCaidas.fila(c) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Entidades caídas")
        .task { await casa.suscribirPlantilla(EntidadesCaidas.plantilla) }
    }
}

// MARK: add-ons de HAOS (2026-10-28, pedido del dueño: el detalle de «Add-ons» se abría vacío)

/// Add-ons instalados según el Supervisor (`supervisor/api` por WebSocket: solo usuarios administradores): versión
/// instalada y disponible, estado, CPU y RAM de cada contenedor, y Reiniciar / Iniciar. Se refresca cada 15 s.
struct AddonsLista: View {
    @Environment(Casa.self) private var casa
    @State private var addons: [Addon]?
    @State private var falla: String?
    @State private var ocupado: Set<String> = []
    @State private var confirmar: Addon?

    struct Addon: Identifiable {
        let id, nombre, version, ultima, estado: String
        var cpu: Double?, ramMB: Double?, ramPct: Double?
        var corriendo: Bool { estado == "started" }
        var actualizable: Bool { !ultima.isEmpty && ultima != version }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Icono(nombre: "mdi:puzzle", tam: 19).foregroundStyle(.secondary)
                Text("Add-ons").font(.title3.weight(.semibold))
                if let a = addons {
                    Text("\(a.filter(\.corriendo).count)/\(a.count) en marcha").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 4)
            Tarjeta(padding: 12) {
                if let a = addons {
                    VStack(spacing: 0) {
                        ForEach(a) { x in
                            fila(x)
                            if x.id != a.last?.id { Divider().padding(.leading, 30) }
                        }
                    }
                } else if let falla {
                    Label(falla, systemImage: "lock.circle").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .task(id: casa.fase == .conectada) {   // recién con la conexión abierta (si no, la 1.ª llamada falla)
            guard casa.fase == .conectada else { return }
            while !Task.isCancelled {
                await cargar()
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
        .confirmationDialog(confirmar.map { "¿Reiniciar \($0.nombre)?" } ?? "", isPresented: Binding(get: { confirmar != nil }, set: { if !$0 { confirmar = nil } }),
                            titleVisibility: .visible, presenting: confirmar) { x in
            Button("Reiniciar", role: .destructive) { Task { await accion(x, "restart") } }
        } message: { _ in Text("El servicio queda detenido unos segundos.") }
    }

    private func fila(_ x: Addon) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Circle().fill(Color.hogar(x.corriendo ? "green" : "grey")).frame(width: 9, height: 9).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(x.nombre).font(.subheadline.weight(.semibold)).lineLimit(1)
                HStack(spacing: 4) {
                    Text(x.version)
                    if x.actualizable { Text("→ \(x.ultima)").foregroundStyle(Color.hogar("amber")).fontWeight(.semibold) }
                    Text("·")
                    Text(x.corriendo ? [x.cpu.map { "CPU \(Fmt.num($0, 1)) %" }, x.ramMB.map { "RAM \(Fmt.num($0)) MB" }]
                            .compactMap { $0 }.joined(separator: " · ") : "Detenido")
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            if ocupado.contains(x.id) {
                ProgressView().frame(width: 36)
            } else if x.corriendo {
                Button { confirmar = x } label: { Image(systemName: "arrow.clockwise").frame(width: 36, height: 30) }
                    .buttonStyle(.bordered).accessibilityLabel("Reiniciar \(x.nombre)")
            } else {
                Button { Task { await accion(x, "start") } } label: { Image(systemName: "play.fill").frame(width: 36, height: 30) }
                    .buttonStyle(.bordered).tint(Color.hogar("green")).accessibilityLabel("Iniciar \(x.nombre)")
            }
        }
        .padding(.vertical, 7)
    }

    private func supervisor(_ ruta: String, _ metodo: String = "get") async throws -> [String: Any] {
        let r = try await casa.comando(["type": "supervisor/api", "endpoint": ruta, "method": metodo, "timeout": 120])
        return (r as? [String: Any]) ?? [:]
    }

    private func cargar() async {
        do {
            let l = (try await supervisor("/addons")["addons"] as? [[String: Any]]) ?? []
            var out = l.map { a in
                Addon(id: (a["slug"] as? String) ?? "", nombre: (a["name"] as? String) ?? "", version: (a["version"] as? String) ?? "",
                      ultima: (a["version_latest"] as? String) ?? "", estado: (a["state"] as? String) ?? "")
            }
            // los que corren primero; dentro de cada grupo, por nombre
            out.sort { $0.corriendo != $1.corriendo ? $0.corriendo : $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
            for i in out.indices where out[i].corriendo {
                guard let s = try? await supervisor("/addons/\(out[i].id)/stats") else { continue }
                out[i].cpu = s["cpu_percent"] as? Double
                out[i].ramMB = (s["memory_usage"] as? Double).map { $0 / 1_048_576 }
                out[i].ramPct = s["memory_percent"] as? Double
            }
            addons = out
            falla = nil
        } catch {
            guard addons == nil else { return }   // con datos ya mostrados, una lectura fallida no borra la lista
            let m = error.localizedDescription
            falla = m.localizedCaseInsensitiveContains("unauthorized") || m.localizedCaseInsensitiveContains("admin")
                ? "El Supervisor solo responde a usuarios administradores de Home Assistant." : "No se pudo leer el Supervisor: \(m)"
        }
    }

    private func accion(_ x: Addon, _ que: String) async {
        ocupado.insert(x.id)
        _ = try? await supervisor("/addons/\(x.id)/\(que)", "post")
        await cargar()
        ocupado.remove(x.id)
    }
}

/// Hoja con los add-ons (la ficha «Add-ons» de la tarjeta del HA de Marbella).
struct AddonsHoja: View {
    @Binding var abierta: Bool
    var body: some View {
        NavigationStack {
            ScrollView { AddonsLista().padding() }
                .navigationTitle("Add-ons")
                .toolbar { Button("Listo") { abierta = false } }
        }
        .presentationDetents([.medium, .large])
    }
}
