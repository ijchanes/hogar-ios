import SwiftUI

/// Clima integrado al fondo de la cabecera (2026-10-31, pedido del dueño: «no un cuadrado estático», que el sol, las nubes
/// y la lluvia sean parte de la interfaz y se fundan con el fondo negro). De tres propuestas (cielo, arco solar, horizonte
/// de 24 h) eligió el cielo: resplandor del sol o la luna, nubes según la nubosidad y lluvia que cae detrás de toda la
/// cabecera, con la temperatura suelta a la derecha de la familia. Tocar la temperatura abre la hoja (Ahora | Pronóstico).

/// `fondo` va detrás de toda la cabecera; `frente` a la derecha de la familia y es lo que se toca.
enum CapaClima { case fondo, frente }

/// Estado del cielo: condición, noche, nubosidad, lluvia, temperatura y máx./mín. de hoy.
struct EstadoCielo {
    var condicion = ""
    var noche = false
    var nubes = 0.0          // 0–1
    var lluvia = 0.0         // 0–1 (intensidad para dibujar)
    var temp: Double?
    var tmax: Double?
    var tmin: Double?

    @MainActor static func de(_ casa: Casa, _ entidad: String) -> EstadoCielo {
        let w = casa.e(entidad)
        var s = EstadoCielo()
        // DEBUG (capturas): HOGAR_CIELO=rainy|sunny|… fuerza la condición
        s.condicion = ProcessInfo.processInfo.environment["HOGAR_CIELO"].flatMap { $0.isEmpty ? nil : $0 } ?? w?.estado ?? ""
        s.noche = Cielo.esNoche(casa)
        s.nubes = min(1, max(0, (w?.num("cloud_coverage") ?? 50) / 100))
        if ["fog", "cloudy"].contains(s.condicion) { s.nubes = max(s.nubes, 0.8) }
        s.lluvia = ["pouring": 1, "rainy": 0.6, "lightning-rainy": 0.8, "hail": 0.7, "snowy-rainy": 0.5][s.condicion] ?? 0
        s.temp = w?.num("temperature")
        return s
    }
}

struct TiempoAmbiente: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let entidad: String
    var capa: CapaClima = .frente
    @State private var hoy: (Double?, Double?) = (nil, nil)
    @State private var abierta = ProcessInfo.processInfo.environment["HOGAR_HOJA"] == "tiempo"   // DEBUG: capturas

    var body: some View {
        var s = EstadoCielo.de(casa, entidad)
        let _ = { s.tmax = hoy.0; s.tmin = hoy.1 }()
        if capa == .fondo {
            FondoCielo(s: s)
        } else {
            TempSuelta(s: s)
                .frame(minWidth: 110, alignment: .trailing)
                .contentShape(Rectangle())
                .onTapGesture { abierta = true }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Clima, \(Fmt.grados(s.temp)), \(InicioView.clima(s.condicion))")
                .sheet(isPresented: $abierta) {
                    NavigationStack {
                        ClimaExteriorView(entidad: entidad).toolbar { Button("Listo") { abierta = false } }
                    }
                    .environment(nav)
                    .presentationDetents([.large]).hojaOpaca()
                }
                .task(id: casa.fase == .conectada) { await cargar() }
        }
    }

    /// Máx. y mín. de hoy; justo al conectar la primera llamada puede volver vacía: hasta 3 intentos.
    private func cargar() async {
        guard casa.fase == .conectada else { return }
        for intento in 0..<3 {
            if intento > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            let r = await casa.respuesta("weather", "get_forecasts", entidad: entidad, datos: ["type": "daily"])
            if let dia = (r?["forecast"] as? [[String: Any]])?.first {
                hoy = (dia.d("temperature"), dia.d("templow"))
                return
            }
        }
    }
}

// MARK: - Piezas comunes (Canvas animado)

/// Nubes difusas que derivan despacio; `cantidad` según la nubosidad. Se dibujan claras en oscuro y grises en claro.
struct NubesDifusas: View {
    let nubes: Double
    var zona = CGRect(x: 0, y: 0, width: 1, height: 1)   // fracción del lienzo donde flotan
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let n = Int((nubes * 6).rounded())
                guard n > 0 else { return }
                ctx.addFilter(.blur(radius: 14))
                let color: Color = esquema == .dark ? .white : Color(white: 0.55)
                for i in 0..<n {
                    let semilla = Double(i) * 1.618
                    let vel = 6 + semilla.truncatingRemainder(dividingBy: 1) * 8          // px/s
                    let ancho = size.width * zona.width
                    let x0 = size.width * zona.minX + (semilla * 97).truncatingRemainder(dividingBy: ancho)
                    let x = (x0 + t * vel).truncatingRemainder(dividingBy: ancho + 160) - 80 + size.width * zona.minX
                    let y = size.height * (zona.minY + zona.height * ((semilla * 0.37).truncatingRemainder(dividingBy: 1)))
                    let w = 90 + (semilla * 41).truncatingRemainder(dividingBy: 70)
                    let op = (esquema == .dark ? 0.10 : 0.16) + 0.08 * nubes
                    for (dx, dy, k) in [(0.0, 0.0, 1.0), (w * 0.35, -12, 0.7), (-w * 0.3, 4, 0.6)] {
                        let r = CGRect(x: x + dx - w * k / 2, y: y + dy - w * k * 0.22, width: w * k, height: w * k * 0.44)
                        ctx.fill(Path(ellipseIn: r), with: .color(color.opacity(op)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Lluvia: trazos finos inclinados que caen en `zona`.
struct LluviaCayendo: View {
    let intensidad: Double
    var zona = CGRect(x: 0, y: 0, width: 1, height: 1)

    var body: some View {
        if intensidad > 0 {
            TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    let area = CGRect(x: size.width * zona.minX, y: size.height * zona.minY,
                                      width: size.width * zona.width, height: size.height * zona.height)
                    let n = max(3, Int((30 + 60 * intensidad) * min(1, Double(zona.width) * 1.6)))   // zonas angostas, menos gotas
                    for i in 0..<n {
                        let a = Double(i) * 12.9898
                        let fx = (sin(a) * 43758.5453).truncatingRemainder(dividingBy: 1)
                        let fase = (cos(a) * 23421.631).truncatingRemainder(dividingBy: 1)
                        let vel = 0.9 + abs(fase) * 0.6
                        let p = ((t * vel + abs(fase)).truncatingRemainder(dividingBy: 1))
                        let x = area.minX + abs(fx) * area.width - p * 10
                        let y = area.minY + p * area.height
                        var l = Path()
                        l.move(to: CGPoint(x: x, y: y))
                        l.addLine(to: CGPoint(x: x - 3, y: y + 11))
                        // se desvanece arriba y abajo para fundirse con el fondo
                        let op = 0.45 * sin(p * .pi)
                        ctx.stroke(l, with: .color(Color(red: 0.55, green: 0.75, blue: 1).opacity(op)), lineWidth: 1.2)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Resplandor del sol (o de la luna, de noche) que respira despacio; las nubes lo apagan.
struct Resplandor: View {
    let noche: Bool
    let nubes: Double
    var radio: CGFloat = 120

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let pulso = 1 + 0.04 * sin(t * 0.8)
            let color = noche ? Color(red: 0.75, green: 0.82, blue: 1) : Color(red: 1, green: 0.74, blue: 0.25)
            let fuerza = noche ? 0.35 : 0.85 - 0.5 * nubes
            ZStack {
                Circle().fill(RadialGradient(colors: [color.opacity(fuerza * 0.55), color.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: radio * pulso))
                    .frame(width: radio * 2.4, height: radio * 2.4)
                Circle().fill(color.opacity(noche ? 0.85 : 0.95)).frame(width: radio * 0.28, height: radio * 0.28)
                    .blur(radius: noche ? 0.5 : 2)
                    .opacity(1 - 0.45 * nubes)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Temperatura suelta (sin tarjeta): grande y fina, con la condición y máx./mín. debajo.
struct TempSuelta: View {
    let s: EstadoCielo
    var alineacion: HorizontalAlignment = .trailing
    var body: some View {
        VStack(alignment: alineacion, spacing: 0) {
            Text(Fmt.grados(s.temp)).font(.system(size: 44, weight: .thin, design: .rounded)).monospacedDigit()
            Text(InicioView.clima(s.condicion)).font(.subheadline.weight(.semibold))
            if let mx = s.tmax, let mn = s.tmin {
                Text("↑\(Fmt.num(mx))°  ↓\(Fmt.num(mn))°").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 6)
    }
}

// MARK: - A · Cielo

/// El cielo detrás de toda la cabecera: resplandor arriba a la derecha, nubes que cruzan, lluvia; se funde hacia abajo y
/// hacia la izquierda con el fondo, así el saludo y la familia quedan encima sin recuadro.
struct FondoCielo: View {
    let s: EstadoCielo
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Resplandor(noche: s.noche, nubes: s.nubes, radio: 120)
                    .position(x: g.size.width * 0.86, y: g.size.height * 0.40)
                NubesDifusas(nubes: s.nubes, zona: CGRect(x: 0.25, y: 0.2, width: 0.75, height: 0.45))
                LluviaCayendo(intensidad: s.lluvia, zona: CGRect(x: 0.4, y: 0.25, width: 0.6, height: 0.7))
            }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55),
                                         .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            .mask(LinearGradient(colors: [.clear, .black.opacity(0.6), .black], startPoint: .leading, endPoint: .trailing))
        }
        .allowsHitTesting(false)
    }
}
