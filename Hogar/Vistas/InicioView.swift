import SwiftUI

/// Hojas que abren las fichas del inicio (como los pop-ups del Hogar web).
enum Hoja: String, Identifiable {
    case luces, ventanas, alarma, musica, wallbox, clima, atencion, presencia, estacion, seguridad, ronda, empalme
    var id: String { rawValue }
}

struct InicioView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @State private var ajustes = false
    /// 1.60.0 (idea 11): «pregúntale a la casa». DEBUG: `-preguntaDebug YES` la abre al arrancar
    @State private var pregunta = UserDefaults.standard.bool(forKey: "preguntaDebug")
    @State private var personalizar = ProcessInfo.processInfo.environment["HOGAR_PERSONALIZAR"] == "1"   // DEBUG: capturas
    @State private var hoja: Hoja? = ProcessInfo.processInfo.environment["HOGAR_HOJA"].flatMap(Hoja.init(rawValue:))   // DEBUG: capturas (HOGAR_HOJA=ronda)
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    /// Bloques del inicio (en el orden por defecto); Personalizar los reordena, oculta o suma secciones de otras vistas.
    static let bloques: [Unidad] = [("cabecera", "Saludo, familia y clima"),
                                    ("atencion", "Atención (alertas)"), ("ahora", "Ahora"), ("plano", "Casa (plano)"), ("auto", "Auto · Audi Q6"), ("auto_edge", "Auto · Ford Edge"), ("humedad", "Humedad (deshumidificador)"), ("aire", "Aire esta noche (CO₂)"), ("resumen", "Resumen de la casa"),
                                    ("energia", "Energía"), ("clima", "Clima interior"), ("favoritos", "Favoritos"),
                                    ("flujos", "Flujos"), ("habitaciones", "Habitaciones"), ("actividad", "Actividad")]
        .map { Unidad(id: $0.0, titulo: $0.1, nodos: []) }

    /// alto del cielo bajo el contenido: la cabecera (~250) + lo que va arriba de ella + lo que sube bajo la barra
    private var alturaCielo: CGFloat {
        let c = casa.manifiesto?.casa_modo
        return 380 + (c != nil && casa.e(c?.e)?.estado == "Cerrada" ? 76 : 0)
    }

    var body: some View {
        let p = Diseno.shared.de("inicio")
        ScrollView {
            Columnas(espacio: 16) {   // en la pared, los bloques en 2–3 columnas (0.77)
                EstadoConexion().anchoCompleto()
                VigilanteCasa().anchoCompleto()   // casa cerrada: desvíos o «todo en orden» (2026-11-21)
                AlertasAuto().anchoCompleto()   // bencina / batería baja (2026-11-13): persistente hasta descartar o hasta que el nivel suba
                    .task {   // DEBUG: HOGAR_HOJA=clima|luces|… abre esa hoja del inicio (capturas del simulador)
                        if let h = ProcessInfo.processInfo.environment["HOGAR_HOJA"].flatMap(Hoja.init(rawValue:)), hoja == nil {
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            hoja = h
                        }
                    }
                // DEBUG (capturas): HOGAR_BLOQUE=ahora dibuja solo ese bloque
                ForEach(Unidades.ordenar(Self.bloques, p, catalogo: PersonalizarView.catalogo(casa))
                    .filter { b in ProcessInfo.processInfo.environment["HOGAR_BLOQUE"].map { $0.isEmpty || $0 == b.id } ?? true }) { u in
                    bloque(u, p).layoutValue(key: AnchoCompletoPublico.self, value: u.id == "cabecera")
                }
            }
            // 1.18.1 (2026-11-28, «al entrar a Marbella se ve horrible»): el cielo iba pegado a la cabecera con un −110 fijo; con la
            // casa cerrada la ficha del vigilante queda arriba, el cielo bajaba (franja negra bajo la barra) y la tapaba. Ahora
            // cubre desde la barra de navegación todo el encabezado (vigilante, alertas y cabecera) y queda detrás de ellos.
            .background(alignment: .top) {
                if let w = casa.manifiesto?.resumen.clima {
                    TiempoAmbiente(entidad: w, capa: .fondo).frame(height: alturaCielo).padding(.horizontal, -16).padding(.top, -110)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color(uiColor: .systemGroupedBackground))   // los grupos del inicio van encima (2026-10-28)
        .refreshable { await casa.recargar() }
        .navigationTitle(casa.sitio.nombre)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Casa: Habitada | Cerrada bajo el nombre de la casa (2026-11-21, casa_modo.py)
            if casa.manifiesto?.casa_modo != nil { ToolbarItem(placement: .principal) { CasaModoTitulo() } }
            ToolbarItem(placement: .topBarLeading) {
                BotonCasa()
            }
            .sinFondoDeVidrio()   // sin la cápsula de vidrio de iOS 26 (dejaba la foto chica y con sombra negra)
            ToolbarItem(placement: .topBarTrailing) {
                HStack {
                    Button { pregunta = true } label: { Image(systemName: "bubble.left.and.text.bubble.right") }.accessibilityLabel("Pregúntale a la casa")
                    Button { personalizar = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Personalizar")
                    Button { ajustes = true } label: { Image(systemName: "gearshape") }
                }
            }
        }
        .sheet(isPresented: $pregunta) { PreguntaCasa().environment(casa) }
        .sheet(isPresented: $personalizar) {
            PersonalizarView(vista: "inicio", titulo: "Inicio", base: Self.bloques, permiteTiles: false)
        }
        .sheet(isPresented: $ajustes) { AjustesView() }
        .sheet(item: $hoja) { h in
            NavigationStack {
                Group {
                    switch h {
                    case .luces: LucesView()
                    case .ventanas: VentanasAbiertas()
                    case .alarma: ScrollView { PanelAlarma().padding() }.navigationTitle("Alarma")
                    case .seguridad: SeguridadView()
                    case .musica: MusicaView()
                    case .estacion: EstacionView()
                    case .wallbox: ScrollView { WallboxPanel().padding() }.navigationTitle("Wallbox")
                    case .clima: ClimaView()
                    case .atencion: ListaAtencion()
                    case .presencia: PresenciaView()
                    case .ronda: RondaView()
                    case .empalme: EmpalmeVista()
                    }
                }
                .toolbar { Button("Listo") { hoja = nil } }
            }
            .environment(nav)   // las hojas no heredan el navegador: sin esto, Clima (menús del A/C) botaba la app
            .presentationDetents(h == .ronda || h == .empalme ? [.large] : [.medium, .large]).hojaOpaca()
        }
    }

    @ViewBuilder
    private func bloque(_ u: Unidad, _ p: PrefsVista) -> some View {
        if u.id.hasPrefix("x:") {
            BloqueNodos(nodos: Unidades.conTiles(u.nodos, unidad: u.id, p))
        } else if let m = casa.manifiesto {
            switch u.id {
            case "cabecera": Cabecera(cfg: cabeceraWeb, cielo: false)
            case "atencion":   // 1.58.0: quien viene llegando, arriba de las alertas
                VStack(spacing: 10) { LlegadasInicio(); BitacoraCerrada(); TarjetaMes(); Atencion { hoja = .atencion } }   // 1.59.0 bitácora · 1.60.0 tarjeta del mes
            case "ahora":
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Ahora").font(.title3.bold()).padding(.horizontal, 4)
                        GrillaPrioridad(columnas: FichaFila.activa ? (Pared.activo ? 3 : 2) : 3, espacio: 10) { FichasAhora(m: m, hoja: $hoja) }.environment(\.fichaFila, FichaFila.activa)   // de lo más relevante a lo menos (31-oct)
                    }
                    .grupo()
            case "plano": PlanoCasa(abrirRonda: { hoja = .ronda }).grupo()
            case "auto":   // el Q6 (o el único auto de un manifiesto viejo); el Edge tiene su propio bloque para poder ocultarlo (2026-11-13)
                if let a = casa.autos.first(where: { $0.id == nil || $0.id == "q6" }) { AutoResumen(a: a).grupo() }
            case "auto_edge":
                if let a = casa.autos.first(where: { $0.id == "edge" }) { AutoResumen(a: a).grupo() }
            case "humedad": if m.ahora?.deshum_control != nil { HumedadBanda().grupo(alerta: HumedadBanda.falla(casa)) }
            case "aire": if m.ahora?.co2_noche != nil { AireBanda().grupo() }
            case "resumen": ResumenCasa()
            case "energia":
                    VStack(alignment: .leading, spacing: 10) {
                        encabezado("Energía", "mdi:lightning-bolt", destino: "energia")
                        GrillaFichas { energia(m) }
                        if !Pared.activo { RelojEnergiaTarjeta() }   // 1.58.0: las últimas 24 h (en la pared va en el reposo)
                    }
                    .grupo()
            case "clima":
                    VStack(alignment: .leading, spacing: 10) {
                        encabezado("Clima", "mdi:home-thermometer-outline", destino: "aire")
                        GrillaFichas { clima(m) }
                    }
                    .grupo()
            case "favoritos": Favoritos().environment(\.seccionEnGrupo, true)
            case "flujos": Flujos().environment(\.seccionEnGrupo, true)
            case "habitaciones":
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Habitaciones").font(.title3.bold()).padding(.horizontal, 4)
                        PiezasMini()
                    }
                    .grupo()
            case "actividad": ActividadReciente().grupo()
            default: EmptyView()
            }
        }
    }

    /// Configuración de hogar-cabecera del web (personas); si no viene, la familia por defecto.
    private var cabeceraWeb: Nodo {
        func buscar(_ x: Any) -> Nodo? {
            if let d = x as? Nodo {
                if d.s("t") == "nativo", d.s("k") == "cabecera" { return d.n("cfg") }
                for v in d.values { if let r = buscar(v) { return r } }
            } else if let a = x as? [Any] {
                for v in a { if let r = buscar(v) { return r } }
            }
            return nil
        }
        return casa.vistas["inicio"].flatMap { buscar($0) } ?? [:]
    }

    private func encabezado(_ t: String, _ i: String, destino: String) -> some View {
        Button { navegar(destino, casa: casa, nav: nav) } label: {
            HStack(spacing: 6) {
                Icono(nombre: i, tam: 17).foregroundStyle(.secondary)
                Text(t).font(.title3.bold())
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                Spacer()
            }
            .padding(.horizontal, 4)
        }
        .buttonStyle(.tocable)
    }

    @ViewBuilder
    private func energia(_ m: Manifiesto) -> some View {
        let r = m.resumen
        abrir(r.potencia) {
            Ficha(icono: "mdi:home-lightning-bolt-outline", valor: Fmt.watts(casa.e(r.potencia)?.numero),
                  etiqueta: casa.e(r.precio)?.numero.map { "$\(Fmt.num($0))/kWh" } ?? "Casa", color: .hogar("amber"))
        }
        abrir(r.kwh_hoy) {
            Ficha(icono: "mdi:calendar-today", valor: Fmt.kwh(casa.e(r.kwh_hoy)?.numero),
                  etiqueta: "Hoy " + Fmt.pesos(casa.e(r.gasto_hoy)?.numero), color: .hogar("blue"))
        }
        abrir(m.ahora?.gasto_mes) {
            Ficha(icono: "mdi:cash-multiple", valor: Fmt.pesos(casa.e(m.ahora?.gasto_mes)?.numero), etiqueta: "Este mes",
                  color: .hogar("green"))
        }
    }

    @ViewBuilder
    private func clima(_ m: Manifiesto) -> some View {
        let r = m.resumen
        abrir(r.temp) {
            Ficha(icono: "mdi:home-thermometer-outline", valor: Fmt.grados(casa.e(r.temp)?.numero), etiqueta: "Interior",
                  color: .hogar("green"))
        }
        abrir(r.hum) {
            Ficha(icono: "mdi:water-percent", valor: "\(Fmt.num(casa.e(r.hum)?.numero)) %", etiqueta: "Humedad", color: .hogar("blue"))
        }
        let co2s = m.piezas.compactMap { p in p.co2.flatMap { id in casa.e(id)?.numero.map { (id, $0) } } }
        if let co2 = co2s.max(by: { $0.1 < $1.1 }) {
            abrir(co2.0) {
                Ficha(icono: "mdi:molecule-co2", valor: "\(Fmt.num(co2.1)) ppm", etiqueta: "CO₂ máx.", color: FichaPieza.colorCO2(co2.1))
            }
        } else if let w = casa.e(r.clima) {
            Ficha(icono: Self.iconoClima(w.estado), valor: Fmt.grados(w.num("temperature")), etiqueta: Self.clima(w.estado),
                  color: .hogar("teal"))
        }
    }

    private func abrir<C: View>(_ id: String?, @ViewBuilder _ c: () -> C) -> some View {
        Button { if let id { nav.entidad = id } } label: { c() }.buttonStyle(.tocable)
    }

    static func alarma(_ s: String) -> String {
        ["disarmed": "Desarmada", "armed_away": "Ausente", "armed_home": "En casa", "armed_night": "Noche",
         "arming": "Armando", "pending": "Entrada", "triggered": "¡Disparada!", "unavailable": "Sin señal",
         "unknown": "Sin datos"][s] ?? s
    }

    static func colorAlarma(_ s: String) -> Color {
        ["triggered", "pending"].contains(s) ? .hogar("red") : s == "arming" ? .hogar("amber")
            : s.hasPrefix("armed") ? .hogar("green") : .hogar("grey")
    }

    static func clima(_ s: String) -> String {
        ["sunny": "Despejado", "clear-night": "Despejado", "partlycloudy": "Parcial", "cloudy": "Nublado", "rainy": "Lluvia",
         "pouring": "Lluvia fuerte", "fog": "Niebla", "windy": "Viento", "snowy": "Nieve", "lightning": "Tormenta",
         "lightning-rainy": "Tormenta"][s] ?? s
    }

    static func iconoClima(_ s: String) -> String {
        ["sunny": "mdi:weather-sunny", "clear-night": "mdi:weather-night", "partlycloudy": "mdi:weather-partly-cloudy",
         "cloudy": "mdi:weather-cloudy", "rainy": "mdi:weather-rainy", "pouring": "mdi:weather-pouring",
         "fog": "mdi:weather-fog", "windy": "mdi:weather-windy"][s] ?? "mdi:weather-cloudy"
    }
}

/// «Ahora»: mismas reglas de visibilidad que hogar_tarjetas.ahora() del Hogar web.
struct FichasAhora: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let m: Manifiesto
    @Binding var hoja: Hoja?

    var body: some View {
        let r = m.resumen
        let a = m.ahora
        if let al = casa.e(r.alarma) {
            detalle(al.id) {
                Ficha(icono: "mdi:shield-home-outline", valor: InicioView.alarma(al.estado), etiqueta: "Alarma",
                      color: InicioView.colorAlarma(al.estado))
            }
            .prioridad(al.estado == "triggered" ? 300 : al.estado.hasPrefix("armed") ? 12 : 8)
        }
        if let sm = m.seguridad?.sismografo, casa.e(sm["n1"])?.estado == "on" {   // mientras dura el evento
            let fuerte = casa.e(sm["n2"])?.estado == "on"
            detalle(sm["n1"]!) {
                Ficha(icono: "mdi:pulse", valor: fuerte ? "Sismo fuerte" : "Sismo en curso", etiqueta: "Sismógrafo",
                      color: .hogar(fuerte ? "red" : "amber"))
            }
            .prioridad(290)
        }
        if let ag = casa.e(r.agua), ag.estado == "closed" {
            detalle(ag.id) { Ficha(icono: "mdi:water-off", valor: "Cerrada", etiqueta: "Agua", color: .hogar("red")) }.prioridad(250)
        }
        if let p = casa.e(r.puerta) {
            detalle(p.id) {
                Ficha(icono: p.estado == "on" ? "mdi:door-open" : "mdi:door-closed", valor: p.estado == "on" ? "Abierta" : "Cerrada",
                      etiqueta: "Puerta", color: p.estado == "on" ? .hogar("amber") : .hogar("green"))
            }
            .prioridad(p.estado == "on" ? 95 : 3)
        }
        // 1.28.0: Ronda (lo que quedó encendido o abierto, sobre el plano); sube de noche si hay algo pendiente
        if m.plano != nil {
            // 1.49.0: Casa en vivo; sube con algo para mirar (alertas arriba de todo)
            let m = casa.paraMirar(), n = m.abiertas + m.alertas.count
            boton(.ronda) { FichaRonda() }
                .prioridad(!m.alertas.isEmpty ? 96 : n == 0 ? 2 : 18 + Double(n) / 2)
        }
        if let n = casa.e(r.luces)?.numero, n > 0 {
            boton(.luces) {
                Ficha(icono: "mdi:lightbulb-group", valor: "\(Int(n)) \(n == 1 ? "prendida" : "prendidas")", etiqueta: "Luces",
                      color: .hogar("amber"))
            }
            .prioridad(20 + n)
        }
        // 2026-11-06 (pedido del dueño: «una puerta abierta pero son dos»): la ficha contaba solo ventanas
        // (sensor.hogar_ventanas_abiertas) y la hoja lista todas las aperturas; ahora cuenta lo mismo que la hoja.
        // 2026-11-07 (pedido del dueño: «2 abiertas · 1 ventana · 1 pu…» cortado): como las demás fichas, el valor dice
        // DÓNDE (la pieza, o «N abiertas» si son varias piezas) y la etiqueta QUÉ, en palabras que caben.
        // 2026-11-23: sin las que están en pausa (bypass de Ajax: la ventana del comedor de Marbella vive abierta)
        let abiertos = casa.abiertas()
        let nv = abiertos.isEmpty ? Int(casa.e(r.ventanas)?.numero ?? 0) : abiertos.filter { $0.1.tipo == "ventana" }.count
        let np = abiertos.count - abiertos.filter { $0.1.tipo == "ventana" }.count
        if nv + np > 0 {
            let n = nv + np
            let piezas = Array(NSOrderedSet(array: abiertos.map(\.0.nombreCorto))) as? [String] ?? []
            let que = nv > 0 && np > 0 ? (n == 2 ? "Ventana y puerta" : "\(n) abiertas")
                : np > 0 ? (np == 1 ? "Puerta abierta" : "\(np) puertas") : (nv == 1 ? "Ventana abierta" : "\(nv) ventanas")
            let valor = piezas.count == 1 ? piezas[0] : piezas.count == 2 && n == 2 ? "\(piezas[0]) · \(piezas[1])" : "\(n) abiertas"
            let etiqueta = valor == "\(n) abiertas" ? (nv > 0 && np > 0 ? "Ventanas y puertas" : np > 0 ? "Puertas" : "Ventanas") : que
            boton(.ventanas) {
                Ficha(icono: nv == 0 ? "mdi:door-open" : "mdi:window-open-variant",
                      valor: valor, etiqueta: etiqueta, color: .hogar("blue"))
            }
            .prioridad(60 + Double(n))
        }
        // 1.54.0: empalme sobre el umbral (ha_automations/empalme_alerta.py): arriba de todo mientras dure, abre su hoja
        if let e2 = casa.manifiesto?.energia2, let al = e2.alerta, let nv = casa.e(al.nivel)?.estado, nv == "Alto" || nv == "Crítico" {
            let amp = casa.e(e2.corriente)?.numero ?? 0, cap = e2.capacidad_a ?? 40, rojo = nv == "Crítico"
            boton(.empalme) {
                Ficha(icono: rojo ? "mdi:flash-alert" : "mdi:transmission-tower", valor: "\(Fmt.num(amp)) A · \(Fmt.num(amp / cap * 100)) %",
                      etiqueta: rojo ? "Empalme al límite" : "Empalme alto", color: .hogar(rojo ? "red" : "amber"))
            }
            .prioridad(rojo ? 210 : 120)
        }
        if let pe = casa.e(r.personas) {
            boton(.presencia) {
                Ficha(icono: "mdi:account-group-outline", valor: pe.estado == "0" ? "Casa vacía" : "\(pe.estado) en casa",
                      etiqueta: "Personas", color: .hogar("indigo"))
            }
            .prioridad(15)
        }
        if let a {
            if (casa.e(a.parlantes_activos)?.numero ?? 0) > 0 {
                let activo = casa.e(casa.e(a.parlante_activo)?.estado)
                boton(.musica) {
                    Ficha(icono: "mdi:speaker-play", valor: activo?.nombre ?? "Sonando", etiqueta: "Música", color: .hogar("blue"))
                }
                .prioridad(35)
            }
            if let px = casa.e(a.plex)?.numero, px > 0 {
                boton(.musica) { Ficha(icono: "mdi:plex", valor: "\(Int(px)) en curso", etiqueta: "Plex", color: .hogar("amber")) }.prioridad(34)
            }
            ForEach(a.lavanderia, id: \.e) { l in
                if let e = casa.e(l.e), !["Apagada", "unavailable", "unknown"].contains(e.estado) {
                    detalle(l.e) { Ficha(icono: l.n == "Lavadora" ? "mdi:washing-machine" : "mdi:tumble-dryer",
                          valor: ["Terminó": "Lista", "Antiarrugas": "Lista · vueltas"][e.estado] ?? e.estado, etiqueta: l.n,
                          color: .hogar(["Lavando": "blue", "Secando": "orange", "Terminó": "green", "Antiarrugas": "green",
                                         "Ropa adentro": "amber"][e.estado] ?? "grey")) }
                    .prioridad(["Terminó", "Antiarrugas", "Ropa adentro"].contains(e.estado) ? 75 : 50)
                }
            }
            ForEach(a.cocina, id: \.e) { c in
                if let w = casa.e(c.e)?.numero, w > 40 {
                    detalle(c.e) { Ficha(icono: c.i, valor: Fmt.watts(w), etiqueta: c.n, color: .hogar("orange")) }.prioridad(55 + Self.consumo(w))
                }
            }
            if casa.e(a.lavavajillas)?.estado == "on", let lv = a.lavavajillas {
                detalle(lv) { Ficha(icono: "mdi:dishwasher", valor: Self.lavavajillas(casa, lv), etiqueta: "Lavavajillas", color: .hogar("blue")) }.prioridad(50)
            }
            if let rb = casa.e(a.aspiradora), !["docked", "unavailable", "unknown"].contains(rb.estado) {
                detalle(rb.id) { Ficha(icono: "mdi:robot-vacuum", valor: ["cleaning": "Limpia", "returning": "Vuelve", "idle": "En pausa",
                                                         "error": "Error", "paused": "En pausa"][rb.estado] ?? rb.estado,
                      etiqueta: "Robot", color: rb.estado == "error" ? .hogar("red") : .hogar("blue")) }
                .prioridad(rb.estado == "error" ? 200 : 45)
            }
            if let wb = a.wallbox, let w = casa.e(wb.p)?.numero, w > 200 {
                boton(.wallbox) {
                    Ficha(icono: "mdi:ev-station", valor: Fmt.watts(w), etiqueta: "Wallbox · \(WallboxPanel.amperes(casa, wb))",
                          color: .hogar("green"))
                }
                .prioridad(40 + Self.consumo(w))
            }
            // con la banda de humedad visible (1.0.8) la ficha sobra (2026-11-21, pedido del dueño); vuelve si se oculta la banda
            if let dh = a.deshumidificador, let e = casa.e(dh),
               a.deshum_control == nil || Diseno.shared.de("inicio").ocultas.contains("humedad") {
                // las piezas húmedas arriba (sobre la meta del equipo); si ninguna lo está, la más húmeda
                let meta = e.num("humidity") ?? 60
                let hums = m.piezas.filter(\.habitacional).compactMap { p in casa.e(p.hum)?.numero.map { (p.nombreCorto, $0) } }
                    .sorted { $0.1 > $1.1 }
                let humedas = hums.filter { $0.1 > meta }
                let estadoDh = EstadoDeshum.de(casa, dh, a.deshum_secando)
                let on = e.disponible ? estadoDh.texto : "sin señal"
                let tope = (humedas.first ?? hums.first).map { "\(Int($0.1.rounded())) %" } ?? "–"
                // bloqueado por fuga (2026-11-21): la ficha lo dice en rojo y arriba; el detalle trae el botón Rearmar
                let bloqueo = a.deshum_bloqueo.flatMap { casa.e($0)?.estado } == "on"
                // programa (1.0.7): depósito lleno arriba en ámbar; deshabilitado abajo y gris; pausa por ventana de Antonia
                let prog = a.deshum_programa.flatMap { casa.e($0)?.estado }.flatMap(ProgramaDeshum.init(rawValue:))
                let lleno = a.deshum_deposito.flatMap { casa.e($0)?.estado } == "on"
                let pausa = a.deshum_pausa.flatMap { casa.e($0)?.estado } == "on"
                let deshab = prog == .deshabilitado
                let sub = bloqueo ? "Bloqueado por fuga"
                    : lleno ? (prog == .deposito ? "Vaciar el depósito" : "Revisar el desagüe")
                    : deshab ? "Deshumidificador deshabilitado"
                    : pausa ? "En pausa · ventana abierta"
                    : humedas.count == 1 ? "\(humedas[0].0) · \(on)" : humedas.count > 1 ? "\(humedas.count) húmedas · \(on)" : "Deshum. · \(on)"
                let icono = bloqueo ? "mdi:water-alert" : lleno ? "mdi:cup-water" : deshab ? "mdi:air-humidifier-off"
                    : pausa ? "mdi:window-open-variant" : "mdi:air-humidifier"
                let color: Color = bloqueo ? .hogar("red") : lleno ? .hogar("amber") : deshab ? .secondary
                    : humedas.isEmpty || pausa ? .hogar("teal") : .hogar("blue")
                detalle(dh) {
                    Ficha(icono: icono, valor: tope, etiqueta: sub,
                          color: color, activa: bloqueo || lleno || (!deshab && (estadoDh == .secando || !humedas.isEmpty)),
                          insignia: estadoDh == .secando && !bloqueo && !lleno ? (icono: "mdi:water-minus", color: Climatizacion.frio) : nil)
                }
                .prioridad(bloqueo ? 90 : lleno ? 85 : deshab ? 12 : humedas.isEmpty ? 18 : 65)
            }
            if let st = a.estacion, let t = casa.e(st["temp"])?.numero {
                boton(.estacion) {
                    // la estación reemplaza a la ficha del pronóstico: su ícono es la condición de ahora
                    let (icono, sub, color) = EstacionView.relevante(casa, st)
                    let cond = casa.e(r.clima).map { InicioView.iconoClima($0.estado) }
                    Ficha(icono: icono == "mdi:weather-partly-cloudy" ? (cond ?? icono) : icono, valor: Fmt.grados(t), etiqueta: sub, color: color)
                }
                .prioridad(10)
            }
            // sin estación (Terralta): «Exterior» desde el pronóstico, con lo mismo que importa (viento, UV, lluvia)
            if a.estacion == nil, let w = casa.e(r.clima), let x = EstacionView.exteriorPronostico(w) {
                boton(.clima) { Ficha(icono: x.icono, valor: x.valor, etiqueta: x.sub, color: x.color) }
                    .prioridad(10)
            }
            if let d = casa.e(a.depto)?.numero, let id = a.depto {
                detalle(id) { Ficha(icono: "mdi:home-city-outline", valor: Fmt.watts(d), etiqueta: "Depto", color: .hogar("amber")) }.prioridad(25 + Self.consumo(d))
            }
            // con el auto cargando, también el total del empalme (como el web)
            if let wb = a.wallbox, (casa.e(wb.p)?.numero ?? 0) > 200, let rd = a.red, let t = casa.e(rd)?.numero {
                detalle(rd) { Ficha(icono: "mdi:transmission-tower", valor: Fmt.watts(t), etiqueta: "Total", color: .hogar("orange")) }.prioridad(24 + Self.consumo(t))
            }
        }
        if let c = m.clima {
            ForEach([(c.aire, "A/C", "mdi:air-conditioner", "frio", "mdi:snowflake"),
                     (c.calefaccion_activa, "Calefacción", "mdi:radiator", "calor", "mdi:fire")],
                    id: \.1) { ent, nombre, icono, color, ins in
                if let e = casa.e(ent), (e.numero ?? 0) > 0 {
                    let l = (e.attrs["piezas"] as? [String]) ?? []
                    // calefacción con caldera medida (attr «quemando», 2026-11-21): la llama solo si la caldera quema de verdad;
                    // si no, las piezas piden calor pero la caldera está en pausa → «Pide calor» sin llama
                    let q = e.attrs["quemando"].map { "\($0)".lowercased() == "true" || "\($0)" == "1" }
                    boton(.clima) {
                        Ficha(icono: icono, valor: l.count == 1 ? l[0] : "\(l.count) hab.",
                              etiqueta: q == nil ? nombre : (q! ? "Calentando" : "Pide calor"),
                              color: .hogar(color),
                              insignia: q == false ? nil : (icono: ins, color: color == "calor" ? Climatizacion.calor : Climatizacion.frio))
                    }
                    .prioridad(40)
                }
            }
        }
        ForEach(m.piezas) { p in
            if let f = p.purificador, casa.e(f)?.estado == "on" {
                Button { nav.entidad = f } label: {
                    Ficha(icono: "mdi:air-purifier", valor: casa.e(f)?.texto("preset_mode") ?? "On", etiqueta: p.nombreCorto,
                          color: Climatizacion.ventilacion,
                          insignia: (icono: "mdi:fan", color: Climatizacion.ventilacion))
                }
                .buttonStyle(.tocable)
                .prioridad(30)
            }
            if let x = p.extractor, casa.e(x)?.estado == "on" {
                Button { nav.entidad = x } label: {
                    Ficha(icono: "mdi:fan", valor: "Extractor", etiqueta: p.nombreCorto,
                          color: Climatizacion.ventilacion,
                          insignia: (icono: "mdi:fan", color: Climatizacion.ventilacion))
                }
                .buttonStyle(.tocable)
                .prioridad(30)
            }
        }
    }

    private func boton<C: View>(_ h: Hoja, @ViewBuilder _ c: () -> C) -> some View {
        Button { hoja = h } label: { c() }.buttonStyle(.tocable)
    }

    /// Puntos por consumo (0–30): más watts, más arriba (6 kW o más = 30).
    /// «Hasta 17:52» con la hora de término estimada (Terralta, 2026-12-06: lavavajillas_fin_ciclo.py en el repo de stacks
    /// estima por el programa —2:50 / 3:35 / corto— y la ajusta en cada calentamiento); sin programa, «Lavando»
    static func lavavajillas(_ casa: Casa, _ lv: String) -> String {
        let base = lv.replacingOccurrences(of: "input_boolean.", with: "").replacingOccurrences(of: "_en_ciclo", with: "")
        guard ["2:50", "3:35", "Corto"].contains(casa.e("input_select.\(base)_programa")?.estado ?? ""),
              let ts = casa.e("input_datetime.\(base)_termina")?.attrs["timestamp"] as? NSNumber else { return "Lavando" }
        return "Hasta " + Fmt.hora24(Date(timeIntervalSince1970: ts.doubleValue))
    }

    static func consumo(_ w: Double) -> Double { min(max(w, 0), 6000) / 200 }

    /// Ficha que abre el detalle universal de su entidad (gráfico, extremos, controles o registro).
    private func detalle<C: View>(_ id: String, @ViewBuilder _ c: () -> C) -> some View {
        Button { nav.entidad = id } label: { c() }.buttonStyle(.tocable)
    }
}

/// Alertas activas (sensor.hogar_atencion): humo, CO, agua, UPS, pilas, sensores sin datos…
struct Atencion: View {
    @Environment(Casa.self) private var casa
    let abrir: () -> Void

    var body: some View {
        let items = casa.lineas(Dinamica.atencion)
        Group {
            if !items.isEmpty {
                Button(action: abrir) {
                    Tarjeta(padding: 12) {
                        HStack(alignment: .top, spacing: 12) {
                            Icono(nombre: "mdi:alert-circle-outline", tam: 22).foregroundStyle(Color.hogar("amber"))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(items.count == 1 ? "Atención" : "\(items.count) cosas requieren atención").font(.headline)
                                ForEach(items.prefix(3), id: \.self) { Text($0).font(.subheadline) }
                                if items.count > 3 { Text("y \(items.count - 3) más…").font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.hogar("amber").opacity(0.5)))
                }
                .buttonStyle(.tocable)
            }
        }
        .task { await casa.suscribirPlantilla(Dinamica.atencion) }
    }
}

struct ListaAtencion: View {
    @Environment(Casa.self) private var casa

    /// A dónde lleva cada aviso de sensor.hogar_atencion (por su texto, que arma hogar_paquete.atencion_sensor)
    private func destino(_ t: String) -> AnyView? {
        let piezas = casa.manifiesto?.piezas ?? []
        let pieza = piezas.first { t.localizedCaseInsensitiveContains($0.nombre) || t.localizedCaseInsensitiveContains($0.nombreCorto) }
        func vista(_ clave: String) -> AnyView { AnyView(VistaGenerica(clave: clave)) }
        switch t {
        case _ where t.localizedCaseInsensitiveContains("pila"): return AnyView(BateriasView())
        case _ where t.contains("sin datos de temperatura") && !t.contains("Closet"):
            if let e = pieza?.temp { return AnyView(DetalleInteligente(entidad: e)) }
            return nil
        case _ where t.range(of: "[Ss]ervicios? web", options: .regularExpression) != nil, _ where t.contains("contenedores"):
            return casa.vistas["docker"] != nil ? AnyView(DockerView()) : nil
        case _ where t.contains("NAS"): return casa.vistas["homelab-nas"] != nil ? vista("homelab-nas") : nil
        case _ where t.contains("UPS"): return casa.vistas["homelab"] != nil ? vista("homelab") : nil
        case _ where t.localizedCaseInsensitiveContains("closet"): return casa.vistas["noc"] != nil ? vista("noc") : nil
        case _ where t.contains("Humo") || t.contains("CO ·") || t.contains("Agua") || t.contains("Alarma"): return AnyView(SeguridadView())
        case _ where t.contains("A/C"):
            if let e = pieza?.ac { return AnyView(DetalleInteligente(entidad: e)) }
            return nil
        default:
            if let e = pieza?.temp { return AnyView(DetalleInteligente(entidad: e)) }   // calor, frío, humedad de una pieza
            return nil
        }
    }
    var body: some View {
        let items = casa.lineas(Dinamica.atencion)
        let limpiables = items.filter { $0.range(of: Dinamica.descartables, options: .regularExpression) != nil }
        List {
            if items.isEmpty { Text("Nada pendiente.").foregroundStyle(.secondary) }
            // 1.0.1 (QA del dueño: «¿qué batería? ¿qué sensor? lo lógico es poder llegar»): cada aviso abre lo suyo
            ForEach(items, id: \.self) { t in
                if let d = destino(t) { NavigationLink { d } label: { Text(t) } } else { Text(t) }
            }
            // 1.0 (pedido del dueño): los avisos del homelab se pueden limpiar; vuelven solos si aparece uno nuevo
            // (hogar_rearme_alertas). Los de seguridad (humo, agua, alarma) no: reflejan algo que está pasando
            if !limpiables.isEmpty {
                Section {
                    Button { casa.servicio("input_boolean", "turn_on", entidad: "input_boolean.nas_ups_dismiss") } label: {
                        Label(limpiables.count == 1 ? "Limpiar el aviso del homelab" : "Limpiar \(limpiables.count) avisos del homelab",
                              systemImage: "checkmark.circle")
                    }
                } footer: { Text("Vuelven a aparecer si pasa algo nuevo.") }
            }
        }
        .task { await casa.suscribirPlantilla(Dinamica.atencion) }
        .navigationTitle("Atención")
    }
}

/// Favoritos: las entidades con la etiqueta «Favorito» de HA (la estrella del Hogar web). Se leen del registro de
/// entidades (no de una plantilla: `label_entities` no se vuelve a evaluar al cambiar una etiqueta), así la ★ del menú
/// contextual o del detalle se ve al instante. Mantener apretada una ficha = menú (quitar, renombrar, ícono…).
struct Favoritos: View {
    @Environment(Casa.self) private var casa
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    /// Tile de un favorito: tocar = su ficha; el ícono enciende/apaga lo que se puede alternar
    static func tile(_ id: String, casa: Casa? = nil) -> Nodo {
        var n: Nodo = ["t": "tile", "e": id]
        if let casa, casa.renombradosAqui[id] == nil, let c = corto(casa.e(id)?.nombre, casa) { n["n"] = c }
        let dom = String(id.split(separator: ".").first ?? "")
        if ["light", "switch", "fan", "input_boolean", "humidifier", "media_player"].contains(dom) { n["itap"] = ["toggle": id] }
        return n
    }

    /// Nombre corto de un favorito (0.80, QA 19-nov): sin la pieza («Pasillo Master» → «Pasillo»), sin la marca ni el modelo
    /// («Samsung The Frame 43» → «The Frame»). Si no queda nada, el nombre completo. Un nombre puesto desde la app se respeta.
    static func corto(_ nombre: String?, _ casa: Casa) -> String? {
        guard let nombre else { return nil }
        var fuera = Set(["dormitorio", "pieza", "cuarto", "habitación", "samsung", "lg", "sony", "philips", "xiaomi", "tp-link"])
        for p in casa.manifiesto?.piezas ?? [] {
            for w in (p.nombre + " " + p.nombreCorto).lowercased().split(separator: " ") where w.count > 2 { fuera.insert(String(w)) }
        }
        let palabras = nombre.split(separator: " ").map(String.init)
        var q = palabras.filter { !fuera.contains($0.lowercased()) }
        while let u = q.last, u.allSatisfy(\.isNumber) { q.removeLast() }   // «… 43»
        return q.isEmpty || q.count == palabras.count ? nil : q.joined(separator: " ")
    }

    var body: some View {
        let ids = casa.registro.filter { $0.value.etiquetas.contains(Etiqueta.favorito) }.map(\.key)
            .sorted { (casa.e($0)?.nombre ?? $0).localizedCompare(casa.e($1)?.nombre ?? $1) == .orderedAscending }
        Group {
            if !ids.isEmpty {
                Seccion(titulo: "Favoritos", icono: "mdi:star-outline") {
                    if TileFila.activa {
                        // 0.80: el mismo tile en fila de las piezas (ícono = ⏻, resto = ficha, «30 W»)
                        GrillaTiles {
                            ForEach(ids, id: \.self) { TileNodo(n: Self.tile($0, casa: casa)) }
                        }
                    } else {
                        LazyVGrid(columns: cols, spacing: 10) {
                            ForEach(ids, id: \.self) { FichaEntidad(entidad: $0) }
                        }
                    }
                }
            }
        }
        .task { await casa.cargarRegistro() }
        .task(id: ids) { await casa.suscribirExtra(ids) }
    }
}

/// Ficha genérica para cualquier entidad: alterna lo que se puede encender, muestra el valor de lo demás.
struct FichaEntidad: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let entidad: String
    var nombre: String?

    var body: some View {
        let e = casa.e(entidad)
        let dom = String(entidad.split(separator: ".").first ?? "")
        let alternable = ["light", "switch", "fan", "input_boolean", "humidifier", "media_player"].contains(dom)
        let medidor = dom == "sensor" && e?.texto("device_class") == "power"
        let on = medidor ? casa.consumoW(entidad) != nil
            : (e?.encendido ?? false) || (e?.esTV == true && e?.estado != "off" && e?.disponible == true)
        let icono = e?.texto("icon") ?? (e?.esTV == true ? "mdi:television" : Self.iconoDominio(dom, on: on))
        let clima = Climatizacion.color(e)
        let valor: String = {
            guard let e, e.disponible else { return "Sin señal" }
            if medidor { return " " }   // los W van en el círculo
            if dom == "sensor", let v = e.numero {
                return "\(Fmt.num(v, casa.registro[entidad]?.dp.map { min($0, 2) } ?? (v < 10 && v != v.rounded() ? 1 : 0))) \(e.unidad)"
            }
            if dom == "climate" { return Fmt.grados(casa.tempAhora(e.id)) }
            // ni «Encendido» ni «Apagado» (2026-10-26, pedido del dueño): el color de la ficha ya lo dice
            if dom == "media_player" { return e.estado == "playing" ? "Sonando" : e.estado == "paused" ? "En pausa" : " " }
            if alternable { return " " }
            if dom == "binary_sensor" { return on ? "Encendido" : "Apagado" }
            return e.estado
        }()
        // cuerpo = detalle (controles del parlante, W del enchufe…); ícono = encender/apagar o play/pausa (2026-10-25)
        Button { nav.entidad = entidad } label: {
            Ficha(icono: icono, valor: valor, etiqueta: nombre ?? e?.nombre ?? entidad, color: clima ?? .hogar(medidor ? "orange" : "amber"),
                  activa: on || !(alternable || medidor), alIcono: alternable ? { casa.alternar(entidad) } : nil, equipo: alternable || medidor)
        }
        .buttonStyle(.tocable)
        .overlay(alignment: .topTrailing) { CirculoConsumo(entidad: entidad) }
        .sensoryFeedback(.selection, trigger: on)
        .menuEntidad(entidad)
        .ocultable(entidad)
    }

    /// Ícono de una entidad: el suyo de HA, o según su device_class (como el frontend), o el del dominio.
    static func icono(_ e: Entidad?) -> String {
        guard let e else { return "mdi:help-circle-outline" }
        if let i = e.texto("icon") { return i }
        if e.esTV { return "mdi:television" }
        let on = e.estado == "on"
        switch e.texto("device_class") ?? "" {
        case "door": return on ? "mdi:door-open" : "mdi:door-closed"
        case "window": return on ? "mdi:window-open-variant" : "mdi:window-closed-variant"
        case "opening": return on ? "mdi:square-outline" : "mdi:square"
        case "motion", "occupancy", "presence": return on ? "mdi:motion-sensor" : "mdi:motion-sensor-off"
        case "smoke": return "mdi:smoke-detector-variant"
        case "carbon_monoxide": return "mdi:molecule-co"
        case "moisture": return on ? "mdi:water-alert" : "mdi:water-check"
        case "temperature": return "mdi:thermometer"
        case "humidity": return "mdi:water-percent"
        case "carbon_dioxide": return "mdi:molecule-co2"
        case "power": return "mdi:flash"
        case "energy": return "mdi:lightning-bolt"
        case "current": return "mdi:current-ac"
        case "voltage": return "mdi:sine-wave"
        case "battery": return "mdi:battery"
        case "monetary": return "mdi:cash"
        case "data_size": return "mdi:database"
        case "duration": return "mdi:timer-outline"
        case "timestamp": return "mdi:clock-outline"
        case "illuminance": return "mdi:brightness-5"
        case "connectivity": return on ? "mdi:lan-connect" : "mdi:lan-disconnect"
        default: break
        }
        if e.unidad == "%" { return "mdi:percent-circle-outline" }
        return iconoDominio(String(e.dominio), on: e.encendido)
    }

    static func iconoDominio(_ d: String, on: Bool) -> String {
        switch d {
        case "light": return on ? "mdi:lightbulb" : "mdi:lightbulb-outline"
        case "switch": return on ? "mdi:toggle-switch" : "mdi:toggle-switch-off-outline"
        case "fan": return "mdi:fan"
        case "media_player": return "mdi:speaker"
        case "climate": return "mdi:thermostat"
        case "binary_sensor": return "mdi:checkbox-blank-circle-outline"
        default: return "mdi:eye"
        }
    }
}

/// Flujos de Homey publicados como script.flujo_* (un toque).
/// Flujos en filas delgadas de dos columnas (2026-10-31, pedido del dueño: en fichas había mucho texto): ícono con el
/// color de lo que hace (ámbar prende, índigo apaga) y el nombre completo; tocar = correr, con un ✓ un momento.
struct Flujos: View {
    @Environment(Casa.self) private var casa
    @State private var corrido: String?
    private let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let fl = casa.manifiesto?.flujos ?? []
        if !fl.isEmpty {
            Seccion(titulo: "Flujos", icono: "mdi:play-circle-outline") {
                GrillaFichasLayout(espacio: TileFila.activa ? FilaMedidas.espacio : 8) {
                    ForEach(fl, id: \.e) { f in
                        let color = Color.hogar(f.prende ? "amber" : "indigo")
                        let listo = corrido == f.e
                        Button {
                            casa.antesDeApagar(flujo: f.e) { casa.servicio("script", "turn_on", entidad: f.e) }
                            corrido = f.e
                            Task { try? await Task.sleep(nanoseconds: 1_500_000_000); if corrido == f.e { corrido = nil } }
                        } label: {
                            // 0.80: del mismo alto que los tiles en fila (en cápsula de 40 pt se veían chicos al lado)
                            let g = TileFila.activa
                            HStack(spacing: g ? FilaMedidas.espacio : 8) {
                                Icono(nombre: listo ? "mdi:check" : f.i, tam: g ? FilaMedidas.glifo : 16).foregroundStyle(listo ? .white : color)
                                    .frame(width: g ? FilaMedidas.icono : 28, height: g ? FilaMedidas.icono : 28)
                                    .background(listo ? Color.hogar("green") : color.opacity(0.16), in: Circle())
                                ViewThatFits(in: .horizontal) {
                                    Text(f.n).lineLimit(1).fixedSize()
                                    Text(f.n).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                }
                                .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: g ? FilaMedidas.contenido : 0)
                            .padding(.leading, g ? FilaMedidas.margenH : 6).padding(.trailing, g ? FilaMedidas.margenH : 10)
                            .padding(.vertical, g ? FilaMedidas.margenV : 6)
                            .frame(maxHeight: .infinity)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: g ? FilaMedidas.radio : 22, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous))
                        }
                        .buttonStyle(.tocable)
                        .sensoryFeedback(.success, trigger: listo)
                        .accessibilityLabel(f.n)
                    }
                }
            }
        }
    }
}

/// Luces prendidas ahora, por pieza, con interruptor y «Apagar todas».
struct LucesEncendidas: View {
    @Environment(Casa.self) private var casa
    private struct Prendida: Identifiable { let id: String; let nombre: String }

    var body: some View {
        let piezas = casa.manifiesto?.piezas ?? []
        let prendidas = piezas.flatMap { p in
            p.luces.filter { casa.e($0.e)?.estado == "on" }.map { Prendida(id: $0.e, nombre: "\(p.nombreCorto) · \($0.n)") }
        }
        if !prendidas.isEmpty {
            Seccion(titulo: "Luces prendidas · \(prendidas.count)", icono: "mdi:lightbulb-group") {
                Tarjeta {
                    VStack(spacing: 0) {
                        ForEach(prendidas) { l in
                            FilaLuz(nombre: l.nombre, entidad: l.id)
                            if l.id != prendidas.last?.id { Divider() }
                        }
                        Button(role: .destructive) {
                            casa.antesDeApagar {
                                casa.servicio("light", "turn_off", entidad: nil, datos: ["entity_id": prendidas.map(\.id).filter { !casa.lucesAparte.contains($0) }])
                            }
                        } label: {
                            Label("Apagar todas", systemImage: "lightbulb.slash").frame(maxWidth: .infinity)
                        }
                        .botonVidrio().padding(.top, 10)
                    }
                }
            }
        }
    }
}

struct VentanasAbiertas: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        // 2026-11-23 (pedido del dueño: «si hay algo abierto, poder ir a detalle»): cada fila abre su puerta/ventana
        let todas = casa.abiertas(conPausa: true)
        let abiertas = todas.filter { !casa.enPausa($0.1) }, pausadas = todas.filter { casa.enPausa($0.1) }
        List {
            if todas.isEmpty { Text("Todas las puertas y ventanas están cerradas.").foregroundStyle(.secondary) }
            if !abiertas.isEmpty {
                Section { ForEach(abiertas, id: \.1.e) { p, v in fila(p.nombreCorto, v) } }
            }
            if !pausadas.isEmpty {
                Section("En pausa") { ForEach(pausadas, id: \.1.e) { p, v in fila(p.nombreCorto, v) } }
            }
        }
        .navigationTitle("Abiertas")
    }

    private func fila(_ pieza: String, _ v: Manifiesto.Pieza.Apertura) -> some View {
        NavigationLink { AperturaDetalle(entidad: v.e) } label: {
            HStack {
                Icono(nombre: v.tipo == "ventana" ? "mdi:window-open-variant" : "mdi:door-open", tam: 20)
                    .foregroundStyle(casa.enPausa(v) ? Color.secondary : Color.hogar("orange"))
                Text("\(pieza) · \(v.n)")
                Spacer()
                if let e = casa.e(v.e) { Text(Fmt.hace(e.cambio)).foregroundStyle(.secondary) }
            }
        }
    }
}


/// Grilla de «Ahora» (2026-10-31, pedido del dueño): ordena las fichas de la más relevante a la menos según
/// `.prioridad` (alertas > consumo > actividad > informativo; los empates quedan en el orden escrito). Columnas iguales y
/// cada fila con la altura de su ficha más alta, como el LazyVGrid que reemplaza.
struct GrillaPrioridad: Layout {
    var columnas = 3
    var espacio: CGFloat = 10

    private func orden(_ s: Subviews) -> [Int] {
        s.indices.sorted { (s[$0][Prioridad.self], -$0) > (s[$1][Prioridad.self], -$1) }
    }

    private func filas(_ s: Subviews, ancho: CGFloat) -> (CGFloat, [[Int]], [CGFloat]) {
        let cw = max(0, (ancho - espacio * CGFloat(columnas - 1)) / CGFloat(columnas))
        let o = orden(s)
        let grupos = stride(from: 0, to: o.count, by: columnas).map { Array(o[$0..<min($0 + columnas, o.count)]) }
        let altos = grupos.map { g in g.map { s[$0].sizeThatFits(ProposedViewSize(width: cw, height: nil)).height }.max() ?? 0 }
        return (cw, grupos, altos)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? 360
        let (_, grupos, altos) = filas(subviews, ancho: ancho)
        return CGSize(width: ancho, height: altos.reduce(0, +) + espacio * CGFloat(max(0, grupos.count - 1)))
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (cw, grupos, altos) = filas(subviews, ancho: b.width)
        var y = b.minY
        for (g, alto) in zip(grupos, altos) {
            // 0.78: en 2 columnas, la que queda sola en la última fila va a todo el ancho
            let w = g.count == 1 && grupos.count > 1 && columnas == 2 ? b.width : cw
            for (k, i) in g.enumerated() {
                subviews[i].place(at: CGPoint(x: b.minX + CGFloat(k) * (cw + espacio), y: y),
                                  proposal: ProposedViewSize(width: w, height: alto))
            }
            y += alto + espacio
        }
    }
}

struct Prioridad: LayoutValueKey { static let defaultValue: Double = 0 }

extension View {
    func prioridad(_ p: Double) -> some View { layoutValue(key: Prioridad.self, value: p) }
}
