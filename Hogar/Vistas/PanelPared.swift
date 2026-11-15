import SwiftUI

/// Modo pared (iPad horizontal, ver Core/Pared.swift). 0.24 (2026-11-07, pedido del dueño: «parece una app de uso
/// diario, que eso es el iPhone; tiene que ser un control de pared, wife approved»): nada técnico (kWh, $, CO₂, pilas,
/// Homelab, NOC), todo grande y a un toque:
///   franja fija arriba   hora · fecha | la familia | afuera y adentro
///   Casa (inicio)        piezas como botones grandes (la ampolleta prende/apaga sus luces, la tarjeta abre la pieza)
///                        + alarma y flujos a la derecha + avisos solo cuando hay algo
///   dock abajo           Casa · Luces · Clima · Cámaras · Música (y Ajustes chico)
/// El timbre abre la cámara de la entrada a pantalla completa; de noche, modo oscuro.
struct PanelPared: View {
    @Environment(Casa.self) private var casa
    @Environment(\.scenePhase) private var fase
    @State private var control = ControlPared.shared
    @State private var seccion = "casa"
    @State private var ajustes = false
    @State private var timbre = false

    private var timbreId: String? { casa.manifiesto?.seguridad?.timbre }
    private var camaraTimbre: Manifiesto.Par? {
        let cs = casa.manifiesto?.camarasTodas ?? []
        return cs.first { $0.e.contains("pallier") || $0.n.lowercased().contains("pallier") } ?? cs.first
    }

    var body: some View {
        PestanaNav { RaizPared(seccion: $seccion, ajustes: $ajustes) }
            .environment(\.pestanaId, seccion)
            .environment(\.altoMenu, 0)
            .id(control.reinicio)   // 5 min sin tocar: de vuelta a Casa, sin hojas ni pantallas abiertas
            .background(InstaladorToques())
            .overlay {
                if control.estado == .reposo {
                    ReposoPared().transition(.opacity)
                        .onTapGesture { withAnimation(.easeOut(duration: 0.3)) { control.despertar() } }
                }
            }
            .animation(.easeInOut(duration: 0.6), value: control.estado)
            .preferredColorScheme(control.esNoche ? .dark : .light)
            .statusBarHidden(true)
            .persistentSystemOverlays(.hidden)
            .sheet(isPresented: $ajustes) { AjustesView() }
            .fullScreenCover(isPresented: $timbre) {
                if let c = camaraTimbre { CamaraEnVivo(nombre: "Timbre · \(c.n)", entidad: c.e) }
            }
            .onChange(of: casa.e(timbreId)?.estado) { _, s in
                guard s == "on" else { return }
                control.presencia("timbre")
                timbre = true
                Task { try? await Task.sleep(for: .seconds(90)); timbre = false }   // se cierra sola
            }
            .onChange(of: control.reinicio) { _, _ in seccion = "casa" }
            .onChange(of: seccion, initial: true) { _, s in Actividad.shared.pestana = s }
            .onChange(of: casa.sitio, initial: true) { _, s in Diseno.shared.cargar(s.id); Cajon.shared.cargar(s.id) }
            .onChange(of: fase) { _, f in control.primerPlano(f == .active) }
            .onAppear { control.arrancar(casa) }
    }
}

/// Raíz de la pila: franja, sección y dock. Lo que se abre desde aquí (una pieza, un detalle) ocupa toda la pantalla
/// con «atrás».
struct RaizPared: View {
    @Environment(Navegador.self) private var nav
    @Binding var seccion: String
    @Binding var ajustes: Bool

    static let secciones: [Destino] = [
        Destino(id: "casa", nombre: "Casa", icono: "mdi:home-outline"),
        Destino(id: "luces", nombre: "Luces", icono: "mdi:lightbulb-group-outline"),
        Destino(id: "clima", nombre: "Clima", icono: "mdi:thermostat"),
        Destino(id: "camaras", nombre: "Cámaras", icono: "mdi:cctv"),
        Destino(id: "musica", nombre: "Música", icono: "mdi:music"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            CabezalPared().padding(.horizontal, 28).padding(.top, 20).padding(.bottom, 12)
            Group {
                if seccion == "casa" { CasaPared() } else { Pestanas.pantalla(seccion) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            dock
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .toolbar(.hidden, for: .navigationBar)
    }

    private var dock: some View {
        HStack(spacing: 8) {
            ForEach(Self.secciones) { d in
                let activo = seccion == d.id
                Button { seccion = d.id; nav.ruta.removeAll() } label: {
                    HStack(spacing: 10) {
                        Icono(nombre: d.icono, tam: 28)
                        Text(d.nombre).font(.title3.weight(activo ? .semibold : .regular))
                    }
                    .foregroundStyle(activo ? Color.accentColor : .primary)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(activo ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
            }
            Button { ajustes = true } label: {
                Image(systemName: "gearshape").font(.title3).foregroundStyle(.secondary).frame(width: 56, height: 64)
            }
            .buttonStyle(.tocable)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground))   // sin desenfoque: lo más caro para el A12X en iPadOS 26
        .sensoryFeedback(.selection, trigger: seccion)
    }
}

/// Franja de arriba, siempre a la vista: hora y fecha · la familia · afuera y adentro.
struct CabezalPared: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            TimelineView(.periodic(from: .now, by: 15)) { t in
                VStack(alignment: .leading, spacing: 0) {
                    Text(Fmt.hora24(t.date)).font(.system(size: 80, weight: .thin, design: .rounded)).monospacedDigit()
                    Text(t.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.title3).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 18) {
                ForEach(NodoID.lista(Cabecera.familia)) { p in Persona(p: p.nodo, enCasa: enCasa(p.nodo)) }
            }
            .scaleEffect(1.25)
            Spacer(minLength: 0)
            HStack(spacing: 28) {
                if let w = casa.e(casa.manifiesto?.resumen.clima) {
                    dato(InicioView.iconoClima(w.estado), Fmt.grados(w.num("temperature")), "Afuera")
                }
                if let t = casa.e(casa.manifiesto?.resumen.temp) {
                    dato("mdi:home-thermometer-outline", Fmt.grados(t.numero), "Adentro")
                }
            }
        }
    }

    private func enCasa(_ p: Nodo) -> Bool {
        if let k = p.s("clave"), let e = casa.e("sensor.presencia_\(k)") { return e.estado == "En casa" }
        return casa.e(p.s("entidad"))?.estado == "home"
    }

    private func dato(_ icono: String, _ valor: String, _ etiqueta: String) -> some View {
        HStack(spacing: 10) {
            Icono(nombre: icono, tam: 40).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(valor).font(.system(size: 40, weight: .light, design: .rounded)).monospacedDigit()
                Text(etiqueta).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// Casa: las piezas como botones grandes (5 por fila) y, a la derecha, la alarma y los flujos.
struct CasaPared: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @State private var pieza: Manifiesto.Pieza?
    @State private var avisos = false

    /// Las piezas principales con algo que controlar (luces, clima, parlante o TV), en el orden del dueño
    private var piezas: [Manifiesto.Pieza] {
        casa.piezasOrdenadas.filter { p in
            p.dentro_de == nil && (!p.luces.isEmpty || p.ac != nil || !p.termostatos.isEmpty || p.parlante != nil || p.tv != nil)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AvisosPared { avisos = true }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 5), spacing: 14) {
                        ForEach(piezas) { p in TarjetaPiezaPared(p: p) { abrir(p) } }
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity)
            ScrollView {
                VStack(spacing: 14) {
                    AlarmaPared()
                    FlujosPared()
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .frame(width: 300)
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .sheet(item: $pieza) { p in
            NavigationStack { PiezaView(pieza: p).toolbar { Button("Listo") { pieza = nil } } }
                .environment(nav)
                .hojaGrande()
        }
        .sheet(isPresented: $avisos) {
            NavigationStack { ListaAtencion().toolbar { Button("Listo") { avisos = false } } }.environment(nav)
        }
    }

    /// La pieza a pantalla completa (su pop-up del Hogar, con «atrás»); sin pop-up, la vista nativa en una hoja.
    private func abrir(_ p: Manifiesto.Pieza) {
        if let h = p.orden.map({ "#" + $0 }), casa.popups[h] != nil { nav.ruta.append(.popup(h)) } else { pieza = p }
    }
}

/// Una pieza: tocar la tarjeta la abre; la ampolleta (arriba a la derecha) prende o apaga todas sus luces.
struct TarjetaPiezaPared: View {
    @Environment(Casa.self) private var casa
    let p: Manifiesto.Pieza
    let abrir: () -> Void

    var body: some View {
        let prendidas = p.luces.filter { casa.e($0.e)?.estado == "on" }.count
        let temp = casa.e(p.temp)?.numero
        Button(action: abrir) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Icono(nombre: p.icono, tam: 32)
                        .foregroundStyle(prendidas > 0 ? Color.hogar("amber") : .secondary)
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 8)
                Text(p.nombreCorto).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                Text(subtitulo(prendidas, temp)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 168, alignment: .leading)
            .background(prendidas > 0 ? Color.hogar("amber").opacity(0.18) : Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.tocable)
        .overlay(alignment: .topTrailing) {
            if !p.luces.isEmpty {
                Button { alternar(prendidas > 0) } label: {
                    Icono(nombre: prendidas > 0 ? "mdi:lightbulb-on" : "mdi:lightbulb-outline", tam: 26)
                        .foregroundStyle(prendidas > 0 ? Color.white : .primary)
                        .frame(width: 56, height: 56)
                        .background(prendidas > 0 ? Color.hogar("amber") : Color.secondary.opacity(0.14), in: Circle())
                }
                .buttonStyle(.tocable)
                .padding(10)
                .sensoryFeedback(.impact, trigger: prendidas)
            }
        }
    }

    private func subtitulo(_ n: Int, _ t: Double?) -> String {
        let luces = n == 0 ? "Apagada" : n == 1 ? "1 luz" : "\(n) luces"
        return t.map { "\(Fmt.grados($0)) · \(luces)" } ?? luces
    }

    private func alternar(_ apagar: Bool) {
        let ids = p.luces.map(\.e).joined(separator: ",")
        casa.servicio("light", apagar ? "turn_off" : "turn_on", entidad: ids)
    }
}

/// Alarma grande: estado con su color; tocar abre los modos (armar, desarmar).
struct AlarmaPared: View {
    @Environment(Casa.self) private var casa
    @State private var abierta = false

    var body: some View {
        if let id = casa.manifiesto?.resumen.alarma, let a = casa.e(id) {
            let color = InicioView.colorAlarma(a.estado)
            let puerta = casa.e(casa.manifiesto?.resumen.puerta)
            Button { abierta = true } label: {
                HStack(spacing: 14) {
                    Icono(nombre: a.estado.hasPrefix("armed") ? "mdi:shield-lock" : "mdi:shield-home-outline", tam: 34)
                        .foregroundStyle(color)
                        .frame(width: 60, height: 60)
                        .background(color.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Alarma").font(.subheadline).foregroundStyle(.secondary)
                        Text(InicioView.alarma(a.estado)).font(.title2.weight(.semibold))
                        if let puerta {
                            Text(puerta.estado == "on" ? "Puerta abierta" : "Puerta cerrada").font(.subheadline)
                                .foregroundStyle(puerta.estado == "on" ? Color.hogar("amber") : .secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(.tocable)
            .sheet(isPresented: $abierta) {
                NavigationStack {
                    ScrollView { PanelAlarma(entidad: id).padding() }
                        .navigationTitle("Alarma")
                        .toolbar { Button("Listo") { abierta = false } }
                }
            }
        }
    }
}

/// Flujos (escenas) como botones grandes, un toque.
struct FlujosPared: View {
    @Environment(Casa.self) private var casa
    @State private var hecho: String?

    var body: some View {
        VStack(spacing: 10) {
            ForEach(casa.manifiesto?.flujos ?? [], id: \.e) { f in
                let color = Color.hogar(f.prende ? "amber" : "indigo")
                Button {
                    casa.servicio("script", "turn_on", entidad: f.e)
                    hecho = f.e
                    Task { try? await Task.sleep(for: .seconds(2)); if hecho == f.e { hecho = nil } }
                } label: {
                    HStack(spacing: 14) {
                        Icono(nombre: hecho == f.e ? "mdi:check" : f.i, tam: 26).foregroundStyle(color)
                            .frame(width: 44, height: 44)
                            .background(color.opacity(0.15), in: Circle())
                        Text(f.n).font(.title3.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 68)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
                .sensoryFeedback(.success, trigger: hecho == f.e)
            }
        }
    }
}

/// Avisos (sensor.hogar_atencion) en cápsulas grandes; nada si está todo bien.
struct AvisosPared: View {
    @Environment(Casa.self) private var casa
    let abrir: () -> Void

    var body: some View {
        let items = (casa.lista(Dinamica.atencion) as? [String]) ?? []
        Group {
            if !items.isEmpty {
                Button(action: abrir) {
                    HStack(spacing: 10) {
                        Icono(nombre: "mdi:alert-circle-outline", tam: 26).foregroundStyle(Color.hogar("amber"))
                        Text(items.prefix(3).joined(separator: " · ") + (items.count > 3 ? " · y \(items.count - 3) más" : ""))
                            .font(.title3).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 58)
                    .background(Color.hogar("amber").opacity(0.14), in: Capsule())
                }
                .buttonStyle(.tocable)
            }
        }
        .task { await casa.suscribirPlantilla(Dinamica.atencion) }
    }
}

extension View {
    /// En el iPad, las hojas de pieza casi a pantalla completa (la hoja de formulario por omisión queda chica)
    @ViewBuilder func hojaGrande() -> some View {
        if #available(iOS 18.0, *) { self.presentationSizing(.page) } else { self }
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
