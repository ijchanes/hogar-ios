import SwiftUI
import Charts

/// Detalle de las fichas del deshumidificador (2026-11-14, pedido del dueño): gráfico y acumulados por hora, día, mes y año
/// de tiempo de ejecución, ciclos, extracción y consumo. Todo sale de las estadísticas de HA: kWh = cambio de
/// `sensor.deshumificador_energy`; el tiempo de ejecución y los ciclos se estiman de la potencia (fracción de cada intervalo
/// con el equipo funcionando); extracción = horas × tasa de extracción.
enum MetricaDeshum: String, Identifiable {
    case horas, ciclos, extraccion, consumo
    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .horas: "Tiempo del compresor"
        case .ciclos: "Ciclos del compresor"
        case .extraccion: "Extracción"
        case .consumo: "Consumo"
        }
    }
    var unidad: String {
        switch self {
        case .horas: "h"
        case .ciclos: ""
        case .extraccion: "L"
        case .consumo: "kWh"
        }
    }
    var color: Color {
        switch self {
        case .horas: .blue
        case .ciclos: .purple
        case .extraccion: .teal
        case .consumo: .orange
        }
    }
    var decimales: Int { self == .ciclos ? 0 : (self == .consumo ? 2 : 1) }
}

struct DeshumDetalle: View {
    @Environment(Casa.self) private var casa
    let metrica: MetricaDeshum

    private struct Bin { let t: Date; let dt: Double; let w: Double; let kwh: Double }
    private enum Rango: String, CaseIterable, Identifiable {
        case hora = "Hora", dia = "Día", mes = "Mes", anio = "Año"
        var id: String { rawValue }
        var comp: Calendar.Component {
            switch self { case .hora: .hour; case .dia: .day; case .mes: .month; case .anio: .year }
        }
        var cuantas: Int { switch self { case .hora: 24; case .dia: 30; case .mes: 12; case .anio: 5 } }
    }

    @State private var rango: Rango = .dia
    @State private var horarios: [Bin]?
    @State private var finos: [Bin]?
    @State private var seleccion: Date?

    private let idPot = "sensor.deshumificador_power"
    private let idEnergia = "sensor.deshumificador_energy"
    private let idTasa = "sensor.tasa_extraccion_deshumificador"

    var body: some View {
        let tasa = casa.e(idTasa)?.numero ?? 1.5
        ScrollView {
            VStack(spacing: 16) {
                if let h = horarios, let f = finos {
                    acumulados(h, f, tasa)
                    Tarjeta(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            Picker("", selection: $rango) { ForEach(Rango.allCases) { Text($0.rawValue).tag($0) } }
                                .pickerStyle(.segmented)
                            grafico(rango == .hora ? f : h, tasa)
                        }
                    }
                    Text("Tiempo y ciclos estimados de la potencia medida; extracción = horas × \(Fmt.num(tasa, 2)) L/h.")
                        .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(16)
        }
        .navigationTitle(metrica.titulo)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: casa.fase == .conectada) {
            guard casa.fase == .conectada else { return }
            await cargar()
        }
    }

    // MARK: datos

    private func cargar() async {
        let ahora = Date()
        async let hp = casa.estadisticas([idPot], desde: ahora.addingTimeInterval(-86400 * 800), periodo: "hour", tipo: "mean", crudo: true)
        async let he = casa.estadisticas([idEnergia], desde: ahora.addingTimeInterval(-86400 * 800), periodo: "hour", tipo: "change", crudo: true)
        async let fp = casa.estadisticas([idPot], desde: ahora.addingTimeInterval(-86400 * 2), periodo: "5minute", tipo: "mean", crudo: true)
        async let fe = casa.estadisticas([idEnergia], desde: ahora.addingTimeInterval(-86400 * 2), periodo: "5minute", tipo: "change", crudo: true)
        let (a, b, c, d) = await (hp, he, fp, fe)
        horarios = Self.bins(a[idPot] ?? [], b[idEnergia] ?? [], dt: 1)
        finos = Self.bins(c[idPot] ?? [], d[idEnergia] ?? [], dt: 5.0 / 60)
    }

    private static func bins(_ p: [Casa.Punto], _ e: [Casa.Punto], dt: Double) -> [Bin] {
        let kwh = Dictionary(e.map { ($0.t, max(0, $0.v)) }, uniquingKeysWith: { a, _ in a })
        return p.sorted { $0.t < $1.t }.map { Bin(t: $0.t, dt: dt, w: $0.v, kwh: kwh[$0.t] ?? 0) }
    }

    /// Valor por intervalo: (fracción en marcha × dt, ciclo nuevo, kWh).
    private func medir(_ bins: [Bin]) -> [(t: Date, h: Double, c: Double, k: Double)] {
        let encendidos = bins.map(\.w).filter { $0 > 20 }.sorted()
        let pRun = max(50, encendidos.isEmpty ? 100 : encendidos[Int(Double(encendidos.count - 1) * 0.9)])
        var prev = 0.0
        return bins.map { b in
            let f = b.w > 20 ? min(1, b.w / pRun) : 0
            defer { prev = f }
            return (b.t, f * b.dt, (prev == 0 && f > 0) ? 1 : 0, b.kwh)
        }
    }

    private func valor(_ x: (t: Date, h: Double, c: Double, k: Double), _ tasa: Double) -> Double {
        switch metrica {
        case .horas: x.h
        case .ciclos: x.c
        case .extraccion: x.h * tasa
        case .consumo: x.k
        }
    }

    /// Suma por tramo del calendario (hora, día, mes, año).
    private func agrupar(_ bins: [Bin], _ comp: Calendar.Component, _ tasa: Double) -> [(Date, Double)] {
        let cal = Calendar.current
        var acc: [Date: Double] = [:]
        for x in medir(bins) {
            guard let ini = cal.dateInterval(of: comp, for: x.t)?.start else { continue }
            acc[ini, default: 0] += valor(x, tasa)
        }
        return acc.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private func total(_ bins: [Bin], _ comp: Calendar.Component, _ tasa: Double) -> Double {
        let ini = Calendar.current.dateInterval(of: comp, for: Date())?.start ?? Date()
        return agrupar(bins, comp, tasa).first(where: { $0.0 == ini })?.1 ?? 0
    }

    // MARK: vistas

    private func texto(_ v: Double) -> String { "\(Fmt.num(v, metrica.decimales))\(metrica.unidad.isEmpty ? "" : " " + metrica.unidad)" }

    private func acumulados(_ h: [Bin], _ f: [Bin], _ tasa: Double) -> some View {
        let items: [(String, Double)] = [("Esta hora", total(f, .hour, tasa)), ("Hoy", total(h, .day, tasa)),
                                         ("Este mes", total(h, .month, tasa)), ("Este año", total(h, .year, tasa))]
        return Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Acumulado").font(.subheadline.bold())
                HStack(spacing: 8) {
                    ForEach(items, id: \.0) { it in
                        VStack(spacing: 4) {
                            Text(texto(it.1)).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            Text(it.0).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(metrica.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    private func grafico(_ bins: [Bin], _ tasa: Double) -> some View {
        let cal = Calendar.current
        let todo = agrupar(bins, rango.comp, tasa)
        // tramos continuos (los vacíos en 0) hasta el actual
        var serie: [(Date, Double)] = []
        let d = Dictionary(todo.map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
        var t = cal.dateInterval(of: rango.comp, for: Date())?.start ?? Date()
        for _ in 0..<rango.cuantas {
            serie.insert((t, d[t] ?? 0), at: 0)
            t = cal.date(byAdding: rango.comp, value: -1, to: t) ?? t
        }
        let sel = seleccion.flatMap { s in serie.min(by: { abs($0.0.timeIntervalSince(s)) < abs($1.0.timeIntervalSince(s)) }) }
        let formato: Date.FormatStyle = {
            switch rango {
            case .hora: .dateTime.hour()
            case .dia: .dateTime.day().month(.abbreviated)
            case .mes: .dateTime.month(.abbreviated)
            case .anio: .dateTime.year()
            }
        }()
        return VStack(alignment: .leading, spacing: 8) {
            if let s = sel {
                Text("\(s.0.formatted(formato)) · \(texto(s.1))").font(.caption.bold()).foregroundStyle(metrica.color)
            } else {
                Text("\(metrica.titulo) por \(rango.rawValue.lowercased()) · total \(texto(serie.reduce(0) { $0 + $1.1 }))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(serie, id: \.0) { p in
                    BarMark(x: .value("Tramo", p.0, unit: rango.comp), y: .value(metrica.titulo, p.1))
                        .foregroundStyle(metrica.color.gradient)
                        .opacity(sel == nil || sel?.0 == p.0 ? 1 : 0.4)
                }
            }
            .chartXSelection(value: $seleccion)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: rango == .hora ? 6 : 6)) { _ in
                AxisGridLine(); AxisValueLabel(format: formato) } }
            .frame(height: 240)
        }
    }
}
