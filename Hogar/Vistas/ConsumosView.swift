import SwiftUI
import Charts

/// Pestaña «Consumos» de Energía (2026-11-14, pedido del dueño): una ficha por categoría (iluminación, clima, calefacción,
/// agua caliente, lavado, secado, planchado, cocina, infraestructura…) con kWh y pesos del mes, cuánto pesa, comparación con el
/// mes anterior a la misma fecha y proyecciones. Los equipos salen del registro del sitio (`consumos` del manifiesto):
/// sumar un sensor = editar `consumos.json`, sin tocar la app. Equipos sin sensor: «Sin medir».
/// Electricidad: kWh de cada hora × precio de esa hora de la tarifa. Gas: costo del sensor de gas (estimado, con Metrobolsa).
@MainActor @Observable final class ConsumosDatos {
    struct Horas { var kwh: [Date: Double] = [:]; var clp: [Date: Double] = [:] }
    var porEquipo: [String: Horas] = [:]
    var cargado = false

    func cargar(_ casa: Casa, _ c: Manifiesto.Consumos) async {
        let ahora = Date()
        let desde = ahora.addingTimeInterval(-86400 * 800)
        let eq = c.categorias.flatMap(\.equipos).filter(\.conSensor)
        let ids = Array(Set(eq.flatMap(\.e)))
        let costos = eq.compactMap(\.costo)
        async let a = casa.estadisticas(ids, desde: desde, periodo: "hour", tipo: "change", crudo: true)
        async let b = casa.estadisticas(costos + [c.precio], desde: desde, periodo: "hour", tipo: "change", crudo: true)
        async let p = casa.estadisticas([c.precio], desde: desde, periodo: "hour", tipo: "mean", crudo: true)
        let (en, co, pr) = await (a, b, p)
        let actual = casa.e(c.precio)?.numero ?? 185
        let precio = Dictionary((pr[c.precio] ?? []).map { ($0.t, $0.v) }, uniquingKeysWith: { x, _ in x })
        var out: [String: Horas] = [:]
        for q in eq {
            var h = Horas()
            for id in q.e { for pt in en[id] ?? [] { h.kwh[pt.t, default: 0] += max(0, pt.v) } }
            if q.esGas, let cid = q.costo {
                for pt in co[cid] ?? [] { h.clp[pt.t, default: 0] += max(0, pt.v) }
            } else {
                for (t, k) in h.kwh { h.clp[t] = k * (precio[t] ?? actual) }
            }
            out[q.id] = h
        }
        porEquipo = out
        cargado = true
    }

    /// Suma (kWh, $) de los equipos entre dos instantes.
    func suma(_ eqs: [Manifiesto.Consumos.Eq], _ desde: Date, _ hasta: Date) -> (kwh: Double, clp: Double) {
        var k = 0.0, c = 0.0
        for q in eqs {
            guard let h = porEquipo[q.id] else { continue }
            for (t, v) in h.kwh where t >= desde && t < hasta { k += v }
            for (t, v) in h.clp where t >= desde && t < hasta { c += v }
        }
        return (k, c)
    }

    struct Resumen { var hoy = (kwh: 0.0, clp: 0.0), mes = (kwh: 0.0, clp: 0.0), antes = (kwh: 0.0, clp: 0.0)
                     var proyMes = (kwh: 0.0, clp: 0.0), proyAnio = (kwh: 0.0, clp: 0.0) }

    /// Hoy, mes, mes anterior a la misma fecha, proyección de fin de mes (a la fecha + días que faltan × promedio de 7 días) y de fin de
    /// año (a la fecha + resto del mes proyectado + meses que faltan como fueron el año anterior; si no hay, como el mes proyectado).
    func resumen(_ eqs: [Manifiesto.Consumos.Eq]) -> Resumen {
        let cal = Calendar.current, ahora = Date()
        let hoyIni = cal.startOfDay(for: ahora)
        let mesIni = cal.dateInterval(of: .month, for: ahora)!.start
        let mesAnt = cal.date(byAdding: .month, value: -1, to: mesIni)!
        let mismaFecha = min(cal.date(byAdding: .month, value: -1, to: ahora) ?? ahora, mesIni)
        var r = Resumen()
        r.hoy = suma(eqs, hoyIni, ahora.addingTimeInterval(3600))
        r.mes = suma(eqs, mesIni, ahora.addingTimeInterval(3600))
        r.antes = suma(eqs, mesAnt, mismaFecha.addingTimeInterval(3600))
        let sem = suma(eqs, ahora.addingTimeInterval(-7 * 86400), ahora.addingTimeInterval(3600))
        let dias = Double(cal.range(of: .day, in: .month, for: ahora)?.count ?? 30)
        let restan = max(0, dias - Double(cal.component(.day, from: ahora)))
        r.proyMes = (r.mes.kwh + sem.kwh / 7 * restan, r.mes.clp + sem.clp / 7 * restan)
        let anioIni = cal.dateInterval(of: .year, for: ahora)!.start
        let aniaALaFecha = suma(eqs, anioIni, mesIni)
        var futuro = (kwh: 0.0, clp: 0.0)
        let m = cal.component(.month, from: ahora)
        if m < 12 {
            for mm in (m + 1)...12 {
                let ini = cal.date(byAdding: .year, value: -1, to: cal.date(from: DateComponents(year: cal.component(.year, from: ahora), month: mm))!)!
                let fin = cal.date(byAdding: .month, value: 1, to: ini)!
                let s = suma(eqs, ini, fin)
                if s.kwh > 0 || s.clp > 0 { futuro.kwh += s.kwh; futuro.clp += s.clp }
                else { futuro.kwh += r.proyMes.kwh; futuro.clp += r.proyMes.clp }
            }
        }
        r.proyAnio = (aniaALaFecha.kwh + r.proyMes.kwh + futuro.kwh, aniaALaFecha.clp + r.proyMes.clp + futuro.clp)
        return r
    }
}

func pesosCL(_ v: Double) -> String { "$" + Fmt.num(v.rounded(), 0) }

struct ConsumosView: View {
    @Environment(Casa.self) private var casa
    @State private var datos = ConsumosDatos()
    @State private var detalle: Manifiesto.Consumos.Cat?

    var body: some View {
        if let c = casa.manifiesto?.consumos {
            let cats = c.categorias
            let res = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, datos.resumen($0.equipos)) })
            let todos = cats.flatMap(\.equipos)
            let total = datos.resumen(todos)
            let ordenadas = cats.sorted { (res[$0.id]?.mes.clp ?? 0) > (res[$1.id]?.mes.clp ?? 0) }
            VStack(alignment: .leading, spacing: 12) {
                Text("Consumos").font(.title3.weight(.semibold)).padding(.horizontal, 4)
                if datos.cargado {
                    Tarjeta(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Este mes").font(.caption).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline) {
                                Text(pesosCL(total.mes.clp)).font(.system(size: 34, weight: .bold, design: .rounded))
                                Text("· \(Fmt.num(total.mes.kwh, 0)) kWh").font(.subheadline).foregroundStyle(.secondary)
                                Spacer()
                                Delta(ahora: total.mes.clp, antes: total.antes.clp)
                            }
                            HStack(spacing: 8) {
                                mini("Hoy", pesosCL(total.hoy.clp))
                                mini("Fin de mes", pesosCL(total.proyMes.clp))
                                mini("Fin de año", pesosCL(total.proyAnio.clp))
                            }
                            Text("Medido: electricidad por tarifa horaria; gas estimado por horas de encendido.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    if let g = c.gas { GasCiclo(gas: g) }
                    ForEach(ordenadas) { cat in
                        Button { detalle = cat } label: { fila(cat, res[cat.id] ?? .init(), total.mes.clp) }.buttonStyle(.plain)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .sheet(item: $detalle) { cat in
                NavigationStack { ConsumoDetalle(cat: cat, datos: datos).toolbar { Button("Listo") { detalle = nil } } }.environment(casa)
            }
            .task(id: casa.fase == .conectada) {
                guard casa.fase == .conectada else { return }
                await datos.cargar(casa, c)
            }
        } else {
            Text("Este sitio no tiene consumos configurados.").foregroundStyle(.secondary)
        }
    }

    private func mini(_ t: String, _ v: String) -> some View {
        VStack(spacing: 3) {
            Text(v).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func fila(_ cat: Manifiesto.Consumos.Cat, _ r: ConsumosDatos.Resumen, _ totalMes: Double) -> some View {
        let color = Color.hogar(cat.color)
        let sin = cat.equipos.filter { !$0.conSensor }
        let medidos = cat.equipos.filter(\.conSensor)
        return Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Icono(nombre: cat.icono, tam: 20).foregroundStyle(color).frame(width: 34, height: 34)
                        .background(color.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cat.nombre).font(.subheadline.weight(.semibold))
                        Text(medidos.isEmpty ? "Sin medir" : "\(Fmt.num(r.mes.kwh, r.mes.kwh < 10 ? 1 : 0)) kWh este mes")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(medidos.isEmpty ? "–" : pesosCL(r.mes.clp)).font(.headline.bold()).monospacedDigit()
                        if !medidos.isEmpty { Delta(ahora: r.mes.clp, antes: r.antes.clp) }
                    }
                }
                if !medidos.isEmpty {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(color.opacity(0.15))
                            Capsule().fill(color).frame(width: g.size.width * CGFloat(min(1, totalMes > 0 ? r.mes.clp / totalMes : 0)))
                        }
                    }.frame(height: 6)
                    HStack {
                        Text("\(Int((totalMes > 0 ? r.mes.clp / totalMes * 100 : 0).rounded())) % del total").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text("Fin de mes \(pesosCL(r.proyMes.clp)) · año \(pesosCL(r.proyAnio.clp))").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                ForEach(sin) { q in
                    HStack(spacing: 6) {
                        Icono(nombre: q.i, tam: 12)
                        Text("\(q.n) · Sin medir").font(.caption2)
                        if let n = q.nota { Text("(\(n))").font(.caption2) }
                    }.foregroundStyle(.tertiary)
                }
            }
        }
    }
}

/// ▲ / ▼ contra el mes anterior a la misma fecha.
struct Delta: View {
    let ahora: Double, antes: Double
    var body: some View {
        if antes > 50 {
            let p = (ahora - antes) / antes * 100
            let sube = p > 0
            Text("\(sube ? "▲" : "▼") \(Int(abs(p).rounded())) %").font(.caption.weight(.semibold))
                .foregroundStyle(abs(p) < 5 ? Color.secondary : (sube ? Color.hogar("red") : Color.hogar("green")))
        } else {
            Text("vs mes ant.").font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

/// Metrogas (Terralta): cuánto del ciclo va contra los m³s base; pasado el base, el gas sale de la Metrobolsa prepagada.
struct GasCiclo: View {
    @Environment(Casa.self) private var casa
    let gas: Manifiesto.Consumos.Gas
    var body: some View {
        let usado = casa.e(gas.ciclo)?.numero ?? 0
        let precio = casa.e(gas.precio)?.numero
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Icono(nombre: "mdi:fire", tam: 14).foregroundStyle(Color.hogar("orange"))
                    Text("Gas · \(gas.proveedor)").font(.subheadline.weight(.semibold))
                    Spacer()
                    if let p = precio { Text("\(pesosCL(p))/\(gas.unidad)").font(.caption.bold()).monospacedDigit() }
                }
                if let base = gas.base, gas.modelo == "metrobolsa" {
                    ProgressView(value: min(usado, base), total: base).tint(Color.hogar("orange"))
                    Text(usado < base ? "Ciclo: \(Fmt.num(usado, 1)) de \(Fmt.num(base, 0)) m³s base; luego sale de la Metrobolsa"
                                      : "Ciclo: \(Fmt.num(usado, 1)) m³s · sobre el base, gas de la Metrobolsa (prepagada)")
                        .font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("Precio = promedio de las últimas compras").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Detalle de una categoría: acumulados, barras apiladas por equipo (kWh o $) por hora / día / mes / año y la lista de equipos.
struct ConsumoDetalle: View {
    @Environment(Casa.self) private var casa
    let cat: Manifiesto.Consumos.Cat
    let datos: ConsumosDatos
    private enum Rango: String, CaseIterable, Identifiable {
        case hora = "Hora", dia = "Día", mes = "Mes", anio = "Año"
        var id: String { rawValue }
        var comp: Calendar.Component { switch self { case .hora: .hour; case .dia: .day; case .mes: .month; case .anio: .year } }
        var cuantas: Int { switch self { case .hora: 24; case .dia: 30; case .mes: 12; case .anio: 3 } }
    }
    @State private var rango: Rango = .dia
    @State private var pesos = true

    var body: some View {
        let medidos = cat.equipos.filter(\.conSensor)
        let r = datos.resumen(cat.equipos)
        ScrollView {
            VStack(spacing: 16) {
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Acumulado").font(.subheadline.bold())
                        HStack(spacing: 8) {
                            ForEach([("Hoy", r.hoy), ("Mes", r.mes), ("Fin de mes", r.proyMes), ("Fin de año", r.proyAnio)], id: \.0) { it in
                                VStack(spacing: 3) {
                                    Text(valor(it.1)).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                                    Text(it.0).font(.caption2).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(Color.hogar(cat.color).opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("", selection: $rango) { ForEach(Rango.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                        Picker("", selection: $pesos) { Text("$").tag(true); Text("kWh").tag(false) }.pickerStyle(.segmented).frame(width: 120)
                        grafico(medidos)
                    }
                }
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Equipos").font(.subheadline.bold())
                        ForEach(cat.equipos) { q in
                            let s = datos.resumen([q])
                            HStack(spacing: 8) {
                                Icono(nombre: q.i, tam: 15).foregroundStyle(q.conSensor ? Color.hogar(cat.color) : .secondary).frame(width: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(q.n).font(.subheadline)
                                    if let n = q.nota { Text(n).font(.caption2).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                if q.conSensor {
                                    VStack(alignment: .trailing, spacing: 1) {
                                        Text(pesosCL(s.mes.clp)).font(.subheadline.bold()).monospacedDigit()
                                        Text("\(Fmt.num(s.mes.kwh, 1)) kWh").font(.caption2).foregroundStyle(.secondary)
                                    }
                                } else { Text("Sin medir").font(.caption).foregroundStyle(.tertiary) }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(cat.nombre)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func valor(_ x: (kwh: Double, clp: Double)) -> String { pesos ? pesosCL(x.clp) : "\(Fmt.num(x.kwh, x.kwh < 10 ? 1 : 0)) kWh" }

    private func grafico(_ eqs: [Manifiesto.Consumos.Eq]) -> some View {
        let cal = Calendar.current
        var inicios: [Date] = []
        var t = cal.dateInterval(of: rango.comp, for: Date())?.start ?? Date()
        for _ in 0..<rango.cuantas { inicios.insert(t, at: 0); t = cal.date(byAdding: rango.comp, value: -1, to: t) ?? t }
        var barras: [(Date, String, Double)] = []
        for q in eqs {
            guard let h = datos.porEquipo[q.id] else { continue }
            var acc: [Date: Double] = [:]
            for (hora, v) in (pesos ? h.clp : h.kwh) {
                if let ini = cal.dateInterval(of: rango.comp, for: hora)?.start { acc[ini, default: 0] += v }
            }
            for i in inicios { barras.append((i, q.n, acc[i] ?? 0)) }
        }
        let formato: Date.FormatStyle = {
            switch rango { case .hora: .dateTime.hour(); case .dia: .dateTime.day().month(.abbreviated)
                           case .mes: .dateTime.month(.abbreviated); case .anio: .dateTime.year() }
        }()
        return Chart {
            ForEach(Array(barras.enumerated()), id: \.offset) { _, b in
                BarMark(x: .value("Tramo", b.0, unit: rango.comp), y: .value(pesos ? "$" : "kWh", b.2))
                    .foregroundStyle(by: .value("Equipo", b.1))
            }
        }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) { _ in AxisGridLine(); AxisValueLabel(format: formato) } }
        .frame(height: 260)
    }
}
