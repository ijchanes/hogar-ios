import SwiftUI

/// 1.51.0 (dueño: «arma el calendario, foco en incidentes como cortes, si la casa está en uso, ciclos de humedad y lo que
/// sugieras»): un año en cuadritos, un cuadrito por día, pintado según la capa elegida; los incidentes llevan su punto en todas
/// las capas. Datos: stacks/ha_dashboards/calendario.py → /local/hogar-app/calendario.json (cada 3 h). Lo del historial
/// (uso, cortes, alarma, fugas, sismos, deshumidificador) existe desde que se armó el calendario y crece cada día; electricidad,
/// humedad, lluvia y el auto vienen desde el comienzo de HA. Sin historial, el uso se estima por el consumo («≈»).
struct Calendario: Decodable {
    let sitio: String
    let generado: String
    let historial_desde: String?
    let dias: [String: Dia]
    struct Dia: Decodable, Hashable {
        let uso_h: Double?, uso_est: Bool?, modo: String?
        let cortes: Int?, bat_min: Int?, bajas: Int?, alarma: Int?, fugas: Int?, sismos: Int?
        let deshum_h: Double?, deshum_ciclos: Double?
        let kwh: Double?, hum: Double?, hum_max: Double?, lluvia: Double?, auto: Double?
        var incidentes: Int { (cortes ?? 0) + (bajas ?? 0) + (alarma ?? 0) + (fugas ?? 0) + (sismos ?? 0) }
        /// el incidente que manda (para el color y el ícono)
        var principal: (String, Color)? {
            if (alarma ?? 0) > 0 { return ("bell.badge.fill", Casa.EfectosPlano.rojo) }
            if (fugas ?? 0) > 0 { return ("drop.triangle.fill", .hogar("blue")) }
            if (cortes ?? 0) > 0 { return ("bolt.slash.fill", Casa.EfectosPlano.rojo) }
            if (bajas ?? 0) > 0 { return ("bolt.trianglebadge.exclamationmark.fill", .hogar("orange")) }
            if (sismos ?? 0) > 0 { return ("waveform.path.ecg", .hogar("purple")) }
            return nil
        }
    }
}

extension Casa {
    func calendario() async -> Calendario? {
        guard let (d, _) = await bajarLocal("calendario.json") else { return nil }
        return try? JSONDecoder().decode(Calendario.self, from: d)
    }
}

enum CapaCalendario: String, CaseIterable, Identifiable {
    case incidentes, uso, humedad, energia, lluvia, auto
    var id: String { rawValue }
    var titulo: String {
        ["incidentes": "Incidentes", "uso": "Uso", "humedad": "Humedad", "energia": "Energía", "lluvia": "Lluvia", "auto": "Auto"][rawValue]!
    }
}

struct CalendarioVista: View {
    @Environment(Casa.self) private var casa
    @State private var cal: Calendario?
    @State private var cargando = true
    @AppStorage("calendario.capa") private var capaRaw = CapaCalendario.incidentes.rawValue
    @State private var anio = Calendar.current.component(.year, from: Date())
    @State private var diaAbierto: DiaSel?
    @State private var mesAbierto: Int?

    struct DiaSel: Identifiable { let id: String }

    private var capa: CapaCalendario { CapaCalendario(rawValue: capaRaw) ?? .incidentes }
    static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "America/Santiago"); return f }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let cal {
                    resumen(cal)
                    selector(cal)
                    navegadorAnio(cal)
                    Tarjeta(padding: 12) { anual(cal) }
                    leyenda(cal)
                    incidentes(cal)
                } else if cargando {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    Text("El calendario todavía no está en Home Assistant.").foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Calendario")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                InfoBoton(texto: "Un cuadrito por día. Incidentes: cortes de luz (rojo), bajas de tensión (naranja), alarma (rojo), fugas (azul) y sismos (morado); en las otras capas el punto rojo marca el día con incidente. Uso: horas con alguien en casa; antes de que existiera el registro detallado se estima por el consumo (más claro). Humedad: promedio del día. Energía: kWh del día. Lluvia y Auto según la casa. Toca un mes para verlo grande y un día para su detalle. Se actualiza cada 3 horas.")
            }
        }
        .task(id: casa.sitio) {
            cargando = true
            cal = await casa.calendario()
            cargando = false
        }
        .sheet(item: $diaAbierto) { s in
            if let d = cal?.dias[s.id] { DiaCalendarioHoja(fecha: s.id, d: d).presentationDetents([.medium, .large]).hojaOpaca() }
        }
        .navigationDestination(item: $mesAbierto) { m in
            if let cal { MesCalendario(cal: cal, anio: anio, mes: m, capa: capa, abrir: { diaAbierto = DiaSel(id: $0) }) }
        }
    }

    // MARK: piezas

    private func capas(_ cal: Calendario) -> [CapaCalendario] {
        CapaCalendario.allCases.filter { c in
            switch c {
            case .lluvia: return cal.dias.values.contains { $0.lluvia != nil }
            case .auto: return cal.dias.values.contains { $0.auto != nil }
            default: return true
            }
        }
    }

    private func selector(_ cal: Calendario) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(capas(cal)) { c in
                    let on = c == capa
                    Button { withAnimation(.snappy) { capaRaw = c.rawValue } } label: {
                        Text(c.titulo).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 13).padding(.vertical, 7)
                            .foregroundStyle(on ? Color.white : Color.secondary)
                            .background(on ? Color.hogar("blue") : Color.secondary.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// lo de los últimos 30 días, en fichas
    private func resumen(_ cal: Calendario) -> some View {
        let hoy = Date()
        let ult = (0..<30).compactMap { i -> Calendario.Dia? in
            cal.dias[Self.fmt.string(from: hoy.addingTimeInterval(Double(-i) * 86400))]
        }
        let cortes = ult.reduce(0) { $0 + ($1.cortes ?? 0) }
        let enUso = ult.filter { ($0.uso_h ?? 0) >= 1 }.count
        let deshH = ult.reduce(0.0) { $0 + ($1.deshum_h ?? 0) }
        let ultimoCorte = cal.dias.filter { ($0.value.cortes ?? 0) > 0 }.keys.max()
        return GrillaFichas {
            Ficha(icono: "mdi:flash-off", valor: "\(cortes)", etiqueta: cortes == 1 ? "corte en 30 días" : "cortes en 30 días",
                  color: cortes > 0 ? Casa.EfectosPlano.rojo : .hogar("green"), activa: cortes > 0)
            if let u = ultimoCorte {
                let b = cal.dias[u]?.bat_min ?? 0
                Ficha(icono: "mdi:history", valor: Self.corta(u), etiqueta: b > 0 ? "último corte · \(b) min" : "último corte", color: .secondary)
            }
            Ficha(icono: "mdi:home-account", valor: "\(enUso)", etiqueta: enUso == 1 ? "día con gente" : "días con gente", color: .hogar("green"))
            if ult.contains(where: { $0.deshum_h != nil }) {
                Ficha(icono: "mdi:air-humidifier", valor: "\(Fmt.num(deshH, 0)) h", etiqueta: "deshumidificador · 30 días", color: .hogar("cyan"))
            }
        }
    }

    static func corta(_ iso: String) -> String {
        guard let d = fmt.date(from: iso) else { return iso }
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "d MMM"
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }

    private func navegadorAnio(_ cal: Calendario) -> some View {
        let anios = Set(cal.dias.keys.compactMap { Int($0.prefix(4)) })
        return HStack {
            Button { anio -= 1 } label: { Image(systemName: "chevron.left") }.disabled(!anios.contains(anio - 1))
            Spacer()
            Text(String(anio)).font(.title3.weight(.bold)).monospacedDigit()
            Spacer()
            Button { anio += 1 } label: { Image(systemName: "chevron.right") }.disabled(!anios.contains(anio + 1))
        }
        .font(.headline)
        .padding(.horizontal, 6)
    }

    private func anual(_ cal: Calendario) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 14) {
            ForEach(1...12, id: \.self) { m in
                Button { mesAbierto = m } label: { MesMini(cal: cal, anio: anio, mes: m, capa: capa) }
                    .buttonStyle(.tocable)
            }
        }
    }

    private func leyenda(_ cal: Calendario) -> some View {
        let items: [(String, Color)] = {
            switch capa {
            case .incidentes: return [("Corte", Casa.EfectosPlano.rojo), ("Baja de tensión", .hogar("orange")), ("Fuga", .hogar("blue")), ("Sismo", .hogar("purple"))]
            case .uso: return [("Con gente", .hogar("green")), ("≈ estimado", Color.hogar("green").opacity(0.4)), ("Vacía", Color.secondary.opacity(0.25))]
            case .humedad: return [("< 45 %", EscalaCapa.hum(40)), ("45–60 %", EscalaCapa.hum(52)), ("> 65 %", EscalaCapa.hum(70))]
            case .energia: return [("Menos", Color.hogar("amber").opacity(0.25)), ("Más", Color.hogar("amber"))]
            case .lluvia: return [("Llovizna", Color.hogar("blue").opacity(0.3)), ("Lluvia fuerte", .hogar("blue"))]
            case .auto: return [("Carga chica", Idioma.auto.opacity(0.3)), ("Carga grande", Idioma.auto)]
            }
        }()
        return HStack(spacing: 12) {
            ForEach(items, id: \.0) { n, c in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10)
                    Text(n).font(.caption2).foregroundStyle(.secondary)
                }
            }
            if capa != .incidentes {
                HStack(spacing: 4) {
                    Circle().fill(Casa.EfectosPlano.rojo).frame(width: 5, height: 5)
                    Text("incidente").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// los días con incidentes, del más reciente al más antiguo
    private func incidentes(_ cal: Calendario) -> some View {
        let dias = cal.dias.filter { $0.value.incidentes > 0 }.sorted { $0.key > $1.key }
        return Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Incidentes").font(.headline).padding(.bottom, 6)
                if dias.isEmpty {
                    Text(cal.historial_desde.map { "Sin incidentes desde el \(Self.corta($0))." } ?? "Sin incidentes registrados.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(dias.prefix(30), id: \.key) { k, d in
                    Button { diaAbierto = DiaSel(id: k) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: d.principal?.0 ?? "circle").foregroundStyle(d.principal?.1 ?? .secondary).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(DiaCalendarioHoja.titulo(k)).font(.subheadline)
                                Text(DiaCalendarioHoja.resumenIncidentes(d)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.tocable)
                    if k != dias.prefix(30).last?.key { Divider().padding(.leading, 34) }
                }
                if let h = cal.historial_desde {
                    Text("Cortes, alarma, fugas y sismos registrados desde el \(Self.corta(h)).").font(.caption2).foregroundStyle(.tertiary).padding(.top, 6)
                }
            }
        }
    }

    // MARK: color de un día según la capa

    static func color(_ d: Calendario.Dia?, _ capa: CapaCalendario, maxKwh: Double) -> Color {
        guard let d else { return Color.secondary.opacity(0.07) }
        switch capa {
        case .incidentes:
            if let p = d.principal { return p.1 }
            return Color.secondary.opacity(d.uso_h != nil || d.kwh != nil ? 0.16 : 0.07)
        case .uso:
            if let h = d.uso_h { return h < 0.5 ? Color.secondary.opacity(0.18) : Color.hogar("green").opacity(0.25 + 0.75 * min(1, h / 24)) }
            if let e = d.uso_est { return e ? Color.hogar("green").opacity(0.4) : Color.secondary.opacity(0.18) }
            return Color.secondary.opacity(0.07)
        case .humedad:
            return d.hum.map { EscalaCapa.hum($0).opacity(0.85) } ?? Color.secondary.opacity(0.07)
        case .energia:
            return d.kwh.map { Color.hogar("amber").opacity(0.15 + 0.85 * min(1, $0 / max(1, maxKwh))) } ?? Color.secondary.opacity(0.07)
        case .lluvia:
            return d.lluvia.map { Color.hogar("blue").opacity(0.25 + 0.75 * min(1, $0 / 20)) } ?? Color.secondary.opacity(d.kwh != nil ? 0.14 : 0.07)
        case .auto:
            return d.auto.map { Idioma.auto.opacity(0.25 + 0.75 * min(1, $0 / 40)) } ?? Color.secondary.opacity(d.kwh != nil ? 0.14 : 0.07)
        }
    }

    static func maxKwh(_ cal: Calendario) -> Double {
        let vs = cal.dias.values.compactMap(\.kwh).sorted()
        return vs.isEmpty ? 1 : vs[Int(Double(vs.count - 1) * 0.95)]
    }

    /// días del mes con el lunes como primera columna: (relleno inicial, cantidad de días)
    static func forma(_ anio: Int, _ mes: Int) -> (Int, Int) {
        var c = Calendar(identifier: .gregorian); c.firstWeekday = 2
        let d0 = c.date(from: DateComponents(year: anio, month: mes, day: 1))!
        let n = c.range(of: .day, in: .month, for: d0)!.count
        let wd = c.component(.weekday, from: d0)   // 1 = domingo
        return ((wd + 5) % 7, n)
    }

    static func clave(_ anio: Int, _ mes: Int, _ dia: Int) -> String { String(format: "%04d-%02d-%02d", anio, mes, dia) }
}

/// Un mes chico: 7 columnas de cuadritos
struct MesMini: View {
    let cal: Calendario
    let anio: Int, mes: Int
    let capa: CapaCalendario

    var body: some View {
        let (rel, n) = CalendarioVista.forma(anio, mes)
        let mk = CalendarioVista.maxKwh(cal)
        let hoy = CalendarioVista.fmt.string(from: Date())
        VStack(alignment: .leading, spacing: 4) {
            Text(Calendar.current.shortMonthSymbols[mes - 1].replacingOccurrences(of: ".", with: "").capitalized)
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1.5), count: 7), spacing: 1.5) {
                ForEach(0..<(rel + n), id: \.self) { i in
                    if i < rel {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                    } else {
                        let k = CalendarioVista.clave(anio, mes, i - rel + 1)
                        let d = cal.dias[k]
                        RoundedRectangle(cornerRadius: 2)
                            .fill(CalendarioVista.color(d, capa, maxKwh: mk))
                            .aspectRatio(1, contentMode: .fit)
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(k == hoy ? Color.primary : .clear, lineWidth: 1))
                            .overlay(alignment: .topTrailing) {
                                if capa != .incidentes, (d?.incidentes ?? 0) > 0 {
                                    Circle().fill(Casa.EfectosPlano.rojo).frame(width: 3.5, height: 3.5)
                                }
                            }
                    }
                }
            }
        }
    }
}

/// Un mes grande: número del día, su color y los íconos de lo que pasó
struct MesCalendario: View {
    let cal: Calendario
    let anio: Int, mes: Int
    let capa: CapaCalendario
    let abrir: (String) -> Void

    var body: some View {
        let (rel, n) = CalendarioVista.forma(anio, mes)
        let mk = CalendarioVista.maxKwh(cal)
        var c = Calendar(identifier: .gregorian); c.firstWeekday = 2
        let letras = ["L", "M", "M", "J", "V", "S", "D"]
        return ScrollView {
            VStack(spacing: 10) {
                Text(capa.titulo).font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                    ForEach(Array(letras.enumerated()), id: \.offset) { _, l in
                        Text(l).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    ForEach(0..<(rel + n), id: \.self) { i in
                        if i < rel {
                            Color.clear.frame(height: 58)
                        } else {
                            let dia = i - rel + 1
                            let k = CalendarioVista.clave(anio, mes, dia)
                            let d = cal.dias[k]
                            Button { if d != nil { abrir(k) } } label: {
                                VStack(spacing: 2) {
                                    Text("\(dia)").font(.caption.weight(.semibold)).monospacedDigit()
                                    Spacer(minLength: 0)
                                    HStack(spacing: 1) {
                                        if let p = d?.principal { Image(systemName: p.0).font(.system(size: 9)).foregroundStyle(p.1) }
                                        if let h = d?.uso_h, h >= 1 { Image(systemName: "person.fill").font(.system(size: 8)).foregroundStyle(Color.hogar("green")) }
                                        if let h = d?.deshum_h, h > 0 { Image(systemName: "humidity.fill").font(.system(size: 8)).foregroundStyle(Color.hogar("cyan")) }
                                    }
                                    Text(valor(d)).font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
                                }
                                .padding(4)
                                .frame(maxWidth: .infinity, minHeight: 58)
                                .background(CalendarioVista.color(d, capa, maxKwh: mk).opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.tocable)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("\(c.monthSymbols[mes - 1].capitalized) \(String(anio))")
    }

    private func valor(_ d: Calendario.Dia?) -> String {
        guard let d else { return "" }
        switch capa {
        case .incidentes: return d.incidentes > 0 ? "\(d.incidentes)" : ""
        case .uso: return d.uso_h.map { "\(Fmt.num($0, 0)) h" } ?? (d.uso_est == true ? "≈" : "")
        case .humedad: return d.hum.map { "\(Int($0)) %" } ?? ""
        case .energia: return d.kwh.map { Fmt.num($0, 0) } ?? ""
        case .lluvia: return d.lluvia.map { "\(Fmt.num($0, 1)) mm" } ?? ""
        case .auto: return d.auto.map { Fmt.num($0, 0) } ?? ""
        }
    }
}

/// El detalle de un día, en palabras
struct DiaCalendarioHoja: View {
    let fecha: String
    let d: Calendario.Dia

    static func titulo(_ iso: String) -> String {
        guard let x = CalendarioVista.fmt.date(from: iso) else { return iso }
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "EEEE d 'de' MMMM yyyy"
        let t = f.string(from: x)
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    static func resumenIncidentes(_ d: Calendario.Dia) -> String {
        var xs: [String] = []
        if let c = d.cortes, c > 0 { xs.append((c == 1 ? "1 corte de luz" : "\(c) cortes de luz") + (d.bat_min.map { " · \($0) min en batería" } ?? "")) }
        if let b = d.bajas, b > 0 { xs.append(b == 1 ? "1 baja de tensión" : "\(b) bajas de tensión") }
        if let a = d.alarma, a > 0 { xs.append(a == 1 ? "alarma disparada" : "alarma disparada \(a) veces") }
        if let f = d.fugas, f > 0 { xs.append(f == 1 ? "fuga de agua detectada" : "\(f) detecciones de agua") }
        if let s = d.sismos, s > 0 { xs.append(s == 1 ? "sismo" : "\(s) sismos") }
        return xs.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            List {
                if d.incidentes > 0 {
                    Section("Incidentes") {
                        Label(Self.resumenIncidentes(d), systemImage: d.principal?.0 ?? "exclamationmark.triangle")
                            .foregroundStyle(d.principal?.1 ?? .primary)
                    }
                }
                Section("La casa") {
                    if let h = d.uso_h {
                        LabeledContent("Con gente", value: h < 0.5 ? "vacía" : "\(Fmt.num(h, 1)) h")
                    } else if let e = d.uso_est {
                        LabeledContent("Con gente", value: e ? "≈ sí (por el consumo)" : "≈ vacía (por el consumo)")
                    }
                    if let m = d.modo { LabeledContent("Modo", value: m) }
                    if let k = d.kwh { LabeledContent("Electricidad", value: Fmt.kwh(k)) }
                    if let a = d.auto { LabeledContent("Carga del auto", value: Fmt.kwh(a)) }
                }
                if d.hum != nil || d.deshum_h != nil || d.lluvia != nil {
                    Section("Humedad") {
                        if let h = d.hum { LabeledContent("Promedio", value: "\(Int(h)) %" + (d.hum_max.map { " · máx \(Int($0)) %" } ?? "")) }
                        if let h = d.deshum_h {
                            LabeledContent("Deshumidificador", value: "\(Fmt.num(h, 1)) h" + (d.deshum_ciclos.map { " · \(Int($0)) \(Int($0) == 1 ? "ciclo" : "ciclos")" } ?? ""))
                        }
                        if let l = d.lluvia { LabeledContent("Lluvia", value: "\(Fmt.num(l, 1)) mm") }
                    }
                }
            }
            .navigationTitle(Self.titulo(fecha))
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
