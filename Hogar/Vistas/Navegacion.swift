import SwiftUI

/// Barra inferior (2026-10-22, pedido del dueño): una fila de 5 botones iguales — Luces · Clima · Wallbox · Energía+ ·
/// Más —; «Más» abre una hoja con el resto de las secciones (Inicio, Piezas, Energía, Homelab/NOC, Seguridad, Cámaras,
/// Ajustes…). Cada sección conserva su navegación al ir y volver.
struct Destino: Identifiable, Hashable {
    let id: String
    let nombre: String
    let icono: String
}

struct Pestanas: View {
    @Environment(Casa.self) private var casa
    @State private var actual = ProcessInfo.processInfo.environment["HOGAR_VISTA"].flatMap { $0.isEmpty ? nil : $0 }
        ?? ProcessInfo.processInfo.environment["HOGAR_TAB"] ?? "inicio"
    @State private var mas = ProcessInfo.processInfo.environment["HOGAR_CAJON"] == "1"   // DEBUG: capturas
    @State private var ajustes = false

    /// La fila: Luces · Clima · Wallbox (Seguridad donde no hay wallbox) · Energía+ · Más
    private var barra: [Destino] {
        [Destino(id: "luces", nombre: "Luces", icono: "mdi:lightbulb-group"),
         Destino(id: "clima", nombre: "Clima", icono: "mdi:home-thermometer-outline"),
         casa.manifiesto?.ahora?.wallbox != nil ? Destino(id: "wallbox", nombre: "Wallbox", icono: "mdi:ev-station")
                                               : Destino(id: "seguridad", nombre: "Seguridad", icono: "mdi:shield-home"),
         casa.vistas["energia-plus"] != nil ? Destino(id: "energia-plus", nombre: "Energía+", icono: "mdi:lightning-bolt-circle")
                                            : Destino(id: "energia", nombre: "Energía", icono: "mdi:lightning-bolt")]
    }

    /// Lo que se mantiene vivo (con su pila de navegación): el inicio y lo de la barra
    private var vivas: [String] { ["inicio"] + barra.map(\.id) }

    private var resto: [Destino] {
        let enBarra = Set(barra.map(\.id))
        let todas = [Destino(id: "inicio", nombre: "Inicio", icono: "mdi:home-variant"),
                     Destino(id: "habitaciones", nombre: "Piezas", icono: "mdi:floor-plan"),
                     Destino(id: "energia", nombre: "Energía", icono: "mdi:lightning-bolt"),
                     Destino(id: "homelab", nombre: "Homelab", icono: "mdi:server"),
                     Destino(id: "noc", nombre: "NOC · red", icono: "mdi:server-network"),
                     Destino(id: "seguridad", nombre: "Seguridad", icono: "mdi:shield-home"),
                     Destino(id: "camaras", nombre: "Cámaras", icono: "mdi:cctv"),
                     Destino(id: "musica", nombre: "Música", icono: "mdi:speaker"),
                     Destino(id: "actividad", nombre: "Actividad", icono: "mdi:timeline-clock-outline"),
                     Destino(id: "movimiento", nombre: "Movimiento", icono: "mdi:motion-sensor"),
                     Destino(id: "baterias", nombre: "Baterías", icono: "mdi:battery-50"),
                     Destino(id: "docker", nombre: "Docker", icono: "mdi:docker"),
                     Destino(id: "homelab-nas", nombre: "NAS", icono: "mdi:nas"),
                     Destino(id: "homelab-ms01", nombre: "MS-01", icono: "mdi:server"),
                     Destino(id: "homelab-haos", nombre: "Home Assistant", icono: "mdi:home-assistant"),
                     Destino(id: "ajustes", nombre: "Ajustes", icono: "mdi:cog-outline")]
        // sin lo que ya está en la barra ni las vistas del web que este sitio no tiene (Marbella: sin NAS ni Docker)
        return todas.filter { !enBarra.contains($0.id) && (!Self.esWeb($0.id) || casa.vistas[$0.id] != nil) }
    }

    static func esWeb(_ id: String) -> Bool { ["energia-plus", "noc", "docker"].contains(id) || id.hasPrefix("homelab-") }

    var body: some View {
        ZStack {
            ForEach(vivas, id: \.self) { id in
                PestanaNav { raiz(id) }
                    .opacity(actual == id ? 1 : 0)
                    .allowsHitTesting(actual == id)
            }
            if !vivas.contains(actual) {
                PestanaNav { raiz(actual) }.id(actual)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { fila }
        .sheet(isPresented: $mas) { hojaMas.presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
        .sheet(isPresented: $ajustes) { AjustesView() }
    }

    @ViewBuilder private func raiz(_ id: String) -> some View {
        switch id {
        case "inicio": InicioView()
        case "habitaciones": HabitacionesView()
        case "energia": EnergiaTab()
        case "homelab": HomelabTab()
        case "seguridad": SeguridadView()
        case "luces": LucesView()
        case "clima": ClimaView()
        case "camaras": CamarasView()
        case "musica": MusicaView()
        case "actividad": ActividadView()
        case "movimiento": MovimientoView()
        case "baterias": BateriasView()
        case "wallbox": ScrollView { WallboxPanel().padding() }.navigationTitle("Wallbox")
        default: VistaGenerica(clave: id)
        }
    }

    /// Fila de 5 botones del mismo ancho.
    private var fila: some View {
        HStack(spacing: 0) {
            ForEach(barra) { d in boton(d, activo: actual == d.id) { actual = d.id } }
            boton(Destino(id: "mas", nombre: "Más", icono: "mdi:dots-grid"), activo: !vivas.contains(actual) || actual == "inicio") { mas = true }
        }
        .padding(.top, 8)
        .padding(.horizontal, 6)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.10), radius: 10, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
        .sensoryFeedback(.selection, trigger: actual)
    }

    private func boton(_ d: Destino, activo: Bool, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            VStack(spacing: 3) {
                Icono(nombre: d.icono, tam: 22)
                    .frame(width: 46, height: 30)
                    .background(activo ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                Text(d.nombre).font(.system(size: 10.5, weight: activo ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(activo ? Color.accentColor : .primary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Hoja «Más»: el resto de las secciones en grilla.
    private var hojaMas: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 16) {
                    ForEach(resto) { d in
                        Button {
                            mas = false
                            if d.id == "ajustes" { ajustes = true } else { actual = d.id }
                        } label: {
                            VStack(spacing: 6) {
                                Icono(nombre: d.icono, tam: 24)
                                    .frame(width: 54, height: 54)
                                    .background(actual == d.id ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10),
                                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                Text(d.nombre).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(actual == d.id ? Color.accentColor : .primary)
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationTitle(casa.sitio.nombre)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Todas las cámaras (del sitio y de las piezas) en grilla.
struct CamarasView: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(casa.manifiesto?.camarasTodas ?? [], id: \.e) { Camara(nombre: $0.n, entidad: $0.e) }
            }
            .padding()
        }
        .navigationTitle("Cámaras")
    }
}
