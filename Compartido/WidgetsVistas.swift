import Charts
import SwiftUI
import WidgetKit

/// Vistas de los widgets Energía, Humedad y Auto. Viven en `Compartido` (1.12.0) para que la app también las dibuje: la
/// galería de depuración (`HOGAR_WIDGETS=1`, `WidgetsGaleria`) saca capturas en el simulador sin poner widgets en la
/// pantalla de inicio. Rediseño del 2026-11-26 (propuestas aprobadas por el dueño): Energía = curva con área y el Always On
/// como franja gris al pie (sin texto); Humedad = pistas con la escala completa y la marca del techo; Auto = ficha teñida.

// MARK: - común

struct EntradaDe<T>: TimelineEntry {
    let date: Date
    let dato: T?
    let vieja: Bool
}

/// Paleta de los widgets: la misma de la app (`Color.hogar`), copiada porque la extensión no ve el target de la app.
enum TonoWidget {
    static let ambar = Color(red: 1, green: 0.70, blue: 0)
    static let naranjo = Color(red: 1, green: 0.62, blue: 0.04)
    static let verde = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let lima = Color(red: 0.65, green: 0.84, blue: 0.23)
    static let rojo = Color(red: 1, green: 0.27, blue: 0.23)
    static let celeste = Color(red: 0.39, green: 0.82, blue: 1)
    static let base = Color(red: 0.56, green: 0.59, blue: 0.65)

    /// Ícono del rubro que más consume (widget Energía; 2026-11-27, el dueño: el A/C salía con un enchufe)
    static func iconoRubro(_ nombre: String) -> String {
        let n = nombre.lowercased()
        if n.hasPrefix("luc") || n.contains("ilumin") { return "lightbulb.fill" }
        if n.contains("aire") || n.contains("a/c") || n.contains("clima") { return "air.conditioner.horizontal.fill" }
        if n.contains("calef") { return "flame.fill" }
        if n.contains("cocina") || n.contains("horno") { return "frying.pan.fill" }
        if n.contains("refri") || n.contains("frío") || n.contains("frio") { return "refrigerator.fill" }
        if n.contains("lava") || n.contains("seca") { return "washer.fill" }
        if n.contains("deshum") { return "humidity.fill" }
        if n.contains("auto") || n.contains("wallbox") { return "bolt.car.fill" }
        if n.contains("homelab") || n.contains("red") || n.contains("infra") { return "server.rack" }
        if n.contains("tv") || n.contains("entreten") { return "tv.fill" }
        return "powerplug.fill"
    }

    /// «#RRGGBB» o un nombre de color de Hogar (amber, blue…)
    static func de(_ nombre: String?) -> Color {
        guard let n = nombre?.trimmingCharacters(in: .whitespaces), !n.isEmpty else { return ambar }
        if n.hasPrefix("#"), n.count == 7, let v = UInt32(n.dropFirst(), radix: 16) {
            return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
        }
        switch n {
        case "green": return verde
        case "red": return rojo
        case "orange": return naranjo
        case "blue": return Color(red: 0.04, green: 0.52, blue: 1)
        case "purple": return Color(red: 0.75, green: 0.35, blue: 0.95)
        case "teal", "cyan": return Color(red: 0.19, green: 0.69, blue: 0.78)
        case "pink": return Color(red: 1, green: 0.22, blue: 0.37)
        case "grey", "gray": return .gray
        default: return ambar
        }
    }
}

/// Fondo Liquid Glass: material translúcido con el tinte del widget arriba a la izquierda y bisel con gradiente
struct FondoWidgetLiquidGlass: View {
    @Environment(\.colorScheme) private var colorScheme
    var tinte: Color = .accentColor

    var body: some View {
        ZStack {
            if colorScheme == .dark {
                Color(uiColor: .systemBackground)
                Circle().fill(tinte.opacity(0.18)).frame(width: 140, height: 140).blur(radius: 40).offset(x: -45, y: -45)
                Circle().fill(Color.white.opacity(0.04)).frame(width: 160, height: 160).blur(radius: 45).offset(x: 45, y: 45)
            } else {
                Color(uiColor: .systemGroupedBackground)
                Circle().fill(tinte.opacity(0.15)).frame(width: 150, height: 150).blur(radius: 40).offset(x: -40, y: -40)
                Circle().fill(Color.white.opacity(0.55)).frame(width: 160, height: 160).blur(radius: 35).offset(x: 40, y: 40)
            }
            Rectangle().fill(.ultraThinMaterial)
            Rectangle().stroke(
                LinearGradient(stops: [
                    .init(color: .white.opacity(colorScheme == .dark ? 0.35 : 0.70), location: 0),
                    .init(color: .white.opacity(colorScheme == .dark ? 0.08 : 0.20), location: 0.35),
                    .init(color: .clear, location: 0.65),
                    .init(color: tinte.opacity(colorScheme == .dark ? 0.25 : 0.40), location: 1.0),
                ], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 0.75)
        }
    }
}

/// Encabezado de widget con el lenguaje de la app (`EncabezadoTenido`): ícono en círculo teñido, nombre y la hora
/// (naranja si la lectura es vieja)
struct CabeceraWidget: View {
    let icono: String
    let color: Color
    let titulo: String
    var hora: Date? = nil
    var vieja = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icono).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
                .frame(width: 20, height: 20).background(color.opacity(0.20), in: Circle())
            Text(titulo).font(.caption.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 0)
            if let hora { Text(hora, style: .time).font(.caption2).foregroundStyle(vieja ? .orange : .secondary) }
            else if vieja { Image(systemName: "clock").font(.caption2).foregroundStyle(.orange) }
        }
    }
}

/// Ficha de dato de widget (ronda 2, 2026-11-26: «no me gusta que haya texto suelto, un cuadro le da más sentido»):
/// ícono, cifra y una etiqueta corta, dentro de un recuadro teñido
struct FichaWidget: View {
    let icono: String
    let color: Color
    let cifra: String
    let etiqueta: String
    var fondo: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icono).font(.system(size: 10, weight: .semibold)).foregroundStyle(color).frame(width: 13)
            VStack(alignment: .leading, spacing: 0) {
                Text(cifra).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(etiqueta).font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fondo ?? Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct SinDatos: View {
    let icono: String
    let texto: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icono).font(.title3).foregroundStyle(.secondary)
            Text(texto).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

// MARK: - Energía (todo el ancho, una por casa)

struct VistaEnergia: View {
    let e: EntradaDe<EnergiaSitio>

    var body: some View {
        if let d = e.dato {
            VStack(alignment: .leading, spacing: 6) {
                CabeceraWidget(icono: "bolt.fill", color: TonoWidget.ambar, titulo: d.nombre, vieja: e.vieja)
                HStack(alignment: .center, spacing: 8) {
                    cifra(Formato.potencia(d.w)).frame(width: 92, alignment: .leading)
                    curva(d)
                }
                .frame(maxHeight: .infinity)
                HStack(spacing: 5) {
                    FichaWidget(icono: "sun.max.fill", color: TonoWidget.ambar, cifra: Formato.pesos(d.clp), etiqueta: Formato.kwh(d.kwh))
                    FichaWidget(icono: "calendar", color: .secondary, cifra: Formato.pesos(d.clpMes), etiqueta: Formato.kwh(d.kwhMes))
                    if let q = d.top.first(where: { $0.w >= 30 }) {
                        let c = TonoWidget.de(q.color)
                        FichaWidget(icono: TonoWidget.iconoRubro(q.nombre), color: c,
                                    cifra: Formato.potencia(q.w), etiqueta: q.nombre.lowercased(), fondo: c.opacity(0.16))
                    } else {
                        FichaWidget(icono: "dollarsign.circle.fill", color: .secondary, cifra: Formato.pesos(d.precio), etiqueta: "por kWh")
                    }
                }
            }
        } else {
            SinDatos(icono: "bolt.fill", texto: "Abre Hogar para iniciar sesión")
        }
    }

    /// «963 W»: la cifra grande y la unidad chica
    private func cifra(_ t: String) -> some View {
        let partes = t.split(separator: " ", maxSplits: 1).map(String.init)
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(partes.first ?? t).font(.system(size: 28, weight: .semibold, design: .rounded))
            if partes.count > 1 { Text(partes[1]).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.secondary) }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }

    /// Curva de 24 h por hora (kW medio) con el lenguaje del gráfico de Clima: línea ámbar gruesa, área degradada, grilla
    /// tenue. El Always On (mínimo nocturno real) es la franja gris al pie con su borde punteado, sin texto; el pico va en
    /// una cápsula sobre su punto y «ahora» es el punto del final (ronda 2: sin horas ni leyendas sueltas).
    @ViewBuilder private func curva(_ d: EnergiaSitio) -> some View {
        let horas = Self.porHora(d.curva)
        let pico = horas.indices.max { horas[$0] < horas[$1] }
        let tope = max(0.1, (horas.max() ?? 0) * 1.25)   // aire arriba para la cápsula del pico
        let base = (d.base ?? 0) / 1000
        Chart {
            ForEach(Array(horas.enumerated()), id: \.offset) { i, kw in
                AreaMark(x: .value("Hora", i), y: .value("kW", kw))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [TonoWidget.ambar.opacity(0.55), TonoWidget.ambar.opacity(0.04)],
                                                    startPoint: .top, endPoint: .bottom))
            }
            if base > 0, horas.count > 1 {
                RectangleMark(xStart: .value("Desde", 0), xEnd: .value("Hasta", horas.count - 1),
                              yStart: .value("Cero", 0), yEnd: .value("Base", min(base, tope)))
                    .foregroundStyle(TonoWidget.base.opacity(0.45))
                RuleMark(y: .value("Base", min(base, tope)))
                    .foregroundStyle(Color.primary.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [2, 2]))
            }
            ForEach(Array(horas.enumerated()), id: \.offset) { i, kw in
                LineMark(x: .value("Hora", i), y: .value("kW", kw))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(TonoWidget.ambar)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let p = pico, horas[p] > 0 {
                PointMark(x: .value("Hora", p), y: .value("kW", horas[p]))
                    .foregroundStyle(TonoWidget.naranjo).symbolSize(22)
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(kwTexto(horas[p])) kW").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.black.opacity(0.85))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(TonoWidget.naranjo, in: Capsule())
                    }
            }
            if let ultimo = horas.last, horas.count > 1 {
                PointMark(x: .value("Hora", horas.count - 1), y: .value("kW", ultimo))
                    .foregroundStyle(TonoWidget.ambar).symbolSize(30)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.primary.opacity(0.08))
            }
        }
        .chartXScale(domain: 0...max(1, horas.count - 1))
        .chartYScale(domain: 0...tope)
        .frame(maxWidth: .infinity)
    }

    /// kW medio por hora: pares de medias horas desde la más nueva hacia atrás.
    static func porHora(_ medias: [Double]) -> [Double] {
        var r: [Double] = []
        var i = medias.count
        while i >= 2 { r.insert((medias[i - 1] + medias[i - 2]) / 2, at: 0); i -= 2 }
        return r
    }

    /// La muestra más nueva del sensor es la del último :00 o :30 (time_pattern /30).
    static func ultimaMediaHora(_ t: Date) -> Date {
        let s = t.timeIntervalSince1970
        return Date(timeIntervalSince1970: s - s.truncatingRemainder(dividingBy: 1800))
    }

    static func hora(_ fin: Date, menos h: Int) -> String {
        fin.addingTimeInterval(-Double(h) * 3600).formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
    }

    private func kwTexto(_ kw: Double) -> String {
        (kw < 10 ? String(format: "%.1f", kw) : String(format: "%.0f", kw)).replacingOccurrences(of: ".", with: ",")
    }
}

extension EnergiaSitio {
    /// curva de ejemplo con la forma de un día real de Terralta (25→26-nov): noche baja, pico de la mañana, tarde media
    private static let horasEjemplo: [Double] = [0.78, 0.86, 0.83, 0.46, 0.26, 0.31, 0.30, 0.31, 0.33, 0.33, 0.31, 0.52,
                                                 0.47, 1.90, 0.92, 0.86, 0.70, 0.96, 1.02, 0.76, 1.06, 0.82, 0.64, 0.76]
    static let ejemplo = EnergiaSitio(id: "terralta", nombre: "Terralta", w: 898, kwh: 18.0, clp: 4546, kwhMes: 724.8,
                                      clpMes: 165_842, precio: 235, curva: horasEjemplo.flatMap { [$0, $0] },
                                      top: [EquipoW(nombre: "Luces", w: 247, color: "#FFB300"),
                                            EquipoW(nombre: "Dispositivos", w: 155, color: "#FF6482")], base: 123)
    static let ejemploMarbella = EnergiaSitio(
        id: "marbella", nombre: "Marbella", w: 177, kwh: 4.4, clp: 815, kwhMes: 167.4, clpMes: 30_985, precio: 185,
        curva: [0.18, 0.19, 0.18, 0.12, 0.17, 0.18, 0.18, 0.18, 0.17, 0.18, 0.18, 0.18, 0.17, 0.18, 0.17, 0.17, 0.18, 0.52,
                0.18, 0.17, 0.18, 0.17, 0.18, 0.18].flatMap { [$0, $0] }, top: [], base: 64)
}

// MARK: - Humedad (Marbella por defecto, con el deshumidificador)

struct VistaHumedad: View {
    let e: EntradaDe<HumedadSitio>
    /// la galería de la app fija la familia (fuera de un widget el entorno dice siempre systemSmall)
    var familiaForzada: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var familiaWidget
    private var familia: WidgetFamily { familiaForzada ?? familiaWidget }

    var body: some View {
        // la cifra grande = la humedad que controla el equipo (su pieza), si el sitio tiene deshumidificador (1.0.7)
        if let d = e.dato, let max = d.control.map({ PiezaValor(nombre: d.piezaControl ?? "Control", valor: $0) }) ?? d.piezas.first {
            switch familia {
            case .accessoryCircular:
                Gauge(value: min(100, max.valor), in: 0...100) {
                    Image(systemName: "drop.fill")
                } currentValueLabel: { Text("\(Int(max.valor.rounded()))") }
                .gaugeStyle(.accessoryCircular)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label(max.nombre, systemImage: "drop.fill").font(.caption).lineLimit(1)
                    Text(pct(max.valor)).font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    if let st = Self.estadoVisible(d) { Label(st.1, systemImage: st.0).font(.caption2).lineLimit(1) }
                }
            case .systemMedium:
                HStack(alignment: .top, spacing: 10) {
                    resumen(d, max).frame(width: 108, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(d.piezas.prefix(6), id: \.self) { p in
                            HStack(spacing: 6) {
                                Text(p.nombre).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                                    .frame(width: 50, alignment: .leading)
                                PistaHumedad(valor: p.valor, techo: d.techo, escala: escala)
                                Text("\(Int(p.valor.rounded()))").font(.caption2.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(escala.color(p.valor)).lineLimit(1).minimumScaleFactor(0.75)
                                    .frame(width: 22, alignment: .trailing)
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            default:
                resumen(d, max)
            }
        } else {
            SinDatos(icono: "drop.fill", texto: "Sin sensores de humedad")
        }
    }

    private var escala: EscalaHumedad { EscalaHumedad(techo: e.dato?.techo ?? 65) }

    /// Ronda 2: la cifra con su pieza dentro de una ficha teñida por la escala, y el deshumidificador en su ficha (gasto
    /// del mes; debajo su estado si trabaja o pide algo, o lo que hizo hoy). Sin hora: reloj naranjo si es vieja.
    private func resumen(_ d: HumedadSitio, _ max: PiezaValor) -> some View {
        let c = escala.color(max.valor)
        return VStack(alignment: .leading, spacing: 5) {
            CabeceraWidget(icono: "drop.fill", color: TonoWidget.celeste, titulo: d.nombre, vieja: e.vieja)
            HStack(alignment: .center, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(Int(max.valor.rounded()))").font(.system(size: 26, weight: .semibold, design: .rounded))
                    Text("%").font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                .monospacedDigit().foregroundStyle(c)
                Text(max.nombre).font(.system(size: 9)).foregroundStyle(.primary.opacity(0.8)).lineLimit(2).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(c.opacity(0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            Spacer(minLength: 0)
            if d.deshum != nil {
                let st = Self.estadoVisible(d)
                FichaWidget(icono: st?.0 ?? "dehumidifier", color: st?.2 ?? .secondary,
                            cifra: d.clpMes.map { Formato.pesos($0) } ?? "—",
                            etiqueta: st?.1 ?? Self.hoy(d) ?? "este mes",
                            fondo: st.map { $0.2.opacity(0.16) })
            }
        }
    }

    /// «2 ciclos · 0,8 L» (lo que el deshumidificador hizo hoy)
    static func hoy(_ d: HumedadSitio) -> String? {
        guard let c = d.ciclos else { return nil }
        let n = Int(c.rounded())
        var t = "\(n) \(n == 1 ? "ciclo" : "ciclos")"
        if let l = d.litros, l > 0 { t += " · " + String(format: "%.1f L", l).replacingOccurrences(of: ".", with: ",") }
        return t
    }

    /// Estados que se muestran: los que dicen que el equipo trabaja o necesita algo. En espera, de noche, apagado o
    /// deshabilitado no se muestran (el techo ya está en la marca blanca de cada pista).
    static func estadoVisible(_ d: HumedadSitio) -> (String, String, Color)? {
        guard d.deshum != nil else { return nil }
        switch d.clave {
        case "secando": return ("dehumidifier.fill", "Secando", TonoWidget.verde)
        case "partiendo": return ("dehumidifier", "Partiendo", TonoWidget.verde)
        case "pausa": return ("window.vertical.open", "Pausa · ventana", .teal)
        case "deposito": return ("cup.and.saucer.fill", (d.motivo ?? "").hasPrefix("Depósito") ? "Vaciar depósito" : "Revisar desagüe", TonoWidget.ambar)
        case "bloqueo": return ("drop.triangle.fill", "Fuga · rearmar", TonoWidget.rojo)
        case nil: return d.deshumidificando ? ("dehumidifier.fill", "Secando", TonoWidget.verde) : nil
        default: return nil
        }
    }

    private func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) %" } ?? "—" }
}

/// Escala de color de la humedad: verde lejos del techo → lima → ámbar en el techo del programa → rojo desde 75 %
struct EscalaHumedad {
    let techo: Double
    static let desde = 40.0, hasta = 80.0

    private var paradas: [(Double, Color)] {
        let t = min(techo, 72)
        return [(t - 18, TonoWidget.verde), (t - 8, TonoWidget.lima), (t, TonoWidget.ambar), (75, TonoWidget.rojo)]
    }

    func color(_ v: Double) -> Color {
        let p = paradas
        if v <= p[0].0 { return p[0].1 }
        for i in 0..<(p.count - 1) where v <= p[i + 1].0 {
            let f = (v - p[i].0) / (p[i + 1].0 - p[i].0)
            return mezcla(p[i].1, p[i + 1].1, f)
        }
        return p[p.count - 1].1
    }

    func fraccion(_ v: Double) -> Double { min(1, max(0, (v - Self.desde) / (Self.hasta - Self.desde))) }

    /// la escala completa de 40 a 80 %, para pintar la pista
    var gradiente: LinearGradient {
        let puntos = [Self.desde] + paradas.map(\.0) + [Self.hasta]
        return LinearGradient(stops: puntos.map { .init(color: color($0), location: fraccion($0)) }, startPoint: .leading, endPoint: .trailing)
    }

    private func mezcla(_ a: Color, _ b: Color, _ f: Double) -> Color {
        let x = UIColor(a).rgba, y = UIColor(b).rgba
        return Color(red: x.0 + (y.0 - x.0) * f, green: x.1 + (y.1 - x.1) * f, blue: x.2 + (y.2 - x.2) * f)
    }
}

private extension UIColor {
    var rgba: (Double, Double, Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b))
    }
}

/// Pista de humedad como la barra de rango de Clima: la escala completa en tenue, iluminada hasta el valor, y la marca
/// blanca del techo del deshumidificador
struct PistaHumedad: View {
    let valor: Double
    let techo: Double?
    let escala: EscalaHumedad

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(escala.gradiente).opacity(0.22)
                Capsule().fill(escala.gradiente).frame(width: w)
                    .mask(alignment: .leading) { Capsule().frame(width: max(7, w * escala.fraccion(valor))) }
                if let t = techo {
                    RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.8))
                        .frame(width: 1.5, height: 11).offset(x: w * escala.fraccion(t) - 0.75)
                }
            }
            .frame(height: 7).frame(maxHeight: .infinity)
        }
        .frame(height: 11)
    }
}

extension HumedadSitio {
    static let ejemplo = HumedadSitio(id: "marbella", nombre: "Marbella", promedio: 64,
                                      piezas: [PiezaValor(nombre: "Antonia", valor: 67), PiezaValor(nombre: "Visitas", valor: 66),
                                               PiezaValor(nombre: "Master", valor: 63), PiezaValor(nombre: "Cocina", valor: 63),
                                               PiezaValor(nombre: "Living", valor: 62), PiezaValor(nombre: "Hall", valor: 60)],
                                      deshum: "on", meta: 62, deshumW: 4, clpMes: 2_446,
                                      motivo: "Parte en 68 %", clave: "espera", control: 67, piezaControl: "Antonia", techo: 68,
                                      ciclos: 1, litros: 0.3)
    static let ejemploSecando = HumedadSitio(id: "marbella", nombre: "Marbella", promedio: 68,
                                             piezas: [PiezaValor(nombre: "Antonia", valor: 71), PiezaValor(nombre: "Visitas", valor: 69),
                                                      PiezaValor(nombre: "Master", valor: 67), PiezaValor(nombre: "Cocina", valor: 66),
                                                      PiezaValor(nombre: "Living", valor: 64), PiezaValor(nombre: "Hall", valor: 58)],
                                             deshum: "on", meta: 62, deshumW: 540, clpMes: 4_350,
                                             motivo: "Secando", clave: "secando", control: 71, piezaControl: "Antonia", techo: 68,
                                             ciclos: 3, litros: 2.4)
}

// MARK: - Auto (Audi Q6 y Ford Edge ST)

/// Barra del nivel con la marca del umbral de la alerta (como `BarraNivelAuto` de la app)
struct BarraNivelWidget: View {
    let fraccion: Double
    let color: Color
    var umbral: Double? = nil

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(8, w * min(max(fraccion, 0), 1)))
                if let u = umbral {
                    RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.8)).frame(width: 1.5, height: 14).offset(x: w * u - 0.75)
                }
            }
            .frame(height: 8).frame(maxHeight: .infinity)
        }
        .frame(height: 14)
    }
}

struct VistaAuto: View {
    let e: EntradaDe<AutoEstado>
    var edge = false
    var familiaForzada: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var familiaWidget
    private var familia: WidgetFamily { familiaForzada ?? familiaWidget }

    private var nombreLargo: String { edge ? "Edge ST" : "Audi Q6" }
    /// umbral de la alerta de nivel (manifiesto `auto.alerta.bajo`: Q6 40 %, Edge 20 %)
    private var umbral: Double { edge ? 20 : 40 }

    var body: some View {
        if let d = e.dato {
            let carga = d.carga ?? 0
            switch familia {
            case .accessoryCircular:
                Gauge(value: min(100, carga), in: 0...100) {
                    if edge { Image(systemName: "fuelpump.fill") }
                    else if d.cargando { Image(systemName: "bolt.fill") } else { AnillosAudi().frame(width: 20, height: 7) }
                } currentValueLabel: { Text("\(Int(carga.rounded()))") }
                .gaugeStyle(.accessoryCircular)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label { Text(nombreLargo) } icon: {
                        if edge { Image(systemName: "fuelpump.fill") } else { LogoAudi(tam: 11) }
                    }
                    .font(.caption)
                    Text("\(Int(carga.rounded())) % · \(Self.km(d.autonomia))")
                        .font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    Text(estado(d).cifra + " · " + estado(d).etiqueta).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            default:
                let c = color(carga)
                let st = estado(d)
                VStack(alignment: .leading, spacing: 0) {
                    CabeceraWidget(icono: icono(d), color: c, titulo: nombreLargo, vieja: e.vieja)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(Int(carga.rounded()))").font(.system(size: 36, weight: .semibold, design: .rounded))
                        Text("%").font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                    }
                    .monospacedDigit().padding(.top, 4)
                    BarraNivelWidget(fraccion: carga / 100, color: c, umbral: umbral / 100)
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        ficha(d.autonomia.map { "\(Int($0.rounded()))" } ?? "—", "km", .primary, Color.primary.opacity(0.08))
                        ficha(st.cifra, st.etiqueta, st.color, st.color == .primary ? Color.primary.opacity(0.08) : st.color.opacity(0.16))
                    }
                }
            }
        } else {
            SinDatos(icono: edge ? "fuelpump.fill" : "bolt.car.fill", texto: "Sin datos del auto")
        }
    }

    private func ficha(_ cifra: String, _ etiqueta: String, _ color: Color, _ fondo: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(cifra).font(.system(size: 12, weight: .semibold)).foregroundStyle(color).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(etiqueta).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fondo, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    /// verde (batería) o naranjo (bencina); rojo bajo el umbral de la alerta
    private func color(_ carga: Double) -> Color {
        carga < umbral ? TonoWidget.rojo : edge ? TonoWidget.naranjo : TonoWidget.verde
    }

    /// el ícono dice lo que se mide (bencina o batería) o que está cargando
    private func icono(_ d: AutoEstado) -> String {
        if edge { return "fuelpump.fill" }
        if d.cargando { return "bolt.fill" }
        let c = d.carga ?? 0
        return c >= 88 ? "battery.100percent" : c >= 63 ? "battery.75percent" : c >= 38 ? "battery.50percent" : "battery.25percent"
    }

    static func km(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) km" } ?? "— km" }

    /// la ficha del estado: cargando (W), en marcha, o cuánto lleva estacionado
    private func estado(_ d: AutoEstado) -> (cifra: String, etiqueta: String, color: Color) {
        if d.cargando { return (Formato.potencia(d.wallboxW), "cargando", TonoWidget.verde) }
        if d.enMarcha { return ("En ruta", "en marcha", TonoWidget.celeste) }
        guard let l = d.lectura else { return ("—", "detenido", .primary) }
        let min = max(0, Int(Date.now.timeIntervalSince(l) / 60))
        return (min < 60 ? "\(min) min" : min < 48 * 60 ? "\(min / 60) h" : "\(min / 1440) d", "detenido", .primary)
    }
}

extension AutoEstado {
    static let ejemplo = AutoEstado(carga: 69, autonomia: 243, enMarcha: false, wallboxW: 0,
                                    lectura: .now.addingTimeInterval(-22 * 3600), consumo: 19.8)
    static let ejemploCargando = AutoEstado(carga: 54, autonomia: 190, enMarcha: false, wallboxW: 7_200,
                                            lectura: .now.addingTimeInterval(-600), consumo: 19.8)
    static let ejemploEdge = AutoEstado(carga: 30, autonomia: 155, enMarcha: true, wallboxW: nil,
                                        lectura: .now, consumo: 8.4)
    static let ejemploEdgeBajo = AutoEstado(carga: 14, autonomia: 72, enMarcha: false, wallboxW: nil,
                                            lectura: .now.addingTimeInterval(-5 * 3600), consumo: 8.4)
}

// MARK: - A/C (2026-11-27, app 1.14.0: uno por equipo, en el lugar de los autos; propuesta aprobada por el dueño)

/// Un A/C: ícono teñido por lo que hace + chip Smart/Manual, temperatura de la pieza con la cápsula de hacia dónde va
/// (→ consigna; ⚡ umbral si está apagado en Smart), barra 18–28 °C dibujada (punto = pieza, marca azul = consigna,
/// naranja = umbral, tramo teñido = lo que falta enfriar) y dos fichas: estado y W del compresor (apagado: afuera).
struct VistaAire: View {
    let e: EntradaDe<AireEstado>
    var familiaForzada: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var familiaWidget
    @Environment(\.colorScheme) private var esquema   // en claro el texto de la ficha va en primario (el celeste no se lee)
    private var familia: WidgetFamily { familiaForzada ?? familiaWidget }

    static let azul = Color(red: 0.04, green: 0.52, blue: 1)
    static let menta = Color(red: 0.39, green: 0.90, blue: 0.75)

    var body: some View {
        if let d = e.dato {
            let a = Self.aspecto(d)
            switch familia {
            case .accessoryCircular:
                Gauge(value: min(28, max(18, d.temp ?? 18)), in: 18...28) {
                    Image(systemName: a.icono)
                } currentValueLabel: { Text(d.temp.map { "\(Int($0.rounded()))°" } ?? "—") }
                .gaugeStyle(.accessoryCircular)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label("\(d.nombre) · \(d.smart ? "Smart" : "Manual")", systemImage: a.icono).font(.caption)
                    Text(Self.grados(d.temp) + (a.capsula.map { " · " + $0.texto } ?? ""))
                        .font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    Text(a.estado + " · " + a.detalle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            default:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Image(systemName: a.icono).font(.system(size: 10, weight: .semibold)).foregroundStyle(a.color)
                            .frame(width: 20, height: 20).background(a.color.opacity(0.20), in: Circle())
                        Text(d.nombre).font(.caption.weight(.semibold)).lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                        if e.vieja { Image(systemName: "clock").font(.caption2).foregroundStyle(.orange) }
                        else { Self.chip(d.smart, pausa: d.pausaHasta) }
                    }
                    HStack(alignment: .center, spacing: 2) {
                        (Text(d.temp.map { Self.uno($0) } ?? "—").font(.system(size: 34, weight: .semibold, design: .rounded))
                            + Text("°").font(.system(size: 26, weight: .medium, design: .rounded)).foregroundColor(.secondary))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 2)
                        if let c = a.capsula {
                            HStack(spacing: 2) {
                                if c.rayo { Image(systemName: "bolt.fill").font(.system(size: 8, weight: .bold)) }
                                Text(c.texto).font(.system(size: 11, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(c.color).lineLimit(1).fixedSize()
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(c.color.opacity(0.2), in: Capsule())
                        }
                    }
                    .monospacedDigit().padding(.top, 4)
                    BarraClimaWidget(temp: d.temp, consigna: d.consigna ?? 21, umbral: d.umbral ?? 23, color: a.color,
                                     tramo: a.enfria)
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        Self.ficha(a.estado, a.detalle, a.gris || esquema == .light ? .primary : a.color,
                              a.gris ? Color.primary.opacity(0.08) : a.color.opacity(0.16))
                        segunda(d).frame(width: 57)
                    }
                }
            }
        } else {
            SinDatos(icono: "air.conditioner.horizontal", texto: "Sin datos del A/C")
        }
    }

    /// Smart · Manual · o Smart en pausa por un ajuste a mano (1.16.0: «⏸ 42 min», cuenta sola hasta que vuelve)
    static func chip(_ smart: Bool, pausa: Date? = nil) -> some View {
        let enPausa = smart && (pausa.map { $0 > .now } ?? false)
        return HStack(spacing: 2) {
            Image(systemName: enPausa ? "pause.fill" : smart ? "sparkles" : "hand.raised.fill").font(.system(size: 6.5, weight: .bold))
            if enPausa, let p = pausa {
                Text(timerInterval: Date.now...p, countsDown: true, showsHours: false)
                    .font(.system(size: 8.5, weight: .semibold)).monospacedDigit().frame(maxWidth: 28)
            } else {
                Text(smart ? "Smart" : "Manual").font(.system(size: 8.5, weight: .semibold))
            }
        }
        .foregroundStyle(enPausa ? TonoWidget.ambar : smart ? TonoWidget.celeste : .secondary)
        .lineLimit(1).fixedSize()
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background((enPausa ? TonoWidget.ambar : smart ? TonoWidget.celeste : Color.primary).opacity(smart ? 0.18 : 0.10), in: Capsule())
    }

    /// prendido: W del compresor (su parte de la unidad exterior); apagado: la temperatura de afuera
    @ViewBuilder private func segunda(_ d: AireEstado) -> some View {
        if d.prendido, let w = d.w {
            // 2026-11-27 (el dueño: «no tengo dos compresores»): es la parte de este equipo en la unidad exterior
            Self.ficha(Formato.potencia(w), w > 60 ? "consumo" : "reposo", .primary, Color.primary.opacity(0.08),
                  icono: "bolt.fill", tinteIcono: w > 60 ? TonoWidget.ambar : .secondary)
        } else {
            Self.ficha(Self.grados(d.exterior), "afuera", .primary, Color.primary.opacity(0.08),
                  icono: "sun.max.fill", tinteIcono: TonoWidget.naranjo)
        }
    }

    /// ficha como las del auto: cifra (con ícono chico delante) y etiqueta, en un recuadro teñido
    static func ficha(_ cifra: String, _ etiqueta: String, _ color: Color, _ fondo: Color,
                       icono: String? = nil, tinteIcono: Color = .secondary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                if let icono { Image(systemName: icono).font(.system(size: 8, weight: .bold)).foregroundStyle(tinteIcono) }
                Text(cifra).font(.system(size: 12, weight: .semibold)).foregroundStyle(color).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(etiqueta).font(.system(size: 8.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fondo, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    struct Capsula { let texto: String; let color: Color; var rayo = false }
    struct Aspecto {
        let icono, iconoFicha: String
        let color: Color
        let estado, detalle: String
        var capsula: Capsula? = nil
        var enfria = false
        var gris = false
    }

    static func uno(_ v: Double) -> String { String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }
    static func grados(_ v: Double?) -> String { v.map { uno($0) + "°" } ?? "—" }
    /// consigna/umbral/setpoint: entero si lo es, con un decimal si no (1.16.1: la consigna pasó a 21,5 y se veía «22°»)
    private static func entero(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(v))°" : uno(v) + "°"
    }

    static func aspecto(_ d: AireEstado) -> Aspecto {
        let haciaConsigna = Capsula(texto: "→ " + entero(d.consigna), color: TonoWidget.celeste)
        let equipo = d.sp.map { "equipo a \(entero($0))" } ?? "—"
        let ventilador = d.ventilador.map { "vent. \($0 == "auto" ? "auto" : $0)" } ?? equipo
        let falta = (d.temp ?? 0) > (d.consigna ?? 99)
        switch d.clave {
        case "enfriando":
            let escalonado = d.id == "master" && d.smart
            return Aspecto(icono: d.windFree ? "leaf.fill" : "snowflake", iconoFicha: d.windFree ? "leaf.fill" : "snowflake",
                           color: d.windFree ? menta : TonoWidget.celeste,
                           estado: escalonado ? "Escalonado" : "Enfriando",
                           detalle: d.windFree ? "wind free" : escalonado ? equipo : ventilador,
                           capsula: haciaConsigna, enfria: falta)
        case "espera":
            return Aspecto(icono: d.windFree ? "leaf.fill" : "snowflake", iconoFicha: "pause.circle",
                           color: d.windFree ? menta : TonoWidget.celeste, estado: "En espera",
                           detalle: d.windFree ? "wind free" : falta ? equipo : "en la consigna",
                           capsula: Capsula(texto: entero(d.consigna), color: TonoWidget.celeste), enfria: falta)
        case "calentando":
            return Aspecto(icono: "flame.fill", iconoFicha: "flame.fill", color: TonoWidget.naranjo, estado: "Calentando",
                           detalle: ventilador, capsula: Capsula(texto: "→ " + entero(d.sp), color: TonoWidget.naranjo))
        case "ventilando":
            return Aspecto(icono: "fan.fill", iconoFicha: "fan.fill", color: TonoWidget.verde, estado: "Ventilando",
                           detalle: "sin frío")
        case "secando":
            return Aspecto(icono: "humidity.fill", iconoFicha: "humidity.fill", color: TonoWidget.celeste, estado: "Secando",
                           detalle: "modo seco")
        case "funcionando":
            return Aspecto(icono: "air.conditioner.horizontal.fill", iconoFicha: "air.conditioner.horizontal.fill",
                           color: TonoWidget.celeste, estado: "Funcionando", detalle: equipo)
        case "pausa":
            return Aspecto(icono: "pause.fill", iconoFicha: "window.vertical.open", color: TonoWidget.ambar, estado: "Pausado",
                           detalle: "ventana", capsula: Capsula(texto: "→ " + entero(d.consigna), color: TonoWidget.ambar))
        case "ventana":   // 1.39.0 (dueño: «en el widget no salía ventana abierta»): apagado porque hay una ventana abierta
            return Aspecto(icono: "window.vertical.open", iconoFicha: "window.vertical.open", color: .teal, estado: "Ventana",
                           detalle: "abierta", capsula: Capsula(texto: entero(d.umbral), color: TonoWidget.naranjo, rayo: true))
        case "exterior":
            return Aspecto(icono: "powerplug.fill", iconoFicha: "powerplug.fill", color: TonoWidget.rojo, estado: "Sin ext.",
                           detalle: "terraza")
        case "senal":
            return Aspecto(icono: "wifi.slash", iconoFicha: "wifi.slash", color: TonoWidget.rojo, estado: "Sin señal",
                           detalle: "SmartThings")
        default:   // apagado
            return Aspecto(icono: "power", iconoFicha: "power", color: .secondary, estado: "Apagado",
                           detalle: d.smart ? "prende a \(entero(d.umbral))" : "a mano",
                           capsula: d.smart ? Capsula(texto: entero(d.umbral), color: TonoWidget.naranjo, rayo: true) : nil,
                           gris: true)
        }
    }
}

/// Barra 18–28 °C sin texto: punto = temperatura de la pieza, marca azul = consigna, marca naranja = umbral y, si enfría,
/// el tramo desde la consigna hasta la pieza teñido (lo que falta)
struct BarraClimaWidget: View {
    let temp: Double?
    let consigna, umbral: Double
    let color: Color
    var tramo = false
    private static let rango = 18.0...28.0

    private func x(_ v: Double, _ w: CGFloat) -> CGFloat {
        let f = (min(max(v, Self.rango.lowerBound), Self.rango.upperBound) - Self.rango.lowerBound) / (Self.rango.upperBound - Self.rango.lowerBound)
        return CGFloat(f) * w
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(height: 6)
                if tramo, let t = temp, t > consigna {
                    Capsule().fill(color.opacity(0.55)).frame(width: max(6, x(t, w) - x(consigna, w)), height: 6)
                        .offset(x: x(consigna, w))
                }
                RoundedRectangle(cornerRadius: 1).fill(VistaAire.azul).frame(width: 2.5, height: 13).offset(x: x(consigna, w) - 1.25)
                RoundedRectangle(cornerRadius: 1).fill(TonoWidget.naranjo).frame(width: 2.5, height: 13).offset(x: x(umbral, w) - 1.25)
                if let t = temp {
                    Circle().fill(.white).overlay(Circle().stroke(color, lineWidth: 3)).frame(width: 11, height: 11)
                        .offset(x: x(t, w) - 5.5)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 16).padding(.top, 6)
    }
}

extension AireEstado {
    static let ejemploLiving = AireEstado(id: "living", nombre: "Living", climate: "climate.aire_acondicionado_living",
                                          clave: "enfriando", temp: 23.8, consigna: 21.5, umbral: 22, smart: true, sp: 21.5,
                                          ventilador: "auto", preset: "none", w: 640, exterior: 27.5)
    static let ejemploMaster = AireEstado(id: "master", nombre: "Master", climate: "climate.aire_acondicionado_dormitorio",
                                          clave: "enfriando", temp: 22.4, consigna: 21, umbral: 23, smart: true, sp: 19,
                                          ventilador: "auto", preset: "none", w: 410, exterior: 27.5)
    static let ejemploPausaManual = AireEstado(id: "master", nombre: "Master", climate: "climate.aire_acondicionado_dormitorio",
                                               clave: "enfriando", temp: 22.3, consigna: 21.5, umbral: 22, smart: true, sp: 18,
                                               ventilador: "high", preset: "none", w: 690, exterior: 25.7,
                                               pausaHasta: .now.addingTimeInterval(42 * 60))
    static let ejemploEspera = AireEstado(id: "master", nombre: "Master", climate: "climate.aire_acondicionado_dormitorio",
                                          clave: "espera", temp: 21.2, consigna: 21, umbral: 23, smart: true, sp: 21,
                                          ventilador: "auto", preset: "wind_free", w: 12, exterior: 19.0)
    static let ejemploApagado = AireEstado(id: "living", nombre: "Living", climate: "climate.aire_acondicionado_living",
                                           clave: "apagado", temp: 22.1, consigna: 21, umbral: 23, smart: true, sp: 21,
                                           ventilador: "auto", preset: "none", w: 0, exterior: 24.5)
    static let ejemploPausa = AireEstado(id: "master", nombre: "Master", climate: "climate.aire_acondicionado_dormitorio",
                                         clave: "pausa", temp: 23.9, consigna: 21, umbral: 23, smart: true, sp: 21,
                                         ventilador: "auto", preset: "none", w: 0, exterior: 26)
    static let ejemploManual = AireEstado(id: "living", nombre: "Living", climate: "climate.aire_acondicionado_living",
                                          clave: "ventilando", temp: 23.8, consigna: 21, umbral: 23, smart: false, sp: 16,
                                          ventilador: "turbo", preset: "none", w: 7, exterior: 23.5)
    static let ejemploExterior = AireEstado(id: "master", nombre: "Master", climate: "climate.aire_acondicionado_dormitorio",
                                            clave: "exterior", temp: 24.6, consigna: 21, umbral: 23, smart: true, sp: 21,
                                            ventilador: nil, preset: nil, w: nil, exterior: 28)
}


// MARK: - A/C mediano (1.15.0, pedido del dueño: «una del doble de ancho combinando el status; no tengo dos compresores»)

/// Los dos A/C lado a lado (cada uno con su temperatura, cápsula, barra y estado; tocar cada mitad abre su detalle) y arriba
/// la única unidad exterior: W y si el compresor trabaja, con la temperatura de afuera.
struct VistaAires: View {
    let e: EntradaDe<AiresEstado>
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        if let d = e.dato, !d.equipos.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    let c = d.compresor ? TonoWidget.celeste : Color.secondary
                    Image(systemName: "air.conditioner.horizontal.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(c)
                        .frame(width: 20, height: 20).background(c.opacity(0.20), in: Circle())
                    Text("A/C").font(.caption.weight(.semibold)).lineLimit(1).fixedSize()
                    Spacer(minLength: 4)
                    if e.vieja { Image(systemName: "clock").font(.caption2).foregroundStyle(.orange) }
                    capsula(d.compresor ? "bolt.fill" : "bolt", d.compresor ? TonoWidget.ambar : .secondary,
                            Formato.potencia(d.unidadW), d.compresor ? "compresor" : "en reposo")
                    capsula("sun.max.fill", TonoWidget.naranjo, VistaAire.grados(d.exterior), "afuera")
                }
                HStack(spacing: 10) {
                    ForEach(Array(d.equipos.prefix(2).enumerated()), id: \.offset) { i, q in
                        if i > 0 { Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1) }
                        // el Link tiñe su contenido con el acento: se fuerza el color del texto
                        Link(destination: URL(string: "hogar://clima/\(q.climate)")!) { columna(q) }
                            .tint(.primary).foregroundStyle(.primary, .secondary)
                    }
                }
            }
        } else {
            SinDatos(icono: "air.conditioner.horizontal", texto: "Sin datos de los A/C")
        }
    }

    private func capsula(_ icono: String, _ color: Color, _ cifra: String, _ etiqueta: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icono).font(.system(size: 8, weight: .bold)).foregroundStyle(color)
            Text(cifra).font(.system(size: 11, weight: .semibold)).monospacedDigit()
            Text(etiqueta).font(.system(size: 8.5)).foregroundStyle(.secondary)
        }
        .lineLimit(1).fixedSize()
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Color.primary.opacity(0.08), in: Capsule())
    }

    private func columna(_ q: AireEstado) -> some View {
        let a = VistaAire.aspecto(q)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: a.icono).font(.system(size: 9, weight: .semibold)).foregroundStyle(a.color)
                    .frame(width: 16, height: 16).background(a.color.opacity(0.20), in: Circle())
                Text(q.nombre).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
                Spacer(minLength: 2)
                VistaAire.chip(q.smart, pausa: q.pausaHasta)
            }
            HStack(alignment: .center, spacing: 2) {
                (Text(q.temp.map { VistaAire.uno($0) } ?? "—").font(.system(size: 26, weight: .semibold, design: .rounded))
                    + Text("°").font(.system(size: 20, weight: .medium, design: .rounded)).foregroundColor(.secondary))
                    .lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
                Spacer(minLength: 2)
                if let c = a.capsula {
                    HStack(spacing: 2) {
                        if c.rayo { Image(systemName: "bolt.fill").font(.system(size: 7, weight: .bold)) }
                        Text(c.texto).font(.system(size: 10, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(c.color).lineLimit(1).fixedSize()
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(c.color.opacity(0.2), in: Capsule())
                }
            }
            .padding(.top, 2)
            BarraClimaWidget(temp: q.temp, consigna: q.consigna ?? 21, umbral: q.umbral ?? 23, color: a.color, tramo: a.enfria)
                .padding(.top, -4)
            Spacer(minLength: 2)
            VistaAire.ficha(a.estado, a.detalle, a.gris || esquema == .light ? .primary : a.color,
                            a.gris ? Color.primary.opacity(0.08) : a.color.opacity(0.16))
        }
        .foregroundStyle(.primary)
    }
}

extension AiresEstado {
    static let ejemplo = AiresEstado(equipos: [.ejemploMaster, .ejemploLivingManual], unidadW: 1219, exterior: 27.5)
    static let ejemploReposo = AiresEstado(equipos: [.ejemploEspera, .ejemploApagado], unidadW: 9, exterior: 19)
}

extension AireEstado {
    static let ejemploLivingManual = AireEstado(id: "living", nombre: "Living", climate: "climate.aire_acondicionado_living",
                                                clave: "enfriando", temp: 21.8, consigna: 21, umbral: 23, smart: false, sp: 18,
                                                ventilador: "high", preset: "none", w: 528, exterior: 27.5)
}
