import SwiftUI

// 1.57.0 (2026-12-07, ideas del dueño para el iPad de la pared, fase 1 de PLAN-IPAD-VIVO-2026-12-07.md):
//   · halo del borde (idea 7): un filo de color alrededor de toda la pantalla dice cómo está la casa sin leer nada
//   · noche oscura (idea 6): de 23:30 al amanecer el reposo baja a rojo tenue con solo alarma, puerta y personas
//   · reloj de la energía (idea 5): anillo de 24 h con el consumo de cada hora; se lee de lejos si la noche fue «gruesa»

/// Estado de la casa para el halo: rojo (emergencia), ámbar (algo en Atención), verde (todo bien).
enum NivelHalo: Equatable {
    case bien, atencion, emergencia

    var color: Color {
        switch self { case .bien: .hogar("green"); case .atencion: .hogar("amber"); case .emergencia: .hogar("red") }
    }

    /// Emergencia = lo que en sensor.hogar_atencion es humo, CO, agua (fuga), UPS en batería o alarma sin señal, o la
    /// alarma disparada. «💧 N con …» es humedad, no fuga: no cuenta.
    static func de(_ items: [String], alarma: String?) -> NivelHalo {
        if alarma == "triggered" { return .emergencia }
        let urgente = items.contains { $0.range(of: "^(🔥 Humo|☠️ CO|💧 Agua ·|🔋 UPS en batería|🚨 Alarma)", options: .regularExpression) != nil }
        if urgente { return .emergencia }
        let propios = items.filter { DatosPared.problemasHomelab([$0]).isEmpty }   // lo del homelab ya tiene su punto en la franja
        return propios.isEmpty ? .bien : .atencion
    }
}

/// Filo de color alrededor de la pantalla (idea 7). Verde muy tenue; ámbar quieto; rojo que pulsa.
struct HaloPared: View {
    @Environment(Casa.self) private var casa
    @State private var pulso = false

    var body: some View {
        let nivel = NivelHalo.de(casa.lineas(Dinamica.atencion), alarma: casa.e(casa.manifiesto?.seguridad?.alarma)?.estado)
        let noche = ControlPared.shared.esNoche
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(nivel.color, lineWidth: nivel == .bien ? 4 : 7)
            .opacity(opacidad(nivel, noche: noche))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.6), value: nivel)
            .onChange(of: nivel, initial: true) { _, n in
                pulso = false
                guard n == .emergencia else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulso = true }
            }
            .task { await casa.suscribirPlantilla(Dinamica.atencion) }
            .accessibilityHidden(true)
    }

    private func opacidad(_ n: NivelHalo, noche: Bool) -> Double {
        switch n {
        case .bien: noche ? 0.12 : 0.22
        case .atencion: noche ? 0.45 : 0.7
        case .emergencia: pulso ? 1 : 0.35
        }
    }
}

extension ControlPared {
    /// Noche oscura = como noche_oscura en HA: de 23:30 hasta que sale el sol (sun.sun sobre el horizonte).
    func esNocheOscura(_ casa: Casa, ahora: Date = .now) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: ahora)
        let min = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if min >= 23 * 60 + 30 { return true }
        guard min < 12 * 60 else { return false }
        if let s = casa.e("sun.sun")?.estado { return s == "below_horizon" }
        return min < 7 * 60
    }
}

/// Reposo de 23:30 al amanecer (idea 6): todo en rojo tenue (no encandila ni rompe la oscuridad) y solo lo que importa.
struct ReposoNoche: View {
    @Environment(Casa.self) private var casa
    private static let rojo = Color(red: 0.75, green: 0.12, blue: 0.08)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TimelineView(.periodic(from: .now, by: 30)) { t in
                let m = Calendar.current.component(.minute, from: t.date)
                VStack(spacing: 28) {
                    Text(Fmt.hora24(t.date))
                        .font(.system(size: 150, weight: .ultraLight, design: .rounded)).monospacedDigit()
                    HStack(spacing: 18) { alarma; puerta; personas }
                }
                .offset(x: CGFloat(m % 7 - 3) * 8, y: CGFloat(m % 5 - 2) * 8)   // nada quieto en el mismo lugar por horas
            }
            .foregroundStyle(Self.rojo)
            .opacity(0.55)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var alarma: some View {
        if let id = casa.manifiesto?.seguridad?.alarma, let s = casa.e(id)?.estado {
            let armada = s.hasPrefix("armed")
            ficha(armada ? "mdi:shield-lock" : (s == "triggered" ? "mdi:shield-alert" : "mdi:shield-off-outline"),
                  armada ? "Armada" : (s == "triggered" ? "Disparada" : "Sin armar"), fuerte: s == "triggered")
        }
    }

    @ViewBuilder private var puerta: some View {
        if let id = casa.manifiesto?.seguridad?.puerta, let s = casa.e(id)?.estado {
            ficha(s == "on" ? "mdi:door-open" : "mdi:door-closed-lock", s == "on" ? "Puerta abierta" : "Puerta cerrada", fuerte: s == "on")
        }
    }

    @ViewBuilder private var personas: some View {
        if let n = casa.e("sensor.personas_en_casa")?.estado, let k = Int(n) {
            ficha("mdi:home-account", k == 1 ? "1 en casa" : "\(k) en casa", fuerte: false)
        }
    }

    private func ficha(_ icono: String, _ texto: String, fuerte: Bool) -> some View {
        HStack(spacing: 10) {
            Icono(nombre: icono, tam: 30)
            Text(texto).font(.title2)
        }
        .padding(.horizontal, 20).frame(minHeight: 58)
        .background(Self.rojo.opacity(fuerte ? 0.28 : 0.1), in: Capsule())
    }
}

/// Anillo de 24 h con la energía de la red hora a hora (idea 5). Arriba = medianoche; cada gajo, una hora de las últimas 24;
/// el gajo de la hora actual queda abierto. Más consumo = gajo más largo y más ámbar.
struct RelojEnergia: View {
    @Environment(Casa.self) private var casa
    var tam: CGFloat = 180
    @State private var horas: [Date: Double] = [:]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { t in
            Canvas { ctx, size in dibujar(ctx, size, ahora: t.date) }
                .frame(width: tam, height: tam)
                .overlay {
                    if let hoy = casa.e(casa.manifiesto?.resumen.kwh_hoy)?.numero {
                        VStack(spacing: 0) {
                            Text(Fmt.kwh(hoy)).font(.system(size: tam * 0.13, weight: .medium, design: .rounded)).monospacedDigit()
                            Text("hoy").font(.system(size: tam * 0.08)).foregroundStyle(.secondary)
                        }
                    }
                }
        }
        .task(id: casa.manifiesto?.energia.red_kwh) { await cargar() }
        .task {   // cada 15 min se rehace con la hora que terminó
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(900))
                await cargar()
            }
        }
        .accessibilityLabel("Consumo de las últimas 24 horas")
    }

    private func cargar() async {
        guard let id = casa.manifiesto?.energia.red_kwh else { return }
        let desde = Calendar.current.dateInterval(of: .hour, for: .now.addingTimeInterval(-23 * 3600))?.start ?? .now
        let pts = (await casa.estadisticas([id], desde: desde, periodo: "hour", tipo: "change"))[id] ?? []
        horas = Dictionary(pts.map { ($0.t, max(0, $0.v)) }, uniquingKeysWith: +)
    }

    private func dibujar(_ ctx: GraphicsContext, _ size: CGSize, ahora: Date) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let r0 = size.width * 0.34, r1 = size.width * 0.5
        let cal = Calendar.current
        let maximo = max(0.4, horas.values.max() ?? 0)   // con todo bajo (< 0,4 kWh/h) los gajos quedan cortos
        let horaActual = cal.component(.hour, from: ahora)
        for h in 0..<24 {
            let a0 = Angle.degrees(Double(h) * 15 - 90 + 1.2), a1 = Angle.degrees(Double(h + 1) * 15 - 90 - 1.2)
            // la hora h más reciente (hoy si ya pasó, si no ayer)
            var comp = cal.dateComponents([.year, .month, .day], from: ahora); comp.hour = h
            var inicio = cal.date(from: comp) ?? ahora
            if h > horaActual { inicio = inicio.addingTimeInterval(-86400) }
            let fondo = Path { p in
                p.addArc(center: c, radius: r1, startAngle: a0, endAngle: a1, clockwise: false)
                p.addArc(center: c, radius: r0, startAngle: a1, endAngle: a0, clockwise: true)
                p.closeSubpath()
            }
            ctx.fill(fondo, with: .color(.white.opacity(h == horaActual ? 0.16 : 0.07)))
            guard h != horaActual, let v = horas[inicio], v > 0 else { continue }
            let f = min(1, v / maximo)
            let r = r0 + (r1 - r0) * max(0.12, f)
            let gajo = Path { p in
                p.addArc(center: c, radius: r, startAngle: a0, endAngle: a1, clockwise: false)
                p.addArc(center: c, radius: r0, startAngle: a1, endAngle: a0, clockwise: true)
                p.closeSubpath()
            }
            ctx.fill(gajo, with: .color(Color.hogar("amber").opacity(0.35 + 0.6 * f)))
        }
        // marcas de 0, 6, 12 y 18 h
        for h in stride(from: 0, to: 24, by: 6) {
            let a = Angle.degrees(Double(h) * 15 - 90).radians
            let p0 = CGPoint(x: c.x + cos(a) * (r0 - 8), y: c.y + sin(a) * (r0 - 8))
            let p1 = CGPoint(x: c.x + cos(a) * (r0 - 2), y: c.y + sin(a) * (r0 - 2))
            ctx.stroke(Path { $0.move(to: p0); $0.addLine(to: p1) }, with: .color(.white.opacity(0.5)), lineWidth: 2)
        }
    }
}
