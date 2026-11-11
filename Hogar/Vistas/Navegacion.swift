import SwiftUI

/// Menú inferior: fila 1 siempre visible y fila 2 al deslizar hacia arriba (o tocar la manija), + «Más» con el resto y
/// Ajustes. Desde 2026-10-30 el orden y qué va en cada fila lo elige cada persona (`Cajon`, Ajustes → Menú); el menú
/// original del dueño quedó como valor por defecto. Cada sección conserva su navegación al ir y volver.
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
    @State private var editarMenu = false   // DEBUG: HOGAR_MENU=1 lo abre (capturas del editor)
    @State private var visitadas: Set<String> = []
    @State private var altoMenu: CGFloat = 0
    @State private var arriba: [String: Int] = [:]   // toques a la pestaña ya activa (volver arriba)

    @AppStorage("liquidGlass") private var liquidGlass = true
    @Environment(\.colorScheme) private var colorScheme

    private var cajonActual: (fila1: [Destino], fila2: [Destino], mas: [Destino]) { Cajon.shared.efectivo(casa) }
    private var fila1: [Destino] { cajonActual.fila1 }
    private var fila2: [Destino] { cajonActual.fila2 }

    /// Lo que se mantiene vivo (con su pila de navegación): las dos filas
    private var vivas: [String] { fila1.map(\.id) + fila2.map(\.id) }

    /// Hoja «Más»: lo que no está en las filas ni oculto, y Ajustes al final
    private var resto: [Destino] { cajonActual.mas + [Destino(id: "ajustes", nombre: "Ajustes", icono: "mdi:cog-outline")] }

    static func esWeb(_ id: String) -> Bool { ["energia-plus", "noc", "docker"].contains(id) || id.hasPrefix("homelab-") }

    var body: some View {
        ZStack {
            if liquidGlass {
                FondoAmbiental()
            }
            // se crean recién al abrirlas y desde ahí conservan su navegación (antes se creaban todas al arrancar:
            // Energía+ y sus ~75 gráficos cargaban aunque nadie las abriera, y una que se colgara colgaba el arranque)
            ForEach(vivas.filter { visitadas.contains($0) }, id: \.self) { id in
                PestanaNav { Self.pantalla(id) }
                    .environment(\.pestanaId, id)
                    .environment(\.volverArriba, arriba[id] ?? 0)
                    .opacity(actual == id ? 1 : 0)
                    .allowsHitTesting(actual == id)
            }
            if !vivas.contains(actual) {
                PestanaNav { Self.pantalla(actual) }.environment(\.pestanaId, actual).environment(\.volverArriba, arriba[actual] ?? 0).id(actual)
            }
            if abierto {
                Color.black.opacity(0.2).ignoresSafeArea()
                    .onTapGesture { withAnimation(.spring(duration: 0.35)) { abierto = false } }
            }
        }
        .environment(\.altoMenu, altoMenu)
        .safeAreaInset(edge: .bottom, spacing: 0) { cajon }
        .onChange(of: actual, initial: true) { _, a in visitadas.insert(a); Actividad.shared.pestana = a; Desplazamiento.acotarLuego() }
        .onChange(of: casa.sitio, initial: true) { _, s in Diseno.shared.cargar(s.id); Cajon.shared.cargar(s.id) }
        .sheet(isPresented: $mas) { hojaMas.presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
        .sheet(isPresented: $ajustes) { AjustesView() }
        .sheet(isPresented: $editarMenu) { NavigationStack { EditarCajonView() } }
        .task {   // una hoja marcada al arrancar no se presenta: abrirla después
            if ProcessInfo.processInfo.environment["HOGAR_MENU"] == "1" { try? await Task.sleep(for: .seconds(3)); editarMenu = true }
        }
    }

    /// La pantalla raíz de cada sección (también la usa el menú lateral del modo pared)
    @ViewBuilder static func pantalla(_ id: String) -> some View {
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
            Capsule()
                .fill(.secondary.opacity(liquidGlass ? 0.35 : 0.5))
                .frame(width: 38, height: 5)
                .overlay {
                    if liquidGlass {
                        Capsule().stroke(Color.white.opacity(0.3), lineWidth: 0.5)
                    }
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity).contentShape(Rectangle())
                .onTapGesture { withAnimation(.spring(duration: 0.35)) { abierto.toggle() } }
            HStack(spacing: 0) {
                ForEach(fila1) { d in boton(d, activo: actual == d.id) { ir(d.id) } }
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
            let forma = UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
            if liquidGlass {
                forma
                    .fill(.ultraThinMaterial)
                    .overlay {
                        forma.stroke(
                            LinearGradient(
                                stops: [
                                    .init(color: .white.opacity(0.40), location: 0),
                                    .init(color: .white.opacity(0.12), location: 0.25),
                                    .init(color: .clear, location: 0.7)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                    }
                    .shadow(color: .black.opacity(0.12), radius: 12, y: -3)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                forma
                    .fill(.regularMaterial)
                    .shadow(color: .black.opacity(0.10), radius: 10, y: -2)
                    .ignoresSafeArea(edges: .bottom)
            }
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
                    .background {
                        if activo {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(liquidGlass ? Color.accentColor.opacity(0.18) : Color.accentColor.opacity(0.15))
                                .overlay {
                                    if liquidGlass {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .stroke(LinearGradient(colors: [.white.opacity(0.35), Color.accentColor.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
                                    }
                                }
                        }
                    }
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

/// Fondo con suave iluminación ambiental orgánica para que las tarjetas Liquid Glass refracten luz natural al desplazarse.
struct FondoAmbiental: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var animar = false

    var body: some View {
        ZStack {
            if colorScheme == .dark {
                Color(uiColor: .systemBackground).ignoresSafeArea()
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 320, height: 320)
                    .blur(radius: 70)
                    .offset(x: animar ? -80 : 80, y: -220)
                Circle()
                    .fill(Color.hogar("amber").opacity(0.08))
                    .frame(width: 260, height: 260)
                    .blur(radius: 80)
                    .offset(x: animar ? 100 : -60, y: 180)
                Circle()
                    .fill(Color.hogar("teal").opacity(0.07))
                    .frame(width: 280, height: 280)
                    .blur(radius: 75)
                    .offset(x: animar ? -50 : 120, y: 400)
            } else {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                Circle()
                    .fill(Color.accentColor.opacity(0.08))
                    .frame(width: 340, height: 340)
                    .blur(radius: 80)
                    .offset(x: animar ? -60 : 70, y: -200)
                Circle()
                    .fill(Color.hogar("orange").opacity(0.05))
                    .frame(width: 280, height: 280)
                    .blur(radius: 85)
                    .offset(x: animar ? 80 : -50, y: 220)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 8).repeatForever(autoreverses: true)) {
                animar.toggle()
            }
        }
    }
}
