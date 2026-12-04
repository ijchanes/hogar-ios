import SwiftUI
import UIKit

// MARK: - iPad de la pared, 0.77 (2026-11-19, Q&A con el dueño: «un home cómodo, pero poder ver todo como en la app,
// optimizado para horizontal»). Lo usa solo el dueño; el home sigue simple:
//   · panel lateral derecho: todo detalle (pop-up de pieza, ficha, gráfico, detalle de entidad) se abre a la derecha y lo
//     de la izquierda sigue a la vista y tocable → lista + detalle en Piezas, Homelab, NOC, Consumos…
//   · Mosaico: las secciones de una pantalla en 2–3 columnas según el ancho (en el iPhone, el VStack de siempre)
//   · menú lateral plegable (botón en el borde izquierdo) con todas las secciones del menú del iPhone y el sitio

private struct EnPanelKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// La vista está dentro del panel lateral de la pared (no se redirige de nuevo al panel; márgenes de hoja)
    var enPanel: Bool {
        get { self[EnPanelKey.self] }
        set { self[EnPanelKey.self] = newValue }
    }
}

/// Panel lateral derecho del modo pared. Se presenta «sobre el contexto actual» desde un ancla UIKit ubicada en el
/// rectángulo del panel: es una presentación de verdad (los «Listo» de cada hoja, que usan `dismiss`, lo cierran), pero
/// no la hace el controlador raíz (las hojas de la vista de atrás se siguen presentando) y no tapa la pantalla (lo de la
/// izquierda sigue tocable).
@MainActor @Observable
final class PanelLateral {
    static let shared = PanelLateral()

    struct Item: Identifiable {
        let id = UUID()
        let vista: AnyView
    }

    private(set) var abierto = false
    private(set) var pila: [Item] = []
    /// Rectángulo del panel en la ventana (para saber si el último toque fue adentro) y en el espacio de PanelPared
    @ObservationIgnored var marcoVentana: CGRect = .zero
    var marco: CGRect = .zero
    @ObservationIgnored var ultimoToque: CGPoint = .zero
    @ObservationIgnored weak var host: HostPanel?
    @ObservationIgnored var cerrandoTodo = false

    /// ¿Se puede abrir en el panel? Modo pared y nada presentado encima de la raíz (dentro de una hoja: hoja, como siempre).
    static var posible: Bool {
        guard Pared.activo else { return false }
        let raiz = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        guard let raiz else { return false }
        let p = raiz.presentedViewController
        return p == nil || p!.isBeingDismissed
    }

    /// Muestra una vista en el panel. Tocada desde adentro del panel se apila (con «‹ Atrás»); desde afuera lo reemplaza.
    func mostrar(_ v: AnyView) {
        let item = Item(vista: v)
        let desdeAdentro = abierto && marcoVentana.insetBy(dx: -4, dy: -4).contains(ultimoToque)
        if abierto, desdeAdentro { pila.append(item) } else { pila = [item] }
        if !abierto { withAnimation(.easeOut(duration: 0.25)) { abierto = true } }
    }

    func mostrar(ruta r: Ruta) {
        mostrar(AnyView(
            PestanaNav {
                DestinoRuta(r: r)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Listo") { PanelLateral.shared.cerrar() } } }
            }
            .environment(\.enPanel, true)
        ))
    }

    func atras() {
        guard pila.count > 1 else { cerrar(); return }
        pila.removeLast()
    }

    func cerrar(animado: Bool = true, despues: (() -> Void)? = nil) {
        guard abierto else { despues?(); return }
        cerrandoTodo = true
        if let h = host, h.presentingViewController != nil, !h.isBeingDismissed {
            h.dismiss(animated: animado) { [weak self] in self?.limpiar(); despues?() }
        } else {
            limpiar(); despues?()
        }
    }

    /// El panel ya no está (cerrado por «Listo», por la X o por código)
    func limpiar() {
        host = nil
        cerrandoTodo = false
        pila = []
        if abierto { withAnimation(.easeOut(duration: 0.25)) { abierto = false } }
    }
}

/// Contenido del panel: la vista de arriba de la pila y, si hay más de una, «‹ Atrás».
struct ContenedorPanel: View {
    @State private var panel = PanelLateral.shared

    var body: some View {
        VStack(spacing: 0) {
            // 1.27.2 (dueño: «los paneles laterales son difíciles de ocultar, me falta un botón para colapsarlos»): la barra con
            // la X va siempre (antes solo con «Atrás»); también se cierra deslizando la barra hacia la derecha
            do {
                HStack {
                    if panel.pila.count > 1 {
                        Button { withAnimation(.easeOut(duration: 0.2)) { panel.atras() } } label: {
                            Label("Atrás", systemImage: "chevron.left").font(.body.weight(.semibold))
                        }
                    } else {
                        Image(systemName: "sidebar.right").font(.body).foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button { panel.cerrar() } label: {
                        Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(.secondary)
                            .frame(width: 36, height: 36).background(Color.secondary.opacity(0.14), in: Circle())
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 24).onEnded { g in if g.translation.width > 80 { panel.cerrar() } })
            }
            ZStack {
                if let it = panel.pila.last { it.vista.id(it.id) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .environment(\.enPanel, true)
    }
}

/// El controlador del panel: «Listo» (dismiss) en una vista apilada vuelve a la anterior en vez de cerrar todo.
final class HostPanel: UIHostingController<AnyView> {
    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        if presentedViewController == nil, MainActor.assumeIsolated({ !PanelLateral.shared.cerrandoTodo && PanelLateral.shared.pila.count > 1 }) {
            MainActor.assumeIsolated { PanelLateral.shared.atras() }
            completion?()
            return
        }
        super.dismiss(animated: flag, completion: completion)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            MainActor.assumeIsolated { if PanelLateral.shared.host === self { PanelLateral.shared.limpiar() } }
        }
    }
}

/// Ancla del panel: ocupa su rectángulo dentro de PanelPared y presenta HostPanel sobre su contexto.
struct AnclaPanel: UIViewControllerRepresentable {
    final class Ancla: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            definesPresentationContext = true
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            MainActor.assumeIsolated {
                let panel = PanelLateral.shared
                guard panel.abierto, panel.host == nil, presentedViewController == nil, let casa = Casa.actual else { return }
                let h = HostPanel(rootView: AnyView(ContenedorPanel().environment(casa)))
                h.modalPresentationStyle = .overCurrentContext
                h.modalTransitionStyle = .crossDissolve
                h.view.backgroundColor = .systemGroupedBackground
                h.view.layer.cornerRadius = 24
                h.view.layer.cornerCurve = .continuous
                h.view.layer.masksToBounds = true
                if #available(iOS 16.4, *) { h.safeAreaRegions = [] }
                panel.host = h
                present(h, animated: true)
            }
        }

        override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
            // SwiftUI puede pedir el cierre al que presenta: misma regla que HostPanel
            if let h = presentedViewController as? HostPanel, h.presentedViewController == nil,
               MainActor.assumeIsolated({ !PanelLateral.shared.cerrandoTodo && PanelLateral.shared.pila.count > 1 }) {
                MainActor.assumeIsolated { PanelLateral.shared.atras() }
                completion?()
                return
            }
            super.dismiss(animated: flag, completion: completion)
        }
    }

    func makeUIViewController(context: Context) -> Ancla { Ancla() }
    func updateUIViewController(_ vc: Ancla, context: Context) {}
}

/// El destino de una ruta (el mismo de la pila de cada sección; el panel lo usa como raíz).
struct DestinoRuta: View {
    @Environment(Casa.self) private var casa
    let r: Ruta

    var body: some View {
        switch r {
        // Docker (1.5.0): la vista web «docker» se abre como la gestión nativa; sus gráficos, por «docker-graficos»
        case .vista(let k): if k == "docker" { DockerView() } else { VistaGenerica(clave: k) }
        case .popup(let h): PopupGenerico(hash: h)
        case .nativa(let k):
            switch k {
            case "auto": AutoView()
            case "docker": DockerView()
            case "docker-graficos": VistaGenerica(clave: "docker")
            default: ClimaView()
            }
        case .pieza(let id): if let p = casa.manifiesto?.piezas.first(where: { $0.id == id }) { PiezaView(pieza: p) }
        }
    }
}

// MARK: - Mosaico

struct AnchoCompletoPublico: LayoutValueKey { static let defaultValue = false }
private typealias AnchoCompletoKey = AnchoCompletoPublico
extension View {
    /// En el Mosaico, ocupa todas las columnas (selectores, encabezados). En un VStack no hace nada.
    func anchoCompleto() -> some View { layoutValue(key: AnchoCompletoKey.self, value: true) }
}

/// Secciones en columnas (cada una a la columna más corta), con un ancho mínimo por columna; las marcadas con
/// `anchoCompleto()` cruzan todas. Lo que no ocupa alto no suma espacio.
struct Mosaico: Layout {
    var espacio: CGFloat = 16
    var anchoMin: CGFloat = 360
    var maxColumnas = 3

    private func columnas(_ ancho: CGFloat) -> Int {
        max(1, min(maxColumnas, Int((ancho + espacio) / (anchoMin + espacio))))
    }

    private func ubicar(_ ancho: CGFloat, _ subs: Subviews) -> (marcos: [CGRect], alto: CGFloat) {
        let n = columnas(ancho)
        let cw = (ancho - espacio * CGFloat(n - 1)) / CGFloat(n)
        var altos = Array(repeating: CGFloat(0), count: n)
        var marcos: [CGRect] = []
        for s in subs {
            if s[AnchoCompletoKey.self] {
                let y = altos.max() ?? 0
                let h = s.sizeThatFits(ProposedViewSize(width: ancho, height: nil)).height
                marcos.append(CGRect(x: 0, y: y, width: ancho, height: h))
                if h > 0 { altos = Array(repeating: y + h + espacio, count: n) }
            } else {
                let i = altos.indices.min { altos[$0] < altos[$1] } ?? 0
                let h = s.sizeThatFits(ProposedViewSize(width: cw, height: nil)).height
                marcos.append(CGRect(x: CGFloat(i) * (cw + espacio), y: altos[i], width: cw, height: h))
                if h > 0 { altos[i] += h + espacio }
            }
        }
        return (marcos, max(0, (altos.max() ?? 0) - espacio))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 1000
        return CGSize(width: w, height: ubicar(w, subviews).alto)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (marcos, _) = ubicar(b.width, subviews)
        for (s, m) in zip(subviews, marcos) {
            s.place(at: CGPoint(x: b.minX + m.minX, y: b.minY + m.minY), proposal: ProposedViewSize(width: m.width, height: m.height))
        }
    }
}

/// VStack(alignment: .leading) en el iPhone; Mosaico en la pared.
struct Columnas<C: View>: View {
    var espacio: CGFloat = 16
    var anchoMin: CGFloat = 360
    @ViewBuilder let contenido: () -> C

    var body: some View {
        let l: AnyLayout = Pared.activo ? AnyLayout(Mosaico(espacio: espacio, anchoMin: anchoMin))
                                        : AnyLayout(VStackLayout(alignment: .leading, spacing: espacio))
        l { contenido() }
    }
}

/// Columnas de una grilla de fichas: las del iPhone, o en la pared tantas como quepan con el ancho de ficha del iPhone.
enum Grilla {
    static func cols(_ n: Int, espacio: CGFloat = 10, minimo: CGFloat? = nil) -> [GridItem] {
        if Pared.activo {
            return [GridItem(.adaptive(minimum: minimo ?? (n >= 3 ? 112 : 170)), spacing: espacio)]
        }
        return Array(repeating: GridItem(.flexible(), spacing: espacio), count: n)
    }
}
