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
        s.noche = ProcessInfo.processInfo.environment["HOGAR_NOCHE"].map { $0 == "1" } ?? Cielo.esNoche(casa)   // DEBUG: capturas
        s.nubes = min(1, max(0, (w?.num("cloud_coverage") ?? 50) / 100))
        if ["fog", "cloudy"].contains(s.condicion) { s.nubes = max(s.nubes, 0.8) }
        if s.condicion == "partlycloudy" { s.nubes = max(s.nubes, 0.45) }
        if ["rainy", "pouring", "lightning-rainy", "hail", "snowy-rainy", "snowy"].contains(s.condicion) { s.nubes = max(s.nubes, 0.85) }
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

/// El cielo detrás de toda la cabecera (1.13.0, 2026-11-26, pedido del dueño: «esto es horrible — quiero uno que haga blend
/// pero que sea hermoso»; antes la luna era un disco gris sobre negro). Un velo de cielo con su color (noche índigo, día
/// azul, nublado pizarra, lluvia acero) que se funde hacia abajo con el fondo; encima la luna creciente con halo y estrellas
/// que titilan, o el sol con bloom y rayos que giran lento; nubes con volumen en dos capas y la lluvia.
struct FondoCielo: View {
    let s: EstadoCielo
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let astro = CGPoint(x: w * 0.80, y: h * 0.40)
            ZStack(alignment: .topLeading) {
                VeloCielo(paleta: paleta, oscuro: esquema == .dark)
                if s.noche {
                    Estrellas(brillo: max(0, 1 - s.nubes * 1.1))
                        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
                    Luna(nubes: s.nubes).position(astro)
                } else {
                    Sol(nubes: s.nubes).position(astro)
                }
                NubesVolumen(nubes: s.nubes, noche: s.noche, lluvia: s.lluvia > 0)
                LluviaCayendo(intensidad: s.lluvia, zona: CGRect(x: 0.15, y: 0.18, width: 0.85, height: 0.8))
            }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.45),
                                         .init(color: .black.opacity(0.35), location: 0.75), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }

    /// colores del velo: arriba, al centro y el tinte del astro
    private var paleta: [Color] {
        let lluvia = s.lluvia > 0, nublado = s.nubes > 0.7
        switch (s.noche, lluvia, nublado) {
        case (true, true, _): return [Color(red: 0.10, green: 0.13, blue: 0.20), Color(red: 0.06, green: 0.08, blue: 0.13)]
        case (true, false, true): return [Color(red: 0.13, green: 0.14, blue: 0.20), Color(red: 0.07, green: 0.08, blue: 0.12)]
        case (true, false, false): return [Color(red: 0.07, green: 0.10, blue: 0.30), Color(red: 0.10, green: 0.07, blue: 0.24)]
        case (false, true, _): return [Color(red: 0.22, green: 0.29, blue: 0.38), Color(red: 0.14, green: 0.18, blue: 0.25)]
        case (false, false, true): return [Color(red: 0.30, green: 0.35, blue: 0.43), Color(red: 0.18, green: 0.21, blue: 0.27)]
        case (false, false, false): return [Color(red: 0.12, green: 0.38, blue: 0.78), Color(red: 0.20, green: 0.50, blue: 0.86)]
        }
    }
}

/// El velo: degradado del cielo arriba, más intenso hacia la esquina del astro
private struct VeloCielo: View {
    let paleta: [Color]
    let oscuro: Bool
    var body: some View {
        ZStack {
            LinearGradient(colors: [paleta[0], paleta[1].opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [paleta[1].opacity(0.9), .clear], center: UnitPoint(x: 0.80, y: 0.35),
                           startRadius: 0, endRadius: 320)
        }
        .opacity(oscuro ? 0.85 : 0.55)
    }
}

/// Estrellas: ~45 de distinto tamaño y brillo, cada una titila con su propio ritmo; una estrella fugaz cada ~25 s
private struct Estrellas: View {
    let brillo: Double
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                guard brillo > 0.05 else { return }
                for i in 0..<45 {
                    let a = Double(i) * 12.9898
                    let fx = abs((sin(a) * 43758.5453).truncatingRemainder(dividingBy: 1))
                    let fy = abs((cos(a * 1.3) * 24634.6345).truncatingRemainder(dividingBy: 1))
                    let fr = abs((sin(a * 0.7) * 9631.17).truncatingRemainder(dividingBy: 1))
                    let r = 0.5 + fr * 1.3
                    let tit = 0.55 + 0.45 * sin(t * (0.6 + fr * 1.8) + a)
                    let p = CGPoint(x: fx * size.width, y: fy * size.height * 0.7)
                    let op = brillo * tit * (0.35 + 0.65 * fr)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(op)))
                    if fr > 0.85 {   // las grandes con un brillo suave alrededor
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 3, y: p.y - r * 3, width: r * 6, height: r * 6)),
                                 with: .color(Color(red: 0.75, green: 0.82, blue: 1).opacity(op * 0.18)))
                    }
                }
                // estrella fugaz: 1,2 s cada 25 s, de derecha a izquierda
                let ciclo = t.truncatingRemainder(dividingBy: 25)
                if ciclo < 1.2 {
                    let k = ciclo / 1.2
                    let x0 = size.width * 0.95 - k * size.width * 0.45, y0 = size.height * 0.08 + k * size.height * 0.18
                    var l = Path()
                    l.move(to: CGPoint(x: x0, y: y0))
                    l.addLine(to: CGPoint(x: x0 + 46, y: y0 - 18))
                    ctx.stroke(l, with: .linearGradient(Gradient(colors: [.white.opacity(0.9 * brillo * sin(k * .pi)), .clear]),
                                                        startPoint: CGPoint(x: x0, y: y0), endPoint: CGPoint(x: x0 + 46, y: y0 - 18)),
                               lineWidth: 1.3)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Luna creciente con halo en capas que respira; las nubes la velan
private struct Luna: View {
    let nubes: Double
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
            let pulso = 1 + 0.05 * sin(tl.date.timeIntervalSinceReferenceDate * 0.6)
            let tono = Color(red: 0.98, green: 0.93, blue: 0.80)
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(red: 0.70, green: 0.78, blue: 1).opacity(0.22), .clear],
                                             center: .center, startRadius: 0, endRadius: 150 * pulso))
                    .frame(width: 320, height: 320)
                Circle().fill(RadialGradient(colors: [tono.opacity(0.30), .clear], center: .center, startRadius: 10, endRadius: 60))
                    .frame(width: 130, height: 130)
                // creciente: disco menos otro disco corrido
                Circle()
                    .fill(LinearGradient(colors: [tono, Color(red: 0.95, green: 0.86, blue: 0.66)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 38, height: 38)
                    .mask {
                        ZStack {
                            Circle().frame(width: 38, height: 38)
                            Circle().frame(width: 34, height: 34).offset(x: 11, y: -7).blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .shadow(color: tono.opacity(0.7), radius: 8)
            }
            .opacity(1 - 0.55 * nubes)
        }
        .allowsHitTesting(false)
    }
}

/// Sol con bloom en capas y rayos suaves que giran muy lento; las nubes lo apagan
private struct Sol: View {
    let nubes: Double
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let calido = Color(red: 1, green: 0.80, blue: 0.40)
            ZStack {
                Circle().fill(RadialGradient(colors: [calido.opacity(0.45), Color(red: 1, green: 0.6, blue: 0.3).opacity(0.10), .clear],
                                             center: .center, startRadius: 0, endRadius: 190))
                    .frame(width: 400, height: 400)
                Circle()
                    .fill(AngularGradient(colors: Array(repeating: [calido.opacity(0.22), .clear], count: 9).flatMap { $0 },
                                          center: .center))
                    .frame(width: 300, height: 300)
                    .mask(RadialGradient(colors: [.black, .clear], center: .center, startRadius: 20, endRadius: 150))
                    .rotationEffect(.degrees(t * 2))
                Circle().fill(RadialGradient(colors: [.white, Color(red: 1, green: 0.93, blue: 0.70), calido.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: 34))
                    .frame(width: 68, height: 68)
            }
            .opacity(1 - 0.6 * nubes)
        }
        .allowsHitTesting(false)
    }
}

/// Nubes con volumen: dos capas (lejos más lenta y tenue), cada nube hecha de lóbulos con luz arriba
private struct NubesVolumen: View {
    let nubes: Double
    let noche: Bool
    let lluvia: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let n = Int((nubes * 7).rounded())
                guard n > 0 else { return }
                let luz: Color = noche ? Color(red: 0.62, green: 0.66, blue: 0.78) : .white
                let sombra: Color = lluvia ? Color(red: 0.35, green: 0.40, blue: 0.48) : noche ? Color(red: 0.30, green: 0.33, blue: 0.42) : Color(red: 0.72, green: 0.78, blue: 0.86)
                for capa in 0..<2 {
                    var c = ctx
                    c.addFilter(.blur(radius: capa == 0 ? 18 : 10))
                    for i in 0..<n {
                        let semilla = Double(i + capa * 11) * 1.618
                        let vel = (capa == 0 ? 3.0 : 7.0) + semilla.truncatingRemainder(dividingBy: 1) * 4
                        let ancho = size.width + 260
                        let x = (semilla * 137 + t * vel).truncatingRemainder(dividingBy: ancho) - 130
                        let y = size.height * (0.10 + 0.40 * (semilla * 0.37).truncatingRemainder(dividingBy: 1)) + Double(capa) * 18
                        let w = (capa == 0 ? 150 : 110) + (semilla * 41).truncatingRemainder(dividingBy: 60)
                        let op = (capa == 0 ? 0.16 : 0.24) * (0.5 + nubes)
                        for (dx, dy, k) in [(0.0, 0.0, 1.0), (w * 0.32, -w * 0.12, 0.75), (-w * 0.30, w * 0.02, 0.65), (w * 0.05, -w * 0.20, 0.6)] {
                            let r = CGRect(x: x + dx - w * k / 2, y: y + dy - w * k * 0.26, width: w * k, height: w * k * 0.52)
                            c.fill(Path(ellipseIn: r), with: .linearGradient(Gradient(colors: [luz.opacity(op), sombra.opacity(op * 0.8)]),
                                                                            startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY)))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
