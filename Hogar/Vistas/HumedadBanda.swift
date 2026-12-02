import SwiftUI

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
            // 2026-11-21 (pedido del dueño: «más compacto»): dos filas. Arriba estado y costo; abajo la cifra (con el programa) y la
            // banda. Sin las cápsulas de las otras piezas (están en Clima) ni el «parte en 68 %» (lo dice la banda)
            Button { if let d = a.deshumidificador { nav.entidad = d } } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Icono(nombre: "mdi:water-percent", tam: 16).foregroundStyle(.cyan)
                        Text("Humedad").font(.subheadline.weight(.semibold))
                        HStack(spacing: 4) {
                            Icono(nombre: icono, tam: 12)
                            Text(texto).lineLimit(1)
                        }
                        .font(.caption.weight(.medium)).foregroundStyle(tono)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(tono.opacity(0.12), in: Capsule())
                        Spacer(minLength: 4)
                        if let kwh, let precio {
                            Text("\(Fmt.pesos(kwh * precio)) mes").font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                        }
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(Int(v.rounded())) %").font(.system(size: 34, weight: .semibold, design: .rounded))
                                .monospacedDigit().foregroundStyle(Self.color(v, parte: parte))
                            Text([pieza, prog.map { $0.components(separatedBy: " (").first ?? $0 }].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Banda(valor: v, apaga: apaga, parte: parte)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.tocable)
        }
    }

    /// Falla del deshumidificador = la tarjeta del Inicio en rojo (2026-12-02, pedido del dueño: «si la humedad no está
    /// funcionando, o hay un fallo, la tarjeta del landing debe estar en rojo; hoy me di cuenta de casualidad»): enchufe sin
    /// conexión, bloqueo por fuga, depósito lleno/desagüe, o el sensor del motivo caído (HA no sabe qué pasa)
    static let claves_falla: Set<String> = ["sin_conexion", "bloqueo", "deposito"]
    @MainActor static func falla(_ casa: Casa) -> Bool {
        guard let a = casa.manifiesto?.ahora, let id = a.deshum_motivo else { return false }
        guard let mot = casa.e(id) else { return false }
        if ["unavailable", "unknown"].contains(mot.estado) { return true }
        return claves_falla.contains(mot.texto("clave") ?? "")
    }

    /// Estado corto por la clave de sensor.deshumificador_motivo (lo mismo que el widget): ícono, texto y color
    static func estado(_ clave: String?, parte: Double, programa: String?) -> (String, String, Color) {
        switch clave {
        case "secando": return ("mdi:air-humidifier", "Secando", .green)
        case "partiendo": return ("mdi:air-humidifier", "Partiendo", .green)
        case "impulso": return ("mdi:lightning-bolt", "Impulso", .green)
        case "espera": return ("mdi:pause-circle-outline", "En espera", .secondary)
        case "pausa": return ("mdi:window-open-variant", "En pausa · ventana abierta", .teal)
        case "deposito":
            return ("mdi:cup-water", (programa ?? "").hasPrefix("Depósito") ? "Vaciar el depósito" : "Revisar el desagüe",
                    .red)
        case "deshabilitado": return ("mdi:air-humidifier-off", "Deshabilitado", .secondary)
        case "noche": return ("mdi:weather-night", "De noche · no parte", .secondary)
        case "bloqueo": return ("mdi:water-alert", "Bloqueado por fuga · rearmar", .red)
        case "sin_conexion": return ("mdi:wifi-off", "Sin conexión · revisar enchufe", .red)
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
