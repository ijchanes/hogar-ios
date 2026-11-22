import SwiftUI
import Charts

// MARK: Energía en un idioma (1.2.0, 2026-11-22, pedido del dueño: «propaga desde Consumos al resto de la sección»)
// Las cinco pestañas hablan igual: abren con la cifra grande (`Heroe`) y una barra de partes en los colores de los rubros
// (consumos.json), tres cifras chicas (`MiniCifra`) y debajo filas de dato (`FilaDato`: círculo de color, nombre, cifra,
// % y barra). Los datos son los mismos `ConsumosDatos` de Consumos (una sola carga para toda la pestaña).

enum Idioma {
    static let luz = Color(red: 1, green: 0.84, blue: 0.04)
    static let gas = Color(red: 1, green: 0.48, blue: 0.27)
    static let agua = Color(red: 0.31, green: 0.76, blue: 0.97)
    static let auto = Color.hogar("#FF2D92")
    static let infra = Color.hogar("#30D158")
    static let sinMedir = Color(red: 0.42, green: 0.42, blue: 0.44)
    static func pct(_ v: Double, _ tot: Double) -> String {
        guard tot > 0 else { return "0 %" }
        let p = v / tot * 100
        return "\(Fmt.num(p, p < 1 && p > 0 ? 1 : 0)) %"
    }
}

/// Cifra chica en su cajita (Hoy · Fin de mes · …), la misma de Consumos.
struct MiniCifra: View {
    let valor: String
    let etiqueta: String
    var color: Color = .primary
    var body: some View {
        VStack(spacing: 3) {
            Text(valor).font(.subheadline.bold()).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            Text(etiqueta).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Barra apilada de partes (W ahora o $), cada una en su color.
struct BarraPartes: View {
    let partes: [(Color, Double)]
    var alto: CGFloat = 10
    var body: some View {
        let ps = partes.filter { $0.1 > 0 }
        let tot = max(ps.reduce(0) { $0 + $1.1 }, 0.0001)
        GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(ps.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(ps[i].0.gradient)
                        .frame(width: max(3, (g.size.width - CGFloat(max(0, ps.count - 1)) * 2) * CGFloat(ps[i].1 / tot)))
                }
            }
        }
        .frame(height: alto)
    }
}

/// Fila de dato (la fila de rubro de Consumos, para todo): círculo de color, nombre y detalle, cifra y nota, barra y serie.
struct FilaDato: View {
    let icono: String          // «mdi:…» o un SF Symbol
    let color: Color
    let titulo: String
    var sub: String? = nil
    let valor: String
    var nota: String? = nil
    var fraccion: Double? = nil
    var serie: [Double]? = nil
    var flecha = false
    var body: some View {
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Group {
                        if icono.hasPrefix("mdi:") { Icono(nombre: icono, tam: 18) }
                        else { Image(systemName: icono).font(.system(size: 15, weight: .semibold)) }
                    }
                    .foregroundStyle(color).frame(width: 34, height: 34).background(color.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(titulo).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let sub { Text(sub).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1) }
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(valor).font(.headline.bold()).monospacedDigit().lineLimit(1)
                        if let nota { Text(nota).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1) }
                    }
                    if flecha { Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary) }
                }
                if let fraccion {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(color.opacity(0.15))
                            Capsule().fill(color).frame(width: max(4, g.size.width * CGFloat(min(1, max(0, fraccion)))))
                        }
                    }.frame(height: 6)
                }
                if let serie { SerieDias(valores: serie, color: color) }
            }
        }
    }
}

/// Título de grupo de filas (fuera de las tarjetas, como el encabezado de sección de la app).
struct TituloGrupo: View {
    let titulo: String
    var icono: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            if let icono { Icono(nombre: icono, tam: 15).foregroundStyle(.secondary) }
            Text(titulo).font(.title3.weight(.semibold))
            Spacer()
        }
        .padding(.horizontal, 4).padding(.top, 6)
    }
}

/// Leyenda en cápsulas (nombre con su punto de color), en filas que se acomodan.
struct LeyendaPuntos: View {
    let items: [(String, Color)]
    var body: some View {
        GrillaFlujo(espacio: 10) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    Circle().fill(items[i].1).frame(width: 7, height: 7)
                    Text(items[i].0).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

/// Distribuye a lo ancho y salta de línea (leyendas).
struct GrillaFlujo: Layout {
    var espacio: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, fila: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x + t.width > ancho, x > 0 { x = 0; y += fila + 4; fila = 0 }
            x += t.width + espacio; fila = max(fila, t.height)
        }
        return CGSize(width: ancho, height: y + fila)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, fila: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x + t.width > b.maxX, x > b.minX { x = b.minX; y += fila + 4; fila = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += t.width + espacio; fila = max(fila, t.height)
        }
    }
}

func pesosK(_ v: Double) -> String { v >= 1000 ? "$\(Fmt.num(v / 1000, v >= 10000 ? 0 : 1))k" : pesosCL(v) }

// MARK: Depto — ¿cuánto ahora?

struct DeptoVista: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let datos: ConsumosDatos
    @State private var detalle: Manifiesto.Consumos.Cat?

    var body: some View {
        if let c = casa.manifiesto?.consumos, let en = casa.manifiesto?.energia, let e2 = casa.manifiesto?.energia2 {
            let total = max(0, casa.e(en.total)?.numero ?? 0)
            let cats = c.categorias.map { cat in
                (cat, cat.equipos.filter { $0.fuera != true && $0.esLuz }.flatMap(\.p).reduce(0) { $0 + max(0, casa.e($1)?.numero ?? 0) })
            }.filter { $0.1 >= 1 }.sorted { $0.1 > $1.1 }
            let ident = cats.reduce(0) { $0 + $1.1 }
            let sin = max(0, total - ident)
            let tope = max(total, ident, 1)
            let tar = casa.e(en.tarifa)
            let cal = Calendar.current, ahora = Date()
            let hoy = datos.cargado ? datos.reparto(c.categorias.flatMap(\.equipos), cal.startOfDay(for: ahora), ahora.addingTimeInterval(3600)).luz : nil
            let mes = casa.e(e2.luz_mes)?.numero
            VStack(alignment: .leading, spacing: 12) {
                Heroe(etiqueta: "Ahora · depto", icono: "mdi:home-lightning-bolt-outline", color: Idioma.luz, cifra: Fmt.watts(total),
                      detalle: tar?.num("precio").map { "\(Tarifa.nombre(tar?.estado ?? "")) · $\(Fmt.num($0))/kWh" }) {
                    VStack(alignment: .leading, spacing: 12) {
                        BarraPartes(partes: cats.map { (Color.hogar($0.0.color), $0.1) } + [(Idioma.sinMedir, sin)])
                        Text("\(Idioma.pct(min(ident, total), max(total, 1))) identificado · \(Fmt.watts(sin)) sin medir")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            MiniCifra(valor: Fmt.kwh(casa.e(e2.kwh_hoy)?.numero), etiqueta: "Hoy" + (hoy.map { " · " + pesosCL($0) } ?? ""))
                            MiniCifra(valor: mes.map(pesosCL) ?? "–", etiqueta: "Luz · este mes")
                            MiniCifra(valor: Fmt.watts(casa.e(e2.standby)?.numero), etiqueta: "Standby")
                        }
                    }
                }
                Tarifa(entidad: en.tarifa)
                TituloGrupo(titulo: "En qué se va ahora", icono: "mdi:chart-donut")
                ForEach(cats, id: \.0.id) { cat, w in
                    Button { detalle = cat } label: {
                        FilaDato(icono: cat.icono, color: .hogar(cat.color), titulo: cat.nombre, sub: "\(Idioma.pct(w, tope)) de ahora",
                                 valor: Fmt.watts(w), fraccion: w / tope, flecha: true)
                    }.buttonStyle(.tocable)
                }
                if sin >= 1 {
                    FilaDato(icono: "questionmark", color: Idioma.sinMedir, titulo: "Sin medir", sub: "Luz sin equipo identificado",
                             valor: Fmt.watts(sin), fraccion: sin / tope)
                }
                let cuentas = e2.cuentas.filter { casa.e($0)?.numero != nil }
                if !cuentas.isEmpty {
                    TituloGrupo(titulo: "Cuentas del ciclo", icono: "mdi:receipt-text-outline")
                    ForEach(cuentas, id: \.self) { id in
                        Button { nav.entidad = id } label: { filaCuenta(id) }.buttonStyle(.tocable)
                    }
                }
                GraficoPotencia(entidad: en.total, titulo: "Potencia del depto")
            }
            .sheet(item: $detalle) { cat in
                NavigationStack { ConsumoDetalle(cat: cat, datos: datos).toolbar { Button("Listo") { detalle = nil } } }
                    .environment(casa).hojaOpaca()
            }
            .task { await casa.suscribirExtra([e2.luz_mes, e2.standby, e2.kwh_hoy] + e2.cuentas + c.categorias.flatMap(\.equipos).flatMap(\.p)) }
        }
    }

    private func filaCuenta(_ id: String) -> some View {
        let e = casa.e(id)
        let svc = String(id.split(separator: "_").last ?? "")
        let (n, i, col): (String, String, Color) = svc == "luz" ? ("Luz", "bolt.fill", Idioma.luz)
            : svc == "gas" ? ("Gas", "flame.fill", Idioma.gas) : ("Agua", "drop.fill", Idioma.agua)
        let sobre = e?.num("sobre_anterior")
        let hasta = e?.texto("ciclo_hasta").flatMap { s -> String? in
            let p = s.split(separator: "-"); return p.count == 3 ? "\(Int(p[2]) ?? 0)/\(Int(p[1]) ?? 0)" : nil }
        return FilaDato(icono: i, color: col, titulo: "\(n) · boleta proyectada",
                        sub: "A la fecha \(pesosCL(e?.num("a_la_fecha") ?? 0))" + (hasta.map { " · cierra \($0)" } ?? ""),
                        valor: pesosCL(e?.numero ?? 0),
                        nota: sobre.map { "\($0 > 0 ? "▲" : "▼") \(Int(abs($0))) % vs anterior" }, flecha: true)
    }
}

// MARK: Total — ¿qué pasa en el empalme?

struct TotalVista: View {
    @Environment(Casa.self) private var casa
    let datos: ConsumosDatos
    @AppStorage("energia.total.rango") private var rango = "dias"

    struct Punto: Identifiable { let id = UUID(); let t: Date; let serie: String; let v: Double }

    var body: some View {
        if let c = casa.manifiesto?.consumos, let e2 = casa.manifiesto?.energia2 {
            let red = max(0, casa.e(e2.empalme)?.numero ?? 0)
            var ramas = e2.ramas.map { r in (r, max(0, r.p.flatMap { casa.e($0)?.numero } ?? 0)) }
            let _ = e2.resto.map { r in ramas.insert((r, max(0, red - ramas.reduce(0) { $0 + $1.1 })), at: 0) }
            let suma = max(red, ramas.reduce(0) { $0 + $1.1 }, 1)
            let cal = Calendar.current, ahora = Date(), fin = ahora.addingTimeInterval(3600)
            let mesIni = cal.dateInterval(of: .month, for: ahora)!.start
            let todos = c.categorias.flatMap(\.equipos)
            let luzHoy = datos.reparto(todos, cal.startOfDay(for: ahora), fin).luz
            let luzMes = datos.reparto(todos, mesIni, fin).luz
            let autoHoy = datos.wallbox(cal.startOfDay(for: ahora), fin), autoMes = datos.wallbox(mesIni, fin)
            let amp = e2.corriente.flatMap { casa.e($0)?.numero }
            VStack(alignment: .leading, spacing: 12) {
                Heroe(etiqueta: "Empalme · ahora", icono: "mdi:transmission-tower", color: Idioma.luz, cifra: Fmt.watts(red),
                      detalle: amp.map { "\(Fmt.num($0, 1)) A" }) {
                    VStack(alignment: .leading, spacing: 12) {
                        BarraPartes(partes: ramas.map { (Color.hogar($0.0.c), $0.1) })
                        if let cap = e2.capacidad_a, let amp {
                            let u = amp / cap
                            HStack {
                                Text("Uso del empalme").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Idioma.pct(amp, cap)) de \(Fmt.num(cap)) A").font(.caption.weight(.semibold)).monospacedDigit()
                            }
                            ProgressView(value: min(1, u)).tint(u >= 0.9 ? .hogar("red") : u >= 0.7 ? .hogar("amber") : .hogar("green"))
                        }
                        HStack(spacing: 8) {
                            MiniCifra(valor: datos.cargado ? pesosCL(luzHoy + autoHoy) : "–", etiqueta: "Hoy")
                            MiniCifra(valor: datos.cargado ? pesosCL(luzMes + autoMes) : "–", etiqueta: "Este mes")
                            if e2.costo_wallbox != nil { MiniCifra(valor: datos.cargado ? pesosCL(autoMes) : "–", etiqueta: "Auto · mes") }
                        }
                    }
                }
                TituloGrupo(titulo: "Ramas", icono: "mdi:source-branch")
                ForEach(ramas, id: \.0) { r, w in
                    FilaDato(icono: r.i, color: .hogar(r.c), titulo: r.n, sub: "\(Idioma.pct(w, suma)) del uso", valor: Fmt.watts(w), fraccion: w / suma)
                }
                if datos.cargado { historial(c) }
            }
            .task { await casa.suscribirExtra([e2.empalme] + [e2.corriente].compactMap { $0 } + e2.ramas.compactMap(\.p)) }
        }
    }

    /// $ por hora de hoy o por día de 30 días, apilado por rubro + Sin medir + Auto (los colores de Consumos).
    @ViewBuilder private func historial(_ c: Manifiesto.Consumos) -> some View {
        let cal = Calendar.current, ahora = Date()
        let porHora = rango == "hoy"
        let desde = porHora ? cal.startOfDay(for: ahora) : cal.startOfDay(for: ahora.addingTimeInterval(-29 * 86400))
        let clave: (Date) -> Date = { porHora ? cal.dateInterval(of: .hour, for: $0)!.start : cal.startOfDay(for: $0) }
        let cats = c.categorias.filter { cat in cat.equipos.contains { $0.esLuz && $0.conSensor } }
        let puntos: [Punto] = {
            var porCat: [String: [Date: Double]] = [:], medido: [Date: Double] = [:]
            for cat in cats { for q in cat.equipos where q.esLuz && q.conSensor {
                for (t, v) in datos.porEquipo[q.id]?.clp ?? [:] where t >= desde {
                    porCat[cat.nombre, default: [:]][clave(t), default: 0] += v; medido[clave(t), default: 0] += v
                } } }
            var luz: [Date: Double] = [:], auto: [Date: Double] = [:]
            for (t, v) in datos.luzClp where t >= desde { luz[clave(t), default: 0] += v }
            for (t, v) in datos.wallboxClp where t >= desde { auto[clave(t), default: 0] += v }
            var out: [Punto] = []
            for cat in cats { for (t, v) in porCat[cat.nombre] ?? [:] { out.append(Punto(t: t, serie: cat.nombre, v: v)) } }
            for (t, v) in luz { out.append(Punto(t: t, serie: "Sin medir", v: max(0, v - (medido[t] ?? 0)))) }
            for (t, v) in auto where v > 0 { out.append(Punto(t: t, serie: "Auto", v: v)) }
            return out
        }()
        let nombres = cats.map(\.nombre) + ["Sin medir"] + (datos.wallboxClp.isEmpty ? [] : ["Auto"])
        let colores = cats.map { Color.hogar($0.color) } + [Idioma.sinMedir] + (datos.wallboxClp.isEmpty ? [] : [Idioma.auto])
        let total = puntos.reduce(0) { $0 + $1.v }
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Historial").font(.subheadline.weight(.semibold))
                        Text("\(pesosCL(total)) · $ por \(porHora ? "hora" : "día")").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer()
                    SelectorVidrio(opciones: [("hoy", "Hoy"), ("dias", "30 días")], seleccion: $rango).frame(width: 170)
                }
                Chart(puntos) { p in
                    BarMark(x: .value("t", p.t, unit: porHora ? .hour : .day), y: .value("$", p.v))
                        .foregroundStyle(by: .value("Rubro", p.serie))
                }
                .chartForegroundStyleScale(domain: nombres, range: colores)
                .chartLegend(.hidden)
                .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { Text(pesosK(v.as(Double.self) ?? 0)) } } }
                .chartXAxis {
                    if porHora { AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisValueLabel(format: .dateTime.hour()) } }
                    else { AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                }
                .frame(height: 190)
                LeyendaPuntos(items: Array(zip(nombres, colores)))
            }
        }
    }
}

// MARK: Wallbox — el auto

struct WallboxVista: View {
    @Environment(Casa.self) private var casa
    let datos: ConsumosDatos

    struct Sesion: Identifiable { let id: Date; var fin: Date; var kwh = 0.0; var clp = 0.0 }
    static let fecha: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "EEE d MMM · HH:mm"; return f
    }()

    /// Cargas: horas seguidas con > 0,3 kWh, unidas si la pausa es ≤ 3 h (igual que energia.wallbox_sesiones del web).
    private var sesiones: [Sesion] {
        var out: [Sesion] = []
        for t in datos.wallboxKwh.keys.sorted() where (datos.wallboxKwh[t] ?? 0) > 0.3 {
            let k = datos.wallboxKwh[t] ?? 0, c = datos.wallboxClp[t] ?? 0
            if let u = out.last, t.timeIntervalSince(u.fin) <= 3 * 3600 {
                out[out.count - 1].fin = t.addingTimeInterval(3600); out[out.count - 1].kwh += k; out[out.count - 1].clp += c
            } else { out.append(Sesion(id: t, fin: t.addingTimeInterval(3600), kwh: k, clp: c)) }
        }
        return out.reversed()
    }

    var body: some View {
        let cal = Calendar.current, ahora = Date(), fin = ahora.addingTimeInterval(3600)
        let mesIni = cal.dateInterval(of: .month, for: ahora)!.start
        let clp = datos.wallbox(mesIni, fin)
        let kwh = datos.wallboxKwh.reduce(0) { $0 + ($1.key >= mesIni ? $1.value : 0) }
        let ses = sesiones
        let delMes = ses.filter { $0.id >= mesIni }
        let dias: [Double] = (0..<30).map { i in
            let d0 = cal.startOfDay(for: ahora.addingTimeInterval(Double(i - 29) * 86400)), d1 = d0.addingTimeInterval(86400)
            return datos.wallbox(d0, d1)
        }
        VStack(alignment: .leading, spacing: 12) {
            Heroe(etiqueta: "Auto · este mes", icono: "mdi:car-electric", color: Idioma.auto, cifra: datos.cargado ? pesosCL(clp) : "–") {
                VStack(alignment: .leading, spacing: 12) {
                    SerieDias(valores: dias, color: Idioma.auto)
                    HStack(spacing: 8) {
                        MiniCifra(valor: "\(Fmt.num(kwh, 0)) kWh", etiqueta: "Este mes")
                        MiniCifra(valor: kwh > 0 ? "$\(Fmt.num(clp / kwh, 0))" : "–", etiqueta: "$ por kWh")
                        MiniCifra(valor: "\(delMes.count)", etiqueta: delMes.count == 1 ? "Carga" : "Cargas")
                    }
                }
            }
            if let wb = casa.manifiesto?.ahora?.wallbox { ControlCarga(wb: wb) }
            if !ses.isEmpty {
                TituloGrupo(titulo: "Últimas cargas", icono: "mdi:ev-station")
                let mx = ses.prefix(6).map(\.clp).max() ?? 1
                ForEach(ses.prefix(6)) { s in
                    FilaDato(icono: "mdi:ev-station", color: Idioma.auto, titulo: Self.fecha.string(from: s.id),
                             sub: "\(Fmt.num(s.kwh, 1)) kWh · \(Fmt.num(s.fin.timeIntervalSince(s.id) / 3600, 0)) h",
                             valor: pesosCL(s.clp), nota: s.kwh > 0 ? "$\(Fmt.num(s.clp / s.kwh, 0))/kWh" : nil, fraccion: s.clp / max(mx, 1))
                }
            }
            TituloGrupo(titulo: "Cargador en vivo", icono: "mdi:flash")
            WallboxPanel()
        }
    }
}

// MARK: Infra — el consumo fijo

struct InfraVista: View {
    @Environment(Casa.self) private var casa
    let datos: ConsumosDatos
    @State private var meses: [String: [Date: Double]] = [:]
    @State private var detalle: Manifiesto.Consumos.Cat?

    struct Punto: Identifiable { let id = UUID(); let t: Date; let serie: String; let v: Double }

    var body: some View {
        if let e2 = casa.manifiesto?.energia2, let c = casa.manifiesto?.consumos {
            let cat = c.categorias.first { $0.id == "infraestructura" }
            let cal = Calendar.current, ahora = Date(), fin = ahora.addingTimeInterval(3600)
            let mesIni = cal.dateInterval(of: .month, for: ahora)!.start
            let partes = e2.infra.map { p in (p, p.p.reduce(0) { $0 + max(0, casa.e($1)?.numero ?? 0) }) }
            let w = partes.reduce(0) { $0 + $1.1 }
            let r = cat.map { datos.resumen($0.equipos) }
            let total = datos.reparto(c.categorias.flatMap(\.equipos), mesIni, fin).total
            let mesParte: (Manifiesto.Energia2.Parte) -> Double = { p in meses[p.n]?[mesIni] ?? 0 }
            let porMes: [Date: Double] = meses.values.reduce(into: [:]) { a, m in for (t, v) in m { a[t, default: 0] += v } }
            let cerrados = porMes.filter { $0.key < mesIni && $0.value > 0 }.sorted { $0.key < $1.key }.dropFirst()   // sin el primero (incompleto)
            let doce = porMes.filter { $0.key > cal.date(byAdding: .month, value: -12, to: mesIni)! }.values.reduce(0, +)
            let mesInfra = r?.mes.clp ?? partes.reduce(0) { $0 + mesParte($1.0) }
            VStack(alignment: .leading, spacing: 12) {
                Heroe(etiqueta: "Infraestructura · este mes", icono: "mdi:server-network", color: Idioma.infra,
                      cifra: datos.cargado ? pesosCL(mesInfra) : "–", detalle: "\(Fmt.watts(w)) ahora") {
                    VStack(alignment: .leading, spacing: 12) {
                        BarraPartes(partes: partes.map { (Color.hogar($0.0.c), $0.1) })
                        HStack(spacing: 8) {
                            MiniCifra(valor: total > 0 ? Idioma.pct(mesInfra, total) : "–", etiqueta: "del mes")
                            MiniCifra(valor: cerrados.isEmpty ? "–" : pesosCL(cerrados.map(\.value).reduce(0, +) / Double(cerrados.count)), etiqueta: "Promedio/mes")
                            MiniCifra(valor: doce > 0 ? pesosCL(doce) : "–", etiqueta: "12 meses")
                        }
                    }
                }
                TituloGrupo(titulo: "Partes", icono: "mdi:server")
                ForEach(partes, id: \.0) { p, pw in
                    FilaDato(icono: cat?.icono ?? "mdi:server-network", color: .hogar(p.c), titulo: p.n, sub: "\(Fmt.watts(pw)) ahora",
                             valor: pesosCL(mesParte(p)), nota: Idioma.pct(pw, max(w, 1)) + " de ahora", fraccion: pw / max(w, 1))
                }
                if !porMes.isEmpty { grafico(e2) }
                if let cat {
                    Button { detalle = cat } label: {
                        FilaDato(icono: "chart.bar.xaxis", color: Idioma.infra, titulo: "Detalle por hora, día y mes", valor: "", flecha: true)
                    }.buttonStyle(.tocable)
                }
            }
            .sheet(item: $detalle) { cat in
                NavigationStack { ConsumoDetalle(cat: cat, datos: datos).toolbar { Button("Listo") { detalle = nil } } }
                    .environment(casa).hojaOpaca()
            }
            .task {
                await casa.suscribirExtra(e2.infra.flatMap(\.p))
                let desde = cal.date(byAdding: .month, value: -12, to: mesIni)!
                let r = await casa.estadisticas(e2.infra.flatMap(\.costo), desde: desde, periodo: "month", tipo: "change", crudo: true)
                var m: [String: [Date: Double]] = [:]
                // una parte con dos series (Networking: la de antes y la de ahora siguen escribiendo): el mayor de cada mes, no la suma
                for p in e2.infra { for id in p.costo { for pt in r[id] ?? [] {
                    let k = cal.dateInterval(of: .month, for: pt.t)!.start
                    m[p.n, default: [:]][k] = max(m[p.n]?[k] ?? 0, max(0, pt.v)) } } }
                meses = m
            }
        }
    }

    private func grafico(_ e2: Manifiesto.Energia2) -> some View {
        let puntos = e2.infra.flatMap { p in (meses[p.n] ?? [:]).map { Punto(t: $0.key, serie: p.n, v: $0.value) } }
        return Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Costo por mes").font(.subheadline.weight(.semibold))
                Chart(puntos) { p in
                    BarMark(x: .value("Mes", p.t, unit: .month), y: .value("$", p.v)).foregroundStyle(by: .value("Parte", p.serie))
                }
                .chartForegroundStyleScale(domain: e2.infra.map(\.n), range: e2.infra.map { Color.hogar($0.c) })
                .chartLegend(.hidden)
                .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { Text(pesosK(v.as(Double.self) ?? 0)) } } }
                .chartXAxis { AxisMarks(values: .stride(by: .month, count: 2)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
                .frame(height: 180)
                LeyendaPuntos(items: e2.infra.map { ($0.n, Color.hogar($0.c)) })
            }
        }
    }
}
