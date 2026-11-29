import SwiftUI
import Charts

struct HabitacionesView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @State private var ordenar = false
    @State private var abrioInicial = false
    @State private var series: [String: [Casa.Punto]] = [:]
    // 3 por fila y fichas compactas (2026-10-23, pedido del dueño: en 2 columnas sobraba espacio vacío)
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        Group {
            // grupos sobre el fondo agrupado y gráficos (2026-10-31, pedido del dueño: «muy plana»)
            ScrollView {
                Columnas(espacio: 16) {   // en la pared, las secciones en columnas y la pieza en el panel lateral (0.77)
                    EstadoConexion().anchoCompleto()
                    // secciones en el orden de la persona (2026-11-14, pedido del dueño: «Toda la casa» abajo)
                    ForEach(Self.secciones(Diseno.shared.de("habitaciones")), id: \.self) { s in
                        switch s {
                        case "temperaturas": TemperaturasPiezas(series: series)
                        case "casa": TodaLaCasa()
                        default:
                            let fichas = ForEach(casa.piezasOrdenadas) { p in
                                NavigationLink(value: Ruta.pieza(p.id)) { FichaPieza(pieza: p, serie: p.temp.flatMap { series[$0] } ?? []) }
                                    .buttonStyle(.tocable)
                            }
                            // 0.79: piezas en fila como los tiles (TileFila); HOGAR_TILE=cuadrada vuelve a 3 cuadradas
                            Group {
                                if TileFila.activa { GrillaFichasLayout(espacio: FilaMedidas.espacio) { fichas }.environment(\.tileFila, true) }
                                else { LazyVGrid(columns: cols, spacing: 8) { fichas } }
                            }
                            .grupo()
                            .anchoCompleto()   // 1.0.5: en la pared las piezas usan todo el ancho (antes encajonadas en una columna)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .refreshable { await casa.recargar(); await cargarSeries() }
            .task(id: casa.fase == .conectada) { if casa.fase == .conectada { await cargarSeries() } }
            .navigationTitle("Habitaciones")
            .toolbar {
                Button { ordenar = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Ordenar piezas")
            }
            .sheet(isPresented: $ordenar) { OrdenPiezas() }
        }
        .task {   // DEBUG (simulador): HOGAR_RESUMEN=ordenar abre la hoja; =orden:a,b,c fija el orden de las secciones
            let r = ProcessInfo.processInfo.environment["HOGAR_RESUMEN"] ?? ""
            if r == "ordenar" { try? await Task.sleep(nanoseconds: 1_500_000_000); ordenar = true }
            if r.hasPrefix("orden:") { try? await Task.sleep(nanoseconds: 4_000_000_000); var pv = Diseno.shared.de("habitaciones"); pv.orden = r.dropFirst(6).split(separator: ",").map(String.init); Diseno.shared.guardar("habitaciones", pv) }
        }
        .task {   // DEBUG: HOGAR_PIEZA=<id> abre esa pieza (capturas del simulador)
            if let id = ProcessInfo.processInfo.environment["HOGAR_PIEZA"], !id.isEmpty, !abrioInicial,
               casa.manifiesto?.piezas.contains(where: { $0.id == id }) == true { abrioInicial = true; nav.ruta.append(.pieza(id)) }
        }
    }
}

extension HabitacionesView {
    /// Secciones del selector: temperaturas, «Toda la casa» y las piezas; las que no están en el orden guardado van al final.
    static let seccionesBase = ["temperaturas", "casa", "piezas"]
    static let nombresSeccion = ["temperaturas": "Temperaturas", "casa": "Toda la casa", "piezas": "Piezas"]
    static func secciones(_ p: PrefsVista) -> [String] {
        let o = p.orden.filter { seccionesBase.contains($0) }
        return o + seccionesBase.filter { !o.contains($0) }
    }
}

/// «Toda la casa» (2026-11-14, pedido del dueño: lo multi-pieza no se repite dentro de cada pieza): ajustes que valen para
/// todas las piezas donde aplica — calefacción de la casa (Netatmo: modo + programa semanal) y el programa del A/C. Cada
/// ficha muestra su estado y abre el pop-up del modelo (`#popup_calefaccion_casa`, `#popup_clima`).
struct TodaLaCasa: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @State private var voyEstado: String?

    var body: some View {
        let cc = casa.manifiesto?.clima?.casa
        let ac = casa.manifiesto?.clima?.ajustes_ac
        if cc != nil || ac != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text("Toda la casa").font(.headline).padding(.horizontal, 4)
                HStack(spacing: 8) {
                    if let cc {
                        let pr = casa.e(cc.modo)?.texto("preset_mode") ?? ""
                        let fuera = ["away", "frost_guard"].contains(pr)
                        ficha("Calefacción", pr.isEmpty ? "–" : Rasgo.traducir(pr), fuera ? "mdi:home-export-outline" : "mdi:radiator",
                              fuera ? Climatizacion.calor : .secondary, resaltar: fuera, destino: "#popup_calefaccion_casa")
                    }
                    if let ac {
                        let on = casa.e(ac.auto)?.estado == "on"
                        ficha("A/C", on ? "Automático" : "Manual", "mdi:air-conditioner", on ? Color.hogar("light-blue") : .secondary,
                              resaltar: false, destino: "#popup_clima")
                    }
                }
                // 1.20.0: con la casa vacía, «Voy a casa» prende el A/C según lo que falte para llegar (lo mismo que Siri)
                if ac != nil, casa.e("sensor.personas_en_casa")?.estado == "0" {
                    Button {
                        voyEstado = "Avisando…"
                        Task { voyEstado = await Geocerca.compartida.voyACasa() }
                    } label: {
                        Label(voyEstado ?? "Voy a casa", systemImage: "car.side.arrowtriangle.up.fill")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                    }
                    .botonVidrio().tint(.hogar("light-blue")).disabled(voyEstado == "Avisando…")
                }
            }
            .grupo()
            .task { await casa.suscribirExtra([cc?.modo, ac?.auto, "sensor.personas_en_casa"].compactMap { $0 }) }
        }
    }

    private func ficha(_ t: String, _ v: String, _ i: String, _ c: Color, resaltar: Bool, destino: String) -> some View {
        Button { navegar(destino, casa: casa, nav: nav) } label: {
            Tarjeta(padding: 12, encendido: resaltar ? true : nil, tinte: c) {
                HStack(spacing: 10) {
                    Icono(nombre: i, tam: 18).foregroundStyle(c).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        Text(v).font(.caption).foregroundStyle(resaltar ? c : .secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.tocable)
    }
}

/// Temperatura y humedad de 24 h de cada pieza (promedio por hora), en una sola consulta de estadísticas. Se descartan
/// los valores imposibles (−30–60 °C, 0–100 %): un error del sensor (el Qingping marca 6144,9 °C al reconectarse; en el
/// promedio por hora quedó ~470°, 31-oct) estiraba la escala y dejaba todas las barras vacías salvo una.
extension HabitacionesView {
    func cargarSeries() async {
        let temps = Set(casa.piezasOrdenadas.compactMap(\.temp)), hums = Set(casa.piezasOrdenadas.compactMap(\.hum))
        guard !temps.isEmpty || !hums.isEmpty else { return }
        let crudo = await casa.estadisticas(Array(temps.union(hums)), desde: Date().addingTimeInterval(-24 * 3600),
                                            periodo: "hour", tipo: "mean")
        series = crudo.mapValues { $0 }.reduce(into: [:]) { r, kv in
            let rango: ClosedRange<Double> = temps.contains(kv.key) ? -30...60 : 0...100
            r[kv.key] = kv.value.filter { rango.contains($0.v) }
        }
    }
}

/// Resumen de arriba, en pestañas Temperatura | Humedad (humedad: 2026-10-31, pedido del dueño): cada pieza como rango
/// mín.–máx. de 24 h con el valor de ahora (color según el valor), más el promedio y los extremos.
struct TemperaturasPiezas: View {
    @Environment(Casa.self) private var casa
    let series: [String: [Casa.Punto]]
    @AppStorage("habitaciones.humedad") private var humedad = false

    private struct Fila: Identifiable { let id: String; let nombre: String; let ahora: Double; let mn: Double; let mx: Double }

    private func fmt(_ v: Double) -> String { humedad ? "\(Fmt.num(v)) %" : Fmt.grados(v) }
    private func color(_ v: Double) -> Color {
        humedad ? (v > 65 ? .hogar("blue") : v < 35 ? .hogar("orange") : .hogar("green")) : ClimaExteriorView.colorTemp(v)
    }

    var body: some View {
        let rango: ClosedRange<Double> = humedad ? 0...100 : -30...60
        let filas: [Fila] = casa.piezasOrdenadas.filter(\.habitacional).compactMap { p in
            guard let t = humedad ? p.hum : p.temp, let v = casa.e(t)?.numero, rango.contains(v) else { return nil }
            let vs = (series[t] ?? []).map(\.v).filter { rango.contains($0) } + [v]
            return Fila(id: p.id, nombre: p.nombreCorto, ahora: v, mn: vs.min() ?? v, mx: vs.max() ?? v)
        }
        if filas.count >= 2 {
            let lo = floor((filas.map(\.mn).min() ?? 0) - 0.5), hi = max(ceil((filas.map(\.mx).max() ?? 1) + 0.5), lo + 1)
            let prom = filas.map(\.ahora).reduce(0, +) / Double(filas.count)
            let calida = filas.max { $0.ahora < $1.ahora }!, fria = filas.min { $0.ahora < $1.ahora }!
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Icono(nombre: humedad ? "mdi:water-percent" : "mdi:home-thermometer-outline", tam: 17).foregroundStyle(.secondary)
                    SelectorVidrio(opciones: [(false, "Temperatura"), (true, "Humedad")], seleccion: $humedad).fixedSize()
                    Spacer()
                    Text("24 h").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
                HStack(spacing: 8) {
                    dato("Promedio", fmt(prom), humedad ? "mdi:water-percent" : "mdi:thermometer", color(prom))
                    dato(humedad ? "Más húmeda" : "Más cálida", "\(calida.nombre) \(fmt(calida.ahora))",
                         humedad ? "mdi:water-plus" : "mdi:thermometer-chevron-up", .hogar(humedad ? "blue" : "orange"))
                    dato(humedad ? "Más seca" : "Más fría", "\(fria.nombre) \(fmt(fria.ahora))",
                         humedad ? "mdi:water-minus" : "mdi:thermometer-chevron-down", .hogar(humedad ? "orange" : "blue"))
                }
                // una fila por pieza: rango mín.–máx. de 24 h dentro del rango de la casa y un punto en el valor de ahora
                VStack(spacing: 10) {
                    ForEach(filas) { f in
                        HStack(spacing: 8) {
                            Text(f.nombre).font(.caption.weight(.medium)).lineLimit(1).frame(width: 64, alignment: .leading)
                            Text(fmt(f.ahora)).font(.caption.weight(.semibold)).monospacedDigit().frame(width: 42, alignment: .trailing)
                            GeometryReader { g in
                                let w = g.size.width, total = hi - lo
                                let x = { (v: Double) in w * (v - lo) / total }
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.06)).frame(height: 8)
                                    Capsule().fill(LinearGradient(colors: [color(f.mn).opacity(0.5), color(f.mx).opacity(0.5)],
                                                                  startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(8, x(f.mx) - x(f.mn)), height: 8).offset(x: x(f.mn))
                                    Circle().fill(color(f.ahora))
                                        .overlay(Circle().stroke(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2))
                                        .frame(width: 13, height: 13).offset(x: x(f.ahora) - 6.5)
                                }
                                .frame(maxHeight: .infinity)
                            }
                            .frame(height: 14)
                        }
                    }
                    HStack {
                        let u = humedad ? " %" : "°"
                        Text("\(Fmt.num(lo))\(u)"); Spacer(); Text("\(Fmt.num((lo + hi) / 2, 1))\(u)"); Spacer(); Text("\(Fmt.num(hi))\(u)")
                    }
                    .font(.caption2).foregroundStyle(.tertiary).padding(.leading, 114)
                }
            }
            .grupo()
        }
    }

    private func dato(_ t: String, _ v: String, _ i: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Icono(nombre: i, tam: 12).foregroundStyle(c)
                Text(t).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(v).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Ficha de pieza compacta (3 por fila): ícono, nombre, temperatura · humedad · luces prendidas, ventana abierta y CO₂;
/// en Piezas, además, la curva de temperatura de 24 h al pie.
struct FichaPieza: View {
    @Environment(Casa.self) private var casa
    @Environment(\.agrupada) private var agrupada
    @Environment(\.tileFila) private var enFila
    let pieza: Manifiesto.Pieza
    var serie: [Casa.Punto]? = nil

    struct ClimaActivo {
        let icono: String
        let color: Color
    }

    /// Todo lo de clima que está funcionando en la pieza (y sus hijas), en este orden: frío, calor, deshumidificación y
    /// ventilación; cada tipo una sola vez. 2026-11-11: antes devolvía un solo ícono (el primero que encontraba) y no tenía
    /// el caso del frío, así que un A/C en `cool` no se veía en la ficha (pedido del dueño: ver todos los equipos activos).
    static func climasActivos(_ pieza: Manifiesto.Pieza, en casa: Casa) -> [ClimaActivo] {
        let todas = [pieza] + (casa.manifiesto?.hijas(de: pieza) ?? [])
        var out: [ClimaActivo] = []
        func suma(_ icono: String, _ color: Color) { if !out.contains(where: { $0.icono == icono }) { out.append(ClimaActivo(icono: icono, color: color)) } }
        // 1. Frío (A/C)
        for p in todas {
            if let ac = casa.e(p.ac) {
                let act = ac.texto("hvac_action") ?? ""
                if act == "cooling" || ac.estado == "cool" { suma("mdi:snowflake", Climatizacion.frio) }
            }
        }
        // 2. Calefacción
        for p in todas {
            for t in p.termostatos {
                if casa.calentando(t.e) { suma("mdi:fire", Climatizacion.calor) }
            }
            if let ac = casa.e(p.ac) {
                let act = ac.texto("hvac_action") ?? ""
                if act == "heating" || act == "preheating" || ac.estado == "heat" { suma("mdi:fire", Climatizacion.calor) }
            }
        }
        // 3. Deshumidificación
        for p in todas {
            for eq in (p.interruptores + p.equipos) {
                if eq.n.localizedCaseInsensitiveContains("deshumid") || eq.e.contains("deshum") {
                    // el equipo del manifiesto: solo cuenta cuando el compresor seca (activo ≠ secando, 2026-11-14)
                    if eq.e == casa.manifiesto?.ahora?.deshumidificador {
                        if EstadoDeshum.de(casa, eq.e, casa.manifiesto?.ahora?.deshum_secando) == .secando { suma("mdi:water-minus", Climatizacion.frio) }
                    } else if let e = casa.e(eq.e), e.estado == "on" { suma("mdi:water-minus", Climatizacion.frio) }
                }
            }
            if let ac = casa.e(p.ac) {
                let act = ac.texto("hvac_action") ?? ""
                if act == "drying" || ac.estado == "dry" { suma("mdi:water-minus", Climatizacion.frio) }
            }
            if let dh = casa.manifiesto?.ahora?.deshumidificador, EstadoDeshum.de(casa, dh, casa.manifiesto?.ahora?.deshum_secando) == .secando {
                if p.id == "hall" || p.nombre.localizedCaseInsensitiveContains("hall") { suma("mdi:water-minus", Climatizacion.frio) }
            }
        }
        // 4. Ventilación
        for p in todas {
            if let f = p.purificador, casa.e(f)?.estado == "on" { suma("mdi:air-purifier", Climatizacion.ventilacion) }
            if let x = p.extractor, casa.e(x)?.estado == "on" { suma("mdi:fan", Climatizacion.ventilacion) }
            if let ac = casa.e(p.ac) {
                let act = ac.texto("hvac_action") ?? ""
                if act == "fan" || ac.estado == "fan_only" { suma("mdi:fan", Climatizacion.ventilacion) }
            }
        }
        return out
    }

    /// Una insignia de la ficha (ícono chico arriba a la derecha).
    struct Insignia: Identifiable {
        let id: String
        let icono: String
        let color: Color
        /// en palabras, para la línea de la ficha en fila (0.79.2): «Ventana abierta», «Enfriando», «Horno»
        var texto: String? = nil
        /// puerta o ventana: el texto va con su color (es una alerta)
        var alerta = false
    }

    /// Valor de un dato exterior: el estado numérico o un atributo (`weather`).
    private static func valor(_ d: Manifiesto.Pieza.ClimaExt.Dato?, _ casa: Casa) -> Double? {
        guard let d, let e = casa.e(d.e), e.disponible else { return nil }
        if let a = d.attr { return (e.attrs[a] as? NSNumber)?.doubleValue }
        return e.numero
    }

    /// ¿Llueve o hay viento fuerte? (de la pieza exterior del sitio; sirve para destacar ventanas abiertas).
    static func lluvia(_ casa: Casa) -> Bool {
        guard let x = casa.manifiesto?.piezas.compactMap(\.clima_ext).first, let d = x.lluvia, let e = casa.e(d.e), e.disponible else { return false }
        if let est = d.estados { return est.contains(e.estado) }
        return (valor(d, casa) ?? 0) >= (d.min ?? 0.8)
    }
    static func vientoFuerte(_ casa: Casa) -> Bool {
        guard let x = casa.manifiesto?.piezas.compactMap(\.clima_ext).first, let d = x.viento else { return false }
        return (valor(d, casa) ?? 0) >= (d.min ?? 35)
    }

    /// Estados de la pieza para la ficha, de más a menos importante: puerta abierta, ventana abierta (en rojo si llueve o
    /// hay viento fuerte), clima (frío, calor, deshumidificación, ventilación), equipos en marcha y lo exterior (UV, lluvia,
    /// viento). 2026-11-11, pedido del dueño: la ficha muestra hasta 3 y un «+n» con el resto.
    static func insignias(_ pieza: Manifiesto.Pieza, en casa: Casa) -> [Insignia] {
        let todas = [pieza] + (casa.manifiesto?.hijas(de: pieza) ?? [])
        var out: [Insignia] = []
        let naranja = Color.hogar("orange")
        // 1. puertas y ventanas abiertas (por separado: antes todo salía como «ventana»)
        let vanos = todas.flatMap(\.vanos).filter { casa.e($0.e)?.estado == "on" }
        if vanos.contains(where: { $0.tipo != "ventana" }) { out.append(Insignia(id: "puerta", icono: "mdi:door-open", color: naranja, texto: "Puerta", alerta: true)) }
        if vanos.contains(where: { $0.tipo == "ventana" }) {
            let mal = lluvia(casa) || vientoFuerte(casa)
            out.append(Insignia(id: "ventana", icono: "mdi:window-open-variant", color: mal ? Color.hogar("red") : naranja, texto: "Ventana", alerta: true))
        }
        // 2. clima
        let palabras = ["mdi:snowflake": "Enfriando", "mdi:fire": "Calefacción", "mdi:water-minus": "Deshumidificando",
                        "mdi:air-purifier": "Purificando", "mdi:fan": "Ventilando"]
        out += climasActivos(pieza, en: casa).map { Insignia(id: $0.icono, icono: $0.icono, color: $0.color, texto: palabras[$0.icono]) }
        // 3. equipos en marcha (lavadora, secadora, lavavajillas, horno, encimera, wallbox; el refri y el freezer siempre consumen)
        for p in todas {
            for eq in p.equipos {
                let nombre = (eq.n + eq.i).lowercased()
                if nombre.contains("refri") || nombre.contains("freezer") || nombre.contains("fridge") { continue }
                guard let e = casa.e(eq.e), e.disponible else { continue }
                let activo: Bool
                // siempre encendidos (Ajax, Roomba, UPS…): solo cuando trabajan de verdad (`activo` de su sensor de salud, como
                // el tile); en reposo no son novedad (0.79.2: escritos en la ficha, «Ajax» desarmada parecía un aviso)
                if eq.siempre == true, let sid = eq.salud { activo = (casa.e(sid)?.attrs["activo"] as? Bool) ?? false }
                else if e.dominio == "alarm_control_panel" { activo = e.estado == "triggered" }
                else if e.dominio == "vacuum" { activo = ["cleaning", "returning", "error"].contains(e.estado) }
                else if e.dominio == "sensor", let w = e.numero { activo = w > (eq.i == "mdi:ev-station" ? 200 : 10) }
                else if e.dominio == "input_boolean" { activo = e.estado == "on" }
                else { activo = !["Apagada", "Apagado", "Inactiva", "Lista", "off", "idle", "unknown"].contains(e.estado) }
                if activo, !out.contains(where: { $0.id == "eq-" + eq.i }) { out.append(Insignia(id: "eq-" + eq.i, icono: eq.i, color: Color.hogar("purple"), texto: eq.n)) }
            }
        }
        // 3b. The Frame en modo arte (consume menos que viendo contenido; ver hogar_paquete.tv_frames)
        if let a = pieza.tv_arte, casa.e(a)?.estado == "on" { out.append(Insignia(id: "arte", icono: "mdi:image-frame", color: Color.hogar("#FF6482"), texto: "Modo arte")) }
        // 4. exterior (solo la pieza que tiene `clima_ext`)
        if let x = pieza.clima_ext {
            if let uv = valor(x.uv, casa), uv >= 3 {
                let c: Color = uv >= 11 ? .hogar("purple") : uv >= 8 ? .hogar("red") : uv >= 6 ? naranja : .hogar("amber")
                out.append(Insignia(id: "uv", icono: "mdi:white-balance-sunny", color: c, texto: "UV \(Int(uv.rounded()))"))
            }
            if lluvia(casa) { out.append(Insignia(id: "lluvia", icono: "mdi:weather-rainy", color: Color.hogar("blue"), texto: "Lluvia")) }
            if vientoFuerte(casa) { out.append(Insignia(id: "viento", icono: "mdi:weather-windy", color: Color.hogar("teal"), texto: "Viento fuerte")) }
        }
        return out
    }

    private func fila(_ ins: [Insignia], resto: Int) -> some View {
        HStack(spacing: 3) {
            ForEach(ins) { i in
                Icono(nombre: i.icono, tam: 13)
                    .foregroundStyle(i.color)
                    .padding(2)
                    .background(i.color.opacity(0.16), in: Circle())
            }
            if resto > 0 { Text("+\(resto)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
        }
    }

    var body: some View {
        let todas = ([pieza] + (casa.manifiesto?.hijas(de: pieza) ?? []))
        let luces = todas.flatMap(\.luces)
        let on = luces.filter { casa.e($0.e)?.estado == "on" }.count
        let ambar = Color.hogar("amber")
        if enFila { filaPieza(luces: luces, on: on) } else { cuadrada(luces: luces, on: on) }
    }

    /// en fila: ícono (con el punto del aire) · nombre y la frase de lo importante · las demás insignias (hasta 2 y «+n»)
    private func filaPieza(luces: [Manifiesto.Par], on: Int) -> some View {
        let ambar = Color.hogar("amber")
        // los estados como símbolos a la derecha (QA 19-nov: el dueño prefiere el símbolo al texto «Puerta abierta»)
        let ins = Self.insignias(pieza, en: casa)
        let primera: Insignia? = nil
        return VStack(spacing: 4) { HStack(spacing: FilaMedidas.espacio) {
            CirculoFila(icono: pieza.icono, color: ambar, activo: on > 0)
                .overlay(alignment: .bottomTrailing) {
                    if let c = Self.colorAire(pieza, casa) {
                        Circle().fill(c).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5)).offset(x: 1, y: 1)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(pieza.nombreCorto).font(.subheadline.weight(.semibold)).lineLimit(1).layoutPriority(1)
                linea(primera, luces: luces, on: on).font(.caption)
            }
            .layoutPriority(1)   // el nombre manda: las insignias bajan a 1 y «+n» (nunca a solo «+n»: el símbolo es lo que se mira)
            Spacer(minLength: 0)
            if !ins.isEmpty {
                VStack(alignment: .trailing, spacing: 2) {
                    ViewThatFits(in: .horizontal) {
                        fila(Array(ins.prefix(2)), resto: max(0, ins.count - 2))
                        fila(Array(ins.prefix(1)), resto: max(0, ins.count - 1))
                    }
                }
            }
        }
        }   // sin curva en fila (QA 19-nov): las de 24 h ya están en el bloque Temperatura
        .frame(minHeight: FilaMedidas.contenido)
        .padding(.horizontal, FilaMedidas.margenH).padding(.vertical, FilaMedidas.margenV)
        // mismo alto que la vecina de fila
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(on > 0 ? AnyShapeStyle(ambar.opacity(0.10))
                    : agrupada ? AnyShapeStyle(Color(uiColor: .tertiarySystemGroupedBackground)) : AnyShapeStyle(.background.secondary),
                    in: RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous))
    }

    /// 0.79.2 (QA 19-nov, el dueño: la temperatura y la humedad ya están arriba y el punto del aire basta): la cifra solo fuera de
    /// rango · luces, o «Todo apagado». (`primera` = insignia escrita; hoy nil: los estados van como símbolos.)
    private func linea(_ primera: Insignia?, luces: [Manifiesto.Par], on: Int) -> some View {
        let ambar = Color.hogar("amber")
        let rango = Self.fueraDeRango(pieza, casa)
        return HStack(spacing: 4) {
            if let rango { Text(rango.texto).foregroundStyle(rango.color) }
            if let t = primera?.texto {
                if rango != nil { Text("·") }
                // alerta: con su ícono («▯ Ventana» en naranja; en rojo si llueve o hay viento)
                HStack(spacing: 2) {
                    if primera!.alerta { Icono(nombre: primera!.icono, tam: 11) }
                    Text(t)
                }
                .foregroundStyle(primera!.alerta ? primera!.color : .secondary)
            }
            if on > 0 {
                if rango != nil || primera != nil { Text("·") }
                HStack(spacing: 1) { Icono(nombre: "mdi:lightbulb", tam: 11); Text("\(on)/\(luces.count)") }.foregroundStyle(ambar)
            }
            if rango == nil && primera == nil && on == 0 { Text(luces.isEmpty ? "Sin novedad" : "Todo apagado") }
        }
        .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }

    /// La cifra solo cuando se sale de lo normal: temperatura > 26 ° o < 18 ° (piezas habitables) o el aire en rojo
    /// (CO₂ > 1500, PM2,5 > 35, humedad > 80 %), con su color.
    static func fueraDeRango(_ p: Manifiesto.Pieza, _ casa: Casa) -> (texto: String, color: Color)? {
        if p.habitacional, let t = casa.e(p.temp)?.numero, casa.e(p.temp)?.disponible == true {
            if t > 26 { return (Fmt.grados(t), Color.hogar("orange")) }
            if t < 18 { return (Fmt.grados(t), Color.hogar("blue")) }
        }
        let rojo = Color.hogar("red")
        if let v = casa.e(p.co2)?.numero, v > 1500 { return ("CO₂ \(Fmt.num(v, 0))", rojo) }
        if let v = casa.e(p.pm25)?.numero, v > 35 { return ("PM2,5 \(Fmt.num(v, 0))", rojo) }
        if !p.exterior, let v = casa.e(p.hum)?.numero, v > 80 { return ("\(Fmt.num(v, 0)) % humedad", rojo) }
        return nil
    }

    private func cuadrada(luces: [Manifiesto.Par], on: Int) -> some View {
        let ambar = Color.hogar("amber")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 4) {
                Icono(nombre: pieza.icono, tam: 18)
                    .foregroundStyle(on > 0 ? ambar : .secondary)
                    .frame(width: 30, height: 30)
                    .background((on > 0 ? ambar : .gray).opacity(0.16), in: Circle())
                Spacer(minLength: 0)
                let ins = Self.insignias(pieza, en: casa)
                // hasta 3 insignias y «+n»; en una ficha angosta, 2 y «+n»
                ViewThatFits(in: .horizontal) {
                    fila(Array(ins.prefix(3)), resto: max(0, ins.count - 3))
                    fila(Array(ins.prefix(2)), resto: max(0, ins.count - 2))
                }
                if let c = Self.colorAire(pieza, casa) { Circle().fill(c).frame(width: 8, height: 8).padding(.top, 3) }
            }
            Text(pieza.nombreCorto).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            // temperatura · humedad y, si hay, las luces prendidas en ámbar (💡 n/total)
            HStack(spacing: 4) {
                if let t = casa.e(pieza.temp)?.numero { Text(Fmt.grados(t)) }
                if let h = casa.e(pieza.hum)?.numero { Text("\(Fmt.num(h)) %") }
                if on > 0 {
                    HStack(spacing: 1) {
                        Icono(nombre: "mdi:lightbulb", tam: 11)
                        Text("\(on)/\(luces.count)")
                    }
                    .foregroundStyle(ambar)
                }
                if pieza.temp == nil && pieza.hum == nil && on == 0 { Text(luces.isEmpty ? " " : "Apagadas") }
            }
            .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            if let serie, serie.count >= 3 { curva(serie) }
        }
        .frame(maxWidth: .infinity, minHeight: serie == nil ? 78 : 100, alignment: .topLeading)
        .padding(9)
        .background(on > 0 ? AnyShapeStyle(ambar.opacity(0.10))
                    : agrupada ? AnyShapeStyle(Color(uiColor: .tertiarySystemGroupedBackground)) : AnyShapeStyle(.background.secondary),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func curva(_ pts: [Casa.Punto], alto: CGFloat = 20) -> some View {
        let vs = pts.map(\.v)
        let lo = (vs.min() ?? 0) - 0.3, hi = (vs.max() ?? 1) + 0.3
        let color = ClimaExteriorView.colorTemp(vs.last ?? 20)
        return Chart(pts) { p in
            AreaMark(x: .value("t", p.t), yStart: .value("v", lo), yEnd: .value("v", p.v))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.30), color.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("t", p.t), y: .value("v", p.v)).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
        }
        .chartYScale(domain: lo...max(hi, lo + 0.5))
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .frame(height: alto)
        .allowsHitTesting(false)
    }

    /// Punto de la ficha (2026-11-12, pedido del dueño): lo peor entre CO₂, PM2,5 (OMS 12 / 35 µg/m³) y humedad (ámbar sobre
    /// 65 % o bajo 30 %, rojo sobre 80 %; no en lo exterior). nil si la pieza no mide nada de eso.
    static func colorAire(_ p: Manifiesto.Pieza, _ casa: Casa) -> Color? {
        var peor: Int?   // 0 verde, 1 ámbar, 2 rojo
        func suma(_ n: Int) { peor = max(peor ?? 0, n) }
        if let v = casa.e(p.co2)?.numero { suma(v <= 1000 ? 0 : v <= 1500 ? 1 : 2) }
        if let v = casa.e(p.pm25)?.numero { suma(v <= 12 ? 0 : v <= 35 ? 1 : 2) }
        if !p.exterior, let v = casa.e(p.hum)?.numero { suma(v > 80 ? 2 : (v > 65 || v < 30) ? 1 : 0) }
        guard let peor else { return nil }
        return [Color.hogar("green"), Color.hogar("amber"), Color.hogar("red")][peor]
    }

    static func colorCO2(_ v: Double) -> Color {
        // semáforo único (2026-10-25): verde bien, ámbar alerta, rojo alarma
        v <= 1000 ? .hogar("green") : v <= 1500 ? .hogar("amber") : .hogar("red")
    }
}

struct PiezaView: View {
    @Environment(Casa.self) private var casa
    @Environment(\.altoMenu) private var altoMenu
    let pieza: Manifiesto.Pieza

    var body: some View {
        Group {
            if let h = pieza.orden.map({ "#" + $0 }), casa.popups[h] != nil {
                PopupGenerico(hash: h).navigationTitle(pieza.titulo).navigationBarTitleDisplayMode(.large)
            } else {
                nativa
            }
        }
        // la pieza se abre con `navigationDestination(isPresented:)`, fuera de la pila de rutas de `PestanaNav`: el margen
        // que esa pila pone a sus destinos no llegaba aquí y lo último (A/C, secciones plegadas de Ambiente) quedaba bajo
        // el menú inferior (2026-11-12, pedido del dueño). Mismo margen: alto del menú + aire
        .contentMargins(.bottom, max(112, altoMenu + 36), for: .scrollContent)
    }

    private var nativa: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                EstadoConexion()
                ContenidoPieza(pieza: pieza)
                ForEach(casa.manifiesto?.hijas(de: pieza) ?? []) { h in
                    Divider()
                    Text(h.titulo).font(.title2.weight(.semibold))
                    ContenidoPieza(pieza: h)
                }
            }
            .padding()
        }
        .navigationTitle(pieza.titulo)
        .navigationBarTitleDisplayMode(.large)
    }
}

struct ContenidoPieza: View {
    @Environment(Casa.self) private var casa
    let pieza: Manifiesto.Pieza
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if pieza.id == "estacionamientos" {   // los autos de la casa, con su nivel y estado (2026-11-13)
                ForEach(casa.autos, id: \.nombre) { AutoResumen(a: $0).grupo() }
            }
            if pieza.temp != nil || pieza.hum != nil || pieza.co2 != nil {
                GrillaFichas {
                    if let t = pieza.temp {
                        Ficha(icono: "mdi:thermometer", valor: Fmt.grados(casa.e(t)?.numero), etiqueta: "Temperatura", color: .hogar("green"))
                    }
                    if let h = pieza.hum {
                        Ficha(icono: "mdi:water-percent", valor: "\(Fmt.num(casa.e(h)?.numero)) %", etiqueta: "Humedad", color: .hogar("blue"))
                    }
                    if let c = pieza.co2, let v = casa.e(c)?.numero {
                        Ficha(icono: "mdi:molecule-co2", valor: "\(Fmt.num(v)) ppm", etiqueta: "CO₂", color: FichaPieza.colorCO2(v))
                    }
                }
                if let t = pieza.temp {
                    GraficoSensor(titulo: "Temperatura 24 h", entidad: t, unidad: "°", color: .hogar("green"))
                }
            }
            if let esc = pieza.escenas, !esc.isEmpty {
                HStack(spacing: 10) {
                    ForEach(esc, id: \.e) { x in
                        Button { casa.servicio("script", "turn_on", entidad: x.e) } label: {
                            Label { Text(x.n) } icon: { Icono(nombre: x.i, tam: 18) }.frame(maxWidth: .infinity)
                        }
                        .botonVidrio().tint(Color.hogar("amber"))
                    }
                    let prendidas = pieza.luces.filter { casa.e($0.e)?.estado == "on" }.map(\.e)
                    if !prendidas.isEmpty {
                        Button { casa.servicio("light", "turn_off", entidad: nil, datos: ["entity_id": prendidas]) } label: {
                            Label { Text("Apagar") } icon: { Icono(nombre: "mdi:lightbulb-off-outline", tam: 18) }.frame(maxWidth: .infinity)
                        }
                        .botonVidrio()
                    }
                }
            }
            if !pieza.luces.isEmpty {
                Seccion(titulo: "Luces", icono: "mdi:lightbulb-outline") {
                    Tarjeta {
                        VStack(spacing: 0) {
                            ForEach(pieza.luces, id: \.e) { l in
                                FilaLuz(nombre: l.n, entidad: l.e)
                                if l.e != pieza.luces.last?.e { Divider() }
                            }
                        }
                    }
                }
            }
            let hayClima = !pieza.termostatos.isEmpty || pieza.ac != nil || pieza.purificador != nil || pieza.extractor != nil
            if hayClima {
                Seccion(titulo: "Clima", icono: "mdi:thermostat") {
                    VStack(spacing: 10) {
                        ForEach(pieza.termostatos, id: \.e) { Termostato(nombre: pieza.termostatos.count > 1 ? $0.n : "", entidad: $0.e) }
                        if let ac = pieza.ac { AireAcondicionado(entidad: ac) }
                        if let f = pieza.purificador { FilaInterruptor(nombre: "Purificador", entidad: f, icono: "mdi:air-purifier", presencia: pieza.presencia) }
                        if let f = pieza.extractor { FilaInterruptor(nombre: "Extractor", entidad: f, icono: "mdi:fan") }
                    }
                }
            }
            if !pieza.interruptores.isEmpty {
                Seccion(titulo: "Enchufes", icono: "mdi:power-socket") {
                    VStack(spacing: 10) {
                        ForEach(pieza.interruptores, id: \.e) { FilaInterruptor(nombre: $0.n, entidad: $0.e, icono: $0.i) }
                    }
                }
            }
            if !pieza.equipos.isEmpty {
                Seccion(titulo: "Equipos", icono: "mdi:power-plug-outline") {
                    GrillaFichas {
                        ForEach(pieza.equipos, id: \.e) { q in
                            let (v0, activo0) = Self.equipo(casa.e(q.e))
                            // siempre encendidos (2026-11-14): ícono siempre iluminado, qué hace ahora y punto de salud
                            let siempre = q.siempre == true || q.e.hasPrefix("vacuum.")
                            let salud = q.salud.flatMap { casa.e($0) }
                            let v = siempre ? (salud?.texto("resumen") ?? v0) : v0
                            // «prendido» siempre; «activo» solo cuando de verdad trabaja (compresor, CPU…): color fuerte; en reposo, suave
                            let vivo = casa.e(q.e)?.disponible == true
                            let activo = siempre ? (vivo && (salud.map { ($0.attrs["activo"] as? Bool) == true } ?? activo0)) : activo0
                            let reposo = siempre && vivo && !activo
                            // tocar abre su detalle: consumo, potencia en vivo y la salud explicada
                            Button { Presentador.hoja(casa) { DetalleInteligente(entidad: q.e) } } label: {
                                Ficha(icono: q.i, valor: v, etiqueta: q.n, color: Self.colorEquipo(q.n, q.i), activa: activo, equipo: true,
                                      insignia: siempre ? (icono: "mdi:circle", color: NivelSalud(salud?.disponible == true ? salud?.estado : nil).color) : nil, reposo: reposo)
                            }
                            .buttonStyle(.tocable)
                        }
                    }
                }
            }
            if pieza.autos == true, !casa.autos.isEmpty {
                // los autos del sitio por geocerca (2026-11-14): la zona de la casa dice si están estacionados o fuera; fuerte si andan o cargan
                Seccion(titulo: "Autos", icono: "mdi:car-multiple") {
                    GrillaFichas {
                        ForEach(casa.autos, id: \.nombre) { a in
                            let l = LecturaAuto(a, casa)
                            let enZona = casa.e(a.ubicacion)?.estado == "home"
                            let fuera = !enZona && casa.e(a.ubicacion)?.disponible == true
                            let (txt, activo): (String, Bool) = l.cargando ? ("Cargando · \(Fmt.watts(l.watts))", true)
                                : (l.enLinea && fuera) ? ("En ruta" + ((l.velocidad ?? 0) > 3 ? " · \(Fmt.num(l.velocidad)) km/h" : ""), true)
                                : l.enLinea ? ("Encendido", true)
                                : enZona ? ("Estacionado", false) : ("Fuera de casa", false)
                            Button { casa.autoSel = a.id ?? ""; Presentador.hoja(casa) { NavigationStack { AutoView().environment(Navegador()) } } } label: {
                                Ficha(icono: a.tipo == "gasolina" ? "mdi:car-side" : "mdi:car-electric", valor: txt, etiqueta: a.corto ?? a.nombre,
                                      color: l.cargando ? .hogar("green") : .hogar("blue"), activa: activo, equipo: true,
                                      reposo: !activo && enZona)
                            }
                            .buttonStyle(.tocable)
                        }
                    }
                }
            }
            if let cams = pieza.camaras, !cams.isEmpty {
                Seccion(titulo: "Cámaras", icono: "mdi:cctv") {
                    VStack(spacing: 10) { ForEach(cams, id: \.e) { Camara(nombre: $0.n, entidad: $0.e) } }
                }
            }
            if !pieza.vanos.isEmpty {
                Seccion(titulo: "Ventanas y puertas", icono: "mdi:window-closed-variant") {
                    Tarjeta {
                        VStack(spacing: 10) {
                            ForEach(pieza.vanos, id: \.e) { v in
                                NavigationLink { AperturaDetalle(entidad: v.e) } label: {
                                    FilaApertura(pieza: pieza.nombreCorto, vano: v)
                                }
                                .buttonStyle(.tocable)
                            }
                        }
                    }
                }
            }
            let medios = [pieza.parlante, pieza.tv].compactMap { $0 }
            if !medios.isEmpty {
                Seccion(titulo: "Música y TV", icono: "mdi:speaker") {
                    VStack(spacing: 10) { ForEach(medios, id: \.e) { Medio(nombre: $0.n, entidad: $0.e) } }
                }
            }
        }
    }

    /// Color de un equipo en marcha según su función (2026-11-12, pedido del dueño): agua azul (lavadora), calor naranja
    /// (secadora, horno), lavavajillas turquesa, frío cian (refri, freezer); otro, azul.
    static func colorEquipo(_ nombre: String, _ icono: String) -> Color {
        let t = (nombre + " " + icono).lowercased()
        if t.contains("secad") || t.contains("tumble") || t.contains("horno") || t.contains("oven") || t.contains("encimera") { return .hogar("orange") }
        if t.contains("roomba") || t.contains("robot-vacuum") || t.contains("aspiradora") { return .hogar("blue") }
        if t.contains("lavavaj") || t.contains("dishwasher") { return .hogar("teal") }
        if t.contains("refri") || t.contains("freez") || t.contains("fridge") || t.contains("snowflake") { return .hogar("cyan") }
        if t.contains("nas") || t.contains("server") || t.contains("servidor") || t.contains("ms-01") { return .hogar("purple") }
        if t.contains("ups") || t.contains("battery") || t.contains("ev-station") || t.contains("wallbox") || t.contains("shield") || t.contains("ajax") { return .hogar("green") }
        if t.contains("nvr") || t.contains("cctv") { return .hogar("indigo") }
        if t.contains("lavadora") || t.contains("washing") { return .hogar("blue") }
        if t.contains("deshum") { return Climatizacion.frio }
        return .hogar("blue")
    }

    /// estados de lavadora / secadora / equipos que no están funcionando
    static let estadosEnReposo: Set<String> = ["Apagada", "Apagado", "Inactiva", "Lista", "Listo", "Terminó", "Ropa adentro", "off", "idle", "docked", "paused"]

    static func equipo(_ e: Entidad?) -> (String, Bool) {
        guard let e, e.disponible else { return ("–", false) }
        if e.dominio == "sensor", let w = e.numero { return (Fmt.watts(w), w > 5) }
        if e.dominio == "input_boolean" { return (e.estado == "on" ? "En ciclo" : "Listo", e.estado == "on") }
        return (e.estado, !estadosEnReposo.contains(e.estado))
    }

    static func nombreApertura(_ e: Entidad?) -> String {
        guard let n = e?.nombre else { return "–" }
        return n.replacingOccurrences(of: " Door", with: "").replacingOccurrences(of: " door", with: "")
    }
}

// MARK: controles

struct FilaLuz: View {
    @Environment(Casa.self) private var casa
    let nombre: String
    let entidad: String
    @State private var brillo: Double?

    var body: some View {
        let e = casa.e(entidad)
        let on = e?.estado == "on"
        let modos = (e?.attrs["supported_color_modes"] as? [String]) ?? []
        let regulable = modos.contains { $0 != "onoff" }
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Icono(nombre: casa.registro[entidad]?.icono ?? (on ? "mdi:lightbulb" : "mdi:lightbulb-outline"), tam: 20)
                    .foregroundStyle(on ? Color.hogar("amber") : .secondary)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(nombre).lineLimit(1)
                    if e?.disponible == false { Text("Sin conexión").font(.caption).foregroundStyle(.secondary) }
                    else if on, regulable, let b = e?.num("brightness") {
                        Text("\(Int((b / 255 * 100).rounded())) %").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                CirculoConsumo(entidad: entidad)
                Toggle("", isOn: Binding(get: { on }, set: { _ in casa.alternar(entidad) }))
                    .labelsHidden().tint(Color.hogar("amber")).disabled(e?.disponible != true)
            }
            .contentShape(Rectangle())
            .menuEntidad(entidad)
            if on, regulable {
                Slider(value: Binding(get: { brillo ?? ((e?.num("brightness") ?? 255) / 255 * 100) },
                                      set: { brillo = $0 }),
                       in: 1...100) { editando in
                    if !editando, let b = brillo {
                        casa.servicio("light", "turn_on", entidad: entidad, datos: ["brightness_pct": Int(b)])
                        Task { try? await Task.sleep(nanoseconds: 1_500_000_000); brillo = nil }
                    }
                }
                .tint(Color.hogar("amber"))
                .padding(.leading, 38)
            }
        }
        .padding(.vertical, 8)
    }
}

struct FilaInterruptor: View {
    @Environment(Casa.self) private var casa
    let nombre: String
    let entidad: String
    let icono: String
    var presencia: String? = nil

    var body: some View {
        let e = casa.e(entidad)
        let on = e?.estado == "on"
        let sub = on ? [e?.texto("preset_mode").map(Rasgo.traducir), e?.num("percentage").map { "\(Int($0)) %" }]
            .compactMap { $0 }.joined(separator: " · ") : ""
        let tinte = Climatizacion.color(e) ?? Color.hogar("blue")
        Tarjeta(padding: 12, encendido: on ? true : nil, tinte: tinte) {
            HStack(spacing: 12) {
                Icono(nombre: icono, tam: 20).foregroundStyle(on ? tinte : .secondary).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nombre)
                    if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary) }
                    if let pr = presencia, let ep = casa.e(pr) {
                        let hay = ep.estado == "on"
                        HStack(spacing: 4) {
                            Icono(nombre: hay ? "mdi:account-check-outline" : "mdi:account-off-outline", tam: 13)
                                .foregroundStyle(hay ? Color.hogar("green") : .secondary)
                            Text(hay ? (ep.texto("fuente") ?? "En la pieza") : "Sin presencia en la pieza")
                                .font(.caption).foregroundStyle(hay ? Color.hogar("green") : .secondary).lineLimit(1)
                        }
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(get: { on }, set: { _ in casa.alternar(entidad) }))
                    .labelsHidden().disabled(e?.disponible != true)
            }
        }
        .menuEntidad(entidad)
    }
}

struct Termostato: View {
    @Environment(Casa.self) private var casa
    /// subtítulo opcional (circuito o pieza); el título siempre es «Calefacción»
    let nombre: String
    let entidad: String

    var body: some View {
        let e = casa.e(entidad)
        let objetivo = e?.num("temperature")
        let calentando = casa.calentando(entidad)
        let tado = casa.tado(entidad)
        let titulo = nombre.isEmpty || nombre == "Calefacción" ? "Calefacción" : "Calefacción · \(nombre)"
        Tarjeta(padding: 12, encendido: calentando ? true : nil, tinte: Climatizacion.calor) {
          VStack(spacing: 0) {
            HStack(spacing: 12) {
                BotonDetalleClima(entidad: entidad, icono: "mdi:radiator", color: calentando ? Climatizacion.calor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titulo)
                    Text("Ahora \(Fmt.grados(e?.num("current_temperature")))" + (calentando ? " · " + (casa.lineaTado(entidad) ?? "calentando") : ""))
                        .font(.caption).foregroundStyle(calentando ? Climatizacion.calor : .secondary)
                }
                Spacer()
                if e?.estado != "off", let objetivo {
                    Paso(valor: objetivo, paso: 0.5) { v in
                        // con tado por la nube, el ajuste respeta la duración del modo manual de tado (por Matter quedaba sin fin)
                        casa.servicio("climate", "set_temperature", entidad: tado?.nube ?? entidad, datos: ["temperature": v])
                    }
                } else {
                    Text("Apagado").foregroundStyle(.secondary)
                }
            }
            // Programa / Turbo por pieza (Netatmo, 2026-11-14)
            if let pp = casa.manifiesto?.clima?.casa?.presets_pieza, e?.attrs["preset_modes"] != nil {
                Rasgo(f: ["t": "climate-preset-modes", "preset_modes": pp], id: entidad).padding(.top, 6)
            }
          }
        }
        .abreClimaDetalle(entidad)
    }
}

/// Modo de la calefacción de la casa + programa semanal (Netatmo, 2026-11-14, pedido del dueño: «como la app de Netatmo»).
struct CalefaccionCasa: View {
    @Environment(Casa.self) private var casa
    let cfg: Manifiesto.Clima.CalefCasa

    var body: some View {
        let e = casa.e(cfg.modo)
        let fuera = ["away", "frost_guard"].contains(e?.texto("preset_mode") ?? "")
        Tarjeta(padding: 12, encendido: fuera ? true : nil, tinte: Climatizacion.calor) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Icono(nombre: fuera ? "mdi:home-export-outline" : "mdi:home-thermometer-outline", tam: 20)
                        .foregroundStyle(fuera ? Climatizacion.calor : .secondary).frame(width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Calefacción · casa")
                        Text(fuera ? "Toda la casa en \(Rasgo.traducir(e?.texto("preset_mode") ?? "").lowercased())" : "Los 4 termostatos siguen el programa")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Rasgo(f: ["t": "climate-preset-modes", "preset_modes": cfg.presets_casa], id: cfg.modo)
                if let p = cfg.programa { Rasgo(f: ["t": "select-options"], id: p) }
            }
        }
        .task { await casa.suscribirExtra([cfg.modo] + (cfg.programa.map { [$0] } ?? [])) }
    }
}

/// Ícono de la fila de un termostato o A/C: con panel (clima.equipos, ≥ 1.4.0) lleva un chevron chico; la tarjeta entera lo abre
/// (`abreClimaDetalle`).
struct BotonDetalleClima: View {
    @Environment(Casa.self) private var casa
    @Environment(\.enClimaDetalle) private var dentro
    let entidad: String
    let icono: String
    let color: Color
    var body: some View {
        let hay = !dentro && casa.manifiesto?.clima?.equipos?.contains { $0.abre(entidad) } == true
        HStack(spacing: 2) {
            Icono(nombre: icono, tam: 20).foregroundStyle(color)
            if hay { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary) }
        }
        .frame(width: hay ? 34 : 26)
    }
}

/// Tocar la tarjeta (fuera de sus botones, ± y selector de modo) abre el panel del equipo (1.4.1: antes solo el ícono, y el
/// dueño tocaba la fila y no pasaba nada).
struct AbreClimaDetalle: ViewModifier {
    @Environment(Casa.self) private var casa
    @Environment(\.enClimaDetalle) private var dentro
    let entidad: String
    @State private var abierto = false
    func body(content: Content) -> some View {
        if !dentro, let q = casa.manifiesto?.clima?.equipos?.first(where: { $0.abre(entidad) }) {
            content
                .contentShape(Rectangle())
                .onTapGesture { abierto = true }
                .sheet(isPresented: $abierto) { ClimaDetalleHoja(equipo: q, entidad: entidad).environment(casa).hojaOpaca() }
        } else {
            content
        }
    }
}

extension View {
    func abreClimaDetalle(_ entidad: String) -> some View { modifier(AbreClimaDetalle(entidad: entidad)) }
}

struct AireAcondicionado: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    static let modos = ["off": "Apagado", "cool": "Frío", "heat": "Calor", "dry": "Seco", "fan_only": "Ventilador",
                        "auto": "Auto", "heat_cool": "Auto"]

    var body: some View {
        let e = casa.e(entidad)
        let disponibles = ((e?.attrs["hvac_modes"] as? [String]) ?? ["off", "cool", "heat"]).filter { Self.modos[$0] != nil }
        let colorAC = Climatizacion.color(e)
        let acOn = !["off", "unavailable", "unknown"].contains(e?.estado ?? "off") && colorAC != nil && colorAC != .secondary
        Tarjeta(padding: 12, encendido: acOn ? true : nil, tinte: colorAC ?? .secondary) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    BotonDetalleClima(entidad: entidad, icono: "mdi:air-conditioner", color: Climatizacion.color(e) ?? .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Aire acondicionado")
                        Text("Ahora \(Fmt.grados(e?.num("current_temperature")))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if e?.estado != "off", let t = e?.num("temperature") {
                        Paso(valor: t, paso: 1) { v in
                            casa.servicio("climate", "set_temperature", entidad: entidad, datos: ["temperature": v])
                        }
                    }
                }
                Picker("Modo", selection: Binding(get: { e?.estado ?? "off" },
                                                  set: { casa.servicio("climate", "set_hvac_mode", entidad: entidad, datos: ["hvac_mode": $0]) })) {
                    // 1.0.3: íconos (como los tiles: ⏻ ❄ 🔥 💧 ventilador); con 6 modos en texto se cortaban («Apaga…», «Ventil…»)
                    ForEach(disponibles, id: \.self) { m in
                        Image(systemName: Rasgo.iconoHVAC(m)).accessibilityLabel(Self.modos[m] ?? m).tag(m)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .abreClimaDetalle(entidad)
    }
}

/// − 21,5° + : cambia al instante en pantalla y manda el valor a HA.
struct Paso: View {
    let valor: Double
    let paso: Double
    var unidad: String?          // nil = grados
    var minimo: Double?
    var maximo: Double?
    let cambiar: (Double) -> Void
    @State private var local: Double?

    init(valor: Double, paso: Double, unidad: String? = nil, minimo: Double? = nil, maximo: Double? = nil,
         cambiar: @escaping (Double) -> Void) {
        self.valor = valor; self.paso = paso; self.unidad = unidad; self.minimo = minimo; self.maximo = maximo
        self.cambiar = cambiar
    }

    var body: some View {
        let v = local ?? valor
        HStack(spacing: 4) {
            Button { fijar(v - paso) } label: { Image(systemName: "minus") }.disabled(minimo.map { v - paso < $0 } ?? false)
            Text(unidad.map { "\(Fmt.num(v, paso < 1 ? 1 : 0))\($0)" } ?? Fmt.grados(v))
                .font(.headline.monospacedDigit()).frame(minWidth: 52)
            Button { fijar(v + paso) } label: { Image(systemName: "plus") }.disabled(maximo.map { v + paso > $0 } ?? false)
        }
        .botonVidrio()
        .sensoryFeedback(.selection, trigger: local)
        .onChange(of: valor) { _, _ in local = nil }
    }

    private func fijar(_ v: Double) {
        local = v
        cambiar(v)
    }
}

struct Medio: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let nombre: String
    let entidad: String

    var body: some View {
        let e = casa.e(entidad)
        let vivo = e?.disponible == true
        let sonando = e?.estado == "playing" || e?.estado == "on"
        // siempre encendido (2026-11-14): reproduciendo / encendido = color fuerte con indicador; en espera = ícono suave; sin respuesta = gris
        let color = Color.hogar("purple")
        Tarjeta(padding: 12, encendido: (sonando || vivo) ? true : nil, tinte: color, suave: !sonando) {
            HStack(spacing: 12) {
                Icono(nombre: sonando ? "mdi:music" : "mdi:speaker", tam: 20)
                    .foregroundStyle(sonando ? color : (vivo ? color.opacity(0.8) : .secondary)).frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(nombre)
                    Text([e?.texto("media_title"), e?.texto("media_artist")].compactMap { $0 }.joined(separator: " · ")
                         .ifEmpty(vivo ? (sonando ? "Sonando" : "En espera") : "Sin respuesta"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if sonando { Image(systemName: "waveform").foregroundStyle(color).symbolEffect(.variableColor.iterative) }
                if vivo, e?.estado != "off" {
                    Button { casa.alternar(entidad) } label: { Image(systemName: e?.estado == "playing" ? "pause.fill" : "play.fill") }
                        .botonVidrio()
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { nav.entidad = entidad }   // el resto de la fila = controles del parlante (2026-10-25)
    }
}

extension String {
    func ifEmpty(_ otro: String) -> String { isEmpty ? otro : self }
}

// MARK: gráfico de un sensor (estadísticas del recorder)

struct GraficoSensor: View {
    @Environment(Casa.self) private var casa
    let titulo: String
    let entidad: String
    let unidad: String
    let color: Color
    var horas = 24
    var desdeCero = false
    var icono = "mdi:chart-line"
    @State private var puntos: [Casa.Punto]?

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                // 1.0.2: el rango fuera del título («Potencia 6 h» → «Potencia · 6 horas»); 1.7.2: encabezado teñido
                EncabezadoTenido(icono: icono, titulo: NombreRango.separar(titulo).0, subtitulo: NombreRango.separar(titulo).1, color: color)
                if let puntos, !puntos.isEmpty {
                    // eje al rango real (con margen): una temperatura que va de 20 a 22° no debe verse plana
                    let lo = desdeCero ? min(0, puntos.map(\.v).min() ?? 0) : (puntos.map(\.v).min() ?? 0).rounded(.down) - 1
                    let hi = max(lo + 1, (puntos.map(\.v).max() ?? 1).rounded(.up) + 1)
                    Chart(puntos) { p in
                        AreaMark(x: .value("Hora", p.t), yStart: .value(unidad, lo), yEnd: .value(unidad, p.v))
                            .foregroundStyle(LinearGradient(colors: [color.opacity(0.32), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Hora", p.t), y: .value(unidad, p.v))
                            .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                    .chartYScale(domain: lo...hi)
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.hour()).foregroundStyle(Color.secondary) } }
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2))
                            AxisValueLabel().foregroundStyle(Color.secondary)
                        }
                    }
                    .frame(height: 150)
                } else if puntos != nil {
                    Text("Sin historial").font(.footnote).foregroundStyle(.secondary).frame(height: 60)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 150)
                }
            }
        }
        .task(id: entidad) {
            let r = await casa.estadisticas([entidad], desde: Date().addingTimeInterval(-Double(horas) * 3600),
                                            periodo: horas <= 24 ? "5minute" : "hour", tipo: "mean")
            puntos = r[entidad] ?? []
        }
    }
}
