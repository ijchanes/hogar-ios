import SwiftUI

struct SeguridadView: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EstadoConexion()
                    ContenidoSeguridad()
                }
                .frame(maxWidth: Pared.activo ? 1100 : .infinity, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding()
            }
            .refreshable { await casa.recargar() }
            .navigationTitle("Seguridad")
        }
    }
}

/// Alarma, agua, detectores, sismógrafo, cámaras y aperturas. También es la pestaña «Seguridad» del detalle de la
/// alarma (2026-10-31: reemplaza a la cápsula verde del «Ahora»); ahí va sin el panel de la alarma, que ya está arriba.
struct ContenidoSeguridad: View {
    @Environment(Casa.self) private var casa
    var conAlarma = true

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let s = casa.manifiesto?.seguridad {
                if conAlarma { PanelAlarma() }
                PanelAgua(entidad: s.agua)
                if !s.detectores.isEmpty { Detectores(detectores: s.detectores) }
                if let sm = s.sismografo { Sismografo(sm: sm) }
            }
            let cams = casa.manifiesto?.camarasTodas ?? []
            if !cams.isEmpty {
                Seccion(titulo: "Cámaras", icono: "mdi:cctv") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(cams, id: \.e) { Camara(nombre: $0.n, entidad: $0.e) }
                    }
                }
            }
            Aperturas()
        }
    }
}

/// Armar / desarmar con un toque (la alarma Ajax no pide código), como el tile del Hogar web.
struct PanelAlarma: View {
    @Environment(Casa.self) private var casa
    var entidad: String?
    private let modos: [(String, String, String, String)] = [
        ("armed_home", "En casa", "mdi:shield-home", "alarm_arm_home"),
        ("armed_away", "Ausente", "mdi:shield-lock", "alarm_arm_away"),
        ("armed_night", "Noche", "mdi:shield-moon", "alarm_arm_night"),
        ("disarmed", "Apagar", "mdi:shield-off-outline", "alarm_disarm")]

    var body: some View {
        if let id = entidad ?? casa.manifiesto?.seguridad?.alarma ?? casa.manifiesto?.resumen.alarma, let e = casa.e(id) {
            Tarjeta {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Icono(nombre: "mdi:shield-home-outline", tam: 24).foregroundStyle(InicioView.colorAlarma(e.estado))
                            .frame(width: 44, height: 44).background(InicioView.colorAlarma(e.estado).opacity(0.16), in: Circle())
                        VStack(alignment: .leading) {
                            Text("Alarma").font(.headline)
                            Text("\(InicioView.alarma(e.estado)) · \(Fmt.hace(e.cambio))").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        ForEach(modos, id: \.0) { estado, nombre, icono, servicio in
                            Button { casa.servicio("alarm_control_panel", servicio, entidad: id) } label: {
                                VStack(spacing: 4) {
                                    Icono(nombre: icono, tam: 20)
                                    Text(nombre).font(.caption)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                            }
                            .botonVidrio()
                            .tint(e.estado == estado ? (estado == "disarmed" ? .gray : Color.hogar("green")) : .secondary)
                            .sensoryFeedback(.impact, trigger: e.estado)
                        }
                    }
                    NotaInfo(texto: "Ausente: la casa queda vacía (también apaga luces y clima). En casa / Noche: perímetro.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Llave de paso: nada corta el agua de un toque (pide confirmación).
struct PanelAgua: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    @State private var confirmar = false

    var body: some View {
        let e = casa.e(entidad)
        let cerrada = e?.estado == "closed"
        Tarjeta(padding: 12) {
            HStack(spacing: 12) {
                Icono(nombre: cerrada ? "mdi:water-off" : "mdi:water", tam: 22)
                    .foregroundStyle(cerrada ? Color.hogar("red") : Color.hogar("blue")).frame(width: 40, height: 40)
                    .background((cerrada ? Color.hogar("red") : Color.hogar("blue")).opacity(0.16), in: Circle())
                VStack(alignment: .leading) {
                    Text("Agua").font(.headline)
                    Text(cerrada ? "Cerrada" : e?.estado == "open" ? "Abierta" : (e?.estado ?? "–")).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button(cerrada ? "Abrir" : "Cerrar") { confirmar = true }.botonVidrio().tint(cerrada ? .blue : .red)
            }
        }
        .confirmationDialog(cerrada ? "¿Abrir el agua?" : "¿Cerrar el agua del departamento?", isPresented: $confirmar, titleVisibility: .visible) {
            Button(cerrada ? "Abrir" : "Cerrar", role: cerrada ? nil : .destructive) {
                casa.servicio("valve", cerrada ? "open_valve" : "close_valve", entidad: entidad)
            }
        }
    }
}

struct Detectores: View {
    @Environment(Casa.self) private var casa
    let detectores: [Manifiesto.Par]
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        Seccion(titulo: "Detectores", icono: "mdi:smoke-detector-variant") {
            GrillaFichas {
                ForEach(detectores, id: \.e) { d in
                    let e = casa.e(d.e)
                    let dc = e?.texto("device_class") ?? ""
                    let alerta = e?.estado == "on"
                    Ficha(icono: dc == "smoke" ? "mdi:smoke-detector-variant" : dc == "carbon_monoxide" ? "mdi:molecule-co" : "mdi:water-alert",
                          valor: alerta ? "¡Alerta!" : e?.disponible == false ? "Sin señal" : "OK",
                          etiqueta: d.n, color: alerta ? .hogar("red") : .hogar("green"))
                }
            }
        }
    }
}

/// Sismógrafo (ESPHome AtomS3): estado en vivo, último evento y sus eventos de 30 días. Los golpes al mueble también son
/// eventos; el aviso de sismo real lo decide la automatización (ha_automations/sismo.py).
struct Sismografo: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav: Navegador?
    let sm: [String: String]
    @State private var eventos: [Casa.Evento]?
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        let n = { (k: String) in casa.e(sm[k])?.numero }
        let fuerte = casa.e(sm["n2"])?.estado == "on", activo = casa.e(sm["n1"])?.estado == "on"
        Seccion(titulo: "Sismógrafo", icono: "mdi:pulse") {
            VStack(spacing: 10) {
                Tarjeta(padding: 12) {
                    HStack(spacing: 12) {
                        Icono(nombre: "mdi:pulse", tam: 22).foregroundStyle(Color.hogar(fuerte ? "red" : activo ? "orange" : "green"))
                            .frame(width: 40, height: 40).background(Color.hogar(fuerte ? "red" : activo ? "orange" : "green").opacity(0.15), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fuerte ? "¡Sismo fuerte!" : activo ? "Sismo en curso" : "Tranquilo").font(.headline)
                            Text(activo ? "Onda \(Fmt.num(n("onda"), 1)) gal" : n("pga") == nil ? "Sin eventos desde el último reinicio"
                                 : "Último: \(Fmt.num(n("pga"), 1)) gal · MM \(Int(n("mm") ?? 0)) · \(Fmt.num(n("dur"), 1)) s")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
                GrillaFichas {
                    ForEach([("PGA pico", "pga", "mdi:chart-bell-curve", "gal"), ("Mercalli", "mm", "mdi:stairs-up", ""),
                             ("Duración", "dur", "mdi:timer-outline", "s"), ("Eventos", "eventos", "mdi:counter", "")], id: \.1) { t, k, i, u in
                        Button { if let e = sm[k] { nav?.entidad = e } } label: {
                            Ficha(icono: i, valor: n(k).map { "\(Fmt.num($0, k == "pga" || k == "dur" ? 1 : 0))\(u.isEmpty ? "" : " \(u)")" } ?? "–",
                                  etiqueta: t, color: .hogar("orange"), activa: n(k) != nil)
                        }
                        .buttonStyle(.tocable)
                    }
                }
                Tarjeta(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Eventos · 30 días").font(.subheadline.weight(.semibold))
                        if let eventos {
                            if eventos.isEmpty { Text("Sin eventos.").font(.footnote).foregroundStyle(.secondary) }
                            ForEach(eventos.prefix(15)) { ev in
                                HStack {
                                    Icono(nombre: ev.entidad == sm["n2"] ? "mdi:alert-octagram" : "mdi:pulse", tam: 16)
                                        .foregroundStyle(Color.hogar(ev.entidad == sm["n2"] ? "red" : "orange"))
                                    Text(ev.entidad == sm["n2"] ? "Sismo fuerte (nivel 2)" : "Evento sísmico").font(.subheadline)
                                    Spacer()
                                    Text(ev.cuando, format: .dateTime.day().month(.abbreviated).hour().minute()).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } else { ProgressView().frame(maxWidth: .infinity) }
                    }
                }
            }
        }
        .task {
            let ids = [sm["n1"], sm["n2"]].compactMap { $0 }
            eventos = await casa.registro(ids, horas: 720).filter { $0.estado == "on" }.sorted { $0.cuando > $1.cuando }
        }
    }
}

/// Puertas y ventanas por pieza; tocar una muestra sus aperturas de los últimos 7 días.
struct Aperturas: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        let piezas = casa.piezasOrdenadas.flatMap { [$0] + (casa.manifiesto?.hijas(de: $0) ?? []) }.filter { !$0.vanos.isEmpty }
        if !piezas.isEmpty {
            Seccion(titulo: "Puertas y ventanas", icono: "mdi:door-open") {
                Tarjeta {
                    VStack(spacing: 10) {
                        ForEach(piezas) { p in
                            ForEach(p.vanos, id: \.e) { v in
                                NavigationLink { AperturaDetalle(entidad: v.e) } label: {
                                    FilaApertura(pieza: p.nombreCorto, vano: v)
                                }
                                .buttonStyle(.tocable)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct FilaApertura: View {
    @Environment(Casa.self) private var casa
    let pieza: String
    let vano: Manifiesto.Pieza.Apertura

    var body: some View {
        let e = casa.e(vano.e)
        let abierta = e?.estado == "on"
        let ventana = vano.tipo == "ventana"
        HStack(spacing: 10) {
            Icono(nombre: ventana ? (abierta ? "mdi:window-open-variant" : "mdi:window-closed-variant") : (abierta ? "mdi:door-open" : "mdi:door-closed"), tam: 19)
                .foregroundStyle(abierta ? Color.hogar("orange") : .secondary).frame(width: 24)
            Text("\(pieza) · \(vano.n)").lineLimit(1)
            Spacer()
            if casa.enPausa(vano) {
                Text("En pausa").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Color.secondary.opacity(0.14), in: Capsule())
            }
            Text(abierta ? "Abierta" : e?.disponible == false ? "Sin señal" : "Cerrada")
                .foregroundStyle(abierta && !casa.enPausa(vano) ? Color.hogar("orange") : .secondary)
            if let e { Text(Fmt.hace(e.cambio)).font(.caption).foregroundStyle(.tertiary).frame(width: 64, alignment: .trailing) }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

/// Una puerta o ventana (2026-11-23, pedido del dueño: «si hay algo abierto, poder ir a detalle» y «bypass como las alarmas»):
/// estado y desde cuándo, la **pausa** (interruptor bypass de Ajax: el sensor no cuenta para la alarma, el vigilante de la casa
/// cerrada ni los avisos; para la ventana que vive abierta, como el comedor de Marbella) y sus aperturas de 7 días.
struct AperturaDetalle: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    @State private var eventos: [Casa.Evento]?
    @State private var confirmar = false

    var body: some View {
        let lugar = casa.vano(entidad)
        let v = lugar?.1
        let e = casa.e(entidad)
        let abierta = e?.estado == "on"
        let ventana = v?.tipo == "ventana"
        let pausa = v.map { casa.enPausa($0) } ?? false
        let color: Color = pausa ? .secondary : abierta ? .hogar("orange") : .hogar("green")
        List {
            Section {
                HStack(spacing: 14) {
                    Icono(nombre: ventana ? (abierta ? "mdi:window-open-variant" : "mdi:window-closed-variant")
                          : (abierta ? "mdi:door-open" : "mdi:door-closed"), tam: 26)
                        .foregroundStyle(color).frame(width: 52, height: 52).background(color.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(e?.disponible == false ? "Sin señal" : abierta ? "Abierta" : "Cerrada").font(.title2.bold())
                        if let e { Text("Desde \(Fmt.hace(e.cambio))").font(.subheadline).foregroundStyle(.secondary) }
                        if pausa { HStack(spacing: 2) { Pildora(texto: "En pausa", color: .orange).fixedSize(); InfoBoton(texto: "En pausa: no cuenta para la seguridad.") } }
                    }
                }
                .padding(.vertical, 4)
            }
            if let b = v?.b {
                Section {
                    Toggle(isOn: Binding(get: { pausa }, set: { nuevo in
                        if nuevo { confirmar = true } else { cambiar(b, pausar: false) }
                    })) {
                        Label("En pausa", systemImage: "pause.circle")
                    }
                    .tint(Color.hogar("indigo"))
                } footer: {
                    NotaInfo(texto: "En pausa (bypass de Ajax), este sensor no dispara la alarma, no cuenta como abierto ni avisa con la "
                             + "casa cerrada. Sirve para una puerta o ventana que queda abierta a propósito. Vuelve a activarlo cuando la cierres.")
                }
            }
            Section("Aperturas · 7 días") {
                if let eventos {
                    if eventos.isEmpty { Text("Sin aperturas en 7 días.").foregroundStyle(.secondary) }
                    ForEach(eventos) { ev in
                        HStack {
                            Icono(nombre: ev.estado == "on" ? "mdi:door-open" : "mdi:door-closed", tam: 18)
                                .foregroundStyle(ev.estado == "on" ? Color.hogar("orange") : .secondary)
                            Text(ev.estado == "on" ? "Se abrió" : ev.estado == "off" ? "Se cerró" : ev.estado)
                            Spacer()
                            Text(ev.cuando, format: .dateTime.weekday(.abbreviated).day().hour().minute()).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .navigationTitle(lugar.map { "\($0.0.nombreCorto) · \($0.1.n)" } ?? (e?.nombre ?? "Apertura"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("¿Poner en pausa \(v?.n ?? "este sensor")?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Poner en pausa") { if let b = v?.b { cambiar(b, pausar: true) } }
        } message: {
            Text("No disparará la alarma ni avisará mientras siga en pausa.")
        }
        .task { eventos = await casa.registro([entidad], horas: 168) }
    }

    private func cambiar(_ b: String, pausar: Bool) {
        casa.servicio("switch", pausar ? "turn_on" : "turn_off", entidad: b)
        let lugar = casa.vano(entidad).map { "\($0.0.nombreCorto) · \($0.1.n)" } ?? entidad
        casa.registrarCambio(pausar ? "puso en pausa \(lugar)" : "quitó la pausa de \(lugar)")
    }
}

extension Casa {
    /// La pieza y el vano de una puerta/ventana (por su sensor).
    func vano(_ id: String) -> (Manifiesto.Pieza, Manifiesto.Pieza.Apertura)? {
        for p in manifiesto?.piezas ?? [] { if let v = p.vanos.first(where: { $0.e == id }) { return (p, v) } }
        return nil
    }
    func enPausa(_ v: Manifiesto.Pieza.Apertura) -> Bool { v.b.map { e($0)?.estado == "on" } ?? false }
    /// Abiertas ahora: (pieza, vano), sin las que están en pausa salvo `conPausa`.
    func abiertas(conPausa: Bool = false) -> [(Manifiesto.Pieza, Manifiesto.Pieza.Apertura)] {
        (manifiesto?.piezas ?? []).flatMap { p in
            p.vanos.filter { e($0.e)?.estado == "on" && (conPausa || !enPausa($0)) }.map { (p, $0) }
        }
    }
}
