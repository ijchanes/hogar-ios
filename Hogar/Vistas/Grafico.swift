import SwiftUI
import Charts

/// Rango de tiempo de Energy Custom Graph ("timespan") → fecha de inicio y agregación por defecto.
enum Rango {
    static func inicio(_ span: Nodo?) -> Date {
        let ahora = Date(), cal = Calendar.current
        let hoy = cal.startOfDay(for: ahora)
        let n = Int(span?.d("count") ?? 1)
        switch span?.s("period") ?? "" {
        case "last_60_minutes": return ahora.addingTimeInterval(-3600)
        case "last_24_hours": return ahora.addingTimeInterval(-86400)
        case "last_7_days": return ahora.addingTimeInterval(-7 * 86400)
        case "last_30_days": return ahora.addingTimeInterval(-30 * 86400)
        case "last_12_months":
            let mes = cal.date(from: cal.dateComponents([.year, .month], from: ahora))!
            return cal.date(byAdding: .month, value: -11, to: mes)!
        case "year": return cal.date(from: cal.dateComponents([.year], from: ahora))!
        case "month": return cal.date(from: cal.dateComponents([.year, .month], from: ahora))!
        case "week": return cal.date(byAdding: .day, value: -6, to: hoy)!
        case "day": return cal.date(byAdding: .day, value: -(n - 1), to: hoy)!
        case "hour": return ahora.addingTimeInterval(-Double(n) * 3600)
        default: return hoy   // "energy" (selector de fechas del panel Energía): hoy
        }
    }

    static func periodo(_ agg: String?, desde: Date) -> String {
        if let agg, ["5minute", "hour", "day", "week", "month"].contains(agg) { return agg }
        let h = Date().timeIntervalSince(desde) / 3600
        return h <= 26 ? "5minute" : h <= 24 * 8 ? "hour" : h <= 24 * 95 ? "day" : "month"
    }

    static func unidad(_ p: String) -> Calendar.Component {
        switch p { case "month": return .month; case "week": return .weekOfYear; case "day": return .day; case "hour": return .hour; default: return .minute }
    }
}

struct PuntoSerie: Identifiable {
    let id = UUID()
    let serie: String
    let t: Date
    let v: Double
}

/// Energy Custom Graph del web, nativo: series de estadísticas (mean → líneas, change → barras), apiladas si comparten
/// «stack», colores y ejes del web, y el total del período en las series de barras.
struct GrafNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    var alto: CGFloat = 190
    @State private var datos: [PuntoSerie]?
    @State private var periodo = "hour"

    var body: some View {
        let series = n.ns("series")
        let nombres = series.map { $0.s("n") ?? $0.s("e") ?? "" }
        let colores = series.enumerated().map { Color.hogar($0.element.s("color") ?? Self.paleta[$0.offset % Self.paleta.count]) }
        let barras = series.contains { $0.s("tipo") == "bar" }
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    if let t = n.s("x"), !t.isEmpty { Text(t).font(.subheadline.weight(.semibold)) }
                    Spacer()
                    if barras, let datos, !datos.isEmpty {
                        let u = casa.e(series.first?.s("e"))?.unidad ?? ""
                        Text("\(Fmt.num(datos.map(\.v).reduce(0, +), 1)) \(u)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                if let datos, !datos.isEmpty {
                    Chart(datos) { p in
                        if series.first(where: { ($0.s("n") ?? $0.s("e")) == p.serie })?.s("tipo") == "bar" {
                            BarMark(x: .value("t", p.t, unit: Rango.unidad(periodo)), y: .value("v", p.v))
                                .foregroundStyle(by: .value("Serie", p.serie))
                        } else {
                            if series.first(where: { ($0.s("n") ?? $0.s("e")) == p.serie })?.b("fill") == true, series.count == 1 {
                                AreaMark(x: .value("t", p.t), y: .value("v", p.v))
                                    .foregroundStyle(colores.first!.opacity(0.18).gradient)
                                    .interpolationMethod(.monotone)
                            }
                            LineMark(x: .value("t", p.t), y: .value("v", p.v))
                                .foregroundStyle(by: .value("Serie", p.serie))
                                .interpolationMethod(.monotone)
                        }
                    }
                    .chartForegroundStyleScale(domain: nombres, range: colores)
                    .chartLegend(n.b("leyenda") && series.count > 1 ? .visible : .hidden)
                    .chartYScale(domain: dominio(datos))
                    .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { Text(Fmt.num(v.as(Double.self), 0)) } } }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { v in
                            AxisGridLine()
                            AxisValueLabel {
                                if let d = v.as(Date.self) { Text(Self.etiqueta(d, periodo: periodo, desde: Rango.inicio(n.n("span")))) }
                            }
                        }
                    }
                    .frame(height: alto)
                } else if datos != nil {
                    Text("Sin datos en este período.").font(.footnote).foregroundStyle(.secondary).frame(height: 60)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: alto)
                }
            }
        }
        .task(id: n.s("x").map { $0 + "\(n["span"] ?? "")" } ?? "\(n["span"] ?? "")") { await cargar() }
    }

    private func dominio(_ d: [PuntoSerie]) -> ClosedRange<Double> {
        let vs = d.map(\.v)
        var lo = n.d("ymin") ?? min(0, vs.min() ?? 0)
        var hi = n.d("ymax") ?? (vs.max() ?? 1)
        if n.d("ymin") == nil, n.ns("series").allSatisfy({ $0.s("tipo") != "bar" }), let mn = vs.min(), mn > 0 {
            lo = max(0, mn - (hi - mn) * 0.15)   // líneas que no parten en 0 (temperaturas, %): eje al rango real
        }
        if hi <= lo { hi = lo + 1 }
        return lo...(hi * 1.05)
    }

    private func cargar() async {
        let desde = Rango.inicio(n.n("span"))
        let p = Rango.periodo(n.s("agg"), desde: desde)
        periodo = p
        var out: [PuntoSerie] = []
        let series = n.ns("series")
        for stat in Set(series.map { $0.s("stat") ?? "mean" }) {
            let grupo = series.filter { ($0.s("stat") ?? "mean") == stat }
            let ids = grupo.compactMap { $0.s("e") }
            let r = await casa.estadisticas(ids, desde: desde, periodo: p, tipo: stat == "change" ? "change" : stat)
            for s in grupo {
                guard let e = s.s("e") else { continue }
                let nombre = s.s("n") ?? e
                var pts = r[e] ?? []
                if pts.isEmpty, stat == "mean" {   // sensor sin estadísticas: historial crudo
                    pts = await casa.historial(e, horas: Date().timeIntervalSince(desde) / 3600).puntos
                }
                out += pts.map { PuntoSerie(serie: nombre, t: $0.t, v: $0.v) }
            }
        }
        datos = out
    }

    /// Etiqueta del eje X: hora en rangos de hasta 2 días, día y mes en los más largos, mes en los de un año.
    static func etiqueta(_ d: Date, periodo: String, desde: Date) -> String {
        let h = Date().timeIntervalSince(desde) / 3600
        if periodo == "month" || h > 24 * 95 { return d.formatted(.dateTime.month(.abbreviated)) }
        if h <= 48 { return d.formatted(.dateTime.hour().minute()) }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }

    static let paleta = ["#0A84FF", "#30D158", "#FF9F0A", "#BF5AF2", "#FF375F", "#64D2FF", "#FFD60A", "#5E5CE6"]
}
