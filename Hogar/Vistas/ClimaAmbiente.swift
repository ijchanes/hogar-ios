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
    var elevacion: Double?   // grados del sol sobre el horizonte (sun.sun), para el color del cielo

    @MainActor static func de(_ casa: Casa, _ entidad: String) -> EstadoCielo {
        let w = casa.e(entidad)
        var s = EstadoCielo()
        // DEBUG (capturas): HOGAR_CIELO=rainy|sunny|… fuerza la condición
        s.condicion = ProcessInfo.processInfo.environment["HOGAR_CIELO"].flatMap { $0.isEmpty ? nil : $0 } ?? w?.estado ?? ""
        s.noche = ProcessInfo.processInfo.environment["HOGAR_NOCHE"].map { $0 == "1" } ?? Cielo.esNoche(casa)   // DEBUG: capturas
        s.nubes = min(1, max(0, (w?.num("cloud_coverage") ?? 50) / 100))
        if ["fog", "cloudy"].contains(s.condicion) { s.nubes = max(s.nubes, 0.8) }
        if s.condicion == "partlycloudy" { s.nubes = max(s.nubes, 0.45) }
        if ["rainy", "pouring", "lightning-rainy", "hail", "snowy-rainy", "snowy"].contains(s.condicion) { s.nubes = max(s.nubes, 0.85) }
        s.lluvia = ["pouring": 1, "rainy": 0.6, "lightning-rainy": 0.8, "hail": 0.7, "snowy-rainy": 0.5][s.condicion] ?? 0
        s.temp = w?.num("temperature")
        s.elevacion = ProcessInfo.processInfo.environment["HOGAR_ELEVACION"].flatMap(Double.init) ?? casa.e("sun.sun")?.num("elevation")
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
        TimelineView(.animation(minimumInterval: Rendimiento.intervalo(1 / 30))) { tl in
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
            TimelineView(.animation(minimumInterval: Rendimiento.intervalo(1 / 30))) { tl in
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
        TimelineView(.animation(minimumInterval: Rendimiento.intervalo(1 / 20))) { tl in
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

// MARK: - Cielo

/// El cielo detrás de la cabecera. 1.13.1 (2026-11-26): la 1.13.0 (luna de dibujo, estrellas con halo, índigo saturado)
/// le pareció «muy infantil» al dueño; entre «atmósfera» (solo luz) y «horizonte» eligió horizonte: sin astros, el color
/// del cielo según la altura del sol (noche, crepúsculo, día) como Tiempo de Apple, estrellas diminutas de noche, nubes
/// como bruma y lluvia fina, todo fundido hacia abajo con el fondo. Capturas: `ELEV=<grados> CIELO=… NOCHE=0|1`.
struct FondoCielo: View {
    let s: EstadoCielo
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: Self.horizonte(s), startPoint: .top, endPoint: .bottom)
                if s.noche { EstrellasFinas(brillo: max(0, 1 - s.nubes * 1.2)) }
                Bruma(nubes: s.nubes, noche: s.noche)
                LluviaFina(intensidad: s.lluvia)
            }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.40),
                                         .init(color: .black.opacity(0.3), location: 0.75), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .opacity(esquema == .dark ? 1 : 0.6)
        }
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }

    /// colores del horizonte por la altura del sol: noche (< −6°), crepúsculo (−6…6°) y día; cubierto los apaga
    static func horizonte(_ s: EstadoCielo) -> [Color] {
        let e = s.elevacion ?? (s.noche ? -20 : 30)
        var c: [Color]
        if e < -6 {
            c = [Color(red: 0.04, green: 0.07, blue: 0.16), Color(red: 0.07, green: 0.11, blue: 0.22), Color(red: 0.10, green: 0.13, blue: 0.24)]
        } else if e < 6 {
            c = [Color(red: 0.10, green: 0.16, blue: 0.34), Color(red: 0.42, green: 0.30, blue: 0.42), Color(red: 0.86, green: 0.50, blue: 0.36)]
        } else {
            c = [Color(red: 0.14, green: 0.38, blue: 0.70), Color(red: 0.32, green: 0.56, blue: 0.82), Color(red: 0.62, green: 0.76, blue: 0.90)]
        }
        if s.lluvia > 0 || s.nubes > 0.7 {
            let gris = s.noche ? Color(red: 0.12, green: 0.13, blue: 0.16) : Color(red: 0.40, green: 0.44, blue: 0.50)
            c = c.map { _ in gris }
        }
        return c.map { $0.opacity(0.75) } + [.clear]
    }
}

/// Estrellas diminutas, sin halo, que titilan despacio (nada de burbujas ni fugaces)
private struct EstrellasFinas: View {
    let brillo: Double
    var body: some View {
        TimelineView(.animation(minimumInterval: Rendimiento.intervalo(1 / 15))) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                guard brillo > 0.05 else { return }
                for i in 0..<70 {
                    let a = Double(i) * 12.9898
                    let fx = abs((sin(a) * 43758.5453).truncatingRemainder(dividingBy: 1))
                    let fy = abs((cos(a * 1.3) * 24634.6345).truncatingRemainder(dividingBy: 1))
                    let fr = abs((sin(a * 0.7) * 9631.17).truncatingRemainder(dividingBy: 1))
                    let r = 0.35 + fr * 0.55
                    let op = brillo * (0.12 + 0.38 * fr) * (0.7 + 0.3 * sin(t * (0.3 + fr * 0.6) + a))
                    let p = CGPoint(x: fx * size.width, y: fy * size.height * 0.6)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(op)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Nubes como bruma: manchas muy difusas que derivan lento
private struct Bruma: View {
    let nubes: Double
    let noche: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: Rendimiento.intervalo(1 / 15))) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let n = Int((nubes * 5).rounded())
                guard n > 0 else { return }
                ctx.addFilter(.blur(radius: 30))
                let color: Color = noche ? Color(red: 0.55, green: 0.60, blue: 0.70) : .white
                for i in 0..<n {
                    let semilla = Double(i) * 1.618
                    let ancho = size.width + 300
                    let x = (semilla * 137 + t * (2 + semilla.truncatingRemainder(dividingBy: 1) * 3)).truncatingRemainder(dividingBy: ancho) - 150
                    let y = size.height * (0.08 + 0.35 * (semilla * 0.37).truncatingRemainder(dividingBy: 1))
                    let w = 220 + (semilla * 41).truncatingRemainder(dividingBy: 80)
                    ctx.fill(Path(ellipseIn: CGRect(x: x - w / 2, y: y - w * 0.18, width: w, height: w * 0.36)),
                             with: .color(color.opacity((noche ? 0.07 : 0.12) * (0.6 + nubes))))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Lluvia fina y tenue
private struct LluviaFina: View {
    let intensidad: Double
    var body: some View {
        if intensidad > 0 {
            TimelineView(.animation(minimumInterval: Rendimiento.intervalo(1 / 30))) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    let n = Int(40 + 50 * intensidad)
                    for i in 0..<n {
                        let a = Double(i) * 12.9898
                        let fx = abs((sin(a) * 43758.5453).truncatingRemainder(dividingBy: 1))
                        let fase = abs((cos(a) * 23421.631).truncatingRemainder(dividingBy: 1))
                        let p = (t * (0.8 + fase * 0.5) + fase).truncatingRemainder(dividingBy: 1)
                        let x = fx * size.width - p * 8, y = p * size.height * 0.85
                        var l = Path()
                        l.move(to: CGPoint(x: x, y: y)); l.addLine(to: CGPoint(x: x - 2, y: y + 9))
                        ctx.stroke(l, with: .color(Color(red: 0.70, green: 0.80, blue: 0.95).opacity(0.22 * sin(p * .pi))), lineWidth: 0.8)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}
