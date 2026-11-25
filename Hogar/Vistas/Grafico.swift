import SwiftUI
import Charts

/// Rango de tiempo de Energy Custom Graph ("timespan") → fecha de inicio y agregación por defecto.
/// Selector de período de una vista con gráficos «energy» (energy-date-selection del web): Hoy · Semana · Mes · Año.
@MainActor @Observable
final class PeriodoEnergia {
    var modo = 0
    static let nombres = ["Hoy", "Semana", "Mes", "Año"]
    var inicio: Date {
        let cal = Calendar.current, hoy = cal.startOfDay(for: .now)
        switch modo {
        case 1: return cal.date(byAdding: .day, value: -6, to: hoy)!
        case 2: return cal.date(from: cal.dateComponents([.year, .month], from: .now))!
        case 3: return cal.date(from: cal.dateComponents([.year], from: .now))!
        default: return hoy
        }
    }
    var agregacion: String { ["hour", "day", "day", "month"][modo] }
    static let porDefecto = PeriodoEnergia()
}

struct FechasNodo: View {
    @Environment(PeriodoEnergia.self) private var entorno: PeriodoEnergia?
    var body: some View {
        @Bindable var p = entorno ?? PeriodoEnergia.porDefecto
        SelectorVidrio(opciones: (0..<4).map { ($0, PeriodoEnergia.nombres[$0]) }, seleccion: $p.modo)
    }
}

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

    static func componente(_ u: String?) -> Calendar.Component {
        switch u { case "year": return .year; case "month": return .month; case "week": return .weekOfYear; case "hour": return .hour; default: return .day }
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
    @Environment(\.tituloGrafAfuera) private var tituloAfuera
    @Environment(Casa.self) private var casa
    // opcional: en una hoja de detalle puede no venir; nunca debe botar la app (2026-10-22: «No Observable object»)
    @Environment(PeriodoEnergia.self) private var selectorEntorno: PeriodoEnergia?
    private var selector: PeriodoEnergia { selectorEntorno ?? PeriodoEnergia.porDefecto }
    let n: Nodo
    var alto: CGFloat = 190
    @State private var datos: [PuntoSerie]?
    @State private var periodo = "hour"

    var body: some View {
        let series = n.ns("series")
        let nombres = series.map { $0.s("n") ?? $0.s("e") ?? "" }
        let colores = series.enumerated().map { Color.hogar($0.element.s("color") ?? Self.paleta[$0.offset % Self.paleta.count]) }
        let barras = series.contains { $0.s("tipo") == "bar" }
        // varias series de barras sin grupo «stack» (año en curso vs año anterior): una al lado de la otra, no apiladas
        let agrupar = series.filter { $0.s("tipo") == "bar" }.count > 1 && !series.contains { $0.s("stack") != nil }
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                // 1.7.0: encabezado del lenguaje aprobado (ícono en círculo teñido + título; total en cápsula teñida)
                let tinte = colores.first ?? .hogar("blue")
                HStack(alignment: .center, spacing: 10) {
                    if !tituloAfuera, let t = n.s("x"), !t.isEmpty {
                        let (titulo, rango) = NombreRango.separar(t)
                        Icono(nombre: n.s("i") ?? (barras ? "mdi:chart-bar" : "mdi:chart-line"), tam: 15).foregroundStyle(tinte)
                            .frame(width: 30, height: 30).background(tinte.opacity(0.16), in: Circle())
                        VStack(alignment: .leading, spacing: 0) {
                            Text(titulo).font(.subheadline.weight(.semibold)).lineLimit(1)
                            if let rango { Text(rango).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        }
                    }
                    Spacer(minLength: 6)
                    if barras, let datos, !datos.isEmpty {
                        let u = casa.e(series.first?.s("e"))?.unidad ?? ""
                        let suma = datos.filter { $0.serie == nombres.first }.map(\.v).reduce(0, +)
                        let pesos = u == "CLP" || u == "$" || (series.first?.s("e") ?? "").contains("costo")
                        Text(pesos ? "$\(Fmt.num(suma))" : "\(Fmt.num(suma, suma < 100 ? 1 : 0)) \(u)")
                            .font(.subheadline.bold()).monospacedDigit().foregroundStyle(tinte)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(tinte.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                if let datos, !datos.isEmpty {
                    let dom = dominio(datos)
                    Chart(datos) { p in
                        if series.first(where: { ($0.s("n") ?? $0.s("e")) == p.serie })?.s("tipo") == "bar" {
                            if agrupar {
                                BarMark(x: .value("t", p.t, unit: Rango.unidad(periodo)), y: .value("v", p.v), width: .ratio(0.9))
                                    .foregroundStyle(by: .value("Serie", p.serie))
                                    .position(by: .value("Serie", p.serie))
                                    .cornerRadius(4)
                            } else {
                                BarMark(x: .value("t", p.t, unit: Rango.unidad(periodo)), y: .value("v", p.v))
                                    .foregroundStyle(by: .value("Serie", p.serie))
                                    .cornerRadius(4)
                            }
                        } else {
                            if series.count == 1 {
                                // 1.7.0: una sola línea siempre con área degradada (lenguaje aprobado); el área parte del
                                // piso del eje (no de 0): si no, se pinta fuera de la tarjeta
                                AreaMark(x: .value("t", p.t), yStart: .value("v", dom.lowerBound), yEnd: .value("v", p.v))
                                    .foregroundStyle(LinearGradient(colors: [colores.first!.opacity(0.32), colores.first!.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                                    .interpolationMethod(.monotone)
                            }
                            LineMark(x: .value("t", p.t), y: .value("v", p.v))
                                .foregroundStyle(by: .value("Serie", p.serie))
                                .lineStyle(StrokeStyle(lineWidth: series.count == 1 ? 2.5 : 2, lineCap: .round, lineJoin: .round))
                                .interpolationMethod(.monotone)
                        }
                    }
                    .chartForegroundStyleScale(domain: nombres, range: colores)
                    .chartLegend(.hidden)
                    .chartYScale(domain: dom, type: esLog ? .log : .linear)
                    .clipped()
                    .chartYAxis {
                        if esLog {
                            // escala logarítmica (red, E/S de disco; 2026-11-08): una marca por década dentro del rango
                            AxisMarks(position: .trailing, values: [0.1, 1, 10, 100, 1_000, 10_000].filter { dom.contains($0) }) { v in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2))
                                AxisValueLabel { Text(Fmt.num(v.as(Double.self), (v.as(Double.self) ?? 1) < 1 ? 1 : 0)).font(.caption2).foregroundStyle(.secondary) }
                            }
                        } else {
                            let paso = (dom.upperBound - dom.lowerBound) / 3
                            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2))
                                AxisValueLabel {
                                    if let d = v.as(Double.self) {
                                        Text(d.magnitude >= 10_000 ? HogarFichasNodo.compacto(d, pesos: false) : Fmt.num(d, paso < 2 ? 1 : 0))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        if periodo == "month" {
                            // un año por mes: una letra por mes (E F M A M J J A S O N D), sin líneas verticales
                            AxisMarks(values: .stride(by: .month)) { v in
                                AxisValueLabel {
                                    if let d = v.as(Date.self) { Text(d.formatted(.dateTime.month(.narrow))).font(.caption2).foregroundStyle(.secondary) }
                                }
                            }
                        } else {
                            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                                AxisValueLabel {
                                    if let d = v.as(Date.self) {
                                        Text(Self.etiqueta(d, periodo: periodo, desde: Rango.inicio(n.n("span")))).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .frame(height: alto)
                    .padding(.top, 6)   // la marca de arriba del eje no queda cortada por el borde de la tarjeta
                    // leyenda propia que salta de línea: la de Swift Charts va en una fila y cortaba «Home Office» (31-oct)
                    if n.b("leyenda"), series.count > 1 {
                        Flujo(espacio: 10) {
                            ForEach(Array(nombres.enumerated()), id: \.offset) { i, nombre in
                                HStack(spacing: 4) {
                                    Circle().fill(colores[i]).frame(width: 8, height: 8)
                                    Text(nombre).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                                }
                            }
                        }
                    }
                } else if datos != nil {
                    Text("Sin datos en este período.").font(.footnote).foregroundStyle(.secondary).frame(height: 60)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: alto)
                }
            }
        }
        .task(id: (n.s("x") ?? "") + "\(n["span"] ?? "")" + (esEnergia ? "·\(selector.modo)" : "")) { await cargar() }
    }

    private var esEnergia: Bool { n.n("span")?.s("mode") == "energy" }
    /// eje logarítmico (manifiesto `ylog`, de `logarithmic_scale` del web): el reposo y los picos se leen a la vez
    private var esLog: Bool { n.b("ylog") }

    private func dominio(_ d: [PuntoSerie]) -> ClosedRange<Double> {
        let vs = d.map(\.v)
        // barras apiladas: el máximo es la suma de cada pila, no la barra más alta (si no, se cortan arriba)
        let series = n.ns("series")
        let apiladas = Set(series.filter { $0.s("tipo") == "bar" }.map { $0.s("n") ?? $0.s("e") ?? "" })
        var pila: [Date: Double] = [:]
        for p in d where apiladas.contains(p.serie) { pila[p.t, default: 0] += max(0, p.v) }
        let tope = max(vs.max() ?? 1, pila.values.max() ?? 0)
        if esLog {   // piso del manifiesto (> 0: el log de 0 no existe) y techo con media década de aire
            let piso = max(n.d("ymin") ?? 0.1, 1e-6)
            let techo = max(n.d("ymax") ?? tope * 1.6, piso * 10)
            return piso...(techo.isFinite ? techo : piso * 10)
        }
        var lo = n.d("ymin") ?? min(0, vs.min() ?? 0)
        var hi = n.d("ymax") ?? tope
        if n.d("ymin") == nil, n.ns("series").allSatisfy({ $0.s("tipo") != "bar" }), let mn = vs.min(), mn > 0 {
            lo = max(0, mn - (hi - mn) * 0.15)   // líneas que no parten en 0 (temperaturas, %): eje al rango real
        }
        hi += abs(hi) * 0.08                 // margen arriba para la barra más alta (también con valores negativos)
        if !(hi > lo) || !lo.isFinite || !hi.isFinite { hi = (lo.isFinite ? lo : 0) + 1 }
        if !lo.isFinite { lo = 0 }
        return lo...hi                       // nunca un rango invertido: Swift aborta la app
    }

    private func cargar() async {
        let desde = esEnergia ? selector.inicio : Rango.inicio(n.n("span"))
        let p = esEnergia ? (n.s("agg") ?? selector.agregacion) : Rango.periodo(n.s("agg"), desde: desde)
        periodo = p
        let series = n.ns("series")
        // todas las estadísticas que piden las series y sus cálculos, agrupadas por tipo (mean / change)
        var pedir: [String: Set<String>] = [:]
        for s in series {
            if let e = s.s("e") { pedir[s.s("stat") ?? "mean", default: []].insert(e) }
            for t in s.ns("calc") { if let e = t.s("e") { pedir[t.s("stat") ?? "change", default: []].insert(e) } }
        }
        var datosStat: [String: [String: [Casa.Punto]]] = [:]
        for (tipo, ids) in pedir {
            datosStat[tipo] = await casa.estadisticas(Array(ids), desde: desde, periodo: p, tipo: tipo)
        }
        var out: [PuntoSerie] = []
        for s in series {
            let nombre = s.s("n") ?? s.s("e") ?? ""
            var pts: [Casa.Punto]
            if let calc = s["calc"] as? [Nodo], !calc.isEmpty {
                // serie calculada: Σ (± término) por período; constantes sumadas a cada período
                var acc: [Date: Double] = [:]
                for t in calc where t.s("e") != nil {
                    let signo = t.s("op") == "subtract" ? -1.0 : 1.0
                    for x in datosStat[t.s("stat") ?? "change"]?[t.s("e")!] ?? [] { acc[x.t, default: 0] += signo * x.v }
                }
                let k = calc.compactMap { $0.d("k") }.reduce(0, +)
                pts = acc.sorted { $0.key < $1.key }.map { Casa.Punto(t: $0.key, v: $0.value + k) }
                if acc.isEmpty, calc.allSatisfy({ $0.s("e") == nil }) { continue }   // línea de referencia «Sin uso»
            } else if let e = s.s("e"), let o = s.n("off"), let v = o.d("value"), v != 0 {
                // «time_offset» (año anterior): se piden las estadísticas desplazadas y se corren al período actual. Antes se
                // ignoraba y la serie «año anterior» repetía las barras del año en curso (el doble apilado, 2026-11-11)
                let comp = Rango.componente(o.s("unit"))
                let cal = Calendar.current
                let d0 = cal.date(byAdding: comp, value: Int(v), to: desde) ?? desde
                let crudo = (await casa.estadisticas([e], desde: d0, periodo: p, tipo: s.s("stat") ?? "mean"))[e] ?? []
                pts = crudo.compactMap { x in
                    guard let t = cal.date(byAdding: comp, value: -Int(v), to: x.t), t <= Date() else { return nil }
                    return Casa.Punto(t: t, v: x.v)
                }
            } else if let e = s.s("e") {
                pts = datosStat[s.s("stat") ?? "mean"]?[e] ?? []
                if pts.isEmpty, (s.s("stat") ?? "mean") == "mean" {   // sensor sin estadísticas: historial crudo
                    pts = await casa.historial(e, horas: Date().timeIntervalSince(desde) / 3600).puntos
                }
            } else { continue }
            if let mn = s.d("min") { pts = pts.map { Casa.Punto(t: $0.t, v: max(mn, $0.v)) } }
            if s.s("tipo") != "bar" { pts = Casa.reducir(pts) }
            out += pts.map { PuntoSerie(serie: nombre, t: $0.t, v: $0.v) }
        }
        datos = out
    }

    /// Etiqueta del eje X: hora en rangos de hasta 2 días, día y mes en los más largos, mes en los de un año.
    static func etiqueta(_ d: Date, periodo: String, desde: Date) -> String {
        let h = Date().timeIntervalSince(desde) / 3600
        if periodo == "month" || h > 24 * 95 { return d.formatted(.dateTime.month(.abbreviated)) }
        if h <= 48 { return d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()) }   // «15:00», no «3:00 p.m.»
        return d.formatted(.dateTime.day().month(.abbreviated))
    }

    static let paleta = ["#0A84FF", "#30D158", "#FF9F0A", "#BF5AF2", "#FF375F", "#64D2FF", "#FFD60A", "#5E5CE6"]
}


/// 0.82: el título del gráfico ya está afuera, junto al selector de sus pestañas (TabsNodo)
private struct TituloGrafAfueraKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var tituloGrafAfuera: Bool {
        get { self[TituloGrafAfueraKey.self] }
        set { self[TituloGrafAfueraKey.self] = newValue }
    }
}
