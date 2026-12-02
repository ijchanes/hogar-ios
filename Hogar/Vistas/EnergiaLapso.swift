import SwiftUI
import Charts

// MARK: Día · Mes · Año en toda Energía (1.8.0, 2026-11-25, pedido del dueño: «en toda la sección energía me está faltando poder
// separar el consumo diario, mes y año; en Wallbox me falta la proyección año que tenemos en Infra»).
// Un solo selector bajo las pestañas (se recuerda, `energia.lapso`) y la misma cabecera en las cinco: la cifra del periodo, la
// comparación con el periodo anterior a la misma altura, las columnas del periodo (horas · días · meses) y su proyección.

enum Lapso: String, CaseIterable {
    case dia, mes, anio

    static let opciones: [(String, String)] = [("dia", "Día"), ("mes", "Mes"), ("anio", "Año")]

    /// «hoy» · «este mes» · «este año» (para «Auto · este mes»)
    var nombre: String { switch self { case .dia: "hoy"; case .mes: "este mes"; case .anio: "este año" } }
    /// lo que abarca el periodo y lo que es cada columna
    var abarca: Calendar.Component { switch self { case .dia: .day; case .mes: .month; case .anio: .year } }
    var columna: Calendar.Component { switch self { case .dia: .hour; case .mes: .day; case .anio: .month } }
    var anterior: String { switch self { case .dia: "Ayer a esta hora"; case .mes: "Mes anterior a la fecha"; case .anio: "Año anterior a la fecha" } }
    var anteriorCorto: String { switch self { case .dia: "vs ayer"; case .mes: "vs mes ant."; case .anio: "vs año ant." } }
    var proyeccion: String { switch self { case .dia: "Cierre del día"; case .mes: "Fin de mes"; case .anio: "Fin de año" } }
    var porColumna: String { switch self { case .dia: "Por hora"; case .mes: "Por día"; case .anio: "Por mes" } }
    /// «/día» del promedio en las filas
    var sufijo: String { switch self { case .dia: "/h"; case .mes: "/día"; case .anio: "/mes" } }

    func inicio(_ ahora: Date = Date(), desfase: Int = 0) -> Date {
        let base = Calendar.current.dateInterval(of: abarca, for: ahora)!.start
        return desfase == 0 ? base : Calendar.current.date(byAdding: abarca, value: desfase, to: base)!
    }
    /// fin del rango: en el periodo actual (desfase == 0), hasta la hora en curso; en un periodo pasado (cerrado), el fin completo
    func fin(_ ahora: Date = Date(), desfase: Int = 0) -> Date {
        if desfase == 0 { return ahora.addingTimeInterval(3600) }
        return Calendar.current.date(byAdding: abarca, value: 1, to: inicio(ahora, desfase: desfase))!
    }
    /// el mismo tramo del periodo anterior: si actual, a la misma altura; si pasado, el periodo anterior completo
    func rangoAnterior(_ ahora: Date = Date(), desfase: Int = 0) -> (Date, Date) {
        let cal = Calendar.current
        if desfase == 0 {
            return (cal.date(byAdding: abarca, value: -1, to: inicio(ahora))!, cal.date(byAdding: abarca, value: -1, to: ahora)!.addingTimeInterval(3600))
        }
        let p0 = inicio(ahora, desfase: desfase - 1)
        return (p0, cal.date(byAdding: abarca, value: 1, to: p0)!)
    }
    /// inicio de cada columna del periodo elegido (24 horas · días del mes · 12 meses)
    func columnas(_ ahora: Date = Date(), desfase: Int = 0) -> [Date] {
        let cal = Calendar.current, ini = inicio(ahora, desfase: desfase)
        let finP = cal.date(byAdding: abarca, value: 1, to: ini)!
        var out: [Date] = [], t = ini
        while t < finP { out.append(t); t = cal.date(byAdding: columna, value: 1, to: t)! }
        return out
    }
    /// cuántas columnas van transcurridas (para el promedio por hora/día/mes); en un periodo pasado, todas sus columnas
    func transcurridas(_ ahora: Date = Date(), desde primera: Date? = nil, desfase: Int = 0) -> Double {
        let ini = inicio(ahora, desfase: desfase)
        let tope = desfase == 0 ? ahora : fin(ahora, desfase: desfase)
        let s = max(0, tope.timeIntervalSince(max(ini, primera ?? .distantPast)))
        switch self {
        case .dia: return max(1, s / 3600)
        case .mes: return max(1, s / 86400)
        case .anio: return max(1, s / (86400 * 30.44))
        }
    }

    /// «hoy» / «este mes» / «este año» cuando desfase == 0; «ayer» / «nov 2026» / «2025» en periodos pasados
    func titulo(_ desfase: Int, ahora: Date = Date()) -> String {
        guard desfase < 0 else { return nombre }
        let ini = inicio(ahora, desfase: desfase)
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL")
        switch self {
        case .dia:
            if desfase == -1 { return "ayer" }
            f.dateFormat = "d MMM"
            return f.string(from: ini).replacingOccurrences(of: ".", with: "")
        case .mes:
            f.dateFormat = "MMM yyyy"
            return f.string(from: ini).replacingOccurrences(of: ".", with: "")
        case .anio:
            return "\(Calendar.current.component(.year, from: ini))"
        }
    }

    /// Etiqueta del navegador de periodo («Hoy» · «Diciembre 2026» · «Noviembre 2026» · «2025»)
    func etiquetaSelector(_ desfase: Int, ahora: Date = Date()) -> String {
        let ini = inicio(ahora, desfase: desfase)
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL")
        switch self {
        case .dia:
            if desfase == 0 { return "Hoy" }
            if desfase == -1 { return "Ayer" }
            f.dateFormat = "EEE d MMM"
            return f.string(from: ini).replacingOccurrences(of: ".", with: "").capitalized
        case .mes:
            f.dateFormat = "LLLL yyyy"
            return f.string(from: ini).capitalized
        case .anio:
            return "\(Calendar.current.component(.year, from: ini))"
        }
    }

    /// Etiqueta del periodo anterior en CompararLapso
    func etiquetaAnterior(_ desfase: Int, ahora: Date = Date()) -> String {
        guard desfase < 0 else { return anterior }
        let prev = inicio(ahora, desfase: desfase - 1)
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL")
        switch self {
        case .dia:
            f.dateFormat = "EEE d MMM"
            return f.string(from: prev).replacingOccurrences(of: ".", with: "").capitalized
        case .mes:
            f.dateFormat = "LLLL yyyy"
            return f.string(from: prev).capitalized
        case .anio:
            return "\(Calendar.current.component(.year, from: prev))"
        }
    }

    /// ¿Tenemos cargados los datos necesarios para este lapso + desfase?
    @MainActor func listo(_ datos: ConsumosDatos, desfase: Int, ahora: Date = Date()) -> Bool {
        guard datos.cargado else { return false }
        if self == .anio { return datos.cargadoLargo }
        if inicio(ahora, desfase: desfase) < datos.inicioCarga { return datos.cargadoLargo }
        return true
    }

    /// Límite hacia atrás navegable (días: ventana por hora; meses/años: desde 1-ene del año anterior)
    @MainActor func minDesfase(_ datos: ConsumosDatos, ahora: Date = Date()) -> Int {
        let cal = Calendar.current
        switch self {
        case .dia:
            let d = cal.dateComponents([.day], from: cal.startOfDay(for: datos.inicioCarga), to: cal.startOfDay(for: ahora)).day ?? 30
            return -max(1, min(d, 60))
        case .mes:
            let limite = datos.inicioLargo ?? cal.date(from: DateComponents(year: cal.component(.year, from: ahora) - 1, month: 1, day: 1))!
            let m = cal.dateComponents([.month], from: cal.dateInterval(of: .month, for: limite)!.start,
                                       to: cal.dateInterval(of: .month, for: ahora)!.start).month ?? 12
            return -max(1, m)
        case .anio:
            return -1
        }
    }

    struct Proyeccion { let valor: Double; let estimada: Bool }

    /// ¿Hay datos desde el inicio del periodo anterior? Sin eso, «▲ 300 %» contra un año a medias engaña (la luz tiene historia
    /// desde mediados de 2025): la comparación dice «sin historial completo».
    func comparable(_ primera: Date?, ahora: Date = Date(), desfase: Int = 0) -> Bool {
        guard let primera else { return false }
        return primera <= rangoAnterior(ahora, desfase: desfase).0.addingTimeInterval(2 * 86400)
    }

    /// Mes: el mismo mes del año anterior (a la misma altura si actual, completo si pasado)
    func mismoMesAnioAnterior(_ primera: Date?, _ f: (Date, Date) -> Double, ahora: Date = Date(), desfase: Int = 0) -> Double? {
        guard self == .mes, let primera else { return nil }
        let cal = Calendar.current
        let ini = inicio(ahora, desfase: desfase)
        let a = cal.date(byAdding: .year, value: -1, to: ini)!
        guard primera <= a.addingTimeInterval(2 * 86400) else { return nil }
        let hasta = desfase == 0
            ? cal.date(byAdding: .year, value: -1, to: ahora)!.addingTimeInterval(3600)
            : cal.date(byAdding: .month, value: 1, to: a)!
        return f(a, hasta)
    }

    /// Proyección al cierre del periodo con `f(desde, hasta)`:
    /// · día: lo de hoy + cada hora que falta como el promedio de esa misma hora en los últimos 7 días;
    /// · mes: lo del mes + los días que faltan al ritmo de los últimos 7 días (la regla de Consumos);
    /// · año: lo del año + lo que falta del mes (igual) + cada mes que falta como fue el año pasado; sin ese mes del año pasado, al ritmo
    ///   de los últimos 30 días (`estimada`, la cifra lo dice). La regla de Infra.
    func proyectar(_ f: (Date, Date) -> Double, ahora: Date = Date()) -> Proyeccion {
        let cal = Calendar.current
        switch self {
        case .dia:
            let h1 = cal.dateInterval(of: .hour, for: ahora)!.start.addingTimeInterval(3600)
            let finDia = cal.date(byAdding: .day, value: 1, to: inicio(ahora))!
            var v = f(inicio(ahora), h1), h = h1
            while h < finDia {
                v += (1...7).reduce(0) { a, k in let t = h.addingTimeInterval(-Double(k) * 86400); return a + f(t, t.addingTimeInterval(3600)) } / 7
                h = h.addingTimeInterval(3600)
            }
            return Proyeccion(valor: v, estimada: false)
        case .mes, .anio:
            let actual = f(inicio(ahora), fin(ahora))
            let sem = f(ahora.addingTimeInterval(-7 * 86400), fin(ahora)) / 7
            let diasMes = Double(cal.range(of: .day, in: .month, for: ahora)?.count ?? 30)
            let restan = max(0, diasMes - Double(cal.component(.day, from: ahora)))
            if self == .mes { return Proyeccion(valor: actual + sem * restan, estimada: false) }
            var v = actual + sem * restan, estimada = false
            let ritmo = f(ahora.addingTimeInterval(-30 * 86400), fin(ahora)) / 30
            var m = cal.date(byAdding: .month, value: 1, to: cal.dateInterval(of: .month, for: ahora)!.start)!
            let finAnio = cal.date(byAdding: .year, value: 1, to: inicio(ahora))!
            while m < finAnio {
                let m1 = cal.date(byAdding: .month, value: 1, to: m)!
                let antes = f(cal.date(byAdding: .year, value: -1, to: m)!, cal.date(byAdding: .year, value: -1, to: m1)!)
                if antes > 0 { v += antes } else { v += ritmo * Double(cal.range(of: .day, in: .month, for: m)?.count ?? 30); estimada = true }
                m = m1
            }
            return Proyeccion(valor: v, estimada: estimada)
        }
    }
}

/// Comparación con el periodo anterior a la misma altura: «Ayer a esta hora $X» + ▲/▼ %. En gasto, subir es rojo y bajar verde.
struct CompararLapso: View {
    let lapso: Lapso
    let actual: Double
    /// nil = no hay historia del periodo anterior completo
    let antes: Double?
    var formato: (Double) -> String = pesosCL
    /// 1.13.2: «boletas» cuando el periodo anterior sale de las boletas (HA no tiene esa historia); el % se calcula entonces
    /// con `actualFuente` (este periodo también por boletas) para comparar lo mismo con lo mismo
    var fuente: String? = nil
    var actualFuente: Double? = nil
    /// 1.13.3 (pedido del dueño: «añade el mes contra mes»): en Mes, el mismo mes del año anterior a la misma altura
    var antesAnio: Double? = nil
    /// 1.24.0: 0 = periodo en curso, < 0 = periodo pasado cerrado
    var desfase: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            fila(lapso.etiquetaAnterior(desfase), actualFuente ?? actual, antes, fuente: fuente, vacio: "sin historial completo")
            if lapso == .mes, let antesAnio {
                let ref = lapso.inicio(desfase: desfase)
                fila(Self.mesAnterior(ref) + (desfase == 0 ? " a la fecha" : ""), actual, antesAnio, fuente: nil, vacio: nil)
            }
        }
    }

    /// «nov 2025»
    static func mesAnterior(_ ahora: Date = Date()) -> String {
        let d = Calendar.current.date(byAdding: .year, value: -1, to: ahora)!
        return d.formatted(.dateTime.month(.abbreviated).year()).replacingOccurrences(of: ".", with: "")
    }

    @ViewBuilder private func fila(_ etiqueta: String, _ actual: Double, _ antes: Double?, fuente: String?, vacio: String?) -> some View {
        HStack(spacing: 6) {
            Text(etiqueta).font(.caption).foregroundStyle(.secondary)
            if let antes {
                Text(formato(antes)).font(.caption.weight(.semibold)).monospacedDigit()
                if let fuente { Text("· \(fuente)").font(.caption).foregroundStyle(.secondary) }
            } else if let vacio {
                Text(vacio).font(.caption).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 4)
            if let antes, antes > 0.5 {
                let p = (actual - antes) / antes * 100
                let c: Color = abs(p) < 5 ? .secondary : (p > 0 ? .hogar("red") : .hogar("green"))
                Text("\(p > 0 ? "▲" : "▼") \(Int(abs(p).rounded())) %").font(.caption.bold()).monospacedDigit().foregroundStyle(c)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(c.opacity(0.14), in: Capsule())
            }
        }
    }
}

/// Las columnas del periodo en el color de la sección: pasadas suaves, la en curso fuerte, las que faltan como riel.
struct ColumnasLapso: View {
    let lapso: Lapso
    let color: Color
    let f: (Date, Date) -> Double
    var alto: CGFloat = 64
    var desfase: Int = 0

    struct Col: Identifiable { let id: Date; let v: Double; let actual: Bool; let futura: Bool }

    var body: some View {
        let cal = Calendar.current, ahora = Date()
        let cols: [Col] = lapso.columnas(ahora, desfase: desfase).map { t in
            let t1 = cal.date(byAdding: lapso.columna, value: 1, to: t)!
            let esFut = desfase == 0 && t > ahora
            let esAct = desfase == 0 && t <= ahora && ahora < t1
            return Col(id: t, v: esFut ? 0 : max(0, f(t, t1)), actual: esAct, futura: esFut)
        }
        let maxV = cols.map(\.v).max() ?? 0
        let mx = maxV > 0 ? maxV : 1
        Chart(cols) { c in
            // sin valor (futura o en cero): un riel bajo, no una barra llena
            let vacia = c.futura || c.v < mx * 0.03
            BarMark(x: .value("t", c.id, unit: lapso.columna), y: .value("v", vacia ? mx * 0.03 : c.v))
                .foregroundStyle(vacia ? AnyShapeStyle(color.opacity(0.12))
                                 : AnyShapeStyle(LinearGradient(colors: [color.opacity(c.actual ? 0.7 : 0.4), color.opacity(c.actual ? 1 : 0.8)],
                                                                startPoint: .bottom, endPoint: .top)))
                .cornerRadius(lapso == .anio ? 4 : 2)
        }
        .chartYScale(domain: 0...mx)
        .chartYAxis(.hidden)
        .chartXAxis {
            switch lapso {
            case .dia:
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisValueLabel(format: .dateTime.hour()).foregroundStyle(Color.secondary) }
            case .mes:
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.day()).foregroundStyle(Color.secondary) }
            case .anio:
                AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow)).foregroundStyle(Color.secondary) }
            }
        }
        .frame(height: alto)
    }
}

/// Etiqueta de la proyección («Fin de año» o «Fin de año ≈» si salió del ritmo de 30 días por falta de historia).
func etiquetaProyeccion(_ l: Lapso, _ p: Lapso.Proyeccion) -> String { l.proyeccion + (p.estimada ? " ≈" : "") }

/// Navegador de periodos anteriores (1.24.0, pedido del dueño: «poder ver los meses anteriores en todas las vistas de Energía»):
/// ◀ Noviembre 2026 ▶ (tocar la etiqueta vuelve al periodo actual).
struct NavegadorPeriodo: View {
    let lapso: Lapso
    @Binding var desfase: Int
    let minDesfase: Int

    var body: some View {
        HStack(spacing: 6) {
            Button { if desfase > minDesfase { desfase -= 1 } } label: {
                Image(systemName: "chevron.left").font(.caption.bold())
                    .frame(width: 30, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.tocable)
            .disabled(desfase <= minDesfase)
            .opacity(desfase <= minDesfase ? 0.3 : 1)
            .accessibilityLabel("Periodo anterior")

            Button { if desfase != 0 { desfase = 0 } } label: {
                HStack(spacing: 5) {
                    Text(lapso.etiquetaSelector(desfase))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                    if desfase < 0 {
                        Image(systemName: "arrow.uturn.right").font(.caption2.bold()).foregroundStyle(Color.accentColor)
                    }
                }
                .padding(.horizontal, 10).frame(height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.tocable)
            .accessibilityLabel(desfase < 0 ? "Volver al periodo actual" : lapso.etiquetaSelector(desfase))

            Button { if desfase < 0 { desfase += 1 } } label: {
                Image(systemName: "chevron.right").font(.caption.bold())
                    .frame(width: 30, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.tocable)
            .disabled(desfase >= 0)
            .opacity(desfase >= 0 ? 0.3 : 1)
            .accessibilityLabel("Periodo siguiente")
        }
        .padding(.horizontal, 4)
        .background(Color.secondary.opacity(0.09), in: Capsule())
        .sensoryFeedback(.selection, trigger: desfase)
    }
}

/// Serie acumulada (1.8.0): claves ordenadas + sumas prefijas; la suma de cualquier rango sale con dos búsquedas binarias. Las
/// columnas y proyecciones de Día · Mes · Año piden cientos de rangos por dibujo.
struct Acumulado {
    let t: [Date]
    /// el primer dato (para saber si hay historia del periodo anterior)
    var primera: Date? { t.first }
    let p: [Double]   // p[i] = suma de los primeros i valores
    init(_ d: [Date: Double]) {
        let ks = d.keys.sorted()
        t = ks
        var acc = [0.0]; acc.reserveCapacity(ks.count + 1)
        for k in ks { acc.append(acc.last! + (d[k] ?? 0)) }
        p = acc
    }
    private func idx(_ x: Date) -> Int {
        var lo = 0, hi = t.count
        while lo < hi { let m = (lo + hi) / 2; if t[m] < x { lo = m + 1 } else { hi = m } }
        return lo
    }
    func suma(_ desde: Date, _ hasta: Date) -> Double { hasta <= desde ? 0 : p[idx(hasta)] - p[idx(desde)] }
}

extension ConsumosDatos {
    /// Serie acumulada con caché (se vacía al cargar). `clave` identifica qué se sumó.
    func acumulado(_ clave: String, _ construir: () -> [Date: Double]) -> Acumulado {
        if let a = cache[clave] { return a }
        let a = Acumulado(construir())
        cache[clave] = a
        return a
    }
    /// $ por hora (o por día, antes de la ventana por hora) de unos equipos
    func clpDe(_ eqs: [Manifiesto.Consumos.Eq]) -> Acumulado {
        acumulado("clp:" + eqs.map(\.id).sorted().joined(separator: ",")) {
            var m: [Date: Double] = [:]
            for q in eqs { for (t, v) in porEquipo[q.id]?.clp ?? [:] { m[t, default: 0] += v } }
            return m
        }
    }
    func kwhDe(_ eqs: [Manifiesto.Consumos.Eq]) -> Acumulado {
        acumulado("kwh:" + eqs.map(\.id).sorted().joined(separator: ",")) {
            var m: [Date: Double] = [:]
            for q in eqs where q.esLuz { for (t, v) in porEquipo[q.id]?.kwh ?? [:] { m[t, default: 0] += v } }
            return m
        }
    }
    var autoClp: Acumulado { acumulado("auto") { wallboxClp } }
    var autoKwh: Acumulado { acumulado("autoKwh") { wallboxKwh } }
    /// la luz del medidor sin el auto ($): la estadística exacta (`luzClp`); sin ella, canal del depto × precio + lo medido fuera
    func luzDe(_ todos: [Manifiesto.Consumos.Eq]) -> Acumulado {
        acumulado("luz") {
            if !luzClp.isEmpty { return luzClp }
            var m: [Date: Double] = [:]
            for (t, k) in deptoKwh { m[t, default: 0] += k * (precioHoras[t] ?? precioActual) }
            for q in todos where q.esLuz && q.fuera == true { for (t, v) in porEquipo[q.id]?.clp ?? [:] { m[t, default: 0] += v } }
            return m
        }
    }
    /// el total de la casa ($: luz del medidor + gas + agua, + el auto si `conAuto`), por rango — el «Total» de Consumos
    func totalCasa(_ todos: [Manifiesto.Consumos.Eq], conAuto: Bool) -> (Date, Date) -> Double {
        let luz = luzDe(todos), otros = clpDe(todos.filter { ($0.esGas || $0.esAgua) && $0.conSensor }), auto = autoClp
        let medido = clpDe(todos.filter { $0.esLuz && $0.conSensor })
        return { a, b in max(luz.suma(a, b), medido.suma(a, b)) + otros.suma(a, b) + (conAuto ? auto.suma(a, b) : 0) }
    }
}
