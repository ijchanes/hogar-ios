import SwiftUI
import Charts

/// Detalle universal de cualquier entidad (la misma regla del web: «todo número termina en su gráfico»): valor, controles
/// según el dominio, historial 1 h · 24 h · 7 d · 30 d (estadísticas; si no hay, el historial crudo) y, para lo que no es
/// número, el registro de cambios.
struct DetalleEntidad: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String
    @State private var rango = 1
    @State private var puntos: [Casa.Punto]?
    @State private var eventos: [Casa.Evento]?
    /// alarma: pestaña 1 = Seguridad (agua, detectores, cámaras, aperturas)
    @State private var pestana = ProcessInfo.processInfo.environment["HOGAR_DET"] == "seguridad" ? 1 : 0   // DEBUG: capturas
    private let rangos: [(String, Double, String)] = [("1 h", 1, "5minute"), ("24 h", 24, "5minute"), ("7 d", 168, "hour"), ("30 d", 720, "day")]

    var body: some View {
        let e = casa.e(entidad)
        let numerico = e?.numero != nil
        let energia = (e?.texto("state_class") == "total_increasing") || (e?.texto("device_class") == "energy" && e?.texto("state_class") == "total")
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let s = casa.saludDe(entidad) { SaludTarjeta(salud: s) }
                    if entidad == "sensor.system_ha_global_health_score", let e {
                        SaludHAContenido(entidad: e)
                        Divider().padding(.vertical, 8)
                        Text("Historial y tendencia").font(.headline)
                        principal(e, numerico: numerico, energia: energia)
                    } else if entidad.hasPrefix("alarm_control_panel.") && casa.manifiesto?.seguridad != nil {
                        Picker("", selection: $pestana) { Text("Alarma").tag(0); Text("Seguridad").tag(1) }.pickerStyle(.segmented)
                        if pestana == 1 { ContenidoSeguridad(conAlarma: false) } else { principal(e, numerico: numerico, energia: energia) }
                    } else {
                        principal(e, numerico: numerico, energia: energia)
                    }
                }
                .padding()
            }
            .navigationTitle(e?.nombre ?? entidad)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // ★ como en las hojas del web: pone o quita la etiqueta «Favorito»
                    let fav = casa.esFavorito(entidad)
                    Button { Task { await casa.alternarFavorito(entidad) } } label: {
                        Image(systemName: fav ? "star.fill" : "star").foregroundStyle(fav ? Color.hogar("amber") : .secondary)
                    }
                    .accessibilityLabel(fav ? "Quitar de Favoritos" : "Agregar a Favoritos")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } }
            }
            .task { await casa.cargarRegistro() }
            .task(id: rango) {
                if numerico {
                    puntos = nil
                    let r = rangos[rango]
                    let desde = Date().addingTimeInterval(-r.1 * 3600)
                    let est = await casa.estadisticas([entidad], desde: desde, periodo: energia ? (rango >= 2 ? "day" : "hour") : r.2,
                                                      tipo: energia ? "change" : "mean")
                    var p = est[entidad] ?? []
                    if p.isEmpty { p = await casa.historial(entidad, horas: r.1).puntos }
                    puntos = p
                } else if eventos == nil {
                    eventos = await casa.registro([entidad], horas: 168, limpio: false)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func principal(_ e: Entidad?, numerico: Bool, energia: Bool) -> some View {
        if e?.dominio != "media_player" {   // el reproductor ya muestra nombre, estado y lo que suena
            HStack(spacing: 14) {
                Icono(nombre: FichaEntidad.icono(e), tam: 26)
                    .foregroundStyle(e?.encendido == true ? Color.hogar("amber") : .secondary)
                    .frame(width: 50, height: 50).background(.quaternary, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.texto(e)).font(.title2.bold())
                    if let w = casa.consumo(entidad) { Text("Consumiendo \(w)").font(.subheadline).foregroundStyle(.secondary) }
                    if let e { Text("Cambió \(Fmt.hace(e.cambio))").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        ControlesEntidad(entidad: entidad)
        // 2026-11-14 (pedido del dueño: «no estupideces de información»): el gráfico para medidas; el registro de cambios solo donde es
        // la información (aperturas, alarma, agua, eventos, personas). Los equipos con controles muestran sus controles y nada más
        let dom = String(e?.dominio ?? "")
        let conRegistro = ["binary_sensor", "alarm_control_panel", "valve", "event", "person", "device_tracker", "lock", "cover"].contains(dom)
        if numerico && !["input_number", "number"].contains(dom) {
            Picker("", selection: $rango) { ForEach(rangos.indices, id: \.self) { Text(rangos[$0].0).tag($0) } }
                .pickerStyle(.segmented)
            Tarjeta(padding: 12) {
                if let puntos, !puntos.isEmpty {
                    let vs = puntos.map(\.v)
                    Chart(puntos) { p in
                        if energia {
                            BarMark(x: .value("t", p.t, unit: rango >= 2 ? .day : .hour), y: .value("v", p.v)).foregroundStyle(Color.hogar("blue"))
                        } else {
                            AreaMark(x: .value("t", p.t), yStart: .value("v", Self.piso(vs)), yEnd: .value("v", p.v))
                                .foregroundStyle(Color.hogar("blue").opacity(0.15).gradient).interpolationMethod(.monotone)
                            LineMark(x: .value("t", p.t), y: .value("v", p.v)).foregroundStyle(Color.hogar("blue")).interpolationMethod(.monotone)
                        }
                    }
                    .chartYScale(domain: Self.rango(vs, barras: energia))
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { v in
                            AxisGridLine()
                            AxisValueLabel {
                                if let d = v.as(Date.self) {
                                    Text(GrafNodo.etiqueta(d, periodo: rangos[rango].2, desde: Date().addingTimeInterval(-rangos[rango].1 * 3600)))
                                }
                            }
                        }
                    }
                    .frame(height: 220)
                    HStack {
                        Text("mín \(Fmt.num(vs.min(), 1)) · máx \(Fmt.num(vs.max(), 1))\(energia ? " · total \(Fmt.num(vs.reduce(0, +), 1))" : " · prom. \(Fmt.num(vs.reduce(0, +) / Double(vs.count), 1))") \(e?.unidad ?? "")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if puntos != nil {
                    Text("Sin historial en este rango.").font(.footnote).foregroundStyle(.secondary).frame(height: 80)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                }
            }
        } else if conRegistro {
            Tarjeta(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Últimos 7 días").font(.subheadline.weight(.semibold))
                    if let eventos {
                        if eventos.isEmpty { Text("Sin cambios.").font(.footnote).foregroundStyle(.secondary) }
                        ForEach(eventos.prefix(50)) { x in
                            HStack {
                                Text(Self.texto(Entidad.con(estado: x.estado, como: e))).font(.subheadline)
                                Spacer()
                                Text(x.cuando, format: .dateTime.weekday(.abbreviated).day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } else { ProgressView().frame(maxWidth: .infinity) }
                }
            }
        }
    }

    /// El estado en palabras (2026-11-14: nunca «off», «idle» ni «not_home» crudos de HA).
    static func texto(_ e: Entidad?) -> String {
        guard let e else { return "Sin datos" }
        if let t = TileNodo.estado(e) { return t }
        let fem = e.dominio == "light"
        let m: [String: String] = ["off": fem ? "Apagada" : "Apagado", "on": fem ? "Encendida" : "Encendido", "idle": "En espera",
                                   "standby": "En espera", "paused": "En pausa", "playing": "Sonando", "unavailable": "Sin señal",
                                   "unknown": "Sin datos", "docked": "En la base", "home": "En casa", "not_home": "Fuera de casa",
                                   "open": "Abierta", "closed": "Cerrada", "locked": "Con llave", "unlocked": "Sin llave"]
        return m[e.estado] ?? e.estado
    }

    /// Dominio del eje Y siempre válido (lo < hi), también con valores negativos, en cero o no finitos.
    static func rango(_ vs: [Double], barras: Bool) -> ClosedRange<Double> {
        let fin = vs.filter(\.isFinite)
        let mn = fin.min() ?? 0, mx = fin.max() ?? 1
        var lo = barras ? min(0, mn) : piso(fin)
        var hi = barras ? max(0, mx) + abs(mx) * 0.1 : mx + margen(fin)
        if !lo.isFinite { lo = 0 }
        if !(hi > lo) { hi = lo + 1 }
        return lo...hi
    }

    static func piso(_ vs: [Double]) -> Double {
        guard let mn = vs.min(), let mx = vs.max() else { return 0 }
        return mn >= 0 && mn > (mx - mn) ? mn - (mx - mn) * 0.2 - 0.5 : min(0, mn)
    }
    static func margen(_ vs: [Double]) -> Double { max(0.5, ((vs.max() ?? 0) - (vs.min() ?? 0)) * 0.1) }
}

extension Entidad {
    /// Copia con otro estado (para traducir estados viejos del registro con la misma lógica).
    static func con(estado: String, como e: Entidad?) -> Entidad? {
        guard var x = e else { return nil }
        x.estado = estado
        return x
    }
}

/// Controles según el dominio (los mismos del Hogar web: luz con brillo, termostato, A/C, ventilador, número, select…).
struct ControlesEntidad: View {
    @Environment(Casa.self) private var casa
    let entidad: String

    var body: some View {
        let e = casa.e(entidad)
        switch String(e?.dominio ?? "") {
        case "light": Tarjeta(padding: 8) { FilaLuz(nombre: e?.nombre ?? "", entidad: entidad) }
        case "switch", "input_boolean", "fan", "humidifier":
            FilaInterruptor(nombre: e?.estado == "on" ? "Encendido" : "Apagado", entidad: entidad, icono: e?.texto("icon") ?? "mdi:power")
            if e?.dominio == "fan", let modos = e?.attrs["preset_modes"] as? [String], !modos.isEmpty {
                Tarjeta(padding: 12) {
                    HStack {
                        Text("Modo").foregroundStyle(.secondary)
                        Spacer()
                        Picker("Modo", selection: Binding(get: { e?.texto("preset_mode") ?? "" }, set: { casa.servicio("fan", "set_preset_mode", entidad: entidad, datos: ["preset_mode": $0]) })) {
                            ForEach(modos, id: \.self) { Text(Rasgo.traducir($0)).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                }
            }
        case "climate":
            if e?.attrs["hvac_modes"] as? [String] != nil, ((e?.attrs["hvac_modes"] as? [String]) ?? []).contains("cool") {
                AireAcondicionado(entidad: entidad)
            } else {
                Termostato(nombre: "", entidad: entidad)
            }
        case "media_player": ReproductorView(pieza: "", nombre: e?.nombre ?? "", entidad: entidad)
        case "input_number", "number":
            if let v = e?.numero {
                Tarjeta(padding: 12) {
                    HStack { Text("Valor"); Spacer()
                        Paso(valor: v, paso: e?.num("step") ?? 1, unidad: e?.unidad.isEmpty == false ? " \(e!.unidad)" : "",
                             minimo: e?.num("min"), maximo: e?.num("max")) { nv in
                            casa.servicio(String(e!.dominio), "set_value", entidad: entidad, datos: ["value": nv])
                        }
                    }
                }
            }
        case "select", "input_select":
            Tarjeta(padding: 12) {
                Picker("Opción", selection: Binding(get: { e?.estado ?? "" }, set: { casa.servicio(String(e!.dominio), "select_option", entidad: entidad, datos: ["option": $0]) })) {
                    ForEach((e?.attrs["options"] as? [String]) ?? [], id: \.self) { Text($0).tag($0) }
                }
            }
        case "script", "scene", "button", "input_button":
            Button {
                casa.servicio(String(e?.dominio ?? "script"), ["button", "input_button"].contains(String(e?.dominio ?? "")) ? "press" : "turn_on", entidad: entidad)
            } label: { Label("Ejecutar", systemImage: "play.fill").frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
        case "valve":
            PanelAgua(entidad: entidad)
        case "alarm_control_panel":
            PanelAlarma(entidad: entidad)
        case "person":
            if let pic = e?.texto("entity_picture") {
                ImagenHA(ruta: pic).frame(width: 90, height: 90).clipShape(Circle()).frame(maxWidth: .infinity)
            }
        default:
            EmptyView()
        }
    }
}

/// Detalle con pestañas definido por el web (hogar_detalle): gráficos de 1 h · 24 h · 7 d · 30 d, registros, donas…
struct DetalleNodos: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let hoja: HojaDet
    @State private var i = 0
    @State private var sub = Navegador()   // lo que se toca adentro (dona de luces → su gráfico): una hoja encima de esta

    var body: some View {
        let e = casa.e(hoja.entidad)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let e {
                        HStack {
                            Text(DetalleEntidad.texto(e)).font(.title2.bold())
                            Spacer()
                            Text(Fmt.hace(e.cambio)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if hoja.tabs.count > 1 {
                        Picker("", selection: $i) { ForEach(hoja.tabs.indices, id: \.self) { Text(hoja.tabs[$0].s("n") ?? "").tag($0) } }
                            .pickerStyle(.segmented)
                    }
                    if hoja.tabs.indices.contains(i) { BloqueNodos(nodos: hoja.tabs[i].ns("c")).id(i) }
                    if let id = hoja.entidad, e != nil { ControlesEntidad(entidad: id) }
                }
                .padding()
            }
            .navigationTitle(hoja.titulo ?? e?.nombre ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
        .environment(sub)
        .sheet(item: Binding(get: { sub.entidad.map(IdTexto.init) }, set: { sub.entidad = $0?.id })) { x in
            DetalleEntidad(entidad: x.id).environment(sub)
        }
        .sheet(item: $sub.det) { d in DetalleNodos(hoja: d) }
        .presentationDetents([.medium, .large])
        .onAppear {   // como el web: abre en «24 h» si existe
            if let k = hoja.tabs.firstIndex(where: { ($0.s("n") ?? "").hasSuffix("24 h") }), k > 0 { i = k }
        }
    }
}
