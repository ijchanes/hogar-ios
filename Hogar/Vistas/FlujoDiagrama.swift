import SwiftUI

// MARK: Flujo de la energía 1.26.0 (2026-12-02, pedido del dueño)
// «En flujo deja todos iguales en tamaño, auto debe tener su carga y animar si está cargando; ordena los círculos (se corta el texto
// de Apex) para que quede profesional; repliquemos esta estructura en Terralta: empalme (red), Depto, Bodega/cargador» + U1: tarjeta
// «Ahora» arriba del Depto en los dos sitios. Propuestas: artifact «Flujo y luces · propuestas».

/// Diagrama de flujo genérico en un lienzo de 340 × alto: nodos redondos iguales (radio 28) con ícono de línea o foto, anillo
/// opcional (carga), nombre y cifra en dos líneas al lado que no cruza ninguna línea, y tramos curvos con cometas que corren en el
/// sentido de la energía (más rápido con más W). Lo inactivo, punteado tenue.
struct DiagramaFlujo: View {
    enum Lado { case arriba, abajo, izquierda }
    struct Nodo: Identifiable {
        let id: String
        let x, y: CGFloat
        var icono: [[CGPoint]]? = nil
        var foto: UIImage? = nil
        let on: Bool
        let color: Color
        var anillo: (Double, Color)? = nil
        let nombre: String
        var cifra: String? = nil
        var lado: Lado = .abajo
    }
    struct Tramo { let c: Curva; let on: Bool; let w: Double; let color: Color
                   /// 1.27.2: conectado pero sin flujo (el Wallbox sin cargar): línea continua sin cometas
                   var quieto = false }

    let nodos: [Nodo]
    let tramos: [Tramo]
    var alto: CGFloat = 340
    /// 1.54.0: nodos que se tocan (el Empalme abre su hoja)
    var alTocar: [String: () -> Void] = [:]
    /// margen sobre la fila de arriba: las etiquetas de los nodos superiores no tocan el título de la tarjeta
    var arriba: CGFloat = 20

    var body: some View {
        GeometryReader { g in
            let k = g.size.width / 340
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: Rendimiento.cuadro)) { tl in
                    Canvas { ctx, _ in
                        ctx.translateBy(x: 0, y: arriba * k)
                        let s = tl.date.timeIntervalSinceReferenceDate
                        for x in tramos where !x.on {
                            ctx.stroke(x.c.camino(k), with: .color(Color.secondary.opacity(0.28)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
                        }
                        for x in tramos where x.on {
                            let c = x.c.camino(k)
                            ctx.stroke(c, with: .color(x.color.opacity(0.16)), style: StrokeStyle(lineWidth: 9 * k, lineCap: .round))
                            ctx.stroke(c, with: .color(x.color.opacity(0.55)), style: StrokeStyle(lineWidth: 1.8 * k, lineCap: .round))
                            if x.quieto { continue }
                            let L = x.c.largo, v = 28 + 40 * min(1, log10(max(x.w, 10)) / 4)
                            let n = max(2, Int((L / 45).rounded()))
                            for i in 0..<n {
                                let base = (CGFloat(s * v) + CGFloat(i) / CGFloat(n) * L).truncatingRemainder(dividingBy: L)
                                for cola in 0..<5 {
                                    let q = x.c.punto(base - CGFloat(cola) * 4)
                                    let r = (2.6 - CGFloat(cola) * 0.4) * k
                                    ctx.fill(Path(ellipseIn: CGRect(x: q.x * k - r, y: q.y * k - r, width: 2 * r, height: 2 * r)),
                                             with: .color(x.color.opacity(cola == 0 ? 1 : 0.55 * (1 - Double(cola) * 0.2))))
                                }
                            }
                        }
                    }
                }
                ForEach(nodos) { n in
                    if let f = alTocar[n.id] {
                        circulo(n, k).contentShape(Circle()).onTapGesture(perform: f)
                            .accessibilityAddTraits(.isButton).accessibilityLabel(n.nombre)
                            .position(x: n.x * k, y: (n.y + arriba) * k)
                    } else {
                        circulo(n, k).position(x: n.x * k, y: (n.y + arriba) * k)
                    }
                    etiqueta(n, k)
                }
            }
        }
        .aspectRatio(340 / (alto + arriba), contentMode: .fit)
        // 1.27.0 (iPad de la pared: el lienzo escalaba al ancho completo y los nodos de abajo quedaban fuera de la pantalla)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    private func circulo(_ n: Nodo, _ k: CGFloat) -> some View {
        ZStack {
            if n.on { Circle().stroke(n.color.opacity(0.14), lineWidth: 6 * k).frame(width: 66 * k, height: 66 * k) }
            Circle().fill(Color(red: 0.08, green: 0.08, blue: 0.09)).frame(width: 56 * k, height: 56 * k)
            if n.anillo == nil {
                Circle().strokeBorder(n.on ? n.color.opacity(0.9) : Color.secondary.opacity(0.35), lineWidth: (n.on ? 1.6 : 1) * k)
                    .frame(width: 56 * k, height: 56 * k)
            }
            if let f = n.foto {
                Image(uiImage: f).resizable().scaledToFit().frame(width: 48 * k, height: 48 * k).clipShape(Circle())
            } else if let ic = n.icono {
                IconoLinea(trazos: ic).stroke(n.on ? (n.color == .primary ? Color.primary : n.color) : Color.secondary,
                                              style: StrokeStyle(lineWidth: 1.7 * k, lineCap: .round, lineJoin: .round))
                    .frame(width: 24 * k, height: 24 * k)
            }
            // 1.27.0 (opción B del dueño: «para no usar tanto espacio»): el anillo ES el borde del círculo, sin separación
            if let (v, c) = n.anillo {
                Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 3.2 * k).frame(width: 54.4 * k, height: 54.4 * k)
                Circle().trim(from: 0, to: CGFloat(min(1, max(0, v / 100))))
                    .stroke(c, style: StrokeStyle(lineWidth: 3.2 * k, lineCap: .round)).rotationEffect(.degrees(-90))
                    .frame(width: 54.4 * k, height: 54.4 * k)
            }
        }
    }

    @ViewBuilder private func etiqueta(_ n: Nodo, _ k: CGFloat) -> some View {
        let t = VStack(alignment: n.lado == .izquierda ? .trailing : .center, spacing: 1) {
            Text(n.nombre).font(.caption2).foregroundStyle(.secondary)
            if let c = n.cifra { Text(c).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(n.on ? .primary : .secondary) }
        }
        .lineLimit(1).fixedSize()
        switch n.lado {
        case .arriba: t.position(x: n.x * k, y: (n.y + arriba - 52) * k)
        case .abajo: t.position(x: n.x * k, y: (n.y + arriba + 54) * k)
        case .izquierda: t.frame(width: 140 * k, alignment: .trailing).position(x: (n.x - 40 - 70) * k, y: (n.y + arriba) * k)
        }
    }
}

/// curva muestreada (los cometas van por distancia, no por parámetro)
struct Curva {
    let pts: [CGPoint]; let acum: [CGFloat]
    init(_ a: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ b: CGPoint) {
        var p: [CGPoint] = []
        for i in 0...48 {
            let t = CGFloat(i) / 48, u = 1 - t
            p.append(CGPoint(x: u*u*u*a.x + 3*u*u*t*c1.x + 3*u*t*t*c2.x + t*t*t*b.x, y: u*u*u*a.y + 3*u*u*t*c1.y + 3*u*t*t*c2.y + t*t*t*b.y))
        }
        pts = p
        var ac: [CGFloat] = [0]
        for i in 1..<p.count { ac.append(ac[i - 1] + hypot(p[i].x - p[i - 1].x, p[i].y - p[i - 1].y)) }
        acum = ac
    }
    /// recta
    init(_ a: CGPoint, _ b: CGPoint) {
        self.init(a, CGPoint(x: a.x + (b.x - a.x) / 3, y: a.y + (b.y - a.y) / 3), CGPoint(x: a.x + 2 * (b.x - a.x) / 3, y: a.y + 2 * (b.y - a.y) / 3), b)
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
        var c = Path(); c.move(to: CGPoint(x: pts[0].x * k, y: pts[0].y * k))
        for q in pts.dropFirst() { c.addLine(to: CGPoint(x: q.x * k, y: q.y * k)) }
        return c
    }
}

private func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

enum FotoQ6Flujo {
    @MainActor static let q6: UIImage? = Bundle.main.url(forResource: "q6-recorte", withExtension: "png")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { UIImage(data: $0) }
}

extension Casa {
    /// el auto eléctrico del sitio (carga %, para el anillo del flujo)
    var autoElectrico: Manifiesto.Auto? { manifiesto?.autos?.first { $0.tipo != "gasolina" } }
}

// MARK: Marbella

/// Marbella: Red arriba al centro · Generador y Apex a la derecha · Auto a la izquierda · Casa abajo (sin cruces, textos libres)
struct FlujoRespaldo: View {
    @Environment(Casa.self) private var casa
    let l: LecturaRespaldo
    var autoW: Double = 0
    static let ambar = Color(red: 1, green: 0.773, blue: 0.239)

    var body: some View {
        let red = l.estado == .red, gen = l.estado == .generador
        let bat = EstadoRespaldo.red.color, genC = EstadoRespaldo.generador.color
        let carga = red && autoW > 50
        let soc = casa.e(casa.autoElectrico?.carga)?.numero
        let casaW = l.casa ?? l.salida
        // 1.27.0 (pedido del dueño: «deja las líneas de energía en verde, se ve más natural»): lo que viene de la red, verde
        let a = Idioma.energia
        let e2 = casa.manifiesto?.energia2
        let amp = casa.e(e2?.corriente)?.numero, cap = e2?.capacidad_a ?? 40
        DiagramaFlujo(nodos: [
            .init(id: "red", x: 170, y: 52, icono: IconoLinea.torre, on: red, color: a,
                  anillo: red ? amp.map { ($0 / cap * 100, Idioma.colorEmpalme($0 / cap)) } : nil,
                  nombre: "Empalme",
                  cifra: red ? Fmt.watts(casaW + (l.entrada > 20 ? l.entrada : 0) + (carga ? autoW : 0)) : "sin red", lado: .arriba),
            .init(id: "gen", x: 284, y: 52, icono: IconoLinea.generador, on: gen, color: genC, nombre: "Generador",
                  cifra: gen ? Fmt.watts(l.entrada) : "apagado", lado: .arriba),
            .init(id: "apex", x: 284, y: 172, icono: IconoLinea.bateria, on: !red || l.entrada > 20, color: bat, anillo: (l.soc, bat),
                  nombre: "Apex \(Fmt.num(l.soc)) %", cifra: red ? (l.entrada > 20 ? "carga \(Fmt.watts(l.entrada))" : "en espera") : "entrega \(Fmt.watts(l.salida))"),
            .init(id: "auto", x: 56, y: 172, icono: IconoLinea.wallbox, on: true, color: Idioma.autoNodo, anillo: soc.map { ($0, Idioma.bateriaAuto) },
                  nombre: soc.map { "Cargador · Q6 \(Fmt.num($0)) %" } ?? "Cargador", cifra: carga ? "carga \(Fmt.watts(autoW))" : nil),
            .init(id: "casa", x: 170, y: 282, icono: IconoLinea.casa, on: true, color: red ? a : bat, nombre: "Casa", cifra: Fmt.watts(casaW)),
        ], tramos: [
            .init(c: Curva(P(170, 85), P(170, 249)), on: red, w: casaW, color: a),
            .init(c: Curva(P(150, 78), P(118, 100), P(86, 124), P(74, 145)), on: red, w: autoW, color: a, quieto: !carga),
            .init(c: Curva(P(190, 78), P(222, 100), P(254, 124), P(266, 145)), on: red && l.entrada > 20, w: l.entrada, color: a),
            .init(c: Curva(P(284, 86), P(284, 138)), on: gen, w: l.entrada, color: genC),
            .init(c: Curva(P(250, 176), P(220, 186), P(200, 226), P(190, 255)), on: !red, w: l.salida, color: bat),
        ], alTocar: ["red": { EmpalmeVista.abrir(casa) }])
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(red ? "La casa se alimenta de la red" : gen ? "El generador carga el Apex y el Apex alimenta la casa" : "Corte de luz: la casa se alimenta del Apex")
    }
}

// MARK: Terralta

/// Terralta (1.27.0, pedido del dueño: «el auto no se carga de la bodega, se carga del empalme»): Empalme arriba (anillo = A usados
/// de la capacidad) con tres ramas abajo: Depto · Bodega · Auto. La Bodega es solo lo suyo (sin el auto). Líneas en verde.
struct FlujoTerralta: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        if let e2 = casa.manifiesto?.energia2 {
            let num: (String?) -> Double = { casa.e($0)?.numero ?? 0 }
            let rama: (String) -> Double = { n in num(e2.ramas.first { $0.n == n }?.p) }
            let emp = num(e2.empalme), amp = num(e2.corriente), cap = e2.capacidad_a ?? 63
            let depto = rama("Depto"), auto = rama("Auto"), bodega = rama("Bodega")
            let soc = casa.e(casa.autoElectrico?.carga)?.numero
            let a = Idioma.energia, carga = auto > 50
            DiagramaFlujo(nodos: [
                .init(id: "emp", x: 170, y: 52, icono: IconoLinea.torre, on: true, color: a, anillo: (amp / cap * 100, Idioma.colorEmpalme(amp / cap)),
                      nombre: "Empalme", cifra: Fmt.watts(emp), lado: .arriba),
                .init(id: "depto", x: 52, y: 196, icono: IconoLinea.edificio, on: depto > 20, color: a, nombre: "Depto", cifra: Fmt.watts(depto)),
                .init(id: "bodega", x: 170, y: 222, icono: IconoLinea.bodega, on: bodega > 20, color: a, nombre: "Bodega", cifra: Fmt.watts(bodega)),
                .init(id: "auto", x: 288, y: 196, icono: IconoLinea.wallbox, on: true, color: Idioma.autoNodo, anillo: soc.map { ($0, Idioma.bateriaAuto) },
                      nombre: soc.map { "Wallbox · Q6 \(Fmt.num($0)) %" } ?? "Wallbox", cifra: carga ? "carga \(Fmt.watts(auto))" : "sin cargar"),
            ], tramos: [
                .init(c: Curva(P(148, 78), P(112, 104), P(72, 132), P(60, 162)), on: depto > 20, w: depto, color: a),
                .init(c: Curva(P(170, 86), P(170, 188)), on: bodega > 20, w: bodega, color: a),
                .init(c: Curva(P(192, 78), P(228, 104), P(268, 132), P(280, 162)), on: true, w: auto, color: a, quieto: !carga),
            ], alto: 300, alTocar: ["emp": { EmpalmeVista.abrir(casa) }])
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Empalme \(Fmt.watts(emp)): depto \(Fmt.watts(depto)), bodega \(Fmt.watts(bodega))" + (carga ? ", el auto cargando \(Fmt.watts(auto))" : ""))
        }
    }
}

/// Flujo como hoja flotante (1.27.2, pedido del dueño: «se ve poco terminado; podría ser solo una vista flotante»): el diagrama
/// y la X, a la altura justa; se cierra deslizando hacia abajo.
struct FlujoHoja: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Ruta de la energía").font(.headline)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 32, height: 32).background(Color.secondary.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cerrar")
            }
            FlujoTerralta()
        }
        .padding(.horizontal, 18).padding(.top, 20)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(445)])
        .presentationBackground(Color(uiColor: .secondarySystemGroupedBackground))
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }
}

/// Pantalla Flujo (Terralta; en Marbella el flujo vive en Respaldo)
struct FlujoPantalla: View {
    var body: some View {
        ScrollView {
            Tarjeta(padding: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ruta de la energía").font(.subheadline.weight(.semibold))
                    FlujoTerralta()
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Flujo")
    }
}

// MARK: tarjeta «Ahora» (U1)

/// Arriba del Depto en los dos sitios: el flujo en una línea con la fuente al centro. Marbella: Auto ← Red → Casa ← Apex, abre
/// Respaldo; Terralta: Depto ← Empalme → Bodega → Auto, abre Flujo. En un corte (Marbella) va teñida de ámbar.
struct AhoraTarjeta: View {
    @Environment(Casa.self) private var casa
    /// 1.35.0: en el inicio de la pared se llama «Energía»
    var titulo = "Ahora"
    struct Mini { let icono: [[CGPoint]]?; let foto: UIImage?; let nombre: String; let on: Bool; let color: Color; var anillo: (Double, Color)? = nil
                  /// 1.26.4 (propuesta 3 del medidor): cifra bajo el nombre (los kW del empalme)
                  var cifra: String? = nil }
    struct Seg { let a, b: Int; let on: Bool; let w: Double; let color: Color
                 /// línea continua sin cometas (el Wallbox conectado pero sin cargar)
                 var quieto = false }

    var body: some View {
        if let r = casa.manifiesto?.respaldo {
            marbella(r)
        } else if let e2 = casa.manifiesto?.energia2 {
            terralta(e2)
        }
    }

    private func marbella(_ r: Manifiesto.Respaldo) -> some View {
        let l = casa.lecturaRespaldo(r, previa: .red)
        let red = l.estado == .red, a = Idioma.energia, bat = EstadoRespaldo.red.color
        let autoW = r.auto_p.flatMap { casa.e($0)?.numero } ?? 0
        let c = l.estado.color
        let e2 = casa.manifiesto?.energia2
        return tarjeta(titulo: titulo, pildora: (l.previa ? "Vista previa" : red ? "Con red" : l.estado == .bateria ? "En batería" : "Generador", l.previa ? .secondary : c),
                       medidor: red ? (casa.e(e2?.empalme)?.numero ?? 0, (casa.e(e2?.corriente)?.numero ?? 0) / (e2?.capacidad_a ?? 40)) : nil,
                       corte: !red && !l.previa, color: c,
                       nodos: [autoMini(w: red ? autoW : 0),
                               Mini(icono: IconoLinea.torre, foto: nil, nombre: "Empalme", on: red, color: a,
                                    anillo: red ? ((casa.e(e2?.corriente)?.numero ?? 0) / (e2?.capacidad_a ?? 40) * 100,
                                                   Idioma.colorEmpalme((casa.e(e2?.corriente)?.numero ?? 0) / (e2?.capacidad_a ?? 40))) : nil,
                                    cifra: red ? Fmt.watts(casa.e(e2?.empalme)?.numero ?? 0) : nil),
                               Mini(icono: IconoLinea.casa, foto: nil, nombre: "Casa", on: true, color: red ? a : bat, cifra: Fmt.watts(l.casa ?? l.salida)),
                               Mini(icono: IconoLinea.bateria, foto: nil, nombre: "Apex", on: !red || l.entrada > 20, color: bat, anillo: (l.soc, bat),
                                    cifra: red ? "\(Int(l.soc.rounded())) %" : Fmt.watts(l.salida))],
                       segs: [Seg(a: 1, b: 0, on: red && autoW > 50, w: autoW, color: a),
                              Seg(a: 1, b: 2, on: red, w: l.casa ?? l.salida, color: a),
                              Seg(a: 3, b: 2, on: !red, w: l.salida, color: bat)])
    }

    private func terralta(_ e2: Manifiesto.Energia2) -> some View {
        let num: (String?) -> Double = { casa.e($0)?.numero ?? 0 }
        let rama: (String) -> Double = { n in num(e2.ramas.first { $0.n == n }?.p) }
        let emp = num(e2.empalme), amp = num(e2.corriente), cap = e2.capacidad_a ?? 63
        let depto = rama("Depto"), auto = rama("Auto"), a = Idioma.energia
        return tarjeta(titulo: titulo, pildora: nil, medidor: (emp, amp / cap), corte: false, color: a,
                       nodos: [Mini(icono: IconoLinea.edificio, foto: nil, nombre: "Depto", on: depto > 20, color: a, cifra: Fmt.watts(depto)),
                               Mini(icono: IconoLinea.torre, foto: nil, nombre: "Empalme", on: true, color: a,
                                    anillo: (amp / cap * 100, Idioma.colorEmpalme(amp / cap)), cifra: Fmt.watts(emp)),
                               autoMini(w: auto)],
                       // 1.27.1 (dueño: «el flujo relevante es Wallbox y no la bodega; déjala continua como estaba»; «28 W no es relevante,
                       // saca bodega de esa vista»): Depto ← Empalme → Wallbox, línea continua (quieta si no carga, con cometas si carga).
                       // La Bodega sigue en Flujo.
                       segs: [Seg(a: 1, b: 0, on: depto > 20, w: depto, color: a), Seg(a: 1, b: 2, on: true, w: auto, color: a, quieto: auto <= 50)])
    }

    /// 1.26.5 (pedido del dueño: «agrega el consumo de cada uno, saca la foto del auto»): auto en trazo como los demás, anillo = batería;
    /// cifra = kW si carga, si no el % de batería
    private func autoMini(w: Double) -> Mini {
        let soc = casa.e(casa.autoElectrico?.carga)?.numero
        return Mini(icono: IconoLinea.wallbox, foto: nil, nombre: casa.manifiesto?.respaldo != nil ? "Cargador" : "Wallbox", on: true, color: Idioma.autoNodo, anillo: soc.map { ($0, Idioma.bateriaAuto) },
                    cifra: w > 50 ? Fmt.watts(w) : soc.map { "\(Int($0.rounded())) %" })
    }

    private func tarjeta(titulo: String, pildora: (String, Color)?, medidor: (w: Double, u: Double)?, corte: Bool, color: Color, nodos: [Mini], segs: [Seg]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(titulo).font(.subheadline.weight(.semibold))
                if let (t, c) = pildora { Pildora(texto: t, color: c).fixedSize() }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            MiniFlujo(nodos: nodos, segs: segs)
        }
        .padding(14)
        .background(corte ? color.opacity(0.14) : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(corte ? color.opacity(0.6) : .clear, lineWidth: 1.2))
        .contentShape(Rectangle())
    }

    struct MiniFlujo: View {
        let nodos: [Mini]; let segs: [Seg]
        var body: some View {
            GeometryReader { g in
                let w = g.size.width, n = CGFloat(nodos.count)
                let x = { (i: Int) in w * (CGFloat(i) + 0.5) / n }
                // 1.27.0: un tramo entre nodos no vecinos (Empalme → Auto) va en arco por arriba: deja aire para el arco
                let h: CGFloat = segs.contains { abs($0.b - $0.a) > 1 } ? 14 : 0
                let y: CGFloat = 17 + h, r: CGFloat = 15
                ZStack(alignment: .topLeading) {
                    TimelineView(.animation(minimumInterval: Rendimiento.cuadro)) { tl in
                        Canvas { ctx, _ in
                            let s = tl.date.timeIntervalSinceReferenceDate
                            for sg in segs {
                                let dir: CGFloat = sg.b > sg.a ? 1 : -1
                                if abs(sg.b - sg.a) > 1 {
                                    let p0 = CGPoint(x: x(sg.a) + dir * r * 0.72, y: y - r * 0.72), p1 = CGPoint(x: x(sg.b) - dir * r * 0.72, y: y - r * 0.72)
                                    let cv = Curva(p0, CGPoint(x: p0.x + dir * 14, y: 2 - 6), CGPoint(x: p1.x - dir * 14, y: 2 - 6), p1)
                                    let p = cv.camino(1)
                                    if !sg.on { ctx.stroke(p, with: .color(.secondary.opacity(0.28)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [2, 4])); continue }
                                    ctx.stroke(p, with: .color(sg.color.opacity(0.18)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                    let L = cv.largo, v = 22 + 30 * min(1, log10(max(sg.w, 10)) / 4)
                                    for i in 0..<3 {
                                        let q = cv.punto((CGFloat(s * v) + CGFloat(i) * L / 3).truncatingRemainder(dividingBy: L))
                                        ctx.fill(Path(ellipseIn: CGRect(x: q.x - 2.3, y: q.y - 2.3, width: 4.6, height: 4.6)), with: .color(sg.color))
                                    }
                                    continue
                                }
                                let x0 = x(sg.a) + dir * (r + 3), x1 = x(sg.b) - dir * (r + 3)
                                var p = Path(); p.move(to: CGPoint(x: x0, y: y)); p.addLine(to: CGPoint(x: x1, y: y))
                                if !sg.on { ctx.stroke(p, with: .color(.secondary.opacity(0.28)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [2, 4])); continue }
                                ctx.stroke(p, with: .color(sg.color.opacity(0.18)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                if sg.quieto { ctx.stroke(p, with: .color(sg.color.opacity(0.5)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round)); continue }
                                let L = abs(x1 - x0), v = 22 + 30 * min(1, log10(max(sg.w, 10)) / 4)
                                for i in 0..<2 {
                                    let f = (CGFloat(s * v) + CGFloat(i) * L / 2).truncatingRemainder(dividingBy: L)
                                    ctx.fill(Path(ellipseIn: CGRect(x: x0 + dir * f - 2.3, y: y - 2.3, width: 4.6, height: 4.6)), with: .color(sg.color))
                                }
                            }
                        }
                    }
                    ForEach(Array(nodos.enumerated()), id: \.offset) { i, m in
                        VStack(spacing: 3) {
                            ZStack {
                                // 1.35.0 (pedido del dueño: «el interior de los círculos también debe ser claro»): sigue el modo
                                Circle().fill(Color.interiorNodo)
                                if m.anillo == nil { Circle().strokeBorder(m.on ? m.color.opacity(0.9) : Color.secondary.opacity(0.35), lineWidth: 1.2) }
                                if let f = m.foto { Image(uiImage: f).resizable().scaledToFit().frame(width: 26, height: 26).clipShape(Circle()) }
                                else if let ic = m.icono {
                                    IconoLinea(trazos: ic).stroke(m.on ? m.color : .secondary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                                        .frame(width: 17, height: 17)
                                }
                            }
                            .frame(width: 2 * r, height: 2 * r)
                            .overlay {
                                // 1.27.0 (opción B): el anillo es el borde, sin separación
                                if let (v, c) = m.anillo {
                                    Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 2.4).padding(1.2)
                                    Circle().trim(from: 0, to: CGFloat(min(1, max(0, v / 100)))).stroke(c, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                                        .rotationEffect(.degrees(-90)).padding(1.2)
                                }
                            }
                            Text(m.nombre).font(.caption2).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                            if let c = m.cifra { Text(c).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
                                .foregroundStyle(m.on ? Color.primary : Color.secondary).contentTransition(.numericText()) }
                        }
                        .position(x: x(i), y: y + (m.cifra == nil ? 9 : 16))
                    }
                }
            }
            .frame(height: (nodos.contains { $0.cifra != nil } ? 66 : 52) + (segs.contains { abs($0.b - $0.a) > 1 } ? 14 : 0))
        }
    }
}

/// Medidor del empalme (1.26.2, pedido del dueño: «eso podría ser una barra, un gauge; menos texto»): cápsula que se llena con el
/// uso (A ÷ capacidad) en la escala común verde · amarillo · naranjo, con los kW adentro.
struct MedidorEmpalme: View {
    let w: Double, u: Double
    var body: some View {
        let c = Idioma.colorEmpalme(u)
        Text(Fmt.watts(w)).font(.caption.weight(.semibold)).monospacedDigit()
            .padding(.horizontal, 10).padding(.vertical, 4)
            .frame(minWidth: 74)
            .background(alignment: .leading) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule().fill(c.opacity(0.35)).frame(width: max(8, g.size.width * CGFloat(min(1, max(0, u)))))
                    }
                }
            }
            .overlay(Capsule().strokeBorder(c.opacity(0.6), lineWidth: 1))
            .accessibilityLabel("Empalme \(Fmt.watts(w)), \(Int((u * 100).rounded())) por ciento de la capacidad")
    }
}

extension Color {
    /// Interior de los nodos del flujo: casi negro en modo oscuro, gris muy claro en modo claro (1.35.0)
    static let interiorNodo = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1) : UIColor.systemGray6 })
}
