import SwiftUI
import Charts

struct MasView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @State private var ajustes = false
    @State private var abrioInicial = false

    var body: some View {
        List {
            Section {
                enlace("Seguridad", "mdi:shield-home", .hogar("green")) { SeguridadView() }
                enlace("Luces", "mdi:lightbulb-group", .hogar("amber")) { LucesView() }
                enlace("Clima y aire", "mdi:home-thermometer-outline", .hogar("green")) { ClimaView() }
                web("Calidad del aire", "mdi:air-filter", .hogar("teal"), "aire")
                enlace("Música", "mdi:speaker", .hogar("purple")) { MusicaView() }
                if casa.manifiesto?.ahora?.wallbox != nil {
                    enlace("Wallbox", "mdi:ev-station", .hogar("green")) { ScrollView { WallboxPanel().padding() }.navigationTitle("Wallbox") }
                }
            }
            Section {
                enlace("Actividad", "mdi:timeline-clock-outline", .hogar("blue")) { ActividadView() }
                enlace("Movimiento", "mdi:motion-sensor", .hogar("orange")) { MovimientoView() }
                enlace("Baterías", "mdi:battery-50", .hogar("green")) { BateriasView() }
            }
            Section {
                web("Energía+", "mdi:lightning-bolt-circle", .hogar("amber"), "energia-plus")
                web("NOC · red", "mdi:server-network", .hogar("indigo"), "noc")
                web("Docker", "mdi:docker", .hogar("blue"), "docker")
            }
            Section {
                Button { ajustes = true } label: {
                    Label { Text("Ajustes") } icon: { Icono(nombre: "mdi:cog-outline", tam: 20).foregroundStyle(.gray) }
                }
                .foregroundStyle(.primary)
            }
        }
        .navigationTitle("Más")
        .sheet(isPresented: $ajustes) { AjustesView() }
        .task(id: casa.vistas.count) {   // DEBUG: HOGAR_VISTA=<ruta> abre esa vista o pop-up (capturas del simulador)
            if !abrioInicial, !casa.vistas.isEmpty, let v = ProcessInfo.processInfo.environment["HOGAR_VISTA"], !v.isEmpty {
                abrioInicial = true
                navegar(v, casa: casa, nav: nav)
            }
        }
    }

    private func enlace<D: View>(_ t: String, _ i: String, _ c: Color, @ViewBuilder destino: @escaping () -> D) -> some View {
        NavigationLink { destino() } label: {
            Label { Text(t) } icon: { Icono(nombre: i, tam: 20).foregroundStyle(c) }
        }
    }

    @ViewBuilder
    private func web(_ t: String, _ i: String, _ c: Color, _ clave: String) -> some View {
        if casa.vistas[clave] != nil {
            NavigationLink(value: Ruta.vista(clave)) {
                Label { Text(t) } icon: { Icono(nombre: i, tam: 20).foregroundStyle(c) }
            }
        }
    }
}

// MARK: luces (todas, por pieza)

struct LucesView: View {
    @Environment(Casa.self) private var casa
    private let columnas = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    /// Mosaicos de 3 por fila (2026-10-23, pedido del dueño: con filas e interruptores había que desplazarse mucho).
    /// Tocar = encender/apagar; mantener = menú (detalle con brillo, ícono, nombre…). Por pieza, un botón para todas.
    /// Cada pieza en un grupo sobre el fondo agrupado, como el Inicio (2026-10-31).
    var body: some View {
        let piezas = casa.piezasOrdenadas.flatMap { [$0] + (casa.manifiesto?.hijas(de: $0) ?? []) }.filter { !$0.luces.isEmpty }
        let prendidas = piezas.flatMap(\.luces).filter { casa.e($0.e)?.estado == "on" }.map(\.e)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !prendidas.isEmpty {
                    Button {
                        casa.servicio("light", "turn_off", entidad: nil, datos: ["entity_id": prendidas])
                    } label: {
                        Label("Apagar las \(prendidas.count) prendidas", systemImage: "lightbulb.slash")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered).tint(.red)
                }
                ForEach(piezas) { p in
                    let ids = p.luces.map(\.e)
                    let on = ids.filter { casa.e($0)?.estado == "on" }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(p.titulo).font(.title3.bold())
                            if !on.isEmpty { Text("\(on.count) de \(ids.count)").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Button(on.isEmpty ? "Prender" : "Apagar") {
                                casa.servicio("light", on.isEmpty ? "turn_on" : "turn_off", entidad: nil,
                                              datos: ["entity_id": on.isEmpty ? ids : on])
                            }
                            .font(.caption.weight(.semibold)).buttonStyle(.bordered).controlSize(.small)
                            .tint(on.isEmpty ? Color.hogar("amber") : .secondary)
                        }
                        .padding(.horizontal, 4)
                        LazyVGrid(columns: columnas, spacing: 8) {
                            ForEach(p.luces, id: \.e) { TileLuz(nombre: $0.n, entidad: $0.e) }
                        }
                    }
                    .grupo()
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Luces")
    }
}

/// Mosaico de una luz: ícono (el elegido en «Cambiar ícono», si hay), nombre y brillo.
struct TileLuz: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @Environment(\.agrupada) private var agrupada
    let nombre: String
    let entidad: String

    var body: some View {
        let e = casa.e(entidad)
        let on = e?.estado == "on"
        let disponible = e?.disponible ?? false
        let ambar = Color.hogar("amber")
        // cuerpo = hoja de la luz (brillo, tonos); ícono = encender/apagar (2026-10-25, como los tiles)
        Button { nav.entidad = entidad } label: {
            VStack(alignment: .leading, spacing: 6) {
                Button { casa.alternar(entidad) } label: {
                    Icono(nombre: casa.icono(entidad), tam: 18).foregroundStyle(on ? ambar : .secondary)
                        .frame(width: 30, height: 30).background(on ? ambar.opacity(0.16) : Color.gray.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 1) {
                    Text(nombre).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)   // mismo alto en toda la fila
                    Text(!disponible ? "Sin señal" : on ? (e?.num("brightness").map { "\(Int(($0 / 255 * 100).rounded())) %" } ?? " ") : " ")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
            .padding(9)
            .background(on ? AnyShapeStyle(ambar.opacity(0.18))
                        : AnyShapeStyle(agrupada ? Color(uiColor: .tertiarySystemGroupedBackground) : Color.fondoApagado),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { if !on { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 0.5) } }
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) { CirculoConsumo(entidad: entidad) }
        .disabled(!disponible)
        .opacity(disponible ? 1 : 0.55)
        .sensoryFeedback(.selection, trigger: on)
        .menuEntidad(entidad)
        .ocultable(entidad)
    }
}

// MARK: clima (2026-10-22: Clima y Aire fusionados en una sola sección)

struct ClimaView: View {
    @Environment(Casa.self) private var casa
    @State private var magnitud = 0

    var body: some View {
        let m = casa.manifiesto
        let piezas = (m?.piezas ?? []).filter { $0.temp != nil || $0.hum != nil || $0.co2 != nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Seccion(titulo: "Ambiente por pieza", icono: "mdi:home-thermometer-outline") {
                    Tarjeta {
                        VStack(spacing: 10) {
                            HStack {
                                Text("Pieza").frame(maxWidth: .infinity, alignment: .leading)
                                Text("Temp.").frame(width: 60, alignment: .trailing)
                                Text("Hum.").frame(width: 50, alignment: .trailing)
                                Text("CO₂").frame(width: 56, alignment: .trailing)
                            }
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            ForEach(piezas) { p in
                                HStack {
                                    Text(p.nombreCorto).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                    Text(Fmt.grados(casa.e(p.temp)?.numero)).monospacedDigit().frame(width: 60, alignment: .trailing)
                                        .foregroundStyle(Self.colorTemp(casa.e(p.temp)?.numero))
                                    Text(casa.e(p.hum)?.numero.map { "\(Fmt.num($0)) %" } ?? "–").monospacedDigit()
                                        .frame(width: 50, alignment: .trailing)
                                        .foregroundStyle(Self.colorHum(casa.e(p.hum)?.numero))
                                    Group {
                                        if let c = casa.e(p.co2)?.numero {
                                            Text(Fmt.num(c)).foregroundStyle(FichaPieza.colorCO2(c))
                                        } else { Text("–").foregroundStyle(.tertiary) }
                                    }
                                    .monospacedDigit().frame(width: 56, alignment: .trailing)
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Picker("", selection: $magnitud) { Text("Temperatura").tag(0); Text("Humedad").tag(1); Text("CO₂").tag(2) }
                        .pickerStyle(.segmented)
                    let series: [(String, String)] = piezas.compactMap { p in
                        let id = magnitud == 0 ? (p.temp_lenta == true ? nil : p.temp) : magnitud == 1 ? p.hum : p.co2
                        return id.map { (p.nombreCorto, $0) }
                    }
                    if series.isEmpty {
                        Text("Sin sensores de esta magnitud.").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        GraficoMulti(titulo: ["Temperatura 24 h (°C)", "Humedad 24 h (%)", "CO₂ 24 h (ppm)"][magnitud], series: series)
                            .id(magnitud)
                    }
                }
                if let c = m?.clima, !c.calefaccion.isEmpty {
                    Seccion(titulo: "Calefacción", icono: "mdi:radiator") {
                        VStack(spacing: 10) {
                            ForEach(c.calefaccion, id: \.e) { x in
                                VStack(alignment: .leading, spacing: 4) {
                                    Termostato(nombre: x.n, entidad: x.e)
                                    Text(x.espacios.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
                                }
                            }
                        }
                    }
                } else {
                    let termos = (m?.piezas ?? []).flatMap { p in p.termostatos.map { (p.nombreCorto, $0) } }
                    if !termos.isEmpty {
                        Seccion(titulo: "Calefacción", icono: "mdi:radiator") {
                            VStack(spacing: 10) { ForEach(termos, id: \.1.e) { Termostato(nombre: "\($0.0) · \($0.1.n)", entidad: $0.1.e) } }
                        }
                    }
                }
                let acs = (m?.piezas ?? []).filter { $0.ac != nil }
                if !acs.isEmpty {
                    Seccion(titulo: "Aire acondicionado", icono: "mdi:air-conditioner") {
                        VStack(spacing: 10) {
                            ForEach(acs) { p in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(p.titulo).font(.subheadline.weight(.semibold)).padding(.leading, 4)
                                    AireAcondicionado(entidad: p.ac!)
                                    Tarjeta(padding: 12) {
                                        VStack(spacing: 8) {
                                            Rasgo(f: ["t": "climate-preset-modes"], id: p.ac!)
                                            Rasgo(f: ["t": "climate-fan-modes"], id: p.ac!)
                                        }
                                    }
                                }
                            }
                            if let aj = m?.clima?.ajustes_ac { ProgramaAC(ajustes: aj) }
                        }
                    }
                }
                let pur = (m?.piezas ?? []).filter { $0.purificador != nil }
                let ext = (m?.piezas ?? []).filter { $0.extractor != nil }
                if !pur.isEmpty || !ext.isEmpty {
                    Seccion(titulo: "Purificadores y extractores", icono: "mdi:air-purifier") {
                        VStack(spacing: 10) {
                            ForEach(pur) { p in
                                VStack(spacing: 6) {
                                    FilaInterruptor(nombre: "Purificador · \(p.nombreCorto)", entidad: p.purificador!, icono: "mdi:air-purifier")
                                    if casa.e(p.purificador)?.estado == "on" {
                                        Rasgo(f: ["t": "fan-preset-modes"], id: p.purificador!).padding(.horizontal, 12)
                                    }
                                }
                            }
                            ForEach(ext) { FilaInterruptor(nombre: "Extractor · \($0.nombreCorto)", entidad: $0.extractor!, icono: "mdi:fan") }
                        }
                    }
                }
                // lo propio del sitio que vivía en «Aire» del web: Marbella, el deshumidificador (humedad, consumo y
                // potencia); Terralta, uso y costos del A/C — las mismas tarjetas del web (vistas.json «clima-extra»)
                if let extra = casa.vistas["clima-extra"] {
                    ForEach(NodoID.lista(extra.ns("secciones"))) { s in BloqueNodos(nodos: s.nodo.ns("c")) }
                }
            }
            .padding()
        }
        .navigationTitle("Clima")
    }

    static func colorTemp(_ t: Double?) -> Color {
        guard let t else { return .secondary }
        return t < 17 ? .hogar("blue") : t > 26 ? .hogar("red") : t > 24 ? .hogar("amber") : .primary
    }

    static func colorHum(_ h: Double?) -> Color {
        guard let h else { return .secondary }
        return h > 65 || h < 30 ? .hogar("amber") : .primary
    }
}

/// Programa automático del A/C (ha_automations/clima_terralta.py): activo + consignas.
struct ProgramaAC: View {
    @Environment(Casa.self) private var casa
    let ajustes: Manifiesto.Clima.AjustesAC

    var body: some View {
        Tarjeta(padding: 12) {
            VStack(spacing: 10) {
                Toggle(isOn: Binding(get: { casa.e(ajustes.auto)?.estado == "on" }, set: { _ in casa.alternar(ajustes.auto) })) {
                    Label { Text("Programa automático") } icon: { Icono(nombre: "mdi:robot-outline", tam: 18) }
                }
                ForEach(ajustes.numeros, id: \.e) { x in
                    let e = casa.e(x.e)
                    HStack {
                        Label { Text(x.n) } icon: { Icono(nombre: x.i, tam: 18) }
                        Spacer()
                        if let v = e?.numero {
                            Paso(valor: v, paso: e?.num("step") ?? 0.5, unidad: e?.unidad ?? "") { nv in
                                casa.servicio("input_number", "set_value", entidad: x.e, datos: ["value": nv])
                            }
                        }
                    }
                }
            }
        }
    }
}

struct GraficoMulti: View {
    @Environment(Casa.self) private var casa
    let titulo: String
    let series: [(String, String)]   // (nombre, entidad)
    @State private var datos: [(String, Casa.Punto)]?

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 8) {
                Text(titulo).font(.subheadline.weight(.semibold))
                if let datos, !datos.isEmpty {
                    let vs = datos.map(\.1.v)
                    // id = posición: varias series comparten instantes (el id de Punto es su fecha)
                    Chart(Array(datos.enumerated()), id: \.offset) { _, x in
                        let (n, p) = x
                        LineMark(x: .value("Hora", p.t), y: .value("°C", p.v)).foregroundStyle(by: .value("Pieza", n))
                            .interpolationMethod(.catmullRom)
                    }
                    .chartYScale(domain: ((vs.min() ?? 0).rounded(.down) - 1)...((vs.max() ?? 1).rounded(.up) + 1))
                    .chartLegend(position: .bottom)
                    .frame(height: 220)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                }
            }
        }
        .task {
            let r = await casa.estadisticas(series.map(\.1), desde: Date().addingTimeInterval(-86400), periodo: "hour", tipo: "mean")
            datos = series.flatMap { n, e in (r[e] ?? []).map { (n, $0) } }
        }
    }
}

// MARK: música

struct MusicaView: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        let medios = casa.piezasOrdenadas.flatMap { p in [p.parlante, p.tv].compactMap { $0 }.map { (p.nombreCorto, $0) } }
        let orden = medios.sorted { (casa.e($0.1.e)?.estado == "playing" ? 0 : 1) < (casa.e($1.1.e)?.estado == "playing" ? 0 : 1) }
        ScrollView {
            VStack(spacing: 12) {
                ForEach(orden, id: \.1.e) { pieza, m in ReproductorView(pieza: pieza, nombre: m.n, entidad: m.e) }
            }
            .padding()
        }
        .navigationTitle("Música")
    }
}

struct ReproductorView: View {
    /// Entrada de la TV legible: «digital_tv» → «TV digital», «HDMI1» → «HDMI 1».
    static func fuente(_ s: String) -> String {
        let fijos = ["digital_tv": "TV digital", "tv": "TV", "dtv": "TV digital", "atv": "TV analógica"]
        if let f = fijos[s.lowercased()] { return f }
        return s.replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: #"(?i)^hdmi\s*(\d)"#, with: "HDMI $1", options: .regularExpression)
    }

    @Environment(Casa.self) private var casa
    let pieza: String
    let nombre: String
    let entidad: String
    @State private var volumen: Double?

    var body: some View {
        let e = casa.e(entidad)
        let sonando = e?.estado == "playing"
        let apagado = e == nil || e?.estado == "off" || e?.disponible == false
        Tarjeta(padding: 12) {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Group {
                        if let pic = e?.texto("entity_picture") {
                            ImagenHA(ruta: pic)
                        } else {
                            Icono(nombre: e?.esTV == true ? "mdi:television" : "mdi:speaker", tam: 26).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary)
                        }
                    }
                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pieza.isEmpty ? nombre : "\(pieza) · \(nombre)").font(.subheadline.weight(.semibold))
                        Text(e?.texto("media_title") ?? (apagado ? "Apagado" : e?.esTV == true ? "Encendida" : sonando ? "Sonando" : "En pausa")).lineLimit(1)
                        if let ar = e?.texto("media_artist") { Text(ar).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer()
                    if e?.seApaga == true {
                        // encender/apagar (TVs: antes solo se veía su actividad)
                        Button {
                            casa.servicio("media_player", apagado ? "turn_on" : "turn_off", entidad: entidad)
                        } label: {
                            Image(systemName: "power").font(.title3.weight(.semibold))
                                .foregroundStyle(apagado ? Color.secondary : Color.white)
                                .frame(width: 42, height: 42)
                                .background(apagado ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Color.hogar("blue")), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.impact, trigger: apagado)
                        .accessibilityLabel(apagado ? "Encender" : "Apagar")
                    }
                }
                if !apagado, let fuentes = e?.attrs["source_list"] as? [String], fuentes.count > 1 {
                    Picker("Entrada", selection: Binding(get: { e?.texto("source") ?? "" },
                                                         set: { casa.servicio("media_player", "select_source", entidad: entidad, datos: ["source": $0]) })) {
                        if !fuentes.contains(e?.texto("source") ?? "") { Text(Self.fuente(e?.texto("source") ?? "–")).tag(e?.texto("source") ?? "") }
                        ForEach(fuentes, id: \.self) { Text(Self.fuente($0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !apagado {
                    HStack(spacing: 18) {
                        Button { casa.servicio("media_player", "media_previous_track", entidad: entidad) } label: { Image(systemName: "backward.fill") }
                        Button { casa.servicio("media_player", "media_play_pause", entidad: entidad) } label: { Image(systemName: sonando ? "pause.fill" : "play.fill").font(.title2) }
                        Button { casa.servicio("media_player", "media_next_track", entidad: entidad) } label: { Image(systemName: "forward.fill") }
                        Image(systemName: "speaker.wave.2").foregroundStyle(.secondary)
                        Slider(value: Binding(get: { volumen ?? (e?.num("volume_level") ?? 0) }, set: { volumen = $0 }), in: 0...1) { ed in
                            if !ed, let v = volumen {
                                casa.servicio("media_player", "volume_set", entidad: entidad, datos: ["volume_level": v])
                                Task { try? await Task.sleep(nanoseconds: 1_500_000_000); volumen = nil }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: actividad

struct ActividadView: View {
    @Environment(Casa.self) private var casa
    @State private var avisos = false
    @State private var filtro: String?
    @State private var eventos: [Casa.Evento]?
    @State private var ajustes = false

    var body: some View {
        let reglas = casa.manifiesto?.actividad?.entidades ?? [:]
        let cats = Array(Set(reglas.values.map(\.cat))).filter { casa.muestra($0) }.sorted()
        List {
            Picker("", selection: $avisos) { Text("Eventos").tag(false); Text("Avisos").tag(true) }.pickerStyle(.segmented)
            if !avisos {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        chip("Todo", nil)
                        ForEach(cats, id: \.self) { chip(Self.nombreCat($0), $0) }
                    }
                }
            }
            if let eventos {
                let lista = eventos.filter { avisos ? casa.muestra("avisos")
                    : casa.muestra(reglas[$0.entidad]?.cat) && (filtro == nil || reglas[$0.entidad]?.cat == filtro) }
                if lista.isEmpty { Text(avisos ? "Sin avisos en 3 días." : "Nada en las últimas 24 horas.").foregroundStyle(.secondary) }
                ForEach(lista) { FilaEvento(evento: $0, regla: reglas[$0.entidad]) }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Actividad")
        .toolbar { Button { ajustes = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Qué mostrar") }
        .sheet(isPresented: $ajustes) { ActividadAjustes() }
        .task { await casa.suscribirExtra([CatActividad.entidad]) }
        .refreshable { await cargar() }
        .task(id: avisos) { await cargar() }
    }

    private func cargar() async {
        eventos = nil
        let a = casa.manifiesto?.actividad
        if avisos {
            eventos = await casa.registro([a?.avisos].compactMap { $0 }, horas: 72)
        } else {
            let reglas = a?.entidades ?? [:]
            eventos = await casa.registro(Array(reglas.keys), horas: 24).filter { reglas[$0.entidad]?.estados[$0.estado] != nil }
        }
    }

    private func chip(_ t: String, _ c: String?) -> some View {
        Button(t) { filtro = c }.buttonStyle(.bordered).tint(filtro == c ? .accentColor : .secondary).font(.caption)
    }

    static func nombreCat(_ c: String) -> String {
        ["presencia": "Presencia", "aperturas": "Aperturas", "seguridad": "Seguridad", "energia": "Equipos", "flujos": "Flujos"][c] ?? c.capitalized
    }
}

struct FilaEvento: View {
    let evento: Casa.Evento
    let regla: Manifiesto.Actividad.Regla?

    var body: some View {
        let r = regla?.estados[evento.estado]
        HStack(spacing: 12) {
            Icono(nombre: r?[safe: 1] ?? "mdi:bell-outline", tam: 18).foregroundStyle(Color.hogar(r?[safe: 2] ?? "blue"))
                .frame(width: 32, height: 32).background(Color.hogar(r?[safe: 2] ?? "blue").opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(r?[safe: 0] ?? evento.mensaje ?? evento.nombre).lineLimit(2)
                if r == nil, evento.mensaje != nil { Text(evento.nombre).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(evento.cuando, format: .dateTime.hour().minute()).font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Feed de actividad del inicio (2026-10-22): lo último que pasó en la casa, del más reciente al más antiguo —
/// presencia, puerta y alarma (reglas del web), aperturas de todas las puertas y ventanas y movimiento—; se actualiza
/// cada minuto. Cada fila abre el detalle de su entidad.
struct ActividadReciente: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @State private var filas: [Fila] = []
    @State private var avisos: [Casa.Evento] = []
    @State private var cargado = false
    @State private var verAvisos = false
    @State private var ajustes = false

    struct Fila: Identifiable {
        let id = UUID()
        let cat: String
        let entidad: String
        let texto: String
        let icono: String
        let color: String
        let cuando: Date
    }

    var body: some View {
        let activas = (casa.lista(Dinamica.atencion) as? [String]) ?? []
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Actividad").font(.title3.weight(.semibold))
                Spacer()
                Picker("", selection: $verAvisos.animation(.easeInOut(duration: 0.25))) {
                    Text("Eventos").tag(false)
                    Text(activas.isEmpty ? "Avisos" : "Avisos · \(activas.count)").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                Button { ajustes = true } label: { Image(systemName: "gearshape").foregroundStyle(.secondary) }
                    .accessibilityLabel("Qué mostrar en Actividad")
            }
            .padding(.horizontal, 4)
            .sheet(isPresented: $ajustes) { ActividadAjustes() }
            Tarjeta(padding: 12) {
                VStack(spacing: 0) {
                    if verAvisos { listaAvisos(activas) } else { listaEventos }
                }
                .transition(.opacity)
                .id(verAvisos)
            }
        }
        .task(id: casa.fase == .conectada) {
            guard casa.fase == .conectada else { return }
            await casa.suscribirPlantilla(Dinamica.movimiento)
            await casa.suscribirPlantilla(Dinamica.atencion)
            await casa.suscribirExtra([CatActividad.entidad])
            repeat {
                if !cargado || Actividad.shared.activa("inicio") { await cargar() }
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            } while !Task.isCancelled
        }
    }

    @ViewBuilder private var listaEventos: some View {
        let filas = self.filas.filter { casa.muestra($0.cat) }
        if filas.isEmpty {
            Text(cargado ? "Sin actividad en las últimas 24 horas." : "Cargando…").font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(filas.prefix(12)) { f in
            Button { nav.entidad = f.entidad } label: {
                fila(icono: f.icono, color: f.color, texto: f.texto, cuando: f.cuando)
            }
            .buttonStyle(.plain)
            if f.id != filas.prefix(12).last?.id { Divider().padding(.leading, 44) }
        }
    }

    /// Avisos: las alertas activas ahora (sensor.hogar_atencion) y los avisos enviados en 72 h (input_boolean.hogar_avisos).
    @ViewBuilder private func listaAvisos(_ activas: [String]) -> some View {
        let avisos = casa.muestra("avisos") ? self.avisos : []
        if activas.isEmpty && avisos.isEmpty {
            Text("Sin avisos en 3 días.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(activas, id: \.self) { a in
            fila(icono: "mdi:alert-circle-outline", color: "amber", texto: a, cuando: nil)
            Divider().padding(.leading, 44)
        }
        ForEach(avisos.prefix(12)) { ev in
            fila(icono: "mdi:bell-outline", color: "blue", texto: ev.mensaje ?? ev.nombre, cuando: ev.cuando)
            if ev.id != avisos.prefix(12).last?.id { Divider().padding(.leading, 44) }
        }
    }

    private func fila(icono: String, color: String, texto: String, cuando: Date?) -> some View {
        HStack(spacing: 12) {
            Icono(nombre: icono, tam: 17).foregroundStyle(Color.hogar(color))
                .frame(width: 32, height: 32).background(Color.hogar(color).opacity(0.15), in: Circle())
            Text(texto).font(.subheadline).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if let cuando {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(cuando, format: .dateTime.hour().minute()).font(.caption.weight(.medium))
                    Text(Fmt.hace(cuando)).font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Ahora").font(.caption.weight(.semibold)).foregroundStyle(Color.hogar("orange"))
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func cargar() async {
        if let a = casa.manifiesto?.actividad?.avisos {
            avisos = await casa.registro([a], horas: 72).filter { $0.mensaje != nil }
        }
        let reglas = casa.manifiesto?.actividad?.entidades ?? [:]
        var vanos: [String: (String, Bool)] = [:]   // entidad → (texto, es ventana)
        for p in casa.manifiesto?.piezas ?? [] { for v in p.vanos { vanos[v.e] = ("\(p.nombreCorto) · \(v.n)", v.tipo == "ventana") } }
        let mov = ((casa.lista(Dinamica.movimiento) as? [[Any]]) ?? []).compactMap { x -> (String, String)? in
            guard let id = x[safe: 0] as? String else { return nil }
            return (id, x[safe: 1] as? String ?? id)
        }
        let nombresMov = Dictionary(mov, uniquingKeysWith: { a, _ in a })
        let ids = Array(Set(reglas.keys).union(vanos.keys).union(nombresMov.keys))
        let ev = await casa.registro(ids, horas: 24)
        var out: [Fila] = []
        for e in ev {
            if let r = reglas[e.entidad]?.estados[e.estado], r.count >= 3 {
                out.append(Fila(cat: reglas[e.entidad]?.cat ?? "", entidad: e.entidad, texto: r[0], icono: r[1], color: r[2], cuando: e.cuando))
            } else if let (n, ventana) = vanos[e.entidad], e.estado == "on" {
                out.append(Fila(cat: "aperturas", entidad: e.entidad, texto: "\(ventana ? "Se abrió la ventana" : "Se abrió la puerta") · \(n)",
                                icono: ventana ? "mdi:window-open-variant" : "mdi:door-open", color: "orange", cuando: e.cuando))
            } else if let n = nombresMov[e.entidad], e.estado == "on" {
                out.append(Fila(cat: "movimiento", entidad: e.entidad, texto: "Movimiento · \(n)", icono: "mdi:motion-sensor", color: "amber", cuando: e.cuando))
            }
        }
        filas = out.sorted { $0.cuando > $1.cuando }
        cargado = true
    }
}

// MARK: movimiento y baterías

struct MovimientoView: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        let l = (casa.lista(Dinamica.movimiento) as? [[Any]]) ?? []
        List {
            ForEach(l.indices, id: \.self) { i in
                let x = l[i]
                let on = (x[safe: 2] as? String) == "on"
                let t = (x[safe: 3] as? Double).map { Date(timeIntervalSince1970: $0) }
                HStack {
                    Icono(nombre: on ? "mdi:motion-sensor" : "mdi:motion-sensor-off", tam: 20)
                        .foregroundStyle(on ? Color.hogar("amber") : .secondary)
                    Text(x[safe: 1] as? String ?? "–")
                    Spacer()
                    Text(on ? "Ahora" : t.map { Fmt.hace($0) } ?? "–").foregroundStyle(on ? Color.hogar("amber") : .secondary)
                }
            }
        }
        .overlay { if l.isEmpty { ProgressView() } }
        .navigationTitle("Movimiento")
        .task { await casa.suscribirPlantilla(Dinamica.movimiento) }
    }
}

struct BateriasView: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        let l = (casa.lista(Dinamica.baterias) as? [[Any]]) ?? []
        List {
            ForEach(l.indices, id: \.self) { i in
                let x = l[i]
                let v = (x[safe: 2] as? Int) ?? Int((x[safe: 2] as? Double) ?? 0)
                HStack {
                    Icono(nombre: v <= 20 ? "mdi:battery-alert" : v <= 60 ? "mdi:battery-50" : "mdi:battery", tam: 20)
                        .foregroundStyle(v <= 20 ? Color.hogar("red") : v <= 40 ? Color.hogar("amber") : Color.hogar("green"))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(x[safe: 1] as? String ?? "–").lineLimit(1)
                        if let a = x[safe: 3] as? String, !a.isEmpty { Text(a).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Text("\(v) %").monospacedDigit().foregroundStyle(v <= 20 ? Color.hogar("red") : .secondary)
                }
            }
        }
        .overlay { if l.isEmpty { ProgressView() } }
        .navigationTitle("Baterías")
        .task { await casa.suscribirPlantilla(Dinamica.baterias) }
    }
}

// MARK: wallbox

struct WallboxPanel: View {
    @Environment(Casa.self) private var casa
    @State private var dias: [Casa.Punto]?

    /// Los mismos textos que el Hogar web (hogar_tarjetas, estado del Wallbox).
    static let estados = ["Charging": "Cargando", "Ready": "Listo", "Disconnected": "Desconectado",
                          "Connected: waiting car demand": "Esperando al auto", "Paused by user": "En pausa",
                          "Scheduled": "Programado", "Locked": "Bloqueado", "Waiting for next schedule": "Programado",
                          "Error": "Error", "Updating": "Actualizando"]

    static func amperes(_ casa: Casa, _ wb: Manifiesto.Ahora.Wallbox) -> String {
        let w = casa.e(wb.p)?.numero ?? 0
        let v = casa.e(wb.v)?.numero ?? 230
        let a = Int((w / (v > 0 ? v : 230)).rounded())
        if let mx = casa.e(wb.max)?.numero { return "\(a)/\(Int(mx)) A" }
        return "\(a) A"
    }

    var body: some View {
        if let wb = casa.manifiesto?.ahora?.wallbox {
            let w = casa.e(wb.p)?.numero ?? 0
            let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: cols, spacing: 10) {
                    Ficha(icono: "mdi:ev-station", valor: Fmt.watts(w), etiqueta: w > 200 ? "Cargando" : "Sin cargar",
                          color: .hogar("green"), activa: w > 200)
                    Ficha(icono: "mdi:current-ac", valor: Self.amperes(casa, wb), etiqueta: "Corriente", color: .hogar("blue"))
                    Ficha(icono: "mdi:battery-charging", valor: Fmt.kwh(casa.e(wb.sesion_kwh)?.numero),
                          etiqueta: casa.e(wb.sesion_km)?.numero.map { "Sesión · \(Fmt.num($0)) km" } ?? "Sesión", color: .hogar("teal"))
                }
                if let mx = wb.max, let e = casa.e(mx), let v = e.numero {
                    Tarjeta(padding: 12) {
                        HStack {
                            Label { Text("Límite de carga") } icon: { Icono(nombre: "mdi:speedometer", tam: 18) }
                            Spacer()
                            Paso(valor: v, paso: e.num("step") ?? 1, unidad: " A", minimo: e.num("min"), maximo: e.num("max")) { nv in
                                casa.servicio("number", "set_value", entidad: mx, datos: ["value": nv])
                            }
                        }
                    }
                }
                if let est = casa.e(wb.estado) {
                    Text("Estado: \(Self.estados[est.estado] ?? est.estado)").font(.footnote).foregroundStyle(.secondary)
                }
                GraficoSensor(titulo: "Potencia 6 h", entidad: wb.p, unidad: "W", color: .hogar("green"), horas: 6, desdeCero: true)
                if let k = wb.kwh {
                    Tarjeta {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("kWh por día (14 d)").font(.subheadline.weight(.semibold))
                            if let dias {
                                Chart(dias) { BarMark(x: .value("Día", $0.t, unit: .day), y: .value("kWh", $0.v)).foregroundStyle(Color.hogar("green")) }
                                    .frame(height: 160)
                                Text("Total: \(Fmt.kwh(dias.map(\.v).reduce(0, +)))").font(.caption).foregroundStyle(.secondary)
                            } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
                        }
                    }
                    .task {
                        let r = await casa.estadisticas([k], desde: Calendar.current.startOfDay(for: Date()).addingTimeInterval(-13 * 86400),
                                                        periodo: "day", tipo: "change")
                        dias = r[k] ?? []
                    }
                }
            }
        }
    }
}
