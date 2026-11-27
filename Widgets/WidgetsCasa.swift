import AppIntents
import Charts
import SwiftUI
import WidgetKit

/// Widgets de 2026-10-31 (pedido del dueño): Energía por casa (todo el ancho, una por sitio), Humedad con el
/// deshumidificador, Audi Q6 y Estado de la casa. Datos por `Lector` (una plantilla por widget, entidades del manifiesto);
/// iOS los refresca cada 15–30 min. Sin red muestran la última lectura con la hora en naranja.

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
                FondoWidgetLiquidGlass(tinte: TonoWidget.ambar)
            }
        }
        .configurationDisplayName("Energía")
        .description("Consumo ahora, hoy y del mes, la curva de 24 h y quién consume más. Uno por casa.")
        .supportedFamilies([.systemMedium])
    }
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
                FondoWidgetLiquidGlass(tinte: TonoWidget.verde)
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
                FondoWidgetLiquidGlass(tinte: TonoWidget.naranjo)
            }
        }
        .configurationDisplayName("Ford Edge ST")
        .description("Bencina, autonomía y si está en marcha.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

// MARK: - A/C (2026-11-27, app 1.14.0: uno por equipo, en el lugar de los autos)

enum EquipoAire: String, AppEnum {
    case living, master

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Equipo"
    static var caseDisplayRepresentations: [EquipoAire: DisplayRepresentation] = [
        .living: "A/C Living", .master: "A/C Master",
    ]
    var ejemplo: AireEstado { self == .living ? .ejemploLiving : .ejemploMaster }
}

struct ElegirAire: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Aire acondicionado"
    static var description = IntentDescription("Qué A/C muestra el widget.")
    @Parameter(title: "Equipo", default: .living) var equipo: EquipoAire
}

struct ProveedorAire: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> EntradaDe<AireEstado> { EntradaDe(date: .now, dato: .ejemploLiving, vieja: false) }
    func snapshot(for c: ElegirAire, in context: Context) async -> EntradaDe<AireEstado> {
        context.isPreview ? EntradaDe(date: .now, dato: c.equipo.ejemplo, vieja: false)
            : await entrada("aire.\(c.equipo.rawValue)") { await Lector.leerAire(c.equipo.rawValue) }
    }
    func timeline(for c: ElegirAire, in context: Context) async -> Timeline<EntradaDe<AireEstado>> {
        let e = await snapshot(for: c, in: context)
        // prendido: más seguido (iOS igual decide)
        let prox = Date.now.addingTimeInterval(e.dato?.prendido == true ? 10 * 60 : 15 * 60)
        return Timeline(entries: [e], policy: .after(prox))
    }
}

struct AireWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "aire", intent: ElegirAire.self, provider: ProveedorAire()) { e in
            VistaAire(e: e)
                .widgetURL(URL(string: "hogar://clima/\(e.dato?.climate ?? "")"))
                .containerBackground(for: .widget) {
                    FondoWidgetLiquidGlass(tinte: e.dato.map { VistaAire.aspecto($0).color } ?? TonoWidget.celeste)
                }
        }
        .configurationDisplayName("Aire acondicionado")
        .description("Cómo está operando cada A/C: temperatura de la pieza, hacia dónde va, Smart o Manual y el compresor. Uno por equipo.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

/// Mediano (1.15.0): los dos A/C juntos con la única unidad exterior
struct ProveedorAires: TimelineProvider {
    func placeholder(in context: Context) -> EntradaDe<AiresEstado> { EntradaDe(date: .now, dato: .ejemplo, vieja: false) }
    func getSnapshot(in context: Context, completion: @escaping (EntradaDe<AiresEstado>) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await entrada("aires") { await Lector.leerAires() }) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaDe<AiresEstado>>) -> Void) {
        Task {
            let e = await entrada("aires") { await Lector.leerAires() }
            let prox = Date.now.addingTimeInterval(e.dato?.compresor == true ? 10 * 60 : 15 * 60)
            completion(Timeline(entries: [e], policy: .after(prox)))
        }
    }
}

struct AiresWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "aires", provider: ProveedorAires()) { e in
            VistaAires(e: e).containerBackground(for: .widget) {
                FondoWidgetLiquidGlass(tinte: e.dato?.compresor == true ? TonoWidget.celeste : TonoWidget.base)
            }
        }
        .configurationDisplayName("Aire acondicionado · casa")
        .description("Los dos A/C juntos y la unidad exterior (un solo compresor): temperatura, hacia dónde va y qué hace cada uno.")
        .supportedFamilies([.systemMedium])
    }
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
