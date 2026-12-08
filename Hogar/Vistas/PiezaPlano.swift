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
    /// `conHijas`: con lo de sus subpiezas (baño, clóset). El plano y la maqueta piden solo lo de la pieza (1.47.2)
    func equiposPlano(_ pieza: Manifiesto.Pieza, plano: Manifiesto.Plano, conHijas: Bool = true) -> [EquipoPlano] {
        let hijas = conHijas ? (manifiesto?.piezas ?? []).filter { $0.dentro_de == pieza.id } : []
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
            if let t = (Thread.isMainThread ? MainActor.assumeIsolated({ Casa.actual?.tempAhora(q.id) }) : nil) ?? en.attrs["current_temperature"] as? Double { return "\(Fmt.num(t, 1))°" }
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
        // 1.46.3 (dueño: «siguen fantasmas; hice desaparecer el Sonos de la terraza»): un lugar guardado fuera de la pieza del
        // equipo (arrastrado fuera de la casa o a la pieza vecina) no se usa: vuelve al reparto automático
        let rec = Dictionary(eqs.map { ($0.id, $0.recinto) }, uniquingKeysWith: { a, _ in a })
        let vale = { (e: String, pt: CGPoint) -> Bool in rec[e].map { dentro(pt, recinto: $0, plano: plano) } ?? true }
        if let u = plano.ubic { for (e, p) in u where p.count == 2 && vale(e, CGPoint(x: p[0], y: p[1])) { pos[e] = CGPoint(x: p[0], y: p[1]) } }
        for (e, p) in propias where p.count == 2 && pos[e] != nil && vale(e, CGPoint(x: p[0], y: p[1])) { pos[e] = CGPoint(x: p[0], y: p[1]) }
        return pos
    }

    /// ¿El punto cae en la pieza del recinto `k` (cualquiera de sus recintos, con 6 px de holgura en los bordes)?
    /// 1.49.2 (dueño: «muy difícil alinear luces y pasillos»): al arrastrar, la luz se imanta (a menos de ~0,6 paso) a la x o
    /// la y de otra luz de la pieza y al centro del pasillo en ese punto (punto medio entre los muros más cercanos a cada lado);
    /// si no hay nada cerca, a la grilla. Devuelve el punto y las guías que se imantaron (para dibujarlas).
    static func ajustar(_ c: CGPoint, otras: [CGPoint], recintos: [Manifiesto.Plano.Recinto], paso: CGFloat, grilla: Bool)
        -> (CGPoint, CGFloat?, CGFloat?) {
        // centro del pasillo: cortes de una recta horizontal (o vertical) por c con los muros de la pieza
        func medio(horizontal: Bool) -> CGFloat? {
            var menor: CGFloat?, mayor: CGFloat?
            let v = horizontal ? c.x : c.y
            for r in recintos {
                let ps = r.puntos
                for i in ps.indices {
                    let a = ps[i], b = ps[(i + 1) % ps.count]
                    let (a1, b1, a2, b2, w) = horizontal ? (a.y, b.y, a.x, b.x, c.y) : (a.x, b.x, a.y, b.y, c.x)
                    guard a1 != b1, min(a1, b1) <= w, w <= max(a1, b1) else { continue }
                    let corte = a2 + (w - a1) * (b2 - a2) / (b1 - a1)
                    if corte < v { menor = max(menor ?? -.infinity, corte) } else if corte > v { mayor = min(mayor ?? .infinity, corte) }
                }
            }
            guard let menor, let mayor else { return nil }
            return (menor + mayor) / 2
        }
        let tol = paso * 0.6
        func imantar(_ v: CGFloat, _ cands: [CGFloat]) -> CGFloat? {
            cands.filter { abs($0 - v) <= tol }.min { abs($0 - v) < abs($1 - v) }
        }
        let gx = imantar(c.x, otras.map(\.x) + [medio(horizontal: true)].compactMap { $0 })
        let gy = imantar(c.y, otras.map(\.y) + [medio(horizontal: false)].compactMap { $0 })
        let x = gx ?? (grilla ? (c.x / paso).rounded() * paso : c.x)
        let y = gy ?? (grilla ? (c.y / paso).rounded() * paso : c.y)
        return (CGPoint(x: x, y: y), gx, gy)
    }

    static func dentro(_ pt: CGPoint, recinto k: String, plano: Manifiesto.Plano) -> Bool {
        guard let r0 = plano.recintos.first(where: { $0.k == k }) else { return true }
        let grupo = r0.p.map { p in plano.recintos.filter { $0.p == p } } ?? [r0]
        return grupo.contains { r in
            var pa = Path(); pa.addLines(r.puntos); pa.closeSubpath()
            return pa.contains(pt) || [(-6, 0), (6, 0), (0, -6), (0, 6)].contains { pa.contains(CGPoint(x: pt.x + $0.0, y: pt.y + $0.1)) }
        }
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
    /// 1.46.0 (dueño: «la opción de cambiar el tamaño de los objetos y de hacer lock en su orientación; ahora los giro y gira
    /// toda la vista»): en «Ubicar», tocar un equipo lo selecciona y abajo aparecen Girar · − · + · Fijar (ya no gira al
    /// tocarlo, y el botón de girar la vista se esconde mientras se ubica). Fijado, no se arrastra, no gira ni cambia de tamaño.
    @State private var sel: String?
    @State private var fijoMov: [String: Bool] = [:]
    /// 1.49.2 (dueño: «me es muy difícil alinear luces y pasillos»): guías de alineación mientras se arrastra (x / y del plano)
    @State private var guiaX: CGFloat?
    @State private var guiaY: CGFloat?
    /// zoom y desplazamiento de la maqueta en Ubicar
    @State private var zEd: CGFloat = 1
    @State private var pEd: CGSize = .zero
    @GestureState private var pinEd: CGFloat = 1
    @GestureState private var arrEd: CGSize = .zero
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
    /// 1.44.0: estilo de las luces en la maqueta (A corte · B techo · C pieza iluminada · 0 el de 1.43). DEBUG: «-planoLuz X»
    static var estiloLuz: String {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-planoLuz"), i + 1 < a.count { return a[i + 1] }
        return UserDefaults.standard.string(forKey: "plano.luz") ?? "AC"   // 1.44.0: A + C por omisión
    }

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
            // 1.47.2 (dueño: «al hacer click en Dorm Principal me muestra dormitorio + baño + clóset, creo que eso está mal»):
            // la maqueta es solo la pieza; sus subpiezas tienen la suya
            let eqs = casa.equiposPlano(pieza, plano: pl, conHijas: false)
            let hijas: [String] = []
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
            .task {
                await casa.cargarUbicPlano(); await casa.cargarRegistro()
                // DEBUG (capturas): «…:ubicar:sel» abre Ubicar con el primer equipo seleccionado
                if ProcessInfo.processInfo.environment["HOGAR_DET"]?.hasSuffix(":ubicar:sel") == true {
                    editando = true; sel = eqs.first { $0.clase == .luz }?.id
                }
            }
            .toolbar {
                if casa.esAdmin && !editando {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Ubicar") { sel = nil; zEd = 1; pEd = .zero; editando = true }
                    }
                }
            }
            // 1.46.3 (dueño: «muy difícil mover cosas con tan poco zoom, modo editar cuarto podría ser mejor»): Ubicar abre la
            // pieza a pantalla completa (la maqueta ocupa todo el alto) con la barra del equipo elegido
            .fullScreenCover(isPresented: $editando) {
                NavigationStack {
                    VStack(spacing: 10) {
                        cabecera(eqs)
                        lamina(rs, eqs, pos, paso: paso, alto: .infinity)
                    }
                    .padding(.horizontal, 12).padding(.bottom, 8)
                    .background(Color(uiColor: .systemGroupedBackground))
                    .navigationTitle("Ubicar · \(pieza.nombreCorto)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Menu {
                                Button("Volver al reparto automático", systemImage: "arrow.uturn.backward") {
                                    Task { _ = await casa.guardarUbicPlano(Dictionary(uniqueKeysWithValues: eqs.map { ($0.id, nil) }),
                                                                            giros: Dictionary(uniqueKeysWithValues: eqs.map { ($0.id, nil) }),
                                                                            tams: Dictionary(uniqueKeysWithValues: eqs.map { ($0.id, nil) }),
                                                                            fijos: Dictionary(uniqueKeysWithValues: eqs.map { ($0.id, false) })); descartar(); editando = false }
                                }
                                Button("Agregar ventana o puerta", systemImage: "plus.square.dashed") { editarVentana = EdicionVentana(v: nil) }
                                Button("Descartar cambios", systemImage: "xmark", role: .destructive) { descartar(); editando = false }
                            } label: { Image(systemName: "ellipsis.circle") }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Listo") { guardar() }.fontWeight(.semibold).disabled(guardando)
                        }
                    }
                    .sheet(item: $editarVentana) { ed in
                        EditorVentana(ed: ed, muros: Self.muros(pl.recintos.filter { r in r.p == pieza.id || (casa.manifiesto?.piezas ?? []).contains(where: { h in h.dentro_de == pieza.id && h.id == r.p }) }))
                            .environment(casa)
                    }
                }
                .environment(casa).environment(nav)
            }
        }
    }

    private func fijo(_ id: String) -> Bool { fijoMov[id] ?? casa.fijoPlano.contains(id) }
    private var hayCambios: Bool { !mov.isEmpty || !fijoMov.isEmpty }
    private func descartar() { mov = [:]; fijoMov = [:]; sel = nil }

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
                ChipDato(icono: "hand.draw", texto: "Arrastra o toca una luz", color: .hogar("blue"))
                Button { grilla.toggle() } label: {
                    ChipDato(icono: grilla ? "square.grid.3x3.fill" : "square.grid.3x3", texto: grilla ? "Grilla" : "Libre", color: grilla ? .hogar("blue") : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(grilla ? "Ajustar a grilla: activado" : "Ajustar a grilla: desactivado")
                let n = Set(mov.keys).union(fijoMov.keys).count
                if n > 0 { ChipDato(icono: "pencil", texto: "\(n) \(n == 1 ? "cambio" : "cambios")") }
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
        guard hayCambios else { sel = nil; withAnimation { editando = false }; return }
        guardando = true
        let cambios: [String: [Double]?] = mov.mapValues { [Double($0.x.rounded()), Double($0.y.rounded())] }
        Task {
            let ok = await casa.guardarUbicPlano(cambios, fijos: fijoMov)
            guardando = false
            if ok { descartar(); withAnimation { editando = false } }
            else { Presentador.aviso("No se pudo guardar", "Ubicar los equipos necesita una cuenta de administrador de Home Assistant.") }
        }
    }

    // MARK: maqueta (1.33.0, propuesta A elegida por el dueño: «la general quedó 10/10, esta es patética»)

    /// La pieza en isométrico, con las vecinas atenuadas como contexto, muros con caras, la corredera abierta sin muro y
    /// cada equipo como un pin parado en su lugar (ícono de HA; ámbar encendido, coral abierto). Luces encendidas = brillo.
    private func lamina(_ rs: [Manifiesto.Plano.Recinto], _ eqs: [EquipoPlano], _ pos: [String: CGPoint], paso: CGFloat, alto: CGFloat? = nil) -> some View {
        // 1.44.2 (dueño: «la rotación tan instantánea marea»): el giro se anima de forma continua (Girable interpola el ángulo)
        let ed = alto != nil
        return Girable(angulo: Double(vista)) { ang in laminaGirada(rs, eqs, pos, paso: paso, ang: ang) }
        // 1.46.3: en Ubicar (pantalla completa) se acerca con pellizco o +/− y se mueve arrastrando el fondo; arrastrar un
        // equipo lo mueve a él (el gesto del equipo gana al del fondo)
        .scaleEffect(ed ? zEd * pinEd : 1)
        .offset(ed ? CGSize(width: pEd.width + arrEd.width, height: pEd.height + arrEd.height) : .zero)
        .frame(maxHeight: alto ?? (Pared.esIPad ? 640 : 460))   // 1.44.1: en el iPad la maqueta crece; Ubicar: todo el alto
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 10)
            .updating($arrEd) { v, st, _ in st = v.translation }
            .onEnded { v in pEd.width += v.translation.width; pEd.height += v.translation.height },
                 including: ed ? .all : .subviews)
        .simultaneousGesture(MagnifyGesture()
            .updating($pinEd) { v, st, _ in st = v.magnification }
            .onEnded { v in zEd = min(5, max(1, zEd * v.magnification)); if zEd == 1 { withAnimation(.snappy) { pEd = .zero } } },
                             including: ed ? .all : .subviews)
        // 1.41.0: girar la maqueta 90° para ver de frente lo que está en los muros de adelante
        .overlay(alignment: .topTrailing) {
            if ed {
                VStack(spacing: 8) {
                    ForEach([("plus.magnifyingglass", "Acercar", 1.5), ("minus.magnifyingglass", "Alejar", 1 / 1.5)], id: \.0) { ic, et, m in
                        Button {
                            withAnimation(.snappy) {
                                zEd = min(5, max(1, zEd * m))
                                pEd = zEd == 1 ? .zero : CGSize(width: pEd.width * m, height: pEd.height * m)
                            }
                        } label: {
                            Image(systemName: ic).font(.system(size: 15, weight: .semibold))
                                .frame(width: 40, height: 40).background(.regularMaterial, in: Circle())
                        }
                        .buttonStyle(.tocable)
                        .accessibilityLabel(et)
                    }
                }
                .padding(10)
            } else if !editando {
                Button { withAnimation(.easeInOut(duration: 0.7)) { vista += 1 } } label: {
                    Image(systemName: "rotate.3d").font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36).background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.tocable).padding(10)
                .accessibilityLabel("Girar la vista")
            }
        }
        // 1.47.0: lo que pasa en la pieza: el clima con su nombre y los demás efectos como íconos chicos
        .overlay(alignment: .topLeading) {
            let ef = casa.efectosPlano(pieza.id)
            if !ef.vacio {
                HStack(spacing: 6) {
                    if let c = ef.clima { ChipDato(icono: c.icono, texto: c.texto, color: c.color) }
                    ForEach(Array(ef.iconos.dropFirst(ef.clima == nil || ef.alerta ? 0 : 1).enumerated()), id: \.offset) { _, ic in
                        if ic.0 != ef.clima?.icono {
                            Image(systemName: ic.0).font(.system(size: 12, weight: .semibold)).foregroundStyle(ic.1)
                                .frame(width: 26, height: 26).background(Color.black.opacity(0.28), in: Circle())
                        }
                    }
                }
                .padding(12)
            }
        }
        .overlay(alignment: .bottom) {
            if editando, let id = sel, let q = eqs.first(where: { $0.id == id }) { barraEquipo(q, rs: rs, pos: pos).padding(10) }
        }
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(esquema == .dark
                    ? AnyShapeStyle(RadialGradient(colors: [Color(red: 0.11, green: 0.13, blue: 0.19), Color(red: 0.07, green: 0.075, blue: 0.095)],
                                                   center: .top, startRadius: 10, endRadius: 520))
                    : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func laminaGirada(_ rs: [Manifiesto.Plano.Recinto], _ eqs: [EquipoPlano], _ pos: [String: CGPoint], paso: CGFloat, ang: Double) -> some View {
        let plano = casa.manifiesto?.plano
        // DEBUG (capturas de noche): «-planoSimular» dibuja todas las luces de la pieza encendidas
        let simular = ProcessInfo.processInfo.arguments.contains("-planoSimular")
        let act: (EquipoPlano) -> Bool = { q in simular && q.clase == .luz ? true : casa.activo(q) }
        let propios = Set(rs.map(\.k))
        // giro de la vista (1.41.0): rota la planta 90° × vista alrededor del centro de la pieza antes de proyectarla
        let cps = rs.flatMap(\.puntos)
        let cen = CGPoint(x: cps.map(\.x).reduce(0, +) / CGFloat(max(1, cps.count)), y: cps.map(\.y).reduce(0, +) / CGFloat(max(1, cps.count)))
        // ángulo continuo (vista × 90°); los modelos toman la orientación entera más cercana
        let vueltas = ((Int(ang.rounded()) % 4) + 4) % 4
        let th = ang * .pi / 2, co = CGFloat(cos(th)), si = CGFloat(sin(th))
        let R: (CGPoint) -> CGPoint = { p in
            let x = p.x - cen.x, y = p.y - cen.y
            return CGPoint(x: x * co - y * si + cen.x, y: x * si + y * co + cen.y)
        }
        let Rinv: (CGPoint) -> CGPoint = { p in
            let x = p.x - cen.x, y = p.y - cen.y
            return CGPoint(x: x * co + y * si + cen.x, y: -x * si + y * co + cen.y)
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
            // 1.44.0 (propuestas del 4-dic, «las luces parecen flotando en un limbo»): A = corte a ~1 m (muros bajos, la luz de
            // techo como mancha en el piso), B = techo insinuado (borde de la losa con los focos colgados), C = pieza iluminada
            // (piso teñido por pieza, sin conos ni halos por luz). «0» = como hasta 1.43
            let estilo = PiezaPlanoView.estiloLuz
            let hPared = ["A", "AC"].contains(estilo) ? hMuro * 0.42 : hMuro
            let enTecho = estilo == "B" || estilo == "0"
            // 1.44.2 (dueño: «resolver el stacking de cosas una encima de otra»): una luz en el piso que cae casi sobre un equipo
            // se corre hacia el centro de la pieza; las tiras se alinean con su muro (antes iban siempre a −28° y cruzaban la TV)
            let enPisoLuz: (EquipoPlano) -> Bool = { !enTecho && $0.clase == .luz && TipoLuz($0.icono) != .lampara }
            let volumenes: [CGPoint] = []   // 1.47.0: sin equipos dibujados
            let umbral = paso * 2.4
            let posV: [String: CGPoint] = Dictionary(uniqueKeysWithValues: eqs.compactMap { q -> (String, CGPoint)? in
                guard var p = pos[q.id] else { return nil }
                if enPisoLuz(q) || (q.clase == .luz && TipoLuz(q.icono) == .lampara), !editando {
                    for v in volumenes where hypot(p.x - v.x, p.y - v.y) < umbral {
                        var dx = cen.x - v.x, dy = cen.y - v.y
                        let l = max(hypot(dx, dy), 0.001); dx /= l; dy /= l
                        p = CGPoint(x: v.x + dx * umbral, y: v.y + dy * umbral)
                    }
                }
                return (q.id, p)
            })
            let anguloMuro: (CGPoint) -> Double = { p in
                var mejor: (CGFloat, CGPoint, CGPoint)? = nil
                for r in rs {
                    let ps = r.puntos
                    for i in ps.indices {
                        let a = ps[i], b = ps[(i + 1) % ps.count]
                        let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
                        guard l2 > 0 else { continue }
                        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
                        let d = hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
                        if mejor == nil || d < mejor!.0 { mejor = (d, a, b) }
                    }
                }
                guard let (_, a, b) = mejor else { return -28 }
                let fa = f(a), fb = f(b)
                var g = atan2(fb.y - fa.y, fb.x - fa.x) * 180 / .pi
                if g > 90 { g -= 180 } else if g < -90 { g += 180 }
                return g
            }
            let oscuro = esquema == .dark
            let tinta = oscuro ? Color(red: 0.84, green: 0.86, blue: 0.92) : Color(red: 0.16, green: 0.18, blue: 0.24)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    let todos = plano?.recintos ?? rs
                    // pisos: la pieza marcada, las vecinas tenues
                    for r in todos {
                        var piso = Path(); piso.addLines(r.puntos.map(f)); piso.closeSubpath()
                        let mio = propios.contains(r.k)
                        if r.hueco == true { ctx.fill(piso, with: .color(r.k == "ascensor" ? Color(white: oscuro ? 0.04 : 0.74) : Color.black.opacity(mio ? 0.5 : 0.25))); continue }   // 1.64.1: ascensor gris en claro, negro en oscuro
                        ctx.fill(piso, with: .color(mio ? (oscuro ? Color(red: 0.2, green: 0.24, blue: 0.33).opacity(0.9) : Color(red: 0.86, green: 0.89, blue: 0.95)) : tinta.opacity(0.05)))
                        ctx.stroke(piso, with: .color(tinta.opacity(mio ? 0.35 : 0.12)), lineWidth: 0.8)
                    }
                    // 1.47.0 (simple): el clima de la pieza tiñe su piso (frío azul, calor rojo, purificación verde agua)
                    if let c = casa.efectosPlano(pieza.id).colorPiso {
                        for r in rs where r.hueco != true {
                            var piso = Path(); piso.addLines(r.puntos.map(f)); piso.closeSubpath()
                            ctx.fill(piso, with: .color(c.opacity(oscuro ? 0.32 : 0.22)))
                        }
                    }
                    // brillo de las luces encendidas
                    // 1.36.0 (opción B): la luz en el piso crece con el brillo; una lámpara alumbra menos que un foco de techo
                    let lucesOn = eqs.filter { $0.clase == .luz && act($0) }
                    if ["C", "AC"].contains(estilo), !lucesOn.isEmpty {
                        // C: la pieza entera se tiñe según cuánta luz hay (suma de brillos, con tope), sin un halo por luz
                        let suma = lucesOn.reduce(0.0) { $0 + (casa.e($1.id)?.num("brightness").map { $0 / 255 } ?? 1) * (TipoLuz($1.icono) == .lampara ? 0.5 : 1) }
                        let op = estilo == "AC" ? min(0.16, 0.05 + 0.03 * suma) : min(0.34, 0.12 + 0.07 * suma)
                        for r in rs where r.hueco != true {
                            var piso = Path(); piso.addLines(r.puntos.map(f)); piso.closeSubpath()
                            ctx.fill(piso, with: .color(Color.hogar("amber").opacity(op)))
                        }
                    }
                    // A y B: un halo por luz pero más chico y con tope (antes se sumaban hasta saturar la pieza)
                    for q in lucesOn where estilo != "C" {
                        guard let p = posV[q.id] else { continue }
                        let c = f(p)
                        let br = casa.e(q.id)?.num("brightness").map { 0.55 + 0.6 * $0 / 255 } ?? 1
                        let esc = br * (TipoLuz(q.icono) == .lampara ? 0.6 : 1) * (estilo == "0" ? 1 : 0.75)
                        ctx.drawLayer { l in
                            l.addFilter(.blur(radius: 22 * esc))
                            l.fill(Path(ellipseIn: CGRect(x: c.x - 70 * esc, y: c.y - 34 * esc, width: 140 * esc, height: 68 * esc)),
                                   with: .color(Color.hogar("amber").opacity(estilo == "0" ? 0.5 : min(0.5, 0.9 / Double(max(1, lucesOn.count)) + 0.15))))
                        }
                    }
                    // 1.37.0 (dueño: «pensé que las luces iban a quedar en un techo tipo modelo 3D»): focos y tiras cuelgan del techo
                    // (a la altura de los muros); encendidos, un cono de luz baja hasta el piso; apagados, una línea tenue marca
                    // dónde caen. Las lámparas de pie o de mesa siguen en el piso
                    for q in eqs where enTecho && q.clase == .luz && TipoLuz(q.icono) != .lampara {
                        guard let p = posV[q.id] else { continue }
                        let c = f(p), arriba = CGPoint(x: c.x, y: c.y - 11 - hMuro)
                        if act(q) {
                            let br = casa.e(q.id)?.num("brightness").map { 0.55 + 0.6 * $0 / 255 } ?? 1
                            var cono = Path()
                            cono.addLines([CGPoint(x: arriba.x - 5, y: arriba.y), CGPoint(x: arriba.x + 5, y: arriba.y),
                                           CGPoint(x: c.x + 30 * br, y: c.y), CGPoint(x: c.x - 30 * br, y: c.y)])
                            cono.closeSubpath()
                            ctx.fill(cono, with: .linearGradient(Gradient(colors: [Color.hogar("amber").opacity(estilo == "B" ? 0.26 : 0.42), Color.hogar("amber").opacity(0.02)]),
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
                    // 1.49.2: guías de alineación (con otra luz o con el centro del pasillo) mientras se arrastra
                    if editando, guiaX != nil || guiaY != nil {
                        let ps = rs.flatMap(\.puntos)
                        let gx0 = ps.map(\.x).min() ?? 0, gx1 = ps.map(\.x).max() ?? 0
                        let gy0 = ps.map(\.y).min() ?? 0, gy1 = ps.map(\.y).max() ?? 0
                        var g = Path()
                        if let x = guiaX { g.move(to: f(CGPoint(x: x, y: gy0))); g.addLine(to: f(CGPoint(x: x, y: gy1))) }
                        if let y = guiaY { g.move(to: f(CGPoint(x: gx0, y: y))); g.addLine(to: f(CGPoint(x: gx1, y: y))) }
                        ctx.stroke(g, with: .color(Color.hogar("amber")), style: StrokeStyle(lineWidth: 1.2, dash: [5, 3]))
                    }
                    // muros con caras, de atrás hacia adelante; los tramos abiertos (corredera) no llevan muro
                    struct Cara { let a, b: CGPoint; let h: CGFloat; let mio: Bool; let t: Bool; let d: CGFloat; var v: Manifiesto.Plano.Ventana? = nil; var cor: Bool? = nil }
                    var caras: [Cara] = []
                    // 1.36.0: las ventanas, como vidrio en su muro (no como pines)
                    for v in vent {
                        let mio = rs.contains { PlanoIso.enBorde(v, $0) }
                        caras.append(Cara(a: v.pa, b: v.pb, h: (mio ? 1 : 0.7) * hPared, mio: mio, t: false,
                                          d: (fondo(v.pa) + fondo(v.pb)) / 2 + 0.6, v: v))
                    }
                    for r in todos where r.hueco != true {
                        let ps = r.puntos, mio = propios.contains(r.k)
                        for i in ps.indices {
                            let a = ps[i], b = ps[(i + 1) % ps.count]
                            // 1.43.0: la puerta con sensor (corredera Living–Comedor) se dibuja como corredera, abierta o cerrada.
                            // 1.52.1: en su propio tramo y todo tramo de `puertas` corta el muro donde cae (no solo si calza con un borde)
                            for t in conSensor where PlanoIso.sobre(t, a, b) {
                                if !caras.contains(where: { $0.cor != nil && PlanoIso.mismoTramo(($0.a, $0.b), t.0, t.1) }) {
                                    let ab = abiertas.contains(where: { PlanoIso.mismoTramo($0, t.0, t.1) })
                                    caras.append(Cara(a: t.0, b: t.1, h: hPared, mio: true, t: false, d: (fondo(t.0) + fondo(t.1)) / 2, cor: ab))
                                }
                            }
                            let tramos = (plano?.puertas ?? []).map { (CGPoint(x: $0.a[0], y: $0.a[1]), CGPoint(x: $0.b[0], y: $0.b[1])) }
                            for (u, w) in PlanoIso.cortarVanos(a, b, PlanoIso.vanosPiso(vent) + tramos) {
                                caras.append(Cara(a: u, b: w, h: (r.terraza == true ? 0.3 / max(0.42, hPared / hMuro) : mio ? 1 : 0.7) * hPared, mio: mio, t: r.terraza == true, d: (fondo(u) + fondo(w)) / 2))
                            }
                        }
                    }
                    for c in caras.sorted(by: { $0.d < $1.d }) {
                        if let ab = c.cor { PlanoIso.correderaPiso(&ctx, f(c.a), f(c.b), h: c.h, abierta: ab, oscuro: oscuro, madera: true); continue }   // 1.46.1: de madera, como en la casa
                        if let v = c.v {
                            var l = ctx
                            if !c.mio { l.opacity = 0.45 }
                            PlanoIso.vidrio(&l, f(c.a), f(c.b), h: c.h, tipo: v.tipo, abierta: v.e.map { casa.e($0)?.estado == "on" } ?? false, oscuro: oscuro, sinSensor: v.e == nil, z1: v.z1, z2: v.z2, interior: v.exterior != true)
                            continue
                        }
                        let a = f(c.a), b = f(c.b), a2 = CGPoint(x: a.x, y: a.y - c.h), b2 = CGPoint(x: b.x, y: b.y - c.h)
                        var cara = Path(); cara.addLines([a, b, b2, a2]); cara.closeSubpath()
                        ctx.fill(cara, with: .color(tinta.opacity(oscuro ? (c.mio ? 0.13 : 0.05) : (c.mio ? 0.1 : 0.04))))
                        var borde = Path(); borde.move(to: a2); borde.addLine(to: b2)
                        ctx.stroke(borde, with: .color(tinta.opacity(oscuro ? (c.mio ? 0.8 : 0.22) : (c.mio ? 0.6 : 0.18))), lineWidth: c.mio ? 1.3 : 0.8)
                    }
                    // B: la losa insinuada sobre la pieza (solo su borde, a la altura de los muros) para que los focos cuelguen de algo
                    if estilo == "B" {
                        for r in rs where r.hueco != true && r.terraza != true {
                            var losa = Path(); losa.addLines(r.puntos.map { let q = f($0); return CGPoint(x: q.x, y: q.y - hMuro) }); losa.closeSubpath()
                            ctx.fill(losa, with: .color(tinta.opacity(oscuro ? 0.035 : 0.03)))
                            ctx.stroke(losa, with: .color(tinta.opacity(oscuro ? 0.3 : 0.25)), style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
                        }
                    }
                    // nombres de las vecinas
                    for r in todos where !propios.contains(r.k) {
                        guard let t = r.lab else { continue }
                        ctx.draw(Text(t.uppercased()).font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(tinta.opacity(0.32)), at: f(r.centro))
                    }
                }
                // pines (los de atrás primero); las ventanas del plano no llevan pin: se dibujan en su muro
                // 1.46.1 (dueño: «¿por qué la corredera del comedor es una caja si es un sensor de puerta?»): las puertas del plano
                // con sensor (corredera Living–Comedor) ya se dibujan en su muro, abiertas o cerradas: sin pin ni caja
                let enMuro = Set(vent.compactMap(\.e)).union((casa.manifiesto?.plano?.puertas ?? []).compactMap(\.e))
                ForEach(eqs.filter { !enMuro.contains($0.id) && $0.clase == .luz }.sorted { a, b in
                    // las luces del piso van primero (son planas): todo lo que tiene volumen queda parado sobre ellas
                    if enPisoLuz(a) != enPisoLuz(b) { return enPisoLuz(a) }
                    return (posV[a.id].map(fondo) ?? 0) < (posV[b.id].map(fondo) ?? 0)
                }) { q in
                    if let p = posV[q.id] {
                        let base = f(p)
                        // focos y tiras van en el techo (1.37.0): suben la altura del muro
                        let elev: CGFloat = enTecho && q.clase == .luz && TipoLuz(q.icono) != .lampara ? hMuro : 0
                        // desde el piso al centro del cuadro: luces como un pin; modelos según su cuadro (crece con el muro)
                        let offY: CGFloat = 26 + elev
                        // 1.36.0: cada luz según su tipo (foco de techo, lámpara, tira LED) parada en su lugar.
                        // 1.47.0 (dueño: «keep it simple, eliminemos los dispositivos, dejemos las luces»): solo luces
                        LuzPlano(q: q, on: act(q), editando: editando, enPiso: !enTecho, angulo: anguloMuro(p))
                        .overlay(alignment: .topTrailing) {
                            if editando && fijo(q.id) {
                                Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.black)
                                    .frame(width: 16, height: 16).background(Color.hogar("amber"), in: Circle())
                            }
                        }
                        .background {
                            if editando && sel == q.id {
                                Ellipse().fill(Color.hogar("blue").opacity(0.18)).overlay(Ellipse().strokeBorder(Color.hogar("blue"), lineWidth: 1.5))
                                    .frame(width: 56, height: 28).offset(y: offY - 4)
                            }
                        }
                        .position(x: base.x, y: base.y - offY)
                            // 1.49.2 (dueño: «5 de cada 10 veces dejo de poder arrastrar»): en Ubicar el toque y el «mantener
                            // apretado» de la luz quedaban instalados (solo ignoraban la acción): si el dedo tardaba 0,4 s en
                            // moverse, ganaba el mantener y cancelaba el arrastre. Ahora en Ubicar solo existe el arrastre, con
                            // prioridad sobre el desplazamiento del fondo
                            .gesture(TapGesture().onEnded { tocar(q) }, including: editando ? .subviews : .all)
                            .gesture(LongPressGesture(minimumDuration: 0.4).onEnded { _ in nav.entidad = q.id }, including: editando ? .subviews : .all)
                            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("lamina")).onChanged { v in
                                guard !fijo(q.id), hypot(v.translation.width, v.translation.height) >= 4 else { return }
                                let crudo = inv(CGPoint(x: v.location.x, y: v.location.y + offY))
                                let otras = eqs.filter { $0.id != q.id && $0.clase == .luz }.compactMap { posV[$0.id] }
                                var (c, gx, gy) = RepartoPlano.ajustar(crudo, otras: otras, recintos: rs, paso: paso, grilla: grilla)
                                // 1.46.3: no sale de su pieza. 1.49.2: en vez de quedarse pegada al tocar un muro, resbala por él
                                if let plano, !RepartoPlano.dentro(c, recinto: q.recinto, plano: plano) {
                                    let prev = mov[q.id] ?? posV[q.id] ?? c
                                    if RepartoPlano.dentro(CGPoint(x: c.x, y: prev.y), recinto: q.recinto, plano: plano) {
                                        c = CGPoint(x: c.x, y: prev.y); gy = nil
                                    } else if RepartoPlano.dentro(CGPoint(x: prev.x, y: c.y), recinto: q.recinto, plano: plano) {
                                        c = CGPoint(x: prev.x, y: c.y); gx = nil
                                    } else { return }
                                }
                                mov[q.id] = c
                                sel = q.id
                                guiaX = gx; guiaY = gy
                            }.onEnded { v in
                                guiaX = nil; guiaY = nil
                                // 1.46.0: un toque (sin arrastrar) selecciona el equipo; girar, tamaño y fijar van en la barra
                                guard hypot(v.translation.width, v.translation.height) < 4 else { return }
                                withAnimation(.snappy) { sel = sel == q.id ? nil : q.id }
                            }, including: editando ? .all : .subviews)
                    }
                }
                // 1.50.1 (dueño: «no puedo editar la posición en el plano»): en Ubicar, los access points de la pieza se arrastran
                // como las luces (se guardan en «hogar_plano» → ubic[<sensor del AP>]; la capa Wi-Fi los dibuja ahí)
                if editando, let plano {
                    ForEach((plano.aps ?? []).filter { a in a.k.map { k in propios.contains(k) } ?? false }) { a in
                        if let p0 = mov[a.e] ?? casa.posAP(a, plano) {
                            let base = f(p0)
                            HStack(spacing: 3) {
                                Image(systemName: "wifi").font(.system(size: 10, weight: .bold))
                                Text(a.n).font(.system(size: 10, weight: .semibold)).lineLimit(1).fixedSize()
                            }
                            .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4)
                            .background(Color.hogar("blue"), in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(sel == a.e ? 1 : 0), lineWidth: 1.5))
                            .position(x: base.x, y: base.y - 14)
                            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("lamina")).onChanged { v in
                                guard hypot(v.translation.width, v.translation.height) >= 4 else { return }
                                let c = inv(CGPoint(x: v.location.x, y: v.location.y + 14))
                                let k = a.k ?? ""
                                if !RepartoPlano.dentro(c, recinto: k, plano: plano) { return }
                                mov[a.e] = CGPoint(x: c.x.rounded(), y: c.y.rounded())
                                sel = a.e
                            })
                            .accessibilityLabel("Access point \(a.n)")
                        }
                    }
                }
                // 1.42.0: en Ubicar, un lápiz sobre cada ventana o puerta de la pieza para editarla
                if editando {
                    // 1.49.3: también la corredera Living–Comedor (tramo abierto del plano con `id`), como corredera de piso a techo
                    let pvs: [Manifiesto.Plano.Ventana] = (plano?.puertas ?? []).compactMap { p in
                        p.id.map { Manifiesto.Plano.Ventana(a: p.a, b: p.b, e: p.e, n: p.n ?? "Corredera", tipo: "corredera", id: $0, z: [0, 0.95]) }
                    }
                    ForEach((vent + pvs).filter { v in rs.contains { PlanoIso.enBorde(v, $0) } }) { v in
                        let m = f(CGPoint(x: (v.pa.x + v.pb.x) / 2, y: (v.pa.y + v.pb.y) / 2))
                        Button { editarVentana = EdicionVentana(v: v) } label: {
                            Image(systemName: "pencil").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 24, height: 24).background(Color.hogar("blue"), in: Circle())
                                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        }
                        .buttonStyle(.tocable)
                        .position(x: m.x, y: m.y - hPared * (v.z1 + v.z2) / 2)
                        .accessibilityLabel("Editar \(v.n ?? "ventana")")
                    }
                }
            }
            .coordinateSpace(name: "lamina")
        }
        .aspectRatio(bw / bh, contentMode: .fit)
    }

    /// 1.46.0: lo que se puede hacer con la luz seleccionada en «Ubicar» (1.47.0: solo fijarla; girar y tamaño eran de los equipos)
    private func barraEquipo(_ q: EquipoPlano, rs: [Manifiesto.Plano.Recinto], pos: [String: CGPoint]) -> some View {
        let fj = fijo(q.id)
        func b(_ icono: String, _ etiqueta: String, activo: Bool = true, _ accion: @escaping () -> Void) -> some View {
            Button(action: accion) {
                Image(systemName: icono).font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 36)
            }
            .buttonStyle(.tocable).disabled(!activo).opacity(activo ? 1 : 0.35)
            .accessibilityLabel(etiqueta)
        }
        return HStack(spacing: 2) {
            Text(q.nombre).font(.footnote.weight(.semibold)).lineLimit(1).padding(.leading, 10).frame(maxWidth: 140, alignment: .leading)
            b(fj ? "lock.fill" : "lock.open", fj ? "Soltar" : "Fijar") { fijoMov[q.id] = !fj }
                .foregroundStyle(fj ? Color.hogar("amber") : .primary)
            b("xmark", "Listo con este equipo") { sel = nil }
        }
        .padding(4)
        .background(.regularMaterial, in: Capsule())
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
        let c: Color = q.clase == .apertura ? ItemRonda.coral : q.clase == .ac ? .hogar("blue") : Climatizacion.calefactores.contains(q.id) ? Climatizacion.calor : .hogar("amber")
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
    /// 1.44.0 (A y C): la luz de techo marcada en el piso, como la huella de su foco (un anillo chato), sin colgar del aire
    var enPiso = false
    /// 1.44.2: ángulo en pantalla del muro más cercano (las tiras van a lo largo de él)
    var angulo: Double = -28
    var body: some View {
        let amb = Color.hogar("amber")
        let apag = esquema == .dark ? Color(red: 0.2, green: 0.21, blue: 0.26) : Color.white
        let borde = on ? Color(red: 0.69, green: 0.47, blue: 0) : Color.primary.opacity(0.35)
        ZStack(alignment: .bottom) {
            Color.clear
            switch TipoLuz(q.icono) {
            case .techo where enPiso:
                ZStack {
                    Ellipse().strokeBorder((on ? amb : Color.primary).opacity(on ? 0.9 : 0.3), lineWidth: 1.2).frame(width: 20, height: 10)
                    Ellipse().fill(on ? amb : apag).frame(width: 7, height: 3.5)
                }
                .shadow(color: on ? amb.opacity(0.8) : .clear, radius: 4)
                .padding(.bottom, 2)
            case .tira where enPiso:
                Capsule().fill(on ? amb : apag).overlay(Capsule().strokeBorder(borde, lineWidth: 1))
                    .frame(width: 30, height: 3.5)
                    .rotationEffect(.degrees(angulo))
                    .shadow(color: on ? amb.opacity(0.8) : .clear, radius: 4)
                    .padding(.bottom, 6)
            case .techo:
                Ellipse().fill(on ? amb : apag).overlay(Ellipse().strokeBorder(borde, lineWidth: 1.2))
                    .frame(width: 18, height: 9)
                    .shadow(color: on ? amb.opacity(0.9) : .clear, radius: 6)
                    .padding(.bottom, 2)
            case .lampara:   // 1.45.0: vidrio (pie fino y globo)
                // vidrio: pie fino y un globo; encendida, el globo se llena de luz
                let vid = esquema == .dark ? Color(red: 0.84, green: 0.86, blue: 0.92) : Color(red: 0.16, green: 0.18, blue: 0.24)
                VStack(spacing: 0) {
                    Circle().fill(on ? amb.opacity(0.9) : vid.opacity(0.08))
                        .overlay(Circle().strokeBorder(on ? amb : vid.opacity(0.5), lineWidth: 0.9))
                        .frame(width: 11, height: 11)
                        .shadow(color: on ? amb.opacity(0.9) : .clear, radius: 7)
                    Rectangle().fill(vid.opacity(0.45)).frame(width: 1, height: 17)
                    Ellipse().strokeBorder(vid.opacity(0.45), lineWidth: 0.8).frame(width: 9, height: 4)
                }
            case .tira:
                Capsule().fill(on ? amb : apag).overlay(Capsule().strokeBorder(borde, lineWidth: 1))
                    .frame(width: 34, height: 5)
                    .rotationEffect(.degrees(angulo))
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
        let c: Color = q.clase == .apertura ? ItemRonda.coral : q.clase == .ac ? .hogar("blue") : Climatizacion.calefactores.contains(q.id) ? Climatizacion.calor : .hogar("amber")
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
        let c: Color = q.clase == .apertura ? ItemRonda.coral : q.clase == .ac ? .hogar("blue") : Climatizacion.calefactores.contains(q.id) ? Climatizacion.calor : .hogar("amber")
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

/// Vista que interpola un ángulo (1.44.2): el contenido se redibuja en cada cuadro de la animación del giro
struct Girable<C: View>: View, Animatable {
    var angulo: Double
    @ViewBuilder let contenido: (Double) -> C
    var animatableData: Double {
        get { angulo }
        set { angulo = newValue }
    }
    var body: some View { contenido(angulo) }
}
