import SwiftUI
import LocalAuthentication

@main
struct HogarApp: App {
    @State private var casa = Casa()
    @Environment(\.scenePhase) private var fase
    @AppStorage("faceid") private var pedirFaceID = false
    @State private var bloqueada = UserDefaults.standard.bool(forKey: "faceid")
    @State private var salio: Date?

    var body: some Scene {
        WindowGroup {
            ZStack {
                Raiz()
                if bloqueada { Bloqueo { bloqueada = false } }
            }
            .environment(casa)
            .task { await casa.arrancar() }
            .onChange(of: fase) { _, f in
                switch f {
                case .background: salio = Date()
                case .active:
                    // Face ID al volver si pasó más de 1 min fuera de la app
                    if pedirFaceID, let s = salio, Date().timeIntervalSince(s) > 60 { bloqueada = true }
                    salio = nil
                    Task { await casa.activa() }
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

struct Pestanas: View {
    @Environment(Casa.self) private var casa
    // DEBUG: HOGAR_TAB=inicio|habitaciones|energia|homelab abre esa pestaña (capturas del simulador por mac.sh)
    @State private var pestana = ProcessInfo.processInfo.environment["HOGAR_TAB"] ?? "inicio"

    var body: some View {
        TabView(selection: $pestana) {
            PestanaNav { InicioView() }.tabItem { Label("Inicio", systemImage: "house.fill") }.tag("inicio")
            PestanaNav { HabitacionesView() }.tabItem { Label("Habitaciones", systemImage: "square.grid.2x2.fill") }.tag("habitaciones")
            PestanaNav { EnergiaTab() }.tabItem { Label("Energía", systemImage: "bolt.fill") }.tag("energia")
            PestanaNav { HomelabTab() }.tabItem { Label("Homelab", systemImage: "server.rack") }.tag("homelab")
            PestanaNav { MasView() }.tabItem { Label("Más", systemImage: "ellipsis.circle.fill") }.tag("mas")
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
