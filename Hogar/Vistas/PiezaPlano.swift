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
        case .equipo: return s == "on" || (Double(s).map { $0 > 15 } ?? false)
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
            for q in xs where q.clase != .luz && q.clase != .apertura { pos[q.id] = tomar(&orilla) ?? tomar(&centro) ?? c }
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
    @State private var guardando = false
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
            let pos = RepartoPlano.posiciones(eqs, plano: pl, sep: ancho * 40 / 350, propias: casa.ubicPlano).merging(mov) { $1 }
            let paso = ancho * 40 / 350 / 2   // la grilla: media separación entre equipos
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    cabecera(eqs)
                    lamina(rs, eqs, pos, paso: paso)
                    lista(eqs)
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
            .task { await casa.cargarUbicPlano(); await casa.cargarRegistro() }
            .toolbar {
                if casa.esAdmin {
                    ToolbarItem(placement: .topBarTrailing) {
                        if editando {
                            Menu {
                                Button("Volver al reparto automático", systemImage: "arrow.uturn.backward") {
                                    Task { _ = await casa.guardarUbicPlano(Dictionary(uniqueKeysWithValues: eqs.map { ($0.id, nil) })); mov = [:]; editando = false }
                                }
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

    private func guardar() {
        guard !mov.isEmpty else { withAnimation { editando = false }; return }
        guardando = true
        let cambios: [String: [Double]?] = mov.mapValues { [Double($0.x.rounded()), Double($0.y.rounded())] }
        Task {
            let ok = await casa.guardarUbicPlano(cambios)
            guardando = false
            if ok { mov = [:]; withAnimation { editando = false } }
            else { Presentador.aviso("No se pudo guardar", "Ubicar los equipos necesita una cuenta de administrador de Home Assistant.") }
        }
    }

    private func lamina(_ rs: [Manifiesto.Plano.Recinto], _ eqs: [EquipoPlano], _ pos: [String: CGPoint], paso: CGFloat) -> some View {
        let todos = rs.flatMap(\.puntos)
        let x0 = (todos.map(\.x).min() ?? 0) - 14, x1 = (todos.map(\.x).max() ?? 1) + 14
        let y0 = (todos.map(\.y).min() ?? 0) - 14, y1 = (todos.map(\.y).max() ?? 1) + 14
        let bw = x1 - x0, bh = y1 - y0
        return GeometryReader { g in
            let k = min(g.size.width / bw, g.size.height / bh)
            let ox = (g.size.width - bw * k) / 2, oy = (g.size.height - bh * k) / 2
            let f: (CGPoint) -> CGPoint = { CGPoint(x: ($0.x - x0) * k + ox, y: ($0.y - y0) * k + oy) }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    // grilla de plano técnico
                    var gr = Path()
                    stride(from: 0, through: size.width, by: 16).forEach { gr.move(to: CGPoint(x: $0, y: 0)); gr.addLine(to: CGPoint(x: $0, y: size.height)) }
                    stride(from: 0, through: size.height, by: 16).forEach { gr.move(to: CGPoint(x: 0, y: $0)); gr.addLine(to: CGPoint(x: size.width, y: $0)) }
                    ctx.stroke(gr, with: .color(Color.primary.opacity(0.04)), lineWidth: 0.5)
                    for r in rs {
                        var p = Path(); p.addLines(r.puntos.map(f)); p.closeSubpath()
                        ctx.fill(p, with: .color(Color.hogar("green").opacity(r.lab != nil ? 0.07 : 0.035)))
                        ctx.stroke(p, with: .color(Color.primary.opacity(0.6)), lineWidth: r.terraza == true ? 1 : 2.2)
                        if r.lab == nil, let s = r.sub {
                            ctx.draw(Text(s.uppercased()).font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.primary.opacity(0.35)), at: f(r.centro))
                        }
                    }
                    // puntos de la grilla de Ubicar
                    if editando && grilla {
                        var pt = Path()
                        var gx = (x0 / paso).rounded(.up) * paso
                        while gx <= x1 {
                            var gy = (y0 / paso).rounded(.up) * paso
                            while gy <= y1 { let c = f(CGPoint(x: gx, y: gy)); pt.addEllipse(in: CGRect(x: c.x - 1, y: c.y - 1, width: 2, height: 2)); gy += paso }
                            gx += paso
                        }
                        ctx.fill(pt, with: .color(Color.hogar("blue").opacity(0.35)))
                    }
                    // brillo de las luces encendidas
                    for q in eqs where q.clase == .luz && casa.activo(q) {
                        guard let p = pos[q.id] else { continue }
                        let c = f(p)
                        ctx.drawLayer { l in
                            l.addFilter(.blur(radius: 16))
                            l.fill(Path(ellipseIn: CGRect(x: c.x - 30, y: c.y - 30, width: 60, height: 60)), with: .color(Color.hogar("amber").opacity(0.45)))
                        }
                    }
                }
                ForEach(eqs) { q in
                    if let p = pos[q.id] {
                        if editando {
                            VStack(spacing: 2) {
                                BotonEquipo(q: q, on: casa.activo(q), editando: true) {} mantener: {}
                                Text(q.nombre).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1).fixedSize().padding(.horizontal, 4).background(Color.black.opacity(0.55), in: Capsule())
                            }
                            .offset(y: 7)
                            .position(f(p))
                                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("lamina")).onChanged { v in
                                    var x = min(max((v.location.x - ox) / k + x0, x0 + 8), x1 - 8)
                                    var y = min(max((v.location.y - oy) / k + y0, y0 + 8), y1 - 8)
                                    if grilla { x = (x / paso).rounded() * paso; y = (y / paso).rounded() * paso }
                                    mov[q.id] = CGPoint(x: x, y: y)
                                })
                        } else {
                            BotonEquipo(q: q, on: casa.activo(q)) { tocar(q) } mantener: { nav.entidad = q.id }
                                .position(f(p))
                        }
                    }
                }
            }
            .coordinateSpace(name: "lamina")
        }
        .aspectRatio(bw / bh, contentMode: .fit)
        .frame(maxHeight: 520)
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func lista(_ eqs: [EquipoPlano]) -> some View {
        let orden: [EquipoPlano.Clase] = [.apertura, .ac, .termostato, .tv, .parlante, .purificador, .luz, .extractor, .interruptor, .equipo]
        let xs = eqs.sorted { (orden.firstIndex(of: $0.clase) ?? 0) < (orden.firstIndex(of: $1.clase) ?? 0) }
        return Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(xs) { q in
                    let on = casa.activo(q)
                    let c: Color = q.clase == .apertura ? (on ? ItemRonda.coral : .secondary) : on ? .hogar("amber") : .secondary
                    Button { nav.entidad = q.id } label: {
                        HStack(spacing: 10) {
                            Icono(nombre: q.icono, tam: 18).foregroundStyle(c)
                                .frame(width: 34, height: 34).background(c.opacity(0.14), in: Circle())
                            Text(q.nombre).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(casa.estadoCorto(q)).font(.caption.weight(.semibold)).foregroundStyle(on ? c : .secondary).monospacedDigit()
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.tocable)
                }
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
