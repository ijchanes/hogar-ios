import SwiftUI

struct SeguridadView: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EstadoConexion()
                    if let s = casa.manifiesto?.seguridad {
                        PanelAlarma()
                        PanelAgua(entidad: s.agua)
                        if !s.detectores.isEmpty { Detectores(detectores: s.detectores) }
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
                .padding()
            }
            .refreshable { await casa.recargar() }
            .navigationTitle("Seguridad")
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
                            .buttonStyle(.bordered)
                            .tint(e.estado == estado ? (estado == "disarmed" ? .gray : Color.hogar("green")) : .secondary)
                            .sensoryFeedback(.impact, trigger: e.estado)
                        }
                    }
                    Text("Ausente: la casa queda vacía (también apaga luces y clima). En casa / Noche: perímetro.")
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
                Button(cerrada ? "Abrir" : "Cerrar") { confirmar = true }.buttonStyle(.bordered).tint(cerrada ? .blue : .red)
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
            LazyVGrid(columns: cols, spacing: 10) {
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
                                NavigationLink { HistorialApertura(nombre: "\(p.nombreCorto) · \(v.n)", entidad: v.e) } label: {
                                    FilaApertura(pieza: p.nombreCorto, vano: v)
                                }
                                .buttonStyle(.plain)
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
            Text(abierta ? "Abierta" : e?.disponible == false ? "Sin señal" : "Cerrada")
                .foregroundStyle(abierta ? Color.hogar("orange") : .secondary)
            if let e { Text(Fmt.hace(e.cambio)).font(.caption).foregroundStyle(.tertiary).frame(width: 64, alignment: .trailing) }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

struct HistorialApertura: View {
    @Environment(Casa.self) private var casa
    let nombre: String
    let entidad: String
    @State private var eventos: [Casa.Evento]?

    var body: some View {
        List {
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
        .navigationTitle(nombre)
        .task { eventos = await casa.registro([entidad], horas: 168) }
    }
}
