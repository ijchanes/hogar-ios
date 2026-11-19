import SwiftUI
import UIKit

/// Etiquetas del registro de HA que usa el Hogar web (`www/hogar-detalle.js`). Los `label_id` los arma HA desde el nombre.
enum Etiqueta {
    static let favorito = "favorito"
    static let siempre = "siempre_encendido"
    static let critico = "critico_confirmar"
    static let oculto = "oculto_en_ui"
}

extension Casa {
    func esFavorito(_ id: String) -> Bool { tiene(id, etiqueta: Etiqueta.favorito) }
    func esSiempre(_ id: String) -> Bool { tiene(id, etiqueta: Etiqueta.siempre) }
    /// Crítico: la etiqueta o, como en el web, los relés de tablero por nombre.
    func esCritico(_ id: String) -> Bool {
        tiene(id, etiqueta: Etiqueta.critico) || id.range(of: #"shelly.*4pm|breaker|tablero|diferencial|termico|rack|servidor"#,
                                                         options: [.regularExpression, .caseInsensitive]) != nil
    }
    func alternarFavorito(_ id: String) async {
        await alternar(id, etiqueta: Etiqueta.favorito, nombre: "Favorito", icono: "mdi:star", color: "amber")
    }
}

extension View {
    /// Mantener apretado = menú contextual del Hogar web (#16): detalle, ★ Favoritos, renombrar, ícono, habitación,
    /// Siempre encendido / Crítico (interruptores) y esconder.
    func menuEntidad(_ id: String?) -> some View {
        modifier(MenuEntidadMod(id: id))
    }

    /// «Esconder de la interfaz» (etiqueta Oculto en UI): no se dibuja. Se vuelve a mostrar en Ajustes → Escondidos.
    func ocultable(_ id: String?) -> some View {
        modifier(Ocultable(id: id))
    }
}

private struct Ocultable: ViewModifier {
    @Environment(Casa.self) private var casa
    let id: String?

    func body(content: Content) -> some View {
        if let id, casa.tiene(id, etiqueta: Etiqueta.oculto) { EmptyView() } else { content }
    }
}

private struct MenuEntidadMod: ViewModifier {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav: Navegador?
    let id: String?

    func body(content: Content) -> some View {
        if let id, id.contains("."), !id.hasPrefix("input_number.hogar_orden_") {
            content.contextMenu { menu(id) }
        } else {
            content
        }
    }

    @ViewBuilder private func menu(_ id: String) -> some View {
        let e = casa.e(id)
        let dom = id.split(separator: ".").first.map(String.init) ?? ""
        Section(e?.nombre ?? id) {
            Button { abrir(id) } label: { Label("Abrir control / detalle", systemImage: "arrow.up.forward.app") }
            let fav = casa.esFavorito(id)
            Button { Task { await casa.alternarFavorito(id) } } label: {
                Label(fav ? "Quitar de Favoritos" : "Agregar a Favoritos", systemImage: fav ? "star.slash" : "star")
            }
        }
        Section {
            Button { Presentador.renombrar(casa, id) } label: { Label("Renombrar", systemImage: "pencil") }
            Button { Presentador.hoja(casa) { SelectorIcono(entidad: id) } } label: { Label("Cambiar ícono", systemImage: "paintpalette") }
            Button { Presentador.hoja(casa) { SelectorArea(entidad: id) } } label: { Label("Mover de habitación", systemImage: "mappin.and.ellipse") }
        }
        if dom == "switch" {
            Section {
                let si = casa.esSiempre(id), cr = casa.tiene(id, etiqueta: Etiqueta.critico)
                Button { Task { await casa.alternar(id, etiqueta: Etiqueta.siempre, nombre: "Siempre encendido", icono: "mdi:lock", color: "blue") } } label: {
                    Label(si ? "Siempre encendido: activo" : "Modo Siempre encendido", systemImage: si ? "lock.fill" : "lock.open")
                }
                Button { Task { await casa.alternar(id, etiqueta: Etiqueta.critico, nombre: "Crítico (confirmar)", icono: "mdi:alert", color: "orange") } } label: {
                    Label(cr ? "Interruptor crítico: activo" : "Interruptor crítico (confirmar)", systemImage: cr ? "exclamationmark.triangle.fill" : "exclamationmark.triangle")
                }
            }
        }
        Section {
            let oc = casa.tiene(id, etiqueta: Etiqueta.oculto)
            Button(role: oc ? nil : .destructive) {
                Task { await casa.alternar(id, etiqueta: Etiqueta.oculto, nombre: "Oculto en UI", icono: "mdi:eye-off", color: "grey") }
            } label: { Label(oc ? "Mostrar en la interfaz" : "Esconder de la interfaz", systemImage: oc ? "eye" : "eye.slash") }
        }
    }

    private func abrir(_ id: String) {
        if let nav { nav.entidad = id } else { Presentador.hoja(casa) { DetalleEntidad(entidad: id) } }
    }
}

/// Alertas y hojas presentadas desde UIKit sobre lo que esté arriba (también sobre otra hoja abierta): el menú contextual
/// se usa dentro de hojas, pop-ups y vistas, y un `.alert` en la raíz no se ve si hay una hoja encima.
@MainActor
enum Presentador {
    static func arriba() -> UIViewController? {
        let raiz = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        var vc = raiz
        while let p = vc?.presentedViewController, !p.isBeingDismissed { vc = p }
        return vc
    }

    static func hoja<V: View>(_ casa: Casa, @ViewBuilder _ v: () -> V) {
        // modo pared (0.77): en el panel lateral derecho, con lo de la izquierda a la vista
        if PanelLateral.posible { PanelLateral.shared.mostrar(AnyView(v().environment(casa).hojaOpaca())); return }
        // fondo sólido (2026-11-16, pedido del dueño: a media altura el vidrio de iOS 26 dejaba los gráficos sobre gris)
        let h = UIHostingController(rootView: v().environment(casa).hojaOpaca())
        h.view.backgroundColor = .systemGroupedBackground
        if let s = h.sheetPresentationController { s.detents = [.medium(), .large()]; s.prefersGrabberVisible = true }
        arriba()?.present(h, animated: true)
    }

    static func confirmar(_ titulo: String, _ mensaje: String, boton: String, accion: @escaping () -> Void) {
        let a = UIAlertController(title: titulo, message: mensaje, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        a.addAction(UIAlertAction(title: boton, style: .destructive) { _ in accion() })
        arriba()?.present(a, animated: true)
    }

    static func aviso(_ titulo: String, _ mensaje: String) {
        let a = UIAlertController(title: titulo, message: mensaje, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        arriba()?.present(a, animated: true)
    }

    static func renombrar(_ casa: Casa, _ id: String) {
        let a = UIAlertController(title: "Renombrar", message: id, preferredStyle: .alert)
        a.addTextField { t in
            t.text = casa.e(id)?.nombre ?? casa.registro[id]?.nombre
            t.clearButtonMode = .whileEditing
            t.autocapitalizationType = .sentences
        }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        if casa.registro[id]?.nombre != nil {
            a.addAction(UIAlertAction(title: "Nombre original", style: .default) { _ in
                Task { await casa.actualizarRegistro(id, ["name": NSNull()]) }
            })
        }
        a.addAction(UIAlertAction(title: "Guardar", style: .default) { _ in
            let nuevo = a.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            if !nuevo.isEmpty { Task { await casa.actualizarRegistro(id, ["name": nuevo]) } }
        })
        arriba()?.present(a, animated: true)
    }
}

/// Selector de íconos del web (`ICONOS_CAT` de hogar-detalle.js) + volver al de la integración.
struct SelectorIcono: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String

    static let categorias: [(String, [String])] = [
        ("Luces", ["mdi:lightbulb", "mdi:lightbulb-on", "mdi:ceiling-light", "mdi:floor-lamp", "mdi:desk-lamp", "mdi:lamp", "mdi:led-strip-variant", "mdi:wall-sconce-flat", "mdi:chandelier", "mdi:track-light", "mdi:outdoor-lamp", "mdi:coach-lamp"]),
        ("Habitaciones", ["mdi:sofa", "mdi:bed-king-outline", "mdi:bed-outline", "mdi:silverware-fork-knife", "mdi:stove", "mdi:shower", "mdi:toilet", "mdi:desk", "mdi:washing-machine", "mdi:flower-tulip-outline", "mdi:grill", "mdi:stairs", "mdi:door-open", "mdi:garage-variant", "mdi:home-outline"]),
        ("Clima y Aire", ["mdi:thermostat", "mdi:radiator", "mdi:snowflake", "mdi:fire", "mdi:fan", "mdi:air-humidifier", "mdi:air-purifier", "mdi:water-percent", "mdi:molecule-co2", "mdi:weather-sunny"]),
        ("Energía y Switches", ["mdi:power-plug", "mdi:power-socket-eu", "mdi:toggle-switch", "mdi:flash", "mdi:lightning-bolt", "mdi:ev-station", "mdi:car-electric", "mdi:solar-power", "mdi:battery-charging", "mdi:gauge"]),
        ("Media y Electro", ["mdi:television", "mdi:speaker", "mdi:cast", "mdi:robot-vacuum", "mdi:coffee-maker", "mdi:fridge-outline", "mdi:dishwasher", "mdi:microwave", "mdi:tumble-dryer", "mdi:water-boiler"]),
        ("Seguridad y Red", ["mdi:lock", "mdi:shield-home", "mdi:cctv", "mdi:motion-sensor", "mdi:door-closed-lock", "mdi:window-closed-variant", "mdi:wifi", "mdi:router-wireless", "mdi:server-network", "mdi:nas"]),
    ]

    var body: some View {
        let actual = casa.e(entidad)?.texto("icon")
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Self.categorias, id: \.0) { cat, iconos in
                        Text(cat).font(.subheadline.weight(.semibold))
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                            ForEach(iconos, id: \.self) { i in
                                Button {
                                    Task { await casa.actualizarRegistro(entidad, ["icon": i]) }
                                    cerrar()
                                } label: {
                                    Icono(nombre: i, tam: 22)
                                        .foregroundStyle(i == actual ? Color.white : Color.primary)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(i == actual ? AnyShapeStyle(Color.hogar("blue")) : AnyShapeStyle(.quaternary),
                                                    in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.tocable)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Cambiar ícono")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Original") {
                        Task { await casa.actualizarRegistro(entidad, ["icon": NSNull()]) }
                        cerrar()
                    }
                }
            }
        }
    }
}

/// Mover la entidad a otra área de HA (cambia la pieza donde aparece y su consumo).
struct SelectorArea: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String

    var body: some View {
        let actual = casa.area(entidad)
        NavigationStack {
            List {
                ForEach(casa.areasHA, id: \.id) { a in
                    Button {
                        Task { await casa.actualizarRegistro(entidad, ["area_id": a.id]) }
                        cerrar()
                    } label: {
                        HStack {
                            Text(a.nombre).foregroundStyle(.primary)
                            Spacer()
                            if a.id == actual { Image(systemName: "checkmark").foregroundStyle(Color.hogar("blue")) }
                        }
                    }
                }
            }
            .overlay { if casa.areasHA.isEmpty { ProgressView() } }
            .navigationTitle("Mover de habitación")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } } }
            .task { await casa.cargarRegistro() }
        }
    }
}
