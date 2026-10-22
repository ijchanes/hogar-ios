import SwiftUI

@main
struct HogarApp: App {
    @State private var casa = Casa()
    @Environment(\.scenePhase) private var fase

    var body: some Scene {
        WindowGroup {
            Raiz()
                .environment(casa)
                .task { await casa.arrancar() }
                .onChange(of: fase) { _, f in
                    if f == .active { Task { await casa.activa() } }
                }
        }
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
            InicioView().tabItem { Label("Inicio", systemImage: "house.fill") }.tag("inicio")
            HabitacionesView().tabItem { Label("Habitaciones", systemImage: "square.grid.2x2.fill") }.tag("habitaciones")
            EnergiaView().tabItem { Label("Energía", systemImage: "bolt.fill") }.tag("energia")
            if !(casa.manifiesto?.homelab.isEmpty ?? true) {
                HomelabView().tabItem { Label("Homelab", systemImage: "server.rack") }.tag("homelab")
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
