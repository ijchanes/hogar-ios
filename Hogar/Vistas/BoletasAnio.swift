import SwiftUI
import Charts

/// Año por boletas (1.11.0, 2026-11-26, pedido del dueño: «recrea la historia del año con las boletas de todos los servicios…
/// lo que más me importa es comparar 2027 vs 2026»). Cada boleta (`consumos.boletas` del manifiesto, de boletas.json) se
/// reparte por días entre su inicio y su fin; después de la última boleta: la luz medida (medidor + auto) y, para gas y agua,
/// el ritmo diario de su última boleta (≈). Este año a la fecha contra el año anterior a la misma fecha, por servicio y por mes.
struct HistoriaBoletas {
    struct Servicio: Identifiable {
        let id, nombre, proveedor, unidad, icono: String
        let color: Color
        var clp: [Date: Double] = [:]   // por día (inicio del día)
        var q: [Date: Double] = [:]
        var desde = Date.distantFuture  // primer día con boleta
        var cubierto = Date.distantPast // fin de la última boleta (de ahí en adelante es medido / estimado)

        var acClp = Acumulado([:]), acQ = Acumulado([:])   // 1.11.1: sumas acumuladas (búsqueda binaria), armadas al final
        func suma(_ a: Date, _ b: Date) -> (clp: Double, q: Double) { (acClp.suma(a, b), acQ.suma(a, b)) }
        /// hay boletas desde el 1 de enero de `anio` (± 3 días): la comparación con ese año vale
        func completo(desde ini: Date) -> Bool { desde <= ini.addingTimeInterval(3 * 86400) }
    }

    static func dia(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    @MainActor
    static func armar(_ c: Manifiesto.Consumos, _ datos: ConsumosDatos) -> [Servicio] {
        guard let bs = c.boletas else { return [] }
        let cal = Calendar.current
        if let b = datos.boletas, cal.isDateInToday(b.dia) { return b.s }
        let r = construir(bs, c, datos)
        datos.boletas = (Date(), r)
        return r
    }

    @MainActor
    private static func construir(_ bs: [String: Manifiesto.Consumos.Boletas], _ c: Manifiesto.Consumos, _ datos: ConsumosDatos) -> [Servicio] {
        let cal = Calendar.current
        let manana = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!
        let todos = c.categorias.flatMap(\.equipos)
        let luzMedida = datos.luzDe(todos), autoMedido = datos.autoClp
        let kwhMedido = datos.acumulado("deptoKwh") { datos.deptoKwh }, autoKwh = datos.autoKwh
        let def: [(String, String, String, Color)] = [("luz", "Luz", "mdi:flash", Idioma.luz), ("gas", "Gas", "mdi:fire", Idioma.gas),
                                                      ("agua", "Agua", "mdi:water", Idioma.agua)]
        return def.compactMap { id, nombre, icono, color in
            guard let x = bs[id], !x.b.isEmpty else { return nil }
            var s = Servicio(id: id, nombre: nombre, proveedor: x.proveedor, unidad: x.unidad, icono: icono, color: color)
            for b in x.b {
                guard let a = dia(b.d), let z = dia(b.h), z > a else { continue }
                let n = Double(cal.dateComponents([.day], from: a, to: z).day ?? 1)
                var t = a
                while t < z { s.clp[t, default: 0] += b.clp / n; s.q[t, default: 0] += b.q / n; t = cal.date(byAdding: .day, value: 1, to: t)! }
                s.desde = min(s.desde, a); s.cubierto = max(s.cubierto, z)
            }
            // después de la última boleta (el ciclo abierto)
            let ult = x.b.last.flatMap { b -> (Double, Double)? in
                guard let a = dia(b.d), let z = dia(b.h) else { return nil }
                let n = max(1, Double(cal.dateComponents([.day], from: a, to: z).day ?? 1))
                return (b.clp / n, b.q / n)
            }
            var t = s.cubierto
            while t < manana {
                let f = cal.date(byAdding: .day, value: 1, to: t)!
                if id == "luz" {
                    s.clp[t] = luzMedida.suma(t, f) + (c.wallbox != nil ? autoMedido.suma(t, f) : 0)
                    s.q[t] = kwhMedido.suma(t, f) + (c.wallbox != nil ? autoKwh.suma(t, f) : 0)
                } else if let u = ult {
                    s.clp[t] = u.0; s.q[t] = u.1
                }
                t = f
            }
            s.acClp = Acumulado(s.clp); s.acQ = Acumulado(s.q)
            return s
        }
    }
}

struct BoletasAnio: View {
    let servicios: [HistoriaBoletas.Servicio]
    @State private var sel = "total"

    var body: some View {
        let cal = Calendar.current, ahora = Date()
        let anio = cal.component(.year, from: ahora)
        let ini = cal.date(from: DateComponents(year: anio, month: 1, day: 1))!
        let iniAnt = cal.date(byAdding: .year, value: -1, to: ini)!
        let manana = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: ahora))!
        let mismaAnt = cal.date(byAdding: .year, value: -1, to: manana)!
        let este = servicios.map { $0.suma(ini, manana).clp }.reduce(0, +)
        let completos = servicios.allSatisfy { $0.completo(desde: iniAnt) }
        let antes = completos ? servicios.map { $0.suma(iniAnt, mismaAnt).clp }.reduce(0, +) : nil
        let anioAnt = completos ? servicios.map { $0.suma(iniAnt, ini).clp }.reduce(0, +) : nil
        Heroe(etiqueta: "\(String(anio)) vs \(String(anio - 1)) · boletas", icono: "mdi:receipt-text-outline", color: .hogar("amber"),
              cifra: pesosCL(este), detalle: "a la fecha") {
            VStack(alignment: .leading, spacing: 10) {
                fila(etiqueta: "\(String(anio - 1)) a la misma fecha", actual: este, antes: antes)
                if let anioAnt {
                    HStack { Text("\(String(anio - 1)) completo").font(.caption).foregroundStyle(.secondary); Spacer()
                             Text(pesosCL(anioAnt)).font(.caption.weight(.semibold)).monospacedDigit() }
                }
                Divider()
                ForEach(servicios) { s in
                    Button { sel = sel == s.id ? "total" : s.id } label: { filaServicio(s, ini: ini, iniAnt: iniAnt, manana: manana, mismaAnt: mismaAnt) }
                        .buttonStyle(.plain)
                }
                Picker("Servicio", selection: $sel) {
                    Text("Total").tag("total")
                    ForEach(servicios) { Text($0.nombre).tag($0.id) }
                }
                .pickerStyle(.segmented)
                grafico(anio: anio, ini: ini, iniAnt: iniAnt, manana: manana)
                NotaInfo(texto: "Cada boleta (luz, gas y agua) se reparte por días entre sus lecturas, así cada mes y cada año suma lo que de verdad se pagó. Después de la última boleta: la luz es la medida (medidor del depto por la tarifa de cada hora + el auto) y el gas y el agua van al ritmo diario de su última boleta (≈) hasta que llegue la siguiente. Se compara con el año anterior a la misma fecha; un servicio sin boletas desde el 1 de enero del año anterior queda sin comparación. Gas en \(servicios.first { $0.id == "gas" }?.unidad ?? "m³"): con Metrobolsa, los m³s sobre la base se suman a $970.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func fila(etiqueta: String, actual: Double, antes: Double?) -> some View {
        HStack(spacing: 6) {
            Text(etiqueta).font(.caption).foregroundStyle(.secondary)
            if let antes { Text(pesosCL(antes)).font(.caption.weight(.semibold)).monospacedDigit() }
            else { Text("sin boletas de todo el año anterior").font(.caption).foregroundStyle(.tertiary) }
            Spacer(minLength: 4)
            if let antes, antes > 0.5 { Self.flecha(actual, antes) }
        }
    }

    static func flecha(_ actual: Double, _ antes: Double) -> some View {
        let p = (actual - antes) / antes * 100
        let c: Color = abs(p) < 5 ? .secondary : (p > 0 ? .hogar("red") : .hogar("green"))
        return Text("\(p > 0 ? "▲" : "▼") \(Int(abs(p).rounded())) %").font(.caption.bold()).monospacedDigit().foregroundStyle(c)
            .padding(.horizontal, 8).padding(.vertical, 3).background(c.opacity(0.14), in: Capsule())
    }

    private func filaServicio(_ s: HistoriaBoletas.Servicio, ini: Date, iniAnt: Date, manana: Date, mismaAnt: Date) -> some View {
        let a = s.suma(ini, manana), b = s.suma(iniAnt, mismaAnt)
        let ok = s.completo(desde: iniAnt)
        let dec = s.unidad == "kWh" ? 0 : 1
        return HStack(spacing: 10) {
            Icono(nombre: s.icono, tam: 15).foregroundStyle(s.color).frame(width: 30, height: 30)
                .background(s.color.opacity(sel == s.id ? 0.30 : 0.15), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text("\(s.nombre) · \(s.proveedor)").font(.subheadline.weight(.semibold))
                Text("\(Fmt.num(a.q, dec)) \(s.unidad)" + (ok ? " · antes \(Fmt.num(b.q, dec)) \(s.unidad)" : " · sin boletas de todo el año anterior"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(pesosCL(a.clp)).font(.subheadline.bold()).monospacedDigit()
                if ok && b.clp > 0.5 { Self.flecha(a.clp, b.clp) }
            }
        }
        .contentShape(Rectangle())
    }

    private struct Barra: Identifiable { let id = UUID(); let mes: Date; let anio: String; let v: Double }

    private func grafico(anio: Int, ini: Date, iniAnt: Date, manana: Date) -> some View {
        let cal = Calendar.current
        let ss = sel == "total" ? servicios : servicios.filter { $0.id == sel }
        let completo = ss.allSatisfy { $0.completo(desde: iniAnt) }
        var barras: [Barra] = []
        for m in 0..<12 {
            let a = cal.date(byAdding: .month, value: m, to: ini)!, z = cal.date(byAdding: .month, value: 1, to: a)!
            let aA = cal.date(byAdding: .year, value: -1, to: a)!, zA = cal.date(byAdding: .year, value: -1, to: z)!
            // el año anterior: solo meses cubiertos por boletas de todos los servicios elegidos
            if ss.allSatisfy({ $0.desde <= aA.addingTimeInterval(3 * 86400) }) {
                barras.append(Barra(mes: a, anio: String(anio - 1), v: ss.map { $0.suma(aA, zA).clp }.reduce(0, +)))
            }
            if a < manana { barras.append(Barra(mes: a, anio: String(anio), v: ss.map { $0.suma(a, min(z, manana)).clp }.reduce(0, +))) }
        }
        let color = ss.count == 1 ? ss[0].color : Color.hogar("amber")
        return VStack(alignment: .leading, spacing: 4) {
            Chart(barras) { b in
                BarMark(x: .value("Mes", b.mes, unit: .month), y: .value("$", b.v))
                    .position(by: .value("Año", b.anio))
                    .foregroundStyle(by: .value("Año", b.anio))
                    .cornerRadius(3)
            }
            .chartForegroundStyleScale([String(anio - 1): Color.secondary.opacity(0.35), String(anio): color])
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow), centered: true) } }
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(Self.corto(d)) } } } }
            .chartLegend(position: .top, alignment: .leading)
            .frame(height: 170)
            if !completo {
                Text("Sin barras del año anterior en los meses sin boletas.").font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    static func corto(_ v: Double) -> String {
        v >= 1_000_000 ? "$\(Fmt.num(v / 1_000_000, 1)) M" : v >= 1000 ? "$\(Fmt.num(v / 1000, 0)) mil" : pesosCL(v)
    }
}
