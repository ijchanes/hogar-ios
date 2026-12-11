import SwiftUI

/// Consumos › Iluminación (1.26.0, 2026-12-02, pedido del dueño: «al entrar en iluminación quiero una estadística de uso de luces
/// (horas prendidas, costos…) agregada y separada por habitación», con el lenguaje de Respaldo › Uso). Energía de los medidores de
/// Powercalc de cada luz; horas de los contadores `sensor.horas_luz_*` (ha_automations/luces_uso.py, desde el 2-dic-2026).
struct IluminacionUso: View {
    @Environment(Casa.self) private var casa
    /// los datos de Consumos (para saber hasta dónde hay historia y no ir más atrás con el navegador)
    let datos: ConsumosDatos
    @State private var periodo = "mes"
    /// 1.26.1 (pedido del dueño: «faltó el selector que armé ayer para cambiar de mes»): 0 = periodo actual, −1 = el anterior…
    @State private var desfase = 0
    private var lapso: Lapso { Lapso(rawValue: periodo) ?? .mes }
    @State private var kwh: [String: [Casa.Punto]] = [:]
    @State private var horas: [String: [Casa.Punto]] = [:]
    @State private var abierta: String?
    /// 1.26.5 (bug: en el iPhone quedaba gris para siempre si la primera consulta volvía vacía): carga explícita con reintentos
    @State private var cargando = true

    static let paleta: [Color] = [Color(red: 1, green: 0.70, blue: 0), Color(red: 1, green: 0.54, blue: 0.24), Color(red: 0.75, green: 0.35, blue: 0.95),
                                  Color(red: 0.39, green: 0.82, blue: 1), Color(red: 0.19, green: 0.82, blue: 0.35), Color(red: 0.37, green: 0.36, blue: 0.90),
                                  Color(red: 1, green: 0.27, blue: 0.23), Color(red: 0.18, green: 0.83, blue: 0.75), Color(red: 1, green: 0.84, blue: 0.04),
                                  Color(red: 0.64, green: 0.61, blue: 0.82), Color(red: 0.55, green: 0.55, blue: 0.58)]

    private var inicio: Date { lapso.inicio(Date(), desfase: desfase) }
    private var fin: Date { lapso.fin(Date(), desfase: desfase) }

    struct Fila { let p: Manifiesto.PiezaLuces; let c: Color; let h: Double; let k: Double }

    private func suma(_ pts: [Casa.Punto]?) -> Double { (pts ?? []).filter { $0.t >= inicio && $0.t < fin }.reduce(0) { $0 + max(0, $1.v) } }
    private func horasDe(_ l: Manifiesto.PiezaLuces.Luz) -> Double { suma(horas[l.h ?? ""]) }
    private func kwhDe(_ l: Manifiesto.PiezaLuces.Luz) -> Double { suma(kwh[l.e]) }

    private func filas(_ piezas: [Manifiesto.PiezaLuces]) -> [Fila] {
        var out: [Fila] = []
        for (i, p) in piezas.enumerated() {
            let h = p.luces.reduce(0.0) { $0 + horasDe($1) }
            let k = p.luces.reduce(0.0) { $0 + kwhDe($1) }
            out.append(Fila(p: p, c: Self.paleta[i % Self.paleta.count], h: h, k: k))
        }
        return out.sorted { $0.h == $1.h ? $0.k > $1.k : $0.h > $1.h }
    }

    // MARK: en vivo (1.26.5, pedido del dueño: «agrega en luces el uso realtime»)
    private func encendida(_ l: Manifiesto.PiezaLuces.Luz) -> Bool {
        if let luz = l.luz { return casa.e(luz)?.estado == "on" }
        return wDe(l) > 0.5
    }
    private func wDe(_ l: Manifiesto.PiezaLuces.Luz) -> Double { max(0, casa.e(l.w)?.numero ?? 0) }
    private func wPieza(_ p: Manifiesto.PiezaLuces) -> Double { p.luces.filter(encendida).reduce(0) { $0 + wDe($1) } }

    private var precio: Double { casa.manifiesto?.consumos.flatMap { casa.e($0.precio)?.numero } ?? 0 }

    var body: some View {
        if let piezas = casa.manifiesto?.luces_uso {
            VStack(alignment: .leading, spacing: 12) {
                TituloGrupo(titulo: "Uso de luces", icono: "mdi:lightbulb-group-outline", color: Self.paleta[0])
                LucesAhora(piezas: piezas) { EmptyView() }
                contenido(piezas, filas(piezas))
                    .redacted(reason: cargando ? .placeholder : [])   // mientras llegan las estadísticas (~2 s), no «$0»
            }
            .task(id: "\(periodo)|\(desfase)|\(casa.fase == .conectada)") { await cargar(piezas) }
            .onChange(of: periodo) { desfase = 0 }
        }
    }

    private func cargar(_ piezas: [Manifiesto.PiezaLuces]) async {
        let es = piezas.flatMap { $0.luces.map(\.e) }
        let hs = piezas.flatMap { $0.luces.compactMap(\.h) }
        let per = periodo == "dia" ? "hour" : periodo == "mes" ? "day" : "month"
        cargando = true
        for intento in 0..<4 {
            async let a = casa.estadisticas(es, desde: inicio, periodo: per, tipo: "change")
            async let b = casa.estadisticas(hs, desde: inicio, periodo: per, tipo: "change")
            let (x, y) = await (a, b)
            if Task.isCancelled { return }
            if !x.isEmpty || intento == 3 { kwh = x; horas = y; break }
            try? await Task.sleep(for: .seconds(2))   // sin conexión lista o respuesta vacía: reintentar
        }
        cargando = false
    }

    private func contenido(_ piezas: [Manifiesto.PiezaLuces], _ fs: [Fila]) -> some View {
        let totH = fs.reduce(0.0) { $0 + $1.h }
        let totK = fs.reduce(0.0) { $0 + $1.k }
        // mientras los contadores de horas no acumulan (parten el 2-dic, la estadística es por hora), el gráfico y las barras van en kWh
        let usaH = totH > 0
        let maxH = max(fs.map { usaH ? $0.h : $0.k }.max() ?? 0, 0.0001)
        let series: [(Color, [Casa.Punto])] = fs.map { f in (f.c, f.p.luces.flatMap { usaH ? (horas[$0.h ?? ""] ?? []) : (kwh[$0.e] ?? []) }.filter { $0.t < fin }) }
        let ley: [(Color, String)] = fs.filter { $0.h > 0 || $0.k > 0 }.map { ($0.c, $0.p.n) }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 8) {
                SelectorVidrio(opciones: Lapso.opciones, seleccion: $periodo, compacto: true).frame(width: 186)
                NavegadorPeriodo(lapso: lapso, desfase: $desfase, minDesfase: lapso.minDesfase(datos))
            }
            .frame(maxWidth: .infinity)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                MiniCifra(valor: Fmt.pesos(totK * precio), etiqueta: "costo", color: Self.paleta[0])
                MiniCifra(valor: Fmt.kwh(totK), etiqueta: "energía")
                MiniCifra(valor: UsoRespaldo.horas(totH), etiqueta: "horas de luz")
            }
            Tarjeta(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(periodo == "dia" ? "Por hora" : periodo == "mes" ? "Por día" : "Por mes").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(usaH ? "horas de luz" : "kWh").font(.caption).foregroundStyle(.secondary)
                    }
                    Columnas(periodo: periodo, inicio: inicio, series: series)
                    FlowLeyenda(items: ley)
                }
            }
            Tarjeta(padding: 14) {
                VStack(spacing: 0) {
                    ForEach(Array(fs.enumerated()), id: \.element.p.id) { i, f in
                        if i > 0 { Divider() }
                        filaPieza(f, total: usaH ? totH : totK, maxH: maxH, usaH: usaH)
                    }
                }
            }
            NotaInfo(texto: "Horas de luz = suma de las horas de cada luz encendida (dos luces una hora = 2 h), contadas desde el 2 de diciembre de 2026; antes, el gráfico y las barras van en kWh. Energía y costo, de los medidores de cada luz a la tarifa actual.")
        }
    }

    private func filaPieza(_ f: Fila, total: Double, maxH: Double, usaH: Bool) -> some View {
        let abiertaEsta = abierta == f.p.id
        let n = f.p.luces.count
        let detalle = "\(UsoRespaldo.horas(f.h)) de luz · \(Fmt.kwh(f.k)) · \(n) \(n == 1 ? "luz" : "luces")"
        let v = usaH ? f.h : f.k
        let pct = total > 0 ? "\(Fmt.num(v / total * 100)) %" : "–"
        let frac = CGFloat(v / maxH)
        return Button { withAnimation(.snappy) { abierta = abiertaEsta ? nil : f.p.id } } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Circle().fill(f.c).frame(width: 8, height: 8)
                    Text(f.p.n).font(.subheadline)
                    if f.p.luces.contains(where: encendida) {
                        Image(systemName: "lightbulb.fill").font(.caption2).foregroundStyle(f.c)   // encendida ahora
                    }
                    Spacer()
                    Text(Fmt.pesos(f.k * precio)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    Image(systemName: abiertaEsta ? "chevron.up" : "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }
                HStack {
                    Text(detalle)
                    Spacer()
                    Text(pct).monospacedDigit()
                }
                .font(.caption).foregroundStyle(.secondary)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule().fill(f.c).frame(width: max(4, g.size.width * frac))
                    }
                }
                .frame(height: 5)
                if abiertaEsta { lucesDe(f.p) }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func lucesDe(_ p: Manifiesto.PiezaLuces) -> some View {
        let ls = p.luces.sorted { horasDe($0) > horasDe($1) }
        return VStack(spacing: 6) {
            ForEach(ls, id: \.e) { l in
                HStack {
                    Image(systemName: encendida(l) ? "lightbulb.fill" : "lightbulb").font(.caption2)
                        .foregroundStyle(encendida(l) ? Self.paleta[0] : Color.secondary.opacity(0.5))
                    Text(l.n).font(.caption)
                    if encendida(l), wDe(l) > 0 { Pildora(texto: Fmt.watts(wDe(l)), color: Self.paleta[0]).fixedSize() }
                    Spacer()
                    Text("\(UsoRespaldo.horas(horasDe(l))) · \(Fmt.kwh(kwhDe(l)))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(.top, 4).padding(.leading, 16)
    }

    /// columnas apiladas por habitación (hora del día · día del mes · mes del año)
    struct Columnas: View {
        let periodo: String
        let inicio: Date
        let series: [(Color, [Casa.Punto])]
        var body: some View {
            let cal = Calendar.current
            let comp: Calendar.Component = periodo == "dia" ? .hour : periodo == "mes" ? .day : .month
            let n = periodo == "dia" ? 24 : periodo == "mes" ? (cal.range(of: .day, in: .month, for: inicio)?.count ?? 30) : 12
            let idx: (Date) -> Int = { t in max(0, min(n - 1, (cal.dateComponents([comp], from: inicio, to: t).value(for: comp) ?? 0))) }
            var pilas = Array(repeating: [(Color, Double)](), count: n)
            for (c, pts) in series { var v = Array(repeating: 0.0, count: n); for p in pts where p.t >= inicio { v[idx(p.t)] += max(0, p.v) }
                for i in 0..<n where v[i] > 0 { pilas[i].append((c, v[i])) } }
            let maxV = max(pilas.map { $0.reduce(0) { $0 + $1.1 } }.max() ?? 0, 0.01)
            let marcas = periodo == "dia" ? [0, 6, 12, 18, 23] : periodo == "mes" ? [1, 8, 15, 22, 29] : [1, 4, 7, 10]
            return VStack(spacing: 4) {
                Canvas { ctx, size in
                    let w = size.width / CGFloat(n), h = size.height
                    for i in 0..<n {
                        var y = h
                        for (c, v) in pilas[i] {
                            let hh = h * CGFloat(v / maxV)
                            ctx.fill(Path(CGRect(x: CGFloat(i) * w + 1, y: y - hh, width: max(1, w - 2), height: hh)), with: .color(c))
                            y -= hh
                        }
                        if pilas[i].isEmpty {
                            ctx.fill(Path(roundedRect: CGRect(x: CGFloat(i) * w + 1, y: h - 2, width: max(1, w - 2), height: 2), cornerRadius: 1), with: .color(.secondary.opacity(0.25)))
                        }
                    }
                }
                .frame(height: 90)
                HStack {
                    ForEach(marcas, id: \.self) { m in
                        Text(periodo == "anio" ? cal.shortMonthSymbols[m - 1] : "\(m)").font(.caption2).foregroundStyle(.secondary)
                        if m != marcas.last { Spacer() }
                    }
                }
            }
        }
    }

    struct FlowLeyenda: View {
        let items: [(Color, String)]
        var body: some View {
            let cols = [GridItem(.adaptive(minimum: 96), spacing: 6, alignment: .leading)]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(it.0).frame(width: 8, height: 8); Text(it.1).lineLimit(1) }
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}


/// Las luces en vivo (1.26.5; 1.67.0 compartida): «Ahora · n/total» con los W, la barra por pieza y sus cápsulas. Vive en
/// Consumos › Iluminación y, desde la 1.67.0 (propuesta B del lienzo «Luces · encabezado», elegida por el dueño el 10-dic),
/// es el encabezado de Luces: ahí las cápsulas abren su pieza y el pie trae piezas con luz, $ del mes y «Apagar todas».
struct LucesAhora<Pie: View>: View {
    @Environment(Casa.self) private var casa
    let piezas: [Manifiesto.PiezaLuces]
    var navegable = false
    @ViewBuilder var pie: Pie

    private func encendida(_ l: Manifiesto.PiezaLuces.Luz) -> Bool {
        if let luz = l.luz { return casa.e(luz)?.estado == "on" }
        return wDe(l) > 0.5
    }
    private func wDe(_ l: Manifiesto.PiezaLuces.Luz) -> Double { max(0, casa.e(l.w)?.numero ?? 0) }
    private func wPieza(_ p: Manifiesto.PiezaLuces) -> Double { p.luces.filter(encendida).reduce(0) { $0 + wDe($1) } }

    var body: some View {
        let paleta = IluminacionUso.paleta
        let col = Dictionary(uniqueKeysWithValues: piezas.enumerated().map { ($1.id, paleta[$0 % paleta.count]) })
        let vivas = piezas.map { p in (p: p, c: col[p.id] ?? .gray, n: p.luces.filter(encendida).count, w: wPieza(p)) }
            .filter { $0.n > 0 }.sorted { $0.w > $1.w }
        let total = piezas.reduce(0) { $0 + $1.luces.count }
        let enc = vivas.reduce(0) { $0 + $1.n }
        let w = vivas.reduce(0.0) { $0 + $1.w }
        let existe = Set(casa.manifiesto?.piezas.map(\.id) ?? [])
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: enc > 0 ? "lightbulb.max.fill" : "lightbulb").font(.subheadline.weight(.semibold))
                        .foregroundStyle(enc > 0 ? paleta[0] : .secondary)
                        .symbolEffect(.pulse, options: .repeating, isActive: enc > 0)
                    Text("Ahora").font(.subheadline.weight(.semibold))
                    ChipDato(icono: "lightbulb.fill", texto: "\(enc)/\(total)", color: enc > 0 ? paleta[0] : .secondary)
                    Spacer()
                    Text(Fmt.watts(w)).font(.title3.weight(.bold)).monospacedDigit().contentTransition(.numericText())
                }
                if enc > 0 {
                    BarraPartes(partes: vivas.map { ($0.c, max($0.w, 0.5)) }, alto: 8)
                    Flujo(espacio: 6) {
                        ForEach(vivas, id: \.p.id) { v in
                            let pild = Pildora(texto: "\(v.p.n) · \(v.n) · \(Fmt.watts(v.w))", color: v.c).fixedSize()
                            if navegable && existe.contains(v.p.id) {
                                NavigationLink(value: Ruta.pieza(v.p.id)) { pild }.buttonStyle(.tocable)
                            } else { pild }
                        }
                    }
                }
                pie
            }
            .animation(.snappy, value: w)
        }
    }
}
