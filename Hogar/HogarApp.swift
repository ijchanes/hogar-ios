import SwiftUI
import LocalAuthentication

@main
struct HogarApp: App {
    @State private var casa = Casa()
    @Environment(\.scenePhase) private var fase
    @AppStorage("faceid") private var pedirFaceID = false
    @State private var bloqueada = UserDefaults.standard.bool(forKey: "faceid")
    @State private var salio: Date?
    @State private var aviso: String?

    init() {
        _ = Geocerca.compartida   // iOS puede lanzar la app solo por un cruce de geocerca: el delegado debe existir ya
        EnVivo.shared.arrancar()  // tokens de push de la Live Activity (y push-to-start) → HA
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Raiz()
                if bloqueada { Bloqueo { bloqueada = false } }
            }
            .environment(casa)
            .task { await casa.arrancar() }
            .onAppear { TresDedos.compartido.instalar { dir in cambiarCasa(dir) } }
            .overlay(alignment: .top) {
                if let aviso { AvisoCasa(texto: aviso).padding(.top, 6).transition(.move(edge: .top).combined(with: .opacity)) }
            }
            .onChange(of: fase) { _, f in
                switch f {
                case .background: salio = Date(); Actividad.shared.app = false
                case .active:
                    Actividad.shared.app = true
                    // la pantalla se apaga sola con el bloqueo automático de iOS (2026-10-23): la app nunca la mantiene
                    // encendida; solo el video de una cámara a pantalla completa mientras se reproduce (AVPlayer)
                    UIApplication.shared.isIdleTimerDisabled = false
                    // Face ID al volver si pasó más de 1 min fuera de la app
                    if pedirFaceID, let s = salio, Date().timeIntervalSince(s) > 60 { bloqueada = true }
                    salio = nil
                    TresDedos.compartido.instalar { dir in cambiarCasa(dir) }   // si al aparecer aún no había ventana
                    Task { await casa.activa() }
                    Task { await EnVivo.shared.actualizar() }
                default: break
                }
            }
        }
    }
}

extension HogarApp {
    /// Deslizar con tres dedos = la otra casa, como la app de HA (2026-10-23, pedido del dueño). Con dos sitios da lo
    /// mismo la dirección; se respeta igual (izquierda = siguiente) por si se suma otro.
    func cambiarCasa(_ dir: UISwipeGestureRecognizer.Direction) {
        let todos = Sitio.todos
        guard let i = todos.firstIndex(of: casa.sitio), todos.count > 1 else { return }
        let s = todos[(i + (dir == .left ? 1 : todos.count - 1)) % todos.count]
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.snappy) { aviso = s.id == "marbella" ? "Bahía Bonita" : s.nombre }
        Task {
            await casa.cambiarSitio(s)
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            withAnimation(.easeOut) { aviso = nil }
        }
    }
}

/// Cápsula breve con el nombre de la casa a la que se cambió.
struct AvisoCasa: View {
    let texto: String
    var body: some View {
        Label(texto, systemImage: "house.fill")
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }
}

/// Reconocedor de tres dedos en la ventana: SwiftUI no tiene gestos de varios dedos. Convive con los demás gestos.
final class TresDedos: NSObject, UIGestureRecognizerDelegate {
    static let compartido = TresDedos()
    private var accion: ((UISwipeGestureRecognizer.Direction) -> Void)?
    private var instalado = false

    func instalar(_ accion: @escaping (UISwipeGestureRecognizer.Direction) -> Void) {
        self.accion = accion
        guard !instalado, let w = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        for d in [UISwipeGestureRecognizer.Direction.left, .right] {
            let g = UISwipeGestureRecognizer(target: self, action: #selector(deslizo(_:)))
            g.numberOfTouchesRequired = 3
            g.direction = d
            g.delegate = self
            w.addGestureRecognizer(g)
        }
        instalado = true
    }

    @objc private func deslizo(_ g: UISwipeGestureRecognizer) { accion?(g.direction) }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otro: UIGestureRecognizer) -> Bool { true }
}

struct Bloqueo: View {
    let abrir: () -> Void
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThickMaterial).ignoresSafeArea()
            VStack(spacing: 16) {
                Icono(nombre: "mdi:home-lock", tam: 60).foregroundStyle(.blue)
                Button("Desbloquear") { Task { await probar() } }.buttonStyle(.borderedProminent)
            }
        }
        .task { await probar() }
    }

    private func probar() async {
        let c = LAContext()
        if (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Abrir el Hogar")) == true { abrir() }
    }
}

struct Raiz: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        switch casa.fase {
        case .sinSesion:
            Login()
        case .iniciando:
            ProgressView()
        default:
            if casa.manifiesto == nil, case .error(let m) = casa.fase {
                SinConexion(mensaje: m)
            } else if casa.manifiesto == nil {
                ProgressView("Conectando con \(casa.sitio.nombre)…")
            } else {
                Pestanas()
            }
        }
    }
}

struct SinConexion: View {
    @Environment(Casa.self) private var casa
    let mensaje: String
    @State private var ajustes = false

    var body: some View {
        ContentUnavailableView {
            Label("Sin conexión con \(casa.sitio.nombre)", systemImage: "wifi.exclamationmark")
        } description: {
            Text(mensaje)
        } actions: {
            Button("Ajustes") { ajustes = true }
        }
        .sheet(isPresented: $ajustes) { AjustesView() }
    }
}

struct Login: View {
    @Environment(Casa.self) private var casa
    @State private var usuario = ""
    @State private var clave = ""
    @State private var error: String?
    @State private var enviando = false
    @State private var ajustes = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 6) {
                        Icono(nombre: "mdi:home-assistant", tam: 54).foregroundStyle(.blue)
                        Text("Hogar · \(casa.sitio.nombre)").font(.title2.weight(.semibold))
                        Text("Inicia sesión con tu usuario de Home Assistant").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                Section {
                    TextField("Usuario", text: $usuario).textContentType(.username).textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Contraseña", text: $clave).textContentType(.password)
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                Section {
                    Button {
                        Task {
                            enviando = true
                            defer { enviando = false }
                            do { try await casa.iniciarSesion(usuario: usuario, clave: clave); error = nil }
                            catch { self.error = error.localizedDescription }
                        }
                    } label: {
                        HStack { Spacer(); if enviando { ProgressView() } else { Text("Entrar").bold() }; Spacer() }
                    }
                    .disabled(usuario.isEmpty || clave.isEmpty || enviando)
                }
            }
            .toolbar { Button { ajustes = true } label: { Image(systemName: "gearshape") } }
            .sheet(isPresented: $ajustes) { AjustesView() }
        }
    }
}
