import SwiftUI

/// Modo pared (iPad horizontal, ver Core/Pared.swift). 0.24 (2026-11-07, pedido del dueño: «parece una app de uso
/// diario, que eso es el iPhone; tiene que ser un control de pared, wife approved»): nada técnico (kWh, $, CO₂, pilas,
/// Homelab, NOC), todo grande y a un toque:
///   franja fija arriba   hora · fecha | la familia | afuera y adentro
///   Casa (inicio)        piezas como botones grandes (la ampolleta prende/apaga sus luces, la tarjeta abre la pieza)
///                        + alarma y flujos a la derecha + avisos solo cuando hay algo
///   dock abajo           Menú · Casa · Luces · Clima · Cámaras · Seguridad (y Ajustes chico)
/// El timbre abre la cámara de la entrada a pantalla completa; de noche, modo oscuro.
/// 0.77 (2026-11-19, el panel lo usa solo el dueño, «ver todo como en la app»): menú lateral plegable con todas las
/// secciones y el sitio, panel lateral derecho para todo detalle (PanelLateral.swift), secciones en columnas (Mosaico) y
/// una franja de datos en Casa (consumo, auto/wallbox, homelab). Música salió del dock (no es prioridad) → Seguridad.
struct PanelPared: View {
    @Environment(Casa.self) private var casa
    @Environment(\.scenePhase) private var fase
    @State private var control = ControlPared.shared
    // DEBUG (capturas): HOGAR_TAB=<sección> abre esa sección («inicio» = Casa)
    @State private var seccion = ProcessInfo.processInfo.environment["HOGAR_TAB"].flatMap { $0.isEmpty || $0 == "inicio" ? nil : $0 } ?? "casa"
    @State private var ajustes = false
    @State private var timbre = false
    /// 1.49.0 (dueño: «pantalla en reposo, probémosla»): en reposo, la casa en el plano (por omisión) o el reloj grande
    @AppStorage("pared.reposo.estilo") private var estiloReposo = "cuadro"
    /// 1.62.0 (dueño, 8-dic: «de día las fotos, de noche el panel de la casa oscuro»): qué se ve de 23:30 al amanecer
    @AppStorage("pared.reposo.noche") private var estiloNoche = "casa"
    @State private var panel = PanelLateral.shared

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
            .coordinateSpace(.named("pared"))
            // el ancla del panel lateral: fuera del .id (no se recrea al volver a Casa) y en el rectángulo del panel
            .overlay(alignment: .topLeading) {
                if panel.abierto, panel.marco.width > 0 {
                    AnclaPanel()
                        .background(RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color(uiColor: .systemGroupedBackground))
                            .shadow(color: .black.opacity(0.18), radius: 16, x: -2, y: 4))
                        .frame(width: panel.marco.width, height: panel.marco.height)
                        .offset(x: panel.marco.minX, y: panel.marco.minY)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .background(InstaladorToques())
            .overlay {
                // DEBUG (capturas): `-reposoDebug plano|reloj|noche` en los argumentos fuerza esa pantalla de reposo
                let forzado = UserDefaults.standard.string(forKey: "reposoDebug")
                if control.estado == .reposo || forzado != nil {
                    Group {
                        // 1.57.0: de 23:30 al amanecer, el reposo rojo tenue (como noche_oscura en HA)
                        // 1.62.0: por omisión la casa a oscuras (ReposoPlano en modo oscuro, brillo del reposo); «rojo» = el reloj rojo
                        if forzado == "noche" || (forzado == nil && control.esNocheOscura(casa) && estiloNoche == "rojo") { ReposoNoche() }
                        else if forzado == "nochecasa" || (forzado == nil && control.esNocheOscura(casa)) { ReposoPlano() }
                        else if (forzado ?? estiloReposo) == "reloj" { ReposoPared() }
                        else if (forzado ?? estiloReposo) == "cuadro" { ReposoCuadro() }   // 1.58.0
                        else { ReposoPlano() }
                    }.transition(.opacity)
                        .onTapGesture { withAnimation(.easeOut(duration: 0.3)) { control.despertar() } }
                }
            }
            .overlay { LlegadasPared() }   // 1.58.0: quien viene llegando (≤ 25 km y acercándose)
            .overlay { HaloPared() }   // 1.57.0: el filo de color, despierta o en reposo
            .animation(.easeInOut(duration: 0.6), value: control.estado)
            .preferredColorScheme(control.esNoche ? .dark : .light)
            .statusBarHidden(true)
            .persistentSystemOverlays(.hidden)
            .sheet(isPresented: $ajustes) { AjustesView() }
            .onDisappear { PanelLateral.shared.cerrar(animado: false) }   // cambio de sitio o de modo: sin ancla, sin panel
            .fullScreenCover(isPresented: $timbre) {
                if let c = camaraTimbre { CamaraEnVivo(nombre: "Timbre · \(c.n)", entidad: c.e) }
            }
            .onChange(of: casa.e(timbreId)?.estado) { _, s in
                guard s == "on" else { return }
                control.presencia("timbre")
                PanelLateral.shared.cerrar(animado: false)
                timbre = true
                Task { try? await Task.sleep(for: .seconds(90)); timbre = false }   // se cierra sola
            }
            .onChange(of: control.reinicio) { _, _ in seccion = "casa"; PanelLateral.shared.cerrar(animado: false) }
            .onChange(of: control.estado) { _, e in if e == .reposo { PanelLateral.shared.cerrar(animado: false) } }
            .onChange(of: seccion) { _, _ in PanelLateral.shared.cerrar() }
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
    @State private var panel = PanelLateral.shared
    @State private var menu = ProcessInfo.processInfo.environment["HOGAR_CAJON"] == "1"   // DEBUG: capturas

    static let secciones: [Destino] = [
        Destino(id: "casa", nombre: "Casa", icono: "mdi:home-outline"),
        Destino(id: "luces", nombre: "Luces", icono: "mdi:lightbulb-group-outline"),
        Destino(id: "clima", nombre: "Clima", icono: "mdi:thermostat"),
        Destino(id: "energia", nombre: "Energía", icono: "mdi:lightning-bolt-outline"),
        Destino(id: "camaras", nombre: "Cámaras", icono: "mdi:cctv"),
        Destino(id: "seguridad", nombre: "Seguridad", icono: "mdi:shield-home-outline"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            CabezalPared().padding(.horizontal, 28).padding(.top, 20).padding(.bottom, 12)
            Group {
                // 1.0.5: las secciones con la letra un paso más grande (la Casa de la pared ya va a su escala)
                if seccion == "casa" { CasaPared { ir($0) } } else { Pestanas.pantalla(seccion).dynamicTypeSize(.xxLarge) }
            }
            // con el panel lateral abierto, la sección se angosta a la izquierda (lista + detalle)
            .padding(.trailing, panel.abierto ? panel.marco.width + 16 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("pared")) }) { r in
                let w = min(620, r.width * 0.46)
                panel.marco = CGRect(x: r.maxX - w - 16, y: r.minY + 4, width: w, height: max(0, r.height - 8))
            }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { r in
                let w = min(620, r.width * 0.46)
                panel.marcoVentana = CGRect(x: r.maxX - w - 16, y: r.minY + 4, width: w, height: max(0, r.height - 8))
            }
            dock
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .toolbar(.hidden, for: .navigationBar)
        .overlay {
            if menu {
                MenuLateralPared(seccion: seccion, abierto: $menu, ir: { ir($0) }, ajustes: { ajustes = true })
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.22), value: menu)
        .onChange(of: ControlPared.shared.reinicio) { _, _ in menu = false }
    }

    private func ir(_ id: String) {
        seccion = id
        nav.ruta.removeAll()
    }

    private var dock: some View {
        HStack(spacing: 8) {
            Button { PanelLateral.shared.cerrar(animado: false); menu = true } label: {
                Image(systemName: "sidebar.left").font(.title2)
                    .foregroundStyle(Self.secciones.contains { $0.id == seccion } ? Color.primary : Color.accentColor)
                    .frame(width: 64, height: 64)
                    .background(Self.secciones.contains { $0.id == seccion } ? Color.clear : Color.accentColor.opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.tocable)
            .accessibilityLabel("Menú")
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
            Button { PanelLateral.shared.cerrar(animado: false) { ajustes = true } } label: {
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
    @State private var pregunta = UserDefaults.standard.bool(forKey: "preguntaDebug")   // 1.60.0 (idea 11)

    var body: some View {
        // 1.35.0 (opción A elegida por el dueño el 4-dic: «cabecera A»): todo en una línea (~64 pt en vez de ~140): hora y fecha ·
        // personas en cápsulas (la cara abre su presencia, con el «hace N h») · afuera, adentro y la batería del iPad en cápsulas
        HStack(alignment: .center, spacing: 18) {
            TimelineView(.periodic(from: .now, by: 15)) { t in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(Fmt.hora24(t.date)).font(.system(size: 40, weight: .thin, design: .rounded)).monospacedDigit()
                    Text(t.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.title3).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                ForEach(NodoID.lista(Cabecera.familia)) { p in Persona(p: p.nodo, enCasa: enCasa(p.nodo), compacta: true) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if let w = casa.e(casa.manifiesto?.resumen.clima) {
                    dato(InicioView.iconoClima(w.estado), Fmt.grados(w.num("temperature")), "afuera")
                }
                if let t = casa.e(casa.manifiesto?.resumen.temp) {
                    dato("mdi:home-thermometer-outline", Fmt.grados(t.numero), "adentro")
                }
                Button { pregunta = true } label: {   // 1.60.0 (idea 11): pregúntale a la casa
                    Image(systemName: "bubble.left.and.text.bubble.right").font(.title3)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.tocable)
                .accessibilityLabel("Pregúntale a la casa")
                .sheet(isPresented: $pregunta) { PreguntaCasa().environment(casa) }
                BateriaPared()   // 1.22.0 (pedido del dueño: «la batería del iPad en el landing, sutil pero visible»)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
            }
        }
        .frame(minHeight: 52)
    }

    private func enCasa(_ p: Nodo) -> Bool {
        if let k = p.s("clave"), let e = casa.e("sensor.presencia_\(k)") { return e.estado == "En casa" }
        return casa.e(p.s("entidad"))?.estado == "home"
    }

    private func dato(_ icono: String, _ valor: String, _ etiqueta: String) -> some View {
        HStack(spacing: 6) {
            Icono(nombre: icono, tam: 18).foregroundStyle(.secondary)
            Text(valor).font(.system(size: 19, weight: .medium, design: .rounded)).monospacedDigit()
            Text(etiqueta).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
    }
}

/// Casa (1.24.0, pedido del dueño: «experiencia similar a iOS: Ahora con más protagonismo que Luces, el auto en el landing
/// y acceso a Energía en el dock»):
///   izquierda (principal)   Avisos · Ahora (priorizado, idéntico a iOS) · franja de datos (Energía · Clima · Homelab) · Habitaciones
///   derecha (360 pt)        Auto (tarjeta completa con foto, %, km y Wallbox) · Alarma · Flujos
struct CasaPared: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @State private var pieza: Manifiesto.Pieza?
    @State private var avisos = false
    @State private var hoja: Hoja?
    /// ir a una sección (la franja de datos lleva a Energía, Clima y Homelab)
    var ir: (String) -> Void = { _ in }

    /// Las piezas principales con algo que controlar (luces, clima, parlante o TV), en el orden del dueño
    private var piezas: [Manifiesto.Pieza] {
        casa.piezasOrdenadas.filter { p in
            p.dentro_de == nil && (!p.luces.isEmpty || p.ac != nil || !p.termostatos.isEmpty || p.parlante != nil || p.tv != nil)
        }
    }

    private var autoPrincipal: Manifiesto.Auto? {
        casa.autos.first(where: { $0.id == nil || $0.id == "q6" }) ?? casa.autos.first
    }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    BitacoraCerrada()   // 1.59.0: Marbella recién abierta, qué pasó mientras estuvo cerrada
                    AvisosPared { abrirAvisos() }
                    AlertasAuto()
                    // 1.44.0 (dueño: «explotarla más en el iPad, que sea el corazón del landing»): el plano arriba y grande;
                    // ⤢ lo abre a pantalla completa (PlanoCompleto). Antes (1.31.0) iba bajo «Ahora» con 400 pt
                    PlanoCasa(abrirRonda: { abrirHoja(.ronda) }, abrirPieza: { id in
                        guard let p = casa.manifiesto?.piezas.first(where: { $0.id == id }) else { return }
                        Presentador.hoja(casa) { NavigationStack { PiezaPlanoView(pieza: p) }.environment(Navegador()) }
                    }, maxAlto: 600, maxAncho: 1100)
                    .grupo()
                    if let m = casa.manifiesto {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Icono(nombre: "mdi:clock-outline", tam: 20).foregroundStyle(.secondary)
                                Text("Ahora").font(.title2.bold())
                                Spacer()
                            }
                            .padding(.horizontal, 4)
                            GrillaPrioridad(columnas: 3, espacio: 12) {
                                FichasAhora(m: m, hoja: $hoja)
                            }
                            .environment(\.fichaFila, FichaFila.activa)
                        }
                        .grupo()
                    }
                    DatosPared(ir: ir)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Icono(nombre: "mdi:floor-plan", tam: 20).foregroundStyle(.secondary)
                            Text("Habitaciones").font(.title2.bold())
                            Spacer()
                            Button { ir("luces") } label: {
                                HStack(spacing: 4) {
                                    Text("Luces").font(.subheadline.weight(.medium))
                                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.tocable)
                        }
                        .padding(.horizontal, 4)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                            ForEach(piezas) { p in TarjetaPiezaPared(p: p) { abrir(p) } }
                        }
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity)
            ScrollView {
                VStack(spacing: 14) {
                    FlujoInicioPared()
                    if let a = autoPrincipal {
                        AutoResumen(a: a).grupo()
                    }
                    AlarmaPared()
                    FlujosPared()
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .frame(width: 360)
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .task {   // DEBUG (capturas): HOGAR_HOJA=ronda abre Ronda en la pared
            if ProcessInfo.processInfo.environment["HOGAR_HOJA"] == "ronda" { try? await Task.sleep(for: .seconds(2)); abrirHoja(.ronda) }
        }
        .onChange(of: hoja) { _, h in
            guard let h else { return }
            abrirHoja(h)
            hoja = nil
        }
        .sheet(item: $pieza) { p in
            NavigationStack { PiezaView(pieza: p).toolbar { Button("Listo") { pieza = nil } } }
                .environment(nav)
                .hojaGrande()
        }
        .sheet(isPresented: $avisos) {
            NavigationStack { ListaAtencion().toolbar { Button("Listo") { avisos = false } } }.environment(nav)
        }
    }

    /// Abre cualquier ficha de «Ahora» en su destino completo (sección del dock o panel lateral derecho).
    private func abrirHoja(_ h: Hoja) {
        switch h {
        case .luces: ir("luces")
        case .clima: ir("clima")
        case .seguridad: ir("seguridad")
        case .ronda:
            // 1.29.1 (crash del iPad 1.29.0): el Navegador va FUERA de la pila; dentro, la pieza empujada (PiezaPlanoView) no lo veía
            Presentador.hoja(casa) { NavigationStack { RondaView() }.environment(Navegador()) }
        case .ventanas:
            Presentador.hoja(casa) { NavigationStack { VentanasAbiertas() }.environment(Navegador()) }
        case .alarma:
            Presentador.hoja(casa) { NavigationStack { ScrollView { PanelAlarma().padding() }.background(Color(uiColor: .systemGroupedBackground)).navigationTitle("Alarma") } }
        case .musica:
            Presentador.hoja(casa) { NavigationStack { MusicaView() }.environment(Navegador()) }
        case .estacion:
            Presentador.hoja(casa) { NavigationStack { EstacionView() }.environment(Navegador()) }
        case .wallbox:
            Presentador.hoja(casa) { NavigationStack { ScrollView { WallboxPanel().padding() }.background(Color(uiColor: .systemGroupedBackground)).navigationTitle("Wallbox") } }
        case .atencion:
            abrirAvisos()
        case .presencia:
            Presentador.hoja(casa) { NavigationStack { PresenciaView() }.environment(Navegador()) }
        case .empalme:
            EmpalmeVista.abrir(casa)
        }
    }

    /// La pieza en el panel lateral (su pop-up del Hogar; 0.77, antes a pantalla completa); sin pop-up, la vista nativa.
    private func abrir(_ p: Manifiesto.Pieza) {
        if let h = p.orden.map({ "#" + $0 }), casa.popups[h] != nil { nav.ruta.append(.popup(h)); return }
        if PanelLateral.posible {
            PanelLateral.shared.mostrar(ruta: .pieza(p.id))
        } else { pieza = p }
    }

    private func abrirAvisos() {
        if PanelLateral.posible {
            Presentador.hoja(casa) { NavigationStack { ListaAtencion().navigationTitle("Avisos") }.environment(Navegador()) }
        } else { avisos = true }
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
        let x = FilaMedidas.pared
        let forma = RoundedRectangle(cornerRadius: FilaMedidas.radio * x, style: .continuous)
        Button(action: abrir) {
            HStack(spacing: FilaMedidas.espacio * x) {
                CirculoFila(icono: p.icono, color: Color.hogar("amber"), activo: prendidas > 0, escala: x)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.nombreCorto).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(subtitulo(prendidas, temp)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 56)   // el botón de luces
            }
            .frame(minHeight: FilaMedidas.contenido * x + 12)
            .padding(.horizontal, FilaMedidas.margenH * x).padding(.vertical, FilaMedidas.margenV * x)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(prendidas > 0 ? Color.hogar("amber").opacity(0.18) : Color(uiColor: .secondarySystemGroupedBackground), in: forma)
            .contentShape(forma)
        }
        .buttonStyle(.tocable)
        .overlay(alignment: .trailing) {
            if !p.luces.isEmpty {
                Button { alternar(prendidas > 0) } label: {
                    Icono(nombre: prendidas > 0 ? "mdi:lightbulb-on" : "mdi:lightbulb-outline", tam: 26)
                        .foregroundStyle(prendidas > 0 ? Color.white : .primary)
                        .frame(width: 56, height: 56)
                        .background(prendidas > 0 ? Color.hogar("amber") : Color.secondary.opacity(0.14), in: Circle())
                }
                .buttonStyle(.tocable)
                .padding(.trailing, FilaMedidas.margenH * FilaMedidas.pared)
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
            Button {
                if PanelLateral.posible {   // en la pared, al panel lateral (0.77)
                    Presentador.hoja(casa) {
                        NavigationStack {
                            ScrollView { PanelAlarma(entidad: id).padding() }
                                .background(Color(uiColor: .systemGroupedBackground))
                                .navigationTitle("Alarma")
                        }
                    }
                } else { abierta = true }
            } label: {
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
        let items = casa.lineas(Dinamica.atencion)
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
                    RelojEnergia(tam: 200).padding(.top, 30)   // 1.57.0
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
    @AppStorage("pared.brillo.fotos") private var fotos = 0.45   // 1.61.0
    @State private var despertar = ControlPared.shared.modoDespertar   // 1.61.0
    @AppStorage("pared.reposo.min") private var minReposo = 2.0
    @AppStorage("pared.reposo.estilo") private var estiloReposo = "cuadro"
    @AppStorage("pared.reposo.noche") private var estiloNoche = "casa"   // 1.62.0
    @AppStorage("pared.inicio.min") private var minInicio = 5.0
    @State private var camara = ControlPared.shared.usarCamara
    @State private var sensibilidad = ControlPared.shared.sensibilidad
    @State private var verReposo = false

    var body: some View {
        Form {
            Section {
                Toggle("Modo pared", isOn: Binding(get: { !apagado }, set: { apagado = !$0 }))
            } footer: {
                NotaInfo(texto: "Menú lateral, pantalla siempre encendida y vuelta al inicio. Se aplica al volver a abrir la app.")
            }
            Section {
                Picker("En reposo", selection: $estiloReposo) {
                    Text("Fotos de este día").tag("cuadro")
                    Text("La casa").tag("plano")
                    Text("Reloj").tag("reloj")
                }
                Picker("De noche", selection: $estiloNoche) {   // 1.62.0
                    Text("La casa, a oscuras").tag("casa")
                    Text("Reloj rojo").tag("rojo")
                }
                // 1.51.2 (dueño: «me hubiese encantado poder ver cómo se veía en reposo»)
                Button("Ver reposo") { verReposo = true }
            } footer: {
                NotaInfo(texto: "La casa: el plano con las luces y el clima de cada pieza y la hora chica. Reloj: la hora grande. De noche (23:30 → amanecer) manda «De noche»: la casa a oscuras con el brillo del reposo, o el reloj rojo tenue con alarma, puerta y personas. «Ver reposo» lo muestra ahora; tócalo para volver.")
            }
            Section {
                Picker("Despertar con", selection: $despertar) {
                    Text("Un saludo con la mano").tag("saludo")
                    Text("Acercarse").tag("acercarse")
                    Text("Solo tocarla").tag("toque")
                }
                .onChange(of: despertar) { _, v in ControlPared.shared.modoDespertar = v }
            } header: {
                Text("Despertar")
            } footer: {
                NotaInfo(texto: "Saludo: levanta la mano abierta frente a la cámara (los dedos estirados, 1 segundo); pasar o acercarse no la prende, así se alcanza a ver la foto o la pantalla de noche. Acercarse: como antes, cualquier movimiento o una cara. El timbre la despierta siempre.")
            }
            Section("Brillo") {
                deslizador("De día", $dia, 0.2...1)
                deslizador("De noche", $noche, 0.05...0.8)
                deslizador("Fotos (máximo)", $fotos, 0.05...0.9)   // 1.64.0: techo; baja con la luz de la pieza y sube con alguien
                deslizador("En reposo", $reposo, 0...0.3)
            }
            Section {
                Stepper("Reposo tras \(Int(minReposo)) min sin nadie", value: $minReposo, in: 1...30)
                Stepper("Volver al inicio tras \(Int(minInicio)) min", value: $minInicio, in: 1...30)
                Toggle("Despertar con la cámara frontal", isOn: $camara)
                    .onChange(of: camara) { _, v in ControlPared.shared.cambiarCamara(v) }
                Picker("Sensibilidad al movimiento", selection: $sensibilidad) {
                    Text("Alta").tag("alta"); Text("Media").tag("media"); Text("Baja").tag("baja")
                }
                .onChange(of: sensibilidad) { _, v in ControlPared.shared.cambiarSensibilidad(v) }
                MedidorMovimiento(sensibilidad: sensibilidad)
            } header: {
                Text("Reposo")
            } footer: {
                NotaInfo(texto: "La cámara detecta movimiento o una cara para encender la pantalla. Las imágenes no se guardan ni salen del iPad. Sensibilidad: Alta = basta un cuadro con más del 4 % de la imagen cambiando (como antes); Media = 6 % en 2 cuadros seguidos (~0,7 s); Baja = 10 % en 3 cuadros seguidos (~1 s). Media y Baja ignoran los cuadros en que cambia el brillo de toda la imagen (sol, una luz que se prende, la cámara reajustándose). El medidor muestra en vivo cuánto cambia la imagen: mueve la mano o una cortina para ver qué lo dispara.")
            }
            Section("Sensores del iPad → HAOS") {
                let c = ControlPared.shared
                let d = UIDevice.current
                let bat = d.batteryLevel < 0 ? "–" : "\(Int((d.batteryLevel * 100).rounded())) %"
                let carga = d.batteryState == .charging ? "Cargando" : d.batteryState == .full ? "Llena" : d.batteryState == .unplugged ? "En batería" : "–"
                LabeledContent("Batería", value: "\(bat) · \(carga)")
                LabeledContent("Luz ambiente", value: c.luzLux.map { "\(Fmt.num($0, $0 < 10 ? 1 : 0)) lx" } ?? "–")
                LabeledContent("Movimiento", value: c.movimientoActivo ? (c.caraActiva ? "Cara detectada" : "Detectado") : "Quieto")
                LabeledContent("Último saludo", value: c.ultimoSaludo == .distantPast ? "–" : Fmt.hace(c.ultimoSaludo))
                LabeledContent("Cámara frontal", value: c.camaraActiva ? "Activa" : "Inactiva")
                LabeledContent("Temperatura", value: c.estadoTermico.capitalized)
            }
        }
        .navigationTitle("Pared")
        .fullScreenCover(isPresented: $verReposo) {
            Group { if estiloReposo == "reloj" { ReposoPared() } else if estiloReposo == "cuadro" { ReposoCuadro() } else { ReposoPlano() } }
                .onTapGesture { verReposo = false }
                .statusBarHidden()
        }
        .onChange(of: [dia, noche, reposo, fotos]) { _, _ in ControlPared.shared.preferenciasCambiaron() }
    }

    private func deslizador(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View {
        HStack {
            Text(t).frame(width: 90, alignment: .leading)
            Slider(value: v, in: r)
            Text("\(Int(v.wrappedValue * 100)) %").monospacedDigit().frame(width: 52, alignment: .trailing)
        }
    }
}

/// Franja de datos de Casa (0.77, actualizada 1.24.0): consumo ahora, clima interior / CO₂ y la salud del homelab.
/// El auto tiene su tarjeta completa en la columna derecha. Cada tarjeta lleva a su vista completa.
struct DatosPared: View {
    @Environment(Casa.self) private var casa
    let ir: (String) -> Void

    /// Lo que en sensor.hogar_atencion es del homelab (= hogar_paquete.DESCARTABLES + equipos del closet)
    static func problemasHomelab(_ items: [String]) -> [String] {
        items.filter { $0.range(of: "UPS|NAS|servicios web|contenedores|[Cc]loset|Equipos", options: .regularExpression) != nil }
    }

    var body: some View {
        let m = casa.manifiesto
        HStack(spacing: 14) {
            if let pid = m?.resumen.potencia, let w = casa.e(pid)?.numero {
                let hoy = casa.e(m?.resumen.kwh_hoy)?.numero
                let mes = casa.e(m?.ahora?.gasto_mes)?.numero
                let sub = [hoy.map { "\(Fmt.kwh($0)) hoy" }, mes.map { Fmt.pesos($0) + " mes" }].compactMap { $0 }.joined(separator: " · ")
                dato("mdi:flash", Fmt.watts(w), sub.isEmpty ? "Consumo ahora" : sub, color: .hogar("amber")) { ir("energia") }
            }
            clima
            homelab
        }
        .task { await casa.suscribirPlantilla(Dinamica.atencion) }
    }

    @ViewBuilder private var clima: some View {
        if let m = casa.manifiesto {
            let t = casa.e(m.resumen.temp)?.numero
            let h = casa.e(m.resumen.hum)?.numero
            let co2 = m.piezas.compactMap { $0.co2.flatMap { casa.e($0)?.numero } }.max()
            let sub = [h.map { "\(Fmt.num($0)) % hum." }, co2.map { "CO₂ \(Fmt.num($0)) ppm" }].compactMap { $0 }.joined(separator: " · ")
            let col: Color = co2.map { FichaPieza.colorCO2($0) } ?? .hogar("teal")
            if let t {
                dato("mdi:home-thermometer-outline", Fmt.grados(t), sub.isEmpty ? "Clima interior" : sub, color: col) { ir("clima") }
            }
        }
    }

    @ViewBuilder private var homelab: some View {
        if casa.manifiesto?.homelab.isEmpty == false {
            let p = Self.problemasHomelab(casa.lineas(Dinamica.atencion))
            let grave = p.contains { $0.contains("UPS en batería") || $0.contains("caídos") } || p.count > 1
            let color: Color = p.isEmpty ? .hogar("green") : grave ? .hogar("red") : .hogar("amber")
            dato("mdi:server", p.isEmpty ? "Todo bien" : p.count == 1 ? "1 problema" : "\(p.count) problemas",
                 p.first.map { "Homelab · \($0)" } ?? "Homelab", color: color) { ir("homelab") }
        }
    }

    private func dato(_ icono: String, _ valor: String, _ sub: String, color: Color, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Icono(nombre: icono, tam: 26).foregroundStyle(color)
                    .frame(width: 48, height: 48)
                    .background(color.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(valor).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1)
                    Text(sub).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 76)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.tocable)
    }
}

/// Menú lateral plegable (0.77): todas las secciones del menú del iPhone (en el orden de Ajustes → Menú, sin las que son
/// pestaña de otra sección ni la gestión), el sitio y Ajustes. Tocar fuera lo cierra.
struct MenuLateralPared: View {
    @Environment(Casa.self) private var casa
    let seccion: String
    @Binding var abierto: Bool
    let ir: (String) -> Void
    let ajustes: () -> Void

    private var destinos: [Destino] {
        // 1.0.5 (pedido del dueño: «todas las secciones como iOS»): el catálogo completo (Auto, Música, Baterías,
        // Dispositivos…), con el orden del cajón primero; antes solo lo elegido en el cajón y el usuario `pared` no veía Auto
        let c = Cajon.shared.efectivo(casa)
        var vistos = Set<String>()
        let todos = c.fila1 + c.fila2 + c.mas + Cajon.catalogo(casa)
            + [Destino(id: "dispositivos", nombre: "Dispositivos", icono: "mdi:devices")]
        return todos.filter { d in
            d.id != "inicio" && !Pestanas.fueraDeMas(d.id) && !d.id.hasPrefix("gestion-") && vistos.insert(d.id).inserted
        }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.25).ignoresSafeArea().onTapGesture { abierto = false }
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(casa.sitio.nombre).font(.largeTitle.bold())
                    Spacer()
                    Button { abierto = false } label: {
                        Image(systemName: "xmark").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                            .frame(width: 44, height: 44).background(Color.secondary.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.tocable)
                }
                SelectorVidrio(opciones: Sitio.todos.map { ($0, $0.nombre) }, seleccion: Binding(get: { casa.sitio }, set: { s in
                    abierto = false
                    PanelLateral.shared.cerrar(animado: false) { Task { await casa.cambiarSitio(s) } }
                }))
                ScrollView {
                    VStack(spacing: 4) {
                        fila(Destino(id: "casa", nombre: "Casa", icono: "mdi:home-outline"))
                        // 1.64.0 (dueño: «¿dónde quedó insights?»): segunda del menú, no perdida al final del catálogo
                        if let i = destinos.first(where: { $0.id == "resumen" }) { fila(i) }
                        ForEach(destinos.filter { $0.id != "resumen" }) { fila($0) }
                    }
                }
                .scrollIndicators(.hidden)
                Button { abierto = false; ajustes() } label: {
                    Label("Ajustes", systemImage: "gearshape").font(.title3).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
            }
            .padding(22)
            .frame(width: 360)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .transition(.move(edge: .leading))
        }
    }

    private func fila(_ d: Destino) -> some View {
        let activo = d.id == seccion
        return Button { abierto = false; ir(d.id) } label: {
            HStack(spacing: 14) {
                Icono(nombre: d.icono, tam: 26).frame(width: 34)
                Text(d.nombre).font(.title3.weight(activo ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .foregroundStyle(activo ? Color.accentColor : .primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 54)
            .background(activo ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.tocable)
    }
}


/// Batería de este iPad (1.22.0): ícono y % en gris; ámbar bajo 20 %, verde con el rayo cargando. Se refresca con el reloj.
struct BateriaPared: View {
    var body: some View {
        let d = UIDevice.current
        let nivel = d.batteryLevel < 0 ? nil : Int((d.batteryLevel * 100).rounded())
        let cargando = d.batteryState == .charging || d.batteryState == .full
        let color: Color = cargando ? .hogar("green") : (nivel ?? 100) < 20 ? .hogar("amber") : .secondary
        HStack(spacing: 6) {
            Image(systemName: cargando ? "battery.100percent.bolt" : simbolo(nivel)).symbolRenderingMode(.hierarchical)
            Text(nivel.map { "\($0) %" } ?? "–").monospacedDigit()
            if cargando { Text(d.batteryState == .full ? "llena" : "cargando").foregroundStyle(.tertiary) }
        }
        .font(.callout).foregroundStyle(color)
        .onAppear { d.isBatteryMonitoringEnabled = true }
        .accessibilityLabel("Batería del iPad \(nivel.map { "\($0) por ciento" } ?? "sin dato")\(cargando ? ", cargando" : "")")
    }
    private func simbolo(_ n: Int?) -> String {
        guard let n else { return "battery.0percent" }
        return n >= 88 ? "battery.100percent" : n >= 63 ? "battery.75percent" : n >= 38 ? "battery.50percent" : n >= 13 ? "battery.25percent" : "battery.0percent"
    }
}


/// Flujo de la energía en el inicio de la pared (1.27.0, pedido del dueño: «en iPad quiero en el landing el flujo de energía»):
/// el mismo diagrama de Energía › Flujo (Terralta) o de Respaldo (Marbella), a 360 pt; tocarlo abre su pantalla completa.
struct FlujoInicioPared: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        if let m = casa.manifiesto, m.respaldo != nil || m.energia2 != nil {
            Button {
                Presentador.hoja(casa) {
                    Group { if m.respaldo != nil { NavigationStack { RespaldoPantalla() } } else { FlujoHoja().background(Color(uiColor: .systemGroupedBackground)) } }.environment(Navegador())
                }
            } label: {
                // 1.35.0 (propuesta aprobada por el dueño el 4-dic): la tarjeta horizontal de la portada de Energía (~120 pt) en vez
                // del árbol (~360 pt); el título «Energía» lleva el medidor del empalme. Tocar abre el flujo completo, como antes
                AhoraTarjeta(titulo: "Energía")
            }
            .buttonStyle(.tocable)
        }
    }
}

/// 1.51.2: cuánto cambia la imagen de la cámara ahora contra el umbral de la sensibilidad elegida, y qué causó el último despertar
struct MedidorMovimiento: View {
    let sensibilidad: String
    private let c = ControlPared.shared

    var body: some View {
        let p = DetectorPresencia.parametros(sensibilidad)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Cambio en la imagen")
                Spacer()
                Text(c.camaraActiva ? "\(Fmt.num(c.cambioVivo * 100, 1)) % · umbral \(Fmt.num(p.pct * 100, 0)) %" : "cámara inactiva")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule().fill(c.cambioVivo > p.pct ? Color.hogar("amber") : Color.hogar("green"))
                        .frame(width: g.size.width * min(1, c.cambioVivo / max(0.01, p.pct * 2)))
                    Rectangle().fill(Color.primary.opacity(0.6)).frame(width: 2).offset(x: g.size.width * 0.5 - 1)
                }
            }
            .frame(height: 8)
            if c.luzGlobalViva > p.global {
                Text("Cambio de brillo de toda la imagen (\(Fmt.num(c.luzGlobalViva, 0))): este cuadro no cuenta").font(.caption).foregroundStyle(.secondary)
            }
            if let t = c.ultimoDisparoT, let pct = c.ultimoDisparoPct {
                Text("Último despertar por movimiento: \(Fmt.hace(t)) · \(Fmt.num(pct * 100, 1)) % de la imagen" + (c.ultimoDisparoLuz.map { " · brillo general \(Fmt.num($0, 0))" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
