import SwiftUI

// MARK: Respaldo 1.25.0 (2026-12-02, pedido del dueño)
// «No me gusta el layout de los tabs… mantener un layout común de navegación» → propuesta N1 elegida: Energía con las mismas cinco
// pestañas en los dos sitios; arriba del Depto una tarjeta viva del respaldo que abre su pantalla con Flujo · Uso · Equipo.
// «En respaldo estadísticas de uso: tiempo online, tiempos de carga, tiempo activo como backup» → Uso (aprobado tal como la propuesta).
// HA: ha_automations/respaldo_marbella.py (paquete de Uso: history_stats, integration y registro de cortes).

/// Tarjeta del respaldo arriba del Depto: foto, carga, estado y autonomía. En un corte va teñida de ámbar.
struct RespaldoTarjeta: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        if let r = casa.manifiesto?.respaldo {
            let l = casa.lecturaRespaldo(r, previa: .red)
            let c = l.estado.color
            let corte = l.estado != .red
            HStack(spacing: 12) {
                Group {
                    if let i = FotoRespaldo.imagen { Image(uiImage: i).resizable().scaledToFit() }
                    else { Image(systemName: "battery.100percent").font(.title2) }
                }
                .frame(width: 44, height: 54)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Respaldo").font(.subheadline.weight(.semibold))
                        Spacer(minLength: 4)
                        Pildora(texto: l.previa ? "Vista previa" : l.estado == .red ? "Con red" : l.estado == .bateria ? "En batería" : "Generador",
                                color: l.previa ? .secondary : c).fixedSize()
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Fmt.num(l.soc)) %").font(.title3.weight(.semibold)).monospacedDigit()
                        Spacer()
                        Text(corte ? "~\(Fmt.num(l.horas(r, carga: l.salida))) h de batería"
                                   : "\(Fmt.kwh(r.capacidad * l.soc / 100)) · ~\(Fmt.num(l.horas(r, carga: 145))) h si se corta")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                    BarraConTope(soc: l.soc, tope: (r.carga_max.flatMap { casa.e($0)?.estado } == "on") ? 100 : (r.limite.flatMap { casa.e($0)?.numero } ?? 80),
                                 color: corte ? c : EstadoRespaldo.red.color)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(corte ? c.opacity(0.14) : Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(corte ? c.opacity(0.6) : .clear, lineWidth: 1.2))
            .contentShape(Rectangle())
        }
    }
}

enum FotoRespaldo {
    @MainActor static let imagen: UIImage? = Bundle.main.url(forResource: "respaldo-recorte", withExtension: "png")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { UIImage(data: $0) }
}

/// Pantalla Respaldo: Flujo · Uso · Equipo
struct RespaldoPantalla: View {
    @State private var sub: String = {
        let d = ProcessInfo.processInfo.environment["HOGAR_DET"] ?? ""
        return d.hasPrefix("respaldo:") ? String(d.dropFirst(9)) : "flujo"
    }()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SelectorVidrio(opciones: [("flujo", "Flujo"), ("uso", "Uso"), ("equipo", "Equipo")], seleccion: $sub)
                switch sub {
                case "uso": UsoRespaldo()
                case "equipo": RespaldoVista()
                default: FlujoVista()
                }
            }
            .padding(16)
            .animation(.snappy, value: sub)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Respaldo")
        .navigationBarTitleDisplayMode(.large)
    }
}

// MARK: Uso

/// Estadísticas del respaldo en el mes o el año en curso: disponibilidad (en línea) con la barra de días, cortes, carga y salud.
/// Con el Apex sin conectar, datos de ejemplo (vista previa), como el resto del respaldo.
struct UsoRespaldo: View {
    @Environment(Casa.self) private var casa
    @State private var periodo = "month"
    @State private var kwh: [String: Double] = [:]

    struct Corte: Identifiable { let ini: Date; let min: Double; let socMin: Double; let gen: Bool; let kwh: Double; var id: Date { ini } }

    var body: some View {
        if let r = casa.manifiesto?.respaldo {
            let u = r.uso ?? [:]
            let previa = casa.e(r.soc)?.numero == nil
            let d = previa ? Datos.ejemplo(periodo) : datos(r, u)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    if previa { Pildora(texto: "Ejemplo", color: .secondary).fixedSize() }
                    Spacer()
                    SelectorVidrio(opciones: [("month", "Mes"), ("year", "Año")], seleccion: $periodo, compacto: true).frame(width: 150)
                }
                Tarjeta(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Disponibilidad").font(.subheadline.weight(.semibold))
                            Spacer()
                            Pildora(texto: "\(Fmt.num(d.enLinea, 1)) % en línea", color: d.enLinea >= 99 ? EstadoRespaldo.red.color : .orange)
                        }
                        BarraDias(periodo: periodo, cortes: d.cortes, completo: previa)
                        HStack(spacing: 12) {
                            leyenda(EstadoRespaldo.red.color, "con red"); leyenda(FlujoRespaldo.ambar, "en batería")
                            leyenda(EstadoRespaldo.generador.color, "generador"); leyenda(Color.secondary.opacity(0.35), "por venir")
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    MiniCifra(valor: "\(d.cortes.count)", etiqueta: "cortes", color: d.cortes.isEmpty ? .primary : FlujoRespaldo.ambar)
                    MiniCifra(valor: Self.horas(d.horasBateria + d.horasGen), etiqueta: "cubiertas")
                    MiniCifra(valor: Fmt.kwh(d.kwhCortes), etiqueta: "entregados")
                    MiniCifra(valor: d.socMin.map { "\(Fmt.num($0)) %" } ?? "–", etiqueta: "carga mínima")
                    MiniCifra(valor: Self.horas(d.horasGen), etiqueta: "generador", color: d.horasGen > 0 ? EstadoRespaldo.generador.color : .primary)
                    MiniCifra(valor: Fmt.num((d.kwhRed + d.kwhGen) / r.capacidad, 1), etiqueta: "ciclos")
                }
                TituloGrupo(titulo: "Cortes", icono: "mdi:transmission-tower-off", color: FlujoRespaldo.ambar)
                Tarjeta(padding: 14) {
                    if d.cortes.isEmpty {
                        Text(periodo == "month" ? "Sin cortes este mes." : "Sin cortes este año.").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(d.cortes.prefix(12).enumerated()), id: \.element.id) { i, c in
                                if i > 0 { Divider() }
                                filaCorte(c)
                            }
                        }
                    }
                }
                TituloGrupo(titulo: "Carga", icono: "mdi:battery-charging", color: EstadoRespaldo.red.color)
                Tarjeta(padding: 14) {
                    VStack(spacing: 0) {
                        fila("Tiempo cargando", Self.horas(d.horasCarga))
                        Divider(); fila("Desde la red", Fmt.kwh(d.kwhRed))
                        Divider(); fila("Desde el generador", Fmt.kwh(d.kwhGen))
                        if let uc = d.ultimaCarga {
                            Divider(); fila("Última carga (\(Fmt.num(uc.desde)) → \(Fmt.num(uc.hasta)) %)", Self.horas(uc.min / 60))
                        }
                        Divider(); fila("Tiempo en el tope", "\(Fmt.num(d.alTope)) %")
                    }
                }
                TituloGrupo(titulo: "Salud", icono: "mdi:battery-heart-variant", color: EstadoRespaldo.red.color)
                Tarjeta(padding: 14) {
                    VStack(spacing: 0) {
                        fila("Ciclos acumulados", Fmt.num(d.ciclosTotal, 1))
                        if let dm = d.diasMant {
                            Divider(); fila("Última mantención", dm == 0 ? "hoy" : "hace \(Fmt.num(dm)) días")
                            Divider(); fila("Próxima mantención", "en \(Fmt.num(max(0, (r.mant_dias ?? 90) - dm))) días")
                        }
                        Divider(); fila("En línea con Home Assistant", "\(Fmt.num(d.enLinea, 1)) %")
                    }
                }
                Text("Se calcula en Home Assistant con lo que entrega el Apex (carga, entrada, salida y estado). Mes y año en curso.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            .task(id: "\(periodo)|\(casa.fase == .conectada)") {
                let ids = ["kwh_cortes", "kwh_red", "kwh_gen"].compactMap { u[$0] }
                if !previa, !ids.isEmpty { kwh = await casa.cambioPeriodo(ids, periodo: periodo) }
            }
        }
    }

    // MARK: datos

    struct Datos {
        var enLinea, horasBateria, horasGen, horasCarga, alTope, kwhCortes, kwhRed, kwhGen, ciclosTotal: Double
        var socMin: Double?
        var cortes: [Corte]
        var ultimaCarga: (desde: Double, hasta: Double, min: Double)?
        var diasMant: Double?

        static func ejemplo(_ p: String) -> Datos {
            // ejemplo: un mes entero (el anterior, para que la barra tenga todos sus días) con tres cortes
            let cal = Calendar.current, hoy = Date()
            let base = cal.date(byAdding: .month, value: -1, to: hoy) ?? hoy
            let dia = { (d: Int, h: Int, m: Int) -> Date in
                var c = cal.dateComponents([.year, .month], from: base); c.day = d; c.hour = h; c.minute = m
                return cal.date(from: c) ?? hoy
            }
            let cs = [Corte(ini: dia(14, 19, 5), min: 151, socMin: 54, gen: true, kwh: 1.1),
                      Corte(ini: dia(10, 3, 22), min: 78, socMin: 31, gen: false, kwh: 0.6),
                      Corte(ini: dia(5, 16, 40), min: 23, socMin: 76, gen: false, kwh: 0.2)]
            let anio = p == "year"
            return Datos(enLinea: 99.6, horasBateria: anio ? 9.5 : 1.53, horasGen: anio ? 6.1 : 2.67, horasCarga: anio ? 31 : 6.83,
                         alTope: 97, kwhCortes: anio ? 5.4 : 1.9, kwhRed: anio ? 14.2 : 3.4, kwhGen: anio ? 4.8 : 1.2, ciclosTotal: 4.2,
                         socMin: 31, cortes: cs, ultimaCarga: (30, 80, 95), diasMant: 24)
        }
    }

    private func datos(_ r: Manifiesto.Respaldo, _ u: [String: String]) -> Datos {
        let suf = periodo == "month" ? "mes" : "anio"
        let n: (String) -> Double = { k in u[k].flatMap { casa.e($0)?.numero } ?? 0 }
        let inicio = Calendar.current.dateInterval(of: periodo == "month" ? .month : .year, for: Date())?.start ?? Date()
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        let fecha: (Any?) -> Date? = { ($0 as? String).flatMap { iso.date(from: $0) ?? iso2.date(from: $0) } }
        let lista = (u["cortes"].flatMap { casa.e($0)?.attrs["lista"] } as? [[String: Any]]) ?? []
        let cortes = lista.compactMap { x -> Corte? in
            guard let ini = fecha(x["ini"]), ini >= inicio else { return nil }
            return Corte(ini: ini, min: MotorJS.numero(x["min"]) ?? 0, socMin: MotorJS.numero(x["soc_min"]) ?? 0,
                         gen: (x["gen"] as? Bool) ?? false, kwh: MotorJS.numero(x["kwh"]) ?? 0)
        }
        let uc = u["ultima_carga"].flatMap { casa.e($0) }
        let ultima: (Double, Double, Double)? = uc.flatMap { e in
            guard let m = e.numero, let a = e.num("desde"), let b = e.num("hasta") else { return nil }
            return (a, b, m)
        }
        let mant = r.ultimo_ciclo.flatMap { casa.e($0)?.estado }.flatMap { s -> Date? in
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; return f.date(from: s)
        }
        let totalCargado = n("kwh_red") + n("kwh_gen")
        return Datos(enLinea: n("linea_\(suf)"), horasBateria: n("bateria_\(suf)"), horasGen: n("gen_\(suf)"), horasCarga: n("carga_\(suf)"),
                     alTope: n("tope_\(suf)"), kwhCortes: u["kwh_cortes"].flatMap { kwh[$0] } ?? cortes.reduce(0) { $0 + $1.kwh },
                     kwhRed: u["kwh_red"].flatMap { kwh[$0] } ?? 0, kwhGen: u["kwh_gen"].flatMap { kwh[$0] } ?? 0,
                     ciclosTotal: totalCargado / r.capacidad, socMin: cortes.map(\.socMin).min(), cortes: cortes,
                     ultimaCarga: ultima, diasMant: mant.map { floor(Date().timeIntervalSince($0) / 86400) })
    }

    // MARK: piezas

    static func horas(_ h: Double) -> String {
        let m = Int((h * 60).rounded())
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)"
    }

    private func fila(_ t: String, _ v: String) -> some View {
        HStack {
            Text(t).font(.subheadline)
            Spacer()
            Text(v).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .padding(.vertical, 9)
    }

    private func filaCorte(_ c: Corte) -> some View {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "EEE d · HH:mm"
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(f.string(from: c.ini).capitalized).font(.subheadline)
                Spacer()
                Text(Self.horas(c.min / 60)).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            HStack {
                Text((c.gen ? "batería y generador" : "solo batería") + " · mínimo \(Fmt.num(c.socMin)) %")
                Spacer()
                Text(Fmt.kwh(c.kwh)).monospacedDigit()
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 9)
    }

    private func leyenda(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 8, height: 8); Text(t) }
    }

    /// Barra de tiempo: en el mes, una columna por día (24 h de arriba abajo) con los cortes pintados; en el año, una por mes con
    /// la fracción de tiempo en corte. Lo que todavía no pasa, en gris.
    struct BarraDias: View {
        let periodo: String
        let cortes: [Corte]
        /// vista previa: el mes/año del ejemplo, entero (sin «por venir»)
        var completo = false
        var body: some View {
            let cal = Calendar.current
            let hoy = completo ? (cortes.first?.ini ?? Date()) : Date()
            let mes = periodo == "month"
            let n = mes ? (cal.range(of: .day, in: .month, for: hoy)?.count ?? 30) : 12
            let actual = completo ? n : (mes ? cal.component(.day, from: hoy) : cal.component(.month, from: hoy))
            VStack(spacing: 4) {
                Canvas { ctx, size in
                    let w = size.width / CGFloat(n), h = size.height
                    let verde = EstadoRespaldo.red.color, ambar = FlujoRespaldo.ambar, gen = EstadoRespaldo.generador.color
                    for i in 1...n {
                        let x = CGFloat(i - 1) * w + 1, rect = CGRect(x: x, y: 0, width: max(1, w - 2), height: h)
                        if i > actual { ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(.secondary.opacity(0.25))); continue }
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(verde.opacity(0.85)))
                        for c in cortes {
                            let fin = c.ini.addingTimeInterval(c.min * 60)
                            if mes {
                                guard cal.component(.day, from: c.ini) == i else { continue }
                                let h0 = Double(cal.component(.hour, from: c.ini)) + Double(cal.component(.minute, from: c.ini)) / 60
                                let dur = min(24 - h0, c.min / 60)
                                let r = CGRect(x: x, y: h * CGFloat(h0 / 24), width: max(1, w - 2), height: max(2.5, h * CGFloat(dur / 24)))
                                ctx.fill(Path(r), with: .color(c.gen ? gen : ambar))
                            } else {
                                guard cal.component(.month, from: c.ini) == i else { continue }
                                let dias = Double(cal.range(of: .day, in: .month, for: c.ini)?.count ?? 30)
                                let frac = max(0.06, fin.timeIntervalSince(c.ini) / (dias * 86400))
                                ctx.fill(Path(CGRect(x: x, y: 0, width: max(1, w - 2), height: h * CGFloat(min(1, frac)))),
                                         with: .color(c.gen ? gen : ambar))
                            }
                        }
                    }
                }
                .frame(height: 44)
                HStack {
                    ForEach(mes ? [1, 8, 15, 22, 29] : [1, 4, 7, 10], id: \.self) { d in
                        Text(mes ? "\(d)" : (cal.shortMonthSymbols[d - 1])).font(.caption2).foregroundStyle(.secondary)
                        if d != (mes ? 29 : 10) { Spacer() }
                    }
                }
            }
        }
    }
}
