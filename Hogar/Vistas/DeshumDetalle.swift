import SwiftUI
import Charts

/// Detalle de las fichas del deshumidificador (2026-11-14, pedido del dueño): gráfico y acumulados por hora, día, mes y año
/// de tiempo de ejecución, ciclos, extracción y consumo. Todo sale de las estadísticas de HA: kWh = cambio de
/// `sensor.deshumificador_energy`; el tiempo de ejecución y los ciclos se estiman de la potencia (fracción de cada intervalo
/// con el equipo funcionando); extracción = horas × tasa de extracción.
enum MetricaDeshum: String, Identifiable {
    case horas, ciclos, extraccion, consumo, costo
    var id: String { rawValue }
    var titulo: String {
        switch self {
        case .horas: "Tiempo del compresor"
        case .ciclos: "Ciclos del compresor"
        case .extraccion: "Extracción"
        case .consumo: "Consumo"
        case .costo: "Costo"
        }
    }
    var unidad: String {
        switch self {
        case .horas: "h"
        case .ciclos: ""
        case .extraccion: "L"
        case .consumo: "kWh"
        case .costo: "$"
        }
    }
    var color: Color {
        switch self {
        case .horas: .blue
        case .ciclos: .purple
        case .extraccion: .teal
        case .consumo: .orange
        case .costo: .green
        }
    }
    var decimales: Int { self == .ciclos || self == .costo ? 0 : (self == .consumo ? 2 : 1) }
}

struct DeshumDetalle: View {
    @Environment(Casa.self) private var casa
    let metrica: MetricaDeshum
    /// solo la fila de costos (Hoy · Mes · Fin de mes · Fin de año) para la tarjeta de Clima
    var compacto = false

    private struct Bin { let t: Date; let dt: Double; let w: Double; let kwh: Double; let precio: Double }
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
    /// arranques del compresor (enchufe a «on») de los últimos 10 días: el conteo exacto, igual al «ciclos hoy» de HA
    @State private var arranques: [Date] = []

    private let idPot = "sensor.deshumificador_power"
    // arranques del compresor (2026-11-21; antes el enchufe, que contaba ventilador y encendidos de segundos)
    private let idEnchufe = "binary_sensor.deshumificador_secando"
    private let idEnergia = "sensor.deshumificador_energy"
    private let idTasa = "sensor.tasa_extraccion_deshumificador"
    private let idPrecio = "sensor.costo_kwh_tarifa_variable"
    /// kWh típicos por mes (`PERFIL_KWH` de deshumidificador_resumen.py): casa de veraneo, el ritmo de un mes no dice nada del año
    static let perfilKwh: [Int: Double] = [1: 57.6, 2: 57.6, 3: 1.3, 4: 2.7, 5: 15.6, 6: 12.7, 7: 12.6, 8: 12.5, 9: 6.0, 10: 10.0, 11: 10.0, 12: 34.9]

    var body: some View {
        let tasa = casa.e(idTasa)?.numero ?? 1.5
        if compacto {
            Group {
                if let h = horarios {
                    let pr = proyecciones(h, tasa)
                    HStack(spacing: 8) {
                        ForEach([("Hoy", total(h, .day, tasa)), ("Mes", total(h, .month, tasa)), ("Fin de mes", pr.mes), ("Fin de año", pr.anio)], id: \.0) { it in
                            VStack(spacing: 4) {
                                Icono(nombre: "mdi:cash", tam: 14).foregroundStyle(metrica.color)
                                Text(Self.pesos(it.1)).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                                Text(it.0).font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 60) }
            }
            .task(id: casa.fase == .conectada) {
                guard casa.fase == .conectada else { return }
                await cargar()
            }
        } else {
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
                    NotaInfo(texto: "Tiempo y ciclos del compresor, de la potencia medida (ciclos exactos los últimos 10 días; antes, estimados por la duración media de un ciclo). Extracción = horas de compresor × la tasa según la humedad del aire (ahora \(Fmt.num(tasa, 2)) L/h); la de hoy en la ficha la integra HA minuto a minuto y se calibra con cada llenado del depósito.")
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
    }

    // MARK: datos

    private func cargar() async {
        let ahora = Date()
        async let hp = casa.estadisticas([idPot], desde: ahora.addingTimeInterval(-86400 * 800), periodo: "hour", tipo: "mean", crudo: true)
        async let he = casa.estadisticas([idEnergia], desde: ahora.addingTimeInterval(-86400 * 800), periodo: "hour", tipo: "change", crudo: true)
        // 5 minutos: lo que guarda el recorder (10 días). Ahí los ciclos son arranques reales del compresor; con promedios por hora dos
        // arranques en horas seguidas se juntaban en uno (2026-11-14: el detalle decía 5 y el compresor había arrancado 11 veces)
        async let fp = casa.estadisticas([idPot], desde: ahora.addingTimeInterval(-86400 * 10), periodo: "5minute", tipo: "mean", crudo: true)
        async let fe = casa.estadisticas([idEnergia], desde: ahora.addingTimeInterval(-86400 * 10), periodo: "5minute", tipo: "change", crudo: true)
        async let pr = casa.estadisticas([idPrecio], desde: ahora.addingTimeInterval(-86400 * 800), periodo: "hour", tipo: "mean", crudo: true)
        async let ar = casa.encendidos(idEnchufe, dias: 10)
        let (a, b, c, d, q) = await (hp, he, fp, fe, pr)
        arranques = await ar
        let actual = casa.e(idPrecio)?.numero ?? 185
        let precios = Dictionary((q[idPrecio] ?? []).map { ($0.t, $0.v) }, uniquingKeysWith: { x, _ in x })
        let h = Self.bins(a[idPot] ?? [], b[idEnergia] ?? [], dt: 1, precios: precios, actual: actual)
        let f = Self.bins(c[idPot] ?? [], d[idEnergia] ?? [], dt: 5.0 / 60, precios: precios, actual: actual)
        finos = f
        // día, mes y año: lo fino donde existe y las horas antes de eso (sin contar dos veces el tramo en común)
        if let ini = f.first?.t { horarios = h.filter { $0.t < ini } + f } else { horarios = h }
    }

    private static func bins(_ p: [Casa.Punto], _ e: [Casa.Punto], dt: Double, precios: [Date: Double], actual: Double) -> [Bin] {
        let kwh = Dictionary(e.map { ($0.t, max(0, $0.v)) }, uniquingKeysWith: { a, _ in a })
        let cal = Calendar.current
        return p.sorted { $0.t < $1.t }.map { x in
            // precio de la hora (tarifa horaria); sin dato, el último conocido
            let hora = cal.dateInterval(of: .hour, for: x.t)?.start ?? x.t
            return Bin(t: x.t, dt: dt, w: x.v, kwh: kwh[x.t] ?? 0, precio: precios[hora] ?? actual)
        }
    }

    /// Valor por intervalo: (fracción en marcha × dt, ciclo nuevo, kWh).
    /// Ciclos: en los tramos de 5 min, cada arranque (de < 20 W a > 20 W); en los de una hora (más de 10 días atrás) no se ven los
    /// arranques, así que se estiman = horas en marcha ÷ duración media de un ciclo medida en los tramos finos.
    private func medir(_ bins: [Bin]) -> [(t: Date, h: Double, c: Double, k: Double, p: Double)] {
        let encendidos = bins.map(\.w).filter { $0 > 20 }.sorted()
        let pRun = max(50, encendidos.isEmpty ? 100 : encendidos[Int(Double(encendidos.count - 1) * 0.9)])
        var prev = 0.0
        let base = bins.map { b -> (t: Date, h: Double, arranque: Bool, fino: Bool, k: Double, p: Double) in
            let f = b.w > 20 ? min(1, b.w / pRun) : 0
            defer { prev = f }
            return (b.t, f * b.dt, prev == 0 && f > 0, b.dt < 1, b.kwh, b.kwh * b.precio)
        }
        let finos = base.filter(\.fino)
        // en los tramos finos, los arranques reales del enchufe que caen en cada tramo (los posteriores al último tramo, al último)
        let ini = finos.first?.t ?? .distantFuture, ultimo = finos.last?.t
        var porTramo: [Date: Double] = [:]
        if !arranques.isEmpty, let ultimo {
            let tiempos = finos.map(\.t)
            for a in arranques where a >= ini {
                let i = tiempos.lastIndex(where: { $0 <= a }) ?? 0
                porTramo[a > ultimo ? ultimo : tiempos[i], default: 0] += 1
            }
        }
        let usarHistorial = !arranques.isEmpty
        let n = usarHistorial ? Double(arranques.filter { $0 >= ini }.count) : Double(finos.filter(\.arranque).count)
        let durCiclo = n > 0 ? max(0.1, finos.reduce(0) { $0 + $1.h } / n) : 1
        return base.map { x in
            (x.t, x.h, x.fino ? (usarHistorial ? porTramo[x.t] ?? 0 : (x.arranque ? 1 : 0)) : x.h / durCiclo, x.k, x.p)
        }
    }

    private func valor(_ x: (t: Date, h: Double, c: Double, k: Double, p: Double), _ tasa: Double) -> Double {
        switch metrica {
        case .horas: x.h
        case .ciclos: x.c
        case .extraccion: x.h * tasa
        case .consumo: x.k
        case .costo: x.p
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

    private func texto(_ v: Double) -> String {
        metrica == .costo ? Self.pesos(v) : "\(Fmt.num(v, metrica.decimales))\(metrica.unidad.isEmpty ? "" : " " + metrica.unidad)"
    }
    static func pesos(_ v: Double) -> String { "$" + Fmt.num(v.rounded(), 0) }

    /// Proyección del mes (a la fecha + días que faltan × promedio de los últimos 7 días) y del año (a la fecha + resto del mes
    /// proyectado + meses que faltan según el perfil típico: no se proyecta «a este ritmo», casa de veraneo).
    private func proyecciones(_ h: [Bin], _ tasa: Double) -> (mes: Double, anio: Double) {
        let cal = Calendar.current, hoy = Date()
        let mes = total(h, .month, tasa), anio = total(h, .year, tasa)
        let diaMes = cal.component(.day, from: hoy)
        let dias = cal.range(of: .day, in: .month, for: hoy)?.count ?? 30
        let sem = agrupar(h.filter { $0.t >= hoy.addingTimeInterval(-7 * 86400) }, .day, tasa).reduce(0) { $0 + $1.1 } / 7
        let proyMes = mes + sem * Double(max(0, dias - diaMes))
        let mesActual = cal.component(.month, from: hoy)
        let kwhAnio = agruparKwh(h)
        // $/kWh efectivo del año (o el precio actual) para valorar los meses que faltan
        let pKwh: Double = {
            if metrica == .costo { return kwhAnio > 0.5 ? total(h, .year, tasa) / kwhAnio : (casa.e(idPrecio)?.numero ?? 185) }
            return 1
        }()
        let faltan = ((mesActual + 1)...max(mesActual + 1, 12)).filter { $0 <= 12 }.reduce(0.0) { $0 + (Self.perfilKwh[$1] ?? 0) } * pKwh
        return (proyMes, anio - mes + proyMes + faltan)
    }

    private func agruparKwh(_ bins: [Bin]) -> Double {
        let ini = Calendar.current.dateInterval(of: .year, for: Date())?.start ?? Date()
        return bins.filter { $0.t >= ini }.reduce(0) { $0 + $1.kwh }
    }

    private func acumulados(_ h: [Bin], _ f: [Bin], _ tasa: Double) -> some View {
        let items: [(String, Double)] = [("Esta hora", total(f, .hour, tasa)), ("Hoy", total(h, .day, tasa)),
                                         ("Este mes", total(h, .month, tasa)), ("Este año", total(h, .year, tasa))]
        return Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Acumulado").font(.subheadline.bold())
                fila(items)
                if metrica == .costo || metrica == .consumo {
                    let pr = proyecciones(h, tasa)
                    Text("Proyección").font(.subheadline.bold()).padding(.top, 4)
                    fila([("Fin de mes", pr.mes), ("Fin de año", pr.anio)])
                }
            }
        }
    }

    private func fila(_ items: [(String, Double)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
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
