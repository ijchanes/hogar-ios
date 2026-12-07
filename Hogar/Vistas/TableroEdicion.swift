import SwiftUI

/// 1.56.0 (2026-12-07, dueño: «la vista de editar parece un listado de texto más que un editor bien hecho; tablero 8/10,
/// jerarquía 6/10, editor 1/10»; elegido «sobre el dibujo»): la edición se hace en la misma pantalla de Tableros.
/// - Módulos: mantener y mover a otra posición o riel (soltar sobre un módulo = queda antes; sobre «+» = al final). Un automático
///   que queda a la derecha de un diferencial pasa a colgar de él, como en el tablero real.
/// - Equipos: fichas en la tarjeta del circuito; mantener y soltar sobre otro automático (o fila de la jerarquía).
/// - Jerarquía: mantener una fila y soltarla sobre otra = colgarla de esa.
/// Gesto propio (LongPress → Drag) y marcos por preferencia: nada de `.draggable` (en una `List` con menú contextual cerraba la
/// app en iOS 27, 1.55.3).
@MainActor @Observable
final class EdicionTablero {
    var borrador: ArbolT
    let original: ArbolT
    var seleccionado: String?
    var arrastre: Arrastre?
    var objetivo: String?
    var marcos: [String: CGRect] = [:]
    var sincronizar = true

    struct Arrastre: Equatable { let id: String; let tipo: Tipo; var punto: CGPoint }
    enum Tipo { case modulo, equipo, fila }

    init(_ a: ArbolT) { borrador = a; original = a }
    var cambiado: Bool { borrador != original }

    // MARK: arrastre

    func mover(_ id: String, _ tipo: Tipo, a punto: CGPoint) {
        if arrastre == nil { arrastre = Arrastre(id: id, tipo: tipo, punto: punto); seleccionado = tipo == .equipo ? seleccionado : id }
        arrastre?.punto = punto
        objetivo = blanco(en: punto, tipo: tipo, id: id)
    }

    /// qué hay bajo el dedo, según lo que se arrastra
    func blanco(en p: CGPoint, tipo: Tipo, id: String) -> String? {
        let candidatos = marcos.filter { $0.value.insetBy(dx: -2, dy: -6).contains(p) }.map(\.key)
        switch tipo {
        case .modulo: return candidatos.first { ($0.hasPrefix("m:") || $0.hasPrefix("fin:")) && $0 != "m:" + id }
        case .equipo, .fila:
            return candidatos.first {
                guard let d = Self.idDe($0), $0.hasPrefix("m:") || $0.hasPrefix("f:") else { return false }
                return borrador.puedeColgar(id, de: d)
            }
        }
    }

    static func idDe(_ marco: String) -> String? {
        if marco.hasPrefix("m:") || marco.hasPrefix("f:") { return String(marco.dropFirst(2)) }
        return nil
    }

    func soltar() {
        defer { arrastre = nil; objetivo = nil }
        guard let ar = arrastre, let ob = objetivo else { return }
        withAnimation(.snappy) {
            switch ar.tipo {
            case .modulo:
                if ob.hasPrefix("fin:") {   // fin:<tablero>:<riel>
                    let p = ob.split(separator: ":")
                    guard p.count == 3, let r = Int(p[2]) else { return }
                    ubicarModulo(ar.id, tablero: String(p[1]), riel: r, pos: nil)
                } else if let d = Self.idDe(ob), let ub = borrador.ubicacion(d) {
                    var pos = ub.pos
                    if let yo = borrador.ubicacion(ar.id), yo.tablero == ub.tablero, yo.riel == ub.riel, yo.pos < pos { pos -= 1 }
                    ubicarModulo(ar.id, tablero: ub.tablero, riel: ub.riel, pos: pos)
                }
            case .equipo, .fila:
                if let d = Self.idDe(ob) { borrador.mover(ar.id, aPadre: d) }
            }
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// pone el módulo en su lugar y, si es un automático, lo cuelga del diferencial que queda a su izquierda en el riel
    func ubicarModulo(_ id: String, tablero: String, riel: Int, pos: Int?) {
        borrador.ubicar(id, tablero: tablero, riel: riel, pos: pos)
        guard let n = borrador.nodo(id), ["mcb", "resp"].contains(n.t) else {
            // otro tipo que cambió de tablero: cuelga del general de ese tablero
            if let n = borrador.nodo(id), borrador.tableroDe(id)?.id != tablero { borrador.mover(n.id, aPadre: general(tablero)) }
            return
        }
        let ms = borrador.nodo(tablero)?.rieles?[riel].m ?? []
        let i = ms.firstIndex(of: id) ?? 0
        let dif = ms[..<i].reversed().first { borrador.nodo($0)?.t == "dif" }
        let padre = dif ?? general(tablero)
        if n.p != padre { borrador.mover(id, aPadre: padre) }
    }

    /// el general de un tablero (el «gen» que alimenta sus diferenciales) o el tablero mismo
    func general(_ tablero: String) -> String {
        borrador.hijos(tablero).first { g in g.t == "gen" && borrador.hijos(g.id).contains { $0.t == "dif" || $0.t == "mcb" } }?.id ?? tablero
    }

    // MARK: altas

    func agregarModulo(_ t: String, tablero: String, riel: Int) {
        let n = NodoT(id: ArbolT.idNuevo(), p: general(tablero), t: t,
                      n: ArbolT.nombreTipo[t] ?? "Módulo", cal: t == "mcb" ? "C16" : t == "dif" ? "40 A 30 mA" : nil,
                      a: t == "dif" ? 2 : 1)
        borrador.agregar(n)
        ubicarModulo(n.id, tablero: tablero, riel: riel, pos: nil)
        seleccionado = n.id
    }

    func agregarEquipo(de circuito: String, sensor: String, nombre: String, kwh: String?) {
        let n = NodoT(id: ArbolT.idNuevo(), p: circuito, t: "equipo", n: nombre, w: [sensor], kwh: kwh.map { [$0] })
        borrador.agregar(n, despuesDe: borrador.descendientes(circuito).last?.id ?? circuito)
    }
}

/// Mantener y mover (gesto propio, no el drag del sistema)
struct Arrastrable: ViewModifier {
    let ed: EdicionTablero?
    let id: String
    let tipo: EdicionTablero.Tipo
    func body(content: Content) -> some View {
        if let ed {
            content.gesture(
                LongPressGesture(minimumDuration: 0.3)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("tableros")))
                    .onChanged { v in
                        if case .second(true, let d?) = v { ed.mover(id, tipo, a: d.location) }
                        else if case .second(true, nil) = v, ed.arrastre == nil {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                    }
                    .onEnded { _ in ed.soltar() }
            )
        } else {
            content
        }
    }
}

/// Marco de un blanco para soltar («m:<id>», «fin:<tablero>:<riel>», «f:<id>») en el espacio «tableros»
struct MarcoKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}

extension View {
    func arrastrable(_ ed: EdicionTablero?, _ id: String, _ tipo: EdicionTablero.Tipo) -> some View { modifier(Arrastrable(ed: ed, id: id, tipo: tipo)) }
    func marco(_ clave: String, activo: Bool) -> some View {
        background {
            if activo { GeometryReader { g in Color.clear.preference(key: MarcoKey.self, value: [clave: g.frame(in: .named("tableros"))]) } }
        }
    }
}

// MARK: riel en edición

/// Un riel en modo edición: el ancho entero de la tarjeta, módulos con su rótulo, y «+» al final
struct RielEdicion: View {
    let ed: EdicionTablero
    let tablero: NodoT
    let riel: Int
    let u: CGFloat
    private let alto: CGFloat = 64

    var body: some View {
        let a = ed.borrador
        let r = tablero.rieles?[riel]
        let ms = (r?.m ?? []).compactMap { a.nodo($0) }
        VStack(alignment: .leading, spacing: 2) {
            Text((r?.n ?? "").uppercased()).font(.system(size: 8.5, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary)
            HStack(spacing: 1) {
                ForEach(ms) { m in modulo(m, a).frame(width: max(8, u * CGFloat(m.ancho) - 1), height: alto) }
                let clave = "fin:\(tablero.id):\(riel)"
                Menu {
                    ForEach(["mcb", "dif", "shelly", "rele", "resp", "gen", "libre"], id: \.self) { t in
                        Button(ArbolT.nombreTipo[t] ?? t) { withAnimation(.snappy) { ed.agregarModulo(t, tablero: tablero.id, riel: riel) } }
                    }
                } label: {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(ed.objetivo == clave ? Color.accentColor : Color.secondary.opacity(0.45),
                                                                   style: StrokeStyle(lineWidth: ed.objetivo == clave ? 2 : 1, dash: [3, 3]))
                        .overlay(Image(systemName: "plus").font(.caption2.weight(.bold)).foregroundStyle(.secondary))
                        .frame(width: max(18, u), height: alto)
                }
                .marco(clave, activo: true)
            }
            .padding(3)
            .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }

    @ViewBuilder private func modulo(_ m: NodoT, _ a: ArbolT) -> some View {
        let c = TableroVista.colorTipo(m.t)
        let sel = ed.seleccionado == m.id, blanco = ed.objetivo == "m:" + m.id
        let arrastrando = ed.arrastre?.id == m.id
        let forma = RoundedRectangle(cornerRadius: 3, style: .continuous)
        VStack(spacing: 1) {
            Text(m.num ?? (m.t == "dif" ? "DIF" : m.t == "libre" ? "" : ArbolT.siglaTipo[m.t] ?? ""))
                .font(.system(size: 9, weight: .bold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.5)
            if let c = m.cal?.components(separatedBy: " ").first, m.t == "mcb" || m.t == "dif" {
                Text(c).font(.system(size: 7.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if !a.hijos(m.id).filter({ $0.t == "equipo" }).isEmpty {
                Circle().fill(Color.hogar("teal")).frame(width: 5, height: 5).padding(.bottom, 4)   // tiene equipos
            }
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(m.t == "libre" ? Color.clear : c.opacity(sel ? 0.55 : 0.28), in: forma)
        .overlay(forma.strokeBorder(blanco ? Color.accentColor : sel ? Color.primary : c.opacity(0.6),
                                    style: StrokeStyle(lineWidth: blanco || sel ? 2 : 0.8, dash: m.t == "libre" ? [2, 2] : [])))
        .overlay(alignment: .leading) { if blanco { Rectangle().fill(Color.accentColor).frame(width: 3).offset(x: -2) } }
        .opacity(arrastrando ? 0.35 : 1)
        .contentShape(forma)
        .onTapGesture { withAnimation(.snappy) { ed.seleccionado = sel ? nil : m.id } }
        .arrastrable(ed, m.id, .modulo)
        .marco("m:" + m.id, activo: true)
        .accessibilityLabel(m.n)
    }
}

/// Lo que se ve bajo el dedo mientras se arrastra
struct FantasmaArrastre: View {
    let ed: EdicionTablero
    var body: some View {
        if let ar = ed.arrastre, let n = ed.borrador.nodo(ar.id) {
            HStack(spacing: 6) {
                CapsulaTipo(n: n)
                Text(n.n).font(.caption.weight(.semibold)).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(TableroVista.colorTipo(n.t), lineWidth: 1.5))
            .shadow(radius: 6, y: 3)
            .fixedSize()
            .position(x: ar.punto.x, y: ar.punto.y - 44)
            .allowsHitTesting(false)
        }
    }
}

// MARK: tarjeta del seleccionado

/// Tarjeta chica abajo con lo que se edita de lo seleccionado: nombre, tipo, calibre, protegido por, equipos, medidor
struct TarjetaEdicion: View {
    @Environment(Casa.self) private var casa
    @Environment(\.altoMenu) private var altoMenu
    @Bindable var ed: EdicionTablero
    let id: String
    @State private var elegirEquipo = false
    @State private var elegirMedidor = false
    @State private var masCampos = false

    private var n: Binding<NodoT> {
        Binding(get: { ed.borrador.nodo(id) ?? NodoT(id: id, t: "equipo", n: "") }, set: { ed.borrador.set($0) })
    }

    var body: some View {
        let a = ed.borrador
        if let nodo = a.nodo(id) {
            // alto acotado: el resto de la pantalla queda para el dibujo (lo de abajo se desplaza dentro de la tarjeta)
            ScrollView { VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if nodo.esDin {
                        Menu {
                            ForEach(["mcb", "dif", "shelly", "rele", "resp", "gen", "pil", "red", "libre"], id: \.self) { t in
                                Button { var x = nodo; x.t = t; n.wrappedValue = x } label: {
                                    Label(ArbolT.nombreTipo[t] ?? t, systemImage: t == nodo.t ? "checkmark" : (ArbolT.iconoTipo[t] ?? "circle"))
                                }
                            }
                        } label: {
                            HStack(spacing: 3) { CapsulaTipo(n: nodo); Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
                        }
                    } else {
                        CapsulaTipo(n: nodo)
                    }
                    TextField("Nombre", text: n.n).font(.headline).textFieldStyle(.plain)
                    Button { withAnimation(.snappy) { ed.seleccionado = nil } } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Color.primary.opacity(0.55))
                    }
                    .buttonStyle(.tocable)
                }
                // calibre
                if nodo.t == "mcb" || nodo.t == "resp" {
                    fichas(["C6", "C10", "C16", "C20", "C25", "C32", "C40"], elegido: nodo.cal?.components(separatedBy: " ").first ?? "",
                           texto: { $0 }, color: { _ in .secondary }) { c in var x = nodo; x.cal = c; n.wrappedValue = x }
                } else if nodo.t == "dif" {
                    fichas(["25 A 30 mA", "40 A 30 mA", "40 A Tipo A", "63 A 30 mA"], elegido: nodo.cal ?? "", texto: { $0 },
                           color: { _ in .hogar("blue") }) { c in var x = nodo; x.cal = c; n.wrappedValue = x }
                }
                if nodo.esDin {
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Text("N.º").font(.caption).foregroundStyle(Color.primary.opacity(0.55))
                            TextField("—", text: Binding(get: { nodo.num ?? "" }, set: { var x = nodo; x.num = $0.isEmpty ? nil : $0; n.wrappedValue = x }))
                                .keyboardType(.numbersAndPunctuation).frame(width: 44).textFieldStyle(.roundedBorder)
                        }
                        Stepper("Ancho \(nodo.ancho)", value: Binding(get: { nodo.ancho }, set: { var x = nodo; x.a = $0; n.wrappedValue = x }), in: 1...12)
                            .font(.caption).fixedSize()
                    }
                }
                // protegido por (automáticos): el diferencial que corresponde sale solo al moverlo en el riel
                if nodo.t == "mcb" || nodo.t == "resp", let t = a.tableroDe(id) {
                    let difs = a.descendientes(t.id).filter { $0.t == "dif" || $0.t == "rele" }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Protegido por").font(.caption).foregroundStyle(Color.primary.opacity(0.55))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ficha("Sin diferencial", sel: !difs.contains { $0.id == nodo.p }, color: .secondary) {
                                    a.nodo(nodo.p).map { $0.t == "dif" || $0.t == "rele" } == true ? ed.borrador.mover(id, aPadre: ed.general(t.id)) : ()
                                }
                                ForEach(difs) { d in
                                    let ns = TableroVista.rangos(a.hijos(d.id).compactMap(\.num))
                                    ficha((d.t == "rele" ? "K " : "DIF ") + (ns.isEmpty ? (d.cal ?? d.n) : ns), sel: nodo.p == d.id,
                                          color: TableroVista.colorTipo(d.t)) { ed.borrador.mover(id, aPadre: d.id) }
                                }
                            }
                        }
                    }
                }
                // equipos que cuelgan
                if nodo.t != "equipo" && nodo.t != "grupo" && nodo.t != "libre" {
                    let eqs = a.hijos(id).filter { $0.t == "equipo" }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(eqs.isEmpty ? "Equipos" : "Equipos · mantén y suelta sobre otro automático").font(.caption).foregroundStyle(Color.primary.opacity(0.55))
                        Flujo(espacio: 6) {
                            ForEach(eqs) { e in
                                HStack(spacing: 4) {
                                    Image(systemName: "powerplug").font(.caption2)
                                    Text(e.n).font(.caption.weight(.medium)).lineLimit(1)
                                    if let w = ValoresT(arbol: a, lectura: { casa.e($0)?.numero }, caidaE: { _ in false }).valor(e) {
                                        Text(Fmt.watts(w)).font(.caption2.monospacedDigit()).foregroundStyle(Color.primary.opacity(0.55))
                                    }
                                }
                                .padding(.horizontal, 9).padding(.vertical, 6)
                                .background(Color.hogar("teal").opacity(0.18), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.hogar("teal").opacity(0.5), lineWidth: 0.8))
                                .opacity(ed.arrastre?.id == e.id ? 0.35 : 1)
                                .contentShape(Capsule())
                                .onTapGesture { withAnimation(.snappy) { ed.seleccionado = e.id } }
                                .arrastrable(ed, e.id, .equipo)
                                .accessibilityElement(children: .ignore).accessibilityLabel(e.n)
                            }
                            Button { elegirEquipo = true } label: {
                                Label("Equipo", systemImage: "plus").font(.caption.weight(.semibold))
                                    .padding(.horizontal, 9).padding(.vertical, 6)
                                    .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                            }
                            .buttonStyle(.tocable)
                        }
                    }
                }
                // medidor propio
                HStack(spacing: 6) {
                    Image(systemName: "gauge.with.needle").font(.caption).foregroundStyle(Color.hogar("green"))
                    if nodo.ws.isEmpty {
                        Text("Sin medidor propio").font(.caption).foregroundStyle(Color.primary.opacity(0.55))
                    } else {
                        Text(nodo.ws.map { casa.e($0)?.attrs["friendly_name"] as? String ?? $0 }.joined(separator: " + "))
                            .font(.caption).lineLimit(1)
                        Button { var x = nodo; x.w = nil; x.kwh = nil; n.wrappedValue = x } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.tocable).foregroundStyle(Color.primary.opacity(0.55))
                    }
                    Spacer()
                    Button(nodo.ws.isEmpty ? "Asignar" : "Cambiar") { elegirMedidor = true }.font(.caption.weight(.semibold))
                }
                HStack {
                    Button(role: .destructive) { withAnimation(.snappy) { ed.borrador.borrar(id); ed.seleccionado = nil } } label: {
                        Label("Borrar", systemImage: "trash").font(.caption.weight(.semibold))
                    }
                    Spacer()
                    Button { masCampos = true } label: { Label("Más campos", systemImage: "slider.horizontal.3").font(.caption.weight(.semibold)) }
                }
            }
            .padding(14) }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 300)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(TableroVista.colorTipo(nodo.t).opacity(0.5), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            .padding(.horizontal, 12).padding(.bottom, max(100, altoMenu + 20))   // sobre el menú inferior de la app
            .sheet(isPresented: $elegirEquipo) {
                EntidadElegir(titulo: "Equipo: su sensor de potencia (W)", clase: .potencia) { e in
                    let nombre = (casa.e(e)?.attrs["friendly_name"] as? String ?? e)
                        .replacingOccurrences(of: " Power", with: "").replacingOccurrences(of: " potencia", with: "")
                    withAnimation(.snappy) { ed.agregarEquipo(de: id, sensor: e, nombre: nombre, kwh: NodoEditor.sugerirKwh(e, casa: casa)) }
                }
            }
            .sheet(isPresented: $elegirMedidor) {
                EntidadElegir(titulo: "Medidor de «\(nodo.n)» (W)", clase: .potencia) { e in
                    var x = nodo; x.w = [e]
                    if let k = NodoEditor.sugerirKwh(e, casa: casa) { x.kwh = [k] }
                    n.wrappedValue = x
                }
            }
            .sheet(isPresented: $masCampos) {
                NavigationStack {
                    NodoEditor(id: id, a: $ed.borrador, ruta: .constant([]))
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { masCampos = false } } }
                }
                .hojaOpaca()
            }
        }
    }

    private func fichas(_ xs: [String], elegido: String, texto: @escaping (String) -> String, color: @escaping (String) -> Color,
                        al: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(xs, id: \.self) { x in ficha(texto(x), sel: x == elegido, color: color(x)) { al(x) } }
            }
        }
    }

    private func ficha(_ t: String, sel: Bool, color: Color, al: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { al() } } label: {
            Text(t).font(.caption.weight(sel ? .bold : .medium)).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .foregroundStyle(sel ? Color.primary : Color.primary.opacity(0.75))
                .background(color.opacity(sel ? 0.4 : 0.16), in: Capsule())
                .overlay(Capsule().strokeBorder(sel ? color : .clear, lineWidth: 1.2))
        }
        .buttonStyle(.tocable)
    }
}
