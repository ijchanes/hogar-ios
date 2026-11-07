import SwiftUI

/// Raíz del modo pared (iPad horizontal, ver Core/Pared.swift): menú lateral fijo a la izquierda (las secciones del
/// menú de siempre, mismas preferencias de Ajustes → Menú) y a la derecha la sección elegida. El inicio va en tres
/// columnas, todo a la vista como el /hogar-pared web: reloj, familia, alertas, Ahora y flujos · resumen, piezas,
/// clima y favoritos · cámaras en vivo, energía, auto y actividad.
struct PanelPared: View {
    @Environment(Casa.self) private var casa
    @Environment(\.scenePhase) private var fase
    @State private var control = ControlPared.shared
    @State private var actual = "inicio"
    @State private var visitadas: Set<String> = ["inicio"]
    @State private var ajustes = false
    @State private var arriba: [String: Int] = [:]   // toques a la sección ya activa (raíz y arriba)

    private var destinos: [Destino] {
        let c = Cajon.shared.efectivo(casa)
        return c.fila1 + c.fila2 + c.mas
    }

    var body: some View {
        HStack(spacing: 0) {
            menu
            Divider().ignoresSafeArea()
            contenido.id(control.reinicio)   // 5 min sin tocar: todo de nuevo desde el inicio, sin hojas abiertas
        }
        .background(InstaladorToques())
        .overlay {
            if control.estado == .reposo {
                ReposoPared().transition(.opacity)
                    .onTapGesture { withAnimation(.easeOut(duration: 0.3)) { control.despertar() } }
            }
        }
        .animation(.easeInOut(duration: 0.6), value: control.estado)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)   // sin la barra de inicio a la vista
        .sheet(isPresented: $ajustes) { AjustesView() }
        .onChange(of: control.reinicio) { _, _ in actual = "inicio"; visitadas = ["inicio"] }
        .onChange(of: actual, initial: true) { _, a in visitadas.insert(a); Actividad.shared.pestana = a }
        .onChange(of: casa.sitio, initial: true) { _, s in Diseno.shared.cargar(s.id); Cajon.shared.cargar(s.id) }
        .onChange(of: fase) { _, f in control.primerPlano(f == .active) }
        .onAppear { control.arrancar(casa) }
    }

    private var contenido: some View {
        ZStack {
            ForEach(Array(visitadas).sorted(), id: \.self) { id in
                PestanaNav { pantalla(id) }
                    .environment(\.pestanaId, id)
                    .environment(\.volverArriba, arriba[id] ?? 0)
                    .opacity(actual == id ? 1 : 0)
                    .allowsHitTesting(actual == id)
            }
        }
        .environment(\.altoMenu, 0)
    }

    @ViewBuilder private func pantalla(_ id: String) -> some View {
        if id == "inicio" { InicioPared() } else { Pestanas.pantalla(id) }
    }

    private var menu: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(destinos) { d in boton(d.nombre, d.icono, activo: actual == d.id) { ir(d.id) } }
                }
                .padding(.vertical, 14)
            }
            boton("Ajustes", "mdi:cog-outline", activo: false) { ajustes = true }.padding(.bottom, 12)
        }
        .frame(width: 92)
        .background(.regularMaterial)
        .sensoryFeedback(.selection, trigger: actual)
    }

    private func ir(_ id: String) {
        if actual == id { arriba[id, default: 0] += 1 }
        actual = id
    }

    private func boton(_ nombre: String, _ icono: String, activo: Bool, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            VStack(spacing: 4) {
                Icono(nombre: icono, tam: 26)
                    .frame(width: 58, height: 40)
                    .background(activo ? Color.accentColor.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                Text(nombre).font(.system(size: 11.5, weight: activo ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(activo ? Color.accentColor : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Inicio de la pared: tres columnas con los bloques del inicio del iPhone, cada una con su propio desplazamiento.
struct InicioPared: View {
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            InicioView(columna: ["reloj", "cabecera", "atencion", "ahora", "flujos"])
            InicioView(columna: ["resumen", "habitaciones", "clima", "favoritos"])
            InicioView(columna: ["camaras", "energia", "auto", "actividad"])
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Reloj grande del panel en reposo: hora, fecha y el tiempo de afuera; de noche, gris tenue. Tocar = despertar.
struct ReposoPared: View {
    @Environment(Casa.self) private var casa
    private let control = ControlPared.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TimelineView(.periodic(from: .now, by: 20)) { t in
                VStack(spacing: 6) {
                    Text(Fmt.hora24(t.date))
                        .font(.system(size: 200, weight: .thin, design: .rounded)).monospacedDigit()
                    Text(t.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.title).textCase(.uppercase).foregroundStyle(.secondary)
                    if let w = casa.e(casa.manifiesto?.resumen.clima) {
                        HStack(spacing: 10) {
                            Icono(nombre: InicioView.iconoClima(w.estado), tam: 40)
                            Text("\(Fmt.grados(w.num("temperature"))) · \(InicioView.clima(w.estado))").font(.title)
                        }
                        .foregroundStyle(.secondary)
                        .padding(.top, 18)
                    }
                }
                // se corre un poco cada minuto: nada queda quieto en el mismo lugar del panel por horas
                .offset(x: CGFloat(Calendar.current.component(.minute, from: t.date) % 7 - 3) * 6,
                        y: CGFloat(Calendar.current.component(.minute, from: t.date) % 5 - 2) * 6)
            }
            .foregroundStyle(.white)
            .opacity(control.esNoche ? 0.45 : 0.85)
        }
        .contentShape(Rectangle())
    }
}

/// Ajustes → Pared (solo en el iPad).
struct AjustesPared: View {
    @AppStorage("pared.apagado") private var apagado = false
    @AppStorage("pared.brillo.dia") private var dia = 0.75
    @AppStorage("pared.brillo.noche") private var noche = 0.30
    @AppStorage("pared.brillo.reposo") private var reposo = 0.02
    @AppStorage("pared.reposo.min") private var minReposo = 2.0
    @AppStorage("pared.inicio.min") private var minInicio = 5.0
    @State private var camara = ControlPared.shared.usarCamara

    var body: some View {
        Form {
            Section {
                Toggle("Modo pared", isOn: Binding(get: { !apagado }, set: { apagado = !$0 }))
            } footer: {
                Text("Menú lateral, pantalla siempre encendida y vuelta al inicio. Se aplica al volver a abrir la app.")
            }
            Section("Brillo") {
                deslizador("De día", $dia, 0.2...1)
                deslizador("De noche", $noche, 0.05...0.8)
                deslizador("En reposo", $reposo, 0...0.3)
            }
            Section {
                Stepper("Reposo tras \(Int(minReposo)) min sin nadie", value: $minReposo, in: 1...30)
                Stepper("Volver al inicio tras \(Int(minInicio)) min", value: $minInicio, in: 1...30)
                Toggle("Despertar con la cámara frontal", isOn: $camara)
                    .onChange(of: camara) { _, v in ControlPared.shared.cambiarCamara(v) }
            } header: {
                Text("Reposo")
            } footer: {
                Text("La cámara detecta movimiento o una cara para encender la pantalla. Las imágenes no se guardan ni salen del iPad.")
            }
        }
        .navigationTitle("Pared")
        .onChange(of: [dia, noche, reposo]) { _, _ in ControlPared.shared.preferenciasCambiaron() }
    }

    private func deslizador(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View {
        HStack {
            Text(t).frame(width: 90, alignment: .leading)
            Slider(value: v, in: r)
            Text("\(Int(v.wrappedValue * 100)) %").monospacedDigit().frame(width: 52, alignment: .trailing)
        }
    }
}
