import ActivityKit
import SwiftUI
import WidgetKit

/// Extensión de widgets (2026-10-23): «Consumo» para la pantalla bloqueada (bajo el reloj) y de inicio, y la UI de
/// la Live Activity «Consumo en vivo» (pantalla bloqueada + Dynamic Island). Desde 2026-10-24 también la Live
/// Activity «Wallbox cargando».
@main
struct HogarWidgets: WidgetBundle {
    var body: some Widget {
        ConsumoWidget()
        EnergiaCasaWidget()   // 2026-10-31: WidgetsCasa.swift
        HumedadWidget()
        AutoWidget()
        FordEdgeWidget()   // 2026-11-15
        AireWidget()   // 2026-11-27: uno por A/C
        AiresWidget()   // 2026-11-27 (1.15.0): los dos juntos, mediano
        EstadoCasaWidget()
        ConsumoEnVivoWidget()
        WallboxEnVivoWidget()
        NivelAutoEnVivoWidget()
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
            VistaConsumo(e: e).containerBackground(for: .widget) {
                FondoWidgetLiquidGlass(tinte: .orange)
            }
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

// MARK: - Live Activity «Wallbox cargando» (2026-10-24)

struct WallboxEnVivoWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WallboxAtributos.self) { ctx in
            BloqueoWallbox(atr: ctx.attributes, estado: ctx.state, vieja: ctx.isStale)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let e = ctx.state, fin = e.estado == "Terminada"
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(fin ? "Terminada" : WallboxTexto.estado(e.estado), systemImage: "bolt.car.fill")
                        .font(.caption).foregroundStyle(.green)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                    Text(fin ? Formato.kwh(e.kwh) : Formato.potencia(e.w)).font(.title3.weight(.semibold)).monospacedDigit()
                    if let soc = e.soc { Text("\(Int(soc.rounded())) %").font(.caption).foregroundStyle(.green).monospacedDigit() }
                }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if let soc = e.soc { BarraCargaAuto(soc: soc, eta80: fin ? nil : e.eta80) }
                        PieWallbox(atr: ctx.attributes, estado: e)
                    }
                }
            } compactLeading: {
                Image(systemName: "bolt.car.fill").foregroundStyle(.green)
            } compactTrailing: {
                // en la isla compacta no caben unidades largas: kW cargando, kWh al terminar
                Text(fin ? (e.kwh.map { String(format: "%.0f", $0) + "kWh" } ?? "—")
                         : (e.w.map { String(format: "%.1fk", $0 / 1000).replacingOccurrences(of: ".", with: ",") } ?? "—"))
                    .monospacedDigit().foregroundStyle(.green)
            } minimal: {
                Image(systemName: "bolt.car.fill").foregroundStyle(.green)
            }
        }
    }
}

enum WallboxTexto {
    /// Los mismos textos del Hogar (WallboxPanel.estados)
    static let estados = ["Charging": "Cargando", "Ready": "Listo", "Disconnected": "Desconectado",
                          "Connected: waiting car demand": "Esperando al auto", "Paused by user": "En pausa",
                          "Scheduled": "Programado", "Waiting for next schedule": "Programado", "Locked": "Bloqueado",
                          "Error": "Error", "Terminada": "Carga terminada"]
    static func estado(_ e: String?) -> String { e.map { estados[$0] ?? $0 } ?? "Cargando" }

    static func km(_ v: Double?) -> String? { v.map { "+\(Int($0.rounded())) km" } }
}

private struct BloqueoWallbox: View {
    let atr: WallboxAtributos
    let estado: WallboxAtributos.ContentState
    let vieja: Bool

    var body: some View {
        let fin = estado.estado == "Terminada"
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.car.fill").foregroundStyle(.green)
                Text("Wallbox · \(atr.sitio)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(WallboxTexto.estado(estado.estado)).font(.caption.weight(.semibold))
                    .foregroundStyle(fin ? .secondary : Color.green)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(Formato.kwh(estado.kwh)).font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                if let km = WallboxTexto.km(estado.km) { Text(km).font(.subheadline).foregroundStyle(.secondary) }
                Spacer()
                if !fin {
                    Text(Formato.potencia(estado.w)).font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit().foregroundStyle(.green)
                }
            }
            if let soc = estado.soc {   // % del auto mientras carga (estimado con el wallbox) y la hora del 80 %
                BarraCargaAuto(soc: soc, eta80: fin ? nil : estado.eta80)
            }
            PieWallbox(atr: atr, estado: estado)
                .foregroundStyle(vieja && !fin ? .orange : .secondary)
        }
        .foregroundStyle(.white)
    }
}

/// Carga del auto (1.27.0, pedido del dueño: «porcentaje de carga en la Live Activity como barra horizontal en verde»): barra gruesa
/// verde con la marca del 80 % y el % adentro; a la derecha, a qué hora llega al 80 %.
private struct BarraCargaAuto: View {
    let soc: Double
    let eta80: Double?
    var body: some View {
        let f = CGFloat(min(1, max(0, soc / 100)))
        HStack(spacing: 8) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16))
                    Capsule().fill(LinearGradient(colors: [Color(red: 0.14, green: 0.70, blue: 0.30), .green], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(g.size.height, g.size.width * f))
                    Rectangle().fill(Color.white.opacity(0.5)).frame(width: 1.5, height: g.size.height * 0.6)
                        .offset(x: g.size.width * 0.8)
                    Text("\(Int(soc.rounded())) %").font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.leading, 8)
                }
            }
            .frame(height: 18)
            if let e = eta80 {
                Label(Date(timeIntervalSince1970: e).formatted(date: .omitted, time: .shortened), systemImage: "flag.checkered")
                    .font(.caption2).foregroundStyle(.secondary).labelStyle(.titleAndIcon).fixedSize()
            }
        }
    }
}

private struct PieWallbox: View {
    let atr: WallboxAtributos
    let estado: WallboxAtributos.ContentState

    var body: some View {
        let inicio = Date(timeIntervalSince1970: atr.inicio)
        HStack {
            if estado.estado == "Terminada" {
                // duración total, fija
                Text("\(Self.duracion(Date(timeIntervalSince1970: estado.t).timeIntervalSince(inicio))) · \(Formato.pesos(estado.clp))")
            } else {
                Text(inicio, style: .timer).monospacedDigit()   // corre solo, sin pushes
                Text("· \(Formato.pesos(estado.clp))")
            }
            Spacer()
            Text("desde \(inicio.formatted(date: .omitted, time: .shortened))")
        }
        .font(.caption2)
    }

    static func duracion(_ s: TimeInterval) -> String {
        let m = max(0, Int(s) / 60)
        return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }
}


// MARK: - Live Activity «Nivel bajo» (2026-11-13)

struct NivelAutoEnVivoWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NivelAutoAtributos.self) { ctx in
            BloqueoNivel(atr: ctx.attributes, estado: ctx.state)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let a = ctx.attributes, e = ctx.state
            let color: Color = (e.nivel ?? 100) < a.umbral / 2 ? .red : .orange
            let icono = a.gasolina ? "fuelpump.fill" : "battery.25percent"
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(a.titulo, systemImage: icono).font(.caption).foregroundStyle(color)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(e.nivel.map { "\(Int($0.rounded())) %" } ?? "—").font(.title3.weight(.semibold)).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(a.nombre + (e.km.map { " · ~\(Int($0.rounded())) km" } ?? "")).font(.caption).foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: icono).foregroundStyle(color)
            } compactTrailing: {
                Text(e.nivel.map { "\(Int($0.rounded()))%" } ?? "—").monospacedDigit().foregroundStyle(color)
            } minimal: {
                Image(systemName: icono).foregroundStyle(color)
            }
        }
    }
}

private struct BloqueoNivel: View {
    let atr: NivelAutoAtributos
    let estado: NivelAutoAtributos.ContentState

    var body: some View {
        let n = estado.nivel
        let color: Color = (n ?? 100) < atr.umbral / 2 ? .red : .orange
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: atr.gasolina ? "fuelpump.fill" : "battery.25percent").foregroundStyle(color)
                Text(atr.titulo).font(.caption.weight(.semibold)).foregroundStyle(color)
                Spacer()
                Text(atr.nombre).font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(n.map { "\(Int($0.rounded())) %" } ?? "—").font(.system(.largeTitle, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                if let km = estado.km { Text("~\(Int(km.rounded())) km").font(.subheadline).foregroundStyle(.secondary) }
                Spacer()
            }
            ProgressView(value: min(1, max(0, (n ?? 0) / 100))).tint(color)
            HStack {
                Text(atr.gasolina ? "Hora de cargar bencina" : "Hora de cargar el auto")
                Spacer()
                Text("lectura \(Date(timeIntervalSince1970: estado.t).formatted(date: .omitted, time: .shortened))")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
    }
}
