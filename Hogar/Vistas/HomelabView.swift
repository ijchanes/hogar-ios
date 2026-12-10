import SwiftUI
import Charts

/// Los servidores (HA y el ORICO; hasta el plan D del 2026-11-05 también el MS-01) + la fila del UPS, desde el manifiesto: barras = entidades en vivo, fichas =
/// plantillas Jinja que HA renderiza (las mismas del resumen del dashboard Homelab).
struct HomelabView: View {
    var body: some View { NavigationStack { HomelabContenido() } }
}

struct HomelabContenido: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        Group {
            ScrollView {
                Columnas(espacio: 22) {   // en la pared, un servidor por columna (0.77)
                    EstadoConexion().anchoCompleto()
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
        if let hv = casa.manifiesto?.homelab_vivo {
            // 1.65.0: Homelab integrado (Terralta): una sola historia en vez de una tarjeta por servidor
            ScrollView {
                VStack(spacing: 20) {
                    EstadoConexion()
                    HeroeHomelab(detalleOK: hv.detalle_ok)
                    HomelabVivo(hv: hv)
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" ? .bottom : .top)   // DEBUG: capturas
            .refreshable { await casa.recargar() }
            .navigationTitle("Homelab")
        } else if casa.vistas["homelab"] != nil {
            // 0.82: abre con su cifra de apertura (el estado del homelab), como cada pestaña de Energía
            VistaGenerica(clave: "homelab", cabeza: AnyView(VStack(spacing: 12) {
                HeroeHomelab()
                if casa.sitio == .marbella { ServidorHA() }
            }))
        } else {
            HomelabContenido()
        }
    }
}

/// Cifra de apertura del Homelab (0.82): «Todo bien» o «2 problemas», con el primero al lado; verde, ámbar o rojo
/// con el mismo criterio de la franja de la pared (DatosPared). Tocar = la lista de avisos.
struct HeroeHomelab: View {
    @Environment(Casa.self) private var casa
    @State private var avisos = false
    /// 1.65.0: lo que dice al lado de «Todo bien» (plantilla: «Respaldos al día · 44/44 contenedores»)
    var detalleOK: String? = nil
    var body: some View {
        let p = DatosPared.problemasHomelab(casa.lineas(Dinamica.atencion))
        let ok = detalleOK.flatMap { casa.plantilla($0) }.flatMap { $0.isEmpty ? nil : $0 }
        let grave = p.contains { $0.contains("UPS en batería") || $0.contains("caídos") } || p.count > 1
        let color: Color = p.isEmpty ? .hogar("green") : grave ? .hogar("red") : .hogar("amber")
        Button { if !p.isEmpty { avisos = true } } label: {
            // 1.65.1 (pedido del dueño: «usa mucho espacio»): una sola fila en vez del héroe de cifra grande
            Tarjeta(padding: 12) {
                HStack(spacing: 10) {
                    Icono(nombre: p.isEmpty ? "mdi:check-circle" : "mdi:alert-circle", tam: 16).foregroundStyle(color)
                        .frame(width: 30, height: 30).background(color.opacity(0.16), in: Circle())
                    Text(p.isEmpty ? "Todo bien" : p.count == 1 ? "1 problema" : "\(p.count) problemas")
                        .font(.system(.title3, design: .rounded, weight: .bold)).lineLimit(1)
                    if let d = p.first ?? ok, !d.isEmpty {
                        Text("· " + d).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                    if !p.isEmpty { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
                }
            }
            .accessibilityIdentifier("homelab-estado")
        }
        .buttonStyle(.tocable)
        .task {
            await casa.suscribirPlantilla(Dinamica.atencion)
            if let detalleOK { await casa.suscribirPlantilla(detalleOK) }
        }
        .sheet(isPresented: $avisos) {
            NavigationStack { ListaAtencion().toolbar { Button("Listo") { avisos = false } } }.environment(Navegador())
        }
    }
}

/// Cifra de apertura del NOC: Internet con cápsula moderna de tráfico (diseño idea.png)
struct HeroeNOC: View {
    @Environment(Casa.self) private var casa
    @State private var puntosRx: [Casa.Punto] = []
    @State private var puntosTx: [Casa.Punto] = []

    var body: some View {
        let s = casa.sitio == .marbella ? "marbella" : "terralta"
        let wan = casa.sitio == .marbella ? "sensor.datacenter_bahia_bonita_port_9" : "sensor.networking_terralta_port_9"
        let net = casa.e("binary_sensor.internet_\(s)")
        let ok = net?.estado != "off"
        let rxVivo = casa.e(wan + "_rx")?.numero ?? 0
        let txVivo = casa.e(wan + "_tx")?.numero ?? 0

        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                // Fila superior: Ícono, "Internet", estado "En línea", sitio
                HStack(spacing: 8) {
                    Icono(nombre: ok ? "mdi:web-check" : "mdi:web-off", tam: 15)
                        .foregroundStyle(ok ? Color.hogar("green") : Color.hogar("red"))
                        .frame(width: 28, height: 28)
                        .background((ok ? Color.hogar("green") : Color.hogar("red")).opacity(0.16), in: Circle())

                    Text("Internet")
                        .font(.subheadline.weight(.semibold))

                    Text(ok ? "En línea" : "Sin Internet")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ok ? Color.hogar("green") : Color.hogar("red"))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((ok ? Color.hogar("green") : Color.hogar("red")).opacity(0.12), in: Capsule())

                    Spacer()

                    Text(casa.sitio == .marbella ? "UDM-SE Bahía Bonita" : "UDM-SE Terralta")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                // Cápsula de tráfico moderna (diseño exacto idea.png)
                CapsulaTrafico(rx: rxVivo, tx: txVivo, puntosRx: puntosRx, puntosTx: puntosTx)
            }
        }
        .task(id: wan) {
            await casa.suscribirExtra(["binary_sensor.internet_\(s)", wan + "_rx", wan + "_tx"])
            let r = await casa.estadisticas([wan + "_rx", wan + "_tx"],
                                            desde: Date().addingTimeInterval(-4 * 3600),
                                            periodo: "5minute", tipo: "mean")
            puntosRx = r[wan + "_rx"] ?? []
            puntosTx = r[wan + "_tx"] ?? []
        }
    }

    /// Formato corto para la cápsula de tráfico: «428 Mbps», «84 Mbps», «245 kbps»
    static func velCorta(_ v: Double) -> String {
        if v < 1 {
            return "\(Int((v * 1000).rounded())) kbps"
        } else if v < 10 {
            return "\(Fmt.num(v, 1)) Mbps"
        } else {
            return "\(Int(v.rounded())) Mbps"
        }
    }

    /// Formato estándar con unidades completas
    static func vel(_ v: Double) -> String {
        v < 1 ? "\(Int((v * 1000).rounded())) kbit/s" : "\(Fmt.num(v, v < 10 ? 1 : 0)) Mbit/s"
    }
}

/// Cápsula moderna de tráfico (idea.png): ↓ Bajada en cian, ondas orgánicas al centro, ↑ Subida en púrpura
struct CapsulaTrafico: View {
    let rx: Double
    let tx: Double
    let puntosRx: [Casa.Punto]
    let puntosTx: [Casa.Punto]

    static let cian = Color(red: 0.12, green: 0.78, blue: 0.96)
    static let purpura = Color(red: 0.74, green: 0.38, blue: 0.94)

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            // Bajada: ↓ 428 Mbps
            HStack(spacing: 3) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Self.cian)
                Text(HeroeNOC.velCorta(rx))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Self.cian)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            Spacer(minLength: 2)

            // Ondas centrales (cyan hacia arriba, púrpura hacia abajo)
            DobleOndaTrafico(
                datosRx: puntosRx.suffix(16).map(\.v),
                datosTx: puntosTx.suffix(16).map(\.v),
                rxActual: rx,
                txActual: tx
            )
            .frame(width: 90, height: 38)

            Spacer(minLength: 2)

            // Subida: ↑ 84 Mbps
            HStack(spacing: 3) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Self.purpura)
                Text(HeroeNOC.velCorta(tx))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Self.purpura)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            Capsule()
                .fill(Color(uiColor: .tertiarySystemFill).opacity(0.85))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
        }
    }
}

/// Dibujo de doble onda suave: bajada hacia arriba en cian, subida hacia abajo en púrpura
struct DobleOndaTrafico: View {
    let datosRx: [Double]
    let datosTx: [Double]
    let rxActual: Double
    let txActual: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let mitadH = (h / 2) - 1

            let curvaturaRx = normalizar(datos: datosRx, actual: rxActual, semilla: [0.35, 0.70, 0.45, 0.95, 0.55, 0.40])
            let curvaturaTx = normalizar(datos: datosTx, actual: txActual, semilla: [0.40, 0.55, 0.85, 0.50, 0.75, 0.35])

            VStack(spacing: 2) {
                // Onda de bajada (cian)
                ZStack(alignment: .bottom) {
                    OndaCurvaRelleno(valores: curvaturaRx, invertida: false)
                        .fill(LinearGradient(
                            colors: [CapsulaTrafico.cian.opacity(0.35), CapsulaTrafico.cian.opacity(0.01)],
                            startPoint: .top, endPoint: .bottom))
                    OndaCurvaTrazo(valores: curvaturaRx, invertida: false)
                        .stroke(CapsulaTrafico.cian, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }
                .frame(width: w, height: mitadH)

                // Onda de subida (púrpura)
                ZStack(alignment: .top) {
                    OndaCurvaRelleno(valores: curvaturaTx, invertida: true)
                        .fill(LinearGradient(
                            colors: [CapsulaTrafico.purpura.opacity(0.35), CapsulaTrafico.purpura.opacity(0.01)],
                            startPoint: .bottom, endPoint: .top))
                    OndaCurvaTrazo(valores: curvaturaTx, invertida: true)
                        .stroke(CapsulaTrafico.purpura, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }
                .frame(width: w, height: mitadH)
            }
        }
    }

    private func normalizar(datos: [Double], actual: Double, semilla: [Double]) -> [Double] {
        var base = datos.isEmpty ? semilla : datos
        if base.count < 6 { base = semilla.map { $0 * max(0.5, actual) } }
        let maxV = max(0.05, base.max() ?? 1)
        return base.map { v in
            let r = max(0.12, min(1.0, v / maxV))
            return pow(r, 0.65)
        }
    }
}

/// Trazo de la curva Catmull-Rom para ondas continuas y orgánicas
struct OndaCurvaTrazo: Shape {
    let valores: [Double]
    let invertida: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard valores.count > 1 else { return path }
        let n = valores.count
        let dx = rect.width / CGFloat(n - 1)

        let pts: [CGPoint] = valores.indices.map { i in
            let x = CGFloat(i) * dx
            let fracc = CGFloat(min(1.0, max(0.1, valores[i])))
            let y = invertida ? (fracc * (rect.height - 2) + 2) : (rect.height - fracc * (rect.height - 2) - 2)
            return CGPoint(x: x, y: y)
        }

        path.move(to: pts[0])
        for i in 0..<(n - 1) {
            let p0 = i > 0 ? pts[i - 1] : pts[i]
            let p1 = pts[i]
            let p2 = pts[i + 1]
            let p3 = i + 2 < n ? pts[i + 2] : p2

            let cp1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let cp2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: cp1, control2: cp2)
        }
        return path
    }
}

/// Relleno degradado de la curva hacia la línea base central
struct OndaCurvaRelleno: Shape {
    let valores: [Double]
    let invertida: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard valores.count > 1 else { return path }
        let n = valores.count
        let dx = rect.width / CGFloat(n - 1)
        let baseline = invertida ? 0.0 : rect.height

        let pts: [CGPoint] = valores.indices.map { i in
            let x = CGFloat(i) * dx
            let fracc = CGFloat(min(1.0, max(0.1, valores[i])))
            let y = invertida ? (fracc * (rect.height - 2) + 2) : (rect.height - fracc * (rect.height - 2) - 2)
            return CGPoint(x: x, y: y)
        }

        path.move(to: CGPoint(x: 0, y: baseline))
        path.addLine(to: pts[0])
        for i in 0..<(n - 1) {
            let p0 = i > 0 ? pts[i - 1] : pts[i]
            let p1 = pts[i]
            let p2 = pts[i + 1]
            let p3 = i + 2 < n ? pts[i + 2] : p2

            let cp1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let cp2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: cp1, control2: cp2)
        }
        path.addLine(to: CGPoint(x: rect.width, y: baseline))
        path.closeSubpath()
        return path
    }
}

/// Tarjeta del Home Assistant del sitio con la misma forma que la de la VM 100 de Terralta: CPU · RAM · Disco · Salud y
/// Estado · Respaldo · Uptime · Add-ons. Los datos los calcula el HA (una plantilla en vivo por la conexión abierta).
struct ServidorHA: View {
    @Environment(Casa.self) private var casa
    @State private var addons = false
    @State private var salud = false

    static let plantilla = """
    {% set c = 'sensor.hogar_dispositivos_caidos' %}{% set r = states.binary_sensor | selectattr('entity_id', 'search', '_running$') | list %}\
    {% set h_e = 'sensor.system_ha_global_health_score' %}\
    {{ {"cpu": states('sensor.system_monitor_processor_use') | float(-1), "ram": states('sensor.system_monitor_memory_usage') | float(-1), \
    "disco": states('sensor.system_monitor_disk_usage') | float(-1), "salud": states(h_e) | float(-1), \
    "salud_hw": state_attr(h_e, 'hardware_score') | int(0), "salud_app": state_attr(h_e, 'application_score') | int(0), \
    "salud_rec": state_attr(h_e, 'recommendations') or '', "salud_zombies": state_attr(h_e, 'zombie_entities') or [], \
    "salud_zreasons": state_attr(h_e, 'zombie_reasons') or {}, "salud_updates": state_attr(h_e, 'pending_updates') or [], \
    "salud_db": state_attr(h_e, 'db_size_mb') | float(0), "salud_keep": state_attr(h_e, 'recorder_keep_days') | int(0), \
    "salud_filter": state_attr(h_e, 'recorder_filter_active') | bool, \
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
                        Button { salud = true } label: {
                            HStack(spacing: 4) {
                                barra("Salud", d["salud"], "#10b981")
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 14)
                            }
                        }
                        .buttonStyle(.tocable)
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
                    .buttonStyle(.tocable)
                }
                // cuáles y de qué integración: en la sección «Dispositivos» de la misma pestaña (DispositivosCaidos)
            } else {
                Tarjeta(padding: 12) {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .task { await casa.suscribirPlantilla(Self.plantilla) }
        .sheet(isPresented: $addons) { AddonsHoja(abierta: $addons) }
        .sheet(isPresented: $salud) {
            if let d { SaludHAHoja(d: d, abierta: $salud) }
        }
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

    /// «⛔ Bodega   Ajax · Bodega   hace 2 h»: qué es, de qué integración (y dónde) y desde cuándo
    static func filaCaido(_ d: [String: Any]) -> some View {
        let desde = (d["desde"] as? String).flatMap { ISO8601DateFormatter.conFraccion($0) }
        let resto = [(d["integracion"] as? String) ?? "", (d["area"] as? String) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Icono(nombre: "mdi:lan-disconnect", tam: 15).foregroundStyle(Color.hogar("red")).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text((d["nombre"] as? String) ?? "–").font(.subheadline.weight(.semibold))
                Text(resto).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if let desde { Text("hace " + Self.hace(desde)).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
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

// MARK: dispositivos caídos (2026-10-28, pedido del dueño: qué dispositivo es y de qué integración; ni entidades ni gráficos)

/// Dispositivos caídos de `sensor.hogar_dispositivos_caidos` (paquete Hogar: caído = todas sus entidades `unavailable`),
/// atributo `detalle` = [{nombre, integracion, area, desde}]. Va donde el web tiene `noc_comun.caidos_lista()` (bajo la
/// tarjeta de HA del resumen de Terralta y en la sección Dispositivos de los dos sitios), como nodo nativo `caidos`.
struct DispositivosCaidos: View {
    @Environment(Casa.self) private var casa
    static let sensor = "sensor.hogar_dispositivos_caidos"

    var body: some View {
        let e = casa.e(Self.sensor)
        let l = (e?.attrs["detalle"] as? [[String: Any]]) ?? []
        Tarjeta(padding: 12) {
            if e == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else if l.isEmpty {
                Label("Todos los dispositivos en línea", systemImage: "checkmark.circle.fill")
                    .font(.subheadline).foregroundStyle(Color.hogar("green"))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(l.indices, id: \.self) { i in
                        ServidorHA.filaCaido(l[i]).padding(.vertical, 6)
                        if i < l.count - 1 { Divider().padding(.leading, 26) }
                    }
                }
            }
        }
        .task { await casa.suscribirExtra([Self.sensor]) }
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
                Button { confirmar = x } label: { Image(systemName: "arrow.clockwise").frame(width: 20, height: 18) }
                    .botonVidrio().controlSize(.small).accessibilityLabel("Reiniciar \(x.nombre)")
            } else {
                Button { Task { await accion(x, "start") } } label: { Image(systemName: "play.fill").frame(width: 20, height: 18) }
                    .botonVidrio().controlSize(.small).tint(Color.hogar("green")).accessibilityLabel("Iniciar \(x.nombre)")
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
        .presentationDetents([.medium, .large]).hojaOpaca()
    }
}

/// Hoja de detalle de salud HAGHS (desglose de hardware vs higiene, zombies, updates, base de datos).
struct SaludHAHoja: View {
    let d: [String: Any]
    @Binding var abierta: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                SaludHAContenido(d: d)
                    .padding()
            }
            .navigationTitle("Salud HA · HAGHS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Listo") { abierta = false }
            }
        }
        .presentationDetents([.medium, .large]).hojaOpaca()
    }
}

/// Contenido completo reutilizable del diagnóstico HAGHS (usado en la hoja flotante y en el detalle de la entidad).
struct SaludHAContenido: View {
    let score: Double
    let hw: Int
    let app: Int
    let rec: String
    let zombies: [String]
    let zreasons: [String: String]
    let updates: [String]
    let db: Double
    let keep: Int
    let filter: Bool

    init(d: [String: Any]) {
        self.score = (d["salud"] as? Double) ?? 0
        self.hw = (d["salud_hw"] as? Int) ?? 0
        self.app = (d["salud_app"] as? Int) ?? 0
        self.rec = (d["salud_rec"] as? String) ?? ""
        self.zombies = (d["salud_zombies"] as? [String]) ?? []
        self.zreasons = (d["salud_zreasons"] as? [String: String]) ?? [:]
        self.updates = (d["salud_updates"] as? [String]) ?? []
        self.db = (d["salud_db"] as? Double) ?? 0
        self.keep = (d["salud_keep"] as? Int) ?? 0
        self.filter = (d["salud_filter"] as? Bool) ?? false
    }

    init(entidad: Entidad) {
        self.score = entidad.numero ?? 0
        self.hw = entidad.attrs["hardware_score"] as? Int ?? (Int(entidad.texto("hardware_score") ?? "") ?? 0)
        self.app = entidad.attrs["application_score"] as? Int ?? (Int(entidad.texto("application_score") ?? "") ?? 0)
        self.rec = entidad.texto("recommendations") ?? ""
        self.zombies = entidad.attrs["zombie_entities"] as? [String] ?? []
        self.zreasons = entidad.attrs["zombie_reasons"] as? [String: String] ?? [:]
        self.updates = entidad.attrs["pending_updates"] as? [String] ?? []
        self.db = entidad.attrs["db_size_mb"] as? Double ?? (Double(entidad.texto("db_size_mb") ?? "") ?? 0)
        self.keep = entidad.attrs["recorder_keep_days"] as? Int ?? (Int(entidad.texto("recorder_keep_days") ?? "") ?? 0)
        self.filter = entidad.attrs["recorder_filter_active"] as? Bool ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Tarjeta {
                VStack(spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Puntaje Global")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("\(Int(score))%")
                                .font(.system(size: 38, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.hogar(score >= 90 ? "green" : (score >= 75 ? "amber" : "red")))
                        }
                        Spacer()
                        Icono(nombre: "mdi:shield-check", tam: 32)
                            .foregroundStyle(Color.hogar(score >= 90 ? "green" : "amber"))
                    }
                    Divider()
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hardware (40%)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(hw) / 100")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(Color.hogar(hw >= 90 ? "green" : "amber"))
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Higiene / App (60%)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(app) / 100")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(Color.hogar(app >= 90 ? "green" : (app >= 75 ? "amber" : "red")))
                        }
                    }
                    NotaInfo(texto: "Fórmula: (\(hw) × 0.4) + (\(app) × 0.6) = \(Int(score)) %")
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if !rec.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recomendaciones del Asesor")
                        .font(.headline)
                    Tarjeta {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(rec.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }, id: \.self) { linea in
                                Text(linea)
                                    .font(.subheadline)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }

            if !zombies.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Entidades Zombie (\(zombies.count))")
                            .font(.headline)
                        Spacer()
                        Text("Afectan puntaje")
                            .font(.caption)
                            .foregroundStyle(Color.hogar("amber"))
                    }
                    Tarjeta {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(zombies.indices, id: \.self) { i in
                                let z = zombies[i]
                                let reason = zreasons[z] ?? "unavailable"
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.caption)
                                        .foregroundStyle(Color.hogar("amber"))
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(z)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                        Text("Motivo: \(reason)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if i < zombies.count - 1 {
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }

            if !updates.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Actualizaciones Pendientes (\(updates.count))")
                        .font(.headline)
                    Tarjeta {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(updates, id: \.self) { u in
                                HStack(spacing: 8) {
                                    Icono(nombre: "mdi:update", tam: 16)
                                        .foregroundStyle(Color.hogar("amber"))
                                    Text(u)
                                        .font(.subheadline)
                                    Spacer()
                                }
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Base de Datos y Recorder")
                    .font(.headline)
                Tarjeta {
                    VStack(spacing: 8) {
                        HStack {
                            Text("Tamaño base de datos")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(String(format: "%.1f", db)) MB")
                                .font(.subheadline.weight(.semibold))
                        }
                        Divider()
                        HStack {
                            Text("Retención del recorder")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(keep) días")
                                .font(.subheadline.weight(.semibold))
                        }
                        Divider()
                        HStack {
                            Text("Filtro include / exclude")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(filter ? "Activo" : "Inactivo")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.hogar(filter ? "green" : "amber"))
                        }
                    }
                }
            }
        }
    }
}

// MARK: UPS y consumo del Home Office (2026-11-12, pedido del dueño: «mucho texto y gráficamente débil»)

/// Dos fichas gráficas en lugar de dos tarjetas de texto truncado: el UPS con un anillo de batería, la autonomía como
/// dato principal y la carga en una barra; el Home Office con los W y una barra contra su escala (verde < 300 W,
/// ámbar < 500 W, rojo arriba). Entidades por `cfg`; lleva a la pantalla de Energía como el web.
struct UpsEnergia: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let cfg: Nodo

    var body: some View {
        let carga = casa.e(cfg.s("bateria"))?.numero
        let uso = casa.e(cfg.s("carga"))?.numero
        let seg = casa.e(cfg.s("autonomia"))?.numero
        let estado = casa.e(cfg.s("estado"))?.estado ?? ""
        let color: Color = estado.contains("OB") || estado.contains("LB") ? .hogar("red") : (estado.contains("OL") ? .hogar("green") : .hogar("amber"))
        let w = casa.e(cfg.s("consumo"))?.numero
        let colorW: Color = (w ?? 0) < 300 ? .hogar("green") : ((w ?? 0) < 500 ? .hogar("amber") : .hogar("red"))
        Button { if let r = cfg.s("nav") { navegar(r, casa: casa, nav: nav) } } label: {
            HStack(alignment: .top, spacing: 10) {
                Tarjeta(padding: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Icono(nombre: "mdi:power-plug-battery", tam: 15).foregroundStyle(color)
                            Text("UPS del ORICO").font(.subheadline.weight(.semibold))   // 0.82: encabezado de tarjeta
                        }
                        HStack(spacing: 10) {
                            Anillo(fraccion: (carga ?? 0) / 100, color: color) {
                                Text(carga.map { "\(Int($0.rounded()))" } ?? "–").font(.title3.weight(.bold)).monospacedDigit()
                            }
                            .frame(width: 56, height: 56)
                            // dentro del recuadro de sección hay menos ancho (2026-11-14): «min» y «autonomía» no se parten, se achican
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text(seg.map { "\(Int(($0 / 60).rounded()))" } ?? "–").font(.title.weight(.bold)).monospacedDigit()
                                    Text("min").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                }
                                .lineLimit(1).minimumScaleFactor(0.6).fixedSize(horizontal: true, vertical: false)
                                Text("autonomía").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            Spacer(minLength: 0)
                        }
                        BarraFina(etiqueta: "Carga", texto: uso.map { "\(Int($0.rounded())) %" } ?? "–", fraccion: (uso ?? 0) / 100, color: color)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Tarjeta(padding: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Icono(nombre: "mdi:desk", tam: 15).foregroundStyle(colorW)
                            Text("Home Office").font(.subheadline.weight(.semibold))
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(w.map { "\(Int($0.rounded()))" } ?? "–").font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                                Text("W").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                            }
                            .lineLimit(1).minimumScaleFactor(0.7)
                            Text("consumo ahora").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxHeight: .infinity, alignment: .center)
                        BarraFina(etiqueta: "Escala", texto: "500 W", fraccion: (w ?? 0) / 500, color: colorW)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.tocable)
        .task { await casa.suscribirExtra(["bateria", "carga", "autonomia", "estado", "consumo"].compactMap { cfg.s($0) }) }
    }
}

/// Anillo de progreso con contenido al centro.
struct Anillo<C: View>: View {
    let fraccion: Double
    let color: Color
    @ViewBuilder let centro: C
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: 7)
            Circle().trim(from: 0, to: max(0.02, min(1, fraccion)))
                .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            centro
        }
    }
}

/// Barra fina con etiqueta a la izquierda y valor a la derecha.
struct BarraFina: View {
    let etiqueta: String
    let texto: String
    let fraccion: Double
    let color: Color
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(etiqueta).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(texto).font(.caption.weight(.semibold)).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.18))
                    Capsule().fill(color).frame(width: max(5, g.size.width * min(1, max(0, fraccion))))
                }
            }
            .frame(height: 6)
        }
    }
}
