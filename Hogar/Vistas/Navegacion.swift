import SwiftUI

/// Menú inferior (orden del dueño, 2026-10-23):
///   fila 1, siempre visible: Inicio · Piezas · Luces · Energía · Homelab
///   fila 2, al deslizar hacia arriba (o tocar la manija): Seguridad · Clima · Wallbox · NOC · Más
/// «Más» abre una hoja con el resto (Energía+, Cámaras, Música, Actividad, Movimiento, Baterías, Docker, NAS, MS-01, HA,
/// Ajustes). Cada sección conserva su navegación al ir y volver.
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
    @State private var mas = false
    @State private var ajustes = false
    @State private var visitadas: Set<String> = []
    @State private var altoMenu: CGFloat = 0
    @State private var arriba: [String: Int] = [:]   // toques a la pestaña ya activa (volver arriba)

    // Luces en el 3.er lugar y Seguridad a la fila 2 (2026-10-23, pedido del dueño)
    static let fila1 = [Destino(id: "inicio", nombre: "Inicio", icono: "mdi:home-variant"),
                        Destino(id: "habitaciones", nombre: "Piezas", icono: "mdi:floor-plan"),
                        Destino(id: "luces", nombre: "Luces", icono: "mdi:lightbulb-group"),
                        Destino(id: "energia", nombre: "Energía", icono: "mdi:lightning-bolt"),
                        Destino(id: "homelab", nombre: "Homelab", icono: "mdi:server")]

    /// Fila 2: Seguridad · Clima · Wallbox · NOC (+ el botón Más). Sin wallbox (Marbella), Cámaras en su lugar.
    /// NOC reemplazó a Energía+ (2026-10-23, pedido del dueño): Energía+ sigue en Energía → «Total» y en «Más».
    private var fila2: [Destino] {
        [Destino(id: "seguridad", nombre: "Seguridad", icono: "mdi:shield-home"),
         Destino(id: "clima", nombre: "Clima", icono: "mdi:home-thermometer-outline"),
         // Auto (2026-10-29) en lugar de Wallbox para quien lo ve: el panel del wallbox va dentro de Auto
         casa.auto != nil ? Destino(id: "auto", nombre: "Auto", icono: "mdi:car-electric")
         : casa.manifiesto?.ahora?.wallbox != nil ? Destino(id: "wallbox", nombre: "Wallbox", icono: "mdi:ev-station")
                                                 : Destino(id: "camaras", nombre: "Cámaras", icono: "mdi:cctv"),
         Destino(id: "noc", nombre: "NOC", icono: "mdi:server-network")]
    }

    /// Lo que se mantiene vivo (con su pila de navegación): las dos filas
    private var vivas: [String] { Self.fila1.map(\.id) + fila2.map(\.id) }

    private var resto: [Destino] {
        let todas = [Destino(id: "energia-plus", nombre: "Energía+", icono: "mdi:lightning-bolt-circle"),
                     Destino(id: "noc", nombre: "NOC · red", icono: "mdi:server-network"),
                     Destino(id: "camaras", nombre: "Cámaras", icono: "mdi:cctv"),
                     Destino(id: "wallbox", nombre: "Wallbox", icono: "mdi:ev-station"),
                     Destino(id: "musica", nombre: "Música", icono: "mdi:speaker"),
                     Destino(id: "actividad", nombre: "Actividad", icono: "mdi:timeline-clock-outline"),
                     Destino(id: "movimiento", nombre: "Movimiento", icono: "mdi:motion-sensor"),
                     Destino(id: "baterias", nombre: "Baterías", icono: "mdi:battery-50"),
                     Destino(id: "docker", nombre: "Docker", icono: "mdi:docker"),
                     Destino(id: "homelab-nas", nombre: "NAS", icono: "mdi:nas"),
                     Destino(id: "homelab-ms01", nombre: "MS-01", icono: "mdi:server"),
                     Destino(id: "homelab-haos", nombre: "Home Assistant", icono: "mdi:home-assistant"),
                     Destino(id: "ajustes", nombre: "Ajustes", icono: "mdi:cog-outline")]
        let enFilas = Set(vivas)
        // sin lo que ya está en las filas ni las vistas del web que este sitio no tiene (Marbella: sin NAS ni Docker)
        return todas.filter { !enFilas.contains($0.id) && (!Self.esWeb($0.id) || casa.vistas[$0.id] != nil)
                              && ($0.id != "wallbox" || casa.manifiesto?.ahora?.wallbox != nil) }
    }

    static func esWeb(_ id: String) -> Bool { ["energia-plus", "noc", "docker"].contains(id) || id.hasPrefix("homelab-") }

    var body: some View {
        ZStack {
            // se crean recién al abrirlas y desde ahí conservan su navegación (antes se creaban todas al arrancar:
            // Energía+ y sus ~75 gráficos cargaban aunque nadie las abriera, y una que se colgara colgaba el arranque)
            ForEach(vivas.filter { visitadas.contains($0) }, id: \.self) { id in
                PestanaNav { raiz(id) }
                    .environment(\.pestanaId, id)
                    .environment(\.volverArriba, arriba[id] ?? 0)
                    .opacity(actual == id ? 1 : 0)
                    .allowsHitTesting(actual == id)
            }
            if !vivas.contains(actual) {
                PestanaNav { raiz(actual) }.environment(\.pestanaId, actual).environment(\.volverArriba, arriba[actual] ?? 0).id(actual)
            }
            if abierto {
                Color.black.opacity(0.2).ignoresSafeArea()
                    .onTapGesture { withAnimation(.spring(duration: 0.35)) { abierto = false } }
            }
        }
        .environment(\.altoMenu, altoMenu)
        .safeAreaInset(edge: .bottom, spacing: 0) { cajon }
        .onChange(of: actual, initial: true) { _, a in visitadas.insert(a); Actividad.shared.pestana = a; Desplazamiento.acotarLuego() }
        .onChange(of: casa.sitio, initial: true) { _, s in Diseno.shared.cargar(s.id) }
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
        case "auto": AutoView()
        default:
            if id.hasPrefix("#") { PopupGenerico(hash: id) } else { VistaGenerica(clave: id) }
        }
    }

    private var cajon: some View {
        VStack(spacing: 8) {
            Capsule().fill(.secondary.opacity(0.5)).frame(width: 38, height: 5).padding(.top, 8)
                .frame(maxWidth: .infinity).contentShape(Rectangle())
                .onTapGesture { withAnimation(.spring(duration: 0.35)) { abierto.toggle() } }
            HStack(spacing: 0) {
                ForEach(Self.fila1) { d in boton(d, activo: actual == d.id) { ir(d.id) } }
            }
            if abierto {
                HStack(spacing: 0) {
                    ForEach(fila2) { d in boton(d, activo: actual == d.id) { ir(d.id) } }
                    boton(Destino(id: "mas", nombre: "Más", icono: "mdi:dots-grid"), activo: !vivas.contains(actual)) { mas = true }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
        // alto del menú cerrado (sin la zona del indicador de inicio): margen inferior de todas las pantallas
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { h in if !abierto { altoMenu = h } }
        .offset(y: max(-30, min(60, arrastre)))
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.10), radius: 10, y: -2)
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
        .sensoryFeedback(.selection, trigger: actual)
    }

    private func ir(_ id: String) {
        if actual == id { arriba[id, default: 0] += 1 }   // segundo toque (o doble toque) = raíz y arriba
        actual = id
        withAnimation(.spring(duration: 0.35)) { abierto = false }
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
                            if d.id == "ajustes" { ajustes = true } else { ir(d.id) }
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
