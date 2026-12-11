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
                web("Energía · Total", "mdi:lightning-bolt-circle", .hogar("amber"), "energia-plus")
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
    @State private var apagarTodas = false
    @State private var abiertas: Set<String> = []
    /// $ de las luces en el mes (energía de Powercalc × precio actual del kWh, como Consumos › Iluminación); 1.67.0
    @State private var costoMes: Double?

    private func cargarCostoMes(_ lu: [Manifiesto.PiezaLuces]) async {
        guard casa.fase == .conectada else { return }
        let ini = Calendar.current.dateInterval(of: .month, for: .now)!.start
        let r = await casa.estadisticas(lu.flatMap { $0.luces.map(\.e) }, desde: ini, periodo: "day", tipo: "change")
        let kwh = r.values.flatMap { $0 }.filter { $0.t >= ini }.reduce(0) { $0 + max(0, $1.v) }
        let precio = casa.manifiesto?.consumos.flatMap { casa.e($0.precio)?.numero } ?? 0
        costoMes = kwh > 0 && precio > 0 ? kwh * precio : nil
    }

    /// 0.81 (2026-11-19, QA con el dueño: «la vista de luces no habla el lenguaje de la app»):
    /// - arriba, fichas de dato en fila: prendidas (⏻ = apagar todas, con confirmación), consumo de las luces y piezas con luz;
    /// - las piezas con luz primero, con el encabezado de una línea de las secciones («Dormitorio principal · 3 de 6 ›», abre la
    ///   pieza) y el círculo de 34 a la derecha para prender/apagar todas;
    /// - las apagadas plegadas en filas de equipo (2 por fila): el ícono las prende todas, tocar la fila despliega sus luces.
    var body: some View {
        let piezas = casa.piezasOrdenadas.flatMap { [$0] + (casa.manifiesto?.hijas(de: $0) ?? []) }.filter { !$0.luces.isEmpty }
        let encendida: (Manifiesto.Pieza) -> Bool = { p in p.luces.contains { casa.e($0.e)?.estado == "on" } }
        let prendidas = piezas.flatMap(\.luces).filter { casa.e($0.e)?.estado == "on" }.map(\.e)
        let watts = prendidas.compactMap { casa.consumoW($0) }.reduce(0, +)
        let conLuz = piezas.filter(encendida)
        let abiertasApagadas = piezas.filter { !encendida($0) && abiertas.contains($0.id) }
        let plegadas = piezas.filter { !encendida($0) && !abiertas.contains($0.id) }
        ScrollView {
            Columnas(espacio: 16) {   // en la pared, las piezas en 2–3 columnas (0.77)
                // 1.67.0 (propuesta B «Luces · encabezado», 10-dic): el encabezado es la tarjeta «Ahora» de Uso de luces
                // (n/total, W, barra y cápsulas por pieza que abren la pieza) con pie: piezas con luz · $ del mes · Apagar todas
                Group {
                    if let lu = casa.manifiesto?.luces_uso, !lu.isEmpty {
                        LucesAhora(piezas: lu, navegable: true) {
                            HStack {
                                Text("\(conLuz.count) de \(piezas.count) piezas" + (costoMes.map { " · \(Fmt.pesos($0)) este mes" } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                                Spacer()
                                if !prendidas.isEmpty {
                                    Button { apagarTodas = true } label: { Label("Apagar todas", systemImage: "lightbulb.slash").font(.subheadline.weight(.semibold)) }
                                        .botonVidrio().tint(.hogar("amber")).controlSize(.small)
                                }
                            }
                            .padding(.top, 10)
                            .overlay(alignment: .top) { Rectangle().fill(Color(uiColor: .separator)).frame(height: 1) }
                        }
                        .task(id: casa.fase == .conectada) { await cargarCostoMes(lu) }
                    } else {
                        Heroe(etiqueta: "Luces", icono: "mdi:lightbulb-group", color: .hogar("amber"),
                              cifra: prendidas.isEmpty ? "Todas apagadas" : "\(prendidas.count) \(prendidas.count == 1 ? "prendida" : "prendidas")",
                              detalle: watts >= 1 ? Fmt.watts(watts) : nil) {
                            HStack {
                                Text("\(conLuz.count) de \(piezas.count) piezas con luz").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                if !prendidas.isEmpty {
                                    Button { apagarTodas = true } label: { Label("Apagar todas", systemImage: "lightbulb.slash").font(.subheadline.weight(.semibold)) }
                                        .botonVidrio().tint(.hogar("amber")).controlSize(.small)
                                }
                            }
                        }
                    }
                }
                .anchoCompleto()
                ForEach(conLuz + abiertasApagadas) { p in grupo(p) }
                if !plegadas.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Apagadas").font(.headline).padding(.horizontal, 4)
                        GrillaFichasLayout(espacio: FilaMedidas.espacio) {
                            ForEach(plegadas) { p in plegada(p) }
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
        .alert("¿Apagar las \(prendidas.count) luces prendidas?", isPresented: $apagarTodas) {
            Button("Apagar", role: .destructive) {
                casa.antesDeApagar { casa.servicio("light", "turn_off", entidad: nil, datos: ["entity_id": prendidas.filter { !casa.lucesAparte.contains($0) }]) }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    /// Prender todas (ninguna prendida) o apagar las prendidas
    private func alternar(_ p: Manifiesto.Pieza) {
        let ids = p.luces.map(\.e)
        let on = ids.filter { casa.e($0)?.estado == "on" }
        casa.servicio("light", on.isEmpty ? "turn_on" : "turn_off", entidad: nil, datos: ["entity_id": on.isEmpty ? ids : on])
    }

    private func grupo(_ p: Manifiesto.Pieza) -> some View {
        let ids = p.luces.map(\.e)
        let on = ids.filter { casa.e($0)?.estado == "on" }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // el encabezado de las secciones: una línea, y abre la pieza
                NavigationLink(value: Ruta.pieza(p.id)) {
                    HStack(spacing: 6) {
                        Text(p.titulo).font(.headline).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                        Text(on == 0 ? "· apagadas" : "· \(on) de \(ids.count)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.tocable)
                Spacer(minLength: 0)
                if on == 0 && abiertas.contains(p.id) {
                    Button { withAnimation(.snappy) { _ = abiertas.remove(p.id) } } label: {
                        Image(systemName: "chevron.up").font(.caption.weight(.bold)).foregroundStyle(.secondary).frame(width: 34, height: 34)
                    }
                    .buttonStyle(.tocable)
                }
                Button { alternar(p) } label: { CirculoFila(icono: "mdi:lightbulb-group", color: .hogar("amber"), activo: on > 0) }
                    .buttonStyle(.tocable).sensoryFeedback(.selection, trigger: on)
                    .accessibilityLabel(on > 0 ? "Apagar las luces de \(p.titulo)" : "Prender las luces de \(p.titulo)")
            }
            .padding(.leading, 4)
            GrillaTiles {
                ForEach(p.luces, id: \.e) { l in
                    TileNodo(n: ["t": "tile", "e": l.e, "n": l.n, "v": true, "c": "amber", "itap": ["toggle": l.e]])
                }
            }
        }
        .grupo()
    }

    /// Pieza apagada plegada: fila de equipo; el ícono prende todas, tocar despliega sus luces
    private func plegada(_ p: Manifiesto.Pieza) -> some View {
        // como TileNodo: el ícono es su propio botón (prender todas); el resto de la tarjeta despliega
        Tarjeta(padding: FilaMedidas.margenH, vertical: FilaMedidas.margenV, encendido: false) {
                HStack(spacing: FilaMedidas.espacio) {
                    Button { alternar(p) } label: { CirculoFila(icono: p.icono, color: .hogar("amber"), activo: false) }
                        .buttonStyle(.tocable)
                        .accessibilityLabel("Prender las luces de \(p.titulo)")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.nombreCorto).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                        Text(p.luces.count == 1 ? "1 luz" : "\(p.luces.count) luces").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: FilaMedidas.contenido)
        }
        .contentShape(RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous))
        .onTapGesture { withAnimation(.snappy) { _ = abiertas.insert(p.id) } }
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
                .buttonStyle(.tocable)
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
        .buttonStyle(.tocable)
        .overlay(alignment: .topTrailing) { CirculoConsumo(entidad: entidad) }
        .disabled(!disponible)
        .opacity(disponible ? 1 : 0.55)
        .sensoryFeedback(.selection, trigger: on)
        .menuEntidad(entidad)
        .ocultable(entidad)
    }
}

// MARK: clima (2026-10-22: Clima y Aire fusionados en una sola sección)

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
                            let u = e?.unidad ?? ""
                            Paso(valor: v, paso: e?.num("step") ?? 0.5, unidad: u == "°C" || u.isEmpty ? nil : " \(u)",
                                 minimo: e?.num("min"), maximo: e?.num("max")) { nv in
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
                        LineMark(x: .value("Hora", p.t), y: .value("°C", p.v)).foregroundStyle(by: .value("Pieza", n)).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round)).interpolationMethod(.monotone)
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
        let sonando = orden.filter { casa.e($0.1.e)?.estado == "playing" }
        ScrollView {
            VStack(spacing: 12) {
                // 1.0.3: abre con su cifra, como cada sección
                Heroe(etiqueta: "Música", icono: "mdi:music", color: .hogar("purple"),
                      cifra: sonando.isEmpty ? "Nada sonando" : sonando.count == 1 ? "1 sonando" : "\(sonando.count) sonando",
                      detalle: sonando.first.map { s in [casa.e(s.1.e)?.texto("media_title"), s.0].compactMap { $0 }.joined(separator: " · ") })
                ForEach(orden, id: \.1.e) { pieza, m in ReproductorView(pieza: pieza, nombre: m.n, entidad: m.e) }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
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
        Tarjeta(padding: 12, tinte: .hogar("purple"), dato: sonando) {   // 1.7.0: sonando = teñida
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Group {
                        if let pic = e?.texto("entity_picture") {
                            ImagenHA(ruta: pic)
                        } else {
                            // 1.0.3: sin carátula, el círculo de la fila (morado sonando, gris apagado)
                            CirculoFila(icono: e?.esTV == true ? "mdi:television" : "mdi:speaker", color: .hogar("purple"), activo: !apagado,
                                        escala: 56 / FilaMedidas.icono)
                        }
                    }
                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                            // 1.0.3: el ⏻ de los tiles (círculo tenue con el color del equipo), no un círculo azul relleno
                            Image(systemName: "power").font(.system(size: 15, weight: .bold))
                                .foregroundStyle(apagado ? Color.secondary : Color.hogar("purple"))
                                .frame(width: FilaMedidas.icono, height: FilaMedidas.icono)
                                .background(apagado ? Color.gray.opacity(0.16) : Color.hogar("purple").opacity(0.22), in: Circle())
                        }
                        .buttonStyle(.tocable)
                        .sensoryFeedback(.impact, trigger: apagado)
                        .accessibilityLabel(apagado ? "Encender" : "Apagar")
                    }
                }
                if !apagado, let fuentes = e?.attrs["source_list"] as? [String], fuentes.count > 1 {
                    HStack {
                        Text("Entrada").foregroundStyle(.secondary)
                        Spacer()
                        Picker("Entrada", selection: Binding(get: { e?.texto("source") ?? "" },
                                                             set: { casa.servicio("media_player", "select_source", entidad: entidad, datos: ["source": $0]) })) {
                            if !fuentes.contains(e?.texto("source") ?? "") {
                                Text(e?.texto("source").map { Self.fuente($0) } ?? "Elegir…").tag(e?.texto("source") ?? "")
                            }
                            ForEach(fuentes, id: \.self) { Text(Self.fuente($0)).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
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
                    .buttonStyle(.tocable)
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
            SelectorVidrio(opciones: [(false, "Eventos"), (true, "Avisos")], seleccion: $avisos)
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
                if avisos {
                    let vis = BandejaAvisos.shared.visibles(casa.sitio.id, lista)
                    if !lista.isEmpty && vis.isEmpty { Text("Sin avisos (borrados).").foregroundStyle(.secondary) }
                    ForEach(vis) { ev in
                        Button { Presentador.hoja(casa) { LectorAviso(evento: ev) } } label: { FilaAviso(evento: ev) }.buttonStyle(.tocable)
                            .swipeActions { Button(role: .destructive) { withAnimation { BandejaAvisos.shared.borrar(casa.sitio.id, ev) } } label: { Label("Borrar", systemImage: "trash") } }
                    }
                } else {
                    ForEach(lista) { FilaEvento(evento: $0, regla: reglas[$0.entidad]) }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Actividad")
        .toolbar {
            if avisos {
                Button("Borrar todo", role: .destructive) {
                    Presentador.confirmar("¿Borrar todos los avisos?", "Se ocultan en este teléfono; los nuevos seguirán llegando.", boton: "Borrar todo") {
                        withAnimation { BandejaAvisos.shared.borrarTodo(casa.sitio.id) }
                    }
                }.tint(.red)
            }
            Button { ajustes = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Qué mostrar")
        }
        .sheet(isPresented: $ajustes) { ActividadAjustes() }
        .task { await casa.suscribirExtra([CatActividad.entidad]) }
        .refreshable { await cargar() }
        // 1.0.3: también cuando termina de conectarse (abierta al arrancar la app, la primera carga salía vacía y no se repetía)
        .task(id: "\(avisos)-\(casa.fase == .conectada)") { if casa.fase == .conectada { await cargar() } }
    }

    private func cargar() async {
        eventos = nil
        let a = casa.manifiesto?.actividad
        if avisos {
            eventos = await casa.registro([a?.avisos].compactMap { $0 }, horas: 72)
        } else {
            let reglas = a?.entidades ?? [:]
            let raw = await casa.registro(Array(reglas.keys), horas: 24).filter { reglas[$0.entidad]?.estados[$0.estado] != nil }
            var limpios: [Casa.Evento] = []
            for ev in raw {
                let texto = reglas[ev.entidad]?.estados[ev.estado]?[safe: 0] ?? ev.nombre
                if let u = limpios.last {
                    let textoU = reglas[u.entidad]?.estados[u.estado]?[safe: 0] ?? u.nombre
                    if texto == textoU && abs(u.cuando.timeIntervalSince(ev.cuando)) < 300 {
                        continue
                    }
                }
                limpios.append(ev)
            }
            eventos = limpios
        }
    }

    private func chip(_ t: String, _ c: String?) -> some View {
        Button(t) { filtro = c }.botonVidrio().tint(filtro == c ? .accentColor : .secondary).font(.caption)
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
        let texto = r?[safe: 0] ?? evento.nombre
        let esDisparoRaw = evento.mensaje?.hasPrefix("triggered by") ?? false
        let detalle = (evento.mensaje != nil && !esDisparoRaw) ? evento.mensaje : nil
        HStack(spacing: 12) {
            Icono(nombre: r?[safe: 1] ?? "mdi:bell-outline", tam: 18).foregroundStyle(Color.hogar(r?[safe: 2] ?? "blue"))
                .frame(width: 32, height: 32).background(Color.hogar(r?[safe: 2] ?? "blue").opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(texto).lineLimit(2)
                if let detalle {
                    Text(TextoAviso.plano(detalle)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                } else if r == nil, evento.mensaje != nil {
                    Text(evento.nombre).font(.caption).foregroundStyle(.secondary)
                }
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
        let activas = casa.lineas(Dinamica.atencion)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Actividad").font(.title3.weight(.semibold))
                Spacer()
                SelectorVidrio(opciones: [(false, "Eventos"), (true, activas.isEmpty ? "Avisos" : "Avisos · \(activas.count)")], seleccion: $verAvisos.animation(.easeInOut(duration: 0.25)))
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
            if let k = ProcessInfo.processInfo.environment["HOGAR_RESUMEN"], k.hasPrefix("avisos") {   // simulador
                await cargar(); verAvisos = true
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                let l = BandejaAvisos.shared.visibles(casa.sitio.id, avisos)
                // DEBUG (capturas): HOGAR_FILTRO=<texto> abre el primer aviso que lo contenga
                let f = ProcessInfo.processInfo.environment["HOGAR_FILTRO"] ?? ""
                if k == "avisos-lector", let ev = l.first(where: { f.isEmpty || $0.nombre.contains(f) }) ?? l.first { Presentador.hoja(casa) { LectorAviso(evento: ev) } }
                if k == "avisos-lista" { Presentador.hoja(casa) { ListaAvisos(avisos: l) } }
            }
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
            .buttonStyle(.tocable)
            if f.id != filas.prefix(12).last?.id { Divider().padding(.leading, 44) }
        }
    }

    /// Avisos: las alertas activas ahora (sensor.hogar_atencion) y los avisos enviados en 72 h (input_boolean.hogar_avisos).
    /// Cada aviso abre el lector (mensaje completo); mantener apretado lo borra; abajo «Ver todos» y «Borrar todo»
    /// (BandejaAvisos: el borrado es local del teléfono).
    @ViewBuilder private func listaAvisos(_ activas: [String]) -> some View {
        let sitio = casa.sitio.id
        let todos = casa.muestra("avisos") ? BandejaAvisos.shared.visibles(sitio, self.avisos) : []
        let avisos = Array(todos.prefix(12))
        if activas.isEmpty && avisos.isEmpty {
            Text("Sin avisos en 3 días.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(activas, id: \.self) { a in
            Button {
                Presentador.hoja(casa) { LectorAviso(evento: Casa.Evento(entidad: "", estado: "", cuando: Date(), nombre: "Atención", mensaje: a), activo: true) }
            } label: { fila(icono: "mdi:alert-circle-outline", color: "amber", texto: a, cuando: nil) }
            .buttonStyle(.tocable)
            Divider().padding(.leading, 44)
        }
        ForEach(avisos) { ev in
            Button { Presentador.hoja(casa) { LectorAviso(evento: ev) } } label: { FilaAviso(evento: ev) }
                .buttonStyle(.tocable)
                .contextMenu {
                    Button { Presentador.hoja(casa) { LectorAviso(evento: ev) } } label: { Label("Leer", systemImage: "text.alignleft") }
                    Button(role: .destructive) { withAnimation { BandejaAvisos.shared.borrar(sitio, ev) } } label: { Label("Borrar", systemImage: "trash") }
                }
            if ev.id != avisos.last?.id { Divider().padding(.leading, 44) }
        }
        if !todos.isEmpty {
            Divider().padding(.top, 4)
            HStack {
                Button {
                    let lista = self.avisos
                    Presentador.hoja(casa) { ListaAvisos(avisos: lista, activas: activas) }
                } label: { Label(todos.count > avisos.count ? "Ver todos (\(todos.count))" : "Ver todos", systemImage: "list.bullet") }
                Spacer()
                Button(role: .destructive) {
                    Presentador.confirmar("¿Borrar los \(todos.count) avisos?", "Se ocultan en este teléfono; los nuevos seguirán llegando.", boton: "Borrar todo") {
                        withAnimation { BandejaAvisos.shared.borrarTodo(sitio) }
                    }
                } label: { Label("Borrar todo", systemImage: "trash") }
                .tint(.red)
            }
            .font(.subheadline).buttonStyle(.borderless).padding(.top, 10)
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
            let ocultar = casa.manifiesto?.actividad?.ocultar ?? []
            avisos = await casa.registro([a], horas: 72).filter { ev in
                guard let m = ev.mensaje else { return false }
                let texto = "\(ev.nombre) \(m)"
                return !ocultar.contains { texto.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
            }
        }
        let reglas = casa.manifiesto?.actividad?.entidades ?? [:]
        var vanos: [String: (String, Bool)] = [:]   // entidad → (texto, es ventana)
        for p in casa.manifiesto?.piezas ?? [] { for v in p.vanos { vanos[v.e] = (v.n == p.nombreCorto || v.n.isEmpty ? p.nombreCorto : "\(p.nombreCorto) · \(v.n)", v.tipo == "ventana") } }
        // movimiento por área (2026-11-21): el nombre de la fila es el área de HA («Hall», no «Presence Multi-Sensor FP300»)
        let mov = ((casa.lista(Dinamica.movimiento) as? [[Any]]) ?? []).compactMap { x -> (String, (String, String))? in
            guard let id = x[safe: 0] as? String else { return nil }
            let area = x[safe: 4] as? String ?? "", an = x[safe: 5] as? String ?? ""
            return (id, (area.isEmpty ? id : area, an.isEmpty ? (x[safe: 1] as? String ?? id) : an))
        }
        let areaMov = Dictionary(mov, uniquingKeysWith: { a, _ in a })
        let social = Set(casa.manifiesto?.actividad?.zona_social ?? [])
        let personas = casa.manifiesto?.actividad?.personas
        let ids = Array(Set(reglas.keys).union(vanos.keys))
        let ev = await casa.registro(ids, horas: 24)
        // el movimiento sin el filtro de rebotes (un FP300 marca presencia 10–20 s: «limpiar» la tomaba por rebote)
        let evMov = await casa.registro(Array(areaMov.keys) + (personas.map { [$0] } ?? []), horas: 24, limpio: false)
            .filter { !["unavailable", "unknown"].contains($0.estado) }
        var out: [Fila] = []
        out += Self.sesionesMovimiento(evMov, areas: areaMov, social: social, personas: personas)
        for e in ev {
            if let r = reglas[e.entidad]?.estados[e.estado], r.count >= 3 {
                out.append(Fila(cat: reglas[e.entidad]?.cat ?? "", entidad: e.entidad, texto: r[0], icono: r[1], color: r[2], cuando: e.cuando))
            } else if let (n, ventana) = vanos[e.entidad], e.estado == "on" {
                out.append(Fila(cat: "aperturas", entidad: e.entidad, texto: "\(ventana ? "Se abrió la ventana" : "Se abrió la puerta") · \(n)",
                                icono: ventana ? "mdi:window-open-variant" : "mdi:door-open", color: "orange", cuando: e.cuando))
            }
        }
        let ordenadas = out.sorted { $0.cuando > $1.cuando }
        var limpias: [Fila] = []
        for f in ordenadas {
            if let u = limpias.last, u.texto == f.texto, abs(u.cuando.timeIntervalSince(f.cuando)) < 300 {
                continue
            }
            limpias.append(f)
        }
        filas = limpias
        cargado = true
    }
}

extension ActividadReciente {
    /// Movimiento sin «flood» (2026-11-21, pedido del dueño: en Marbella se vive en cocina-comedor-living y la Actividad era
    /// una lista de «Movimiento · …»). Por área de HA (varios sensores de la misma área = uno):
    /// - una fila por visita: empieza con movimiento tras ≥ 30 min sin nada en esa área; dice cuánto duró
    /// - con gente en casa (personas_en_casa > 0 en ese momento), la zona social no sale
    /// - con la casa vacía sale siempre, aunque sea la zona social (seguridad), en rojo
    static func sesionesMovimiento(_ ev: [Casa.Evento], areas: [String: (String, String)], social: Set<String>,
                                   personas: String?) -> [Fila] {
        let pausa: TimeInterval = 30 * 60
        let asc = ev.sorted { $0.cuando < $1.cuando }
        // personas en casa a lo largo del tiempo (si el registro no trae cambios en 24 h, se usa «hay gente»)
        let cambiosPersonas = asc.filter { $0.entidad == personas }.map { ($0.cuando, Int(Double($0.estado) ?? 1)) }
        func gente(_ t: Date) -> Bool {
            var n = cambiosPersonas.first.map { _ in 1 } ?? 1
            for (c, v) in cambiosPersonas where c <= t { n = v }
            return n > 0
        }
        struct Sesion { var inicio: Date; var fin: Date; let area: String; let nombre: String; let vacia: Bool; let entidad: String }
        var abiertas: [String: Sesion] = [:]
        var hechas: [Sesion] = []
        for e in asc {
            guard let (area, nombre) = areas[e.entidad] else { continue }
            if var s = abiertas[area] {
                if e.estado == "on" && e.cuando.timeIntervalSince(s.fin) >= pausa {
                    hechas.append(s)
                    abiertas[area] = Sesion(inicio: e.cuando, fin: e.cuando, area: area, nombre: nombre, vacia: !gente(e.cuando), entidad: e.entidad)
                } else {
                    s.fin = max(s.fin, e.cuando)
                    abiertas[area] = s
                }
            } else if e.estado == "on" {
                abiertas[area] = Sesion(inicio: e.cuando, fin: e.cuando, area: area, nombre: nombre, vacia: !gente(e.cuando), entidad: e.entidad)
            }
        }
        hechas += abiertas.values
        return hechas.compactMap { s in
            if !s.vacia && social.contains(s.area) { return nil }
            let min = Int(s.fin.timeIntervalSince(s.inicio) / 60)
            let dur = min >= 1 ? " · \(min) min" : ""
            return Fila(cat: "movimiento", entidad: s.entidad,
                        texto: s.vacia ? "Movimiento con la casa vacía · \(s.nombre)\(dur)" : "Movimiento · \(s.nombre)\(dur)",
                        icono: "mdi:motion-sensor", color: s.vacia ? "red" : "amber", cuando: s.inicio)
        }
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
                    Icono(nombre: on ? "mdi:motion-sensor" : "mdi:motion-sensor-off", tam: 17)
                        .foregroundStyle(on ? Color.hogar("amber") : Color.hogar("blue"))
                        .frame(width: 32, height: 32).background((on ? Color.hogar("amber") : Color.hogar("blue")).opacity(0.16), in: Circle())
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
        let pct: ([Any]) -> Int = { x in (x[safe: 2] as? Int) ?? Int((x[safe: 2] as? Double) ?? 0) }
        let bajas = l.filter { pct($0) <= 20 }
        List {
            // 1.0.1: abre con su cifra (las bajas primero: la lista ya viene de menor a mayor)
            if !l.isEmpty {
                Section {
                    Heroe(etiqueta: "Pilas", icono: bajas.isEmpty ? "mdi:battery" : "mdi:battery-alert",
                          color: bajas.isEmpty ? .hogar("green") : .hogar("red"),
                          cifra: bajas.isEmpty ? "Todas bien" : bajas.count == 1 ? "1 baja" : "\(bajas.count) bajas",
                          detalle: bajas.count == 1 ? "\(bajas[0][safe: 1] as? String ?? "") · \(pct(bajas[0])) %" : "\(l.count) en total")
                }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            ForEach(l.indices, id: \.self) { i in
                let x = l[i]
                let v = (x[safe: 2] as? Int) ?? Int((x[safe: 2] as? Double) ?? 0)
                HStack {
                    let cb = v <= 20 ? Color.hogar("red") : v <= 40 ? Color.hogar("amber") : Color.hogar("green")
                    Icono(nombre: v <= 20 ? "mdi:battery-alert" : v <= 60 ? "mdi:battery-50" : "mdi:battery", tam: 17)
                        .foregroundStyle(cb).frame(width: 32, height: 32).background(cb.opacity(0.16), in: Circle())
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
                          "Error": "Error", "Updating": "Actualizando", "Waiting for car demand": "Esperando al auto",
                          "Waiting": "Esperando", "Waiting in queue by Power Sharing": "En cola", "Waiting in queue by Power Boost": "En cola"]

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
            VStack(alignment: .leading, spacing: 16) {
                ControlCarga(wb: wb, siempre: true)
                GrillaFichas {
                    Ficha(icono: "mdi:ev-station", valor: Fmt.watts(w), etiqueta: w > 200 ? "Cargando" : "Sin cargar",
                          color: .hogar("green"), activa: w > 200)
                    Ficha(icono: "mdi:current-ac", valor: Self.amperes(casa, wb), etiqueta: "Corriente", color: .hogar("blue"))
                    Ficha(icono: "mdi:battery-charging", valor: Fmt.kwh(casa.e(wb.sesion_kwh)?.numero),
                          etiqueta: casa.e(wb.sesion_km)?.numero.map { "Sesión · \(Fmt.num($0)) km" } ?? "Sesión", color: .hogar("teal"))
                }
                // 1.21.0 (2026-11-29, pedido del dueño): lo nuevo de la integración local (OCPP)
                WallboxLocal(wb: wb)
                if let mx = wb.max, let e = casa.e(mx), let v = e.numero {
                    Tarjeta(padding: 12) {
                        HStack {
                            Label { Text(wb.limite != nil ? "Máximo del cargador" : "Límite de carga") } icon: { Icono(nombre: "mdi:speedometer", tam: 18) }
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
                GraficoSensor(titulo: "Potencia 6 h", entidad: wb.p, unidad: "W", color: Idioma.auto, horas: 6, desdeCero: true, icono: "mdi:flash")
                if let k = wb.kwh {
                    Tarjeta {
                        VStack(alignment: .leading, spacing: 10) {
                            // 1.7.2: lenguaje aprobado (encabezado teñido, total en cápsula, eje a la derecha y grilla tenue)
                            EncabezadoTenido(icono: "mdi:chart-bar", titulo: "kWh por día", subtitulo: "Últimos 14 días", color: Idioma.auto) {
                                if let dias {
                                    Text(Fmt.kwh(dias.map(\.v).reduce(0, +))).font(.subheadline.bold()).monospacedDigit().foregroundStyle(Idioma.auto)
                                        .padding(.horizontal, 10).padding(.vertical, 4)
                                        .background(Idioma.auto.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                            if let dias {
                                Chart(dias) { BarMark(x: .value("Día", $0.t, unit: .day), y: .value("kWh", $0.v))
                                    .foregroundStyle(LinearGradient(colors: [Idioma.auto.opacity(0.55), Idioma.auto], startPoint: .bottom, endPoint: .top)).cornerRadius(4) }
                                    .chartXAxis { AxisMarks(values: .stride(by: .day, count: 3)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(Color.secondary) } }
                                    .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2)); AxisValueLabel().foregroundStyle(Color.secondary) } }
                                    .frame(height: 160)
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


/// Datos del Wallbox por OCPP (1.21.0): límite que le deja la casa (balanceo), tiempo de la sesión, conexión con el cargador y
/// por qué terminó la última carga. Cada fila en el lenguaje de la app (ícono, cifra, texto corto).
struct WallboxLocal: View {
    @Environment(Casa.self) private var casa
    let wb: Manifiesto.Ahora.Wallbox

    static let motivos = ["EVDisconnected": "Auto desenchufado", "Local": "Detenida en el cargador", "Remote": "Detenida desde la app",
                          "PowerLoss": "Corte de luz", "Reboot": "Reinicio del cargador", "HardReset": "Reinicio del cargador",
                          "SoftReset": "Reinicio del cargador", "EmergencyStop": "Parada de emergencia", "DeAuthorized": "No autorizada",
                          "UnlockCommand": "Desbloqueo", "Other": "El auto terminó (lleno o pausa del auto)"]

    var body: some View {
        let cargando = casa.e(wb.estado)?.estado == "Charging"
        let lim = wb.limite.flatMap { casa.e($0)?.numero }
        let emp = wb.empalme_a.flatMap { casa.e($0)?.numero }
        let aut = wb.auto_a.flatMap { casa.e($0)?.numero }
        let casaA = emp.map { max(0, $0 - (aut ?? 0)) }
        let conectado = wb.conexion.flatMap { casa.e($0) }.map { !["unavailable", "unknown"].contains($0.estado) }
        let min = wb.tiempo.flatMap { casa.e($0)?.numero }
        let fin = wb.fin.flatMap { casa.e($0)?.estado }.flatMap { $0.isEmpty || $0 == "unknown" ? nil : $0 }
        let latido = wb.latido.flatMap { casa.e($0)?.estado }.flatMap { ISO8601DateFormatter().date(from: $0) }
        VStack(spacing: 8) {
            if let lim {
                fila("mdi:scale-balance", "\(Int(lim)) A",
                     casaA.map { "Límite ahora · la casa usa \(Int($0.rounded())) A de \(Int(wb.limite_a ?? 58))" } ?? "Límite ahora",
                     lim < 32 ? .hogar("amber") : .hogar("green"))
            }
            if cargando, let min, min > 0 {
                fila("mdi:timer-outline", min >= 60 ? "\(Int(min) / 60) h \(Int(min) % 60) min" : "\(Int(min)) min", "Tiempo de la sesión", .hogar("teal"))
            }
            if let conectado {
                fila(conectado ? "mdi:lan-connect" : "mdi:lan-disconnect", conectado ? "Conectado" : "Sin conexión",
                     latido.map { "Cargador local (OCPP) · último contacto \(Fmt.hace($0))" } ?? "Cargador local (OCPP)",
                     conectado ? .hogar("green") : .hogar("red"))
            }
            if !cargando, let fin {
                fila("mdi:flag-checkered", Self.motivos[fin] ?? fin, "Cómo terminó la última carga", .secondary)
            }
        }
        .task { await casa.suscribirExtra([wb.limite, wb.empalme_a, wb.auto_a, wb.tiempo, wb.conexion, wb.latido, wb.fin,
                                            wb.hora_prog, wb.especial].compactMap { $0 }) }
    }

    private func fila(_ icono: String, _ valor: String, _ etiqueta: String, _ color: Color) -> some View {
        Tarjeta(padding: 12) {
            HStack(spacing: 12) {
                Icono(nombre: icono, tam: 18).foregroundStyle(color).frame(width: 34, height: 34)
                    .background(color.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(valor).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(etiqueta).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Cargar el auto desde la app (2026-11-15, pedido del dueño: «quiero cargar el auto que está enchufado y no puedo desde la
/// app»). Con el auto enchufado y sin cargar: «Cargar ahora» (confirma con la tarifa del momento; el horario del Wallbox
/// sigue para las próximas cargas). Cargando: «Pausar» y «Volver al horario». Scripts de hogar_paquete.wallbox_control().
/// Va en la tarjeta del auto del Inicio y en el panel del Wallbox (`siempre`: también dice cuando no hay auto).
struct ControlCarga: View {
    @Environment(Casa.self) private var casa
    let wb: Manifiesto.Ahora.Wallbox
    var siempre = false
    @State private var confirmar = false
    @State private var pedido: (accion: String, t: Date)?
    @State private var programando = false
    @State private var inicio = Date()

    /// 1.19.0 (2026-11-28, Wallbox local por OCPP): el horario lo lleva HA. Hora de todos los días («22:00») y la carga
    /// especial pendiente, si hay (una sola vez; manda sobre la diaria).
    private var horaDiaria: String? { wb.hora_prog.flatMap { casa.e($0)?.estado }.map { String($0.prefix(5)) } }
    private var especial: Date? {
        guard let ts = wb.especial.flatMap({ casa.e($0)?.attrs["timestamp"] as? NSNumber })?.doubleValue, ts > Date().timeIntervalSince1970 else { return nil }
        return Date(timeIntervalSince1970: ts)
    }
    private var textoPrograma: String? {
        if let e = especial { return "Programado " + Llegada.hora(e) }
        return horaDiaria.map { "Parte a las \($0)" }
    }

    static let sinAuto: Set<String> = ["Ready", "Disconnected", "Error", "Updating", "unknown", "unavailable"]

    var body: some View {
        if let cargar = wb.cargar {
            let estado = wb.estado.flatMap { casa.e($0)?.estado } ?? ""
            let enchufado = wb.enchufado.flatMap { casa.e($0)?.estado }.map { $0 == "on" } ?? !Self.sinAuto.contains(estado)
            let cargando = estado == "Charging" || (casa.e(wb.p)?.numero ?? 0) > 200
            // lo pedido se muestra «en curso» hasta que el Wallbox lo informe (su nube tarda 1–2 min) o pasen 3 min
            let enCurso = pedido.flatMap { p -> String? in
                guard Date().timeIntervalSince(p.t) < 180 else { return nil }
                if p.accion == "cargar" && cargando { return nil }
                if p.accion == "pausar" && !cargando { return nil }
                if p.accion == "programar" && especial != nil { return nil }
                return p.accion
            }
            if enchufado || siempre {
                // 1.20.1 (2026-11-29, «se ve con zoom y el texto está cortado»): con 3 botones la fila pasaba del ancho de la
                // pantalla y empujaba todo el Inicio. Estado arriba a todo el ancho; botones abajo, repartidos y que se achican
                VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: enchufado ? "powerplug.fill" : "powerplug")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(enchufado ? Color.hogar("green") : .secondary)
                        .frame(width: 30, height: 30)
                        .background((enchufado ? Color.hogar("green") : Color.secondary).opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(enchufado ? "Enchufado" : "Sin auto enchufado").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        Text(enCurso == "cargar" ? "Iniciando la carga…" : enCurso == "pausar" ? "Pausando…" : enCurso == "horario" ? "Volviendo al horario…"
                             : enCurso == "programar" ? "Programando…"
                             : (enchufado && !cargando ? textoPrograma : nil) ?? WallboxPanel.estados[estado] ?? estado)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                }
                if enchufado {
                    HStack(spacing: 8) {
                        if cargando {
                            if let pausar = wb.pausar {
                                boton("Pausar", "pause.fill", .hogar("amber"), ocupado: enCurso != nil) { pedir("pausar", pausar) }
                            }
                        } else {
                            boton("Cargar ahora", "bolt.fill", .hogar("green"), ocupado: enCurso != nil) { confirmar = true }
                            if wb.programar != nil {
                                boton(especial != nil ? "Cambiar" : "Programar", "calendar.badge.clock", .hogar("blue"), ocupado: enCurso != nil) {
                                    inicio = especial ?? Self.sugerida(horaDiaria); programando = true
                                }
                            }
                        }
                        if let horario = wb.horario, wb.al_enchufar != true, cargando || estado == "Paused by user" {
                            boton("Horario", "clock.arrow.circlepath", .hogar("blue"), ocupado: enCurso != nil) { pedir("horario", horario) }
                        }
                    }
                }
                }
                .padding(10)
                .background(Color.hogar("green").opacity(enchufado && !cargando ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .confirmationDialog("¿Cargar el auto ahora?", isPresented: $confirmar, titleVisibility: .visible) {
                    Button("Cargar ahora") { pedir("cargar", cargar) }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text(textoTarifa + (horaDiaria.map { "No espera las \($0); el horario sigue para las próximas cargas." }
                                        ?? "No espera el horario del Wallbox; la programación sigue para las próximas cargas."))
                }
                .sheet(isPresented: $programando) { hojaPrograma.presentationDetents([.medium]).hojaOpaca() }
                .task { await casa.suscribirExtra([wb.hora_prog, wb.especial].compactMap { $0 }) }
            }
        }
    }

    /// Carga especial: elegir fecha y hora (una vez). «Quitar» vuelve al horario de todos los días.
    private var hojaPrograma: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Empezar a cargar", selection: $inicio, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                } footer: {
                    Text("Una sola vez. Después vuelve al horario de todos los días" + (horaDiaria.map { " (\($0))" } ?? "") + ".")
                }
                if especial != nil, let horario = wb.horario {
                    Section {
                        Button("Quitar la carga especial", role: .destructive) { programando = false; pedir("horario", horario) }
                    }
                }
            }
            .navigationTitle("Programar carga").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { programando = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Programar") {
                        programando = false
                        guard let s = wb.programar else { return }
                        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:00"
                        pedido = ("programar", Date())
                        casa.servicio("script", "turn_on", entidad: s, datos: ["variables": ["inicio": f.string(from: inicio)]])
                    }
                }
            }
        }
    }

    /// la próxima vez que toca la hora de todos los días (o en 1 h)
    static func sugerida(_ hora: String?) -> Date {
        let p = (hora ?? "").split(separator: ":").compactMap { Int($0) }
        guard p.count >= 2, let hoy = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: Date()) else {
            return Date().addingTimeInterval(3600)
        }
        return hoy > Date() ? hoy : hoy.addingTimeInterval(86400)
    }

    /// «Tarifa ahora: Punta · $210/kWh. » (el tramo «Valle» se muestra «Día», como en la boleta)
    private var textoTarifa: String {
        guard let t = wb.tarifa.flatMap({ casa.e($0) }), !["unknown", "unavailable"].contains(t.estado) else { return "" }
        let tramo = t.estado == "Valle" ? "Día" : t.estado
        let precio = t.num("precio").map { " · $\(Fmt.num($0))/kWh" } ?? ""
        return "Tarifa ahora: \(tramo)\(precio). "
    }

    private func pedir(_ accion: String, _ script: String) {
        pedido = (accion, Date())
        casa.servicio("script", "turn_on", entidad: script)
    }

    private func boton(_ titulo: String, _ simbolo: String, _ color: Color, ocupado: Bool, _ accion: @escaping () -> Void) -> some View {
        // 1.0.2: el botón de acción de toda la app (bordeado y teñido, como «Apagar todas»), no una píldora rellena
        Button(action: accion) {
            Label(titulo, systemImage: simbolo).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
        }
        .botonVidrio().tint(color).controlSize(.small)
        .disabled(ocupado)
    }
}
