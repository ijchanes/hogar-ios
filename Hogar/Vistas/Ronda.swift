import SwiftUI

// MARK: Ronda (1.28.0, 2026-12-04, pedido del dueño: «vayamos por ronda y luego detalle por pieza; ojo con la nomenclatura,
// la idea es que eso quede limpio»). Propuestas: artifacts «Plano vivo Terralta» (B elegida) y «Casa en el plano».
// Antes de dormir o al salir: el plano de la casa tiñe cada pieza con algo encendido o abierto, con su cuenta, y abajo la lista
// por pieza con los nombres limpios del manifiesto («Bar · Living», nunca el nombre del equipo) y «Apagar».

extension Manifiesto {
    /// Planta de la casa (stacks/ha_dashboards/plano.json): recintos en px de la lámina; `p` = id de la pieza (nil: palier, ascensor)
    struct Plano: Decodable, Hashable {
        let recintos: [Recinto]
        /// F2: ubicación propia de cada equipo (entidad → [x, y] en la lámina); sin esto, reparto automático
        let ubic: [String: [Double]]?
        /// 1.32.0: tramos de muro que se abren: con `e`, abierto si el sensor está «on» (corredera Living–Comedor de
        /// Terralta: cerrada = muro entero; abierta = muro hasta la mitad); sin `e`, siempre abiertos (Marbella sin muro)
        let puertas: [Puerta]?
        struct Puerta: Decodable, Hashable { let a, b: [Double]; let e: String?; let n: String? }
        /// 1.36.0 (pedido del dueño 4-dic: «las ventanas marcadas en la vista general y en la de detalle, que cambien de color
        /// según su estado; no son dispositivos que se muevan»): todas las ventanas de los planos, como vidrio en su muro.
        /// `tipo` abatible | corredera; sin `e` (sin sensor) = cerrada
        let ventanas: [Ventana]?
        struct Ventana: Decodable, Hashable, Identifiable {
            let a, b: [Double]; let e: String?; let n: String?; let tipo: String?
            /// 1.42.0: id fijo (las ediciones de la app lo usan) y `z` = [antepecho, dintel] en fracción del alto del muro
            let id: String?
            let z: [Double]?
            var pa: CGPoint { CGPoint(x: a[0], y: a[1]) }
            var pb: CGPoint { CGPoint(x: b[0], y: b[1]) }
            /// alto por omisión: ventana 30–85 %, puerta 0–95 %
            var z1: CGFloat { CGFloat(z?.first ?? (tipo == "puerta" ? 0 : 0.3)) }
            var z2: CGFloat { CGFloat(z.flatMap { $0.count > 1 ? $0[1] : nil } ?? (tipo == "puerta" ? 0.95 : 0.85)) }
        }
        struct Recinto: Decodable, Hashable, Identifiable {
            let k: String
            let p, lab, sub: String?
            let pts: [[Double]]
            let terraza, hueco: Bool?
            /// dónde va la insignia si el centro del polígono no sirve (la cocina en L)
            let ancla: [Double]?
            var id: String { k }
            var puntos: [CGPoint] { pts.map { CGPoint(x: $0[0], y: $0[1]) } }
            var centro: CGPoint {
                if let a = ancla, a.count == 2 { return CGPoint(x: a[0], y: a[1]) }
                let ps = puntos
                return CGPoint(x: ps.map(\.x).reduce(0, +) / CGFloat(ps.count), y: ps.map(\.y).reduce(0, +) / CGFloat(ps.count))
            }
        }
    }
}

/// Algo pendiente en una pieza: una luz, una apertura, el A/C, la TV, música, un interruptor o el extractor.
struct ItemRonda: Identifiable, Hashable {
    enum Tipo: Int, Comparable {
        case apertura, ac, tv, musica, luz, interruptor, extractor
        static func < (a: Tipo, b: Tipo) -> Bool { a.rawValue < b.rawValue }
    }
    let id: String          // entidad
    let tipo: Tipo
    let pieza: String       // id de la pieza
    let piezaNombre: String
    let nombre: String
    let estado: String
    /// 1.31.1 (dueño: «las ampolletas son horribles, que siga el ícono que tiene definido»): el ícono de HA de la entidad
    var iconoHA: String? = nil
    var apagable: Bool { tipo != .apertura }
    var alerta: Bool { tipo == .apertura }
    var icono: String {
        if let i = iconoHA { return i }
        switch tipo {
        case .apertura: return nombre.localizedCaseInsensitiveContains("puerta") || nombre.localizedCaseInsensitiveContains("acceso") ? "mdi:door-open" : "mdi:window-open-variant"
        case .ac: return "mdi:air-conditioner"
        case .tv: return "mdi:television"
        case .musica: return "mdi:speaker"
        case .luz: return "mdi:lightbulb-on-outline"
        case .interruptor: return "mdi:power-plug-outline"
        case .extractor: return "mdi:fan"
        }
    }
    /// abierto = coral (se distingue del ámbar de lo encendido)
    static let coral = Color(red: 1, green: 0.42, blue: 0.36)
    var color: Color { alerta ? Self.coral : tipo == .ac ? .hogar("blue") : .hogar("amber") }
}

extension Casa {
    /// Lo que quedó encendido o abierto, pieza por pieza (en el orden de las piezas del dueño)
    func ronda() -> [ItemRonda] {
        // puertas interiores del plano (la corredera Living–Comedor) no son un pendiente de la ronda
        let interiores = Set((manifiesto?.plano?.puertas ?? []).compactMap(\.e))
        let abiertas = abiertas().filter { !interiores.contains($0.1.e) }
        var out: [ItemRonda] = []
        let orden = piezasOrdenadas
        let todas = orden + (manifiesto?.piezas ?? []).filter { p in !orden.contains { $0.id == p.id } }
        for p in todas {
            let pn = p.nombreCorto
            func on(_ e: String?) -> Bool { e.flatMap { self.e($0)?.estado } == "on" }
            for (_, v) in abiertas where v.e != "" && p.vanos.contains(where: { $0.e == v.e }) {
                // nombre limpio: «Ventana» / «Puerta» (los vanos se llaman como la pieza: «Dormitorio», «Antonia»); con varios
                // vanos en la pieza, «Ventana · Comedor»; los que ya dicen qué son («Corredera Comedor», «Acceso principal») quedan
                out.append(.init(id: v.e, tipo: .apertura, pieza: p.id, piezaNombre: pn, nombre: nombreVano(v, en: p), estado: "abierta", iconoHA: icono(v.e)))
            }
            if let a = p.ac, let s = e(a)?.estado, !["off", "unavailable", "unknown", ""].contains(s) {
                let modo = ["cool": "frío", "heat": "calor", "dry": "seco", "fan_only": "ventilador", "auto": "auto", "heat_cool": "auto"][s] ?? s
                out.append(.init(id: a, tipo: .ac, pieza: p.id, piezaNombre: pn, nombre: "A/C", estado: modo, iconoHA: icono(a)))
            }
            if let t = p.tv, let s = e(t.e)?.estado, ["on", "playing", "paused", "idle"].contains(s) {
                out.append(.init(id: t.e, tipo: .tv, pieza: p.id, piezaNombre: pn, nombre: t.n, estado: on(p.tv_arte) ? "modo arte" : "encendida", iconoHA: icono(t.e)))
            }
            if let m = p.parlante, e(m.e)?.estado == "playing" {
                out.append(.init(id: m.e, tipo: .musica, pieza: p.id, piezaNombre: pn, nombre: m.n, estado: "sonando", iconoHA: icono(m.e)))
            }
            for l in p.luces where on(l.e) {
                out.append(.init(id: l.e, tipo: .luz, pieza: p.id, piezaNombre: pn, nombre: l.n, estado: "encendida", iconoHA: icono(l.e)))
            }
            for i in p.interruptores where on(i.e) && i.siempre != true {
                out.append(.init(id: i.e, tipo: .interruptor, pieza: p.id, piezaNombre: pn, nombre: i.n, estado: "encendido", iconoHA: icono(i.e)))
            }
            if on(p.extractor), let x = p.extractor {
                out.append(.init(id: x, tipo: .extractor, pieza: p.id, piezaNombre: pn, nombre: "Extractor", estado: "encendido", iconoHA: icono(x)))
            }
        }
        return out
    }

    /// Nombre limpio de una ventana o puerta: «Ventana» / «Puerta» cuando el vano se llama como la pieza («Dormitorio» en el
    /// Master, «Antonia»); «Ventana · Baño principal» si nombra otro lugar; los que ya dicen qué son («Corredera Comedor») quedan
    func nombreVano(_ v: Manifiesto.Pieza.Apertura, en p: Manifiesto.Pieza) -> String {
        let dice = ["ventana", "puerta", "corredera", "acceso", "mampara"].contains { v.n.localizedCaseInsensitiveContains($0) }
        if dice { return v.n }
        let tipoN = v.tipo == "ventana" ? "Ventana" : "Puerta"
        let propio = [p.nombre, p.nombreCorto, p.titulo].contains { $0.localizedCaseInsensitiveContains(v.n) || v.n.localizedCaseInsensitiveContains($0) }
        return propio || p.vanos.count == 1 ? tipoN : "\(tipoN) · \(v.n)"
    }

    func apagar(_ items: [ItemRonda]) {
        for it in items where it.apagable { servicio("homeassistant", "turn_off", entidad: it.id) }
    }
}

// MARK: plano isométrico

/// La planta en isométrico, como maqueta: pisos teñidos por pieza, muros bajos con caras y, encima, la insignia de cada pieza.
/// Siempre sobre fondo oscuro (como los nodos del flujo). Tocar una pieza llama `tocar(id)`.
struct PlanoIso: View {
    let plano: Manifiesto.Plano
    /// 1.42.0: las ventanas con las ediciones del dueño (nil = las del plano)
    var ventanas: [Manifiesto.Plano.Ventana]? = nil
    /// estado de las puertas del plano (las sin sensor, siempre abiertas)
    var abierta: (String) -> Bool = { _ in false }
    /// color y opacidad del piso de una pieza (nil = neutro)
    var tinte: (String) -> (Color, Double)? = { _ in nil }
    /// insignia de una pieza: cuenta y color (nil = solo el nombre)
    var insignia: (String) -> (Int, Color)? = { _ in nil }
    var seleccion: String? = nil
    var tocar: ((String) -> Void)? = nil
    /// alto máximo (la pared: el plano no crece más que su tarjeta)
    var maxAlto: CGFloat = .infinity
    /// 1.31.0 (dueño: «ojo con el fondo negro en la versión clara, la idea es que se mezcle»): colores según el modo, sin fondo propio
    @Environment(\.colorScheme) private var esquema
    private var oscuro: Bool { esquema == .dark }
    private var tinta: Color { oscuro ? Color(red: 0.84, green: 0.86, blue: 0.92) : Color(red: 0.16, green: 0.18, blue: 0.24) }

    private static func iso(_ p: CGPoint, _ z: CGFloat = 0) -> CGPoint {
        CGPoint(x: (p.x - p.y) * 0.866, y: (p.x + p.y) * 0.5 - z)
    }
    private var abiertas: [(CGPoint, CGPoint)] {
        (plano.puertas ?? []).filter { p in p.e.map(abierta) ?? true }
            .map { (CGPoint(x: $0.a[0], y: $0.a[1]), CGPoint(x: $0.b[0], y: $0.b[1])) }
    }
    /// Una ventana dibujada como vidrio en la cara de su muro (entre 30 % y 85 % del alto): celeste cerrada, coral abierta.
    /// Corredera = dos hojas (parante al medio); abatible = una hoja con la «V» de su bisagra.
    static func vidrio(_ ctx: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, h: CGFloat, tipo: String?, abierta: Bool, oscuro: Bool, sinSensor: Bool = false,
                       z1 zi: CGFloat? = nil, z2 zs: CGFloat? = nil) {
        // puerta con sensor (1.36.0): hoja a todo el alto, madera cerrada, coral abierta, con su manilla
        if tipo == "puerta" {
            let p = { (q: CGPoint, z: CGFloat) in CGPoint(x: q.x, y: q.y - z) }
            // sin sensor (1.36.0, dueño: «deja abiertas las sin sensor»): vano abierto neutro, solo el marco punteado
            let tope = h * (zs ?? 0.95)
            if sinSensor {
                var marco = Path(); marco.addLines([p(a, 0), p(a, tope), p(b, tope), p(b, 0)])
                ctx.stroke(marco, with: .color(Color(red: 0.62, green: 0.45, blue: 0.3).opacity(oscuro ? 0.8 : 0.65)),
                           style: StrokeStyle(lineWidth: 1, dash: [2.5, 2]))
                return
            }
            let c: Color = abierta ? ItemRonda.coral : Color(red: 0.62, green: 0.45, blue: 0.3)
            var hoja = Path(); hoja.addLines([p(a, 0), p(b, 0), p(b, tope), p(a, tope)]); hoja.closeSubpath()
            ctx.fill(hoja, with: .color(c.opacity(abierta ? 0.7 : (oscuro ? 0.75 : 0.6))))
            ctx.stroke(hoja, with: .color(c), lineWidth: abierta ? 1.4 : 0.9)
            let m = CGPoint(x: a.x + (b.x - a.x) * 0.82, y: a.y + (b.y - a.y) * 0.82)
            ctx.fill(Path(ellipseIn: CGRect(x: m.x - 1.2, y: m.y - h * 0.48 - 1.2, width: 2.4, height: 2.4)), with: .color(.white.opacity(0.9)))
            return
        }
        if tipo == "corredera", (zi ?? 0.3) == 0 {   // puerta corredera de piso a techo (walk-in del Master)
            correderaPiso(&ctx, a, b, h: h, abierta: abierta, oscuro: oscuro, madera: true); return
        }
        let z1 = h * (zi ?? 0.3), z2 = h * (zs ?? 0.85)
        let p = { (q: CGPoint, z: CGFloat) in CGPoint(x: q.x, y: q.y - z) }
        let c: Color = abierta ? ItemRonda.coral : Color(red: 0.35, green: 0.68, blue: 0.95)
        var vid = Path(); vid.addLines([p(a, z1), p(b, z1), p(b, z2), p(a, z2)]); vid.closeSubpath()
        ctx.fill(vid, with: .color(c.opacity(abierta ? 0.6 : (oscuro ? 0.32 : 0.28))))
        ctx.stroke(vid, with: .color(c.opacity(abierta ? 1 : 0.85)), lineWidth: abierta ? 1.4 : 0.9)
        let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        var marco = Path()
        if tipo == "corredera" {
            marco.move(to: p(m, z1)); marco.addLine(to: p(m, z2))
        } else {
            marco.move(to: p(a, z2)); marco.addLine(to: p(m, z1)); marco.addLine(to: p(b, z2))
        }
        ctx.stroke(marco, with: .color(c.opacity(abierta ? 1 : 0.7)), lineWidth: 0.7)
    }

    /// 1.43.0 (dueño: «se ve horrible lo que pusiste ahí»): una puerta corredera de piso a techo (Living–Comedor, walk-in):
    /// marco + riel y dos hojas de vidrio. Cerrada, las hojas cubren el vano con su traslape al medio; abierta, quedan
    /// apiladas en el primer 40 % y el resto del vano queda libre (sin la línea coral en el piso de antes).
    static func correderaPiso(_ ctx: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, h: CGFloat, abierta: Bool, oscuro: Bool,
                              madera: Bool = false) {
        let p = { (q: CGPoint, z: CGFloat) in CGPoint(x: q.x, y: q.y - z) }
        let lerp = { (t: CGFloat) in CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        let tope = h * 0.95
        let marcoC = oscuro ? Color(white: 0.75) : Color(red: 0.36, green: 0.38, blue: 0.44)
        let hojaC: Color = madera ? Color(red: 0.62, green: 0.45, blue: 0.3) : Color(red: 0.35, green: 0.68, blue: 0.95)
        // riel y dintel
        var riel = Path(); riel.move(to: p(a, 0)); riel.addLine(to: p(b, 0)); riel.move(to: p(a, tope)); riel.addLine(to: p(b, tope))
        ctx.stroke(riel, with: .color(marcoC.opacity(0.8)), lineWidth: 1)
        let hojas: [(CGFloat, CGFloat)] = abierta ? [(0, 0.42), (0.04, 0.46)] : [(0, 0.54), (0.46, 1)]
        for (i, (t0, t1)) in hojas.enumerated() {
            let u = lerp(t0), v = lerp(t1)
            var hoja = Path(); hoja.addLines([p(u, 0), p(v, 0), p(v, tope), p(u, tope)]); hoja.closeSubpath()
            ctx.fill(hoja, with: .color(hojaC.opacity(madera ? (oscuro ? 0.75 : 0.6) : (oscuro ? 0.3 : 0.24) + CGFloat(i) * 0.06)))
            ctx.stroke(hoja, with: .color(marcoC.opacity(0.9)), lineWidth: 1)
            // tirador
            let m = lerp(i == 0 ? t1 - 0.05 : t0 + 0.05)
            var tir = Path(); tir.move(to: p(m, h * 0.4)); tir.addLine(to: p(m, h * 0.55))
            ctx.stroke(tir, with: .color(marcoC), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        if abierta {   // el vano libre, apenas marcado en el riel con el color de «abierta»
            var libre = Path(); libre.move(to: p(lerp(0.48), 0)); libre.addLine(to: p(b, 0))
            ctx.stroke(libre, with: .color(ItemRonda.coral.opacity(0.8)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }

    /// ¿la ventana cae sobre un borde de este recinto? (para saber de qué pieza es)
    static func enBorde(_ v: Manifiesto.Plano.Ventana, _ r: Manifiesto.Plano.Recinto) -> Bool {
        let m = CGPoint(x: (v.pa.x + v.pb.x) / 2, y: (v.pa.y + v.pb.y) / 2), ps = r.puntos
        return ps.indices.contains { i in
            let a = ps[i], b = ps[(i + 1) % ps.count]
            let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
            guard l2 > 0 else { return false }
            let t = max(0, min(1, ((m.x - a.x) * dx + (m.y - a.y) * dy) / l2))
            return hypot(m.x - (a.x + t * dx), m.y - (a.y + t * dy)) < 3
        }
    }

    static func mismoTramo(_ t: (CGPoint, CGPoint), _ a: CGPoint, _ b: CGPoint) -> Bool {
        let c: (CGPoint, CGPoint) -> Bool = { hypot($0.x - $1.x, $0.y - $1.y) < 1.5 }
        return (c(t.0, a) && c(t.1, b)) || (c(t.0, b) && c(t.1, a))
    }

    // 1.42.0 (dueño: «dame mayor altura en los muros»): 15 → 21
    private func alto(_ r: Manifiesto.Plano.Recinto) -> CGFloat { r.terraza == true ? 5 : r.hueco == true ? 28 : 21 }

    var body: some View {
        let todos = plano.recintos.flatMap { r in r.puntos.map { Self.iso($0) } }
        let x0 = todos.map(\.x).min() ?? 0, x1 = todos.map(\.x).max() ?? 1
        let y0 = todos.map(\.y).min() ?? 0, y1 = todos.map(\.y).max() ?? 1
        let bw = x1 - x0, bh = y1 - y0
        GeometryReader { g in
            // 24 pt arriba para los muros y las insignias de la fila de atrás
            let k = min(g.size.width / bw, (g.size.height - 24) / bh)
            let ox = (g.size.width - bw * k) / 2, oy = 24 + (g.size.height - 24 - bh * k) / 2
            let f: (CGPoint, CGFloat) -> CGPoint = { p, _ in
                let q = Self.iso(p)
                return CGPoint(x: (q.x - x0) * k + ox, y: (q.y - y0) * k + oy)
            }
            let pisoDe: (Manifiesto.Plano.Recinto, CGFloat) -> Path = { r, z in
                var p = Path()
                let ps = r.puntos.map { pt -> CGPoint in let q = f(pt, 0); return CGPoint(x: q.x, y: q.y - z) }
                p.addLines(ps); p.closeSubpath(); return p
            }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    // pisos
                    for r in plano.recintos {
                        let piso = pisoDe(r, 0)
                        if r.hueco == true { ctx.fill(piso, with: .color(oscuro ? Color(red: 0.02, green: 0.03, blue: 0.04).opacity(0.9) : tinta.opacity(0.35))); continue }
                        let t = r.p.flatMap(tinte)
                        ctx.fill(piso, with: .color(t.map { $0.0.opacity($0.1 * (oscuro ? 1 : 1.15)) } ?? tinta.opacity(oscuro ? 0.06 : 0.05)))
                        if let t, r.lab != nil {
                            let c = f(r.centro, 0)
                            ctx.drawLayer { l in
                                l.addFilter(.blur(radius: 14))
                                l.fill(Path(ellipseIn: CGRect(x: c.x - 40, y: c.y - 18, width: 80, height: 36)), with: .color(t.0.opacity(oscuro ? 0.35 : 0.25)))
                            }
                        }
                        if r.p != nil, r.p == seleccion {
                            ctx.stroke(piso, with: .color(tinta.opacity(0.9)), lineWidth: 2)
                        } else {
                            ctx.stroke(piso, with: .color(tinta.opacity(oscuro ? 0.35 : 0.22)), lineWidth: 0.8)
                        }
                    }
                    // muros con caras, de atrás hacia adelante
                    struct Cara { let a, b: CGPoint; let h: CGFloat; let t: Bool; let d: CGFloat; var v: Manifiesto.Plano.Ventana? = nil; var cor: Bool? = nil }
                    var caras: [Cara] = []
                    let abiertos = abiertas
                    let correderas = (plano.puertas ?? []).filter { $0.e != nil }
                    let hMuro = 21 * min(1.4, max(0.7, k * 1.6))
                    for r in plano.recintos {
                        let ps = r.puntos, h = alto(r) * min(1.4, max(0.7, k * 1.6))
                        for i in ps.indices {
                            let a = ps[i], b = ps[(i + 1) % ps.count]
                            if let c = correderas.first(where: { Self.mismoTramo((CGPoint(x: $0.a[0], y: $0.a[1]), CGPoint(x: $0.b[0], y: $0.b[1])), a, b) }) {
                                if !caras.contains(where: { $0.cor != nil && Self.mismoTramo(($0.a, $0.b), a, b) }) {
                                    caras.append(Cara(a: a, b: b, h: h, t: false, d: (a.x + a.y + b.x + b.y) / 2, cor: c.e.map(abierta) ?? true))
                                }
                                continue
                            }
                            if abiertos.contains(where: { Self.mismoTramo($0, a, b) }) { continue }
                            caras.append(Cara(a: a, b: b, h: h, t: r.terraza == true, d: (a.x + a.y + b.x + b.y) / 2))
                        }
                    }
                    // ventanas: justo después de su muro (mismo fondo + un poco)
                    for v in ventanas ?? plano.ventanas ?? [] {
                        caras.append(Cara(a: v.pa, b: v.pb, h: hMuro, t: false, d: (v.pa.x + v.pa.y + v.pb.x + v.pb.y) / 2 + 0.6, v: v))
                    }
                    for c in caras.sorted(by: { $0.d < $1.d }) {
                        if let ab = c.cor { Self.correderaPiso(&ctx, f(c.a, 0), f(c.b, 0), h: c.h, abierta: ab, oscuro: oscuro); continue }
                        if let v = c.v {
                            Self.vidrio(&ctx, f(c.a, 0), f(c.b, 0), h: c.h, tipo: v.tipo, abierta: v.e.map(abierta) ?? false, oscuro: oscuro, sinSensor: v.e == nil, z1: v.z1, z2: v.z2)
                            continue
                        }
                        let a = f(c.a, 0), b = f(c.b, 0)
                        let a2 = CGPoint(x: a.x, y: a.y - c.h), b2 = CGPoint(x: b.x, y: b.y - c.h)
                        var cara = Path(); cara.addLines([a, b, b2, a2]); cara.closeSubpath()
                        ctx.fill(cara, with: .color(tinta.opacity(oscuro ? (c.t ? 0.05 : 0.09) : (c.t ? 0.03 : 0.07))))
                        var borde = Path(); borde.move(to: a2); borde.addLine(to: b2)
                        ctx.stroke(borde, with: .color(tinta.opacity(oscuro ? (c.t ? 0.35 : 0.6) : (c.t ? 0.25 : 0.5))), lineWidth: c.t ? 0.8 : 1.1)
                    }
                    // nombres de las piezas sin insignia
                    for r in plano.recintos {
                        guard let t = r.lab ?? r.sub else { continue }
                        if r.lab != nil, let p = r.p, insignia(p) != nil { continue }
                        let c = f(r.centro, 0)
                        let txt = ctx.resolve(Text(t.uppercased()).font(.system(size: r.lab != nil ? 9 : 7.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(tinta.opacity(r.lab != nil ? 0.6 : 0.4)))
                        // solo si cabe en su pieza (los clósets y baños chicos quedan sin nombre en vez de pisar al vecino)
                        if txt.measure(in: CGSize(width: 400, height: 40)).width <= pisoDe(r, 0).boundingRect.width * 0.72 { ctx.draw(txt, at: c) }
                    }
                }
                ForEach(plano.recintos.filter { $0.lab != nil && $0.p != nil }) { r in
                    if let (n, c) = insignia(r.p!) {
                        let q = f(r.centro, 0)
                        HStack(spacing: 4) {
                            Text("\(n)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(.black)
                                .frame(minWidth: 15, minHeight: 15).background(c, in: Circle())
                            Text(r.lab!).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.primary).lineLimit(1).fixedSize()
                        }
                        .padding(.leading, 3).padding(.trailing, 7).padding(.vertical, 3)
                        .background(oscuro ? Color(red: 0.07, green: 0.08, blue: 0.11).opacity(0.92) : Color.white.opacity(0.95), in: Capsule())
                        .shadow(color: .black.opacity(oscuro ? 0 : 0.12), radius: 3, y: 1)
                        .overlay(Capsule().strokeBorder(c.opacity(0.45), lineWidth: 1))
                        .position(x: q.x, y: q.y - 16)
                        .allowsHitTesting(false)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { loc in
                guard let tocar else { return }
                // la pieza con nombre bajo el dedo (las sin nombre, como el walk-in, llevan a su pieza igual)
                if let r = plano.recintos.first(where: { $0.p != nil && pisoDe($0, 0).contains(loc) }), let p = r.p { tocar(p) }
            }
        }
        .aspectRatio(bw / (bh * 1.1), contentMode: .fit)
        .frame(maxWidth: 720, maxHeight: maxAlto)
        .frame(maxWidth: .infinity)
    }
}

// MARK: pantalla Ronda

struct RondaView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @State private var pieza: String?
    @State private var confirmar = false
    /// 1.29.0: tocar una pieza del plano (o su tarjeta) la abre en grande con sus equipos
    @State private var abrir: String? = ProcessInfo.processInfo.environment["HOGAR_DET"].flatMap { $0.hasPrefix("plano:") ? String($0.dropFirst(6).split(separator: ":").first ?? "") : nil }   // DEBUG: capturas (DET=plano:master)

    var body: some View {
        let todos = casa.ronda()
        let items = pieza.map { p in todos.filter { $0.pieza == p } } ?? todos
        let grupos = Array(NSOrderedSet(array: items.map(\.pieza))) as? [String] ?? []
        let apagables = items.filter(\.apagable).filter { $0.tipo != .ac }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let pl = casa.manifiesto?.plano {
                    Tarjeta(padding: 10) { PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { casa.e($0)?.estado == "on" },
                             tinte: { id in
                                 let xs = todos.filter { $0.pieza == id }
                                 guard !xs.isEmpty else { return nil }
                                 return xs.contains(where: \.alerta) ? (ItemRonda.coral, 0.3) : (.hogar("amber"), 0.26)
                             },
                             insignia: { id in
                                 let xs = todos.filter { $0.pieza == id }
                                 return xs.isEmpty ? nil : (xs.count, xs.contains(where: \.alerta) ? ItemRonda.coral : .hogar("amber"))
                             },
                             seleccion: pieza,
                             tocar: { id in abrir = id }) }
                }
                resumen(todos)
                if items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 38)).foregroundStyle(.green)
                        Text(pieza == nil ? "Todo apagado y cerrado" : "Nada pendiente aquí").font(.headline)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 30)
                }
                ForEach(grupos, id: \.self) { g in
                    let xs = items.filter { $0.pieza == g }.sorted { $0.tipo < $1.tipo }
                    Tarjeta(padding: 12) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Button { abrir = g } label: {
                                    HStack(spacing: 4) {
                                        Text(xs.first?.piezaNombre ?? g).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(casa.manifiesto?.plano?.recintos.contains { $0.p == g } != true)
                                Spacer()
                                if xs.contains(where: { $0.apagable && $0.tipo != .ac }) {
                                    Button { casa.apagar(xs.filter { $0.tipo != .ac }) } label: {
                                        Label("Apagar", systemImage: "power").font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.bordered).controlSize(.small).tint(.secondary)
                                }
                            }
                            ForEach(xs) { it in fila(it) }
                        }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, apagables.isEmpty ? 0 : 70)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .overlay(alignment: .bottom) {
            if !apagables.isEmpty {
                Button { confirmar = true } label: {
                    Label(pieza == nil ? "Apagar todo" : "Apagar todo aquí", systemImage: "power")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent).tint(.primary).foregroundStyle(Color(uiColor: .systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .confirmationDialog("¿Apagar \(apagables.count) \(apagables.count == 1 ? "cosa" : "cosas")?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Apagar") { casa.apagar(apagables) }
        } message: {
            Text("Luces, TV, música e interruptores. El A/C y las ventanas no se tocan.")
        }
        .navigationTitle("Ronda")
        .task { await casa.cargarRegistro() }
        .navigationDestination(item: $abrir) { id in
            if let p = casa.manifiesto?.piezas.first(where: { $0.id == id }) { PiezaPlanoView(pieza: p) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                InfoBoton(texto: "Lo que quedó encendido o abierto, pieza por pieza. Toca una pieza del plano para abrirla con sus equipos en su lugar. «Apagar todo» apaga luces, TV, música e interruptores; el A/C se apaga desde su fila y las ventanas solo se avisan.")
            }
        }
    }

    private func resumen(_ xs: [ItemRonda]) -> some View {
        let luces = xs.filter { $0.tipo == .luz }.count, ab = xs.filter(\.alerta).count
        let tv = xs.filter { $0.tipo == .tv }.count, ac = xs.filter { $0.tipo == .ac }.count
        let otros = xs.count - luces - ab - tv - ac
        return HStack(spacing: 6) {
            if luces > 0 { ChipDato(icono: "lightbulb.fill", texto: "\(luces) \(luces == 1 ? "luz" : "luces")", color: .hogar("amber")) }
            if ab > 0 { ChipDato(icono: "window.casement", texto: "\(ab) \(ab == 1 ? "abierta" : "abiertas")", color: ItemRonda.coral) }
            if tv > 0 { ChipDato(icono: "tv.fill", texto: tv == 1 ? "1 TV" : "\(tv) TV", color: .hogar("amber")) }
            if ac > 0 { ChipDato(icono: "snowflake", texto: ac == 1 ? "1 A/C" : "\(ac) A/C", color: .hogar("blue")) }
            if otros > 0 { ChipDato(icono: "power", texto: "\(otros) más", color: .secondary) }
            Spacer(minLength: 0)
            if pieza != nil {
                Button { withAnimation { pieza = nil } } label: { ChipDato(icono: "xmark", texto: "Toda la casa") }.buttonStyle(.plain)
            }
        }
    }

    private func fila(_ it: ItemRonda) -> some View {
        HStack(spacing: 10) {
            Button { nav.entidad = it.id } label: {
                HStack(spacing: 10) {
                    Icono(nombre: it.icono, tam: 18).foregroundStyle(it.color)
                        .frame(width: 34, height: 34).background(it.color.opacity(0.15), in: Circle())
                    Text(it.nombre).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(it.estado).font(.caption.weight(.semibold)).foregroundStyle(it.alerta ? it.color : .secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.tocable)
            if it.apagable {
                Button { casa.apagar([it]) } label: {
                    Image(systemName: "power").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 34, height: 34).background(Color.secondary.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Apagar \(it.nombre)")
            }
        }
    }
}

/// Ficha de «Ahora»: cuántas cosas quedan (o «Todo apagado»); abre Ronda.
struct FichaRonda: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        let xs = casa.ronda()
        let ab = xs.filter(\.alerta).count
        Ficha(icono: xs.isEmpty ? "mdi:home-circle-outline" : "mdi:home-search-outline",
              valor: xs.isEmpty ? "Todo apagado" : "\(xs.count) \(xs.count == 1 ? "pendiente" : "pendientes")",
              etiqueta: "Ronda", color: xs.isEmpty ? .hogar("green") : ab > 0 ? ItemRonda.coral : .hogar("amber"))
    }
}

// MARK: vista general en el inicio (1.31.0, pedido del dueño: «agrega la vista general en el landing de la app en iPad y iOS»)

/// Tarjeta «Casa» del inicio: el plano con lo que está encendido o abierto (como Ronda) y su cuenta; tocar el encabezado abre
/// Ronda, tocar una pieza la abre en grande con sus equipos. En la pared, todo se abre en el panel lateral.
struct PlanoCasa: View {
    @Environment(Casa.self) private var casa
    var abrirRonda: () -> Void
    var abrirPieza: ((String) -> Void)? = nil
    var maxAlto: CGFloat = .infinity
    @State private var pieza: String?

    var body: some View {
        if let pl = casa.manifiesto?.plano {
            let todos = casa.ronda()
            let ab = todos.filter(\.alerta).count
            VStack(alignment: .leading, spacing: 10) {
                Button(action: abrirRonda) {
                    HStack(spacing: 8) {
                        Text("Casa").font(.title3.bold()).foregroundStyle(.primary)
                        if todos.isEmpty {
                            ChipDato(icono: "checkmark", texto: "Todo apagado", color: .hogar("green"))
                        } else {
                            ChipDato(icono: "power", texto: "\(todos.count) \(todos.count == 1 ? "pendiente" : "pendientes")",
                                     color: ab > 0 ? ItemRonda.coral : .hogar("amber"))
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
                PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { casa.e($0)?.estado == "on" },
                         tinte: { id in
                             let xs = todos.filter { $0.pieza == id }
                             guard !xs.isEmpty else { return nil }
                             return xs.contains(where: \.alerta) ? (ItemRonda.coral, 0.3) : (.hogar("amber"), 0.26)
                         },
                         insignia: { id in
                             let xs = todos.filter { $0.pieza == id }
                             return xs.isEmpty ? nil : (xs.count, xs.contains(where: \.alerta) ? ItemRonda.coral : .hogar("amber"))
                         },
                         tocar: { id in if let abrirPieza { abrirPieza(id) } else { pieza = id } }, maxAlto: maxAlto)
            }
            .navigationDestination(item: $pieza) { id in
                if let p = casa.manifiesto?.piezas.first(where: { $0.id == id }) { PiezaPlanoView(pieza: p) }
            }
            .task {   // DEBUG (capturas): argumento «-planoPieza <id>» abre esa pieza en el plano
                let a = ProcessInfo.processInfo.arguments
                if let i = a.firstIndex(of: "-planoPieza"), i + 1 < a.count, pieza == nil, abrirPieza == nil {
                    try? await Task.sleep(for: .seconds(3)); pieza = a[i + 1]
                }
            }
        }
    }
}
