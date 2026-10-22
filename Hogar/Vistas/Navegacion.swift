import SwiftUI

/// Menú inferior desplegable (2026-10-22, pedido del dueño: «no una TabBar fija»): colapsado muestra los 5 accesos
/// principales; deslizando hacia arriba (o tocando la manija) despliega la grilla con todas las secciones, como el menú
/// del Hogar web. Cada sección principal conserva su navegación al cambiar de una a otra.
struct Destino: Identifiable, Hashable {
    let id: String
    let nombre: String
    let icono: String
}

struct Pestanas: View {
    @Environment(Casa.self) private var casa
    @State private var actual = ProcessInfo.processInfo.environment["HOGAR_VISTA"].flatMap { $0.isEmpty ? nil : $0 }
        ?? ProcessInfo.processInfo.environment["HOGAR_TAB"] ?? "inicio"
    @State private var abierto = ProcessInfo.processInfo.environment["HOGAR_CAJON"] == "1"   // DEBUG: capturas
    @State private var arrastre: CGFloat = 0
    @State private var ajustes = false

    static let principales = [Destino(id: "inicio", nombre: "Inicio", icono: "mdi:home-variant"),
                              Destino(id: "habitaciones", nombre: "Piezas", icono: "mdi:floor-plan"),
                              Destino(id: "energia", nombre: "Energía", icono: "mdi:lightning-bolt"),
                              Destino(id: "homelab", nombre: "Homelab", icono: "mdi:server"),
                              Destino(id: "seguridad", nombre: "Seguridad", icono: "mdi:shield-home")]

    private var secundarias: [Destino] {
        var s = [Destino(id: "luces", nombre: "Luces", icono: "mdi:lightbulb-group"),
                 Destino(id: "clima", nombre: "Clima", icono: "mdi:home-thermometer-outline"),
                 Destino(id: "aire", nombre: "Aire", icono: "mdi:air-filter"),
                 Destino(id: "camaras", nombre: "Cámaras", icono: "mdi:cctv"),
                 Destino(id: "musica", nombre: "Música", icono: "mdi:speaker"),
                 Destino(id: "actividad", nombre: "Actividad", icono: "mdi:timeline-clock-outline"),
                 Destino(id: "movimiento", nombre: "Movimiento", icono: "mdi:motion-sensor"),
                 Destino(id: "baterias", nombre: "Baterías", icono: "mdi:battery-50")]
        if casa.manifiesto?.ahora?.wallbox != nil { s.append(Destino(id: "wallbox", nombre: "Wallbox", icono: "mdi:ev-station")) }
        s += [Destino(id: "energia-plus", nombre: "Energía+", icono: "mdi:lightning-bolt-circle"),
              Destino(id: "noc", nombre: "NOC · red", icono: "mdi:server-network"),
              Destino(id: "docker", nombre: "Docker", icono: "mdi:docker"),
              Destino(id: "homelab-nas", nombre: "NAS", icono: "mdi:nas"),
              Destino(id: "homelab-ms01", nombre: "MS-01", icono: "mdi:server"),
              Destino(id: "homelab-haos", nombre: "Home Assistant", icono: "mdi:home-assistant")]
        // las vistas del web que no existen en este sitio (Marbella no tiene NAS ni Docker) no aparecen
        return s.filter { x in !Self.esWeb(x.id) || casa.vistas[x.id] != nil } + [Destino(id: "ajustes", nombre: "Ajustes", icono: "mdi:cog-outline")]
    }

    static func esWeb(_ id: String) -> Bool { ["aire", "energia-plus", "noc", "docker"].contains(id) || id.hasPrefix("homelab-") }

    var body: some View {
        ZStack {
            // las 5 principales viven siempre (conservan su pila de navegación); la secundaria se recrea
            ForEach(Self.principales) { s in
                PestanaNav { raiz(s.id) }
                    .opacity(actual == s.id ? 1 : 0)
                    .allowsHitTesting(actual == s.id)
            }
            if !Self.principales.contains(where: { $0.id == actual }) {
                PestanaNav { raiz(actual) }.id(actual)
            }
            if abierto {
                Color.black.opacity(0.25).ignoresSafeArea()
                    .onTapGesture { withAnimation(.spring(duration: 0.35)) { abierto = false } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { cajon }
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

    private var cajon: some View {
        VStack(spacing: 10) {
            Capsule().fill(.secondary.opacity(0.5)).frame(width: 38, height: 5).padding(.top, 8)
                .onTapGesture { withAnimation(.spring(duration: 0.35)) { abierto.toggle() } }
            HStack(spacing: 0) {
                ForEach(Self.principales) { s in boton(s, grande: true) }
            }
            if abierto {
                Divider().padding(.horizontal)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 14) {
                    ForEach(secundarias) { s in boton(s, grande: false) }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity)
        .offset(y: max(-30, min(60, arrastre)))
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.12), radius: 12, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { arrastre = $0.translation.height * 0.35 }
                .onEnded { g in
                    withAnimation(.spring(duration: 0.35)) {
                        if g.translation.height < -30 || g.predictedEndTranslation.height < -80 { abierto = true }
                        if g.translation.height > 30 || g.predictedEndTranslation.height > 80 { abierto = false }
                        arrastre = 0
                    }
                }
        )
        .sensoryFeedback(.selection, trigger: abierto)
    }

    private func boton(_ s: Destino, grande: Bool) -> some View {
        let sel = actual == s.id
        return Button {
            if s.id == "ajustes" { ajustes = true } else { actual = s.id }
            withAnimation(.spring(duration: 0.35)) { abierto = false }
        } label: {
            VStack(spacing: 3) {
                Icono(nombre: s.icono, tam: grande ? 23 : 21)
                    .frame(width: grande ? 44 : 46, height: grande ? 30 : 40)
                    .background(sel ? Color.accentColor.opacity(0.15) : (grande ? .clear : Color.secondary.opacity(0.1)),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(s.nombre).font(.system(size: grande ? 10.5 : 11, weight: sel ? .semibold : .regular)).lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(sel ? Color.accentColor : .primary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
