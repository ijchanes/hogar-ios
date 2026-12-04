import SwiftUI
import LocalAuthentication

@main
struct HogarApp: App {
    @UIApplicationDelegateAdaptor(AppDelegado.self) private var delegado   // token y botones de los avisos push
    @State private var casa = Casa()
    @Environment(\.scenePhase) private var fase
    @AppStorage("faceid") private var pedirFaceID = false
    @State private var bloqueada = UserDefaults.standard.bool(forKey: "faceid")
    @State private var salio: Date?

    init() {
        #if DEBUG
        PruebaLector.arrancarSiCorresponde()
        #endif
        _ = Geocerca.compartida   // iOS puede lanzar la app solo por un cruce de geocerca: el delegado debe existir ya
        _ = AutoQ6.compartido     // ídem por el Bluetooth del adaptador OBD (restauración de Core Bluetooth)
        if !Pared.esIPad { EnVivo.shared.arrancar() }  // tokens de push de la Live Activity (y push-to-start) → HA; el iPad no tiene
    }

    static let enQA = !(ProcessInfo.processInfo.environment["HOGAR_LLAT"] ?? "").isEmpty
    var body: some Scene {
        WindowGroup {
            ZStack {
                if let w = ProcessInfo.processInfo.environment["HOGAR_WIDGETS"], !w.isEmpty { WidgetsGaleria(soloAutos: w == "autos", soloAires: w == "aire") } else { Raiz() }
                if bloqueada { Bloqueo { bloqueada = false } }
                // QA (2026-12-02, «los QA se demoran mucho»): marca invisible cuando la app conectó y tiene el manifiesto, para
                // que las pruebas esperen esto y no 7 s fijos por pantalla. Solo con la sesión de pruebas (HOGAR_LLAT)
                if Self.enQA, casa.fase == .conectada, casa.manifiesto != nil {
                    Color.clear.frame(width: 1, height: 1).allowsHitTesting(false).accessibilityElement()
                        .accessibilityIdentifier("hogar-listo")
                }
            }
            .environment(casa)
            .task { await casa.arrancar() }
            .onChange(of: fase) { _, f in
                switch f {
                case .background: salio = Date(); Actividad.shared.app = false
                case .active:
                    Actividad.shared.app = true
                    // la pantalla se apaga sola con el bloqueo automático de iOS (2026-10-23): la app nunca la mantiene
                    // encendida; solo el video de una cámara a pantalla completa mientras se reproduce (AVPlayer)
                    UIApplication.shared.isIdleTimerDisabled = Pared.activo   // el panel de la pared nunca se apaga
                    // Face ID al volver si pasó más de 1 min fuera de la app
                    if pedirFaceID, let s = salio, Date().timeIntervalSince(s) > 60 { bloqueada = true }
                    salio = nil
                    Task { await casa.activa() }
                    if !Pared.esIPad { Task { await EnVivo.shared.actualizar() } }
                default: break
                }
            }
        }
    }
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
    @State private var climaWidget: EnlaceClima?

    var body: some View {
        contenido
            // widget A/C (1.14.0): hogar://clima/<climate> abre su ClimaDetalle (los A/C son de Terralta)
            .onOpenURL { url in
                guard url.scheme == "hogar", url.host == "clima" else { return }
                let id = url.lastPathComponent
                Task {
                    if casa.sitio.id != Sitio.terralta.id { await casa.cambiarSitio(.terralta) }
                    for _ in 0..<40 where casa.manifiesto?.clima?.equipos?.contains(where: { $0.abre(id) }) != true {
                        try? await Task.sleep(for: .milliseconds(250))
                    }
                    if let q = casa.manifiesto?.clima?.equipos?.first(where: { $0.abre(id) }) {
                        climaWidget = EnlaceClima(equipo: q, entidad: id)
                    }
                }
            }
            .sheet(item: $climaWidget) { c in ClimaDetalleHoja(equipo: c.equipo, entidad: c.entidad).environment(casa).hojaOpaca() }
    }

    struct EnlaceClima: Identifiable {
        let equipo: Manifiesto.Clima.Equipo
        let entidad: String
        var id: String { entidad }
    }

    @ViewBuilder private var contenido: some View {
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
            } else if Pared.activo {
                PanelPared()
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
