import SwiftUI

// MARK: Respaldo 1.22.0 (2026-12-02, pedido del dueño)
// «Los bluetti que compré en imágenes, estilo lo que hicimos con los autos» · «algo animado que diga por qué ruta se está
// alimentando (como la app de Homey)» · tope de carga 80 % por defecto y «carga máxima» · programa de mantención.
// HA: ha_automations/respaldo_marbella.py (tope por la entrada AC del Apex, mantención cada 90 días).

/// Rendimiento: el iPad Pro 12,9" de 2019 (A12X, iPad8,5–8,8) de la pared y el modo de bajo consumo dibujan con menos cuadros
/// y sin desenfoques caros (2026-12-02, pedido del dueño: «versión optimizada pensando que es un iPad viejo»).
enum Rendimiento {
    static let liviano: Bool = {
        var s = utsname(); uname(&s)
        let m = withUnsafeBytes(of: &s.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let viejo = ["iPad8,", "iPad7,", "iPad6,", "iPad5,"].contains { m.hasPrefix($0) }
        return viejo || ProcessInfo.processInfo.isLowPowerModeEnabled
    }()
    /// intervalo mínimo entre cuadros de una animación continua
    static var cuadro: Double { liviano ? 1.0 / 12 : 1.0 / 30 }
    /// las animaciones de ambiente (cielo, lluvia, estrellas) a no más de 10 cuadros por segundo en un equipo liviano
    static func intervalo(_ x: Double) -> Double { liviano ? max(x, 1.0 / 10) : x }
}

// MARK: el equipo (estilo de la tarjeta del auto)

/// Foto del Apex 300 sobre la B500K (recortada, `Recursos/respaldo-recorte.png`) con la carga, los kWh y la marca del tope.
struct EquipoRespaldo: View {
    let r: Manifiesto.Respaldo
    let l: LecturaRespaldo
    let tope: Double
    let maxima: Bool

    @MainActor private static let foto: UIImage? = Bundle.main.url(forResource: "respaldo-recorte", withExtension: "png")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { UIImage(data: $0) }

    var body: some View {
        let c = l.estado.color
        HStack(spacing: 14) {
            Group {
                if let i = Self.foto { Image(uiImage: i).resizable().scaledToFit() }
                else { Image(systemName: "battery.100percent").resizable().scaledToFit().foregroundStyle(.secondary).padding(12) }
            }
            .frame(width: 96, height: 112)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Fmt.num(l.soc))").font(.system(size: 40, weight: .light, design: .rounded)).monospacedDigit()
                    Text("%").font(.title3).foregroundStyle(.secondary)
                    Text(Fmt.kwh(r.capacidad * l.soc / 100)).font(.title3.weight(.light)).foregroundStyle(.secondary).monospacedDigit()
                }
                BarraConTope(soc: l.soc, tope: maxima ? 100 : tope, color: c)
                HStack(spacing: 6) {
                    Pildora(texto: l.estado == .red ? "Con red" : l.estado == .bateria ? "En batería" : "Generador", color: c)
                    Text(maxima ? "carga máxima" : "tope \(Fmt.num(tope)) %").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RadialGradient(colors: [Color(red: 0.165, green: 0.165, blue: 0.2), Color(red: 0.078, green: 0.078, blue: 0.094)],
                                   center: UnitPoint(x: 0.3, y: 0.3), startRadius: 0, endRadius: 380),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Apex 300 y B500K, \(Fmt.num(l.soc)) por ciento, \(l.estado.titulo)")
    }
}

/// Barra de carga con una marca en el tope (80 %): lo que queda sobre la marca va en gris, la «reserva» de la carga máxima.
struct BarraConTope: View {
    let soc: Double, tope: Double, color: Color
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, w * CGFloat(min(1, max(0, soc / 100)))))
                if tope < 100 {
                    Rectangle().fill(Color.primary.opacity(0.7)).frame(width: 2, height: 12)
                        .offset(x: w * CGFloat(tope / 100) - 1)
                }
            }
        }
        .frame(height: 8)
    }
}

// MARK: flujo de la energía (propuesta A elegida por el dueño, 2026-12-02)

/// Por dónde se alimenta el departamento ahora, al estilo del flujo de energía de Homey: nodos redondos (foto del Apex + B500K con
/// su anillo de carga y del Q6; íconos de línea propios para la red, el generador y la casa), tubos curvos que no se cruzan y
/// cometas que corren en el sentido de la energía (más rápido con más W). Lo inactivo queda como guía punteada tenue.
/// Diseñado en un lienzo de 340 × 330 que se escala al ancho. Vive en su pestaña «Flujo» de Energía (aparte de Respaldo).
struct FlujoRespaldo: View {
    let l: LecturaRespaldo
    var autoW: Double = 0

    static let ambar = Color(red: 1, green: 0.773, blue: 0.239)
    private var bat: Color { EstadoRespaldo.red.color }
    private var gen: Color { EstadoRespaldo.generador.color }

    @MainActor private static let fotoApex = Bundle.main.url(forResource: "respaldo-recorte", withExtension: "png")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { UIImage(data: $0) }
    @MainActor private static let fotoAuto = Bundle.main.url(forResource: "q6-recorte", withExtension: "png")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { UIImage(data: $0) }

    /// curva muestreada (para poner los cometas por distancia, no por parámetro)
    struct Curva {
        let pts: [CGPoint]; let acum: [CGFloat]
        init(_ a: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ b: CGPoint) {
            var p: [CGPoint] = []
            for i in 0...48 {
                let t = CGFloat(i) / 48, u = 1 - t
                p.append(CGPoint(x: u*u*u*a.x + 3*u*u*t*c1.x + 3*u*t*t*c2.x + t*t*t*b.x,
                                 y: u*u*u*a.y + 3*u*u*t*c1.y + 3*u*t*t*c2.y + t*t*t*b.y))
            }
            pts = p
            var ac: [CGFloat] = [0]
            for i in 1..<p.count { ac.append(ac[i - 1] + hypot(p[i].x - p[i - 1].x, p[i].y - p[i - 1].y)) }
            acum = ac
        }
        var largo: CGFloat { acum.last ?? 0 }
        func punto(_ d: CGFloat) -> CGPoint {
            let d = min(max(d, 0), largo)
            var i = 1
            while i < acum.count - 1 && acum[i] < d { i += 1 }
            let f = (d - acum[i - 1]) / max(acum[i] - acum[i - 1], 0.001)
            return CGPoint(x: pts[i - 1].x + (pts[i].x - pts[i - 1].x) * f, y: pts[i - 1].y + (pts[i].y - pts[i - 1].y) * f)
        }
        func camino(_ k: CGFloat) -> Path {
            var c = Path(); c.move(to: pts[0].escala(k)); for q in pts.dropFirst() { c.addLine(to: q.escala(k)) }; return c
        }
    }
    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    static let redCasa = Curva(P(110, 82), P(112, 150), P(112, 200), P(110, 246))
    static let redAuto = Curva(P(88, 72), P(68, 92), P(54, 112), P(48, 138))
    static let redApex = Curva(P(136, 64), P(186, 84), P(222, 112), P(236, 142))
    static let genApex = Curva(P(262, 82), P(262, 100), P(262, 116), P(262, 134))
    static let apexCasa = Curva(P(230, 206), P(198, 238), P(170, 260), P(146, 272))

    private struct Tramo { let c: Curva; let on: Bool; let w: Double; let color: Color }
    private var enRed: Bool { l.estado == .red }
    private var tramos: [Tramo] {
        [Tramo(c: Self.redCasa, on: enRed, w: l.casa ?? l.salida, color: Self.ambar),
         Tramo(c: Self.redAuto, on: enRed && autoW > 50, w: autoW, color: Idioma.auto),
         Tramo(c: Self.redApex, on: enRed && l.entrada > 20, w: l.entrada, color: Self.ambar),
         Tramo(c: Self.genApex, on: l.estado == .generador, w: l.entrada, color: gen),
         Tramo(c: Self.apexCasa, on: !enRed, w: l.salida, color: bat)]
    }

    var body: some View {
        GeometryReader { g in
            let k = g.size.width / 340
            let t = tramos
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: Rendimiento.cuadro)) { tl in
                    Canvas { ctx, _ in
                        let s = tl.date.timeIntervalSinceReferenceDate
                        for x in t where !x.on {
                            ctx.stroke(x.c.camino(k), with: .color(Color.secondary.opacity(0.28)),
                                       style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
                        }
                        for x in t where x.on {
                            let c = x.c.camino(k)
                            ctx.stroke(c, with: .color(x.color.opacity(0.16)), style: StrokeStyle(lineWidth: 9 * k, lineCap: .round))
                            ctx.stroke(c, with: .color(x.color.opacity(0.55)), style: StrokeStyle(lineWidth: 1.8 * k, lineCap: .round))
                            // cometas: uno cada ~45 pt, 28–68 pt/s según los W (escala log)
                            let L = x.c.largo, v = 28 + 40 * min(1, log10(max(x.w, 10)) / 4)
                            let n = max(2, Int((L / 45).rounded()))
                            for i in 0..<n {
                                let base = (CGFloat(s * v) + CGFloat(i) / CGFloat(n) * L).truncatingRemainder(dividingBy: L)
                                for cola in 0..<5 {
                                    let q = x.c.punto(base - CGFloat(cola) * 4).escala(k)
                                    let r = (2.6 - CGFloat(cola) * 0.4) * k
                                    ctx.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r)),
                                             with: .color(x.color.opacity(cola == 0 ? 1 : 0.55 * (1 - Double(cola) * 0.2))))
                                }
                            }
                        }
                    }
                }
                nodos(k)
            }
        }
        .aspectRatio(340 / 330, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(texto)
    }

    @ViewBuilder private func nodos(_ k: CGFloat) -> some View {
        let red = enRed, genOn = l.estado == .generador, autoOn = red && autoW > 50
        let apexOn = !red || l.entrada > 20
        let casaColor = red ? Self.ambar : bat
        let redW = (l.casa ?? l.salida) + (l.entrada > 20 ? l.entrada : 0) + (autoOn ? autoW : 0)
        Group {
            circulo(28, red, Self.ambar) { IconoLinea(trazos: IconoLinea.torre).stroke(red ? Self.ambar : .secondary, style: Self.trazo(k)).frame(width: 24 * k, height: 24 * k) }
                .posicion(110, 54, k)
            etiqueta(red ? Fmt.watts(redW) : "sin red", fuerte: red).posicion(110, 14, k)
            circulo(28, genOn, gen) { IconoLinea(trazos: IconoLinea.generador).stroke(genOn ? gen : .secondary, style: Self.trazo(k)).frame(width: 24 * k, height: 24 * k) }
                .posicion(262, 54, k)
            etiqueta(genOn ? Fmt.watts(l.entrada) : "Generador", fuerte: genOn).posicion(262, 14, k)
            circulo(28, autoOn, Idioma.auto) { foto(Self.fotoAuto, 28 * 2 * 0.92 * k) }.posicion(44, 168, k)
            etiqueta(autoOn ? Fmt.watts(autoW) : "Auto", fuerte: autoOn).posicion(44, 214, k)
            // 1.25.0 (pedido del dueño: «los Apex cortados por el círculo»; propuesta B): ficha vertical con la forma del equipo,
            // la foto entera y la barra de carga abajo
            VStack(spacing: 5 * k) {
                foto(Self.fotoApex, 0).frame(width: 58 * k, height: 70 * k)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.25))
                    Capsule().fill(bat).frame(width: 50 * k * CGFloat(min(1, max(0.04, l.soc / 100))))
                }
                .frame(width: 50 * k, height: 5 * k)
            }
            .frame(width: 72 * k, height: 98 * k)
            .background(Color(red: 0.08, green: 0.08, blue: 0.09), in: RoundedRectangle(cornerRadius: 16 * k, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16 * k, style: .continuous)
                .strokeBorder(apexOn ? bat.opacity(0.9) : Color.secondary.opacity(0.35), lineWidth: (apexOn ? 1.6 : 1) * k))
            .background(apexOn ? RoundedRectangle(cornerRadius: 20 * k, style: .continuous).stroke(bat.opacity(0.14), lineWidth: 6 * k)
                .padding(-5 * k) : nil)
            .posicion(262, 176, k)
            etiqueta("\(Fmt.num(l.soc)) % · " + (red ? (l.entrada > 20 ? "carga \(Fmt.watts(l.entrada))" : "en espera") : "entrega \(Fmt.watts(l.salida))"),
                     fuerte: true).posicion(262, 240, k)
            circulo(34, true, casaColor) { IconoLinea(trazos: IconoLinea.casa).stroke(Color.primary, style: Self.trazo(k)).frame(width: 28 * k, height: 28 * k) }
                .posicion(110, 282, k)
            etiqueta(Fmt.watts(l.casa ?? l.salida), fuerte: true).posicion(110, 326, k)
        }
    }

    private static func trazo(_ k: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: 1.7 * k, lineCap: .round, lineJoin: .round) }

    private func circulo<C: View>(_ r: CGFloat, _ on: Bool, _ color: Color, @ViewBuilder _ c: () -> C) -> some View {
        NodoFlujo(r: r, on: on, color: color, contenido: AnyView(c()))
    }

    private func foto(_ i: UIImage?, _ lado: CGFloat) -> some View {
        Group { if let i { Image(uiImage: i).resizable().scaledToFit() } else { Color.clear } }
            .frame(width: lado > 0 ? lado : nil, height: lado > 0 ? lado : nil)
    }

    private func etiqueta(_ t: String, fuerte: Bool) -> some View {
        Text(t).font(.caption.weight(fuerte ? .semibold : .regular)).monospacedDigit()
            .foregroundStyle(fuerte ? .primary : .secondary).lineLimit(1).fixedSize()
    }

    private var texto: String {
        switch l.estado {
        case .red: return "La casa se alimenta de la red" + (l.entrada > 20 ? "; el Apex está cargando" : "")
        case .bateria: return "Corte de luz: la casa se alimenta del Apex"
        case .generador: return "El generador carga el Apex y el Apex alimenta la casa"
        }
    }
}

/// nodo redondo del flujo: fondo opaco, borde y halo del color si está activo
private struct NodoFlujo: View {
    let r: CGFloat, on: Bool, color: Color, contenido: AnyView
    @Environment(\.escalaFlujo) private var k
    var body: some View {
        ZStack {
            if on { Circle().stroke(color.opacity(0.14), lineWidth: 6 * k).frame(width: (r + 5) * 2 * k, height: (r + 5) * 2 * k) }
            Circle().fill(Color(red: 0.08, green: 0.08, blue: 0.09))
            Circle().strokeBorder(on ? color.opacity(0.9) : Color.secondary.opacity(0.35), lineWidth: (on ? 1.6 : 1) * k)
            contenido.clipShape(Circle())
        }
        .frame(width: r * 2 * k, height: r * 2 * k)
        .fixedSize()
    }
}

private struct EscalaFlujo: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues { var escalaFlujo: CGFloat { get { self[EscalaFlujo.self] } set { self[EscalaFlujo.self] = newValue } } }

private extension View {
    /// centra la vista en (x, y) del lienzo 340 × 330 escalado por k
    func posicion(_ x: CGFloat, _ y: CGFloat, _ k: CGFloat) -> some View {
        environment(\.escalaFlujo, k).position(x: x * k, y: y * k)
    }
}

private extension CGPoint { func escala(_ k: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) } }

/// íconos de línea propios (24 × 24): polilíneas
struct IconoLinea: Shape {
    let trazos: [[CGPoint]]
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 24
        var p = Path()
        for t in trazos { guard let f = t.first else { continue }
            p.move(to: CGPoint(x: r.minX + f.x * k, y: r.minY + f.y * k))
            for q in t.dropFirst() { p.addLine(to: CGPoint(x: r.minX + q.x * k, y: r.minY + q.y * k)) } }
        return p
    }
    private static func L(_ xs: CGFloat...) -> [CGPoint] { stride(from: 0, to: xs.count - 1, by: 2).map { CGPoint(x: xs[$0], y: xs[$0 + 1]) } }
    /// torre de alta tensión (la red)
    static let torre = [L(12, 2.5, 7.5, 21.5), L(12, 2.5, 16.5, 21.5), L(5, 7, 19, 7), L(6.2, 11.5, 17.8, 11.5), L(8.3, 16.5, 15.7, 16.5),
                        L(9, 7, 15, 11.5), L(15, 7, 9, 11.5)]
    static let generador = [L(4, 8, 20, 8, 20, 18, 4, 18, 4, 8), L(7, 18, 7, 20), L(17, 18, 17, 20), L(8, 8, 8, 5, 12, 5, 12, 8),
                            L(13.5, 10.5, 11, 13.5, 14, 13.5, 11.5, 16.5)]
    static let casa = [L(3.5, 11, 12, 4, 20.5, 11), L(5.5, 9.5, 5.5, 20, 18.5, 20, 18.5, 9.5), L(10, 20, 10, 15, 14, 15, 14, 20)]
}

// MARK: carga: tope y carga máxima

struct CargaRespaldo: View {
    @Environment(Casa.self) private var casa
    let r: Manifiesto.Respaldo
    let previa: Bool

    var body: some View {
        let tope = r.limite.flatMap { casa.e($0)?.numero } ?? 80
        let maxima = r.carga_max.flatMap { casa.e($0)?.estado } == "on"
        let entrada = r.entrada_ac.flatMap { casa.e($0)?.estado }
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label { Text("Carga máxima (100 %)").font(.subheadline.weight(.semibold)) } icon: { Icono(nombre: "mdi:battery-charging-100", tam: 18) }
                    Spacer()
                    Toggle("", isOn: Binding(get: { maxima }, set: { v in
                        guard let e = r.carga_max else { return }
                        casa.servicio("input_boolean", v ? "turn_on" : "turn_off", entidad: e)
                    })).labelsHidden().disabled(previa || r.carga_max == nil)
                }
                Text(maxima ? "Carga hasta 100 % para estar preparado (temporal: apágalo después para cuidar la batería)."
                            : "Se mantiene al \(Fmt.num(tope)) % para cuidar la batería: se usa pocas veces al año. Con el generador también corta en \(Fmt.num(tope)) %.")
                    .font(.caption).foregroundStyle(.secondary)
                if let lim = r.limite, !maxima, let e = casa.e(lim), let v = e.numero {
                    HStack {
                        Label { Text("Tope de carga") } icon: { Icono(nombre: "mdi:battery-80", tam: 18) }
                        Spacer()
                        Paso(valor: v, paso: 5, unidad: " %", minimo: 50, maximo: 100) { nv in
                            casa.servicio("input_number", "set_value", entidad: lim, datos: ["value": nv])
                        }
                    }
                }
                if let entrada, !previa {
                    Text(entrada == "on" ? "Entrada AC del Apex: cargando o en espera" : "Entrada AC del Apex: pausada (llegó al tope)")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }
}

// MARK: mantención

struct MantencionRespaldo: View {
    @Environment(Casa.self) private var casa
    let r: Manifiesto.Respaldo
    let previa: Bool
    @State private var confirmar = false

    var body: some View {
        let etapa = r.mantencion.flatMap { casa.e($0)?.estado } ?? "Normal"
        let ultimo = r.ultimo_ciclo.flatMap { casa.e($0)?.attrs["timestamp"] as? NSNumber }.map { Date(timeIntervalSince1970: $0.doubleValue) }
            .flatMap { $0.timeIntervalSince1970 > 86400 ? $0 : nil }
        let dias = r.mant_dias ?? 90
        let proximo = ultimo.map { $0.addingTimeInterval(dias * 86400) }
        let enCurso = etapa != "Normal"
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Icono(nombre: "mdi:battery-sync", tam: 18).foregroundStyle(enCurso ? Color.hogar("blue") : .secondary)
                        .frame(width: 34, height: 34).background((enCurso ? Color.hogar("blue") : .secondary).opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(enCurso ? "Mantención · \(etapa)" : "Mantención de la batería").font(.subheadline.weight(.semibold))
                        Text(enCurso ? textoEtapa(etapa) :
                                (ultimo.map { "Último ciclo \(Fmt.hace($0)) · próximo \(proximo.map { $0.formatted(.dateTime.day().month(.abbreviated)) } ?? "–")" }
                                 ?? "Un ciclo completo cada \(Int(dias)) días (manual del Apex): aún no hay ninguno"))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                Button { confirmar = true } label: {
                    Label(enCurso ? "Cancelar la mantención" : "Hacer el ciclo ahora", systemImage: enCurso ? "xmark.circle" : "arrow.triangle.2.circlepath")
                        .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .botonVidrio().tint(enCurso ? .hogar("red") : .hogar("blue")).disabled(previa || r.mantencion == nil)
            }
        }
        .confirmationDialog(enCurso ? "¿Cancelar la mantención?" : "¿Hacer el ciclo de mantención?", isPresented: $confirmar, titleVisibility: .visible) {
            Button(enCurso ? "Cancelar la mantención" : "Empezar") {
                guard let e = r.mantencion else { return }
                casa.servicio("input_select", "select_option", entidad: e, datos: ["option": enCurso ? "Normal" : "Cargando a 100 %"])
            }
            Button("Volver", role: .cancel) {}
        } message: {
            Text(enCurso ? "Vuelve a cargar hasta el tope de siempre."
                         : "Carga a 100 %, después descarga despacio hasta \(Int(r.mant_piso ?? 30)) % (varios días, solo con el switch y el AP de la bodega) y vuelve al tope. Si se corta la luz en medio, se detiene y recarga.")
        }
    }

    private func textoEtapa(_ e: String) -> String {
        switch e {
        case "Cargando a 100 %": return "Cargando hasta 100 %"
        case "Descargando": return "Descargando despacio hasta \(Int(r.mant_piso ?? 30)) % (entrada AC apagada)"
        case "Recargando": return "Recargando hasta el tope"
        default: return e
        }
    }
}
