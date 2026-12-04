import SwiftUI

// MARK: Pieza en el plano (1.29.0, 2026-12-04, pedido del dueño: «vayamos por ronda y luego detalle por pieza»)
// La pieza desde arriba, con sus baños/walk-in (las piezas `dentro_de`), y cada equipo como botón en su lugar. Mientras no
// tengan ubicación propia (`plano.ubic`, F2: el dueño los arrastra en el iPad), la app los reparte sola: ventanas y puertas
// en los muros exteriores, luces hacia el centro y el resto junto a los muros. Tocar = lo obvio (prender/apagar), mantener =
// su tarjeta completa. Nombres limpios del manifiesto, como en Ronda.

/// Un equipo de la pieza en el plano
struct EquipoPlano: Identifiable, Hashable {
    enum Clase { case luz, apertura, ac, tv, parlante, purificador, extractor, termostato, interruptor, equipo }
    let id: String          // entidad
    let clase: Clase
    let nombre: String
    let icono: String
    let recinto: String     // k del recinto donde va
}

extension Casa {
    /// Equipos de una pieza y de sus piezas internas (baño, walk-in), con el recinto del plano donde van
    func equiposPlano(_ pieza: Manifiesto.Pieza, plano: Manifiesto.Plano) -> [EquipoPlano] {
        let hijas = (manifiesto?.piezas ?? []).filter { $0.dentro_de == pieza.id }
        var out: [EquipoPlano] = []
        for p in [pieza] + hijas {
            let rs = plano.recintos.filter { $0.p == p.id }
            guard let r = rs.first(where: { $0.lab != nil }) ?? rs.first else { continue }
            let k = r.k
            for v in p.vanos { out.append(.init(id: v.e, clase: .apertura, nombre: nombreVano(v, en: p),
                                               icono: icono(v.e), recinto: k)) }
            for l in p.luces { out.append(.init(id: l.e, clase: .luz, nombre: l.n, icono: icono(l.e), recinto: k)) }
            if let a = p.ac { out.append(.init(id: a, clase: .ac, nombre: "A/C", icono: icono(a), recinto: k)) }
            for t in p.termostatos { out.append(.init(id: t.e, clase: .termostato, nombre: t.n, icono: icono(t.e), recinto: k)) }
            if let t = p.tv { out.append(.init(id: t.e, clase: .tv, nombre: t.n, icono: icono(t.e), recinto: k)) }
            if let m = p.parlante { out.append(.init(id: m.e, clase: .parlante, nombre: m.n, icono: icono(m.e), recinto: k)) }
            if let x = p.purificador { out.append(.init(id: x, clase: .purificador, nombre: "Purificador", icono: icono(x), recinto: k)) }
            if let x = p.extractor { out.append(.init(id: x, clase: .extractor, nombre: "Extractor", icono: icono(x), recinto: k)) }
            for i in p.interruptores { out.append(.init(id: i.e, clase: .interruptor, nombre: i.n, icono: registro[i.e]?.icono ?? i.i, recinto: k)) }
            for i in p.equipos { out.append(.init(id: i.e, clase: .equipo, nombre: i.n, icono: registro[i.e]?.icono ?? i.i, recinto: k)) }
        }
        // sin duplicados (una entidad en dos listas)
        var vistos = Set<String>()
        return out.filter { vistos.insert($0.id).inserted }
    }

    /// ¿Está activo? (luz prendida, ventana abierta, A/C andando, TV encendida, música sonando…)
    func activo(_ q: EquipoPlano) -> Bool {
        guard let s = e(q.id)?.estado else { return false }
        switch q.clase {
        case .ac, .termostato: return !["off", "unavailable", "unknown", ""].contains(s) && q.clase == .ac
        case .tv: return ["on", "playing", "paused", "idle"].contains(s)
        case .parlante: return s == "playing"
        // 1.40.0: lavadora/secadora/lavavajillas informan su ciclo en palabras («Secando», «Lavando»…)
        case .equipo: return s == "on" || (Double(s).map { $0 > 15 } ?? false) || ["lavando", "secando", "centrifugando", "enjuagando", "funcionando", "running"].contains(s.lowercased())
        default: return s == "on"
        }
    }

    func estadoCorto(_ q: EquipoPlano) -> String {
        guard let en = e(q.id) else { return "—" }
        let s = en.estado
        switch q.clase {
        case .apertura: return s == "on" ? "abierta" : "cerrada"
        case .ac: return ["off": "apagado", "cool": "frío", "heat": "calor", "dry": "seco", "fan_only": "ventilador", "auto": "auto", "heat_cool": "auto"][s] ?? s
        case .termostato:
            if let t = en.attrs["current_temperature"] as? Double { return "\(Fmt.num(t, 1))°" }
            return s
        case .tv: return activo(q) ? "encendida" : "apagada"
        case .parlante: return s == "playing" ? "sonando" : "en pausa"
        case .equipo:
            if let w = Double(s) { return Fmt.watts(w) }
            return s == "on" ? "encendido" : s == "off" ? "apagado" : s
        case .luz: return s == "on" ? "encendida" : "apagada"
        default: return s == "on" ? "encendido" : "apagado"
        }
    }
}

/// Reparto automático dentro del recinto (coordenadas de la lámina)
enum RepartoPlano {
    /// `sep`: separación mínima entre equipos, en unidades de la lámina (≈ 44 pt en pantalla)
    static func posiciones(_ eqs: [EquipoPlano], plano: Manifiesto.Plano, sep: CGFloat = 20, propias: [String: [Double]] = [:]) -> [String: CGPoint] {
        var pos: [String: CGPoint] = [:]
        let porRecinto = Dictionary(grouping: eqs, by: \.recinto)
        for (k, xs) in porRecinto {
            guard let r = plano.recintos.first(where: { $0.k == k }) else { continue }
            let ps = r.puntos
            var poly = Path(); poly.addLines(ps); poly.closeSubpath()
            let otros: [Path] = plano.recintos.filter { $0.k != k }.map { o in var p = Path(); p.addLines(o.puntos); p.closeSubpath(); return p }
            let c = r.centro, b = poly.boundingRect
            // muros exteriores: el punto medio de la arista, corrido 8 px hacia afuera, no cae en otro recinto
            var bordes: [(CGPoint, CGFloat)] = []
            for i in ps.indices {
                let a = ps[i], z = ps[(i + 1) % ps.count]
                let m = CGPoint(x: (a.x + z.x) / 2, y: (a.y + z.y) / 2)
                let largo = hypot(z.x - a.x, z.y - a.y)
                guard largo > 30 else { continue }
                let nx = -(z.y - a.y) / largo, ny = (z.x - a.x) / largo
                var fuera = CGPoint(x: m.x + nx * 8, y: m.y + ny * 8)
                if poly.contains(fuera) { fuera = CGPoint(x: m.x - nx * 8, y: m.y - ny * 8) }
                let exterior = !otros.contains { $0.contains(fuera) }
                bordes.append((m, exterior ? largo : largo * 0.2))
            }
            bordes.sort { $0.1 > $1.1 }
            // puntos interiores en grilla
            var grilla: [CGPoint] = []
            let n = 11
            for i in 0..<n { for j in 0..<n {
                let p = CGPoint(x: b.minX + b.width * (0.12 + 0.76 * CGFloat(i) / CGFloat(n - 1)),
                                y: b.minY + b.height * (0.12 + 0.76 * CGFloat(j) / CGFloat(n - 1)))
                if poly.contains(p) { grilla.append(p) }
            } }
            let d: (CGPoint) -> CGFloat = { hypot($0.x - c.x, $0.y - c.y) }
            var centro = grilla.sorted { d($0) < d($1) }   // luces: de adentro hacia afuera
            var orilla = grilla.sorted { d($0) > d($1) }   // equipos: junto a los muros
            // 1.40.0: los equipos fijos, junto a los muros del fondo (x o y chicos), que son los que se ven de frente en la maqueta
            var fondo = grilla.sorted { min($0.x - b.minX, $0.y - b.minY) < min($1.x - b.minX, $1.y - b.minY) }
            // separa los puntos tomados para que no se encimen
            func tomar(_ lista: inout [CGPoint]) -> CGPoint? {
                while let p = lista.first {
                    lista.removeFirst()
                    if !pos.values.contains(where: { hypot($0.x - p.x, $0.y - p.y) < sep }) { return p }
                }
                return nil
            }
            var bi = 0
            for q in xs where q.clase == .apertura {
                // una puerta del plano (la corredera Living–Comedor) va en su tramo de muro
                if let pu = plano.puertas?.first(where: { $0.e == q.id }) {
                    pos[q.id] = CGPoint(x: (pu.a[0] + pu.b[0]) / 2, y: (pu.a[1] + pu.b[1]) / 2); continue
                }
                if bi < bordes.count { pos[q.id] = bordes[bi].0; bi += 1 } else { pos[q.id] = tomar(&orilla) ?? c }
            }
            for q in xs where q.clase == .luz { pos[q.id] = tomar(&centro) ?? tomar(&orilla) ?? c }
            for q in xs where q.clase != .luz && q.clase != .apertura { pos[q.id] = tomar(&fondo) ?? tomar(&orilla) ?? tomar(&centro) ?? c }
        }
        if let u = plano.ubic { for (e, p) in u where p.count == 2 { pos[e] = CGPoint(x: p[0], y: p[1]) } }
        for (e, p) in propias where p.count == 2 && pos[e] != nil { pos[e] = CGPoint(x: p[0], y: p[1]) }
        return pos
    }
}

/// La pieza desde arriba con sus equipos
struct PiezaPlanoView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let pieza: Manifiesto.Pieza
    @State private var tarjeta = false
    /// 1.30.0: modo Ubicar (solo administrador): arrastrar cada equipo a su lugar; se guarda en HA para todos los equipos
    @State private var editando = ProcessInfo.processInfo.environment["HOGAR_DET"]?.hasSuffix(":ubicar") == true   // DEBUG: capturas
    @State private var mov: [String: CGPoint] = [:]
    /// 1.40.0: giros hechos en «Ubicar» sin guardar todavía
    @State private var giroMov: [String: Int] = [:]
    /// 1.41.0 (dueño: «el calefón queda por fuera o rotado… salvo que pueda rotar el modelo para verlo»): giro de la vista de la
    /// maqueta en pasos de 90°; los equipos siempre miran hacia el interior de su pieza
    /// 1.42.0: ventana o puerta que se está editando (o una nueva)
    @State private var editarVentana: EdicionVentana?
    @State private var vista: Int = {   // DEBUG (capturas): «-planoVista N» abre la maqueta girada
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-planoVista"), i + 1 < a.count, let n = Int(a[i + 1]) { return n % 4 }
        return 0
    }()
    @State private var guardando = false
    /// 1.34.0 (propuesta 1 elegida, «luces contamina mucho», todas las piezas): selector por tipo sobre la maqueta.
    /// nil = automático: «Activo» si hay algo encendido o abierto; si no, «Todo»
    @State private var filtro: TipoFiltro? = {   // DEBUG (capturas): «-planoFiltro todo|equipos|…»
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-planoFiltro"), i + 1 < a.count { return TipoFiltro(rawValue: a[i + 1]) }
        return nil
    }()
    @Environment(\.colorScheme) private var esquema

    enum TipoFiltro: String, CaseIterable, Identifiable {
        case activo, luces, clima, aberturas, equipos, todo
        var id: String { rawValue }
        var nombre: String { ["activo": "Activo", "luces": "Luces", "clima": "Clima", "aberturas": "Aberturas", "equipos": "Equipos", "todo": "Todo"][rawValue]! }
        var icono: String { ["activo": "bolt.fill", "luces": "lightbulb.fill", "clima": "thermometer.medium", "aberturas": "window.casement", "equipos": "powerplug.fill", "todo": "square.grid.2x2"][rawValue]! }
        func incluye(_ q: EquipoPlano, activo: Bool) -> Bool {
            switch self {
            case .activo: return activo
            case .luces: return q.clase == .luz
            case .clima: return [.ac, .termostato, .purificador].contains(q.clase)
            case .aberturas: return q.clase == .apertura
            case .equipos: return [.tv, .parlante, .extractor, .interruptor, .equipo].contains(q.clase)
            case .todo: return true
            }
        }
    }
    /// 1.32.0 (dueño: «al ubicar, opción de ajustar a grilla para que queden ordenados»): encendido por omisión
    @AppStorage("plano.grilla") private var grilla = true

    var body: some View {
        if let pl = casa.manifiesto?.plano {
            let eqs = casa.equiposPlano(pieza, plano: pl)
            let hijas = (casa.manifiesto?.piezas ?? []).filter { $0.dentro_de == pieza.id }.map(\.id)
            let rs = pl.recintos.filter { $0.p == pieza.id || hijas.contains($0.p ?? "") }
            // separación: ~44 pt con la lámina a ~360 pt de ancho
            let xs = rs.flatMap(\.puntos).map(\.x), ys = rs.flatMap(\.puntos).map(\.y)
            let ancho = max((xs.max() ?? 1) - (xs.min() ?? 0) + 28, ((ys.max() ?? 1) - (ys.min() ?? 0) + 28) * 0.7)
            let pos = RepartoPlano.posiciones(eqs, plano: pl, sep: ancho * 52 / 350, propias: casa.ubicPlano).merging(mov) { $1 }
            let paso = ancho * 40 / 350 / 2   // la grilla: media separación entre equipos
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    cabecera(eqs)
                    let hayActivo = eqs.contains { casa.activo($0) }
                    let f = filtro ?? (editando || !hayActivo ? .todo : .activo)   // al ubicar, todo (salvo que se elija un tipo)
                    let vis = eqs.filter { f.incluye($0, activo: casa.activo($0)) }
                    selector(eqs, f)
                    lamina(rs, vis, pos, paso: paso)
                    if vis.isEmpty {
                        Label(f == .activo ? "Todo apagado y cerrado" : "Nada de este tipo", systemImage: f == .activo ? "checkmark.seal.fill" : "circle.dashed")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(f == .activo ? .green : .secondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                    } else {
                        lista(vis)
                    }
                    Button { tarjeta = true } label: {
                        FilaDato(icono: pieza.icono, color: .secondary, titulo: "Tarjeta completa de \(pieza.nombreCorto)", valor: "", flecha: true)
                    }
                    .buttonStyle(.tocable)
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(pieza.titulo)
            .navigationDestination(isPresented: $tarjeta) { PiezaView(pieza: pieza) }
            .sheet(item: $editarVentana) { ed in
                EditorVentana(ed: ed, muros: Self.muros(pl.recintos.filter { r in r.p == pieza.id || (casa.manifiesto?.piezas ?? []).contains(where: { h in h.dentro_de == pieza.id && h.id == r.p }) }))
                    .environment(casa)
            }
            .task { await casa.cargarUbicPlano(); await casa.cargarRegistro() }
            .toolbar {
                if casa.esAdmin {
                    ToolbarItem(placement: .topBarTrailing) {
                        if editando {
                            Menu {
                                Button("Volver al reparto automático", systemImage: "arrow.uturn.backward") {
                                    Task { _ = await casa.guardarUbicPlano(Dictionary(uniqueKeysWithValues: eqs.map { ($0.id, nil) }),
                                                                            giros: Dictionary(uniqueKeysWithValues: eqs.map { ($0.id, nil) })); mov = [:]; giroMov = [:]; editando = false }
                                }
                                Button("Agregar ventana o puerta", systemImage: "plus.square.dashed") { editarVentana = EdicionVentana(v: nil) }
                                Button("Descartar cambios", systemImage: "xmark", role: .destructive) { mov = [:]; editando = false }
                            } label: { Image(systemName: "ellipsis.circle") }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(editando ? "Listo" : "Ubicar") {
                            if editando { guardar() } else { withAnimation { editando = true } }
                        }
                        .fontWeight(editando ? .semibold : .regular)
                        .disabled(guardando)
                    }
                }
            }
        }
    }

    /// Cápsulas por tipo con su cuenta; solo los tipos que la pieza tiene (Activo y Todo siempre)
    private func selector(_ eqs: [EquipoPlano], _ actual: TipoFiltro) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(TipoFiltro.allCases) { t in
                    let n = eqs.filter { t.incluye($0, activo: casa.activo($0)) }.count
                    if n > 0 || t == .activo || t == .todo {
                        Button { withAnimation(.easeOut(duration: 0.2)) { filtro = t } } label: {
                            HStack(spacing: 5) {
                                Image(systemName: t.icono).font(.caption2.weight(.semibold))
                                Text(t.nombre).font(.footnote.weight(.semibold))
                                Text("\(n)").font(.caption2.weight(.semibold)).monospacedDigit().opacity(0.6)
                            }
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .foregroundStyle(t == actual ? Color(uiColor: .systemBackground) : .primary)
                            .background(t == actual ? Color.primary : Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(t == actual ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func cabecera(_ eqs: [EquipoPlano]) -> some View {
        let t = casa.e(pieza.temp)?.numero, h = casa.e(pieza.hum)?.numero
        let luces = eqs.filter { $0.clase == .luz }, on = luces.filter { casa.activo($0) }.count
        let ab = eqs.filter { $0.clase == .apertura && casa.activo($0) }.count
        if editando {
            return AnyView(HStack(spacing: 6) {
                ChipDato(icono: "hand.draw", texto: "Arrastra cada equipo", color: .hogar("blue"))
                Button { grilla.toggle() } label: {
                    ChipDato(icono: grilla ? "square.grid.3x3.fill" : "square.grid.3x3", texto: grilla ? "Grilla" : "Libre", color: grilla ? .hogar("blue") : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(grilla ? "Ajustar a grilla: activado" : "Ajustar a grilla: desactivado")
                if !mov.isEmpty { ChipDato(icono: "pencil", texto: "\(mov.count) \(mov.count == 1 ? "movido" : "movidos")") }
                Spacer(minLength: 0)
            })
        }
        return AnyView(HStack(spacing: 6) {
            if let t { ChipDato(icono: "thermometer.medium", texto: "\(Fmt.num(t, 1))°") }
            if let h { ChipDato(icono: "humidity", texto: "\(Fmt.num(h)) %") }
            if !luces.isEmpty { ChipDato(icono: "lightbulb.fill", texto: "\(on) de \(luces.count)", color: on > 0 ? .hogar("amber") : .secondary) }
            if ab > 0 { ChipDato(icono: "window.casement", texto: ab == 1 ? "1 abierta" : "\(ab) abiertas", color: ItemRonda.coral) }
            Spacer(minLength: 0)
        })
    }

    /// Muros de la pieza con nombre según la vista por omisión (fondo/frente, izquierda/derecha), sin los tramos muy cortos
    static func muros(_ rs: [Manifiesto.Plano.Recinto]) -> [EditorVentana.Muro] {
        var out: [EditorVentana.Muro] = []
        for r in rs {
            let ps = r.puntos
            let c = CGPoint(x: ps.map(\.x).reduce(0, +) / CGFloat(ps.count), y: ps.map(\.y).reduce(0, +) / CGFloat(ps.count))
            for i in ps.indices {
                let a = ps[i], b = ps[(i + 1) % ps.count]
                guard hypot(b.x - a.x, b.y - a.y) > 14 else { continue }
                let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), n = CGPoint(x: c.x - m.x, y: c.y - m.y)
                let lado = abs(n.x) > abs(n.y) ? (n.x > 0 ? "Fondo izquierdo" : "Frente derecho") : (n.y > 0 ? "Fondo derecho" : "Frente izquierdo")
                let iguales = out.filter { $0.nombre.hasPrefix(lado) }.count
                out.append(.init(nombre: iguales == 0 ? lado : "\(lado) \(iguales + 1)", a: a, b: b))
            }
        }
        return out
    }

    private func guardar() {
        guard !mov.isEmpty || !giroMov.isEmpty else { withAnimation { editando = false }; return }
        guardando = true
        let cambios: [String: [Double]?] = mov.mapValues { [Double($0.x.rounded()), Double($0.y.rounded())] }
        let giros: [String: Int?] = giroMov.mapValues { $0 }
        Task {
            let ok = await casa.guardarUbicPlano(cambios, giros: giros)
            guardando = false
            if ok { mov = [:]; giroMov = [:]; withAnimation { editando = false } }
            else { Presentador.aviso("No se pudo guardar", "Ubicar los equipos necesita una cuenta de administrador de Home Assistant.") }
        }
    }

    // MARK: maqueta (1.33.0, propuesta A elegida por el dueño: «la general quedó 10/10, esta es patética»)

    /// La pieza en isométrico, con las vecinas atenuadas como contexto, muros con caras, la corredera abierta sin muro y
    /// cada equipo como un pin parado en su lugar (ícono de HA; ámbar encendido, coral abierto). Luces encendidas = brillo.
    private func lamina(_ rs: [Manifiesto.Plano.Recinto], _ eqs: [EquipoPlano], _ pos: [String: CGPoint], paso: CGFloat) -> some View {
        let plano = casa.manifiesto?.plano
        let propios = Set(rs.map(\.k))
        // giro de la vista (1.41.0): rota la planta 90° × vista alrededor del centro de la pieza antes de proyectarla
        let cps = rs.flatMap(\.puntos)
        let cen = CGPoint(x: cps.map(\.x).reduce(0, +) / CGFloat(max(1, cps.count)), y: cps.map(\.y).reduce(0, +) / CGFloat(max(1, cps.count)))
        let vueltas = vista
        let R: (CGPoint) -> CGPoint = { p in
            var x = p.x - cen.x, y = p.y - cen.y
            for _ in 0..<vueltas { (x, y) = (-y, x) }
            return CGPoint(x: x + cen.x, y: y + cen.y)
        }
        let Rinv: (CGPoint) -> CGPoint = { p in
            var x = p.x - cen.x, y = p.y - cen.y
            for _ in 0..<vueltas { (x, y) = (y, -x) }
            return CGPoint(x: x + cen.x, y: y + cen.y)
        }
        let fondo: (CGPoint) -> CGFloat = { let q = R($0); return q.x + q.y }
        let iso: (CGPoint) -> CGPoint = { let q = R($0); return CGPoint(x: (q.x - q.y) * 0.866, y: (q.x + q.y) * 0.5) }
        // encuadre: la pieza con un margen (las vecinas se recortan)
        let foco = rs.flatMap(\.puntos).map(iso)
        let m: CGFloat = 24
        let x0 = (foco.map(\.x).min() ?? 0) - m, x1 = (foco.map(\.x).max() ?? 1) + m
        let y0 = (foco.map(\.y).min() ?? 0) - m - 30, y1 = (foco.map(\.y).max() ?? 1) + m * 0.6
        let bw = x1 - x0, bh = y1 - y0
        let vent = plano.map { casa.ventanasEfectivas($0) } ?? []
        let abiertas: [(CGPoint, CGPoint)] = (plano?.puertas ?? []).filter { p in p.e.map { casa.e($0)?.estado == "on" } ?? true }
            .map { (CGPoint(x: $0.a[0], y: $0.a[1]), CGPoint(x: $0.b[0], y: $0.b[1])) }
        // solo las puertas con sensor se marcan en coral; un tramo sin muro (Living–Comedor de Marbella) no es «abierto»
        let conSensor: [(CGPoint, CGPoint)] = (plano?.puertas ?? []).filter { $0.e != nil }
            .map { (CGPoint(x: $0.a[0], y: $0.a[1]), CGPoint(x: $0.b[0], y: $0.b[1])) }
        return GeometryReader { g in
            let k = min(g.size.width / bw, g.size.height / bh)
            let ox = (g.size.width - bw * k) / 2, oy = (g.size.height - bh * k) / 2
            let f: (CGPoint) -> CGPoint = { p in let q = iso(p); return CGPoint(x: (q.x - x0) * k + ox, y: (q.y - y0) * k + oy) }
            // inversa sobre el piso (para arrastrar los pines)
            let inv: (CGPoint) -> CGPoint = { s in
                let ix = (s.x - ox) / k + x0, iy = (s.y - oy) / k + y0
                let d = ix / 0.866, sm = iy / 0.5
                return Rinv(CGPoint(x: (sm + d) / 2, y: (sm - d) / 2))
            }
            // 1.42.0 (dueño: «dame mayor altura en los muros»): ~1,7× más altos
            let hMuro = min(48, max(20, 26 * k * 1.8))
            let oscuro = esquema == .dark
            let tinta = oscuro ? Color(red: 0.84, green: 0.86, blue: 0.92) : Color(red: 0.16, green: 0.18, blue: 0.24)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    let todos = plano?.recintos ?? rs
                    // pisos: la pieza marcada, las vecinas tenues
                    for r in todos {
                        var piso = Path(); piso.addLines(r.puntos.map(f)); piso.closeSubpath()
                        let mio = propios.contains(r.k)
                        if r.hueco == true { ctx.fill(piso, with: .color(Color.black.opacity(mio ? 0.5 : 0.25))); continue }
                        ctx.fill(piso, with: .color(mio ? (oscuro ? Color(red: 0.2, green: 0.24, blue: 0.33).opacity(0.9) : Color(red: 0.86, green: 0.89, blue: 0.95)) : tinta.opacity(0.05)))
                        ctx.stroke(piso, with: .color(tinta.opacity(mio ? 0.35 : 0.12)), lineWidth: 0.8)
                    }
                    // brillo de las luces encendidas
                    // 1.36.0 (opción B): la luz en el piso crece con el brillo; una lámpara alumbra menos que un foco de techo
                    for q in eqs where q.clase == .luz && casa.activo(q) {
                        guard let p = pos[q.id] else { continue }
                        let c = f(p)
                        let br = casa.e(q.id)?.num("brightness").map { 0.55 + 0.6 * $0 / 255 } ?? 1
                        let esc = br * (TipoLuz(q.icono) == .lampara ? 0.6 : 1)
                        ctx.drawLayer { l in
                            l.addFilter(.blur(radius: 22 * esc))
                            l.fill(Path(ellipseIn: CGRect(x: c.x - 70 * esc, y: c.y - 34 * esc, width: 140 * esc, height: 68 * esc)),
                                   with: .color(Color.hogar("amber").opacity(0.5)))
                        }
                    }
                    // 1.37.0 (dueño: «pensé que las luces iban a quedar en un techo tipo modelo 3D»): focos y tiras cuelgan del techo
                    // (a la altura de los muros); encendidos, un cono de luz baja hasta el piso; apagados, una línea tenue marca
                    // dónde caen. Las lámparas de pie o de mesa siguen en el piso
                    for q in eqs where q.clase == .luz && TipoLuz(q.icono) != .lampara {
                        guard let p = pos[q.id] else { continue }
                        let c = f(p), arriba = CGPoint(x: c.x, y: c.y - 11 - hMuro)
                        if casa.activo(q) {
                            let br = casa.e(q.id)?.num("brightness").map { 0.55 + 0.6 * $0 / 255 } ?? 1
                            var cono = Path()
                            cono.addLines([CGPoint(x: arriba.x - 5, y: arriba.y), CGPoint(x: arriba.x + 5, y: arriba.y),
                                           CGPoint(x: c.x + 30 * br, y: c.y), CGPoint(x: c.x - 30 * br, y: c.y)])
                            cono.closeSubpath()
                            ctx.fill(cono, with: .linearGradient(Gradient(colors: [Color.hogar("amber").opacity(0.42), Color.hogar("amber").opacity(0.04)]),
                                                                 startPoint: arriba, endPoint: c))
                        } else {
                            var l = Path(); l.move(to: arriba); l.addLine(to: c)
                            ctx.stroke(l, with: .color(tinta.opacity(0.18)), style: StrokeStyle(lineWidth: 0.8, dash: [2, 3]))
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 1.5, width: 6, height: 3)), with: .color(tinta.opacity(0.15)))
                        }
                    }
                    // grilla de Ubicar, sobre el piso
                    if editando && grilla, let r0 = rs.first {
                        var pt = Path()
                        let ps = rs.flatMap(\.puntos)
                        let gx0 = (ps.map(\.x).min() ?? 0), gx1 = (ps.map(\.x).max() ?? 0)
                        let gy0 = (ps.map(\.y).min() ?? 0), gy1 = (ps.map(\.y).max() ?? 0)
                        _ = r0
                        var gx = (gx0 / paso).rounded(.up) * paso
                        while gx <= gx1 {
                            var gy = (gy0 / paso).rounded(.up) * paso
                            while gy <= gy1 { let c = f(CGPoint(x: gx, y: gy)); pt.addEllipse(in: CGRect(x: c.x - 1.1, y: c.y - 1.1, width: 2.2, height: 2.2)); gy += paso }
                            gx += paso
                        }
                        ctx.fill(pt, with: .color(Color.hogar("blue").opacity(0.45)))
                    }
                    // muros con caras, de atrás hacia adelante; los tramos abiertos (corredera) no llevan muro
                    struct Cara { let a, b: CGPoint; let h: CGFloat; let mio: Bool; let t: Bool; let d: CGFloat; var v: Manifiesto.Plano.Ventana? = nil; var cor: Bool? = nil }
                    var caras: [Cara] = []
                    // 1.36.0: las ventanas, como vidrio en su muro (no como pines)
                    for v in vent {
                        let mio = rs.contains { PlanoIso.enBorde(v, $0) }
                        caras.append(Cara(a: v.pa, b: v.pb, h: (mio ? 1 : 0.7) * hMuro, mio: mio, t: false,
                                          d: (fondo(v.pa) + fondo(v.pb)) / 2 + 0.6, v: v))
                    }
                    for r in todos where r.hueco != true {
                        let ps = r.puntos, mio = propios.contains(r.k)
                        for i in ps.indices {
                            let a = ps[i], b = ps[(i + 1) % ps.count]
                            // 1.43.0: la puerta con sensor (corredera Living–Comedor) se dibuja como corredera de vidrio, abierta o cerrada
                            if conSensor.contains(where: { PlanoIso.mismoTramo($0, a, b) }) {
                                if !caras.contains(where: { $0.cor != nil && PlanoIso.mismoTramo(($0.a, $0.b), a, b) }) {
                                    let ab = abiertas.contains(where: { PlanoIso.mismoTramo($0, a, b) })
                                    caras.append(Cara(a: a, b: b, h: hMuro, mio: true, t: false, d: (fondo(a) + fondo(b)) / 2, cor: ab))
                                }
                                continue
                            }
                            if abiertas.contains(where: { PlanoIso.mismoTramo($0, a, b) }) { continue }
                            caras.append(Cara(a: a, b: b, h: (r.terraza == true ? 0.3 : mio ? 1 : 0.7) * hMuro, mio: mio, t: r.terraza == true, d: (fondo(a) + fondo(b)) / 2))
                        }
                    }
                    for c in caras.sorted(by: { $0.d < $1.d }) {
                        if let ab = c.cor { PlanoIso.correderaPiso(&ctx, f(c.a), f(c.b), h: c.h, abierta: ab, oscuro: oscuro); continue }
                        if let v = c.v {
                            var l = ctx
                            if !c.mio { l.opacity = 0.45 }
                            PlanoIso.vidrio(&l, f(c.a), f(c.b), h: c.h, tipo: v.tipo, abierta: v.e.map { casa.e($0)?.estado == "on" } ?? false, oscuro: oscuro, sinSensor: v.e == nil, z1: v.z1, z2: v.z2)
                            continue
                        }
                        let a = f(c.a), b = f(c.b), a2 = CGPoint(x: a.x, y: a.y - c.h), b2 = CGPoint(x: b.x, y: b.y - c.h)
                        var cara = Path(); cara.addLines([a, b, b2, a2]); cara.closeSubpath()
                        ctx.fill(cara, with: .color(tinta.opacity(oscuro ? (c.mio ? 0.13 : 0.05) : (c.mio ? 0.1 : 0.04))))
                        var borde = Path(); borde.move(to: a2); borde.addLine(to: b2)
                        ctx.stroke(borde, with: .color(tinta.opacity(oscuro ? (c.mio ? 0.8 : 0.22) : (c.mio ? 0.6 : 0.18))), lineWidth: c.mio ? 1.3 : 0.8)
                    }
                    // nombres de las vecinas
                    for r in todos where !propios.contains(r.k) {
                        guard let t = r.lab else { continue }
                        ctx.draw(Text(t.uppercased()).font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(tinta.opacity(0.32)), at: f(r.centro))
                    }
                }
                // pines (los de atrás primero); las ventanas del plano no llevan pin: se dibujan en su muro
                let enMuro = Set(vent.compactMap(\.e))
                ForEach(eqs.filter { !enMuro.contains($0.id) }.sorted { (pos[$0.id].map(fondo) ?? 0) < (pos[$1.id].map(fondo) ?? 0) }) { q in
                    if let p = pos[q.id] {
                        let base = f(p)
                        // focos y tiras van en el techo (1.37.0): suben la altura del muro
                        let elev: CGFloat = q.clase == .luz && TipoLuz(q.icono) != .lampara ? hMuro : 0
                        // desde el piso al centro del cuadro: luces como un pin; modelos según su cuadro (crece con el muro)
                        let offY: CGFloat = q.clase == .luz ? 26 + elev : (58 + max(0, hMuro - 33)) / 2 - 3
                        Group {
                            // 1.36.0 (opción B elegida por el dueño el 4-dic: «en vez de pines, modelar la casa»): las luces se
                            // dibujan según su tipo (foco de techo, lámpara, tira LED) parados en su lugar
                            if q.clase == .luz { LuzPlano(q: q, on: casa.activo(q), editando: editando) }
                            // 1.37.0 (opción A «Volúmenes», elegida por el dueño el 4-dic): lo que no se mueve, como maqueta
                            // 1.40.0 (lámina 6): modelos con diseño, mirando hacia afuera de su muro (o como lo giró el dueño)
                            else { VolumenPlano(q: q, on: casa.activo(q), altoMuro: hMuro, dir: ((giroMov[q.id] ?? casa.giroPlano[q.id] ?? ModeloEquipo.dirAuto(p, recintos: rs)) + 3 * vueltas) % 4,
                                                editando: editando) }
                        }
                        .position(x: base.x, y: base.y - offY)
                            .onTapGesture { if !editando { tocar(q) } }
                            .onLongPressGesture(minimumDuration: 0.4) { if !editando { nav.entidad = q.id } }
                            .gesture(editando ? DragGesture(minimumDistance: 0, coordinateSpace: .named("lamina")).onChanged { v in
                                var c = inv(CGPoint(x: v.location.x, y: v.location.y + offY))
                                if grilla { c = CGPoint(x: (c.x / paso).rounded() * paso, y: (c.y / paso).rounded() * paso) }
                                mov[q.id] = c
                            }.onEnded { v in
                                // 1.40.0: un toque (sin arrastrar) mientras se ubica gira el equipo 90° hacia el siguiente muro
                                guard q.clase != .luz, hypot(v.translation.width, v.translation.height) < 4 else { return }
                                mov[q.id] = nil
                                let ahora = giroMov[q.id] ?? casa.giroPlano[q.id] ?? ModeloEquipo.dirAuto(p, recintos: rs)
                                withAnimation(.snappy) { giroMov[q.id] = (ahora + 1) % 4 }
                            } : nil)
                    }
                }
                // 1.42.0: en Ubicar, un lápiz sobre cada ventana o puerta de la pieza para editarla
                if editando {
                    ForEach(vent.filter { v in rs.contains { PlanoIso.enBorde(v, $0) } }) { v in
                        let m = f(CGPoint(x: (v.pa.x + v.pb.x) / 2, y: (v.pa.y + v.pb.y) / 2))
                        Button { editarVentana = EdicionVentana(v: v) } label: {
                            Image(systemName: "pencil").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 24, height: 24).background(Color.hogar("blue"), in: Circle())
                                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        }
                        .buttonStyle(.tocable)
                        .position(x: m.x, y: m.y - hMuro * (v.z1 + v.z2) / 2)
                        .accessibilityLabel("Editar \(v.n ?? "ventana")")
                    }
                }
            }
            .coordinateSpace(name: "lamina")
        }
        .aspectRatio(bw / bh, contentMode: .fit)
        .frame(maxHeight: 460)
        // 1.41.0: girar la maqueta 90° para ver de frente lo que está en los muros de adelante
        .overlay(alignment: .topTrailing) {
            Button { withAnimation(.snappy) { vista = (vista + 1) % 4 } } label: {
                Image(systemName: "rotate.3d").font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36).background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.tocable).padding(10)
            .accessibilityLabel("Girar la vista")
        }
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(esquema == .dark
                    ? AnyShapeStyle(RadialGradient(colors: [Color(red: 0.11, green: 0.13, blue: 0.19), Color(red: 0.07, green: 0.075, blue: 0.095)],
                                                   center: .top, startRadius: 10, endRadius: 520))
                    : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// Fichas agrupadas por lo que pasa: «Abierto» (ventanas y puertas abiertas) y el resto («Luces y clima» / «Equipos»)
    private func lista(_ eqs: [EquipoPlano]) -> some View {
        let orden: [EquipoPlano.Clase] = [.apertura, .ac, .termostato, .tv, .parlante, .purificador, .luz, .extractor, .interruptor, .equipo]
        let xs = eqs.sorted { (orden.firstIndex(of: $0.clase) ?? 0) < (orden.firstIndex(of: $1.clase) ?? 0) }
        let abiertos = xs.filter { $0.clase == .apertura && casa.activo($0) }
        let resto = xs.filter { !($0.clase == .apertura && casa.activo($0)) }
        return VStack(alignment: .leading, spacing: 10) {
            if !abiertos.isEmpty {
                TituloGrupo(titulo: "Abierto", icono: "mdi:window-open-variant", color: ItemRonda.coral)
                fichas(abiertos)
            }
            TituloGrupo(titulo: resto.contains { $0.clase == .luz } ? "Luces y equipos" : "Equipos", icono: "mdi:lightbulb-group-outline")
            fichas(resto)
        }
    }

    private func fichas(_ xs: [EquipoPlano]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Array(xs.enumerated()), id: \.element.id) { i, q in
                FichaEquipoPlano(q: q, on: casa.activo(q), estado: casa.estadoCorto(q))
                    .onTapGesture { tocar(q) }
                    .onLongPressGesture(minimumDuration: 0.4) { nav.entidad = q.id }
            }
        }
    }

    /// Tocar: luces, interruptores, extractor y música se alternan; el resto abre su tarjeta
    private func tocar(_ q: EquipoPlano) {
        switch q.clase {
        case .luz, .interruptor, .extractor, .parlante, .purificador: casa.alternar(q.id)
        default: nav.entidad = q.id
        }
    }
}

/// Un equipo en el plano: círculo con su ícono; encendido = borde y fondo ámbar (abierta = coral)
struct BotonEquipo: View {
    let q: EquipoPlano
    let on: Bool
    var editando = false
    let tocar: () -> Void
    let mantener: () -> Void
    var body: some View {
        let c: Color = q.clase == .apertura ? ItemRonda.coral : q.clase == .ac ? .hogar("blue") : .hogar("amber")
        Icono(nombre: q.icono, tam: 15)
            .foregroundStyle(on ? c : Color.primary.opacity(0.7))
            .frame(width: 32, height: 32)
            .background(Circle().fill(on ? c.opacity(0.22) : Color(uiColor: .systemBackground)))
            .overlay(Circle().strokeBorder(editando ? Color.hogar("blue") : on ? c : Color.primary.opacity(0.2),
                                           style: StrokeStyle(lineWidth: editando ? 1.6 : on ? 1.6 : 1, dash: editando ? [3, 3] : [])))
            .scaleEffect(editando ? 1.08 : 1)
            .contentShape(Circle().inset(by: -8))
            .onTapGesture(perform: tocar)
            .onLongPressGesture(minimumDuration: 0.4, perform: mantener)
            .accessibilityElement()
            .accessibilityLabel("\(q.nombre), \(on ? "activo" : "inactivo")")
            .accessibilityAddTraits(.isButton)
    }
}


/// Pin de un equipo en la maqueta: sombra, palito y el círculo con el ícono de HA (ámbar encendido, coral abierto)
/// Un equipo fijo como modelo de maqueta (1.40.0, lámina 6 «Equipos con diseño y giro», aprobada por el dueño el 4-dic; reemplaza
/// los cubos de la 1.37): TV con panel y pie, A/C split con aleta y luz, lavadora/secadora con panel, perilla y puerta de vidrio,
/// refri de dos puertas con manillas, calefón con visor, parlante con rejilla, purificador cilíndrico con anillo de luz.
/// `dir` = hacia dónde mira su frente: 0 = +y (muro de atrás a la izquierda), 1 = +x, 2 = −y y 3 = −x (de espaldas al
/// observador: se ve su dorso). Encendido = la pantalla brilla, el A/C echa aire, la lavadora se ve con agua, etc.
/// La base (el punto del piso) queda abajo al centro del cuadro de 60 × 58, como un pin.
struct VolumenPlano: View {
    @Environment(\.colorScheme) private var esquema
    let q: EquipoPlano
    let on: Bool
    /// 1.42.0: alto del muro en pt (el A/C va cerca del techo, el calefón y la placa a media altura)
    var altoMuro: CGFloat = 26
    var dir = 0
    var editando = false

    enum Forma { case tv, ac, parlante, purificador, lavadora, secadora, refri, calefon, placa, cubo,
                 ducha, espejo, encimera, horno, artefacto, lavavajillas, hub, nas, servidor, ups, rack, nvr, roomba, impresora, wallbox, cargador }
    var forma: Forma {
        let i = q.icono.lowercased()
        switch q.clase {
        case .tv: return .tv
        case .ac: return .ac
        case .parlante: return .parlante
        case .purificador: return .purificador
        case .termostato, .extractor: return .placa
        default:
            // 1.43.0 (dueño: «las duchas aparecen como un cubo, termina lo que no terminaste de dibujar»): un modelo por equipo
            if i.contains("shower") { return .ducha }
            if i.contains("mirror") { return .espejo }
            if i.contains("stove") || i.contains("induction") { return .encimera }
            if i.contains("oven") || i.contains("microwave") { return .horno }
            if i.contains("blender") || i.contains("coffee") || i.contains("kettle") { return .artefacto }
            if i.contains("dishwasher") { return .lavavajillas }
            if i.contains("shield") || i.contains("alarm") { return .hub }
            if i.contains("nas") { return .nas }
            if i.contains("server-network") || i.contains("router") || i.contains("switch") { return .rack }
            if i.contains("server") { return .servidor }
            if i.contains("battery") || i.contains("ups") { return .ups }
            if i.contains("cctv") || i.contains("harddisk") { return .nvr }
            if i.contains("robot-vacuum") { return .roomba }
            if i.contains("printer") { return .impresora }
            if i.contains("ev-station") || i.contains("ev-plug") { return .wallbox }
            if i.contains("bicycle") || i.contains("power-plug") || i.contains("charger") { return .cargador }
            if i.contains("tumble") { return .secadora }
            if i.contains("washing") { return .lavadora }
            if i.contains("fridge") || i.contains("freezer") || i.contains("snowflake") { return .refri }
            if i.contains("boiler") || i.contains("water-heater") || i.contains("water-thermometer") || i.contains("thermometer-water") || i.contains("radiator") || i.contains("fire") { return .calefon }
            if i.contains("speaker") { return .parlante }
            if i.contains("television") || i.contains("tv") || i.contains("monitor") { return .tv }
            if i.contains("air-purifier") || i.contains("dehumidifier") { return .purificador }
            return .cubo
        }
    }

    var body: some View {
        let osc = esquema == .dark
        let f = forma, prendido = on, d = dir, muro = altoMuro / ModeloEquipo.K
        Canvas { ctx, size in
            var c = ctx
            if d % 2 == 1 { c.translateBy(x: size.width, y: 0); c.scaleBy(x: -1, y: 1) }   // reflejo isométrico: mira al otro muro
            ModeloEquipo.dibujar(&c, forma: f, on: prendido, dorso: d >= 2, oscuro: osc,
                                 base: CGPoint(x: size.width / 2, y: size.height - 3), muro: muro)
        }
        .frame(width: 60, height: 58 + max(0, altoMuro - 33))
        .overlay(alignment: .bottom) {
            if editando {
                Text(q.nombre).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize()
                    .padding(.horizontal, 4).background(Color.black.opacity(0.6), in: Capsule()).offset(y: 14)
            }
        }
        .overlay {
            if editando { Circle().strokeBorder(Color.hogar("blue"), style: StrokeStyle(lineWidth: 1.4, dash: [3, 3])).frame(width: 34, height: 34).offset(y: 12) }
        }
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("\(q.nombre), \(on ? "activo" : "inactivo")")
        .accessibilityAddTraits(.isButton)
    }
}

/// El dibujo de cada modelo (misma geometría que stacks/…/modelos/gen.py de la propuesta): eje x del plano → (0,866; 0,5),
/// eje y → (−0,866; 0,5), z hacia arriba; K = pt por unidad. El frente de cada equipo mira a +y.
enum ModeloEquipo {
    static let K: CGFloat = 1.25

    static func dibujar(_ ctx: inout GraphicsContext, forma: VolumenPlano.Forma, on: Bool, dorso: Bool, oscuro: Bool, base: CGPoint, muro: CGFloat = 26) {
        let zAC = max(14, muro - 9), zCal = max(6, muro * 0.3), zPla = max(10, muro * 0.42)   // en unidades del modelo
        let cara = oscuro ? Color(red: 0.30, green: 0.31, blue: 0.36) : Color(red: 0.97, green: 0.97, blue: 0.98)
        let lado = oscuro ? Color(red: 0.22, green: 0.23, blue: 0.27) : Color(red: 0.89, green: 0.90, blue: 0.93)
        let tapa = oscuro ? Color(red: 0.38, green: 0.39, blue: 0.44) : .white
        let linea = oscuro ? Color.white.opacity(0.35) : Color(red: 0.36, green: 0.38, blue: 0.44)
        let negro = (Color(red: 0.09, green: 0.09, blue: 0.11), Color(red: 0.06, green: 0.06, blue: 0.08), Color(red: 0.16, green: 0.17, blue: 0.19))
        func p(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CGPoint {
            CGPoint(x: base.x + (x - y) * 0.866 * K, y: base.y + (x + y) * 0.5 * K - z * K)
        }
        func poli(_ ps: [CGPoint], _ fill: Color, _ stroke: Color? = nil, _ w: CGFloat = 0.8) {
            var r = Path(); r.addLines(ps); r.closeSubpath()
            ctx.fill(r, with: .color(fill))
            if let stroke { ctx.stroke(r, with: .color(stroke), style: StrokeStyle(lineWidth: w, lineJoin: .round)) }
        }
        func caja(_ x0: CGFloat, _ y0: CGFloat, _ z0: CGFloat, _ w: CGFloat, _ d: CGFloat, _ h: CGFloat,
                  _ cs: (Color, Color, Color)? = nil, frente: Color? = nil) {
            let (cf, cl, ct) = cs ?? (cara, lado, tapa)
            let x1 = x0 + w, y1 = y0 + d, z1 = z0 + h
            poli([p(x0, y1, z0), p(x1, y1, z0), p(x1, y1, z1), p(x0, y1, z1)], frente ?? (dorso ? cl : cf), linea)
            poli([p(x1, y0, z0), p(x1, y1, z0), p(x1, y1, z1), p(x1, y0, z1)], cl, linea)
            poli([p(x0, y0, z1), p(x1, y0, z1), p(x1, y1, z1), p(x0, y1, z1)], ct, linea)
        }
        func rect(_ x0: CGFloat, _ yf: CGFloat, _ u0: CGFloat, _ v0: CGFloat, _ u1: CGFloat, _ v1: CGFloat, _ fill: Color, _ stroke: Color? = nil) {
            poli([p(x0 + u0, yf, v0), p(x0 + u1, yf, v0), p(x0 + u1, yf, v1), p(x0 + u0, yf, v1)], fill, stroke, 0.5)
        }
        func circ(_ cx: CGFloat, _ yf: CGFloat, _ cz: CGFloat, _ r: CGFloat, _ fill: Color, _ stroke: Color? = nil) {
            poli((0..<28).map { i in let t = CGFloat(i) / 28 * 2 * .pi; return p(cx + r * cos(t), yf, cz + r * sin(t)) }, fill, stroke, 0.7)
        }
        func sombra(_ rx: CGFloat, _ ry: CGFloat) {
            ctx.fill(Path(ellipseIn: CGRect(x: base.x - rx, y: base.y - ry + 2, width: 2 * rx, height: 2 * ry)), with: .color(.black.opacity(oscuro ? 0.3 : 0.1)))
        }
        switch forma {
        case .tv:
            sombra(16, 4)
            if on && !dorso {
                ctx.drawLayer { l in l.addFilter(.blur(radius: 9)); l.fill(Path(ellipseIn: CGRect(x: base.x - 26, y: base.y - 8, width: 52, height: 16)), with: .color(Color(red: 0.5, green: 0.72, blue: 1).opacity(0.45))) }
            }
            caja(-3, -1, 0, 6, 3, 1, negro)
            caja(-0.6, -0.2, 1, 1.2, 0.6, 5, negro)
            caja(-13, -0.6, 5, 26, 1.2, 15, negro)
            if !dorso {
                let pant = on ? Color(red: 0.36, green: 0.58, blue: 0.9) : Color(red: 0.12, green: 0.15, blue: 0.2)
                rect(-13, 0.6, 0.7, 5.7, 25.3, 19.3, pant, negro.1)
                if on { rect(-13, 0.6, 0.7, 13, 12, 19.3, Color.white.opacity(0.16)) }   // reflejo
            }
        case .ac:
            caja(-12, -3, zAC, 24, 4, 7)
            if !dorso {
                rect(-12, 1, 1.5, zAC + 0.8, 22.5, zAC + 1.8, Color(red: 0.79, green: 0.81, blue: 0.85))
                rect(-12, 1, 19.5, zAC + 4.5, 21.5, zAC + 5.5, on ? Color.hogar("green") : Color(red: 0.78, green: 0.8, blue: 0.83))
                if on {
                    var aire = Path()
                    for u in [CGFloat(-7), 0, 7] { aire.move(to: p(u, 1, zAC)); aire.addQuadCurve(to: p(u + 1, 7, zAC - 8), control: p(u - 1, 5, zAC - 3)) }
                    ctx.stroke(aire, with: .color(Color.hogar("blue").opacity(0.75)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                }
            }
        case .lavadora, .secadora:
            sombra(11, 3.5)
            caja(-6, -6, 0, 12, 12, 14)
            if !dorso {
                rect(-6, 6, 0.6, 11.6, 11.4, 13.4, lado, linea)
                circ(-6 + 8.8, 6, 12.5, 0.8, Color(red: 0.42, green: 0.45, blue: 0.5))
                circ(0, 6, 6, 4.3, Color(red: 0.85, green: 0.87, blue: 0.9), linea)
                let vidrio: Color = on ? (forma == .secadora ? Color(red: 1, green: 0.7, blue: 0.36) : Color(red: 0.25, green: 0.72, blue: 0.36))
                                       : Color(red: 0.62, green: 0.71, blue: 0.81)
                circ(0, 6, 6, 3.2, vidrio, linea)
            }
        case .refri:
            sombra(11, 3.5)
            caja(-6, -5, 0, 12, 10, 26)
            if !dorso {
                rect(-6, 5, 0.3, 9.2, 11.7, 9.6, Color(red: 0.79, green: 0.81, blue: 0.85))
                rect(-6, 5, 1.2, 11, 1.9, 17, Color(red: 0.6, green: 0.63, blue: 0.68))
                rect(-6, 5, 1.2, 4, 1.9, 8, Color(red: 0.6, green: 0.63, blue: 0.68))
            }
        case .calefon:
            caja(-5, -3, zCal, 10, 4, 16)
            if !dorso {
                rect(-5, 1, 2, zCal + 8, 8, zCal + 13, Color(red: 0.12, green: 0.12, blue: 0.14))
                rect(-5, 1, 3, zCal + 2, 7, zCal + 3, Color(red: 0.79, green: 0.81, blue: 0.85))
                if on {
                    let a = p(0, 1, zCal + 9.5)
                    var llama = Path(); llama.move(to: CGPoint(x: a.x, y: a.y + 3))
                    llama.addQuadCurve(to: CGPoint(x: a.x, y: a.y - 4), control: CGPoint(x: a.x - 3, y: a.y))
                    llama.addQuadCurve(to: CGPoint(x: a.x, y: a.y + 3), control: CGPoint(x: a.x + 3, y: a.y))
                    ctx.fill(llama, with: .color(.orange))
                }
            }
        case .parlante:
            sombra(6, 2)
            let cuerpo = on ? (Color(red: 0.29, green: 0.23, blue: 0.4), Color(red: 0.23, green: 0.18, blue: 0.32), Color(red: 0.36, green: 0.28, blue: 0.48))
                            : (Color(red: 0.18, green: 0.19, blue: 0.22), Color(red: 0.14, green: 0.15, blue: 0.16), Color(red: 0.24, green: 0.25, blue: 0.28))
            caja(-3, -3, 0, 6, 6, 12, cuerpo)
            if !dorso {
                for v in stride(from: CGFloat(3), through: 9, by: 2) { for u in stride(from: CGFloat(1.2), through: 4.8, by: 1.2) {
                    let c = p(-3 + u, 3, v); ctx.fill(Path(ellipseIn: CGRect(x: c.x - 0.45, y: c.y - 0.45, width: 0.9, height: 0.9)), with: .color(.black.opacity(0.6)))
                } }
            }
            let t = p(0, 0, 12)
            ctx.fill(Path(ellipseIn: CGRect(x: t.x - 1.5, y: t.y - 0.9, width: 3, height: 1.8)), with: .color(on ? Color(red: 0.77, green: 0.55, blue: 1) : Color(white: 0.4)))
        case .purificador:
            sombra(7, 2.5)
            let r = 5 * K * 0.866, arriba = base.y - 18 * K
            ctx.fill(Path(CGRect(x: base.x - r, y: arriba, width: 2 * r, height: base.y - arriba)),
                     with: .linearGradient(Gradient(colors: [tapa, cara, lado]), startPoint: CGPoint(x: base.x - r, y: 0), endPoint: CGPoint(x: base.x + r, y: 0)))
            var bordes = Path(); bordes.move(to: CGPoint(x: base.x - r, y: arriba)); bordes.addLine(to: CGPoint(x: base.x - r, y: base.y))
            bordes.move(to: CGPoint(x: base.x + r, y: arriba)); bordes.addLine(to: CGPoint(x: base.x + r, y: base.y))
            ctx.stroke(bordes, with: .color(linea), lineWidth: 0.8)
            ctx.fill(Path(ellipseIn: CGRect(x: base.x - r, y: base.y - r * 0.55, width: 2 * r, height: r * 1.1)), with: .color(lado))
            var rej = Path()
            for i in -3...3 { let x = base.x + CGFloat(i) * r / 4; rej.move(to: CGPoint(x: x, y: arriba + 5)); rej.addLine(to: CGPoint(x: x, y: base.y - 3)) }
            ctx.stroke(rej, with: .color(linea.opacity(0.5)), lineWidth: 0.5)
            let tp = Path(ellipseIn: CGRect(x: base.x - r, y: arriba - r * 0.55, width: 2 * r, height: r * 1.1))
            ctx.fill(tp, with: .color(tapa)); ctx.stroke(tp, with: .color(linea), lineWidth: 0.8)
            ctx.stroke(Path(ellipseIn: CGRect(x: base.x - r * 0.7, y: arriba - r * 0.38, width: r * 1.4, height: r * 0.76)),
                       with: .color(on ? Color.hogar("green") : Color(white: 0.78)), lineWidth: 1.6)
        case .placa:
            caja(-4, -1, zPla, 8, 1.2, 8, frente: on ? Color.hogar("amber") : nil)
            if !dorso { circ(0, 0.2, zPla + 4, 2.2, on ? Color.orange : Color(white: 0.82), linea) }
        case .ducha:
            // plato, mampara de vidrio en dos caras, barra y regadera; con agua: gotas y vapor
            let hv = max(18, muro * 0.82)
            sombra(10, 3)
            caja(-7, -7, 0, 14, 14, 1.2, (Color(red: 0.93, green: 0.94, blue: 0.96), Color(red: 0.82, green: 0.84, blue: 0.88), .white))
            let vid = Color(red: 0.55, green: 0.78, blue: 0.95)
            poli([p(-7, 7, 1.2), p(7, 7, 1.2), p(7, 7, hv), p(-7, 7, hv)], vid.opacity(dorso ? 0.12 : 0.18), vid.opacity(0.8), 0.9)
            poli([p(7, -7, 1.2), p(7, 7, 1.2), p(7, 7, hv), p(7, -7, hv)], vid.opacity(0.14), vid.opacity(0.8), 0.9)
            var barra = Path(); barra.move(to: p(0, -6.6, 6)); barra.addLine(to: p(0, -6.6, hv - 3)); barra.addLine(to: p(0, -3, hv - 3))
            ctx.stroke(barra, with: .color(Color(white: 0.6)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            let reg = p(0, -3, hv - 3.6)
            ctx.fill(Path(ellipseIn: CGRect(x: reg.x - 3.2, y: reg.y - 1.2, width: 6.4, height: 2.4)), with: .color(Color(white: 0.7)))
            if on {
                var agua = Path()
                for u in stride(from: CGFloat(-2), through: 2, by: 1) { agua.move(to: p(u, -3 + u * 0.4, hv - 5)); agua.addLine(to: p(u * 1.6, -2 + u * 0.6, 3)) }
                ctx.stroke(agua, with: .color(Color.hogar("blue").opacity(0.7)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [2, 2]))
                ctx.drawLayer { l in l.addFilter(.blur(radius: 5)); let c = p(0, 0, hv * 0.6)
                    l.fill(Path(ellipseIn: CGRect(x: c.x - 12, y: c.y - 8, width: 24, height: 16)), with: .color(.white.opacity(oscuro ? 0.25 : 0.7))) }
            }
        case .espejo:
            let z0 = max(8, muro * 0.35)
            caja(-6, -1, z0, 12, 0.8, 13)
            if !dorso {
                rect(-6, -0.2, 0.6, z0 + 0.6, 11.4, z0 + 12.4, on ? Color(red: 0.86, green: 0.93, blue: 1) : Color(red: 0.7, green: 0.8, blue: 0.88), linea)
                rect(-6, -0.2, 1.5, z0 + 7, 4, z0 + 11, .white.opacity(0.45))
                if on { ctx.drawLayer { l in l.addFilter(.blur(radius: 6)); let c = p(0, 0, z0 + 6)
                    l.fill(Path(ellipseIn: CGRect(x: c.x - 14, y: c.y - 9, width: 28, height: 18)), with: .color(Color.hogar("amber").opacity(0.35))) } }
            }
        case .encimera:
            // mesón con la placa negra y cuatro zonas (rojas al cocinar)
            sombra(12, 3.5)
            caja(-8, -5, 0, 16, 10, 11)
            caja(-7, -4, 11, 14, 8, 0.6, negro)
            for (u, v) in [(-3.5, -1.5), (3.5, -1.5), (-3.5, 2), (3.5, 2)] as [(CGFloat, CGFloat)] {
                let c = p(u, v, 11.7)
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 3.4, y: c.y - 1.8, width: 6.8, height: 3.6)),
                           with: .color(on ? Color(red: 1, green: 0.35, blue: 0.2) : Color(white: 0.45)), lineWidth: on ? 1.4 : 0.7)
            }
            if !dorso { rect(-8, 5, 1, 2, 15, 9.5, lado, linea) }
        case .horno:
            // empotrado a media altura, puerta de vidrio oscura con manilla; encendido = interior naranjo
            let z0: CGFloat = 9
            sombra(9, 3)
            caja(-7, -5, 0, 14, 10, z0)
            caja(-7, -5, z0, 14, 10, 11, negro)
            if !dorso {
                rect(-7, 5, 1.5, z0 + 1.5, 12.5, z0 + 7.5, on ? Color(red: 1, green: 0.55, blue: 0.2) : Color(red: 0.2, green: 0.22, blue: 0.26))
                rect(-7, 5, 2, z0 + 8.5, 12, z0 + 9.2, Color(white: 0.7))
            }
        case .artefacto:
            // mesón con una licuadora y un hervidor (los enchufes de la cocina)
            sombra(10, 3)
            caja(-7, -4, 0, 14, 8, 11)
            caja(-5, -2, 11, 4, 4, 2, negro)
            poli([p(-4.6, -1.6, 13), p(-1.4, -1.6, 13), p(-1.8, -1.6, 20), p(-4.2, -1.6, 20)], Color(red: 0.7, green: 0.85, blue: 0.95).opacity(0.7), linea, 0.6)
            caja(1.5, -2, 11, 4, 4, 5, (Color(red: 0.75, green: 0.77, blue: 0.8), Color(red: 0.62, green: 0.64, blue: 0.68), Color(red: 0.85, green: 0.86, blue: 0.88)))
            if on { circ(3.5, 2, 12.5, 0.7, .orange) }
        case .lavavajillas:
            sombra(11, 3.5)
            caja(-6, -6, 0, 12, 12, 14)
            if !dorso {
                rect(-6, 6, 0.6, 11.8, 11.4, 13.4, lado, linea)
                rect(-6, 6, 1.5, 10.8, 10.5, 11.2, Color(white: 0.6))
                circ(-6 + 9.5, 6, 12.6, 0.6, on ? Color.hogar("green") : Color(white: 0.55))
            }
        case .hub:
            // hub de alarma: placa blanca con el logo en luz
            let z0 = max(10, muro * 0.45)
            caja(-3.5, -1.4, z0, 7, 1.4, 9)
            if !dorso { circ(0, 0.05, z0 + 4.5, 1.5, on ? Color.hogar("green") : Color(white: 0.75), linea) }
        case .nas:
            // torre negra con bahías de disco y luces de actividad
            sombra(7, 2.5)
            caja(-4, -5, 0, 8, 10, 11, negro)
            if !dorso {
                for i in 0..<4 {
                    let u = -4 + 1 + CGFloat(i) * 1.6
                    rect(-4, 5, u + 4, 1.2, u + 5.3, 9, Color(red: 0.22, green: 0.23, blue: 0.26), Color.black)
                    circ(u + 0.65, 5, 8.2, 0.3, on ? Color.hogar("green") : Color(white: 0.4))
                }
            }
        case .servidor:
            sombra(6, 2)
            caja(-4, -4, 0, 8, 8, 3, negro)
            if !dorso { rect(-4, 4, 1, 1, 7, 2, Color(red: 0.2, green: 0.21, blue: 0.24)); circ(-4 + 6.5, 4, 1.5, 0.35, on ? Color.hogar("blue") : Color(white: 0.4)) }
        case .ups:
            sombra(6, 2)
            caja(-3, -5, 0, 6, 10, 9, negro)
            if !dorso {
                rect(-3, 5, 1, 5.5, 5, 7.5, on ? Color(red: 0.35, green: 0.7, blue: 1) : Color(red: 0.15, green: 0.2, blue: 0.25))
                circ(0, 5, 3, 0.9, on ? Color.hogar("green") : Color(white: 0.4))
            }
        case .rack:
            // rack de red: UDM y switch con puertas iluminadas
            sombra(9, 3)
            caja(-6, -5, 0, 12, 10, 18, negro)
            if !dorso {
                for (i, z) in [CGFloat(12.5), 9, 5.5].enumerated() {
                    rect(-6, 5, 1, z, 11, z + 2.4, Color(red: 0.85, green: 0.86, blue: 0.88), linea)
                    for k in 0..<6 { circ(-6 + 3 + CGFloat(k) * 1.2, 5, z + 1.2, 0.25, on && (k + i) % 2 == 0 ? Color.hogar("green") : Color(white: 0.55)) }
                }
            }
        case .nvr:
            sombra(7, 2)
            caja(-5, -4, 0, 10, 8, 2.5, (cara, lado, tapa))
            if !dorso { circ(-5 + 8.5, 4, 1.25, 0.4, on ? Color.hogar("blue") : Color(white: 0.6)) }
        case .roomba:
            // disco bajo con su base de carga detrás
            sombra(7, 3)
            caja(-3, -6, 0, 6, 1.5, 5, negro)
            let c = p(0, 0.5, 1.8), r = 5.5 * K
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.55 + 1.6, width: 2 * r, height: r * 1.1)), with: .color(negro.1))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.55, width: 2 * r, height: r * 1.1)), with: .color(negro.2))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r * 0.45, y: c.y - r * 0.25, width: r * 0.9, height: r * 0.5)),
                       with: .color(on ? Color.hogar("blue") : Color(white: 0.45)), lineWidth: 1.1)
        case .impresora:
            sombra(10, 3)
            caja(-7, -5, 0, 14, 10, 8)
            caja(-5, -4, 8, 10, 6, 0.6, (lado, lado, Color(white: 0.75)))
            if !dorso { rect(-7, 5, 2, 2, 12, 3, Color(white: 0.55)); rect(-7, 5, 10.5, 5.5, 12.5, 6.8, on ? Color.hogar("green") : Color(white: 0.5)) }
        case .wallbox:
            let z0 = max(10, muro * 0.4)
            caja(-4, -1.6, z0, 8, 1.6, 10, negro)
            if !dorso {
                circ(0, 0, z0 + 5.5, 2.4, Color(red: 0.12, green: 0.13, blue: 0.15), Color(white: 0.4))
                ctx.stroke(Path(ellipseIn: { let c = p(0, 0, z0 + 5.5); return CGRect(x: c.x - 2.4, y: c.y - 2.4, width: 4.8, height: 4.8) }()),
                           with: .color(on ? Color.hogar("green") : Color(white: 0.5)), lineWidth: 1.2)
            }
            var cable = Path(); cable.move(to: p(0, 0, z0)); cable.addQuadCurve(to: p(3, 5, 1), control: p(0, 3, 0))
            ctx.stroke(cable, with: .color(negro.0), lineWidth: 1.4)
        case .cargador:
            let z0: CGFloat = 4
            caja(-2.5, -1.2, z0, 5, 1.2, 3.5)
            if !dorso { circ(0, 0, z0 + 1.75, 0.6, on ? Color.hogar("green") : Color(white: 0.6)) }
            var cable = Path(); cable.move(to: p(0, 0, z0)); cable.addQuadCurve(to: p(2, 6, 0.3), control: p(0, 4, 0))
            ctx.stroke(cable, with: .color(linea), lineWidth: 1)
        case .cubo:
            sombra(8, 2.5)
            caja(-5, -5, 0, 10, 10, 9, frente: on ? Color.hogar("amber").opacity(0.55) : nil)
            if !dorso { rect(-5, 5, 1.5, 6.5, 3, 7.5, on ? Color.hogar("green") : Color(white: 0.7)) }
        }
    }

    /// Hacia dónde mira un equipo sin giro guardado: de espaldas al muro más cercano (frente hacia el interior de la pieza)
    static func dirAuto(_ p: CGPoint, recintos: [Manifiesto.Plano.Recinto]) -> Int {
        var mejor: (CGFloat, CGPoint)? = nil
        for r in recintos {
            let ps = r.puntos
            for i in ps.indices {
                let a = ps[i], b = ps[(i + 1) % ps.count]
                let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
                guard l2 > 0 else { continue }
                let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
                let q = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
                let dist = hypot(p.x - q.x, p.y - q.y)
                if mejor == nil || dist < mejor!.0 { mejor = (dist, q) }
            }
        }
        guard let (_, q) = mejor else { return 0 }
        let n = CGPoint(x: p.x - q.x, y: p.y - q.y)   // del muro hacia el equipo = hacia adentro
        if abs(n.x) > abs(n.y) { return n.x > 0 ? 1 : 3 }
        return n.y > 0 ? 0 : 2
    }

    /// Lo mismo, pero solo entre los muros del fondo (el frente queda hacia el observador): el giro automático
    static func dirVisible(_ p: CGPoint, recintos: [Manifiesto.Plano.Recinto]) -> Int {
        var mejor: (CGFloat, Int)? = nil
        for r in recintos {
            let ps = r.puntos
            for i in ps.indices {
                let a = ps[i], b = ps[(i + 1) % ps.count]
                let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
                guard l2 > 0 else { continue }
                let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
                let q = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
                let n = CGPoint(x: p.x - q.x, y: p.y - q.y)
                let dir = abs(n.x) > abs(n.y) ? (n.x > 0 ? 1 : 3) : (n.y > 0 ? 0 : 2)
                guard dir <= 1 else { continue }
                let dist = hypot(n.x, n.y)
                if mejor == nil || dist < mejor!.0 { mejor = (dist, dir) }
            }
        }
        return mejor?.1 ?? dirAuto(p, recintos: recintos)
    }
}

/// Tipo de luz según su ícono en HA (1.36.0)
enum TipoLuz {
    case techo, lampara, tira
    init(_ icono: String) {
        let i = icono.lowercased()
        if i.contains("lamp") && !i.contains("ceiling") { self = .lampara }
        else if i.contains("strip") || i.contains("string-lights") || i.contains("led-variant") || i.contains("wall-sconce-flat") { self = .tira }
        else { self = .techo }
    }
}

/// Una luz modelada en la pieza (1.36.0, opción B): foco de techo = disco chato con su resplandor, lámpara = pie + pantalla,
/// tira LED = barra a lo largo. Ámbar encendida, blanca apagada. Ocupa el mismo cuadro que un pin (base abajo al centro).
struct LuzPlano: View {
    @Environment(\.colorScheme) private var esquema
    let q: EquipoPlano
    let on: Bool
    var editando = false
    var body: some View {
        let amb = Color.hogar("amber")
        let apag = esquema == .dark ? Color(red: 0.2, green: 0.21, blue: 0.26) : Color.white
        let borde = on ? Color(red: 0.69, green: 0.47, blue: 0) : Color.primary.opacity(0.35)
        ZStack(alignment: .bottom) {
            Color.clear
            switch TipoLuz(q.icono) {
            case .techo:
                Ellipse().fill(on ? amb : apag).overlay(Ellipse().strokeBorder(borde, lineWidth: 1.2))
                    .frame(width: 18, height: 9)
                    .shadow(color: on ? amb.opacity(0.9) : .clear, radius: 6)
                    .padding(.bottom, 2)
            case .lampara:
                VStack(spacing: 0) {
                    Path { p in p.move(to: CGPoint(x: 4, y: 0)); p.addLine(to: CGPoint(x: 14, y: 0)); p.addLine(to: CGPoint(x: 18, y: 10)); p.addLine(to: CGPoint(x: 0, y: 10)); p.closeSubpath() }
                        .fill(on ? amb : apag).overlay(Path { p in p.move(to: CGPoint(x: 4, y: 0)); p.addLine(to: CGPoint(x: 14, y: 0)); p.addLine(to: CGPoint(x: 18, y: 10)); p.addLine(to: CGPoint(x: 0, y: 10)); p.closeSubpath() }.stroke(borde, lineWidth: 1))
                        .frame(width: 18, height: 10)
                        .shadow(color: on ? amb.opacity(0.9) : .clear, radius: 6)
                    Rectangle().fill(Color.primary.opacity(0.55)).frame(width: 1.6, height: 16)
                    Ellipse().fill(Color.primary.opacity(0.45)).frame(width: 10, height: 4)
                }
            case .tira:
                Capsule().fill(on ? amb : apag).overlay(Capsule().strokeBorder(borde, lineWidth: 1))
                    .frame(width: 34, height: 5)
                    .rotationEffect(.degrees(-28))
                    .shadow(color: on ? amb.opacity(0.9) : .clear, radius: 5)
                    .padding(.bottom, 6)
            }
        }
        .frame(width: 40, height: 27 + 26 - 15 + 5)
        .overlay(alignment: .bottom) {
            if editando {
                Text(q.nombre).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize()
                    .padding(.horizontal, 4).background(Color.black.opacity(0.6), in: Capsule()).offset(y: 14)
            }
        }
        .overlay {
            if editando { Circle().strokeBorder(Color.hogar("blue"), style: StrokeStyle(lineWidth: 1.4, dash: [3, 3])).frame(width: 30, height: 30).offset(y: 12) }
        }
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("\(q.nombre), \(on ? "encendida" : "apagada")")
        .accessibilityAddTraits(.isButton)
    }
}

struct PinEquipo: View {
    @Environment(\.colorScheme) private var esquema
    let q: EquipoPlano
    let on: Bool
    var editando = false
    var alto: CGFloat = 26
    var body: some View {
        let c: Color = q.clase == .apertura ? ItemRonda.coral : q.clase == .ac ? .hogar("blue") : .hogar("amber")
        VStack(spacing: 0) {
            Icono(nombre: q.icono, tam: 14)
                .foregroundStyle(on ? Color.black : Color.primary.opacity(0.9))
                .frame(width: 27, height: 27)
                .background(Circle().fill(on ? c : (esquema == .dark ? Color(red: 0.11, green: 0.12, blue: 0.16) : Color.white)))
                .overlay(Circle().strokeBorder(editando ? Color.hogar("blue") : on ? c : Color.primary.opacity(0.25),
                                               style: StrokeStyle(lineWidth: editando ? 1.6 : 1, dash: editando ? [3, 3] : [])))
                .shadow(color: on ? c.opacity(0.55) : .black.opacity(esquema == .dark ? 0.4 : 0.15), radius: on ? 8 : 3)
            Rectangle().fill((on ? c : Color.primary).opacity(0.5)).frame(width: 1.5, height: alto - 15)
            Ellipse().fill(Color.black.opacity(0.45)).frame(width: 12, height: 5)
        }
        .overlay(alignment: .bottom) {
            if editando {
                Text(q.nombre).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize()
                    .padding(.horizontal, 4).background(Color.black.opacity(0.6), in: Capsule()).offset(y: 14)
            }
        }
        .frame(height: 27 + alto - 15 + 5)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("\(q.nombre), \(on ? "activo" : "inactivo")")
        .accessibilityAddTraits(.isButton)
    }
}

/// Ficha de un equipo bajo la maqueta (el lenguaje de las fichas de la app: círculo con ícono, nombre y estado; teñida
/// en ámbar si está encendido y en coral si está abierto)
struct FichaEquipoPlano: View {
    let q: EquipoPlano
    let on: Bool
    let estado: String
    var body: some View {
        let c: Color = q.clase == .apertura ? ItemRonda.coral : q.clase == .ac ? .hogar("blue") : .hogar("amber")
        HStack(spacing: 10) {
            Icono(nombre: q.icono, tam: 17).foregroundStyle(on ? Color.black : Color.primary.opacity(0.85))
                .frame(width: 34, height: 34).background(Circle().fill(on ? c : Color.primary.opacity(0.1)))
            VStack(alignment: .leading, spacing: 1) {
                Text(q.nombre).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(estado).font(.caption).foregroundStyle(on ? c : .secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(on ? AnyShapeStyle(LinearGradient(colors: [c.opacity(0.28), c.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                       : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}


/// Qué se edita: una ventana existente o una nueva (v nil)
struct EdicionVentana: Identifiable {
    let v: Manifiesto.Plano.Ventana?
    var id: String { v?.id ?? "nueva" }
}

/// Editor de una ventana o puerta del plano (1.42.0, pedido del dueño: «posibilidad de editar las ventanas para que reflejen la
/// realidad; atrás de la lavadora hay un muro y una ventana alta»): tipo, altura, muro, posición y ancho; borrar. Se guarda en
/// HA («hogar_plano» → `ventanas`), así que lo ven todos los teléfonos. Una ventana nueva no tiene sensor: queda cerrada.
struct EditorVentana: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var dismiss
    struct Muro: Hashable { let nombre: String; let a, b: CGPoint }
    enum Altura: String, CaseIterable, Identifiable {
        case baja = "Baja", normal = "Normal", alta = "Alta", completa = "Piso a techo"
        var id: String { rawValue }
        var z: [Double] { switch self { case .baja: [0.1, 0.55]; case .normal: [0.3, 0.85]; case .alta: [0.62, 0.93]; case .completa: [0.03, 0.97] } }
        static func de(_ z1: CGFloat, _ z2: CGFloat) -> Altura {
            allCases.min { abs($0.z[0] - z1) + abs($0.z[1] - z2) < abs($1.z[0] - z1) + abs($1.z[1] - z2) } ?? .normal
        }
    }
    let ed: EdicionVentana
    let muros: [Muro]
    @State private var tipo = "corredera"
    @State private var altura = Altura.normal
    @State private var muro = 0
    @State private var centro = 0.5
    @State private var ancho = 0.4
    @State private var nombre = ""
    @State private var guardando = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Tipo", selection: $tipo) {
                        Text("Corredera").tag("corredera"); Text("Abatible").tag("abatible"); Text("Puerta").tag("puerta")
                    }
                    .pickerStyle(.segmented)
                    if tipo != "puerta" {
                        Picker("Altura", selection: $altura) { ForEach(Altura.allCases) { Text($0.rawValue).tag($0) } }
                    }
                    TextField("Nombre", text: $nombre)
                }
                Section("Dónde") {
                    Picker("Muro", selection: $muro) { ForEach(muros.indices, id: \.self) { Text(muros[$0].nombre).tag($0) } }
                    VStack(alignment: .leading) {
                        Text("Posición en el muro").font(.subheadline)
                        Slider(value: $centro, in: 0...1)
                    }
                    VStack(alignment: .leading) {
                        Text("Ancho").font(.subheadline)
                        Slider(value: $ancho, in: 0.08...1)
                    }
                }
                if let v = ed.v {
                    Section {
                        if v.e != nil { LabeledContent("Sensor", value: "conectado") }
                        if let id = v.id, !id.hasPrefix("n-"), casa.ventanasEdit[id] != nil {
                            Button("Volver a como venía en el plano") { guardar(nil) }
                        }
                        Button(v.tipo == "puerta" ? "Borrar puerta" : "Borrar ventana", role: .destructive) {
                            guardar((v.id ?? "").hasPrefix("n-") ? nil : Casa.VentanaEdit(borrada: true))
                        }
                    }
                }
            }
            .navigationTitle(ed.v == nil ? "Nueva" : (ed.v?.n ?? "Ventana"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        guard muros.indices.contains(muro) else { return }
                        let m = muros[muro]
                        let t0 = max(0, centro - ancho / 2), t1 = min(1, centro + ancho / 2)
                        let pa = CGPoint(x: m.a.x + (m.b.x - m.a.x) * t0, y: m.a.y + (m.b.y - m.a.y) * t0)
                        let pb = CGPoint(x: m.a.x + (m.b.x - m.a.x) * t1, y: m.a.y + (m.b.y - m.a.y) * t1)
                        guardar(Casa.VentanaEdit(a: [Double(pa.x.rounded()), Double(pa.y.rounded())], b: [Double(pb.x.rounded()), Double(pb.y.rounded())],
                                                 tipo: tipo, n: nombre.isEmpty ? nil : nombre,
                                                 z: tipo == "puerta" ? [0, 0.95] : altura.z))
                    }
                    .disabled(guardando || muros.isEmpty)
                }
            }
            .onAppear(perform: cargar)
        }
        .presentationDetents([.medium, .large])
        .hojaOpaca()
    }

    private func cargar() {
        guard let v = ed.v else { nombre = "Ventana"; return }
        tipo = v.tipo ?? "corredera"; nombre = v.n ?? ""
        altura = Altura.de(v.z1, v.z2)
        // el muro donde está y su posición/ancho en fracción del muro
        let mid = CGPoint(x: (v.pa.x + v.pb.x) / 2, y: (v.pa.y + v.pb.y) / 2)
        func t(_ m: Muro, _ p: CGPoint) -> CGFloat {
            let dx = m.b.x - m.a.x, dy = m.b.y - m.a.y, l2 = max(1, dx * dx + dy * dy)
            return ((p.x - m.a.x) * dx + (p.y - m.a.y) * dy) / l2
        }
        func dist(_ m: Muro) -> CGFloat {
            let u = max(0, min(1, t(m, mid))); return hypot(mid.x - (m.a.x + (m.b.x - m.a.x) * u), mid.y - (m.a.y + (m.b.y - m.a.y) * u))
        }
        if let i = muros.indices.min(by: { dist(muros[$0]) < dist(muros[$1]) }) {
            muro = i
            let a = t(muros[i], v.pa), b = t(muros[i], v.pb)
            centro = Double(max(0, min(1, (a + b) / 2))); ancho = Double(max(0.08, min(1, abs(b - a))))
        }
    }

    private func guardar(_ cambio: Casa.VentanaEdit?) {
        guardando = true
        let id = ed.v?.id ?? "n-" + String(UUID().uuidString.prefix(8)).lowercased()
        Task {
            let ok = await casa.guardarVentana(id, cambio)
            guardando = false
            if ok { dismiss() } else { Presentador.aviso("No se pudo guardar", "Editar el plano necesita una cuenta de administrador de Home Assistant.") }
        }
    }
}
