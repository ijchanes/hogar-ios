import SwiftUI

// MARK: acceso cómodo a los nodos (diccionarios de vistas.json)

typealias Nodo = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func s(_ k: String) -> String? { self[k] as? String }
    func d(_ k: String) -> Double? {
        if let x = self[k] as? Double { return x }
        if let x = self[k] as? Int { return Double(x) }
        if let x = self[k] as? NSNumber { return x.doubleValue }
        if let x = self[k] as? String { return Double(x) }
        return nil
    }
    func b(_ k: String) -> Bool { (self[k] as? Bool) ?? ((self[k] as? NSNumber)?.boolValue ?? false) }
    func n(_ k: String) -> Nodo? { self[k] as? Nodo }
    func ns(_ k: String) -> [Nodo] { self[k] as? [Nodo] ?? [] }
}

/// Identidad estable para ForEach sobre nodos (sin Hashable): posición + tipo.
struct NodoID: Identifiable {
    let id: Int
    let nodo: Nodo
    static func lista(_ ns: [Nodo]) -> [NodoID] { ns.enumerated().map { NodoID(id: $0.offset, nodo: $0.element) } }
}

// MARK: navegación (rutas a vistas y pop-ups del web, hojas de detalle)

enum Ruta: Hashable {
    case vista(String)
    case popup(String)
    case nativa(String)     // pantallas de la app que reemplazan una vista del web («aire» → Clima)
    /// una pieza (2026-11-14): en la pila de rutas de la pestaña, no en un NavigationLink suelto. Así lo que se abre desde ella
    /// (la dona de Energía, una vista) vuelve a la pieza, y tocar otra vez la pestaña vuelve al selector de piezas
    case pieza(String)
}

final class HojaDet: Identifiable {
    let id = UUID()
    let titulo: String?
    let entidad: String?
    let tabs: [Nodo]
    init(titulo: String?, entidad: String?, tabs: [Nodo]) { self.titulo = titulo; self.entidad = entidad; self.tabs = tabs }
}

@MainActor @Observable
final class Navegador {
    /// Modo pared (0.77): lo que se empuja en la sección (pop-up de pieza, vista, pieza) se abre en el panel lateral derecho
    /// y la sección queda a la izquierda. La pila del propio panel no redirige (su `PestanaNav` lleva `enPanel`).
    @ObservationIgnored var redirigir = false
    var ruta: [Ruta] = [] {
        didSet {
            guard redirigir, ruta.count > oldValue.count, let r = ruta.last, PanelLateral.posible else { return }
            ruta = oldValue
            PanelLateral.shared.mostrar(ruta: r)
        }
    }
    /// Detalle universal. REGLA (2026-11-14, pedido del dueño): todo drill-down termina en una tarjeta COMPLETA —el auto en su detalle,
    /// el Wallbox con sus controles, el parlante con sus controles, el resto con su consumo/estado/historial—. Poner un id aquí lo
    /// presenta desde cualquier pantalla (también dentro de una pieza, donde una hoja del Navegador no existe y antes no pasaba nada).
    var entidad: String? {
        didSet {
            guard let e = entidad else { return }
            entidad = nil
            if let c = Casa.actual { Presentador.hoja(c) { DetalleInteligente(entidad: e) } }
        }
    }
    var det: HojaDet? {           // detalle con pestañas del web (sheet; en la pared, el panel lateral)
        didSet {
            guard let d = det, PanelLateral.posible else { return }
            det = nil
            PanelLateral.shared.mostrar(AnyView(DetalleNodos(hoja: d).environment(Navegador()).environment(PeriodoEnergia())))
        }
    }
    var confirmar: (texto: String, accion: () -> Void)?
}

/// Ejecuta una acción de nodo ("tap") con la misma semántica que el Hogar web.
@MainActor
func ejecutar(_ a: Nodo?, entidad: String?, casa: Casa, nav: Navegador) {
    guard let a else {
        if let entidad { nav.entidad = entidad }
        return
    }
    if a.b("none") { return }
    if let u = a.s("url").flatMap(URL.init(string:)) { UIApplication.shared.open(u); return }   // Arcane, Dockge (solo LAN)
    if let r = a.s("nav") {   // «#this.entity_id» de auto-entities (pop-up de cada pieza en Energía): no abría nada
        navegar(entidad.map { r.replacingOccurrences(of: "this.entity_id", with: $0) } ?? r, casa: casa, nav: nav); return
    }
    if let d = a.n("det") {
        nav.det = HojaDet(titulo: d.s("titulo"), entidad: d.s("entidad") ?? entidad, tabs: d.ns("tabs"))
        return
    }
    if a["info"] != nil { if let e = a.s("info") ?? entidad { nav.entidad = e }; return }
    if a["toggle"] != nil { if let e = a.s("toggle") ?? entidad { casa.alternar(e) }; return }
    if let svc = a.s("svc") {
        let partes = svc.split(separator: ".", maxSplits: 1).map(String.init)
        guard partes.count == 2 else { return }
        var datos = a.n("data") ?? [:]
        if let t = a.n("target") { for (k, v) in t { datos[k] = v } }
        let base = { casa.servicio(partes[0], partes[1], entidad: nil, datos: datos) }
        // flujo de apagar de noche con un dormitorio por ventilar (2026-11-21): pregunta antes (Casa.antesDeApagar)
        let flujo = svc == "script.turn_on" ? (datos["entity_id"] as? String) : nil
        let correr = { if let flujo { casa.antesDeApagar(flujo: flujo, base) } else { base() } }
        if let c = a.s("conf") { nav.confirmar = (c, correr) } else { correr() }
    }
}

@MainActor
func navegar(_ r: String, casa: Casa, nav: Navegador) {
    if ["aire", "clima", "casa-ambiente"].contains(r) { nav.ruta.append(.nativa("clima")); return }
    if r.hasPrefix("#") {
        if casa.popups[r] != nil { nav.ruta.append(.popup(r)) }
    } else if casa.vistas[r] != nil {
        nav.ruta.append(.vista(r))
    }
}

@MainActor
func visible(_ n: Nodo, _ casa: Casa) -> Bool {
    for c in n.ns("vis") {
        let e = casa.e(c.s("e"))
        let st = e?.estado ?? "unavailable"
        if let eq = c["eq"] as? [Any], !eq.map({ "\($0)" }).contains(st) { return false }
        if let neq = c["neq"] as? [Any], neq.map({ "\($0)" }).contains(st) { return false }
        if let gt = c.d("gt"), !((e?.numero ?? -.infinity) > gt) { return false }
        if let lt = c.d("lt"), !((e?.numero ?? .infinity) < lt) { return false }
    }
    return true
}

/// Lleva al comienzo el ScrollView que se ve (el del centro de la pantalla: las pestañas ocultas no reciben toques).
/// SwiftUI (iOS 17) no tiene un «ir arriba» sin poner un ScrollViewReader en cada vista, así que va por UIKit.
@MainActor
enum Desplazamiento {
    static func alComienzo() {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let centro = CGPoint(x: w.bounds.midX, y: w.bounds.midY)
        guard let tocado = w.hitTest(centro, with: nil) else { return }
        var v: UIView? = tocado
        while let x = v {   // de lo tocado hacia afuera: todos los scroll verticales que lo contienen
            if let s = x as? UIScrollView, !(s is UITextView), s.contentSize.height > s.bounds.height + 1 {
                let tope = -s.adjustedContentInset.top
                if s.contentOffset.y > tope { s.setContentOffset(CGPoint(x: s.contentOffset.x, y: tope), animated: true) }
            }
            v = x.superview
        }
    }
}

extension Desplazamiento {
    /// Pantalla negra al volver a una pestaña (2026-10-25, pedido del dueño, sobre todo en Energía): el ScrollView
    /// conservaba un desplazamiento de cuando el contenido era más largo (LazyVStack re-mide al recrear gráficos, el
    /// selector cambia de vista) y quedaba mirando más allá del final. Lo devuelve al último tramo con contenido.
    static func acotar() {
        for escena in UIApplication.shared.connectedScenes {
            guard let w = (escena as? UIWindowScene)?.keyWindow else { continue }
            var pila: [UIView] = [w]
            while let v = pila.popLast() {
                if let s = v as? UIScrollView, !(s is UITextView), s.window != nil {
                    let tope = -s.adjustedContentInset.top
                    let fin = max(tope, s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom)
                    if s.contentOffset.y > fin + 1 { s.setContentOffset(CGPoint(x: s.contentOffset.x, y: fin), animated: false) }
                }
                pila.append(contentsOf: v.subviews)
            }
        }
    }

    /// Ahora y otra vez cuando los perezosos terminan de medirse.
    static func acotarLuego() {
        for t in [0.1, 0.6, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { acotar() } }
    }
}

/// Contenedor de una pestaña: pila de navegación + hojas de detalle + confirmaciones.
struct PestanaNav<C: View>: View {
    @Environment(Casa.self) private var casa
    @Environment(\.altoMenu) private var altoMenu
    @Environment(\.volverArriba) private var volverArriba
    @Environment(\.enPanel) private var enPanel
    @State private var nav = Navegador()
    @State private var detalleAbierto = false
    @State private var periodoRaiz = PeriodoEnergia()
    @ViewBuilder let raiz: () -> C

    /// Lo último de cada pantalla no queda bajo el menú inferior (todo ScrollView y List de la raíz y de las pantallas
    /// empujadas; antes solo la raíz: los destinos de la pila quedaban tapados). El menú no reserva espacio solo (el
    /// inset no llega a las pilas de cada sección): margen = su alto medido + aire (2026-10-23). Las hojas no lo llevan.
    private var margenMenu: CGFloat { enPanel ? 24 : max(112, altoMenu + 36) }

    var body: some View {
        NavigationStack(path: $nav.ruta) {
            raiz()
                .contentMargins(.bottom, margenMenu, for: .scrollContent)
                // DEBUG (capturas): HOGAR_FONDO=1 abre todo desplazado hasta el final
                .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_FONDO"] == "1" ? .bottom : ProcessInfo.processInfo.environment["HOGAR_FONDO"] == "medio" ? .center : nil)
                .navigationDestination(for: Ruta.self) { r in
                    DestinoRuta(r: r).contentMargins(.bottom, margenMenu, for: .scrollContent)
                }
        }
        .environment(nav)
        .environment(periodoRaiz)
        .onAppear { nav.redirigir = Pared.activo && !enPanel }
        // pestaña activa tocada otra vez (2026-10-24, pedido del dueño): primero vuelve a la raíz; en la raíz, arriba
        .onChange(of: volverArriba) {
            if nav.ruta.isEmpty { Desplazamiento.alComienzo() } else { nav.ruta.removeAll() }
        }
        .task(id: casa.vistas.count) {   // DEBUG: HOGAR_DET=<texto> abre la hoja de detalle de la ficha que empieza así
            guard let t = ProcessInfo.processInfo.environment["HOGAR_DET"], !t.isEmpty, !casa.vistas.isEmpty, nav.det == nil,
                  !detalleAbierto else { return }
            func buscar(_ x: Any) -> Nodo? {
                if let d = x as? Nodo {
                    if (d.s("p") ?? "").hasPrefix(t), let det = d.n("tap")?.n("det") { return det }
                    // fichas de hogar-fichas (APs del NOC…): el detalle va en la propia ficha
                    if (d.s("nombre") ?? "").hasPrefix(t), let det = d.n("detalle"), det["tabs"] != nil { return det }
                    for v in d.values { if let r = buscar(v) { return r } }
                } else if let a = x as? [Any] { for v in a { if let r = buscar(v) { return r } } }
                return nil
            }
            if let d = buscar(casa.vistas) {
                detalleAbierto = true
                try? await Task.sleep(nanoseconds: 500_000_000)
                nav.det = HojaDet(titulo: d.s("titulo"), entidad: d.s("entidad"), tabs: d.ns("tabs"))
            }
        }
        .task(id: casa.fase == .conectada) {   // DEBUG: HOGAR_DETALLE=<entidad> abre su detalle (capturas)
            if casa.fase == .conectada, let e = ProcessInfo.processInfo.environment["HOGAR_DETALLE"], !e.isEmpty,
               ProcessInfo.processInfo.environment["HOGAR_TAB"].map({ _ in true }) ?? false, nav.entidad == nil, !detalleAbierto {
                detalleAbierto = true
                await casa.suscribirExtra([e])   // una entidad que aún no está en el manifiesto también se puede capturar
                try? await Task.sleep(nanoseconds: 500_000_000)
                nav.entidad = e
            }
        }
        .sheet(item: Binding(get: { nav.entidad.map(IdTexto.init) }, set: { nav.entidad = $0?.id })) { x in
            DetalleInteligente(entidad: x.id).environment(nav).environment(periodoRaiz).hojaOpaca()   // sin vidrio (2026-11-16)
        }
        .sheet(item: $nav.det) { d in
            DetalleNodos(hoja: d).environment(nav).environment(periodoRaiz).hojaOpaca()
        }
        .alert(nav.confirmar?.texto ?? "", isPresented: Binding(get: { nav.confirmar != nil }, set: { if !$0 { nav.confirmar = nil } })) {
            Button("Confirmar", role: .destructive) { nav.confirmar?.accion(); nav.confirmar = nil }
            Button("Cancelar", role: .cancel) { nav.confirmar = nil }
        }
    }
}

struct IdTexto: Identifiable { let id: String }

// MARK: vistas y pop-ups

struct VistaGenerica: View {
    @Environment(Casa.self) private var casa
    @State private var periodo = PeriodoEnergia()
    @State private var personalizar = ProcessInfo.processInfo.environment["HOGAR_PERSONALIZAR"] == "1"   // DEBUG: capturas
    let clave: String
    var cabeza: AnyView? = nil   // contenido nativo al comienzo (p. ej. la tarjeta del HA de Marbella en su Homelab)
    var conPestanas = true       // false: quien la muestra ya pone su selector (la pestaña Energía)
    /// 0.82: título fijo de la sección (Energía no cambia a «Wallbox» al cambiar de pestaña)
    var titulo: String? = nil
    /// 0.82: la primera ficha de la vista se dibuja como la cifra de apertura (Heroe)
    var heroe = false
    @State private var pestana: String?

    /// Vistas web que en la app van como pestañas de una misma pantalla (2026-10-23: el NAS en una sola hoja era muy
    /// largo y el desplazamiento se trababa).
    /// Marbella (sin resumen de servidores): Homelab = Servidor | Energía (2026-10-23).
    /// Energía+ = Total | Wallbox | Infra (2026-10-23; las subvistas que el sitio tenga).
    static func pestanas(_ clave: String, sitio: Sitio, vistas: [String: [String: Any]] = [:]) -> [(String, String)]? {
        // NAS y MS-01 (pestañas superiores de servidor en Homelab: Host · VMs · Red · Discos · Chasis)
        let nas = [("homelab-nas", "Host"), ("homelab-invitados", "VMs"), ("homelab-red", "Red"),
                   ("homelab-discos", "Discos"), ("homelab-gabinete", "Chasis")].filter { vistas.isEmpty || vistas[$0.0] != nil }
        let ms01 = [("homelab-ms01", "Host"), ("homelab-ms01-invitados", "VMs"), ("homelab-ms01-red", "Red"),
                    ("homelab-ms01-discos", "Discos"), ("homelab-ms01-gabinete", "Chasis")].filter { vistas.isEmpty || vistas[$0.0] != nil }
        let marbella = [("homelab", "Servidor"), ("homelab-energia", "Energía")]
        switch clave {
        case "homelab-nas", "homelab-discos", "homelab-invitados", "homelab-red", "homelab-gabinete": return nas
        case "homelab-ms01", "homelab-ms01-discos", "homelab-ms01-invitados", "homelab-ms01-red", "homelab-ms01-gabinete": return ms01
        case "homelab", "homelab-energia": return sitio == .marbella ? marbella : nil
        case let c where c.hasPrefix("energia-plus"):
            let ps = energiaPlus.filter { vistas[$0.0] != nil }
            return ps.count > 1 ? ps : nil
        default: return nil
        }
    }
    /// Cuántos nodos tiene una vista (para decidir si se arma perezosa).
    static func nodos(_ x: Any) -> Int {
        if let d = x as? [String: Any] { return (d["t"] != nil ? 1 : 0) + d.values.reduce(0) { $0 + nodos($1) } }
        if let a = x as? [Any] { return a.reduce(0) { $0 + nodos($1) } }
        return 0
    }
    static let energiaPlus = [("energia-plus", "Total"), ("energia-plus-wallbox", "Wallbox"), ("energia-plus-infra", "Infra")]

    var body: some View {
        let clave = pestana ?? self.clave
        let v0 = casa.vistas[clave] ?? [:]
        let v = heroe ? Self.marcarHeroe(v0) : v0
        ScrollView {
            // perezoso: una vista como Docker o Energía+ tiene 75–110 gráficos; solo se cargan los que aparecen
            Pila(espacio: 20, mosaico: true) {
                EstadoConexion().anchoCompleto()
                if conPestanas, let ps = Self.pestanas(self.clave, sitio: casa.sitio, vistas: casa.vistas) {
                    SelectorVidrio(opciones: ps, seleccion: Binding(get: { clave }, set: { pestana = $0 }))
                        .anchoCompleto()
                }
                if let cabeza, clave == self.clave { cabeza.anchoCompleto() }   // la tarjeta nativa va solo en su pestaña
                // «Add-ons» del resumen lleva aquí: la lista del Supervisor (2026-10-28, antes la vista no los mostraba)
                if clave == "homelab-haos" { AddonsLista().anchoCompleto() }
                if clave == "noc" { HeroeNOC().anchoCompleto() }   // 1.0.1: el NOC abre con su cifra
                // secciones en el orden del usuario (Personalizar), sin las ocultas y con las traídas de otras vistas
                let p = Diseno.shared.de(clave)
                let unidades = Unidades.ordenar(Unidades.de(v), p, catalogo: PersonalizarView.catalogo(casa))
                ForEach(Self.filtrar(unidades)) { u in
                    // cada sección en su recuadro, como el Inicio y las piezas (2026-11-14, pedido del dueño: vistas consistentes)
                    let ns = Unidades.conTiles(u.nodos, unidad: u.id, p)
                    if ns.contains(where: { visible($0, casa) }) { BloqueNodos(nodos: ns).grupo() }
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        // DEBUG (capturas): HOGAR_ABAJO=1 abre la vista desplazada al final
        .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" ? .bottom : .top)
        .environment(\.perezoso, Self.nodos(v) > 100)
        .refreshable { await casa.recargar() }
        .onAppear { Desplazamiento.acotarLuego() }   // al volver de una pantalla empujada
        .onChange(of: pestana) { Desplazamiento.acotarLuego() }
        .environment(periodo)
        .navigationTitle(titulo ?? (Self.pestanas(self.clave, sitio: casa.sitio, vistas: casa.vistas) != nil ? (casa.vistas[self.clave]?.s("titulo") ?? clave) : (v.s("titulo") ?? clave)))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { personalizar = true } label: { Image(systemName: "slider.horizontal.3") }
                    .accessibilityLabel("Personalizar")
            }
        }
        .sheet(isPresented: $personalizar) {
            PersonalizarView(vista: clave, titulo: v.s("titulo") ?? clave, base: Unidades.de(v))
        }
    }
}

extension VistaGenerica {
    /// Marca como `heroe` la primera ficha con que abre la vista (saltando encabezados y entrando en grillas y secciones);
    /// si la vista abre con otra cosa (un gráfico, la distribución en vivo), no marca nada.
    static func marcarHeroe(_ v: Nodo) -> Nodo {
        var hecho = false
        func marcar(_ x: Any) -> Any {
            if hecho { return x }
            if var d = x as? [String: Any] {
                switch d["t"] as? String {
                case "ficha"?:
                    hecho = true
                    if d["chip"] as? Bool != true { d["heroe"] = true }
                    return d
                case "hf"?:
                    hecho = true
                    if d["modo"] as? String == "fichas" { d["heroe"] = true }
                    return d
                case "cab"?: return d
                case nil, "grid"?, "secciones"?, "pila"?:
                    for k in ["secciones", "c", "s"] { if let a = d[k] as? [Any] { d[k] = a.map(marcar) } }
                    return d
                default:
                    hecho = true   // abre con otra cosa: sin héroe
                    return d
                }
            }
            if let a = x as? [Any] { return a.map(marcar) }
            return x
        }
        return (marcar(v) as? Nodo) ?? v
    }

    /// DEBUG (capturas): HOGAR_FILTRO=<texto> deja solo las secciones que lo mencionan.
    static func filtrar(_ ss: [Nodo]) -> [Nodo] {
        guard let f = ProcessInfo.processInfo.environment["HOGAR_FILTRO"], !f.isEmpty else { return ss }
        return ss.filter { s in
            (try? JSONSerialization.data(withJSONObject: s)).map { String(decoding: $0, as: UTF8.self).contains(f) } ?? true
        }
    }

    static func filtrar(_ us: [Unidad]) -> [Unidad] {
        guard let f = ProcessInfo.processInfo.environment["HOGAR_FILTRO"], !f.isEmpty else { return us }
        return us.filter { u in
            (try? JSONSerialization.data(withJSONObject: u.nodos)).map { String(decoding: $0, as: UTF8.self).contains(f) } ?? true
        }
    }
}

struct PopupGenerico: View {
    @Environment(Casa.self) private var casa
    @State private var periodo = PeriodoEnergia()
    @State private var personalizar = ProcessInfo.processInfo.environment["HOGAR_PERSONALIZAR"] == "1"   // DEBUG: capturas
    let hash: String

    var body: some View {
        if hash.hasPrefix("#sensor.hogar_potencia_") {
            ConsumoPiezaView(hash: hash)   // consumo de una pieza: pantalla nativa (0.26)
        } else {
            generico
        }
    }

    private var generico: some View {
        let p = casa.popups[hash] ?? [:]
        // secciones y tiles en el orden del usuario, sin lo oculto (2026-11-15, pedido del dueño: «todas las habitaciones
        // deben poder reordenarse y ocultar ítems, system wide»): todo pop-up —piezas, Luces, Clima, Energía…— se
        // personaliza como las vistas (Diseno, por sitio y persona; clave «popup:<hash>»)
        let clave = Self.clavePrefs(hash)
        let pv = Diseno.shared.de(clave)
        let unidades = Unidades.ordenar(Self.unidades(p.ns("c")), pv, catalogo: PersonalizarView.catalogo(casa))
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(unidades) { u in
                    let ns = Unidades.conTiles(u.nodos, unidad: u.id, pv)
                    if let cab = ns.first, cab.s("t") == "cab" {
                        // cada sección en su recuadro, como los grupos del Inicio (2026-11-14, pedido del dueño: «saber dónde empieza
                        // y termina»); una sección sin nada visible (alertas sin ninguna activa) no deja un recuadro vacío
                        let resto = Array(ns.dropFirst())
                        if resto.contains(where: { visible($0, casa) }) {
                            VStack(alignment: .leading, spacing: 12) {
                                NodoView(n: cab)
                                BloqueNodos(nodos: resto)
                            }
                            .grupo()
                        }
                    } else {
                        BloqueNodos(nodos: ns)
                    }
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" ? .bottom : nil)   // DEBUG (capturas)
        .environment(periodo)
        .navigationTitle(p.s("titulo") ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { personalizar = true } label: { Image(systemName: "slider.horizontal.3") }
                    .accessibilityLabel("Personalizar")
            }
        }
        .sheet(isPresented: $personalizar) {
            PersonalizarView(vista: clave, titulo: p.s("titulo") ?? "", base: Self.unidades(p.ns("c")))
        }
    }
}

extension PopupGenerico {
    /// Clave de las preferencias de un pop-up en `Diseno` (no choca con las vistas: estas no llevan «popup:»).
    static func clavePrefs(_ hash: String) -> String { "popup:" + hash }

    /// Las secciones del pop-up como unidades de `Diseno`: la de un encabezado lleva el encabezado como primer nodo (id
    /// «s:<título>», el mismo esquema que las vistas); lo suelto de arriba es «Resumen» y lo suelto tras un corte
    /// («Apagar todo»), una unidad con el nombre de su primer tile.
    static func unidades(_ ns: [Nodo]) -> [Unidad] {
        var vistos: [String: Int] = [:]
        return secciones(ns).enumerated().map { i, sec in
            let u: Unidad
            if let cab = sec.cab {
                let t = cab.s("x") ?? "Sección"
                u = Unidad(id: "s:" + t, titulo: t, nodos: [cab] + sec.nodos)
            } else if i == 0 {
                u = Unidad(id: "s:_resumen", titulo: "Resumen", nodos: sec.nodos)
            } else {
                let t = Unidades.primero(sec.nodos) { $0.s("n") } ?? "Acciones"
                u = Unidad(id: "s:_" + t, titulo: t, nodos: sec.nodos)
            }
            let n = vistos[u.id, default: 0]
            vistos[u.id] = n + 1
            return n == 0 ? u : Unidad(id: "\(u.id)~\(n)", titulo: u.titulo, nodos: u.nodos)
        }
    }

    /// Corta la lista en secciones: un encabezado («cab») abre la suya hasta el siguiente; lo de antes del primero (el resumen)
    /// queda suelto. Un encabezado sin texto (`app_corte` del generador) cierra la sección: lo que sigue («Apagar todo») va suelto.
    static func secciones(_ ns: [Nodo]) -> [(cab: Nodo?, nodos: [Nodo])] {
        // el pop-up del web llega envuelto en un vertical-stack (popup_base): se corta lo de adentro
        let lista = (ns.count == 1 && ns[0].s("t") == "pila" && !ns[0].b("unida")) ? ns[0].ns("c") : ns
        var out: [(cab: Nodo?, nodos: [Nodo])] = [(nil, [])]
        for n in lista {
            if n.s("t") == "cab" {
                out.append(((n.s("x") ?? "").isEmpty ? nil : n, []))
            } else {
                out[out.count - 1].nodos.append(n)
            }
        }
        return out.filter { $0.cab != nil || !$0.nodos.isEmpty }
    }
}

/// Lista de nodos: los que tienen ancho ("w", fracción de 12 columnas) se reparten en filas, como las secciones del web.
struct BloqueNodos: View {
    @Environment(Casa.self) private var casa
    let nodos: [Nodo]

    var body: some View {
        let vis = nodos.filter { visible($0, casa) }
        let filas = Self.filas(vis)
        Pila(espacio: 12) {
            ForEach(filas.indices, id: \.self) { i in
                let fila = filas[i]
                if fila.count == 1, fila[0].d("w") == nil {
                    NodoView(n: fila[0])
                } else if fila.count >= 3, fila.allSatisfy({ $0.s("t") == "ficha" && !$0.b("chip") }) {
                    // 1.0: 3+ fichas en una fila del web (NOC: salud del NAS) no caben en fila → la grilla de 2 de toda la app
                    GrillaFichasLayout(espacio: FilaMedidas.espacio) {
                        ForEach(NodoID.lista(fila)) { NodoView(n: $0.nodo) }
                    }
                } else {
                    FilaProporcional(espacio: 10) {
                        ForEach(NodoID.lista(fila)) {
                            NodoView(n: $0.nodo).layoutValue(key: Fraccion.self, value: $0.nodo.d("w") ?? 1)
                                .environment(\.fichaCompacta, ($0.nodo.d("w") ?? 1) < 0.4)
                        }
                    }
                }
            }
        }
    }

    static func filas(_ ns: [Nodo]) -> [[Nodo]] {
        var out: [[Nodo]] = [], actual: [Nodo] = [], suma = 0.0
        for n in ns {
            guard let w = n.d("w"), w < 0.999 else {
                if !actual.isEmpty { out.append(actual); actual = []; suma = 0 }
                out.append([n]); continue
            }
            if suma + w > 1.001 { out.append(actual); actual = []; suma = 0 }
            actual.append(n); suma += w
        }
        if !actual.isEmpty { out.append(actual) }
        return out
    }
}

struct Fraccion: LayoutValueKey { static let defaultValue: Double = 1 }

/// Pila vertical: perezosa solo si la vista lo pide (`\.perezoso`).
struct Pila<C: View>: View {
    @Environment(\.perezoso) private var perezoso
    var espacio: CGFloat
    /// en la pared (0.77): las secciones en 2–3 columnas (no en las perezosas: Docker y sus > 100 gráficos)
    var mosaico = false
    @ViewBuilder let contenido: () -> C
    var body: some View {
        if perezoso { LazyVStack(alignment: .leading, spacing: espacio, content: contenido) }
        else if mosaico && Pared.activo { Mosaico(espacio: espacio) { contenido() } }
        else { VStack(alignment: .leading, spacing: espacio, content: contenido) }
    }
}

/// Fichas y tiles en grillas de 2+ columnas (o filas angostas): formato vertical de alto fijo, igual para todas,
/// sin importar el largo del texto o el estado del equipo (2026-10-22: antes ViewThatFits alternaba alto y bajo).
private struct FichaCompactaKey: EnvironmentKey { static let defaultValue = false }
private struct PestanaIdKey: EnvironmentKey { static let defaultValue: String? = nil }
private struct AltoMenuKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
private struct VolverArribaKey: EnvironmentKey { static let defaultValue = 0 }
private struct PerezosoKey: EnvironmentKey { static let defaultValue = false }
private struct FichaFilaKey: EnvironmentKey { static let defaultValue = false }
private struct TileFilaKey: EnvironmentKey { static let defaultValue = false }
/// 0.79 (2026-11-19, QA con el dueño): todo tile de equipo en fila —el círculo del ícono es el ⏻, el resto abre la ficha, texto
/// corto («80 W» en vez de «Encendida · 80 W»)—, 2 por fila en el iPhone y el impar al ancho completo. Siguen cuadrados solo los
/// que traen controles debajo (calefacción, A/C). HOGAR_TILE=cuadrada vuelve al formato anterior (capturas de comparación).
enum TileFila {
    static let activa = ProcessInfo.processInfo.environment["HOGAR_TILE"] != "cuadrada"
    static func aplica(_ hijos: [Nodo]) -> Bool { activa && hijos.allSatisfy { $0.s("t") == "tile" && $0.ns("f").isEmpty } }
}

/// Grilla de tiles de equipos: en fila con TileFila; si no, la grilla cuadrada de `cols` columnas.
struct GrillaTiles<C: View>: View {
    var cols = 3
    var fila = TileFila.activa
    @ViewBuilder let contenido: C
    var body: some View {
        if fila { GrillaFichasLayout { contenido }.environment(\.tileFila, true).environment(\.fichaCompacta, false) }
        else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: cols), spacing: 10) { contenido }
                .environment(\.fichaCompacta, cols >= 3)
        }
    }
}
enum FichaFila {
    /// 0.78 (2026-11-19, pedido del dueño: «los tiles cuadrados pierden mucho espacio visual»): fichas horizontales —ícono a
    /// la izquierda, la cifra grande y el nombre chico— 2 por fila en el iPhone; si sobra una, va a todo el ancho.
    /// HOGAR_FICHA=cuadrada vuelve al formato anterior (capturas de comparación).
    static let activa = ProcessInfo.processInfo.environment["HOGAR_FICHA"] != "cuadrada"
    /// Columnas de una grilla de fichas en fila: 2 en el iPhone; en la pared, las que quepan
    static func cols(_ espacio: CGFloat = 10) -> [GridItem] {
        Pared.activo ? [GridItem(.adaptive(minimum: 200), spacing: espacio)]
                     : Array(repeating: GridItem(.flexible(), spacing: espacio), count: 2)
    }
}

/// Grilla de fichas (Ficha/FichaNodo): en fila horizontal con FichaFila; si no, las 3 columnas cuadradas de antes.
struct GrillaFichas<C: View>: View {
    var espacio: CGFloat = 10
    @ViewBuilder let contenido: () -> C
    var body: some View {
        if FichaFila.activa {
            GrillaFichasLayout(espacio: espacio) { contenido() }.environment(\.fichaFila, true)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: espacio), count: 3), spacing: espacio) { contenido() }
        }
    }
}

/// Grilla de fichas en fila: 2 columnas y, si queda una sola en la última fila, a todo el ancho (iPhone).
struct GrillaFichasLayout: Layout {
    var espacio: CGFloat = 10
    /// 1.52.2 (caída de la 1.52.0 en el iPad: SwiftUI mide la grilla con ancho infinito dentro de la columna de Casa en vivo
    /// a pantalla completa → Int(∞) detenía la app): sin ancho finito, 2 columnas
    private func columnas(_ ancho: CGFloat) -> Int {
        guard Pared.activo, ancho.isFinite else { return 2 }
        return max(1, min(8, Int((ancho + espacio) / (200 + espacio))))
    }
    private func ubicar(_ ancho: CGFloat, _ s: Subviews) -> ([CGRect], CGFloat) {
        let vis = s.indices.filter { s[$0].sizeThatFits(ProposedViewSize(width: ancho, height: nil)).height > 0 }
        let n = columnas(ancho)
        let cw = (ancho - espacio * CGFloat(n - 1)) / CGFloat(n)
        var marcos = Array(repeating: CGRect.zero, count: s.count)
        var y: CGFloat = 0
        for f in stride(from: 0, to: vis.count, by: n) {
            let fila = Array(vis[f..<min(f + n, vis.count)])
            let w = fila.count == 1 && n == 2 ? ancho : cw   // el impar (o uno solo) a todo el ancho
            let h = fila.map { s[$0].sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0
            for (k, i) in fila.enumerated() { marcos[i] = CGRect(x: CGFloat(k) * (cw + espacio), y: y, width: w, height: h) }
            y += h + espacio
        }
        return (marcos, max(0, y - espacio))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 360
        return CGSize(width: w, height: ubicar(w, subviews).1)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, m) in zip(subviews, ubicar(b.width, subviews).0) {
            s.place(at: CGPoint(x: b.minX + m.minX, y: b.minY + m.minY), proposal: ProposedViewSize(width: m.width, height: m.height))
        }
    }
}
extension EnvironmentValues {
    /// Solo las vistas muy grandes (Docker, > 100 nodos) se arman perezosas: en LazyVStack anidados, los gráficos que cambian
    /// de alto al cargar dejaban la pantalla en negro hasta desplazarse (Energía, 2026-10-25)
    var fichaFila: Bool {
        get { self[FichaFilaKey.self] }
        set { self[FichaFilaKey.self] = newValue }
    }
    var tileFila: Bool {
        get { self[TileFilaKey.self] }
        set { self[TileFilaKey.self] = newValue }
    }
    var perezoso: Bool {
        get { self[PerezosoKey.self] }
        set { self[PerezosoKey.self] = newValue }
    }
    /// Sube cada vez que se toca la pestaña ya activa del menú inferior: PestanaNav vuelve a la raíz y arriba
    var volverArriba: Int {
        get { self[VolverArribaKey.self] }
        set { self[VolverArribaKey.self] = newValue }
    }
    /// Alto del menú inferior cerrado (lo mide Pestanas): margen inferior de cada pantalla
    var altoMenu: CGFloat {
        get { self[AltoMenuKey.self] }
        set { self[AltoMenuKey.self] = newValue }
    }
    /// Pestaña a la que pertenece la vista (Actividad.shared pausa el trabajo periódico de las que no se ven)
    var pestanaId: String? {
        get { self[PestanaIdKey.self] }
        set { self[PestanaIdKey.self] = newValue }
    }
    var fichaCompacta: Bool {
        get { self[FichaCompactaKey.self] }
        set { self[FichaCompactaKey.self] = newValue }
    }
}

/// Fila con anchos proporcionales (fracciones de 12 columnas).
struct FilaProporcional: Layout {
    var espacio: CGFloat = 10
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 360
        let anchos = medidas(w, subviews)
        let h = zip(subviews, anchos).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: w, height: h)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX
        for (v, w) in zip(subviews, medidas(b.width, subviews)) {
            v.place(at: CGPoint(x: x, y: b.minY), proposal: ProposedViewSize(width: w, height: b.height))
            x += w + espacio
        }
    }
    private func medidas(_ total: CGFloat, _ s: Subviews) -> [CGFloat] {
        let fr = s.map { CGFloat($0[Fraccion.self]) }
        let suma = max(1, fr.reduce(0, +))
        let util = total - espacio * CGFloat(max(0, s.count - 1))
        return fr.map { util * $0 / suma }
    }
}

/// Fila que salta de línea (chips).
struct Flujo: Layout {
    var espacio: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, alto: CGFloat = 0
        for v in subviews {
            let t = v.sizeThatFits(.unspecified)
            if x + t.width > w, x > 0 { x = 0; y += alto + espacio; alto = 0 }
            x += t.width + espacio; alto = max(alto, t.height)
        }
        return CGSize(width: w, height: y + alto)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, alto: CGFloat = 0
        for v in subviews {
            let t = v.sizeThatFits(.unspecified)
            if x + t.width > b.maxX, x > b.minX { x = b.minX; y += alto + espacio; alto = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(t))
            x += t.width + espacio; alto = max(alto, t.height)
        }
    }
}

// MARK: nodo

struct NodoView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let n: Nodo
    var entidadVar: String?        // «this.entity_id» / variable `entity` (auto-entities)

    var body: some View {
        if visible(n, casa) { contenido }
    }

    @ViewBuilder private var contenido: some View {
        switch n.s("t") ?? "" {
        case "cab": Encabezado(n: n)
        case "grid": GrillaNodo(n: n, entidadVar: entidadVar)
        case "pila":
            let c = VStack(alignment: .leading, spacing: 10) {
                ForEach(NodoID.lista(n.ns("c"))) { NodoView(n: $0.nodo, entidadVar: entidadVar) }
            }
            if n.b("unida") { Tarjeta(padding: 10) { c } } else { c }
        case "ficha": FichaNodo(n: n, entidadVar: entidadVar)
        case "chips":
            Flujo { ForEach(NodoID.lista(n.ns("c"))) { FichaNodo(n: $0.nodo, entidadVar: entidadVar, chip: true) } }
        case "tile": TileNodo(n: n, entidadVar: entidadVar)
        case "hf": HogarFichasNodo(n: n)
        case "graf": GrafNodo(n: n)
        case "tabs": TabsNodo(n: n)
        case "periodo": PeriodoNodo(n: n)
        case "md":
            // texto explicativo fijo y largo (info: true, hogar_app_vistas): detrás de una ⓘ (2026-11-21, system-wide)
            if n.b("info") {
                HStack { Spacer(); InfoBoton(texto: n.s("x") ?? "", etiqueta: "Cómo funciona") }
            } else {
                MarkdownNodo(plantilla: n.s("x") ?? "")
            }
        case "log": LogNodo(ids: n["e"] as? [String] ?? [], horas: n.d("h") ?? 24)
        case "act": ActividadNodo(n: n)
        case "sel": SelectorNodo(n: n)
        case "media":
            if let e = sustituir(n.s("e")) { ReproductorView(pieza: "", nombre: casa.e(e)?.nombre ?? e, entidad: e) }
        case "cam":
            if let e = n.s("e") { Camara(nombre: n.s("n") ?? casa.e(e)?.nombre ?? "", entidad: e) }
        case "botones":
            HStack { ForEach(NodoID.lista(n.ns("c"))) { b in BotonNodo(n: b.nodo) } }
        case "auto": AutoNodo(n: n)
        case "secciones":
            Pila(espacio: 20) {
                ForEach(NodoID.lista(VistaGenerica.filtrar(n.ns("s")))) { s in BloqueNodos(nodos: s.nodo.ns("c")) }
            }
        case "nativo": NativoNodo(n: n)
        case "fechas": FechasNodo()
        default:
            Text("Esta tarjeta todavía no está en la app (\(n.s("tipo") ?? n.s("t") ?? "?")).")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func sustituir(_ e: String?) -> String? { e == "this.entity_id" ? entidadVar : e }
}

struct Encabezado: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let n: Nodo

    var body: some View {
        let titulo = n.s("st") != "subtitle"
        HStack(spacing: 8) {
            if let i = n.s("i") {   // 1.7.0: = Seccion, ícono en círculo teñido
                let c = Color.deIcono(i)
                Icono(nombre: i, tam: titulo ? 16 : 14).foregroundStyle(c).frame(width: titulo ? 32 : 26, height: titulo ? 32 : 26)
                    .background(c.opacity(0.16), in: Circle())
            }
            Text(n.s("x") ?? "").font(titulo ? .title3.weight(.semibold) : .headline)
            // «Luces · 2 de 6» (2026-11-14): cuántas están encendidas, como Homey
            if let ids = n["cnt"] as? [String], !ids.isEmpty {
                let on = ids.filter { casa.e($0)?.estado == "on" }.count
                Text(on == 0 ? "Todas apagadas" : "\(on) de \(ids.count) encendidas").font(.subheadline).foregroundStyle(.secondary)
            }
            if n.n("tap")?.s("nav") != nil { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
            Spacer()
            ForEach(NodoID.lista(n.ns("sub"))) { b in
                Button { ejecutar(b.nodo.n("tap"), entidad: nil, casa: casa, nav: nav) } label: {
                    HStack(spacing: 2) { Text(b.nodo.s("x") ?? ""); Image(systemName: "chevron.right") }.font(.subheadline)
                }
            }
        }
        .padding(.top, titulo ? 6 : 2)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onTapGesture { if let t = n.n("tap") { ejecutar(t, entidad: nil, casa: casa, nav: nav) } }
    }
}

struct GrillaNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    var entidadVar: String?
    var body: some View {
        // una grilla cuyos hijos están todos ocultos (alertas de la pieza sin ninguna activa) no deja hueco
        if n.ns("c").contains(where: { visible($0, casa) }) { grilla }
    }

    @ViewBuilder private var grilla: some View {
        let cols = max(1, Int(n.d("cols") ?? 3))
        // 0.78: una grilla de puras fichas de 3+ columnas pasa a filas horizontales (ver FichaFila)
        let fila = FichaFila.activa && cols >= 2 && n.ns("c").allSatisfy { $0.s("t") == "ficha" && !$0.b("chip") }   // 0.80: también las de 2
        // tiles de equipos sin controles debajo (sin `f`): en fila, como las fichas
        let tiles = cols >= 2 && TileFila.aplica(n.ns("c"))
        let heroe = n.ns("c").first { $0.b("heroe") }
        let resto = n.ns("c").filter { !$0.b("heroe") }
        let hijos = ForEach(NodoID.lista(resto)) { NodoView(n: $0.nodo, entidadVar: entidadVar) }
        let c = Group {
            if fila || tiles { GrillaFichasLayout { hijos } }
            else { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: cols), spacing: 10) { hijos } }
        }
        .environment(\.fichaCompacta, cols >= 3 && !tiles)
        .environment(\.fichaFila, fila)
        .environment(\.tileFila, tiles)
        let todo = VStack(spacing: FilaMedidas.espacio) {
            if let heroe { NodoView(n: heroe, entidadVar: entidadVar) }
            c
        }
        if n.b("unida") { Tarjeta(padding: 10) { todo } } else { todo }
    }
}

/// mushroom-template-card / chip «template»: textos, ícono y color son plantillas que renderiza HA.
struct FichaNodo: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @Environment(\.fichaCompacta) private var compacta
    @Environment(\.fichaFila) private var fila
    let n: Nodo
    var entidadVar: String?
    var chip = false

    var body: some View {
        let e = n.s("e") == "this.entity_id" ? entidadVar : n.s("e")
        let p = txt("p", e), s = txt("s", e)
        let color = Color.hogar(txt("c", e))
        let icono = txt("i", e)
        // un chip cuyo texto es una plantilla que da vacío se esconde (como mushroom en el web): lluvia sin lluvia, rayos…
        let oculto = (chip || n.b("chip")) && n.s("p") != nil && p.isEmpty
        Group { if !oculto {
        Button { ejecutar(n.n("tap"), entidad: e, casa: casa, nav: nav) } label: {
            if chip || n.b("chip") {
                // chip (2026-11-12, «armonizar»): cápsula teñida con el color del dato, cifra en negrita y la unidad atenuada;
                // sin color propio (temperatura, ventana…) vuelve al gris neutro de siempre
                let tenido = !["", "grey", "gray", "disabled"].contains(n.s("c").map { casa.plantilla($0, entidad: e) ?? "" }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
                HStack(spacing: 6) {
                    if !icono.isEmpty { Icono(nombre: icono, tam: 15).foregroundStyle(color) }
                    if !p.isEmpty { Self.textoChip(p) }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(tenido ? AnyShapeStyle(color.opacity(0.14)) : AnyShapeStyle(.background.secondary), in: Capsule())
                .overlay(Capsule().strokeBorder(tenido ? color.opacity(0.28) : Color.primary.opacity(0.06), lineWidth: 0.5))
            } else {
                // formato de toda la app (2026-11-14, pedido del dueño: «las tarjetas del NOC al mismo formato»): ícono de línea con su
                // color, el NOMBRE arriba en negrita y el VALOR abajo. Las plantillas del web traen «57.0 °C / UDM-SE temp» (valor
                // primero): si el primario empieza con una cifra y hay secundario, se invierten. Decimales con coma.
                let (titulo, valor) = Self.ordenar(p, s)
                // 0.82 (línea de diseño, QA con el dueño): una sola forma —la fila (FilaMedidas)— en grilla, en fila proporcional
                // (NOC, Docker) o sola. Lectura según el contenido: si el valor es una cifra, DATO (cifra grande / nombre chico:
                // «55,2 °C / UDM-SE temp»); si es texto, ESTADO (nombre / detalle: «Equipos de red · 2/2 / Activos: …»).
                // Con `url` es una ACCIÓN: «Abrir Arcane ↗». `heroe`: la cifra de apertura de la pestaña.
                let dato = Self.esCifra(valor)
                let url = n.n("tap")?.s("url") != nil
                if n.b("heroe") && dato {
                    Heroe(etiqueta: casa.e(e)?.texto("device_class") == "power" ? "Ahora" : nil, icono: icono.isEmpty ? nil : icono,
                          color: color, cifra: valor, detalle: titulo)
                } else {
                    Tarjeta(padding: FilaMedidas.margenH, vertical: FilaMedidas.margenV) {
                        HStack(spacing: FilaMedidas.espacio) {
                            if !icono.isEmpty { CirculoFila(icono: icono, color: color) }
                            VStack(alignment: .leading, spacing: 1) {
                                if dato {
                                    Text(valor).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                                    if !titulo.isEmpty { Text(titulo).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                                } else {
                                    Text(titulo.isEmpty ? valor : titulo).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                                    if !titulo.isEmpty && !valor.isEmpty {
                                        Text(valor).font(.caption).foregroundStyle(.secondary).lineLimit(url ? 1 : 2).minimumScaleFactor(0.8)
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                            if url { Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
                        }
                        .frame(maxWidth: .infinity, minHeight: FilaMedidas.contenido, alignment: .leading)
                    }
                }
            }
        }
        .buttonStyle(.tocable)
        .menuEntidad(e)
        } else {
            Color.clear.frame(width: 0, height: 0)   // una vista real: el .task de abajo no corre sobre un EmptyView
        } }
        .task(id: e) {   // fuera del if: un chip oculto debe seguir suscrito para reaparecer
            for k in ["p", "s", "i", "c"] { if let t = n.s(k) { await casa.suscribirPlantilla(t, entidad: e) } }
        }
    }

    /// ¿El valor es una cifra? («55,2 °C», «$28.874», «−3 %», «2/2»): empieza con número o signo y es corto
    static func esCifra(_ v: String) -> Bool {
        guard let c = v.trimmingCharacters(in: .whitespaces).first else { return false }
        return (c.isNumber || "-−+$<>~".contains(c)) && v.count <= 24
    }

    /// (título, valor): «57.0 °C» + «UDM-SE temp» → («UDM-SE temp», «57,0 °C»); «Equipos de red · 2/2» + «Activos: …» queda igual.
    static func ordenar(_ p: String, _ s: String) -> (String, String) {
        // decimales con coma, pero el punto de miles de HA («$190.502») se queda: antes salía «$190,502» (2026-11-19)
        let coma = { (x: String) in x.replacingOccurrences(of: #"(\d)\.(\d{1,2}|\d{4,})(?!\d)"#, with: "$1,$2", options: .regularExpression) }
        let esValor = p.first.map { $0.isNumber || "-−+$<>~".contains($0) } ?? false
        return esValor && !s.isEmpty ? (s, coma(p)) : (p, coma(s))
    }

    /// «447 ppm» → cifra en negrita + unidad atenuada; sin cifra al comienzo («Sin presencia», «Dormitorio») va entero
    static func textoChip(_ p: String) -> Text {
        let cifra = p.prefix { $0.isNumber || $0 == "," || $0 == "." || $0 == "-" }
        guard !cifra.isEmpty else { return Text(p).font(.subheadline.weight(.medium)) }
        let resto = String(p.dropFirst(cifra.count))
        return Text(String(cifra)).font(.subheadline.weight(.semibold)).monospacedDigit()
            + Text(resto).font(.subheadline).foregroundColor(.secondary)
    }

    private func txt(_ k: String, _ e: String?) -> String {
        guard let t = n.s(k) else { return "" }
        return (casa.plantilla(t, entidad: e) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct TabsNodo: View {
    let n: Nodo
    @State private var i = Int(ProcessInfo.processInfo.environment["HOGAR_SUBTAB"] ?? "") ?? 0   // DEBUG (capturas): pestaña inicial
    @State private var abierto = true   // Ambiente abierto por omisión (2026-11-14, pedido del dueño)
    var body: some View {
        // plegable (2026-11-12, «Ambiente» de cada habitación): un título con flecha que despliega las pestañas
        if let titulo = n.s("plegable") {
            VStack(alignment: .leading, spacing: 4) {
                Button { withAnimation(.snappy) { abierto.toggle() } } label: {
                    HStack {
                        Text(titulo).font(.title3.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(abierto ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
                if abierto { contenido }
            }
        } else {
            contenido
        }
    }

    @ViewBuilder private var contenido: some View {
        let tabs = n.ns("tabs")
        // 0.82 (regla de selectores): si cada pestaña es un solo gráfico, el selector cambia el gráfico, no la sección → va
        // chico a la derecha del título del gráfico; si no, a todo el ancho
        let soloGraf = tabs.count > 1 && tabs.allSatisfy { $0.ns("c").count == 1 && $0.ns("c").first?.s("t") == "graf" }
        if soloGraf {
            let k = tabs.indices.contains(i) ? i : 0
            VStack(alignment: .leading, spacing: 8) {
                let selector = SelectorVidrio(opciones: tabs.indices.map { ($0, NombreRango.nombre(tabs[$0].s("n") ?? "")) }, seleccion: $i).fixedSize()
                // el rango del título se va: lo dice el selector; si el título no cabe entero, solo el selector (la pestaña
                // ya dice qué es) en vez de «Real vs objetiv…»
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(NombreRango.separar(tabs[k].ns("c").first?.s("x") ?? "").0).font(.subheadline.weight(.semibold))
                            .lineLimit(1).fixedSize()
                        Spacer(minLength: 4)
                        selector
                    }
                    HStack { Spacer(minLength: 0); selector }
                }
                .padding(.horizontal, 4)
                BloqueNodos(nodos: tabs[k].ns("c")).id(k).environment(\.tituloGrafAfuera, true)
            }
            .onChange(of: i) { Desplazamiento.acotarLuego() }
        } else {
        VStack(alignment: .leading, spacing: 10) {
            if tabs.count > 1 {
                SelectorVidrio(opciones: tabs.indices.map { ($0, NombreRango.nombre(tabs[$0].s("n") ?? "")) }, seleccion: $i)
            }
            if tabs.indices.contains(i) { BloqueNodos(nodos: tabs[i].ns("c")).id(i) }
            else if let t = tabs.first { BloqueNodos(nodos: t.ns("c")).id(0) }
        }
        .onChange(of: i) { Desplazamiento.acotarLuego() }   // una pestaña más corta no deja la pantalla en negro
        }
    }
}

/// hogar-periodo: un gráfico con selector de rango (1 h · 24 h · 7 d · 30 d).
struct PeriodoNodo: View {
    let n: Nodo
    @State private var i: Int
    init(n: Nodo) {   // parte en el rango que manda el manifiesto (`ini`, p. ej. 24 h en la hoja del AP), no siempre en 1 h
        self.n = n
        _i = State(initialValue: Int(n.d("ini") ?? 0))
    }
    var body: some View {
        let rangos = n.ns("rangos")
        VStack(alignment: .leading, spacing: 8) {
            SelectorVidrio(opciones: rangos.indices.map { ($0, NombreRango.nombre(rangos[$0].s("n") ?? "")) }, seleccion: $i)
            if let g = n.n("g") { GrafNodo(n: Self.conRango(g, rangos, i)).id(i) }
        }
    }
}

extension PeriodoNodo {
    static func conRango(_ g: Nodo, _ rangos: [Nodo], _ i: Int) -> Nodo {
        guard rangos.indices.contains(i) else { return g }
        var x = g
        x["span"] = rangos[i]["ts"]
        x["agg"] = rangos[i]["agg"]
        return x
    }
}

struct MarkdownNodo: View {
    @Environment(Casa.self) private var casa
    let plantilla: String
    var body: some View {
        let t = casa.plantilla(plantilla) ?? ""
        // VStack y no Group (2026-11-15): un Group sin hijos no dispara su .task, así que un markdown que arranca vacío
        // nunca se suscribía a su plantilla y quedaba en blanco (hoja «Alertas del NAS», lista bajo los mosaicos del NAS)
        VStack(spacing: 0) {
            if !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Tarjeta(padding: 12) {
                    Text((try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t))
                        .font(.subheadline)
                }
            }
        }
        .task { await casa.suscribirPlantilla(plantilla) }
    }
}

struct LogNodo: View {
    @Environment(Casa.self) private var casa
    let ids: [String]
    let horas: Double
    @State private var ev: [Casa.Evento]?
    var body: some View {
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                if let ev {
                    if ev.isEmpty { Text("Sin cambios en \(Int(horas)) h.").font(.footnote).foregroundStyle(.secondary) }
                    ForEach(ev.prefix(40)) { x in
                        HStack {
                            Text(x.mensaje.map(TextoAviso.plano) ?? "\(x.nombre): \(x.estado)").font(.subheadline).lineLimit(2)
                            Spacer()
                            Text(x.cuando, format: .dateTime.weekday(.abbreviated).hour().minute()).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .task { ev = await casa.registro(ids, horas: horas) }
    }
}

/// hogar-actividad: eventos con el mapeo estado → texto/ícono/color del web.
struct ActividadNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    @State private var ev: [Casa.Evento]?
    var body: some View {
        let ent = n["ent"] as? [String: [String: Any]] ?? [:]
        let reglas = ent.mapValues { Manifiesto.Actividad.Regla(cat: $0["cat"] as? String ?? "", estados: $0["estados"] as? [String: [String]] ?? [:]) }
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                if let todos = ev {
                    // mismas categorías apagadas que el web (Configuración de la app → Timeline)
                    let ev = todos.filter { n["avisos"] != nil ? casa.muestra("avisos") : casa.muestra(reglas[$0.entidad]?.cat) }
                    if ev.isEmpty { Text(n.s("vacio") ?? "Sin eventos.").font(.footnote).foregroundStyle(.secondary) }
                    ForEach(ev.prefix(Int(n.d("max") ?? 30))) { FilaEvento(evento: $0, regla: reglas[$0.entidad]) }
                } else { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .task {
            let ids = (n["avisos"] as? [String]) ?? Array(ent.keys)
            let todos = await casa.registro(ids, horas: n.d("h") ?? 24)
            ev = n["avisos"] != nil ? todos : todos.filter { reglas[$0.entidad]?.estados[$0.estado] != nil }
        }
    }
}

/// hogar-deslizador: selector de opciones de un select.
struct SelectorNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    var body: some View {
        let e = n.s("e") ?? ""
        let alias = n["alias"] as? [String: String] ?? [:]
        let actual = casa.e(e)?.estado ?? ""
        let sel = alias[actual] ?? actual
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label { Text(n.s("n") ?? "") } icon: { Icono(nombre: n.s("i") ?? "mdi:tune", tam: 18) }
                    Spacer(minLength: 0)
                    if let info = n.s("info"), !info.isEmpty { InfoBoton(texto: info, titulo: n.s("n")) }   // 2026-11-21
                }
                SelectorVidrio(opciones: (n["op"] as? [String] ?? []).map { ($0, $0) }, seleccion: Binding(get: { sel }, set: { v in
                    let real = alias.first { $0.value == v }?.key ?? v
                    casa.servicio(String(e.split(separator: ".").first ?? "select"), "select_option", entidad: e, datos: ["option": real])
                }))
            }
        }
    }
}

struct BotonNodo: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let n: Nodo
    var body: some View {
        Button { ejecutar(n.n("tap"), entidad: n.s("e"), casa: casa, nav: nav) } label: {
            Label { Text(n.s("n") ?? "") } icon: { Icono(nombre: n.s("i") ?? "mdi:gesture-tap", tam: 16) }
        }
        .botonVidrio()
    }
}

/// auto-entities: HA mantiene la lista de entidades (plantilla); cada una se dibuja con la tarjeta «op».
struct AutoNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    var body: some View {
        let tpl = n.s("tpl") ?? ""
        let ids = ordenar((casa.lista(tpl) as? [String]) ?? [])
        let cols = max(1, Int(n.d("cols") ?? 1))
        Group {
            if ids.isEmpty, let sino = n.n("sino") {
                NodoView(n: sino)
            } else if let op = n.n("op") {
                GrillaTiles(cols: cols, fila: cols >= 2 && TileFila.aplica([op])) {
                    ForEach(ids, id: \.self) { NodoView(n: op, entidadVar: $0) }
                }
            }
        }
        .task { await casa.suscribirPlantilla(tpl) }
        .task(id: ids) { await casa.suscribirExtra(ids) }
    }

    private func ordenar(_ ids: [String]) -> [String] {
        switch n.s("orden") {
        case "state":
            return ids.sorted { a, b in
                let x = casa.e(a), y = casa.e(b)
                let r = n.b("num") ? (x?.numero ?? 0) < (y?.numero ?? 0) : (x?.estado ?? "") < (y?.estado ?? "")
                return n.b("inv") ? !r : r
            }
        case "last_changed":
            return ids.sorted { a, b in
                let r = (casa.e(a)?.cambio ?? .distantPast) < (casa.e(b)?.cambio ?? .distantPast)
                return n.b("inv") ? !r : r
            }
        default: return ids
        }
    }
}

/// Tarjetas propias del inicio que la app tiene en Swift.
struct NativoNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    var body: some View {
        let cfg = n.n("cfg") ?? [:]
        switch n.s("k") ?? "" {
        case "cabecera": Cabecera(cfg: cfg)
        case "tiempo": TiempoNodo(entidad: cfg.s("entity") ?? casa.manifiesto?.resumen.clima ?? "")
        case "alertas": Atencion {}
        case "favoritos": Favoritos()
        case "tarifa": Tarifa(entidad: cfg.s("entity") ?? "sensor.tarifa_electrica_bloque")
        case "distribucion": if let en = casa.manifiesto?.energia { Distribucion(energia: en) }
        case "piezas": PiezasMini()
        case "resumen": ResumenCasa()
        case "red": RedNodo(cfg: cfg)
        case "caidos": DispositivosCaidos()
        case "ups_energia": UpsEnergia(cfg: cfg)
        case "resumen-pieza": ResumenPieza(cfg: cfg)
        default: EmptyView()
        }
    }
}
