import SwiftUI
import Charts

/// Humedad siempre visible en el inicio (2026-11-21, pedido del dueño: «la humedad en Marbella es crítica»; propuesta A
/// elegida): la cifra que controla el deshumidificador, la banda apaga–parte del programa con un marcador, el estado en
/// palabras y el gasto del mes; abajo las otras piezas (sin baños) en chips. Tocar abre el detalle del deshumidificador.
struct HumedadBanda: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav

    var body: some View {
        if let m = casa.manifiesto, let a = m.ahora, let ctl = casa.e(a.deshum_control), let v = ctl.numero {
            let techo = casa.e(a.deshum_techo)
            let parte = techo?.numero ?? 68
            let apaga = techo?.num("meta") ?? (parte - 6)
            let pieza = ctl.texto("pieza") ?? "Control"
            let prog = a.deshum_programa.flatMap { casa.e($0)?.estado }
            let (icono, texto, tono) = Self.estado(casa.e(a.deshum_motivo)?.texto("clave"), parte: parte, programa: prog)
            let kwh = casa.e(a.deshum_kwh_mes)?.numero
            let precio = casa.e(m.resumen.precio)?.numero
            let otras = m.piezas.filter { $0.habitacional && !$0.id.hasPrefix("bano") && $0.nombreCorto != pieza }
                .compactMap { p in casa.e(p.hum)?.numero.map { (p.nombreCorto, $0) } }
                .sorted { $0.1 > $1.1 }
            Button { if let d = a.deshumidificador { nav.entidad = d } } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Icono(nombre: "mdi:water-percent", tam: 16).foregroundStyle(.cyan)
                        Text("Humedad").font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                        if let prog { Text(prog).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(Int(v.rounded())) %").font(.system(size: 34, weight: .semibold, design: .rounded))
                                .monospacedDigit().foregroundStyle(Self.color(v, parte: parte))
                            Text(pieza).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        // la banda apaga–parte vive en el gráfico de abajo (2026-11-21); aquí solo la leyenda
                        VStack(alignment: .trailing, spacing: 3) {
                            Label("parte \(Int(parte)) %", systemImage: "arrow.up.to.line").foregroundStyle(Color(red: 1, green: 0.7, blue: 0))
                            Label("apaga \(Int(apaga)) %", systemImage: "arrow.down.to.line").foregroundStyle(Color.cyan)
                        }
                        .font(.caption.weight(.medium)).monospacedDigit()
                    }
                    HStack(spacing: 6) {
                        Icono(nombre: icono, tam: 14)
                        Text(texto).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        if let kwh, let precio { Text("\(Fmt.pesos(kwh * precio)) mes").foregroundStyle(.secondary).monospacedDigit() }
                    }
                    .font(.footnote.weight(.medium)).foregroundStyle(tono)
                    // 2026-11-21 (pedido del dueño: «muy plana, en especial las humedades»): barras por pieza con la banda
                    // apaga–parte del programa; la pieza que controla el equipo, destacada
                    let todas = ([(pieza, v)] + otras)
                    let piso = max(0, min(apaga - 12, (todas.map(\.1).min() ?? apaga) - 4))
                    let techoG = max(parte + 6, (todas.map(\.1).max() ?? parte) + 4)
                    Chart {
                        RectangleMark(yStart: .value("apaga", apaga), yEnd: .value("parte", parte))
                            .foregroundStyle(Color.cyan.opacity(0.10))
                        ForEach(todas, id: \.0) { n, h in
                            BarMark(x: .value("Pieza", n), yStart: .value("piso", piso), yEnd: .value("%", h), width: .ratio(0.55))
                                .foregroundStyle((Self.color(h, parte: parte) == .primary ? Color.cyan : Self.color(h, parte: parte))
                                    .opacity(n == pieza ? 1 : 0.55).gradient)
                                .cornerRadius(5)
                                .annotation(position: .top, spacing: 2) {
                                    Text("\(Int(h.rounded()))").font(.caption2.weight(n == pieza ? .bold : .medium)).monospacedDigit()
                                        .foregroundStyle(n == pieza ? .primary : .secondary)
                                }
                        }
                        RuleMark(y: .value("parte", parte)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(Color(red: 1, green: 0.7, blue: 0).opacity(0.8))
                        RuleMark(y: .value("apaga", apaga)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(Color.cyan.opacity(0.6))
                    }
                    .chartYScale(domain: piso...techoG)
                    .chartPlotStyle { $0.clipped() }
                    .chartYAxis(.hidden)
                    .chartXAxis {
                        AxisMarks { _ in AxisValueLabel().font(.caption2) }
                    }
                    .frame(height: 120)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.tocable)
        }
    }

    /// Estado corto por la clave de sensor.deshumificador_motivo (lo mismo que el widget): ícono, texto y color
    static func estado(_ clave: String?, parte: Double, programa: String?) -> (String, String, Color) {
        switch clave {
        case "secando": return ("mdi:air-humidifier", "Secando", .green)
        case "partiendo": return ("mdi:air-humidifier", "Partiendo", .green)
        case "espera": return ("mdi:pause-circle-outline", "En espera · parte en \(Int(parte)) %", .secondary)
        case "pausa": return ("mdi:window-open-variant", "En pausa · ventana abierta", .teal)
        case "deposito":
            return ("mdi:cup-water", (programa ?? "").hasPrefix("Depósito") ? "Vaciar el depósito" : "Revisar el desagüe",
                    Color(red: 1, green: 0.7, blue: 0))
        case "deshabilitado": return ("mdi:air-humidifier-off", "Deshabilitado", .secondary)
        case "noche": return ("mdi:weather-night", "De noche · no parte", .secondary)
        case "bloqueo": return ("mdi:water-alert", "Bloqueado por fuga · rearmar", .red)
        case "apagado": return ("mdi:power", "Apagado", .secondary)
        default: return ("mdi:air-humidifier", "Deshumidificador", .secondary)
        }
    }

    /// semáforo del Hogar: ámbar desde donde parte el equipo, rojo desde 75 %
    static func color(_ v: Double, parte: Double) -> Color {
        v >= 75 ? .red : v >= parte ? Color(red: 1, green: 0.7, blue: 0) : .primary
    }

    /// Banda apaga–parte con el valor marcado; la escala va de apaga − 6 a parte + 6 (el valor se recorta a los bordes)
    struct Banda: View {
        let valor, apaga, parte: Double
        var body: some View {
            let lo = apaga - 6, hi = parte + 6
            let x = { (v: Double) in CGFloat((min(max(v, lo), hi) - lo) / (hi - lo)) }
            VStack(spacing: 4) {
                GeometryReader { g in
                    let w = g.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08)).frame(height: 8)
                        Capsule().fill(Color.cyan.opacity(0.35))
                            .frame(width: max(4, (x(parte) - x(apaga)) * w), height: 8)
                            .offset(x: x(apaga) * w)
                        Circle().fill(HumedadBanda.color(valor, parte: parte) == .primary ? Color.white : HumedadBanda.color(valor, parte: parte))
                            .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
                            .frame(width: 14, height: 14)
                            .offset(x: x(valor) * w - 7)
                    }
                    .frame(height: 14)
                }
                .frame(height: 14)
                GeometryReader { g in
                    let w = g.size.width
                    ZStack(alignment: .topLeading) {
                        Text("apaga \(Int(apaga))").fixedSize().offset(x: max(0, x(apaga) * w - 22))
                        Text("parte \(Int(parte))").fixedSize().offset(x: min(w - 52, x(parte) * w - 22))
                    }
                }
                .frame(height: 12)
                .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}
