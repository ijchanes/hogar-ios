import SwiftUI
import Charts

/// El gráfico que responde la pregunta de cada dato (2026-11-16, pedido del dueño: «estas gráficas no sirven de nada, son
/// un lindo juguete — aplica para la mayoría de los gráficos de la app»). Reemplaza la línea genérica 1 h · 24 h · 7 d · 30 d:
/// - **viajes** (consumo del viaje del auto): lista horizontal de los últimos recorridos + barras por viaje contra el promedio
/// - **tendencia** (promedios y acumulados de largo plazo: consumo de larga duración, salud, odómetro): un punto por viaje o
///   por día y la curva suavizada (promedio móvil), 90 días, con la variación de 30 días
/// - **energía** (kWh acumulados): barras por hora hoy · por día 30 d · por mes 12 m
/// - **potencia** (W): lo mismo en energía (W medios por hora = Wh), más la curva de hoy
/// - **continua** (temperatura, humedad, CO₂, voltaje…): hoy contra ayer por hora, y 30 d / 12 m como banda mín–máx con el promedio
struct GraficoInteligente: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    let e: Entidad?

    enum Tipo { case viajes, tendencia, energia, potencia, continua }

    /// sufijos de lo que es «largo plazo»: se mira como tendencia, no como serie del día
    static let tendencias = ["_consumo_largo", "_consumo_medio", "_salud_bateria", "_odometro", "_largo_km", "_energia_maxima_hv",
                             "_salud_12_v_capacidad", "_salud_12_v_potencia"]

    var tipo: Tipo {
        if casa.autos.contains(where: { $0.consumo == entidad && $0.viajes != nil }) { return .viajes }
        if Self.tendencias.contains(where: { entidad.hasSuffix($0) }) { return .tendencia }
        let sc = e?.texto("state_class"), dc = e?.texto("device_class")
        if sc == "total_increasing" || (dc == "energy" && sc == "total") { return .energia }
        if dc == "power" { return .potencia }
        return .continua
    }

    var body: some View {
        switch tipo {
        case .viajes: ViajesAuto(auto: casa.autos.first { $0.consumo == entidad })
        case .tendencia: TendenciaSensor(entidad: entidad, e: e)
        case .energia, .potencia: BarrasEnergia(entidad: entidad, e: e, potencia: tipo == .potencia)
        case .continua: ContinuaSensor(entidad: entidad, e: e)
        }
    }
}

// MARK: viajes

struct ViajeAuto: Identifiable, Hashable {
    let inicio, fin: Date
    /// `energia` = kWh (eléctrico) o litros (bencina, 1.5.3: viajes del Ford Edge); `consumo` = kWh/100 km o km/L
    let km, energia, consumo: Double
    let bencina: Bool
    var id: Date { inicio }
}

@MainActor func viajesDe(_ casa: Casa, _ entidad: String?) -> [ViajeAuto] {
    let n = { (d: [String: Any], k: String) in (d[k] as? NSNumber)?.doubleValue }
    return ((entidad.flatMap { casa.e($0)?.attrs["viajes"] } as? [Any]) ?? []).compactMap { x in
        guard let d = x as? [String: Any], let i = n(d, "inicio"), let f = n(d, "fin"), let km = n(d, "km"),
              let e = n(d, "kwh") ?? n(d, "litros"), let c = n(d, "consumo") else { return nil }
        return ViajeAuto(inicio: Date(timeIntervalSince1970: i), fin: Date(timeIntervalSince1970: f), km: km, energia: e, consumo: c,
                         bencina: d["litros"] != nil)
    }
}

/// Últimos recorridos: tarjetas horizontales (el más nuevo primero) y el gráfico de consumo por viaje (1.5.4).
struct ViajesAuto: View {
    @Environment(Casa.self) private var casa
    let auto: Manifiesto.Auto?

    var body: some View {
        let vs = viajesDe(casa, auto?.viajes)
        let ult = Array(vs.suffix(20))
        let bencina = vs.last?.bencina ?? false
        let km = ult.reduce(0) { $0 + $1.km }, en = ult.reduce(0) { $0 + $1.energia }
        // eléctrico: kWh/100 km (menos es mejor) · bencina: km/L (más es mejor)
        let prom = bencina ? (en > 0 ? km / en : 0) : (km > 0 ? 100 * en / km : 0)
        VStack(alignment: .leading, spacing: 12) {
            if vs.isEmpty {
                Text("Todavía no hay viajes guardados.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Últimos recorridos").font(.subheadline.weight(.semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(vs.reversed().prefix(30)) { v in tarjeta(v, prom) }
                    }
                }
                ConsumoViajesChart(viajes: vs)
            }
        }
    }

    private func color(_ c: Double, _ prom: Double, bencina: Bool = false) -> Color {
        guard prom > 0 else { return .hogar("blue") }
        if bencina { return c >= prom * 1.05 ? .hogar("green") : c >= prom * 0.85 ? .hogar("amber") : .hogar("red") }
        return c <= prom * 0.95 ? .hogar("green") : c <= prom * 1.15 ? .hogar("amber") : .hogar("red")
    }

    private func tarjeta(_ v: ViajeAuto, _ prom: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(v.inicio.formatted(.dateTime.weekday(.abbreviated).day().hour().minute())).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Fmt.num(v.consumo, 1)).font(.title3.bold()).foregroundStyle(color(v.consumo, prom, bencina: v.bencina))
                Text(v.bencina ? "km/L" : "kWh/100").font(.caption2).foregroundStyle(.secondary)
            }
            Text("\(Fmt.num(v.km, 1)) km · \(Fmt.num(v.energia, v.bencina ? 2 : 1)) \(v.bencina ? "L" : "kWh")").font(.caption).foregroundStyle(.secondary)
            Text(duracion(v)).font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(10).frame(width: 128, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func duracion(_ v: ViajeAuto) -> String {
        let m = Int(v.fin.timeIntervalSince(v.inicio) / 60)
        if m > 360 { return " " }   // viajes reconstruidos del historial: el inicio no es real
        return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }
}

// MARK: consumo por viaje (1.5.4, pedido del dueño: «estas dos gráficas son muy malas»)

/// Un punto por viaje (tamaño = km; los extremos quedan pegados al borde) y la tendencia ponderada por km; el promedio como
/// referencia. Tocar = el viaje. Eléctrico en kWh/100 km (menos es mejor), bencina en km/L (más es mejor).
struct ConsumoViajesChart: View {
    let viajes: [ViajeAuto]
    var enTarjeta = true
    @State private var sel: Date?

    var body: some View {
        if enTarjeta { Tarjeta(padding: 12) { contenido } } else { contenido }
    }

    private var contenido: some View {
        let vs = Array(viajes.suffix(60))
        let bencina = vs.last?.bencina ?? false
        let unidad = bencina ? "km/L" : "kWh/100 km"
        let km = vs.reduce(0) { $0 + $1.km }, en = vs.reduce(0) { $0 + $1.energia }
        let prom = bencina ? (en > 0 ? km / en : 0) : (km > 0 ? 100 * en / km : 0)
        let (lo, hi) = Self.dominio(vs.map(\.consumo), prom)
        let tendencia = Self.tendenciaKm(vs, bencina: bencina)
        let maxKm = max(vs.map(\.km).max() ?? 1, 1)
        let elegido = sel.flatMap { s in vs.min { abs($0.inicio.timeIntervalSince(s)) < abs($1.inicio.timeIntervalSince(s)) } }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Consumo por viaje").font(.subheadline.weight(.semibold))
                Spacer()
                Text("prom. \(Fmt.num(prom, 1)) \(unidad)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if let v = elegido {
                HStack(spacing: 6) {
                    Text(v.inicio.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    Text("·")
                    Text("\(Fmt.num(v.consumo, 1)) \(unidad)").fontWeight(.semibold)
                    Text("· \(Fmt.num(v.km, 1)) km")
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            } else {
                Text("\(vs.count) viajes · \(Fmt.num(km, 0)) km").font(.caption).foregroundStyle(.secondary)
            }
            if vs.count >= 2 {
                Chart {
                    RuleMark(y: .value("prom", prom)).foregroundStyle(.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    ForEach(vs) { v in
                        PointMark(x: .value("Fecha", v.inicio), y: .value(unidad, min(max(v.consumo, lo), hi)))
                            .symbolSize(24 + 260 * sqrt(v.km / maxKm))
                            // los cortos, tenues: varían mucho y pesan poco en la tendencia
                            .foregroundStyle(Color.hogar("blue").opacity(elegido == v ? 0.95 : 0.12 + 0.5 * sqrt(v.km / maxKm)))
                    }
                    ForEach(tendencia) { p in
                        LineMark(x: .value("Fecha", p.t), y: .value("Tendencia", p.v))
                            .foregroundStyle(Color.hogar("blue")).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.monotone)
                    }
                }
                .chartYScale(domain: lo...hi)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: Self.paso(vs))) { _ in
                        AxisGridLine().foregroundStyle(.clear)
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) }
                .chartXSelection(value: $sel)
                .frame(height: 190)
                NotaInfo(texto: bencina
                         ? "Cada punto es un viaje (más grande y más marcado = más km) y la línea, el consumo de los últimos 150 km. Más km/L es mejor; los viajes cortos y con el motor frío rinden menos. Toca un punto para ver el viaje."
                         : "Cada punto es un viaje (más grande y más marcado = más km) y la línea, el consumo de los últimos 150 km. Menos kWh/100 km es mejor; los viajes muy cortos varían mucho (la batería informa en pasos de 25 Wh). Toca un punto para ver el viaje.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    /// Tendencia por distancia: cada punto es el consumo de los últimos `ventana` km recorridos (energía total ÷ km total), así
    /// un viaje de 2 km casi no la mueve y uno de 160 km sí. Parte cuando ya se juntó la ventana completa.
    static func tendenciaKm(_ vs: [ViajeAuto], bencina: Bool, ventana: Double = 150) -> [Casa.Punto] {
        var out: [Casa.Punto] = []
        for i in vs.indices {
            var km = 0.0, en = 0.0, j = i
            while j >= 0 && km < ventana { km += vs[j].km; en += vs[j].energia; j -= 1 }
            guard km >= ventana * 0.8, en > 0 else { continue }
            out.append(Casa.Punto(t: vs[i].inicio, v: bencina ? km / en : 100 * en / km))
        }
        return out
    }

    /// Eje acotado a lo real: percentiles 15–85 con aire, siempre incluyendo el promedio (los extremos se dibujan en el borde)
    static func dominio(_ xs: [Double], _ prom: Double) -> (Double, Double) {
        let o = xs.sorted()
        guard o.count >= 3 else { return (max(0, (o.first ?? prom) * 0.8), (o.last ?? prom) * 1.2 + 1) }
        let p = { (q: Double) in o[min(o.count - 1, max(0, Int((Double(o.count - 1) * q).rounded())))] }
        let a = min(p(0.15), prom), b = max(p(0.85), prom)
        let aire = max((b - a) * 0.2, 2)
        return (max(0, (a - aire).rounded(.down)), (b + aire).rounded(.up))
    }

    /// días entre etiquetas del eje (≈ 4 etiquetas)
    static func paso(_ vs: [ViajeAuto]) -> Int {
        guard let a = vs.first?.inicio, let b = vs.last?.inicio else { return 7 }
        return max(1, Int((b.timeIntervalSince(a) / 86400 / 4).rounded()))
    }
}

// MARK: tendencia

/// Promedio o acumulado de largo plazo: puntos (por viaje si es el consumo largo del auto; si no, el promedio de cada día)
/// y la curva suavizada, 90 días, con la variación de 30 días.
struct TendenciaSensor: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    let e: Entidad?
    @State private var dias: [Casa.Punto]?

    var body: some View {
        let auto = casa.autos.first { a in a.viajes != nil && entidad.hasSuffix("_consumo_largo") }
        let viajes = viajesDe(casa, auto?.viajes)
        let porViaje = !viajes.isEmpty
        let pts: [Casa.Punto] = porViaje ? viajes.map { Casa.Punto(t: $0.inicio, v: $0.consumo) } : (dias ?? [])
        // la curva parte cuando ya hay 5 puntos (antes, un solo viaje corto la mueve entera) y la variación de 30 días
        // solo se muestra si ese punto de comparación ya tenía 5 detrás
        let suave = Array(Self.movil(pts, ventana: porViaje ? 10 : 7, pesos: porViaje ? viajes.map(\.km) : nil).dropFirst(4))
        let hace30 = suave.last { $0.t <= Date().addingTimeInterval(-30 * 86400) }?.v
        let ultimo = suave.last?.v
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(porViaje ? "Tendencia" : "Tendencia (promedio de 7 días)").font(.subheadline.weight(.semibold))
                    Spacer()
                    if let u = ultimo, let h = hace30, abs(u - h) > 0.05 {
                        Text("\(u > h ? "▲" : "▼") \(Fmt.num(abs(u - h), 1)) en 30 días").font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                if porViaje {
                    ConsumoViajesChart(viajes: viajes, enTarjeta: false)
                } else if pts.count >= 2 {
                    let vs = pts.map(\.v) + suave.map(\.v)
                    Chart {
                        ForEach(pts) { p in
                            PointMark(x: .value("t", p.t), y: .value("v", p.v)).foregroundStyle(Color.hogar("blue").opacity(0.3)).symbolSize(18)
                        }
                        ForEach(suave) { p in
                            LineMark(x: .value("t", p.t), y: .value("v", p.v)).foregroundStyle(Color.hogar("blue"))
                                .lineStyle(StrokeStyle(lineWidth: 2.5)).interpolationMethod(.monotone)
                        }
                    }
                    .chartYScale(domain: DetalleEntidad.rango(vs, barras: false))
                    .frame(height: 200)
                    NotaInfo(texto: "Cada punto es el promedio de un día; la línea, el de 7 días.")
                } else if dias == nil && !porViaje {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    Text("Todavía no hay historia suficiente.").font(.footnote).foregroundStyle(.secondary).frame(height: 60)
                }
            }
        }
        .task {
            guard dias == nil else { return }
            dias = (await casa.estadisticas([entidad], desde: Date().addingTimeInterval(-90 * 86400), periodo: "day", tipo: "mean", crudo: true))[entidad] ?? []
        }
    }

    /// promedio móvil (ponderado si hay pesos)
    static func movil(_ ps: [Casa.Punto], ventana: Int, pesos: [Double]? = nil) -> [Casa.Punto] {
        guard !ps.isEmpty else { return [] }
        return ps.indices.map { i in
            let a = max(0, i - ventana + 1)
            let w = pesos.map { Array($0[a...i]) } ?? Array(repeating: 1.0, count: i - a + 1)
            let sw = w.reduce(0, +)
            let v = zip(ps[a...i], w).reduce(0) { $0 + $1.0.v * $1.1 } / max(sw, 0.0001)
            return Casa.Punto(t: ps[i].t, v: v)
        }
    }
}

// MARK: energía y potencia

/// Barras de energía: por hora hoy (con el total de ayer), por día 30 d, por mes 12 m. Para potencia, la energía sale del
/// promedio de W de cada hora (W medios × 1 h = Wh).
struct BarrasEnergia: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    let e: Entidad?
    let potencia: Bool
    @State private var rango = 0
    @State private var puntos: [Casa.Punto]?
    @State private var ayer: Double?
    private let rangos: [(String, Double, String, Calendar.Component)] = [("Hoy", 0, "hour", .hour), ("Mes", 30, "day", .day), ("Año", 365, "month", .month)]

    private var unidad: String { potencia ? "kWh" : (e?.unidad ?? "kWh") }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SelectorVidrio(opciones: rangos.indices.map { ($0, rangos[$0].0) }, seleccion: $rango)
            Tarjeta(padding: 12) {
                if let puntos, !puntos.isEmpty {
                    let total = puntos.reduce(0) { $0 + $1.v }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(Fmt.num(total, total < 10 ? 2 : 1)) \(unidad)").font(.title3.bold())
                            Text(rango == 0 ? "hoy" : rango == 1 ? "en 30 días" : "en 12 meses").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if rango == 0, let a = ayer { Text("ayer \(Fmt.num(a, a < 10 ? 2 : 1)) \(unidad)").font(.caption).foregroundStyle(.secondary) }
                            if rango == 1 { Text("prom. \(Fmt.num(total / Double(max(puntos.count, 1)), 2))/día").font(.caption).foregroundStyle(.secondary) }
                        }
                        Chart(puntos) { p in
                            BarMark(x: .value("t", p.t, unit: rangos[rango].3), y: .value(unidad, p.v))
                                .foregroundStyle(Color.hogar("orange")).cornerRadius(3)
                        }
                        .frame(height: 200)
                    }
                } else if puntos != nil {
                    Text("Sin historial en este rango.").font(.footnote).foregroundStyle(.secondary).frame(height: 80)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                }
            }
            if potencia && rango == 0 { GraficoSensor(titulo: "Potencia de hoy", entidad: entidad, unidad: "W", color: .hogar("orange"), horas: 24, desdeCero: true) }
        }
        .task(id: rango) {
            puntos = nil
            let cal = Calendar.current
            let r = rangos[rango]
            let desde = rango == 0 ? cal.startOfDay(for: Date()).addingTimeInterval(-86400)
                : rango == 1 ? cal.startOfDay(for: Date()).addingTimeInterval(-29 * 86400)
                : cal.date(byAdding: .month, value: -11, to: cal.dateInterval(of: .month, for: Date())?.start ?? Date()) ?? Date()
            // potencia: W medios por hora → kWh; los días y meses se suman desde las horas
            let per = potencia ? "hour" : r.2
            var p = (await casa.estadisticas([entidad], desde: desde, periodo: per, tipo: potencia ? "mean" : "change", crudo: true))[entidad] ?? []
            if potencia {
                p = p.map { Casa.Punto(t: $0.t, v: max(0, $0.v) / 1000) }
                if rango > 0 { p = Self.agrupar(p, rangos[rango].3) }
            }
            if rango == 0 {
                let hoy = cal.startOfDay(for: Date())
                ayer = p.filter { $0.t < hoy }.reduce(0) { $0 + max(0, $1.v) }
                p = p.filter { $0.t >= hoy }
            }
            puntos = p.map { Casa.Punto(t: $0.t, v: max(0, $0.v)) }
        }
    }

    static func agrupar(_ ps: [Casa.Punto], _ c: Calendar.Component) -> [Casa.Punto] {
        let cal = Calendar.current
        var m: [Date: Double] = [:]
        for p in ps { m[cal.dateInterval(of: c, for: p.t)?.start ?? p.t, default: 0] += p.v }
        return m.keys.sorted().map { Casa.Punto(t: $0, v: m[$0] ?? 0) }
    }
}

// MARK: medidas continuas

/// Hoy contra ayer (por hora) y, en 30 d / 12 m, la banda mín–máx de cada día (o mes) con el promedio.
struct ContinuaSensor: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    let e: Entidad?
    @State private var rango = 0
    @State private var hoy: [Casa.Punto]?
    @State private var ayer: [Casa.Punto] = []
    @State private var banda: [(t: Date, min: Double, prom: Double, max: Double)]?

    var body: some View {
        let u = e?.unidad ?? ""
        VStack(alignment: .leading, spacing: 10) {
            SelectorVidrio(opciones: [(0, "Hoy"), (1, "Mes"), (2, "Año")], seleccion: $rango)
            Tarjeta(padding: 12) {
                if rango == 0 {
                    if let hoy, !hoy.isEmpty {
                        let vs = (hoy + ayer).map(\.v)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Hoy").font(.caption.weight(.semibold)).foregroundStyle(Color.hogar("blue"))
                                Text("· ayer").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Spacer()
                                Text("hoy mín \(Fmt.num(hoy.map(\.v).min(), 1)) · máx \(Fmt.num(hoy.map(\.v).max(), 1)) \(u)").font(.caption).foregroundStyle(.secondary)
                            }
                            Chart {
                                // ayer, corrido 24 h para superponerlo a la misma hora de hoy
                                ForEach(ayer) { p in
                                    LineMark(x: .value("h", p.t.addingTimeInterval(86400)), y: .value(u, p.v), series: .value("s", "ayer"))
                                        .foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).interpolationMethod(.monotone)
                                }
                                ForEach(hoy) { p in
                                    LineMark(x: .value("h", p.t), y: .value(u, p.v), series: .value("s", "hoy"))
                                        .foregroundStyle(Color.hogar("blue")).lineStyle(StrokeStyle(lineWidth: 2.5)).interpolationMethod(.monotone)
                                }
                            }
                            .chartXScale(domain: Calendar.current.startOfDay(for: Date())...Calendar.current.startOfDay(for: Date()).addingTimeInterval(86400))
                            .chartYScale(domain: DetalleEntidad.rango(vs, barras: false))
                            .frame(height: 200)
                        }
                    } else if hoy != nil { Text("Sin historial hoy.").font(.footnote).foregroundStyle(.secondary).frame(height: 80) }
                    else { ProgressView().frame(maxWidth: .infinity, minHeight: 220) }
                } else {
                    if let banda, !banda.isEmpty {
                        let vs = banda.flatMap { [$0.min, $0.max] }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Rango de cada \(rango == 1 ? "día" : "mes") (mín–máx) y su promedio · prom. \(Fmt.num(banda.map(\.prom).reduce(0, +) / Double(banda.count), 1)) \(u)")
                                .font(.caption).foregroundStyle(.secondary)
                            Chart {
                                ForEach(banda, id: \.t) { b in
                                    AreaMark(x: .value("t", b.t), yStart: .value(u, b.min), yEnd: .value(u, b.max))
                                        .foregroundStyle(Color.hogar("blue").opacity(0.18)).interpolationMethod(.monotone)
                                    LineMark(x: .value("t", b.t), y: .value(u, b.prom))
                                        .foregroundStyle(Color.hogar("blue")).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.monotone)
                                }
                            }
                            .chartYScale(domain: DetalleEntidad.rango(vs, barras: false))
                            .frame(height: 200)
                        }
                    } else if banda != nil { Text("Sin historial en este rango.").font(.footnote).foregroundStyle(.secondary).frame(height: 80) }
                    else { ProgressView().frame(maxWidth: .infinity, minHeight: 220) }
                }
            }
        }
        .task(id: rango) {
            let cal = Calendar.current
            if rango == 0 {
                let h0 = cal.startOfDay(for: Date())
                var p = (await casa.estadisticas([entidad], desde: h0.addingTimeInterval(-86400), periodo: "hour", tipo: "mean", crudo: true))[entidad] ?? []
                if p.isEmpty { p = await casa.historial(entidad, horas: 48).puntos }
                ayer = p.filter { $0.t < h0 }
                hoy = p.filter { $0.t >= h0 }
            } else {
                banda = nil
                let per = rango == 1 ? "day" : "month"
                let desde = rango == 1 ? cal.startOfDay(for: Date()).addingTimeInterval(-29 * 86400)
                    : cal.date(byAdding: .month, value: -11, to: cal.dateInterval(of: .month, for: Date())?.start ?? Date()) ?? Date()
                async let mn = casa.estadisticas([entidad], desde: desde, periodo: per, tipo: "min", crudo: true)
                async let mx = casa.estadisticas([entidad], desde: desde, periodo: per, tipo: "max", crudo: true)
                async let pr = casa.estadisticas([entidad], desde: desde, periodo: per, tipo: "mean", crudo: true)
                let (a, b, c) = await (mn, mx, pr)
                let mins = Dictionary((a[entidad] ?? []).map { ($0.t, $0.v) }, uniquingKeysWith: { x, _ in x })
                let maxs = Dictionary((b[entidad] ?? []).map { ($0.t, $0.v) }, uniquingKeysWith: { x, _ in x })
                banda = (c[entidad] ?? []).map { p in (p.t, mins[p.t] ?? p.v, p.v, maxs[p.t] ?? p.v) }
            }
        }
    }
}
