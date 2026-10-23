import ActivityKit
import SwiftUI
import WidgetKit

/// Extensión de widgets (2026-10-23): «Consumo» para la pantalla bloqueada (bajo el reloj) y de inicio, y la UI de
/// la Live Activity «Consumo en vivo» (pantalla bloqueada + Dynamic Island).
@main
struct HogarWidgets: WidgetBundle {
    var body: some Widget {
        ConsumoWidget()
        ConsumoEnVivoWidget()
    }
}

// MARK: - widget «Consumo»

struct Entrada: TimelineEntry {
    let date: Date
    let sitios: [LecturaSitio]
    let vieja: Bool
}

struct Proveedor: TimelineProvider {
    func placeholder(in context: Context) -> Entrada { Entrada(date: .now, sitios: Lector.ejemplo, vieja: false) }

    func getSnapshot(in context: Context, completion: @escaping (Entrada) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await entrada()) }
    }

    /// iOS reparte el presupuesto de refrescos: pedimos cada 15 min y él decide (en la práctica 15–30 min).
    /// Lo «en vivo» de verdad es la Live Activity.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entrada>) -> Void) {
        Task {
            let e = await entrada()
            completion(Timeline(entries: [e], policy: .after(.now.addingTimeInterval(15 * 60))))
        }
    }

    private func entrada() async -> Entrada {
        let l = await Lector.leerTodo()
        if !l.isEmpty {
            Lector.guardarUltima(l)
            return Entrada(date: .now, sitios: l, vieja: false)
        }
        let (u, t) = Lector.ultima()
        return Entrada(date: t ?? .now, sitios: u, vieja: true)
    }
}

struct ConsumoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "consumo", provider: Proveedor()) { e in
            VistaConsumo(e: e).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Consumo")
        .description("Consumo ahora de los departamentos y el gasto de hoy.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular, .systemSmall])
    }
}

struct VistaConsumo: View {
    let e: Entrada
    @Environment(\.widgetFamily) private var familia

    var body: some View {
        switch familia {
        case .accessoryInline:
            Text(Image(systemName: "bolt.fill")) + Text(" " + e.sitios.map { "\(inicial($0)) \(Formato.potencia($0.w))" }.joined(separator: " · "))
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "bolt.fill").font(.caption2)
                Text(Formato.potencia(e.sitios.compactMap(\.w).reduce(0, +)).replacingOccurrences(of: " ", with: "\n"))
                    .font(.system(.caption, design: .rounded).weight(.semibold)).multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                ForEach(e.sitios) { s in
                    HStack(spacing: 4) {
                        Image(systemName: Formato.armada(s.alarma) ? "lock.fill" : "house.fill").font(.caption2)
                        Text(s.nombre).font(.caption)
                        Spacer(minLength: 2)
                        Text(Formato.potencia(s.w)).font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    }
                }
                pie.font(.caption2).foregroundStyle(.secondary)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Label("Consumo", systemImage: "bolt.fill").font(.caption.weight(.semibold)).foregroundStyle(.yellow)
                ForEach(e.sitios) { s in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(s.nombre).font(.caption)
                            Spacer()
                            Text(Formato.potencia(s.w)).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                        }
                        Text("\(Formato.kwh(s.kwh)) · \(Formato.pesos(s.clp))").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Text(e.date, style: .time).font(.caption2).foregroundStyle(e.vieja ? .orange : .secondary)
            }
        }
    }

    /// Tercera línea del rectangular: el auto si está cargando; si no, el gasto de hoy de las dos casas.
    @ViewBuilder private var pie: some View {
        if let wb = e.sitios.compactMap(\.wb).first(where: { $0 > 50 }) {
            Label("Auto \(Formato.potencia(wb))", systemImage: "bolt.car.fill")
        } else {
            Text("Hoy " + Formato.pesos(e.sitios.compactMap(\.clp).reduce(0, +)) + (e.vieja ? " · sin red" : ""))
        }
    }

    private func inicial(_ s: LecturaSitio) -> String { String(s.nombre.prefix(1)) }
}

// MARK: - Live Activity «Consumo en vivo»

struct ConsumoEnVivoWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ConsumoAtributos.self) { ctx in
            Bloqueo(estado: ctx.state, vieja: ctx.isStale)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let s = ctx.state.sitios
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { if s.indices.contains(0) { SitioIsla(s: s[0]) } }
                DynamicIslandExpandedRegion(.trailing) { if s.indices.contains(1) { SitioIsla(s: s[1]) } }
                DynamicIslandExpandedRegion(.bottom) { PieEnVivo(estado: ctx.state, vieja: ctx.isStale) }
            } compactLeading: {
                Text(s.first.map { compacto($0.w) } ?? "—").monospacedDigit().foregroundStyle(.yellow)
            } compactTrailing: {
                Text(s.count > 1 ? compacto(s[1].w) : "").monospacedDigit().foregroundStyle(.cyan)
            } minimal: {
                Image(systemName: "bolt.fill").foregroundStyle(.yellow)
            }
        }
    }

    /// «0,9k» / «271»: en la isla compacta no caben unidades.
    private func compacto(_ w: Double?) -> String {
        guard let w else { return "—" }
        return w >= 1000 ? String(format: "%.1fk", w / 1000).replacingOccurrences(of: ".", with: ",") : "\(Int(w.rounded()))"
    }
}

private struct Bloqueo: View {
    let estado: ConsumoAtributos.ContentState
    let vieja: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .top) {
                ForEach(estado.sitios) { s in
                    SitioIsla(s: s).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            PieEnVivo(estado: estado, vieja: vieja)
        }
        .foregroundStyle(.white)
    }
}

private struct SitioIsla: View {
    let s: LecturaSitio

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: Formato.armada(s.alarma) ? "lock.fill" : "house.fill").font(.caption2)
                Text(s.nombre).font(.caption)
                if let c = s.casa, c > 0 { Image(systemName: "person.fill").font(.caption2).foregroundStyle(.green) }
            }
            .foregroundStyle(.secondary)
            Text(Formato.potencia(s.w)).font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
                .contentTransition(.numericText())
            Text("\(Formato.kwh(s.kwh)) · \(Formato.pesos(s.clp))").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct PieEnVivo: View {
    let estado: ConsumoAtributos.ContentState
    let vieja: Bool

    var body: some View {
        HStack {
            if let wb = estado.sitios.compactMap(\.wb).first(where: { $0 > 50 }) {
                Label("Auto cargando \(Formato.potencia(wb))", systemImage: "bolt.car.fill").foregroundStyle(.green)
            } else {
                Text("Hoy " + Formato.pesos(estado.sitios.compactMap(\.clp).reduce(0, +)))
            }
            Spacer()
            Text(Date(timeIntervalSince1970: estado.t), style: .time).foregroundStyle(vieja ? .orange : .secondary)
        }
        .font(.caption2)
    }
}
