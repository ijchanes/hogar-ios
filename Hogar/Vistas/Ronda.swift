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
        /// 1.47.1: pieza → señales de quema de gas (caldera, su agua, calefón): la pieza se tiñe de calor (hogar_app.plano_app)
        let calor: [String: [String]]?
        /// 1.49.0 (Casa en vivo, capa Energía): pieza → su sensor de potencia (sensor.hogar_potencia_*)
        let potencia: [String: String]?
        /// 1.32.0: tramos de muro que se abren: con `e`, abierto si el sensor está «on» (corredera Living–Comedor de
        /// Terralta: cerrada = muro entero; abierta = muro hasta la mitad); sin `e`, siempre abiertos (Marbella sin muro)
        var puertas: [Puerta]?
        /// 1.50.0: access points (Wi-Fi sobre el plano): `k` = recinto donde está o `fuera` = no está en la planta
        let aps: [AP]?
        struct AP: Decodable, Hashable, Identifiable { let n, e: String; let k, fuera: String?; let pos: [Double]?; var id: String { e } }
        /// 1.49.3 (dueño: «la corredera de Living–Comedor no se puede editar»): `id` fijo → se edita como una ventana
        struct Puerta: Decodable, Hashable { var a, b: [Double]; let e: String?; var n: String?; var id: String? = nil }
        /// 1.36.0 (pedido del dueño 4-dic: «las ventanas marcadas en la vista general y en la de detalle, que cambien de color
        /// según su estado; no son dispositivos que se muevan»): todas las ventanas de los planos, como vidrio en su muro.
        /// `tipo` abatible | corredera; sin `e` (sin sensor) = cerrada
        let ventanas: [Ventana]?
        struct Ventana: Decodable, Hashable, Identifiable {
            let a, b: [Double]; let e: String?; let n: String?; let tipo: String?
            /// 1.42.0: id fijo (las ediciones de la app lo usan) y `z` = [antepecho, dintel] en fracción del alto del muro
            let id: String?
            let z: [Double]?
            /// 1.49.5: puerta de entrada (acceso, escalera); las demás puertas son interiores y se dejan abiertas
            var exterior: Bool? = nil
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
            /// 1.47.1 (dueño: «hay textos como hall tapados por muros; en dormitorio el ícono de presencia está lejísimos»): el
            /// ancla de la pieza (nombre, botón, íconos) es un punto bien adentro del polígono, cerca de su centro; el promedio
            /// de los vértices caía fuera o pegado a un muro en las piezas en L (Hall, Master)
            var centro: CGPoint {
                if let a = ancla, a.count == 2 { return CGPoint(x: a[0], y: a[1]) }
                return Self.polo(puntos)
            }

            nonisolated(unsafe) private static var polos: [String: CGPoint] = [:]   // solo se usa desde las vistas (hilo principal)
            static func polo(_ ps: [CGPoint]) -> CGPoint {
                let clave = ps.map { "\(Int($0.x)),\(Int($0.y))" }.joined(separator: ";")
                if let c = polos[clave] { return c }
                let n = CGFloat(max(1, ps.count))
                let prom = CGPoint(x: ps.map(\.x).reduce(0, +) / n, y: ps.map(\.y).reduce(0, +) / n)
                var path = Path(); path.addLines(ps); path.closeSubpath()
                let dBorde: (CGPoint) -> CGFloat = { p in
                    var m = CGFloat.greatestFiniteMagnitude
                    for i in ps.indices {
                        let a = ps[i], b = ps[(i + 1) % ps.count]
                        let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
                        let t = l2 > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) : 0
                        m = min(m, hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy)))
                    }
                    return m
                }
                let b = path.boundingRect
                var mejor = prom, nota = path.contains(prom) ? dBorde(prom) : -.greatestFiniteMagnitude
                for i in 0...24 { for j in 0...24 {
                    let p = CGPoint(x: b.minX + b.width * CGFloat(i) / 24, y: b.minY + b.height * CGFloat(j) / 24)
                    guard path.contains(p) else { continue }
                    // lo más adentro posible, con una leve preferencia por el centro
                    let s = dBorde(p) - 0.12 * hypot(p.x - prom.x, p.y - prom.y)
                    if s > nota { nota = s; mejor = p }
                } }
                polos[clave] = mejor
                return mejor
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

    /// Tinte del piso de una pieza en el plano: coral si hay algo abierto; ámbar si hay algo encendido. 1.44.0 (A + C): con
    /// luces, más intenso cuantas más hay (con tope), para que la luz se lea por pieza
    /// 1.47.0 (dueño: «keep it simple: eliminemos los dispositivos, dejemos las luces y en efecto de color los equipos de calor,
    /// frío y purificación»; «duchas también»; «agrega las 5 categorías, mientras más sutil mejor»). El piso de la pieza toma
    /// el color de su clima (o de la ducha) y en su rincón del fondo va un racimo de íconos chicos: música, TV, presencia,
    /// lavado y alerta (esta además marca el borde de la pieza en rojo).
    enum ClimaPlano {
        case frio, calor, puro, ducha
        var color: Color {
            switch self {
            case .frio: return .hogar("blue")
            case .calor: return Color(red: 0.95, green: 0.3, blue: 0.22)
            case .puro: return Color(red: 0.28, green: 0.8, blue: 0.68)
            case .ducha: return Color(red: 0.62, green: 0.86, blue: 0.95)   // vapor
            }
        }
        var icono: String { switch self { case .frio: return "snowflake"; case .calor: return "flame.fill"; case .puro: return "wind"; case .ducha: return "shower.fill" } }
        var texto: String { switch self { case .frio: return "Enfriando"; case .calor: return "Calentando"; case .puro: return "Purificando"; case .ducha: return "Duchándose" } }
    }

    struct EfectosPlano {
        var clima: ClimaPlano?
        var musica = false, tv = false, presencia = false, lavado = false, alerta = false
        static let rojo = Color(red: 0.95, green: 0.27, blue: 0.24)
        static let lavanda = Color(red: 0.64, green: 0.61, blue: 0.86)
        /// el color del piso: la ducha manda en su baño; después lavado/secado (lavanda, pedido del dueño 5-dic: en la Logia
        /// gana al calor del calefón); después el clima
        var colorPiso: Color? {
            if clima == .ducha { return clima?.color }
            if lavado { return Self.lavanda }
            return clima?.color
        }
        /// los íconos del racimo, en orden (el clima primero)
        var iconos: [(String, Color)] {
            var xs: [(String, Color)] = []
            if alerta { xs.append(("exclamationmark.triangle.fill", Self.rojo)) }
            if let clima { xs.append((clima.icono, clima.color)) }
            if musica { xs.append(("music.note", Color(red: 0.74, green: 0.62, blue: 0.98))) }
            if tv { xs.append(("tv", Color(red: 0.6, green: 0.72, blue: 1))) }
            if lavado { xs.append(("arrow.triangle.2.circlepath", Self.lavanda)) }
            if presencia { xs.append(("figure.stand", Color.white.opacity(0.85))) }
            return xs
        }
        var vacio: Bool { iconos.isEmpty }
    }

    /// DEBUG (capturas): «-planoClimaDemo living:frio+musica,logia:calor+lavado,…»
    private func efectosDemo(_ id: String) -> EfectosPlano? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-planoClimaDemo"), i + 1 < a.count else { return nil }
        var ef = EfectosPlano()
        for par in a[i + 1].split(separator: ",") {
            let kv = par.split(separator: ":").map(String.init)
            guard kv.count == 2, kv[0] == id else { continue }
            for t in kv[1].split(separator: "+").map(String.init) {
                switch t {
                case "frio": ef.clima = .frio
                case "calor": ef.clima = .calor
                case "puro": ef.clima = .puro
                case "ducha": ef.clima = .ducha
                case "musica": ef.musica = true
                case "tv": ef.tv = true
                case "presencia": ef.presencia = true
                case "lavado": ef.lavado = true
                case "alerta": ef.alerta = true
                default: break
                }
            }
        }
        return ef
    }

    func efectosPlano(_ id: String) -> EfectosPlano {
        if let d = efectosDemo(id) { return d }
        guard let pl = manifiesto?.plano, let pz = manifiesto?.piezas.first(where: { $0.id == id }) else { return EfectosPlano() }
        var ef = EfectosPlano()
        // solo lo de la pieza misma: el Master no hereda la ducha de su baño ni el clóset (subpiezas con sus propios efectos)
        let eqs = equiposPlano(pz, plano: pl, conHijas: false)
        // clima: una ducha en curso manda en su baño; frío y calor ganan a la purificación
        var puro = false
        if eqs.contains(where: { $0.id.hasPrefix("binary_sensor.ducha_") && e($0.id)?.estado == "on" }) { ef.clima = .ducha }
        for q in eqs where ef.clima == nil {
            guard let en = e(q.id) else { continue }
            let accion = en.attrs["hvac_action"] as? String
            switch q.clase {
            case .ac:
                if en.estado == "cool" || accion == "cooling" { ef.clima = .frio }
                else if en.estado == "heat" || accion == "heating" { ef.clima = .calor }
            case .termostato:
                if accion == "heating" { ef.clima = .calor }
            case .purificador:
                if en.estado == "on" { puro = true }
            default: break
            }
        }
        // caldera o calefón quemando (calefacción o agua caliente: dueño, «Logia está calentando el agua y no se ve encendida»)
        if ef.clima == nil, (pl.calor?[id] ?? []).contains(where: { e($0)?.estado == "on" }) { ef.clima = .calor }
        if ef.clima == nil && puro { ef.clima = .puro }
        // música y TV
        ef.musica = (pz.parlante.map { e($0.e)?.estado == "playing" } ?? false)
            || eqs.contains { $0.clase == .parlante && e($0.id)?.estado == "playing" }
        ef.tv = (pz.tv.map { ["on", "playing", "paused", "idle"].contains(e($0.e)?.estado ?? "") } ?? false)
            || eqs.contains { $0.clase == .tv && activo($0) }
        // presencia (sensor de la pieza)
        ef.presencia = pz.presencia.map { e($0)?.estado == "on" } ?? false
        // lavado: lavadora, secadora o lavavajillas en ciclo
        ef.lavado = eqs.contains { q in ["lavadora", "secadora", "lavavajillas"].contains { q.id.contains($0) } && activo(q) }
        // alerta: detector de humo, CO o agua del área de la pieza; la puerta principal abierta más de 2 min
        let norm = { (t: String) in t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let nombres = [pz.nombre, pz.titulo, pz.corto].compactMap { $0 }.map(norm)
        for d in manifiesto?.seguridad?.detectores ?? [] where e(d.e)?.estado == "on" {
            guard let area = d.n.components(separatedBy: "·").last.map({ norm($0.trimmingCharacters(in: .whitespaces)) }), !area.isEmpty else { continue }
            if nombres.contains(where: { $0.contains(area) || area.contains($0) }) { ef.alerta = true }
        }
        if let puerta = manifiesto?.seguridad?.puerta, let en = e(puerta), en.estado == "on", Date().timeIntervalSince(en.cambio) > 120,
           pz.puertas.contains(puerta) || (pz.aperturas ?? []).contains(where: { $0.e == puerta }) { ef.alerta = true }
        return ef
    }

    func climaPlano(_ id: String) -> ClimaPlano? { efectosPlano(id).clima }

    func tintePlano(_ id: String, _ todos: [ItemRonda]) -> (Color, Double)? {
        if let c = efectosPlano(id).colorPiso { return (c, 0.36) }
        let xs = todos.filter { $0.pieza == id }
        // 1.60.0 (idea 1, «el plano respira»): A/C prendido con una ventana de la pieza abierta = coral (se escapa el aire)
        if let pz = manifiesto?.piezas.first(where: { $0.id == id }) {
            if let a = pz.ac, let s = e(a)?.estado, !["off", "unavailable", "unknown", ""].contains(s),
               pz.ventanas.contains(where: { e($0)?.estado == "on" }) { return (ItemRonda.coral, 0.34) }
        }
        let simular = ProcessInfo.processInfo.arguments.contains("-planoSimular")   // DEBUG (capturas de noche)
        let luces = simular ? (manifiesto?.piezas.first { $0.id == id }?.luces.count ?? 0) : xs.filter { $0.tipo == .luz }.count
        // 1.60.0 (idea 1): sin luces, una pieza con alguien adentro (su sensor de presencia) queda con un verde tenue
        let conGente = manifiesto?.piezas.first(where: { $0.id == id })?.presencia.flatMap { e($0)?.estado } == "on"
        guard !xs.isEmpty || luces > 0 else { return conGente ? (EscalaCapa.presencia, 0.16) : nil }
        // 1.47.0: una ventana abierta ya se ve en su muro (coral); el piso queda para la luz y el clima
        guard xs.contains(where: { $0.tipo == .luz }) || luces > 0 else { return conGente ? (EscalaCapa.presencia, 0.16) : nil }
        guard ["A", "AC", "C"].contains(PiezaPlanoView.estiloLuz), luces > 0 else { return (.hogar("amber"), 0.26) }
        return (.hogar("amber"), min(0.34, 0.14 + 0.05 * Double(luces)))
    }

    func apagar(_ items: [ItemRonda]) {
        for it in items where it.apagable { servicio("homeassistant", "turn_off", entidad: it.id) }
    }
}

// MARK: plano isométrico

/// La planta en isométrico, como maqueta: pisos teñidos por pieza, muros bajos con caras y, encima, la insignia de cada pieza.
/// Siempre sobre fondo oscuro (como los nodos del flujo). Tocar una pieza llama `tocar(id)`.
struct PlanoIso: View, Animatable {
    /// giro, zoom y desplazamiento se interpolan juntos: el plano se redibuja (nítido) en cada cuadro de la animación
    var animatableData: AnimatablePair<Double, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get { AnimatablePair(giro, AnimatablePair(zoom, AnimatablePair(dx, dy))) }
        set { giro = newValue.first; zoom = newValue.second.first; dx = newValue.second.second.first; dy = newValue.second.second.second }
    }
    let plano: Manifiesto.Plano
    /// 1.42.0: las ventanas con las ediciones del dueño (nil = las del plano)
    var ventanas: [Manifiesto.Plano.Ventana]? = nil
    /// estado de las puertas del plano (las sin sensor, siempre abiertas)
    var abierta: (String) -> Bool = { _ in false }
    /// color y opacidad del piso de una pieza (nil = neutro)
    var tinte: (String) -> (Color, Double)? = { _ in nil }
    /// insignia de una pieza: cuenta y color (nil = solo el nombre)
    var insignia: (String) -> (Int, Color)? = { _ in nil }
    /// 1.53.0: piezas cuyo nombre dibuja la capa (Casa en vivo lo acuesta en el piso junto a su cifra)
    var nombreAparte: (String) -> Bool = { _ in false }
    var seleccion: String? = nil
    var tocar: ((String) -> Void)? = nil
    /// 1.60.0 (idea 9): dos dedos sobre una pieza, hacia arriba (true) o abajo
    var deslizar: ((String, Bool) -> Void)? = nil
    /// alto máximo (la pared: el plano no crece más que su tarjeta)
    var maxAlto: CGFloat = .infinity
    /// 1.44.0: ancho máximo (720 en las tarjetas; sin tope en la pantalla completa) y giro de la vista en pasos de 90°
    var maxAncho: CGFloat = 720
    /// giro en cuartos de vuelta; 1.44.2: continuo y animable (PlanoIso es Animatable), sin saltos de 90°
    var giro: Double = 0
    /// 1.44.1: espacio de coordenadas donde reportar el rectángulo de cada pieza (PiezasPlanoKey), para el zoom a pieza
    var espacio: String? = nil
    /// 1.45.0 (dueño: «el zoom está muy poco natural, salta y enfoca cualquier pieza»): el zoom ya no agranda una imagen; la
    /// lámina se dibuja a esa escala (alrededor del centro de la vista) y desplazada (dx, dy)
    var zoom: CGFloat = 1
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    /// llena todo el espacio (pantalla completa), sin la proporción de la tarjeta
    var llenar = false
    /// capa de detalle (equipos y luces) que aparece al acercarse: recibe la proyección plano → pantalla y el giro entero
    /// 1.46.0: los nombres de las piezas en el piso (la pantalla completa acercada pone los suyos, como botones)
    var nombres = true
    var capa: ((@escaping (CGPoint) -> CGPoint, Int) -> AnyView)? = nil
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
    /// 1.53.0 (dueño, opción «solo piezas grandes»): sin nombre los baños, walk-in, clósets, hall, pallier y terrazas; su forma ya los dice
    static func piezaMenor(_ r: Manifiesto.Plano.Recinto) -> Bool {
        if r.terraza == true || r.p == nil { return true }
        let k = (r.k + " " + (r.lab ?? r.sub ?? "")).folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return ["bano", "walk", "closet", "clóset", "hall", "palier", "pallier", "terraza", "datacenter", "ascensor", "pasillo"].contains { k.contains($0) }
    }

    /// 1.53.0: la puerta de acceso (exterior con sensor) que toca el piso de este recinto, abierta
    static func accesoAbierto(_ r: Manifiesto.Plano.Recinto, _ vs: [Manifiesto.Plano.Ventana], _ abierta: (String) -> Bool) -> Bool {
        let xs = r.puntos.map(\.x), ys = r.puntos.map(\.y)
        let caja = CGRect(x: xs.min()! - 6, y: ys.min()! - 6, width: xs.max()! - xs.min()! + 12, height: ys.max()! - ys.min()! + 12)
        return vs.contains { v in
            guard v.exterior == true, v.tipo == "puerta", let e = v.e else { return false }
            let m = CGPoint(x: (v.pa.x + v.pb.x) / 2, y: (v.pa.y + v.pb.y) / 2)
            return caja.contains(m) && abierta(e)
        }
    }

    /// Una ventana dibujada como vidrio en la cara de su muro (entre 30 % y 85 % del alto): celeste cerrada, coral abierta.
    /// Corredera = dos hojas (parante al medio); abatible = una hoja con la «V» de su bisagra.
    static func vidrio(_ ctx: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, h: CGFloat, tipo: String?, abierta: Bool, oscuro: Bool, sinSensor: Bool = false,
                       z1 zi: CGFloat? = nil, z2 zs: CGFloat? = nil, interior: Bool = false) {
        // puerta con sensor (1.36.0): hoja a todo el alto, madera cerrada, coral abierta, con su manilla
        if tipo == "puerta" {
            // 1.49.5 (dueño: «todas las puertas interiores que hoy eran dibujadas déjalas abiertas, sin nada», las dos casas):
            // el muro va cortado; sin sensor o abierta no se dibuja; con sensor y cerrada, la hoja de madera
            if interior && (sinSensor || abierta) { return }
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
        // 1.49.2 (dueño: «la corredera del clóset es de madera»): al editarla quedó en 0,03 y pasaba a vidrio: < 0,15 = puerta
        if tipo == "corredera", (zi ?? 0.3) < 0.15 {   // puerta corredera de piso a techo (walk-in del Master)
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
    /// marco + riel y dos hojas (madera: Living–Comedor y walk-in, 1.45.0). Cerrada, las hojas cubren el vano con su traslape al medio; abierta, quedan
    /// apiladas en el primer 40 % y el resto del vano queda libre (sin la línea coral en el piso de antes).
    static func correderaPiso(_ ctx: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, h: CGFloat, abierta: Bool, oscuro: Bool,
                              madera: Bool = false) {
        let p = { (q: CGPoint, z: CGFloat) in CGPoint(x: q.x, y: q.y - z) }
        let lerp = { (t: CGFloat) in CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        let tope = h * 0.95
        let marcoC = oscuro ? Color(white: 0.75) : Color(red: 0.36, green: 0.38, blue: 0.44)
        let hojaC: Color = madera ? Color(red: 0.62, green: 0.45, blue: 0.3) : Color(red: 0.35, green: 0.68, blue: 0.95)
        // riel y dintel
        if !madera {
            var riel = Path(); riel.move(to: p(a, 0)); riel.addLine(to: p(b, 0)); riel.move(to: p(a, tope)); riel.addLine(to: p(b, tope))
            ctx.stroke(riel, with: .color(marcoC.opacity(0.8)), lineWidth: 1)
        }
        // 1.49.3 (dueño: «el ideal: si está cerrada usa todo el espacio con una puerta de madera; si está abierta no queda
        // nada», clóset y comedor): la de madera es una sola hoja de lado a lado, y abierta no se dibuja (el muro está cortado)
        if madera {
            guard !abierta else { return }
            var hoja = Path(); hoja.addLines([p(a, 0), p(b, 0), p(b, tope), p(a, tope)]); hoja.closeSubpath()
            ctx.fill(hoja, with: .color(hojaC.opacity(oscuro ? 0.8 : 0.66)))
            ctx.stroke(hoja, with: .color(hojaC.opacity(0.95)), lineWidth: 1)
            let m = lerp(0.9)
            var tir = Path(); tir.move(to: p(m, h * 0.4)); tir.addLine(to: p(m, h * 0.55))
            ctx.stroke(tir, with: .color(marcoC), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            return
        }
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

    /// 1.49.3: correderas de piso a techo (clóset): su tramo de muro se corta para que, abierta, el vano quede vacío
    static func vanosPiso(_ vs: [Manifiesto.Plano.Ventana]) -> [(CGPoint, CGPoint)] {
        vs.filter { ($0.tipo == "corredera" && $0.z1 < 0.15) || ($0.tipo == "puerta" && $0.exterior != true) }.map { ($0.pa, $0.pb) }
    }

    /// El muro a→b sin los vanos que caen sobre él (colineales, a < 3 px de la recta): devuelve los tramos que quedan
    static func cortarVanos(_ a: CGPoint, _ b: CGPoint, _ vanos: [(CGPoint, CGPoint)]) -> [(CGPoint, CGPoint)] {
        let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
        guard l2 > 0 else { return [(a, b)] }
        let l = l2.squareRoot()
        let t = { (q: CGPoint) in ((q.x - a.x) * dx + (q.y - a.y) * dy) / l2 }
        let dist = { (q: CGPoint) in abs((q.x - a.x) * dy - (q.y - a.y) * dx) / l }
        var cortes: [(CGFloat, CGFloat)] = []
        // 1.52.1: 6 (antes 3): las piezas vecinas quedan a 4–5 unidades (el grosor del muro) y la puerta de una no cortaba el muro
        // de la otra (dueño: «faltan muchísimas puertas»)
        for (u, v) in vanos where dist(u) < 6 && dist(v) < 6 {
            let t0 = max(0, min(t(u), t(v))), t1 = min(1, max(t(u), t(v)))
            if t1 - t0 > 0.001 { cortes.append((t0, t1)) }
        }
        guard !cortes.isEmpty else { return [(a, b)] }
        var out: [(CGPoint, CGPoint)] = [], desde: CGFloat = 0
        let pt = { (s: CGFloat) in CGPoint(x: a.x + dx * s, y: a.y + dy * s) }
        for (t0, t1) in cortes.sorted(by: { $0.0 < $1.0 }) {
            if t0 > desde + 0.001 { out.append((pt(desde), pt(t0))) }
            desde = max(desde, t1)
        }
        if desde < 0.999 { out.append((pt(desde), b)) }
        return out
    }

    /// 1.52.1: ¿el tramo cae sobre el muro a→b (colineal y superpuesto)?
    static func sobre(_ t: (CGPoint, CGPoint), _ a: CGPoint, _ b: CGPoint) -> Bool {
        let r = cortarVanos(a, b, [t])
        return !(r.count == 1 && hypot(r[0].0.x - a.x, r[0].0.y - a.y) < 0.5 && hypot(r[0].1.x - b.x, r[0].1.y - b.y) < 0.5)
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
    private func alto(_ r: Manifiesto.Plano.Recinto) -> CGFloat { r.terraza == true ? 5 : r.hueco == true ? 28 : 21 * corte }
    /// 1.44.0 (A + C, elegida por el dueño el 4-dic): en la vista de la casa los muros van cortados a ~1 m (se ve el interior y
    /// baja el ruido) y la luz se lee por pieza (el tinte del piso), no por ampolleta
    private var corte: CGFloat { ["A", "AC"].contains(PiezaPlanoView.estiloLuz) ? 0.5 : 1 }

    var body: some View {
        // giro (1.44.0): la planta rota 90° × giro alrededor de su centro antes de proyectarla; el orden de dibujo usa lo rotado
        let pts0 = plano.recintos.flatMap(\.puntos)
        let cx = ((pts0.map(\.x).min() ?? 0) + (pts0.map(\.x).max() ?? 0)) / 2, cy = ((pts0.map(\.y).min() ?? 0) + (pts0.map(\.y).max() ?? 0)) / 2
        let th = giro * .pi / 2, co = CGFloat(cos(th)), si = CGFloat(sin(th))
        let R: (CGPoint) -> CGPoint = { p in
            let x = p.x - cx, y = p.y - cy
            return CGPoint(x: x * co - y * si + cx, y: x * si + y * co + cy)
        }
        let prof: (CGPoint, CGPoint) -> CGFloat = { let a = R($0), b = R($1); return (a.x + a.y + b.x + b.y) / 2 }
        let todos = pts0.map { Self.iso(R($0)) }
        let x0 = todos.map(\.x).min() ?? 0, x1 = todos.map(\.x).max() ?? 1
        let y0 = todos.map(\.y).min() ?? 0, y1 = todos.map(\.y).max() ?? 1
        let bw = x1 - x0, bh = y1 - y0
        GeometryReader { g in
            // 24 pt arriba para los muros y las insignias de la fila de atrás
            let k0 = min(g.size.width / bw, (g.size.height - 24) / bh) * (llenar ? 0.86 : 1)
            let k = k0 * zoom
            let ox = (g.size.width - bw * k) / 2 + dx, oy = 24 + (g.size.height - 24 - bh * k) / 2 + dy
            let f: (CGPoint, CGFloat) -> CGPoint = { p, _ in
                let q = Self.iso(R(p))
                return CGPoint(x: (q.x - x0) * k + ox, y: (q.y - y0) * k + oy)
            }
            // la misma proyección sin zoom (los rectángulos de las piezas se reportan así)
            let ox0 = (g.size.width - bw * k0) / 2, oy0 = 24 + (g.size.height - 24 - bh * k0) / 2
            let f0: (CGPoint) -> CGPoint = { p in let q = Self.iso(R(p)); return CGPoint(x: (q.x - x0) * k0 + ox0, y: (q.y - y0) * k0 + oy0) }
            let vueltas = ((Int(giro.rounded()) % 4) + 4) % 4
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
                        // 1.64.0 (dueño: «el ascensor podría no tener altura, genera mucho ruido visual; dejarlo negro»): pozo negro a ras de piso
                        if r.k == "ascensor" { ctx.fill(piso, with: .color(Color(white: oscuro ? 0.04 : 0.74))); continue }   // 1.64.1: gris en modo claro (negro era muy intenso)
                        if r.hueco == true { ctx.fill(piso, with: .color(oscuro ? Color(red: 0.02, green: 0.03, blue: 0.04).opacity(0.9) : tinta.opacity(0.35))); continue }
                        // 1.53.0 (dueño: «quiero que sea distinto porque marca el centro de la casa y por donde se accede; si la
                        // puerta de acceso está abierta se ilumina, cerrada queda apagada»): el pallier con piso propio (piedra
                        // con trama fina); con la puerta de acceso abierta, luz cálida contenida en su piso
                        if r.p == nil {
                            let luz = Self.accesoAbierto(r, ventanas ?? plano.ventanas ?? [], abierta)
                            let piedra = Color(red: 0.42, green: 0.40, blue: 0.37)
                            let calida = Color(red: 1, green: 0.78, blue: 0.45)
                            ctx.fill(piso, with: .color(luz ? calida.opacity(oscuro ? 0.32 : 0.4) : piedra.opacity(oscuro ? 0.28 : 0.22)))
                            ctx.drawLayer { l in
                                l.clip(to: piso)
                                let caja = piso.boundingRect
                                var trama = Path()
                                var x = caja.minX - caja.height
                                while x < caja.maxX { trama.move(to: CGPoint(x: x, y: caja.maxY)); trama.addLine(to: CGPoint(x: x + caja.height * 0.6, y: caja.minY)); x += 5 }
                                l.stroke(trama, with: .color((luz ? calida : tinta).opacity(luz ? 0.55 : (oscuro ? 0.16 : 0.14))), lineWidth: 0.6)
                                if luz {
                                    l.addFilter(.blur(radius: 12))
                                    let c = CGPoint(x: caja.midX, y: caja.midY)
                                    l.fill(Path(ellipseIn: CGRect(x: c.x - caja.width * 0.45, y: c.y - caja.height * 0.45, width: caja.width * 0.9, height: caja.height * 0.9)),
                                           with: .color(calida.opacity(oscuro ? 0.6 : 0.45)))
                                }
                            }
                            ctx.stroke(piso, with: .color(luz ? calida : tinta.opacity(oscuro ? 0.45 : 0.3)), lineWidth: luz ? 1.2 : 0.8)
                            continue
                        }
                        let t = r.p.flatMap(tinte)
                        ctx.fill(piso, with: .color(t.map { $0.0.opacity($0.1 * (oscuro ? 1 : 1.15)) } ?? tinta.opacity(oscuro ? 0.06 : 0.05)))
                        if let t, r.lab != nil {
                            let c = f(r.centro, 0)
                            // 1.53.0: el brillo queda dentro de los muros de su pieza (antes se derramaba a las vecinas)
                            ctx.drawLayer { l in
                                l.clip(to: piso)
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
                    let correderas = (plano.puertas ?? []).filter { $0.e != nil }
                    let tramos = (plano.puertas ?? []).map { (CGPoint(x: $0.a[0], y: $0.a[1]), CGPoint(x: $0.b[0], y: $0.b[1])) }
                    let vanos = Self.vanosPiso(ventanas ?? plano.ventanas ?? [])
                    let hMuro = 21 * corte * min(1.4, max(0.7, k0 * 1.6)) * zoom
                    for r in plano.recintos where r.k != "ascensor" {   // 1.64.0: el ascensor sin muros (solo el pozo negro)
                        let ps = r.puntos, h = alto(r) * min(1.4, max(0.7, k0 * 1.6)) * zoom
                        for i in ps.indices {
                            let a = ps[i], b = ps[(i + 1) % ps.count]
                            // 1.52.1 (dueño: «dibujaste muros que no existen; del hall al living es abierto»): antes un tramo abierto solo
                            // quitaba el muro si coincidía exacto con un borde entero de la pieza; ahora todo tramo de `puertas` corta el
                            // muro donde cae (en cualquiera de las dos piezas) y la corredera con sensor se dibuja en su propio tramo
                            for c in correderas {
                                let t = (CGPoint(x: c.a[0], y: c.a[1]), CGPoint(x: c.b[0], y: c.b[1]))
                                if Self.sobre(t, a, b), !caras.contains(where: { $0.cor != nil && Self.mismoTramo(($0.a, $0.b), t.0, t.1) }) {
                                    caras.append(Cara(a: t.0, b: t.1, h: h, t: false, d: prof(t.0, t.1), cor: c.e.map(abierta) ?? true))
                                }
                            }
                            for (u, w) in Self.cortarVanos(a, b, vanos + tramos) { caras.append(Cara(a: u, b: w, h: h, t: r.terraza == true, d: prof(u, w))) }
                        }
                    }
                    // ventanas: justo después de su muro (mismo fondo + un poco)
                    for v in ventanas ?? plano.ventanas ?? [] {
                        caras.append(Cara(a: v.pa, b: v.pb, h: hMuro, t: false, d: prof(v.pa, v.pb) + 0.6, v: v))
                    }
                    for c in caras.sorted(by: { $0.d < $1.d }) {
                        if let ab = c.cor { Self.correderaPiso(&ctx, f(c.a, 0), f(c.b, 0), h: c.h, abierta: ab, oscuro: oscuro, madera: true); continue }   // 1.45.0: la Living–Comedor es de madera (dueño)
                        if let v = c.v {
                            Self.vidrio(&ctx, f(c.a, 0), f(c.b, 0), h: c.h, tipo: v.tipo, abierta: v.e.map(abierta) ?? false, oscuro: oscuro, sinSensor: v.e == nil, z1: v.z1, z2: v.z2, interior: v.exterior != true)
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
                    for r in plano.recintos where nombres {
                        guard let t = r.lab ?? r.sub, !Self.piezaMenor(r) else { continue }
                        if r.lab != nil, let p = r.p, insignia(p) != nil || nombreAparte(p) { continue }
                        let c = f(r.centro, 0)
                        let txt = ctx.resolve(Text(t.uppercased()).font(.system(size: r.lab != nil ? 9 : 7.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(tinta.opacity(r.lab != nil ? 0.6 : 0.4)))
                        // solo si cabe en su pieza (los clósets y baños chicos quedan sin nombre en vez de pisar al vecino)
                        if txt.measure(in: CGSize(width: 400, height: 40)).width <= pisoDe(r, 0).boundingRect.width * 0.72 { ctx.draw(txt, at: c) }
                    }
                }
                // detalle al acercarse: aparece de a poco entre 1,7× y 2,3×
                if let capa { capa({ f($0, 0) }, vueltas) }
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
            .preference(key: PiezasPlanoKey.self, value: {
                guard let espacio else { return [:] }
                let o = g.frame(in: .named(espacio)).origin
                var d: [String: CGRect] = [:]
                for r in plano.recintos where r.p != nil && r.hueco != true && r.terraza != true {
                    var pp = Path(); pp.addLines(r.puntos.map(f0)); pp.closeSubpath()
                    let b = pp.boundingRect.offsetBy(dx: o.x, dy: o.y)
                    d[r.p!] = d[r.p!].map { $0.union(b) } ?? b
                }
                return d
            }())
            .contentShape(Rectangle())
            .onTapGesture { loc in
                guard let tocar else { return }
                // la pieza con nombre bajo el dedo (las sin nombre, como el walk-in, llevan a su pieza igual)
                if let r = plano.recintos.first(where: { $0.p != nil && pisoDe($0, 0).contains(loc) }), let p = r.p { tocar(p) }
            }
            .overlay {
                if let deslizar {
                    DosDedos { loc, arriba in
                        if let r = plano.recintos.first(where: { $0.p != nil && pisoDe($0, 0).contains(loc) }), let p = r.p { deslizar(p, arriba) }
                    }
                }
            }
        }
        .modifier(ProporcionPlano(r: llenar ? nil : bw / (bh * 1.1)))
        .frame(maxWidth: maxAncho, maxHeight: maxAlto)
        .frame(maxWidth: .infinity)
    }
}

// MARK: pantalla Ronda

/// 1.49.0: Ronda pasó a ser «Casa en vivo» (CasaEnVivo.swift); el nombre del tipo queda para no tocar las hojas que la abren
struct RondaView: View {
    var body: some View { CasaEnVivoView() }
}

/// Ficha de «Ahora»: el estado general de la casa (1.49.0: «Todo en orden» o «N para mirar»); abre Casa en vivo.
struct FichaRonda: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        let m = casa.paraMirar()
        let n = m.abiertas + m.alertas.count
        Ficha(icono: n == 0 ? "mdi:home-circle-outline" : "mdi:home-alert-outline",
              valor: n == 0 ? "Todo en orden" : "\(n) para mirar",
              etiqueta: "Casa en vivo", color: n == 0 ? .hogar("green") : m.alertas.isEmpty ? ItemRonda.coral : Casa.EfectosPlano.rojo)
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
    var maxAncho: CGFloat = 720
    @State private var pieza: String?
    /// 1.44.0 (dueño: «verla a pantalla completa y poder navegarla»). DEBUG (capturas): «-planoCompleto»
    @State private var completo = ProcessInfo.processInfo.arguments.contains("-planoCompleto")

    var body: some View {
        if let pl = casa.manifiesto?.plano {
            let todos = casa.ronda()
            let ab = todos.filter(\.alerta).count
            VStack(alignment: .leading, spacing: 10) {
                Button(action: abrirRonda) {
                    HStack(spacing: 8) {
                        Text(casa.sitio.titulo).font(.title3.bold()).foregroundStyle(.primary)   // 1.64.0: Terralta / Bahía Bonita (antes «Casa»)
                        // 1.49.0: el estado general (como Casa en vivo), ya no los pendientes para salir
                        let m = casa.paraMirar(), n = m.abiertas + m.alertas.count
                        if n == 0 {
                            ChipDato(icono: "checkmark", texto: "Todo en orden", color: .hogar("green"))
                        } else {
                            ChipDato(icono: m.alertas.isEmpty ? "eye" : "exclamationmark.triangle.fill", texto: "\(n) para mirar",
                                     color: m.alertas.isEmpty ? ItemRonda.coral : Casa.EfectosPlano.rojo)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
                .padding(.trailing, 44)
                .overlay(alignment: .trailing) {
                    Button { completo = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 14, weight: .semibold))
                            .frame(width: 34, height: 34).background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.tocable)
                    .accessibilityLabel("Casa en vivo a pantalla completa")
                }
                PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { casa.e($0)?.estado == "on" },
                         tinte: { id in casa.tintePlano(id, todos) },
                         tocar: { id in if let abrirPieza { abrirPieza(id) } else { pieza = id } },
                         deslizar: { id, arriba in casa.gestoPieza(id, arriba: arriba) },   // 1.60.0 (idea 9)
                         maxAlto: maxAlto, maxAncho: maxAncho,
                         capa: { f, _ in AnyView(EfectosPlanoCapa(plano: pl, f: f)) })
                OtroSitioMini(alto: Pared.activo ? 58 : 52)   // 1.60.1: franja propia bajo el plano (antes encima, tapaba)
            }
            .navigationDestination(item: $pieza) { id in
                if let p = casa.manifiesto?.piezas.first(where: { $0.id == id }) { PiezaPlanoView(pieza: p) }
            }
            // 1.52.2 (dueño: «Casa en vivo debiera reemplazar a la vista sola en iOS y iPad»)
            .fullScreenCover(isPresented: $completo) {
                NavigationStack { CasaEnVivoView(completa: true) }.environment(casa).environment(Navegador())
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

// MARK: plano a pantalla completa (1.44.0)

/// La casa a pantalla completa (dueño, 4-dic: «verla a pantalla completa y, una vez ahí, poder navegarla»): pellizcar para
/// acercar, arrastrar para moverse, doble toque para acercarse ahí (o volver), girar la vista 90°, tocar una pieza para abrirla.
/// Abajo, los pendientes de la Ronda en cápsulas; arriba, cerrar y girar.
/// Rectángulo (en el espacio de la pantalla completa, sin zoom) del piso de cada pieza
struct PiezasPlanoKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}

/// 1.46.0 (dueño: «al hacer zoom hay artefactos fantasmas…; mientras haces zoom se prenden luces; con zoom es muy difícil
/// entrar a la pieza correcta; esto sirve para el control de luces más visual»): ningún toque cuenta durante un gesto ni
/// 0,35 s después; el nombre de cada pieza es un botón para abrirla.
/// 1.46.2 (dueño: «si hago zoom y me desplazo la vista se ve cortada y luego dibuja; lo activo se debiera ver siempre (refri,
/// secadora); hay dormitorios sin label que no puedo entrar»): el plano vuelve a redibujarse en vivo cuadro a cuadro (la
/// imagen congelada de 1.46.0 solo cubría la pantalla); los fantasmas se evitan con la capa sin animaciones propias. Lo
/// encendido (luces y equipos activos) se ve a cualquier zoom; acercado se suman las luces apagadas y un botón por pieza
/// (todas, con o sin nombre en el plano). Tocar el piso acerca y centra esa pieza; no abre nada.
struct PlanoCompleto: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    @Environment(\.colorScheme) private var esquema
    /// 1.52.2 (dueño: «Casa en vivo debiera reemplazar a la vista sola»): dentro de Casa en vivo (capa Ahora) sin su barra, sin el
    /// resumen de abajo y sin ocupar la pantalla; conserva pellizco, arrastre, giro, doble toque y las luces al acercarse
    var incrustado = false
    /// zoom y desplazamiento (sin el gesto en curso)
    @State private var z: CGFloat = 1
    @State private var d: CGSize = .zero
    /// pellizco en curso: magnitud y dónde empezó (el zoom queda anclado bajo los dedos)
    @GestureState private var pin: (m: CGFloat, s: CGPoint) = (1, .zero)
    @GestureState private var arrastre: CGSize = .zero
    @State private var giro: Int = {   // DEBUG (capturas): «-planoGiro N» abre la casa girada
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-planoGiro"), i + 1 < a.count, let n = Int(a[i + 1]) { return n }
        return 0
    }()
    @State private var pieza: Manifiesto.Pieza?
    @State private var rects: [String: CGRect] = [:]
    @State private var ronda = false
    @State private var lienzo: CGSize = .zero
    @State private var ctl = Control()

    /// estado que leen los toques sin redibujar nada
    final class Control {
        var gesto = false
        var bloqueo = Date.distantPast
        var libre: Bool { !gesto && Date() > bloqueo }
        func soltar() { gesto = false; bloqueo = Date().addingTimeInterval(0.35) }
    }

    /// centro alrededor del que PlanoIso escala (24 pt arriba reservados)
    private func centro(_ s: CGSize) -> CGPoint { CGPoint(x: s.width / 2, y: 12 + s.height / 2) }

    /// zoom y desplazamiento efectivos con el pellizco y el arrastre en curso
    private func vista(_ p0: CGPoint) -> (CGFloat, CGSize) {
        let m = pin.m
        return (z * m, CGSize(width: (pin.s.x - p0.x) * (1 - m) + d.width * m + arrastre.width,
                              height: (pin.s.y - p0.y) * (1 - m) + d.height * m + arrastre.height))
    }

    var body: some View {
        let todos = casa.ronda()
        let ab = todos.filter(\.alerta).count
        GeometryReader { g in
            let p0 = centro(g.size)
            let (e, o) = vista(p0)
            ZStack(alignment: .topLeading) {
                if !incrustado { Rectangle().fill(esquema == .dark
                    ? AnyShapeStyle(RadialGradient(colors: [Color(red: 0.11, green: 0.13, blue: 0.19), Color(red: 0.05, green: 0.055, blue: 0.075)],
                                                   center: .center, startRadius: 20, endRadius: max(g.size.width, g.size.height) * 0.7))
                    : AnyShapeStyle(Color(uiColor: .systemGroupedBackground)))
                    .ignoresSafeArea() }
                PlanoRender(zoom: e, o: o, giro: giro, tam: g.size, ctl: ctl,
                            entrar: { entrar($0) }, abrir: { id in pieza = casa.manifiesto?.piezas.first { $0.id == id } },
                            rects: $rects)
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
            .contentShape(Rectangle())
            .highPriorityGesture(SpatialTapGesture(count: 2).onEnded { t in
                guard ctl.libre else { return }
                if z > 1.3 { animar(1, .zero) }
                else {   // acercarse donde se tocó (ese punto queda donde está)
                    let m: CGFloat = 2.4
                    animar(z * m, CGSize(width: (t.location.x - p0.x) * (1 - m) + d.width * m,
                                         height: (t.location.y - p0.y) * (1 - m) + d.height * m))
                }
            })
            .simultaneousGesture(MagnifyGesture()
                .updating($pin) { v, st, _ in st = (v.magnification, v.startLocation) }
                .onChanged { _ in ctl.gesto = true }
                .onEnded { v in
                    let m = min(6 / z, max(0.5 / z, v.magnification))
                    let nd = CGSize(width: (v.startLocation.x - p0.x) * (1 - m) + d.width * m,
                                    height: (v.startLocation.y - p0.y) * (1 - m) + d.height * m)
                    fijar(z * m, nd)
                    ctl.soltar()
                    if z < 1.05 { animar(1, .zero) }
                })
            .simultaneousGesture(DragGesture(minimumDistance: 8)
                .updating($arrastre) { v, st, _ in st = v.translation }
                .onChanged { _ in ctl.gesto = true }
                .onEnded { v in
                    // con el pellizco todavía en curso, el arrastre se guarda en la escala de antes del pellizco
                    let m = pin.m
                    fijar(z, CGSize(width: d.width + v.translation.width / m, height: d.height + v.translation.height / m))
                    ctl.soltar()
                })
            .onAppear { lienzo = g.size }
            .onChange(of: g.size) { _, n in lienzo = n }
        }
        .ignoresSafeArea(edges: incrustado ? [] : .all)
        .overlay(alignment: .topTrailing) {
            if incrustado {
                HStack(spacing: 8) {
                    if z > 1 { boton("arrow.down.right.and.arrow.up.left", "Ver toda la casa") { animar(1, .zero) } }
                    boton("rotate.3d", "Girar la vista") { withAnimation(.easeInOut(duration: 0.8)) { giro += 1 } }
                }
                .padding(10)
            }
        }
        .overlay(alignment: .top) {
          if !incrustado {
            HStack(spacing: 10) {
                Text(casa.sitio.nombre).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                // 1.49.0: el estado general; abre Casa en vivo
                let m = casa.paraMirar(), n = m.abiertas + m.alertas.count
                Button { ronda = true } label: {
                    ChipDato(icono: n == 0 ? "checkmark" : m.alertas.isEmpty ? "eye" : "exclamationmark.triangle.fill",
                             texto: n == 0 ? "Todo en orden" : "\(n) para mirar",
                             color: n == 0 ? .hogar("green") : m.alertas.isEmpty ? ItemRonda.coral : Casa.EfectosPlano.rojo)
                }
                .buttonStyle(.tocable)
                Spacer()
                boton("rotate.3d", "Girar la vista") { withAnimation(.easeInOut(duration: 0.8)) { giro += 1 } }
                if z > 1 { boton("arrow.down.right.and.arrow.up.left", "Ver toda la casa") { animar(1, .zero) } }
                boton("xmark", "Cerrar") { cerrar() }
            }
            .padding(.horizontal, 20).padding(.top, 12)
          }
        }
        .overlay(alignment: .bottom) { if !incrustado { resumen(todos).padding(.bottom, 18) } }
        .sheet(item: $pieza) { p in
            NavigationStack { PiezaPlanoView(pieza: p).toolbar { Button("Listo") { pieza = nil } } }
                .environment(casa).environment(Navegador())
        }
        .sheet(isPresented: $ronda) {
            NavigationStack { RondaView().toolbar { Button("Listo") { ronda = false } } }
                .environment(casa).environment(Navegador())
        }
        .statusBarHidden(!incrustado)
        .task {   // DEBUG (capturas): «-planoCompleto <pieza>» se acerca a esa pieza
            await casa.cargarUbicPlano()
            let a = ProcessInfo.processInfo.arguments
            if let i = a.firstIndex(of: "-planoCompleto"), i + 1 < a.count, !a[i + 1].hasPrefix("-") {
                try? await Task.sleep(for: .seconds(3))
                entrar(a[i + 1])
            }
        }
    }

    /// Al soltar un gesto: la vista queda donde estaba (sin animación)
    private func fijar(_ nz: CGFloat, _ nd: CGSize) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { z = nz; d = nd }
    }

    /// Acercar o alejar animado: el plano se redibuja en cada cuadro (PlanoIso interpola zoom y desplazamiento)
    private func animar(_ nz: CGFloat, _ nd: CGSize) {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) { z = nz; d = nd }
    }

    /// Acercarse a una pieza: el plano crece (animado) hasta que la pieza llena la pantalla; no abre nada
    private func entrar(_ id: String) {
        guard let r = rects[id], lienzo != .zero else { return }
        let p0 = centro(lienzo), c = CGPoint(x: lienzo.width / 2, y: lienzo.height / 2)
        // ya acercado, no se aleja: solo centra la pieza
        let nz = min(4, max(z, 1.9, min(lienzo.width * 0.7 / max(r.width, 1), lienzo.height * 0.6 / max(r.height, 1))))
        // r está en la proyección sin zoom: su centro (relativo a p0) se escala por nz y se lleva al centro de la pantalla
        animar(nz, CGSize(width: c.x - p0.x - nz * (r.midX - p0.x), height: c.y - p0.y - nz * (r.midY - p0.y)))
    }

    private func boton(_ icono: String, _ etiqueta: String, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: icono).font(.system(size: 16, weight: .semibold))
                .frame(width: 42, height: 42).background(.regularMaterial, in: Circle())
        }
        .buttonStyle(.tocable)
        .accessibilityLabel(etiqueta)
    }

    /// Cápsulas por tipo (luces, abiertas, TV, A/C): lo mismo que la Ronda, en una línea sobre el plano
    @ViewBuilder private func resumen(_ todos: [ItemRonda]) -> some View {
        let luces = todos.filter { $0.tipo == .luz }.count, abiertas = todos.filter(\.alerta).count
        let tv = todos.filter { $0.tipo == .tv }.count, ac = todos.filter { $0.tipo == .ac }.count
        if !todos.isEmpty {
            HStack(spacing: 8) {
                if luces > 0 { ChipDato(icono: "lightbulb.fill", texto: "\(luces) \(luces == 1 ? "luz" : "luces")", color: .hogar("amber")) }
                if abiertas > 0 { ChipDato(icono: "window.casement", texto: "\(abiertas) \(abiertas == 1 ? "abierta" : "abiertas")", color: ItemRonda.coral) }
                if tv > 0 { ChipDato(icono: "tv.fill", texto: tv == 1 ? "1 TV" : "\(tv) TV", color: .hogar("amber")) }
                if ac > 0 { ChipDato(icono: "snowflake", texto: ac == 1 ? "1 A/C" : "\(ac) A/C", color: .hogar("blue")) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
        }
    }
}

/// El plano de la pantalla completa con su capa: lo encendido siempre; acercado, las luces apagadas y un botón por pieza.
private struct PlanoRender: View {
    @Environment(Casa.self) private var casa
    let zoom: CGFloat
    let o: CGSize
    let giro: Int
    let tam: CGSize
    let ctl: PlanoCompleto.Control
    var entrar: (String) -> Void
    var abrir: (String) -> Void
    @Binding var rects: [String: CGRect]

    struct Item: Identifiable { let q: EquipoPlano; let p: CGPoint; var id: String { q.id } }
    struct Nombre: Identifiable { let pieza: String; let texto: String; let c: CGPoint; var id: String { pieza } }

    var body: some View {
        let todos = casa.ronda()
        if let pl = casa.manifiesto?.plano {
            let items = itemsCapa(pl)
            let cerca = zoom >= 1.7
            PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { casa.e($0)?.estado == "on" },
                     tinte: { id in casa.tintePlano(id, todos).map { ($0.0, $0.1 * (cerca ? max(0.35, 1 - (zoom - 1.7) / 0.6 * 0.65) : 1)) } },
                     insignia: { id in
                         guard !cerca else { return nil }   // acercado, cada pieza tiene su botón con el nombre
                         let xs = todos.filter { $0.pieza == id }
                         return xs.isEmpty ? nil : (xs.count, xs.contains(where: \.alerta) ? ItemRonda.coral : .hogar("amber"))
                     },
                     tocar: { id in
                         // tocar el piso acerca y centra esa pieza (no abre nada: se abre con su botón)
                         guard ctl.libre else { return }
                         entrar(id)
                     },
                     maxAncho: .infinity, giro: Double(giro), espacio: "planoRender",
                     zoom: zoom, dx: o.width, dy: o.height, llenar: true, nombres: !cerca,
                     capa: { f, vueltas in AnyView(capa(pl, items, f: f, vueltas: vueltas, cerca: cerca)) })
                .frame(width: tam.width, height: tam.height)
                .coordinateSpace(name: "planoRender")
                .onPreferenceChange(PiezasPlanoKey.self) { rects = $0 }
        }
    }

    /// Luces y equipos de todas las piezas, en su lugar (el mismo reparto que la maqueta de cada pieza). Sin aberturas ni
    /// lo que va dibujado en un muro (ventanas y puertas con sensor).
    private func itemsCapa(_ pl: Manifiesto.Plano) -> [Item] {
        let enMuro = Set(casa.ventanasEfectivas(pl).compactMap(\.e)).union((pl.puertas ?? []).compactMap(\.e))
        var out: [Item] = []
        for pz in casa.manifiesto?.piezas ?? [] {
            let rs = pl.recintos.filter { $0.p == pz.id }
            guard !rs.isEmpty else { continue }
            let eqs = casa.equiposPlano(pz, plano: pl, conHijas: false).filter { $0.clase == .luz && !enMuro.contains($0.id) }
            let xs = rs.flatMap(\.puntos).map(\.x), ys = rs.flatMap(\.puntos).map(\.y)
            let ancho = max((xs.max() ?? 1) - (xs.min() ?? 0) + 28, ((ys.max() ?? 1) - (ys.min() ?? 0) + 28) * 0.7)
            let pos = RepartoPlano.posiciones(eqs, plano: pl, sep: ancho * 52 / 350, propias: casa.ubicPlano)
            for q in eqs {
                guard let p = pos[q.id] else { continue }
                out.append(Item(q: q, p: p))
            }
        }
        return out
    }

    /// Un botón por pieza (todas: con o sin nombre en el plano), bajo el ancla de la pieza (el centro es de las luces).
    /// 1.47.1 (dueño: «no puedo entrar a baño, cocinas»): ninguno se esconde; si dos chocan, el de la pieza chica se corre
    /// hacia abajo. Fuera de la franja visible no se pone.
    private func nombres(_ pl: Manifiesto.Plano, f: (CGPoint) -> CGPoint) -> [Nombre] {
        let area: (Manifiesto.Plano.Recinto) -> CGFloat = { r in
            let xs = r.puntos.map(\.x), ys = r.puntos.map(\.y)
            return ((xs.max() ?? 0) - (xs.min() ?? 0)) * ((ys.max() ?? 0) - (ys.min() ?? 0))
        }
        var cands: [(String, String, Manifiesto.Plano.Recinto)] = []
        for pz in casa.manifiesto?.piezas ?? [] {
            let rs = pl.recintos.filter { $0.p == pz.id && $0.hueco != true }
            guard let r = rs.first(where: { $0.lab != nil }) ?? rs.max(by: { area($0) < area($1) }) else { continue }
            cands.append((pz.id, r.lab ?? pz.nombreCorto, r))
        }
        var out: [(Nombre, CGFloat)] = []
        for (id, t, r) in cands.sorted(by: { area($0.2) > area($1.2) }) {
            let c0 = f(r.centro)
            let visible = { (p: CGPoint) in p.y > 110 && p.y < tam.height - 100 && p.x > 30 && p.x < tam.width - 30 }
            guard visible(c0) else { continue }
            let ef = casa.efectosPlano(id)
            let w = CGFloat(t.count) * 7 + 34 + CGFloat(ef.iconos.count) * 17
            var c = CGPoint(x: c0.x, y: c0.y + 18)
            for _ in 0..<4 where out.contains(where: { abs($0.0.c.x - c.x) < ($0.1 + w) / 2 + 4 && abs($0.0.c.y - c.y) < 28 }) { c.y += 28 }
            out.append((Nombre(pieza: id, texto: t, c: c), w))
        }
        return out.map(\.0)
    }

    /// 1.47.2 (dueño, por cuarta vez: «al rotar el plano general los LED también rotan»): una tira LED es un tramo del
    /// muro más cercano, en coordenadas del plano (pegada al muro si está a menos de 24 px); se proyecta como el muro, así
    /// que gira con la casa y nunca queda cruzada
    private func tramoMuro(_ pl: Manifiesto.Plano, _ p: CGPoint) -> (CGPoint, CGPoint) {
        var mejor: (d: CGFloat, q: CGPoint, u: CGPoint)?
        for r in pl.recintos where r.hueco != true {
            let ps = r.puntos
            var path = Path(); path.addLines(ps); path.closeSubpath()
            guard path.contains(p) else { continue }
            for i in ps.indices {
                let a = ps[i], b = ps[(i + 1) % ps.count]
                let dx = b.x - a.x, dy = b.y - a.y, l = hypot(dx, dy)
                guard l > 4 else { continue }
                let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / (l * l)))
                let q = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
                let d = hypot(p.x - q.x, p.y - q.y)
                if mejor == nil || d < mejor!.d { mejor = (d, q, CGPoint(x: dx / l, y: dy / l)) }
            }
        }
        guard let m = mejor else { return (CGPoint(x: p.x - 9, y: p.y), CGPoint(x: p.x + 9, y: p.y)) }
        // pegada al muro (3 px hacia adentro) si está cerca; si no, en su lugar pero paralela al muro
        let c: CGPoint
        if m.d < 24 { let n = CGPoint(x: p.x - m.q.x, y: p.y - m.q.y), nl = max(hypot(n.x, n.y), 0.001)
                      c = CGPoint(x: m.q.x + n.x / nl * 3, y: m.q.y + n.y / nl * 3) } else { c = p }
        return (CGPoint(x: c.x - m.u.x * 9, y: c.y - m.u.y * 9), CGPoint(x: c.x + m.u.x * 9, y: c.y + m.u.y * 9))
    }

    private func capa(_ pl: Manifiesto.Plano, _ items: [Item], f: @escaping (CGPoint) -> CGPoint, vueltas: Int, cerca: Bool) -> some View {
        let o0 = f(.zero), o1 = f(CGPoint(x: 1, y: 0))
        let esc = min(3.2, max(0.6, hypot(o1.x - o0.x, o1.y - o0.y) / 1.25))
        // lo encendido, siempre; lo apagado (solo luces), acercado
        // las luces: encendidas siempre; acercado, también las apagadas (para prenderlas)
        let vis = items.filter { it in casa.activo(it.q) || cerca }
            .sorted { a, b in
                if (a.q.clase == .luz) != (b.q.clase == .luz) { return a.q.clase == .luz }   // las luces (planas) primero
                return f(a.p).y < f(b.p).y
            }
        return ZStack(alignment: .topLeading) {
            // la luz de cada foco encendido, en el piso
            Canvas { ctx, _ in
                for it in items where it.q.clase == .luz && casa.activo(it.q) {
                    let b = f(it.p), r = 46 * esc
                    ctx.drawLayer { l in
                        l.addFilter(.blur(radius: 16 * esc))
                        l.fill(Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r / 2, width: 2 * r, height: r)), with: .color(Color.hogar("amber").opacity(0.42)))
                    }
                }
            }
            .allowsHitTesting(false)
            ForEach(vis) { it in
                let b = f(it.p), on = casa.activo(it.q)
                if TipoLuz(it.q.icono) == .tira {
                    let (a0, b0) = tramoMuro(pl, it.p)
                    let linea = Path { $0.move(to: f(a0)); $0.addLine(to: f(b0)) }
                    ZStack {
                        linea.stroke(Color.black.opacity(0.35), style: StrokeStyle(lineWidth: 2.4 * esc + 1.6, lineCap: .round))
                        linea.stroke(on ? Color.hogar("amber") : Color(white: 0.55), style: StrokeStyle(lineWidth: 2.4 * esc, lineCap: .round))
                            .shadow(color: on ? Color.hogar("amber").opacity(0.9) : .clear, radius: 5)
                    }
                    .contentShape(linea.strokedPath(StrokeStyle(lineWidth: 30, lineCap: .round)))
                    .onTapGesture { if ctl.libre { casa.alternar(it.q.id) } }
                    .accessibilityLabel(it.q.nombre)
                    .accessibilityAddTraits(.isButton)
                } else {
                    LuzPlano(q: it.q, on: on, enPiso: true)
                        .scaleEffect(esc, anchor: .center)
                        .frame(width: 48, height: 40)
                        .contentShape(Rectangle())
                        .position(x: b.x, y: b.y)
                        .onTapGesture { if ctl.libre { casa.alternar(it.q.id) } }
                        .accessibilityLabel(it.q.nombre)
                        .accessibilityAddTraits(.isButton)
                }
            }
            EfectosPlanoCapa(plano: pl, f: f, grande: cerca)
            if cerca {
                ForEach(nombres(pl, f: f)) { n in
                    Button { if ctl.libre { abrir(n.pieza) } } label: {
                        HStack(spacing: 4) {
                            // 1.47.1: un solo estilo en todas las piezas: los efectos van dentro del botón, junto al nombre
                            ForEach(Array(casa.efectosPlano(n.pieza).iconos.enumerated()), id: \.offset) { _, ic in
                                Image(systemName: ic.0).font(.system(size: 11, weight: .semibold)).foregroundStyle(ic.1)
                            }
                            Text(n.texto).font(.caption.weight(.semibold)).lineLimit(1).fixedSize()
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).opacity(0.6)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.tocable)
                    .position(n.c)
                }
            }
        }
        .transaction { $0.animation = nil }   // siguen a la proyección cuadro a cuadro, sin animación propia (sin fantasmas)
    }
}

/// 1.47.0: los efectos de cada pieza sobre el plano: un racimo de íconos chicos en su rincón del fondo (clima o ducha,
/// música, TV, lavado, presencia, alerta) y, con una alerta, el borde de la pieza en rojo. Sutil: sin fondos llenos.
struct EfectosPlanoCapa: View {
    @Environment(Casa.self) private var casa
    @Environment(\.colorScheme) private var esquema
    let plano: Manifiesto.Plano
    let f: (CGPoint) -> CGPoint
    var grande = false

    var body: some View {
        let piezas = (casa.manifiesto?.piezas ?? []).compactMap { pz -> (Manifiesto.Pieza, Casa.EfectosPlano, [Manifiesto.Plano.Recinto])? in
            let ef = casa.efectosPlano(pz.id)
            let rs = plano.recintos.filter { $0.p == pz.id && $0.hueco != true }
            return ef.vacio || rs.isEmpty ? nil : (pz, ef, rs)
        }
        let tam: CGFloat = grande ? 13 : 10.5
        let oscuro = esquema == .dark
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                for (_, ef, rs) in piezas where ef.alerta {
                    for r in rs {
                        var p = Path(); p.addLines(r.puntos.map(f)); p.closeSubpath()
                        ctx.stroke(p, with: .color(Casa.EfectosPlano.rojo.opacity(0.85)), lineWidth: grande ? 2 : 1.4)
                    }
                }
            }
            .allowsHitTesting(false)
            // acercado, los íconos van dentro del botón de cada pieza (PlanoRender); de lejos, bajo el nombre
            ForEach(grande ? [] : piezas, id: \.0.id) { pz, ef, rs in
                let r = rs.first(where: { $0.lab != nil }) ?? rs.max(by: { $0.puntos.count < $1.puntos.count }) ?? rs[0]
                let cc = f(r.centro)
                HStack(spacing: grande ? 5 : 3) {
                    ForEach(Array(ef.iconos.enumerated()), id: \.offset) { _, ic in
                        // en claro, la presencia (blanca) pasa a gris oscuro
                        let c = !oscuro && ic.0 == "figure.stand" ? Color.primary.opacity(0.75) : ic.1
                        Image(systemName: ic.0).font(.system(size: tam, weight: .semibold)).foregroundStyle(c)
                            .shadow(color: c.opacity(oscuro ? 0.55 : 0), radius: 4)
                    }
                }
                .padding(.horizontal, grande ? 7 : 5).padding(.vertical, grande ? 4 : 3)
                .background(oscuro ? Color.black.opacity(0.28) : Color.white.opacity(0.88), in: Capsule())
                .shadow(color: .black.opacity(oscuro ? 0 : 0.12), radius: 2, y: 1)
                .position(x: cc.x, y: cc.y + 13)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .transaction { $0.animation = nil }
    }
}

/// Proporción fija de la tarjeta del plano; sin proporción (pantalla completa) llena todo
struct ProporcionPlano: ViewModifier {
    let r: CGFloat?
    func body(content: Content) -> some View {
        if let r { content.aspectRatio(r, contentMode: .fit) } else { content }
    }
}
