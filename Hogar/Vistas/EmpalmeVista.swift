import SwiftUI
import Charts

// MARK: Empalme 1.54.0 (2026-12-06, pedido del dueño)
// «No tengo una manera fácil de ver el empalme en términos de su total y luego el historial detallado: al tocar el empalme, un
// detalle con los peaks, filtro por minutos, hora, día, mes… quiero tener control de las estadísticas del empalme» + alerta de
// umbral en el Inicio y push (ha_automations/empalme_alerta.py). Propuesta aprobada: hoja con W · A · V, resoluciones, peaks con
// «¿quién lo causó?», tensión y umbrales editables.
// Datos: Minuto = historial crudo del recorder (30 días); Hora/Día/Mes/Año = estadísticas (mín, promedio, máx) que guarda HA
// para siempre. Quién causó un peak = los equipos medidos (manifiesto energia2.equipos) en ese momento: 5 min si fue en los últimos
// 10 días (estadísticas cortas), si no el promedio de esa hora.

struct EmpalmeVista: View {
    @Environment(Casa.self) private var casa

    enum Magnitud: String, CaseIterable, Identifiable {
        case w = "W", a = "A", v = "V"
        var id: String { rawValue }
        var titulo: String { switch self { case .w: "Potencia"; case .a: "Corriente"; case .v: "Tensión" } }
    }
    enum Rango: String, CaseIterable, Identifiable {
        case minuto = "Min", hora = "Hora", dia = "Día", mes = "Mes", anio = "Año"
        var id: String { rawValue }
    }
    struct Muestra: Identifiable, Equatable {
        let t: Date
        let prom, min, max: Double
        var id: Date { t }
    }
    struct Peak: Identifiable, Hashable {
        let t: Date
        let v: Double
        let fino: Bool          // del historial por minuto (o de 5 min): el momento exacto
        var id: Date { t }
    }

    @State private var mag: Magnitud = .a
    @State private var rango: Rango = ProcessInfo.processInfo.environment["HOGAR_FILTRO"] == "min" ? .minuto : .dia   // DEBUG: capturas
    @State private var atras = 0
    @State private var serie: [Muestra]?
    @State private var extremos: (hoy: Peak?, mes: Peak?, anio: Peak?) = (nil, nil, nil)
    @State private var tension: (min: Double, max: Double)?
    @State private var abierto: Peak?
    @State private var culpables: [Date: [(String, Double)]] = [:]
    @State private var seleccion: Date?

    /// La hoja sobre lo que esté abierto (el flujo es a su vez una hoja).
    static func abrir(_ casa: Casa) {
        Presentador.hoja(casa) { NavigationStack { EmpalmeVista() } }
    }

    private var e2: Manifiesto.Energia2? { casa.manifiesto?.energia2 }
    private var cap: Double { e2?.capacidad_a ?? 40 }
    private func entidad(_ m: Magnitud) -> String? {
        switch m { case .w: e2?.empalme; case .a: e2?.corriente; case .v: e2?.voltaje }
    }

    var body: some View {
        ScrollViewReader { px in
        ScrollView {
            VStack(spacing: 14) {
                ahora
                alerta
                Tarjeta(padding: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        SelectorVidrio(opciones: Magnitud.allCases.map { ($0, $0.titulo) }, seleccion: $mag)
                        SelectorVidrio(opciones: Rango.allCases.map { ($0, $0.rawValue) }, seleccion: $rango, compacto: true)
                        navegacion
                        grafico
                    }
                }
                fichasPeak
                if mag != .v, let t = tension { fichasTension(t) }
                listaPeaks
                umbrales
                NotaInfo(texto: "Min = cada minuto, del historial del medidor (últimos 30 días). Hora, Día, Mes y Año = las estadísticas que HA guarda para siempre: mínimo, promedio y máximo de cada período (la banda es el rango, la línea el promedio). Capacidad del empalme: \(Fmt.num(cap)) A. «¿Quién?» suma los equipos medidos en ese momento (5 min si fue en los últimos 10 días; si no, el promedio de esa hora): lo que no tiene medidor no aparece. Los avisos usan los umbrales de abajo: alto 2 min sobre su %, crítico 30 s; vuelve a normal 5 puntos bajo el alto. Se apagan o pasan a la Actividad en Más › Seguridad y avisos › Empalme al límite.")
                    .font(.caption2).id("fin")
            }
            .padding(16)
        }
        .task {   // DEBUG: HOGAR_ABAJO=1 baja al final (capturas del simulador)
            guard ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            withAnimation { px.scrollTo("fin", anchor: .bottom) }
        }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Empalme")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(mag.rawValue)-\(rango.rawValue)-\(atras)-\(casa.fase == .conectada)") {
            guard casa.fase == .conectada else { return }
            await cargar()
        }
        .onChange(of: rango) { atras = 0 }
    }

    // MARK: ahora

    private var ahora: some View {
        let w = casa.e(e2?.empalme)?.numero, a = casa.e(e2?.corriente)?.numero, v = casa.e(e2?.voltaje)?.numero
        let u = (a ?? 0) / cap
        let c = Idioma.colorEmpalme(u)
        return Tarjeta(padding: 16, encendido: true, tinte: c, dato: true) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(Fmt.watts(w)).font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
                    Spacer(minLength: 0)
                    capsula("\(Fmt.num(a, 1)) A", c)
                    if v != nil { capsula("\(Fmt.num(v)) V", .secondary) }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule().fill(c.opacity(0.8)).frame(width: max(6, g.size.width * CGFloat(min(1, max(0, u)))))
                        ForEach([umbral(\.alto), umbral(\.critico)].compactMap { $0 }, id: \.self) { p in
                            Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 1.5)
                                .offset(x: g.size.width * CGFloat(min(1, p / 100)))
                        }
                    }
                }
                .frame(height: 10)
                HStack {
                    capsula("\(Fmt.num(u * 100)) % de \(Fmt.num(cap)) A", c)
                    Spacer()
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func capsula(_ t: String, _ c: Color) -> some View {
        Text(t).font(.subheadline.weight(.semibold)).monospacedDigit()
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(c.opacity(0.16), in: Capsule())
    }

    private func umbral(_ k: KeyPath<Manifiesto.Energia2.Alerta, String>) -> Double? {
        e2?.alerta.flatMap { casa.e($0[keyPath: k])?.numero }
    }

    // MARK: alerta en curso

    @ViewBuilder private var alerta: some View {
        if let al = e2?.alerta, let nivel = casa.e(al.nivel)?.estado, nivel != "Normal", !nivel.isEmpty, nivel != "unknown" {
            let rojo = nivel == "Crítico"
            let c = Color.hogar(rojo ? "red" : "amber")
            let peak = casa.e(al.peak)?.numero ?? 0
            let desde = (casa.e(al.desde)?.attrs["timestamp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            Tarjeta(padding: 14, encendido: true, tinte: c, dato: true) {
                HStack(spacing: 12) {
                    Icono(nombre: rojo ? "mdi:flash-alert" : "mdi:alert-outline", tam: 26).foregroundStyle(c)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(rojo ? "Al límite" : "Consumo alto").font(.headline)
                        HStack(spacing: 6) {
                            if let desde { capsula("desde \(Fmt.hora24(desde))", c) }
                            capsula("peak \(Fmt.num(peak)) A · \(Fmt.num(peak / cap * 100)) %", c)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: período

    private var ventana: (desde: Date, hasta: Date, periodo: String, titulo: String) {
        let cal = Calendar.current, hoy = cal.startOfDay(for: Date())
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL")
        switch rango {
        case .minuto:
            let d = cal.date(byAdding: .day, value: -atras, to: hoy)!
            f.dateFormat = "EEEE d 'de' MMMM"
            return (d, cal.date(byAdding: .day, value: 1, to: d)!, "minuto", atras == 0 ? "Hoy" : atras == 1 ? "Ayer" : f.string(from: d).capitalized)
        case .hora:
            let fin = cal.date(byAdding: .day, value: 1 - 7 * atras, to: hoy)!
            let ini = cal.date(byAdding: .day, value: -7, to: fin)!
            f.dateFormat = "d MMM"
            return (ini, fin, "hour", atras == 0 ? "Últimos 7 días" : "\(f.string(from: ini)) – \(f.string(from: fin.addingTimeInterval(-1)))")
        case .dia:
            let m = cal.date(byAdding: .month, value: -atras, to: cal.date(from: cal.dateComponents([.year, .month], from: hoy))!)!
            f.dateFormat = "MMMM yyyy"
            return (m, cal.date(byAdding: .month, value: 1, to: m)!, "day", f.string(from: m).capitalized)
        case .mes:
            let y = cal.date(byAdding: .year, value: -atras, to: cal.date(from: cal.dateComponents([.year], from: hoy))!)!
            return (y, cal.date(byAdding: .year, value: 1, to: y)!, "month", "\(cal.component(.year, from: y))")
        case .anio:
            let y = cal.date(from: cal.dateComponents([.year], from: hoy))!
            return (cal.date(byAdding: .year, value: -5, to: y)!, cal.date(byAdding: .year, value: 1, to: y)!, "month", "Por año")
        }
    }

    private var navegacion: some View {
        let tope = rango == .minuto ? 29 : rango == .anio ? 0 : 20
        return HStack {
            Button { atras += 1 } label: { Image(systemName: "chevron.left").frame(width: 32, height: 28) }
                .disabled(atras >= tope)
            Spacer()
            Text(ventana.titulo).font(.subheadline.weight(.semibold))
            Spacer()
            Button { atras -= 1 } label: { Image(systemName: "chevron.right").frame(width: 32, height: 28) }
                .disabled(atras == 0)
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
    }

    // MARK: gráfico

    private var unidad: String { mag.rawValue }
    private func fmt(_ v: Double) -> String {
        switch mag { case .w: Fmt.watts(v); case .a: "\(Fmt.num(v, v < 10 ? 1 : 0)) A"; case .v: "\(Fmt.num(v)) V" }
    }
    private var color: Color { mag == .v ? .hogar("indigo") : Idioma.energia }

    @ViewBuilder private var grafico: some View {
        if let s = serie {
            if s.isEmpty {
                Text("Sin datos en este período").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 200)
            } else {
                let pk = mag == .v ? s.min { $0.min < $1.min } : s.max { $0.max < $1.max }
                let sel = seleccion.flatMap { t in s.min { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) } }
                Chart {
                    ForEach(s) { m in
                        AreaMark(x: .value("t", m.t), yStart: .value("mín", m.min), yEnd: .value("máx", m.max))
                            .foregroundStyle(color.opacity(0.22)).interpolationMethod(.monotone)
                        LineMark(x: .value("t", m.t), y: .value("prom", m.prom))
                            .foregroundStyle(color).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 1.6))
                    }
                    if mag == .a {
                        RuleMark(y: .value("cap", cap)).foregroundStyle(Color.hogar("red").opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .annotation(position: .top, alignment: .leading) { Text("\(Fmt.num(cap)) A").font(.caption2).foregroundStyle(.secondary) }
                        if let al = umbral(\.alto) {
                            RuleMark(y: .value("alto", cap * al / 100)).foregroundStyle(Color.hogar("amber").opacity(0.5))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        }
                    }
                    if let pk {
                        PointMark(x: .value("t", pk.t), y: .value("pk", mag == .v ? pk.min : pk.max))
                            .foregroundStyle(mag == .v ? Color.hogar("indigo") : Color.hogar("orange")).symbolSize(50)
                    }
                    if let sel {
                        RuleMark(x: .value("sel", sel.t)).foregroundStyle(Color.secondary.opacity(0.4))
                            .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                                VStack(spacing: 1) {
                                    Text(etiquetaTiempo(sel.t)).font(.caption2).foregroundStyle(.secondary)
                                    Text("\(fmt(sel.min)) – \(fmt(sel.max))").font(.caption.weight(.semibold)).monospacedDigit()
                                }
                                .padding(6).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                            }
                    }
                }
                .chartXSelection(value: $seleccion)
                .chartYScale(domain: .automatic(includesZero: mag != .v))
                .frame(height: 220)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    private func etiquetaTiempo(_ t: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL")
        switch rango {
        case .minuto: f.dateFormat = "HH:mm"
        case .hora: f.dateFormat = "EEE d · HH:00"
        case .dia: f.dateFormat = "EEE d MMM"
        case .mes: f.dateFormat = "MMMM"
        case .anio: f.dateFormat = "yyyy"
        }
        return f.string(from: t)
    }

    // MARK: fichas

    private func celda(_ icono: String, _ valor: String, _ etiqueta: String, _ sub: String?, _ c: Color) -> some View {
        VStack(spacing: 3) {
            Icono(nombre: icono, tam: 15).foregroundStyle(c)
            Text(valor).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(etiqueta).font(.caption2).foregroundStyle(.secondary)
            if let sub { Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(c.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var fichasPeak: some View {
        let ic = mag == .v ? "mdi:arrow-collapse-down" : "mdi:arrow-collapse-up"
        let c = mag == .v ? Color.hogar("indigo") : Color.hogar("orange")
        let nombre = mag == .v ? "Mínima" : "Peak"
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL")
        func sub(_ p: Peak?, _ formato: String) -> String? { p.map { f.dateFormat = formato; return f.string(from: $0.t) } }
        return HStack(spacing: 8) {
            celda(ic, extremos.hoy.map { fmt($0.v) } ?? "–", "\(nombre) hoy", sub(extremos.hoy, "HH:mm"), c)
            celda(ic, extremos.mes.map { fmt($0.v) } ?? "–", "\(nombre) mes", sub(extremos.mes, "d MMM HH:mm"), c)
            celda(ic, extremos.anio.map { fmt($0.v) } ?? "–", "\(nombre) año", sub(extremos.anio, "d MMM HH:mm"), c)
        }
    }

    private func fichasTension(_ t: (min: Double, max: Double)) -> some View {
        HStack(spacing: 8) {
            celda("mdi:sine-wave", "\(Fmt.num(t.min)) V", "Tensión mín.", ventana.titulo, t.min < 200 ? .hogar("amber") : .hogar("indigo"))
            celda("mdi:sine-wave", "\(Fmt.num(t.max)) V", "Tensión máx.", ventana.titulo, .hogar("indigo"))
        }
    }

    // MARK: mayores peaks del período + ¿quién?

    private var topPeaks: [Peak] {
        guard let s = serie, !s.isEmpty else { return [] }
        let orden = mag == .v ? s.sorted { $0.min < $1.min } : s.sorted { $0.max > $1.max }
        var out: [Peak] = []
        // separados al menos 3 muestras: un peak largo no ocupa toda la lista
        let paso: TimeInterval = { switch rango { case .minuto: 180; case .hora: 3 * 3600; case .dia: 86400; default: 1 } }()
        for m in orden where !out.contains(where: { abs($0.t.timeIntervalSince(m.t)) < paso }) {
            out.append(Peak(t: m.t, v: mag == .v ? m.min : m.max, fino: rango == .minuto))
            if out.count == 5 { break }
        }
        return out
    }

    @ViewBuilder private var listaPeaks: some View {
        let ps = topPeaks
        if !ps.isEmpty {
            Tarjeta(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(mag == .v ? "Tensiones más bajas" : "Mayores peaks").font(.subheadline.weight(.semibold))
                    ForEach(ps) { p in
                        Button { abrir(p) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(etiquetaTiempo(p.t)).font(.subheadline)
                                    Spacer()
                                    capsula(fmt(p.v), mag == .v ? .hogar("indigo") : .hogar("orange"))
                                    if mag != .v && rango != .mes && rango != .anio {
                                        Image(systemName: abierto == p ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                if abierto == p {
                                    if let q = culpables[p.t] {
                                        if q.isEmpty {
                                            Text("Ningún equipo medido sobre 150 W").font(.caption).foregroundStyle(.secondary)
                                        } else {
                                            FlowCapsulas(items: q.map { "\($0.0) \(Fmt.watts($0.1))" })
                                        }
                                    } else { ProgressView().frame(maxWidth: .infinity) }
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(mag == .v || rango == .mes || rango == .anio)
                        if p != ps.last { Divider() }
                    }
                }
            }
        }
    }

    private func abrir(_ p: Peak) {
        abierto = abierto == p ? nil : p
        guard abierto != nil, culpables[p.t] == nil else { return }
        Task { culpables[p.t] = await quien(p) }
    }

    /// Equipos medidos en el momento del peak: 5 min si está en las estadísticas cortas (10 días), si no la hora.
    private func quien(_ p: Peak) async -> [(String, Double)] {
        guard let eqs = e2?.equipos, !eqs.isEmpty else { return [] }
        let cal = Calendar.current
        let fino = Date().timeIntervalSince(p.t) < 9.5 * 86400 && rango == .minuto
        let ini: Date = fino
            ? Date(timeIntervalSince1970: (p.t.timeIntervalSince1970 / 300).rounded(.down) * 300)
            : cal.dateInterval(of: rango == .dia ? .day : .hour, for: p.t)!.start
        let fin = rango == .dia && !fino ? cal.date(byAdding: .day, value: 1, to: ini)! : ini.addingTimeInterval(fino ? 300 : 3600)
        let ids = Array(Set(eqs.flatMap(\.p)))
        // en Día, el máximo de cada equipo en el día (qué pudo coincidir); si no, el promedio del tramo
        let tipo = rango == .dia && !fino ? "max" : "mean"
        let st = await Self.estadisticas(casa, ids, desde: ini, hasta: fin, periodo: fino ? "5minute" : "hour", tipo: tipo)
        var out: [(String, Double)] = []
        for e in eqs {
            var w = 0.0
            for id in e.p { w += (st[id] ?? []).max() ?? 0 }
            if w > 150 { out.append((e.n, w)) }
        }
        out.sort { $0.1 > $1.1 }
        return Array(out.prefix(5))
    }

    // MARK: umbrales

    @ViewBuilder private var umbrales: some View {
        if let al = e2?.alerta {
            Tarjeta(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Avisos").font(.subheadline.weight(.semibold))
                    filaUmbral("Alto", "2 min sobre", al.alto, .hogar("amber"), 50...100)
                    filaUmbral("Crítico", "30 s sobre", al.critico, .hogar("red"), 60...110)
                }
            }
        }
    }

    private func filaUmbral(_ n: String, _ sub: String, _ id: String, _ c: Color, _ r: ClosedRange<Double>) -> some View {
        let v = casa.e(id)?.numero ?? 0
        return HStack(spacing: 10) {
            Circle().fill(c).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(n).font(.subheadline)
                Text("\(sub) \(Fmt.num(cap * v / 100)) A").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { casa.servicio("input_number", "set_value", entidad: id, datos: ["value": max(r.lowerBound, v - 5)]) } label: {
                Image(systemName: "minus").frame(width: 30, height: 30).background(Color.secondary.opacity(0.12), in: Circle())
            }
            Text("\(Fmt.num(v)) %").font(.subheadline.weight(.semibold)).monospacedDigit().frame(minWidth: 48)
            Button { casa.servicio("input_number", "set_value", entidad: id, datos: ["value": min(r.upperBound, v + 5)]) } label: {
                Image(systemName: "plus").frame(width: 30, height: 30).background(Color.secondary.opacity(0.12), in: Circle())
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: datos

    private func cargar() async {
        guard let id = entidad(mag) else { serie = []; return }
        let w = ventana
        serie = nil
        abierto = nil
        seleccion = nil
        if rango == .minuto {
            serie = await Self.minutos(casa, id, desde: w.desde, hasta: min(w.hasta, Date()))
        } else {
            var s = await Self.serie(casa, id, desde: w.desde, hasta: w.hasta, periodo: w.periodo)
            if rango == .anio {   // meses → años
                let cal = Calendar.current
                s = Dictionary(grouping: s) { cal.component(.year, from: $0.t) }.map { (y, ms) in
                    Muestra(t: cal.date(from: DateComponents(year: y))!, prom: ms.map(\.prom).reduce(0, +) / Double(ms.count),
                            min: ms.map(\.min).min()!, max: ms.map(\.max).max()!)
                }.sorted { $0.t < $1.t }
            }
            serie = s
        }
        // tensión del mismo período (fichas mín/máx) y extremos hoy · mes · año de la magnitud
        if ProcessInfo.processInfo.environment["HOGAR_DET"] == "quien", let p = topPeaks.first { abrir(p) }   // DEBUG: capturas
        async let ten = tensionDe(w.desde, w.hasta, w.periodo)
        async let ext = extremosDe(id)
        tension = await ten
        extremos = await ext
    }

    private func tensionDe(_ desde: Date, _ hasta: Date, _ periodo: String) async -> (min: Double, max: Double)? {
        guard mag != .v, let vid = e2?.voltaje else { return nil }
        let s = rango == .minuto ? await Self.minutos(casa, vid, desde: desde, hasta: min(hasta, Date()))
            : await Self.serie(casa, vid, desde: desde, hasta: hasta, periodo: periodo)
        guard !s.isEmpty else { return nil }
        return (s.map(\.min).min()!, s.map(\.max).max()!)
    }

    /// Peak (o mínima en V) de hoy, del mes y del año: máximos horarios del año; hoy afinado con el historial por minuto.
    private func extremosDe(_ id: String) async -> (hoy: Peak?, mes: Peak?, anio: Peak?) {
        let cal = Calendar.current, hoy = cal.startOfDay(for: Date())
        let anio = cal.date(from: cal.dateComponents([.year], from: hoy))!
        let mes = cal.date(from: cal.dateComponents([.year, .month], from: hoy))!
        let h = await Self.serie(casa, id, desde: anio, hasta: Date(), periodo: "hour")
        let hm = await Self.minutos(casa, id, desde: hoy, hasta: Date())
        func ext(_ xs: [Muestra], fino: Bool) -> Peak? {
            if mag == .v { return xs.min { $0.min < $1.min }.map { Peak(t: $0.t, v: $0.min, fino: fino) } }
            return xs.max { $0.max < $1.max }.map { Peak(t: $0.t, v: $0.max, fino: fino) }
        }
        let pHoy = ext(hm.isEmpty ? h.filter { $0.t >= hoy } : hm, fino: !hm.isEmpty)
        func mejor(_ a: Peak?, _ b: Peak?) -> Peak? {
            guard let a else { return b }; guard let b else { return a }
            return mag == .v ? (a.v <= b.v ? a : b) : (a.v >= b.v ? a : b)
        }
        return (pHoy, mejor(ext(h.filter { $0.t >= mes }, fino: false), pHoy), mejor(ext(h, fino: false), pHoy))
    }

    // MARK: recorder

    /// Estadísticas con mínimo, promedio y máximo de cada período.
    static func serie(_ casa: Casa, _ id: String, desde: Date, hasta: Date, periodo: String) async -> [Muestra] {
        guard let c = await casa.conexionLista() else { return [] }
        let f = ISO8601DateFormatter()
        let r = try? await c.comando(["type": "recorder/statistics_during_period", "start_time": f.string(from: desde),
                                      "end_time": f.string(from: hasta), "statistic_ids": [id], "period": periodo,
                                      "types": ["mean", "min", "max"]])
        let filas = ((r as? [String: Any])?[id] as? [[String: Any]]) ?? []
        return filas.compactMap { x in
            guard let ms = x["start"] as? Double, let m = x["mean"] as? Double else { return nil }
            return Muestra(t: Date(timeIntervalSince1970: ms / 1000), prom: m, min: (x["min"] as? Double) ?? m, max: (x["max"] as? Double) ?? m)
        }
    }

    /// Una estadística (mean o max) de varios ids.
    static func estadisticas(_ casa: Casa, _ ids: [String], desde: Date, hasta: Date, periodo: String, tipo: String) async -> [String: [Double]] {
        guard let c = await casa.conexionLista() else { return [:] }
        let f = ISO8601DateFormatter()
        let r = try? await c.comando(["type": "recorder/statistics_during_period", "start_time": f.string(from: desde),
                                      "end_time": f.string(from: hasta), "statistic_ids": ids, "period": periodo, "types": [tipo]])
        guard let d = r as? [String: [[String: Any]]] else { return [:] }
        return d.mapValues { $0.compactMap { $0[tipo] as? Double } }
    }

    /// Historial crudo de un día → mínimo, promedio y máximo por minuto (el valor se arrastra hasta el siguiente cambio).
    static func minutos(_ casa: Casa, _ id: String, desde: Date, hasta: Date) async -> [Muestra] {
        guard let c = await casa.conexionLista(), hasta > desde else { return [] }
        let f = ISO8601DateFormatter()
        let r = try? await c.comando(["type": "history/history_during_period", "entity_ids": [id], "minimal_response": true,
                                      "no_attributes": true, "significant_changes_only": false,
                                      "start_time": f.string(from: desde), "end_time": f.string(from: hasta)])
        let filas = ((r as? [String: Any])?[id] as? [[String: Any]]) ?? []
        let pts: [(Double, Double)] = filas.compactMap { x in
            guard let v = Double(x["s"] as? String ?? "") else { return nil }
            return ((x["lu"] as? Double) ?? (x["lc"] as? Double) ?? 0, v)
        }.sorted { $0.0 < $1.0 }
        guard !pts.isEmpty else { return [] }
        let t0 = desde.timeIntervalSince1970, n = Int(ceil(hasta.timeIntervalSince1970 - t0) / 60)
        var mn = [Double](repeating: .infinity, count: n), mx = [Double](repeating: -.infinity, count: n)
        var su = [Double](repeating: 0, count: n), cu = [Int](repeating: 0, count: n)
        for (i, (t, v)) in pts.enumerated() {
            let a = max(0, Int((t - t0) / 60))
            let b = min(n - 1, i + 1 < pts.count ? Int((pts[i + 1].0 - t0) / 60) : n - 1)
            guard a < n, b >= a else { continue }
            for k in a...b { mn[k] = Swift.min(mn[k], v); mx[k] = Swift.max(mx[k], v); su[k] += v; cu[k] += 1 }
        }
        return (0..<n).compactMap { k in
            cu[k] == 0 ? nil : Muestra(t: Date(timeIntervalSince1970: t0 + Double(k) * 60), prom: su[k] / Double(cu[k]), min: mn[k], max: mx[k])
        }
    }
}

/// Cápsulas que saltan de línea (los equipos de un peak).
struct FlowCapsulas: View {
    let items: [String]
    var body: some View {
        let filas = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(filas, id: \.self) { f in
                HStack(spacing: 6) {
                    ForEach(f, id: \.self) { t in
                        Text(t).font(.caption.weight(.medium)).lineLimit(1)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                }
            }
        }
    }
}
