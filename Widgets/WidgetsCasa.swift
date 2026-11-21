import AppIntents
import Charts
import SwiftUI
import WidgetKit

/// Widgets de 2026-10-31 (pedido del dueño): Energía por casa (todo el ancho, una por sitio), Humedad con el
/// deshumidificador, Audi Q6 y Estado de la casa. Datos por `Lector` (una plantilla por widget, entidades del manifiesto);
/// iOS los refresca cada 15–30 min. Sin red muestran la última lectura con la hora en naranja.

// MARK: - Fondo Liquid Glass para widgets

/// Fondo Liquid Glass para widgets: material translúcido con iluminación ambiental y bisel refractivo con gradiente
struct FondoWidgetLiquidGlass: View {
    @Environment(\.colorScheme) private var colorScheme
    var tinte: Color = .accentColor

    var body: some View {
        ZStack {
            if colorScheme == .dark {
                Color(uiColor: .systemBackground)
                Circle()
                    .fill(tinte.opacity(0.18))
                    .frame(width: 140, height: 140)
                    .blur(radius: 40)
                    .offset(x: -45, y: -45)
                Circle()
                    .fill(Color.white.opacity(0.04))
                    .frame(width: 160, height: 160)
                    .blur(radius: 45)
                    .offset(x: 45, y: 45)
            } else {
                Color(uiColor: .systemGroupedBackground)
                Circle()
                    .fill(tinte.opacity(0.15))
                    .frame(width: 150, height: 150)
                    .blur(radius: 40)
                    .offset(x: -40, y: -40)
                Circle()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: 160, height: 160)
                    .blur(radius: 35)
                    .offset(x: 40, y: 40)
            }
            Rectangle()
                .fill(.ultraThinMaterial)
            Rectangle()
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(colorScheme == .dark ? 0.35 : 0.70), location: 0),
                            .init(color: .white.opacity(colorScheme == .dark ? 0.08 : 0.20), location: 0.35),
                            .init(color: .clear, location: 0.65),
                            .init(color: tinte.opacity(colorScheme == .dark ? 0.25 : 0.40), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        }
    }
}

// MARK: - elegir la casa

enum CasaWidget: String, AppEnum {
    case terralta, marbella

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Casa"
    static var caseDisplayRepresentations: [CasaWidget: DisplayRepresentation] = [
        .terralta: "Terralta", .marbella: "Marbella",
    ]
    var sitio: Sitio { Sitio.porId(rawValue) }
}

struct ElegirCasa: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Casa"
    static var description = IntentDescription("Qué casa muestra el widget.")
    @Parameter(title: "Casa", default: .terralta) var casa: CasaWidget
}

/// Humedad: por defecto Marbella (la casa de veraneo, con deshumidificador)
struct ElegirCasaHumedad: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Casa"
    static var description = IntentDescription("Qué casa muestra el widget.")
    @Parameter(title: "Casa", default: .marbella) var casa: CasaWidget
}

struct EntradaDe<T>: TimelineEntry {
    let date: Date
    let dato: T?
    let vieja: Bool
}

/// Lee, guarda la lectura buena y, si falla, devuelve la última guardada marcada como vieja.
private func entrada<T: Codable>(_ clave: String, _ leer: () async -> T?) async -> EntradaDe<T> {
    if let v = await leer() {
        CacheWidget.guardar(v, clave)
        return EntradaDe(date: .now, dato: v, vieja: false)
    }
    if let (v, t) = CacheWidget.leer(T.self, clave) { return EntradaDe(date: t, dato: v, vieja: true) }
    return EntradaDe(date: .now, dato: nil, vieja: true)
}

private let cada15 = { Date.now.addingTimeInterval(15 * 60) }

// MARK: - Energía (todo el ancho, una por casa)

struct ProveedorEnergia: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> EntradaDe<EnergiaSitio> { EntradaDe(date: .now, dato: .ejemplo, vieja: false) }
    func snapshot(for c: ElegirCasa, in context: Context) async -> EntradaDe<EnergiaSitio> {
        context.isPreview ? placeholder(in: context) : await entrada("energia.\(c.casa.rawValue)") { await Lector.leerEnergia(c.casa.sitio) }
    }
    func timeline(for c: ElegirCasa, in context: Context) async -> Timeline<EntradaDe<EnergiaSitio>> {
        Timeline(entries: [await snapshot(for: c, in: context)], policy: .after(cada15()))
    }
}

struct EnergiaCasaWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "energia-casa", intent: ElegirCasa.self, provider: ProveedorEnergia()) { e in
            VistaEnergia(e: e).containerBackground(for: .widget) {
                FondoWidgetLiquidGlass(tinte: .yellow)
            }
        }
        .configurationDisplayName("Energía")
        .description("Consumo ahora, hoy y del mes, la curva de 24 h y quién consume más. Uno por casa.")
        .supportedFamilies([.systemMedium])
    }
}

struct VistaEnergia: View {
    let e: EntradaDe<EnergiaSitio>

    var body: some View {
        if let d = e.dato {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Label(d.nombre, systemImage: "bolt.fill").font(.caption.weight(.semibold)).foregroundStyle(.yellow)
                    Spacer()
                    Text(e.date, style: .time).font(.caption2).foregroundStyle(e.vieja ? .orange : .secondary)
                }
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Formato.potencia(d.w)).font(.system(.title, design: .rounded).weight(.semibold))
                            .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                        fila("Hoy", d.kwh, d.clp)
                        fila("Mes", d.kwhMes, d.clpMes)
                    }
                    .frame(width: 118, alignment: .leading)
                    curva(d)
                }
                Spacer(minLength: 0)
                let top = d.top.filter { $0.w >= 30 }
                HStack(spacing: 4) {
                    if top.isEmpty {
                        Text("Nada grande encendido\(d.precio.map { " · kWh \(Formato.pesos($0))" } ?? "")")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    ForEach(top.prefix(3), id: \.self) { q in
                        Text("\(q.nombre) \(Formato.potencia(q.w))")
                            .font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.yellow.opacity(0.15), in: Capsule())
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            SinDatos(icono: "bolt.fill", texto: "Abre Hogar para iniciar sesión")
        }
    }

    /// 24 barras de una hora (kW medio) desde las 48 medias horas (2026-11-04, pedido del dueño: la curva no se veía y
    /// los números del eje no ayudaban). Eje X por categoría (el índice numérico con `.ratio` dejaba barras de ancho 0),
    /// sin eje Y: arriba el pico con su hora, abajo la hora de inicio, la del medio y «ahora». La hora del pico en ámbar.
    @ViewBuilder private func curva(_ d: EnergiaSitio) -> some View {
        let horas = Self.porHora(d.curva)
        let fin = Self.ultimaMediaHora(e.date)
        let pico = horas.indices.max { horas[$0] < horas[$1] }
        VStack(alignment: .leading, spacing: 2) {
            if let p = pico, horas[p] > 0 {
                Text("pico \(kwTexto(horas[p])) kW · \(Self.hora(fin, menos: horas.count - p))")
                    .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
            }
            Chart {
                ForEach(Array(horas.enumerated()), id: \.offset) { i, kw in
                    BarMark(x: .value("Hora", String(i)), y: .value("kW", kw), width: .ratio(0.75))
                        .foregroundStyle(i == pico ? Color.orange : Color.yellow.opacity(0.85))
                        .cornerRadius(1.5)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...max(0.1, (horas.max() ?? 0) * 1.05))
            HStack {
                Text(Self.hora(fin, menos: horas.count))
                Spacer()
                Text(Self.hora(fin, menos: horas.count / 2))
                Spacer()
                Text("ahora")
            }
            .font(.system(size: 8)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// kW medio por hora: pares de medias horas desde la más nueva hacia atrás.
    static func porHora(_ medias: [Double]) -> [Double] {
        var r: [Double] = []
        var i = medias.count
        while i >= 2 { r.insert((medias[i - 1] + medias[i - 2]) / 2, at: 0); i -= 2 }
        return r
    }

    /// La muestra más nueva del sensor es la del último :00 o :30 (time_pattern /30).
    static func ultimaMediaHora(_ t: Date) -> Date {
        let s = t.timeIntervalSince1970
        return Date(timeIntervalSince1970: s - s.truncatingRemainder(dividingBy: 1800))
    }

    static func hora(_ fin: Date, menos h: Int) -> String {
        fin.addingTimeInterval(-Double(h) * 3600).formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
    }

    private func fila(_ t: String, _ kwh: Double?, _ clp: Double?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t).font(.system(size: 9)).foregroundStyle(.secondary)
            Text("\(Formato.kwh(kwh)) · \(Formato.pesos(clp))").font(.caption2.weight(.medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func kwTexto(_ kw: Double) -> String {
        (kw < 10 ? String(format: "%.1f", kw) : String(format: "%.0f", kw)).replacingOccurrences(of: ".", with: ",")
    }
}

extension EnergiaSitio {
    static let ejemplo = EnergiaSitio(id: "terralta", nombre: "Terralta", w: 930, kwh: 16.6, clp: 3890, kwhMes: 786,
                                      clpMes: 184_960, precio: 235,
                                      curva: (0..<48).map { 0.5 + 0.8 * abs(sin(Double($0) / 7)) },
                                      top: [EquipoW(nombre: "Luces", w: 274), EquipoW(nombre: "Dispositivos", w: 50),
                                            EquipoW(nombre: "Purificador", w: 30)])
}

// MARK: - Humedad (Marbella por defecto, con el deshumidificador)

struct ProveedorHumedad: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> EntradaDe<HumedadSitio> { EntradaDe(date: .now, dato: .ejemplo, vieja: false) }
    func snapshot(for c: ElegirCasaHumedad, in context: Context) async -> EntradaDe<HumedadSitio> {
        context.isPreview ? placeholder(in: context) : await entrada("humedad.\(c.casa.rawValue)") { await Lector.leerHumedad(c.casa.sitio) }
    }
    func timeline(for c: ElegirCasaHumedad, in context: Context) async -> Timeline<EntradaDe<HumedadSitio>> {
        Timeline(entries: [await snapshot(for: c, in: context)], policy: .after(cada15()))
    }
}

struct HumedadWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "humedad", intent: ElegirCasaHumedad.self, provider: ProveedorHumedad()) { e in
            VistaHumedad(e: e).containerBackground(for: .widget) {
                FondoWidgetLiquidGlass(tinte: .cyan)
            }
        }
        .configurationDisplayName("Humedad")
        .description("La pieza más húmeda, el promedio y el deshumidificador.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct VistaHumedad: View {
    let e: EntradaDe<HumedadSitio>
    @Environment(\.widgetFamily) private var familia

    var body: some View {
        // la cifra grande = la humedad que controla el equipo (su pieza), si el sitio tiene deshumidificador (1.0.7)
        if let d = e.dato, let max = d.control.map({ PiezaValor(nombre: d.piezaControl ?? "Control", valor: $0) }) ?? d.piezas.first {
            switch familia {
            case .accessoryCircular:
                Gauge(value: min(100, max.valor), in: 0...100) {
                    Image(systemName: "drop.fill")
                } currentValueLabel: { Text("\(Int(max.valor.rounded()))") }
                .gaugeStyle(.accessoryCircular)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label(max.nombre, systemImage: "drop.fill").font(.caption).lineLimit(1)
                    Text(pct(max.valor)).font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    if d.deshum != nil { deshum(d) }
                }
            case .systemMedium:
                HStack(alignment: .top, spacing: 12) {
                    resumen(d, max).frame(width: 130, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(d.piezas.prefix(6), id: \.self) { p in
                            HStack(spacing: 6) {
                                Text(p.nombre).font(.caption2).lineLimit(1).frame(width: 52, alignment: .leading)
                                ProgressView(value: min(1, p.valor / 100)).tint(color(p.valor))
                                Text(pct(p.valor)).font(.caption2.weight(.medium)).monospacedDigit()
                                    .frame(width: 34, alignment: .trailing)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            default:
                resumen(d, max)
            }
        } else {
            SinDatos(icono: "drop.fill", texto: "Sin sensores de humedad")
        }
    }

    private func resumen(_ d: HumedadSitio, _ max: PiezaValor) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Label(d.nombre, systemImage: "drop.fill").font(.caption.weight(.semibold)).foregroundStyle(.cyan)
                Spacer(minLength: 0)
            }
            Text(pct(max.valor)).font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
                .foregroundStyle(color(max.valor)).minimumScaleFactor(0.7)
            Text(max.nombre).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            if d.deshum != nil { deshum(d, conGasto: false) }
            // gasto del mes y hora en su propia línea (2026-11-21, pedido del dueño: «Espera · 6… · $2.089» salía cortado)
            HStack(spacing: 4) {
                if d.deshum != nil, let c = d.clpMes { Text("\(Formato.pesos(c)) mes ·") }
                Text(e.date, style: .time).foregroundStyle(e.vieja ? .orange : .secondary)
            }
            .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
        }
    }

    /// Deshumidificador en una línea corta (2026-11-01, pedido del dueño: ícono en vez de texto, gasto del mes, menos
    /// texto). 1.0.7: el estado sale de la clave de sensor.deshumificador_motivo (lo mismo que la app): secando, partiendo,
    /// espera hasta el techo, pausa por ventana, depósito lleno, deshabilitado, de noche, fuga
    private func deshum(_ d: HumedadSitio, conGasto: Bool = true) -> some View {
        let (icono, texto, tono) = Self.estado(d)
        return HStack(spacing: 4) {
            Image(systemName: icono)
            Text(texto)
            if conGasto, let c = d.clpMes { Text("· \(Formato.pesos(c))").foregroundStyle(.secondary) }
        }
        .font(.caption2).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
        .foregroundStyle(tono)
    }

    static func estado(_ d: HumedadSitio) -> (String, String, Color) {
        let ambar = Color(red: 1, green: 0.7, blue: 0)
        switch d.clave {
        case "secando": return ("dehumidifier.fill", "Secando", .green)
        case "partiendo": return ("dehumidifier", "Partiendo", .green)
        case "espera": return ("dehumidifier", d.techo.map { "Parte en \(Int($0)) %" } ?? "En espera", .secondary)
        case "pausa": return ("window.vertical.open", "Pausa · ventana", .teal)
        case "deposito": return ("cup.and.saucer.fill", (d.motivo ?? "").hasPrefix("Depósito") ? "Vaciar depósito" : "Revisar desagüe", ambar)
        case "deshabilitado": return ("power", "Deshabilitado", .secondary)
        case "noche": return ("moon.fill", "Noche", .secondary)
        case "bloqueo": return ("drop.triangle.fill", "Fuga · rearmar", .red)
        case "apagado": return ("power", "Apagado", .secondary)
        default:   // HA sin el sensor de motivo: como antes
            return (d.deshum != "on" ? "power" : d.deshumidificando ? "dehumidifier.fill" : "dehumidifier",
                    d.deshum != "on" ? "apagado" : d.deshumidificando ? "secando " + Formato.potencia(d.deshumW) : "en espera",
                    d.deshumidificando ? .green : .secondary)
        }
    }

    /// semáforo del Hogar: ámbar desde el techo del programa (lo que el deshumidificador mantiene; 65 si no hay), rojo desde 75 %
    private var techo: Double { e.dato?.techo ?? 65 }
    private func color(_ v: Double) -> Color { v >= 75 ? .red : v >= techo ? Color(red: 1, green: 0.7, blue: 0) : .primary }
    private func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) %" } ?? "—" }
}

extension HumedadSitio {
    static let ejemplo = HumedadSitio(id: "marbella", nombre: "Marbella", promedio: 65,
                                      piezas: [PiezaValor(nombre: "Antonia", valor: 67.9), PiezaValor(nombre: "Visitas", valor: 67.4),
                                               PiezaValor(nombre: "Master", valor: 65), PiezaValor(nombre: "Living", valor: 62.8)],
                                      deshum: "on", meta: 62, deshumW: 540, clpMes: 4_350,
                                      motivo: "Secando", clave: "secando", control: 67.9, piezaControl: "Antonia", techo: 68)
}

// MARK: - Audi Q6

struct ProveedorAuto: TimelineProvider {
    var cual = "q6"
    private var clave: String { cual == "q6" ? "auto" : "auto.\(cual)" }
    func placeholder(in context: Context) -> EntradaDe<AutoEstado> {
        EntradaDe(date: .now, dato: cual == "edge" ? .ejemploEdge : .ejemplo, vieja: false)
    }
    func getSnapshot(in context: Context, completion: @escaping (EntradaDe<AutoEstado>) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await entrada(clave) { await Lector.leerAuto(cual) }) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaDe<AutoEstado>>) -> Void) {
        Task {
            let e = await entrada(clave) { await Lector.leerAuto(cual) }
            // cargando: más seguido (iOS igual decide)
            let prox = Date.now.addingTimeInterval(e.dato?.cargando == true ? 10 * 60 : 15 * 60)
            completion(Timeline(entries: [e], policy: .after(prox)))
        }
    }
}

struct AutoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "audi-q6", provider: ProveedorAuto()) { e in
            VistaAuto(e: e).containerBackground(for: .widget) {
                FondoWidgetLiquidGlass(tinte: .red)
            }
        }
        .configurationDisplayName("Audi Q6")
        .description("Carga, autonomía y si está cargando o en marcha.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

/// Ford Edge ST (2026-11-15, pedido del dueño): el mismo widget del Audi con la bencina (% del estanque) y su autonomía.
struct FordEdgeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ford-edge", provider: ProveedorAuto(cual: "edge")) { e in
            VistaAuto(e: e, edge: true).containerBackground(for: .widget) {
                FondoWidgetLiquidGlass(tinte: .blue)
            }
        }
        .configurationDisplayName("Ford Edge ST")
        .description("Bencina, autonomía y si está en marcha.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

struct VistaAuto: View {
    let e: EntradaDe<AutoEstado>
    var edge = false
    @Environment(\.widgetFamily) private var familia

    @ViewBuilder private func logo(_ tam: CGFloat) -> some View {
        if edge { Image(systemName: "car.side.fill").font(.system(size: tam)) } else { LogoAudi(tam: tam) }
    }
    private var nombreCorto: String { edge ? "Edge" : "Q6" }
    private var nombreLargo: String { edge ? "Ford Edge ST" : "Audi Q6" }

    var body: some View {
        if let d = e.dato {
            let carga = d.carga ?? 0
            switch familia {
            case .accessoryCircular:
                Gauge(value: min(100, carga), in: 0...100) {
                    if edge { Image(systemName: "fuelpump.fill") }
                    else if d.cargando { Image(systemName: "bolt.fill") } else { AnillosAudi().frame(width: 20, height: 7) }
                } currentValueLabel: { Text("\(Int(carga.rounded()))") }
                .gaugeStyle(.accessoryCircular)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label { Text(nombreLargo) } icon: { logo(11) }.font(.caption)
                    Text("\(Int(carga.rounded())) % · \(km(d.autonomia))")
                        .font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    Label(estado(d), systemImage: d.cargando ? "bolt.fill" : d.enMarcha ? "road.lanes" : "parkingsign")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            default:
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label { Text(nombreCorto) } icon: { logo(14) }.font(.caption.weight(.semibold))
                        Spacer(minLength: 0)
                        if edge { Image(systemName: "fuelpump.fill").font(.caption2).foregroundStyle(.secondary) }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(Int(carga.rounded()))").font(.system(.largeTitle, design: .rounded).weight(.semibold))
                        Text("%").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                    ProgressView(value: min(1, carga / 100)).tint(carga < 20 ? .red : edge ? .orange : .green)
                    Text(km(d.autonomia)).font(.caption.weight(.medium)).monospacedDigit()
                    Spacer(minLength: 0)
                    Label(estado(d), systemImage: d.cargando ? "bolt.fill" : d.enMarcha ? "road.lanes" : "parkingsign")
                        .font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(d.cargando ? .green : d.enMarcha ? .blue : .secondary)
                    Text(e.date, style: .time).font(.system(size: 9)).foregroundStyle(e.vieja ? .orange : .secondary)
                }
            }
        } else {
            SinDatos(icono: "car.side.fill", texto: "Sin datos del auto")
        }
    }

    private func km(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) km" } ?? "— km" }

    /// Corto (2026-11-01: «Estacionado · hace 24 min» no cabía): el ícono dice el estado y el texto solo el dato
    private func estado(_ d: AutoEstado) -> String {
        if d.cargando { return Formato.potencia(d.wallboxW) }
        if d.enMarcha { return "En marcha" }
        guard let l = d.lectura else { return "Estacionado" }
        let min = max(0, Int(Date.now.timeIntervalSince(l) / 60))
        return min < 60 ? "\(min) min" : min < 48 * 60 ? "\(min / 60) h" : "\(min / 1440) d"
    }
}

extension AutoEstado {
    static let ejemplo = AutoEstado(carga: 75.5, autonomia: 361, enMarcha: false, wallboxW: 0,
                                    lectura: .now.addingTimeInterval(-3 * 3600), consumo: 19.8)
    static let ejemploEdge = AutoEstado(carga: 62, autonomia: 410, enMarcha: false, wallboxW: nil,
                                        lectura: .now.addingTimeInterval(-5 * 3600), consumo: 8.4)
}

// MARK: - Estado de la casa

struct ProveedorCasa: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> EntradaDe<CasaEstado> { EntradaDe(date: .now, dato: .ejemplo, vieja: false) }
    func snapshot(for c: ElegirCasa, in context: Context) async -> EntradaDe<CasaEstado> {
        context.isPreview ? placeholder(in: context) : await entrada("casa.\(c.casa.rawValue)") { await Lector.leerCasa(c.casa.sitio) }
    }
    func timeline(for c: ElegirCasa, in context: Context) async -> Timeline<EntradaDe<CasaEstado>> {
        Timeline(entries: [await snapshot(for: c, in: context)], policy: .after(cada15()))
    }
}

struct EstadoCasaWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "estado-casa", intent: ElegirCasa.self, provider: ProveedorCasa()) { e in
            VistaCasa(e: e).containerBackground(for: .widget) {
                FondoWidgetLiquidGlass(tinte: .blue)
            }
        }
        .configurationDisplayName("Estado de la casa")
        .description("Alarma, quién está, luces encendidas, ventanas y puerta, temperatura y humedad.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

struct VistaCasa: View {
    let e: EntradaDe<CasaEstado>
    @Environment(\.widgetFamily) private var familia

    var body: some View {
        if let d = e.dato {
            let armada = Formato.armada(d.alarma)
            switch familia {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label(d.nombre, systemImage: armada ? "lock.fill" : "house.fill").font(.caption)
                    Text(personas(d.personas) + " · \(d.luces ?? 0) luces").font(.caption.weight(.semibold))
                    Text(aberturas(d)).font(.caption2).foregroundStyle(.secondary)
                }
            default:
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label(d.nombre, systemImage: "house.fill").font(.caption.weight(.semibold))
                        Spacer(minLength: 0)
                        Image(systemName: armada ? "lock.fill" : "lock.open").font(.caption)
                            .foregroundStyle(armada ? .green : .secondary)
                    }
                    fila("person.2.fill", personas(d.personas), (d.personas ?? 0) > 0 ? .green : .secondary)
                    fila("lightbulb.fill", "\(d.luces ?? 0) encendidas", (d.luces ?? 0) > 0 ? .yellow : .secondary)
                    fila("window.vertical.open", ventanas(d.ventanas), (d.ventanas ?? 0) > 0 ? .blue : .secondary)
                    fila("door.left.hand.\(d.puertaAbierta == true ? "open" : "closed")",
                         d.puertaAbierta == true ? "Puerta abierta" : "Puerta cerrada",
                         d.puertaAbierta == true ? .orange : .secondary)
                    Spacer(minLength: 0)
                    HStack {
                        Text("\(grados(d.temp)) · \(pct(d.hum))").font(.caption2.weight(.medium)).monospacedDigit()
                        Spacer()
                        Text(e.date, style: .time).font(.system(size: 9)).foregroundStyle(e.vieja ? .orange : .secondary)
                    }
                }
            }
        } else {
            SinDatos(icono: "house.fill", texto: "Abre Hogar para iniciar sesión")
        }
    }

    private func fila(_ icono: String, _ texto: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icono).font(.caption2).foregroundStyle(color).frame(width: 14)
            Text(texto).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func personas(_ n: Int?) -> String { guard let n else { return "—" }; return n == 0 ? "Casa vacía" : "\(n) en casa" }
    private func ventanas(_ n: Int?) -> String {
        guard let n, n > 0 else { return "Ventanas cerradas" }
        return n == 1 ? "1 ventana abierta" : "\(n) ventanas abiertas"
    }
    private func aberturas(_ d: CasaEstado) -> String {
        ventanas(d.ventanas) + (d.puertaAbierta == true ? " · puerta abierta" : "")
    }
    private func grados(_ v: Double?) -> String { v.map { String(format: "%.1f°", $0).replacingOccurrences(of: ".", with: ",") } ?? "—" }
    private func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) %" } ?? "—" }
}

extension CasaEstado {
    static let ejemplo = CasaEstado(id: "terralta", nombre: "Terralta", alarma: "disarmed", personas: 2, luces: 6,
                                    ventanas: 1, puertaAbierta: false, temp: 21.8, hum: 57)
}

// MARK: - común

struct SinDatos: View {
    let icono: String
    let texto: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icono).font(.title3).foregroundStyle(.secondary)
            Text(texto).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}
