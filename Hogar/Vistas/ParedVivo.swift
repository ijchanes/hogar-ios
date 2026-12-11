import CoreLocation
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
            .strokeBorder(nivel.color, lineWidth: nivel == .bien ? 12 : 18)   // 1.60.1 (dueño: «más grueso, no se nota»): 4/7 → 12/18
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
        case .bien: noche ? 0.2 : 0.35
        case .atencion: noche ? 0.6 : 0.9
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
            ctx.fill(fondo, with: .color(.primary.opacity(h == horaActual ? 0.16 : 0.07)))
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
            ctx.stroke(Path { $0.move(to: p0); $0.addLine(to: p1) }, with: .color(.primary.opacity(0.5)), lineWidth: 2)
        }
    }
}

// MARK: - Fase 2 (1.58.0)

/// Cuadro vivo (idea 4): fotos «este día otros años» de Immich que el servicio cuadro-vivo (stacks/hogar-push) deja cada día
/// en /media/cuadro de HA. Se leen por HA (browse + URL firmada): la app no conoce Immich.
extension Casa {
    /// `fecha`: día de la foto si el archivo se llama AAAA-MM-DD_… (cuadro-vivo desde el 10-dic); antes, solo el año
    struct FotoCuadro: Identifiable, Hashable { let id: String; let anio: String; let fecha: Date? }

    func fotosCuadro() async -> [FotoCuadro] {
        guard let c = await conexionLista() else { return [] }
        let r = try? await c.comando(["type": "media_source/browse_media",
                                      "media_content_id": "media-source://media_source/local/cuadro"])
        let hijos = ((r as? [String: Any])?["children"] as? [[String: Any]]) ?? []
        return hijos.compactMap { h in
            guard let id = h["media_content_id"] as? String, let t = h["title"] as? String, t.hasSuffix(".jpg") else { return nil }
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
            return FotoCuadro(id: id, anio: String(t.prefix(4)), fecha: f.date(from: String(t.prefix(10))))
        }
    }

    func urlFoto(_ id: String) async -> String? {
        guard let c = await conexionLista() else { return nil }
        let r = try? await c.comando(["type": "media_source/resolve_media", "media_content_id": id, "expires": 3600])
        return (r as? [String: Any])?["url"] as? String
    }
}

/// Reposo «cuadro»: una foto a pantalla completa que cambia cada minuto (fundido lento); abajo, sobrio, la hora, afuera,
/// la fecha de la foto (día, mes y año; 1.66.1) y —si hay— una sola cápsula de Atención. Sin fotos hoy, cae al plano.
/// Deslizar a los lados avanza o retrocede la foto (1.66.1, dueño); tocar despierta la pantalla (PanelPared).
struct ReposoCuadro: View {
    @Environment(Casa.self) private var casa
    @State private var fotos: [Casa.FotoCuadro] = []
    @State private var i = 0
    @State private var imagen: UIImage?
    @State private var cargado = false
    @State private var leida = Date.distantPast
    @State private var fallos = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let imagen {
                // la foto va DENTRO de un rectángulo del tamaño de la pantalla: con scaledToFill suelto el ZStack crecía y
                // la franja de abajo quedaba fuera de la pantalla
                Color.clear
                    .overlay { Image(uiImage: imagen).resizable().scaledToFill() }
                    .clipped().ignoresSafeArea()
                    .id(i).transition(.opacity)
                    .overlay(alignment: .bottom) {   // velo para que la franja se lea sobre cualquier foto
                        LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                            .ignoresSafeArea()
                    }
                    .opacity(ControlPared.shared.esNoche ? 0.55 : 0.9)
            } else if cargado && fotos.isEmpty {
                ReposoPlano()
            }
            if imagen != nil { franja }
        }
        .animation(.easeInOut(duration: 2.5), value: i)
        .contentShape(Rectangle())
        // 1.66.1: deslizar a la izquierda = la siguiente, a la derecha = la anterior; el toque sigue despertando (PanelPared)
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            let dx = v.translation.width
            guard abs(dx) > 60, abs(dx) > abs(v.translation.height), !fotos.isEmpty else { return }
            i += dx < 0 ? 1 : -1
        })
        .task(id: i) {
            // 1.63.0 (8-dic, «el iPad queda en loop de la misma foto»): si una no carga, la siguiente en 2 s; con 2 fallos
            // seguidos o cada hora, se vuelve a leer la lista. 1.66.1: una vuelta por foto (`task(id: i)`): deslizar
            // cambia `i`, cancela la espera y carga esa foto al tiro.
            if fotos.isEmpty || fallos >= 2 || Date.now.timeIntervalSince(leida) > 3600 {
                fotos = await casa.fotosCuadro().shuffled()
                leida = .now; fallos = 0; cargado = true
                if fotos.isEmpty {
                    imagen = nil
                    try? await Task.sleep(for: .seconds(300))
                    if !Task.isCancelled { i += 1 }
                    return
                }
            }
            if let u = await casa.urlFoto(foto.id), let d = await casa.datos(u), let img = UIImage(data: d) {
                guard !Task.isCancelled else { return }
                imagen = img; fallos = 0
                try? await Task.sleep(for: .seconds(60))
            } else {
                fallos += 1
                try? await Task.sleep(for: .seconds(2))
            }
            if !Task.isCancelled { i += 1 }
        }
    }

    /// la foto de turno (`i` puede ser negativo al retroceder)
    private var foto: Casa.FotoCuadro { fotos[((i % fotos.count) + fotos.count) % fotos.count] }

    private var fechaFoto: String {
        guard let f = foto.fecha else { return foto.anio }
        return f.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "es_CL")))
    }

    private var franja: some View {
        TimelineView(.periodic(from: .now, by: 20)) { t in
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Fmt.hora24(t.date)).font(.system(size: 72, weight: .thin, design: .rounded)).monospacedDigit()
                    if let w = casa.e(casa.manifiesto?.resumen.clima) {
                        Text("\(Fmt.grados(w.num("temperature"))) afuera").font(.title3).foregroundStyle(.white.opacity(0.75))
                    }
                }
                Spacer()
                if let a = casa.lineas(Dinamica.atencion).first {
                    capsula(a, color: Color.hogar("amber"))
                }
                if !fotos.isEmpty { capsula(fechaFoto, color: .white) }
            }
            .padding(.horizontal, 44).padding(.bottom, 34)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .foregroundStyle(.white)
        }
    }

    private func capsula(_ t: String, color: Color) -> some View {
        Text(t).font(.title3.weight(.medium)).lineLimit(1)
            .padding(.horizontal, 16).frame(minHeight: 44)
            .background(color.opacity(0.22), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.35)))
    }
}

/// Llegadas (idea 8): alguien de la familia a ≤ 25 km que se viene acercando. Muestrea las coordenadas de person.* cada
/// 30 s; «se acerca» = bajó ≥ 0,5 km respecto de una lectura de hace 3–20 min. Minutos ≈ km a 45 km/h (ciudad + autopista).
/// Se va sola al llegar (person en home) o si deja de acercarse.
@MainActor @Observable
final class Llegadas {
    static let shared = Llegadas()
    struct Llegada: Identifiable, Equatable { let id: String; let nombre: String; let km: Double; var minutos: Int { max(1, Int((km / 45 * 60).rounded())) } }
    private(set) var ahora: [Llegada] = []
    @ObservationIgnored private var lecturas: [String: [(Date, Double)]] = [:]
    @ObservationIgnored private var corriendo = false

    func vigilar(_ casa: Casa) async {
        guard !corriendo else { return }
        corriendo = true; defer { corriendo = false }
        while !Task.isCancelled {
            muestrear(casa)
            try? await Task.sleep(for: .seconds(30))
        }
    }

    private func muestrear(_ casa: Casa) {
        // DEBUG (capturas): `-llegadaDebug Antonia` muestra una llegada a 9 km
        if let n = UserDefaults.standard.string(forKey: "llegadaDebug") {
            ahora = [Llegada(id: "person.\(n.lowercased())", nombre: n, km: 9)]; return
        }
        guard let z = casa.e("zone.home"), let hl = z.num("latitude"), let hn = z.num("longitude") else { return }
        let casaPos = CLLocation(latitude: hl, longitude: hn)
        var nuevas: [Llegada] = []
        for p in Cabecera.familia {
            guard let id = p.s("entidad"), let e = casa.e(id) else { continue }
            guard e.estado != "home", let la = e.num("latitude"), let lo = e.num("longitude") else { lecturas[id] = nil; continue }
            let km = CLLocation(latitude: la, longitude: lo).distance(from: casaPos) / 1000
            var xs = (lecturas[id] ?? []).filter { $0.0 > .now.addingTimeInterval(-20 * 60) }
            if xs.last?.1 != km { xs.append((.now, km)) }
            lecturas[id] = xs
            let antes = xs.last { $0.0 < .now.addingTimeInterval(-3 * 60) }
            if km <= 25, let antes, antes.1 - km >= 0.5 {
                nuevas.append(Llegada(id: id, nombre: p.s("nombre") ?? "", km: km))
            }
        }
        if nuevas != ahora { ahora = nuevas.sorted { $0.km < $1.km } }
    }
}

/// Tarjeta de llegada: cara, nombre, minutos y una barra de 25 km → casa. Va abajo al centro, despierta o en reposo.
struct LlegadasPared: View {
    @Environment(Casa.self) private var casa
    private let llegadas = Llegadas.shared

    var body: some View {
        HStack(spacing: 16) {
            ForEach(llegadas.ahora) { l in tarjeta(l) }
        }
        .padding(.bottom, 110)   // sobre el dock
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.spring(duration: 0.5), value: llegadas.ahora)
        .allowsHitTesting(false)
        .task { await llegadas.vigilar(casa) }
    }

    private func tarjeta(_ l: Llegadas.Llegada) -> some View {
        HStack(spacing: 16) {
            Group {
                if let f = casa.e(l.id)?.texto("entity_picture") { ImagenHA(ruta: f) }
                else { Color.hogar("indigo") }
            }
            .frame(width: 64, height: 64).clipShape(Circle())
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(l.nombre).font(.title2.weight(.semibold))
                    Text("≈ \(l.minutos) min").font(.title2).monospacedDigit().foregroundStyle(Color.hogar("green"))
                }
                GeometryReader { g in   // 25 km a la izquierda, la casa a la derecha
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.15))
                        Capsule().fill(Color.hogar("green")).frame(width: g.size.width * max(0.04, 1 - l.km / 25))
                    }
                }
                .frame(width: 220, height: 8)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .foregroundStyle(.white)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - iPhone (pedido del dueño 7-dic: lo que sirva fuera de la pared, también en el iPhone)

/// Inicio del iPhone, junto a Atención: una cápsula por quien viene llegando (cara, nombre, minutos y barra).
struct LlegadasInicio: View {
    @Environment(Casa.self) private var casa
    private let llegadas = Llegadas.shared

    var body: some View {
        VStack(spacing: 8) {
            ForEach(llegadas.ahora) { l in
                HStack(spacing: 12) {
                    Group {
                        if let f = casa.e(l.id)?.texto("entity_picture") { ImagenHA(ruta: f) } else { Color.hogar("indigo") }
                    }
                    .frame(width: 34, height: 34).clipShape(Circle())
                    Text(l.nombre).font(.headline)
                    Capsule().fill(Color.primary.opacity(0.1)).frame(height: 6)
                        .overlay(alignment: .leading) {
                            GeometryReader { g in Capsule().fill(Color.hogar("green")).frame(width: g.size.width * max(0.04, 1 - l.km / 25)) }
                        }
                    Text("≈ \(l.minutos) min").font(.headline).monospacedDigit().foregroundStyle(Color.hogar("green"))
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.hogar("green").opacity(0.12), in: Capsule())
            }
        }
        .animation(.spring(duration: 0.5), value: llegadas.ahora)
        .task { await llegadas.vigilar(casa) }
    }
}


// MARK: - Bitácora de Marbella (idea 14, 1.59.0)

/// Lo que pasó mientras la casa estuvo Cerrada: se muestra el primer día después de abrirla (casa_modo deja de ser
/// «Cerrada» hace < 24 h). Datos de HA Marbella: UPS del closet (cortes = pasar a «OB»), humedad promedio (máx.), energía
/// del deshumidificador y aperturas de la puerta principal. En el iPhone (Inicio) y en la pared (columna de avisos).
struct BitacoraCerrada: View {
    @Environment(Casa.self) private var casa
    @State private var datos: Datos?

    struct Datos: Equatable {
        let desde: Date, hasta: Date
        let cortes: Int?, humedadMax: Double?, humedadHoy: Double?, deshumKwh: Double?, puerta: Int?
        var dias: Int { max(1, Int((hasta.timeIntervalSince(desde) / 86400).rounded())) }
    }

    static let modo = "input_select.casa_modo"
    static let ups = "sensor.qnapups_status_data_2"
    static let humedad = "sensor.hogar_humedad_promedio"
    static let deshum = "sensor.deshumificador_energy"
    static let puerta = "binary_sensor.hall_acceso_puerta_principal_door"

    var body: some View {
        Group {
            if let d = datos {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Icono(nombre: "mdi:book-clock-outline", tam: 22).foregroundStyle(Color.hogar("indigo"))
                        Text("Mientras estuvo cerrada").font(.title3.bold())
                        Spacer()
                        Text("\(d.dias) d").font(.headline).monospacedDigit().foregroundStyle(.secondary)
                    }
                    GrillaFichas {
                        if let c = d.cortes {
                            Ficha(icono: c == 0 ? "mdi:flash" : "mdi:flash-alert", valor: c == 0 ? "Sin cortes" : "\(c)",
                                  etiqueta: c == 1 ? "corte de luz" : (c == 0 ? "de luz" : "cortes de luz"),
                                  color: c == 0 ? .hogar("green") : .hogar("red"))
                        }
                        if let h = d.humedadMax {
                            Ficha(icono: "mdi:water-percent", valor: "\(Int(h.rounded())) %",
                                  etiqueta: d.humedadHoy.map { "máx. · hoy \(Int($0.rounded())) %" } ?? "humedad máx.",
                                  color: h >= 70 ? .hogar("amber") : .hogar("blue"))
                        }
                        if let k = d.deshumKwh {
                            Ficha(icono: "mdi:air-humidifier", valor: Fmt.kwh(k), etiqueta: "deshumidificador", color: .hogar("cyan"))
                        }
                        if let p = d.puerta {
                            Ficha(icono: p == 0 ? "mdi:door-closed-lock" : "mdi:door-open", valor: p == 0 ? "Nadie" : "\(p)",
                                  etiqueta: p == 0 ? "abrió la puerta" : (p == 1 ? "vez se abrió" : "veces se abrió"),
                                  color: p == 0 ? .hogar("green") : .hogar("amber"))
                        }
                    }
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                Color.clear.frame(height: 0)   // sin esto la vista queda vacía y SwiftUI nunca corre el .task
            }
        }
        .task(id: casa.e(Self.modo)?.estado) { await cargar() }
    }

    private func cargar() async {
        guard casa.sitio.id == "marbella", let m = casa.e(Self.modo) else { datos = nil; return }
        let debug = UserDefaults.standard.bool(forKey: "bitacoraDebug")   // DEBUG: muestra el cierre en curso
        // recién abierta (< 24 h) o, en depuración, el cierre de ahora
        guard debug || (m.estado != "Cerrada" && m.cambio > .now.addingTimeInterval(-86400)) else { datos = nil; return }
        let estados = await cambios(Self.modo, dias: 120)
        // el último tramo «Cerrada»: desde que pasó a Cerrada hasta que dejó de estarlo (o ahora)
        guard let i = estados.lastIndex(where: { $0.1 == "Cerrada" }) else { datos = nil; return }
        // un reinicio de HA o un corte deja filas «unavailable» o repite «Cerrada»: el cierre empieza en la primera de la racha
        var j = i
        while j > 0, ["Cerrada", "unavailable", "unknown"].contains(estados[j - 1].1) { j -= 1 }
        while j < i, estados[j].1 != "Cerrada" { j += 1 }
        let desde = estados[j].0
        let hasta = i + 1 < estados.count ? estados[i + 1].0 : Date()
        guard hasta.timeIntervalSince(desde) > 6 * 3600 else { datos = nil; return }   // un cierre de horas no amerita bitácora
        let dias = hasta.timeIntervalSince(desde) / 86400 + 1
        async let ups = cambios(Self.ups, dias: dias, desde: desde, hasta: hasta)
        async let pta = cambios(Self.puerta, dias: dias, desde: desde, hasta: hasta)
        async let hum = casa.estadisticas([Self.humedad], desde: desde, periodo: "day", tipo: "max", crudo: true)
        async let ene = casa.estadisticas([Self.deshum], desde: desde, periodo: "hour", tipo: "change", crudo: true)
        let (u, p, h, e) = await (ups, pta, hum, ene)
        let cortes = casa.e(Self.ups) == nil ? nil : u.filter { $0.1.hasPrefix("OB") }.count
        let hMax = h[Self.humedad]?.filter { $0.t < hasta }.map(\.v).max()
        let kwh = e[Self.deshum].map { $0.filter { $0.t < hasta }.reduce(0) { $0 + max(0, $1.v) } }
        let puerta = casa.e(Self.puerta) == nil ? nil : p.filter { $0.1 == "on" }.count
        datos = Datos(desde: desde, hasta: hasta, cortes: cortes, humedadMax: hMax, humedadHoy: casa.e(Self.humedad)?.numero,
                      deshumKwh: kwh, puerta: puerta)
    }

    /// Cambios de estado de `id` entre `desde` y `hasta` (solo cambios: pocas filas aunque sean meses).
    private func cambios(_ id: String, dias: Double, desde: Date? = nil, hasta: Date? = nil) async -> [(Date, String)] {
        guard let c = await casa.conexionLista() else { return [] }
        let f = ISO8601DateFormatter()
        var msg: [String: Any] = ["type": "history/history_during_period", "entity_ids": [id], "minimal_response": true,
                                  "no_attributes": true, "significant_changes_only": true,
                                  "start_time": f.string(from: desde ?? Date().addingTimeInterval(-dias * 86400))]
        if let hasta { msg["end_time"] = f.string(from: hasta) }
        let r = try? await c.comando(msg)
        let filas = ((r as? [String: Any])?[id] as? [[String: Any]]) ?? []
        return filas.map { (Date(timeIntervalSince1970: ($0["lc"] as? Double) ?? ($0["lu"] as? Double) ?? 0), $0["s"] as? String ?? "") }
    }
}
