import Charts
import SwiftUI

/// Clima (0.28, 2026-11-07; pedido del dueño: «parece una lista infinita de cosas — agrega tabs y mejora la gráfica; el
/// resumen de piezas quedó mejor resuelto»). Antes era una sola columna: tabla, gráfico, calefacción, A/C, purificadores
/// y las tarjetas del web, todo seguido.
///   arriba   promedio de la casa · humedad · equipos andando
///   Piezas   tarjetas por pieza (temperatura grande, humedad, CO₂, curva de 24 h) con 🔥/❄️ si calienta o enfría
///   Gráfico  temperatura / humedad / CO₂ por pieza, 24 h o 7 días, con selección (valores a esa hora) y leyenda que oculta
///   Equipos  A/C (con su programa automático), calefacción, purificadores y extractores
///   Uso      lo propio del sitio (costos del A/C en Terralta, deshumidificador en Marbella: vistas.json «clima-extra»)
struct ClimaView: View {
    @Environment(Casa.self) private var casa
    @State private var pestana = ProcessInfo.processInfo.environment["HOGAR_DET"].flatMap { $0.isEmpty ? nil : $0 } ?? "piezas"
    @State private var curvas: [String: [Casa.Punto]] = [:]

    var body: some View {
        let m = casa.manifiesto
        let piezas = (m?.piezas ?? []).filter { $0.habitacional && ($0.temp != nil || $0.hum != nil || $0.co2 != nil) }
        let extra = casa.vistas["clima-extra"]
        let esMarbella = casa.manifiesto?.ahora?.deshumidificador != nil || casa.e("humidifier.deshumificador_marbella") != nil
        let equipos = m?.clima?.equipos ?? []
        // 1.4.1: con paneles nativos (clima.equipos) la 4.ª pestaña es «Detalle» (A/C, calefacción y, en Marbella, el
        // deshumidificador); sin ellos (manifiesto viejo) sigue la de antes
        let tituloExtra = !equipos.isEmpty ? "Detalle" : esMarbella ? "Deshum." : "Uso"
        ScrollView {   // DEBUG (capturas): HOGAR_FONDO=medio abre desplazado al medio
            VStack(alignment: .leading, spacing: 16) {
                resumen(piezas)
                SelectorVidrio(opciones: [("piezas", "Piezas"), ("grafico", "Gráfico"), ("equipos", "Equipos")]
                               + (extra != nil || esMarbella || !equipos.isEmpty ? [("uso", tituloExtra)] : []), seleccion: $pestana)
                switch pestana {
                case "grafico": GraficoClima(piezas: piezas)
                case "equipos": ClimaEquipos()
                case "uso":
                    if !equipos.isEmpty {
                        PanelesClima(equipos: equipos, deshum: esMarbella)
                    } else if esMarbella {
                        DeshumidificadorNativoView()
                    } else if let extra {
                        ForEach(NodoID.lista(extra.ns("secciones"))) { s in BloqueNodos(nodos: s.nodo.ns("c")) }
                    }
                default:
                    // 0.80: filas (FilaMedidas) a todo el ancho —nombre, humedad, ❄/🔥 y la curva caben sin cortarse—;
                    // en la pared, columnas de 320
                    LazyVGrid(columns: Pared.activo ? [GridItem(.adaptive(minimum: 420), spacing: FilaMedidas.espacio)] : [GridItem(.flexible())],
                              spacing: FilaMedidas.espacio) {
                        ForEach(piezas) { p in TarjetaClimaPieza(pieza: p, curva: p.temp.flatMap { curvas[$0] }) }
                    }
                }
            }
            .padding()
        }
        .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_FONDO"] == "medio" ? .center : nil)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Clima")
        .task(id: casa.fase == .conectada) {   // abierta al arrancar la app: esperar la conexión
            guard casa.fase == .conectada else { return }
            let ids = piezas.compactMap(\.temp)
            curvas = await casa.estadisticas(ids, desde: Date().addingTimeInterval(-86400), periodo: "hour", tipo: "mean")
                .mapValues { $0.filter { (-30...60).contains($0.v) } }
        }
    }

    private func resumen(_ piezas: [Manifiesto.Pieza]) -> some View {
        let r = casa.manifiesto?.resumen
        let activos = Self.equiposActivos(casa)
        // 1.0: abre con su cifra (Heroe): la temperatura interior, la humedad al lado y los equipos funcionando debajo
        return Heroe(etiqueta: "Interior", icono: "mdi:home-thermometer-outline", color: .hogar("green"),
                     cifra: Fmt.grados(casa.e(r?.temp)?.numero),
                     detalle: casa.e(r?.hum)?.numero.map { "\(Fmt.num($0)) % humedad" }) {
            Button { pestana = "equipos" } label: {
                HStack(spacing: 6) {
                    Icono(nombre: "mdi:air-conditioner", tam: 15).foregroundStyle(activos > 0 ? Climatizacion.frio : .secondary)
                    Text(activos == 0 ? "Equipos apagados" : activos == 1 ? "1 equipo funcionando" : "\(activos) equipos funcionando")
                        .font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.tocable)
        }
    }

    private func cifra(_ t: String, _ v: String, _ i: String, _ c: Color, _ accion: (() -> Void)? = nil) -> some View {
        Button { accion?() } label: { Ficha(icono: i, valor: v, etiqueta: t, color: c) }
            .buttonStyle(.tocable)
            .allowsHitTesting(accion != nil)
    }

    /// A/C prendidos + termostatos calentando + purificadores y extractores andando.
    static func equiposActivos(_ casa: Casa) -> Int {
        let m = casa.manifiesto
        let ps = m?.piezas ?? []
        let ac = ps.compactMap(\.ac).filter { !["off", "unavailable", "unknown"].contains(casa.e($0)?.estado ?? "off") }.count
        let termos = Set(ps.flatMap { $0.termostatos.map(\.e) } + (m?.clima?.calefaccion.map(\.e) ?? []))
        let cal = termos.filter { casa.calentando($0) }.count
        let ven = (ps.compactMap(\.purificador) + ps.compactMap(\.extractor)).filter { casa.e($0)?.estado == "on" }.count
        return ac + cal + ven
    }

    // MARK: calentando / enfriando

    enum Modo { case frio, calor }

    /// Qué hace el clima de una pieza ahora: su A/C (modo, o hvac_action si lo informa) y sus termostatos o el circuito de
    /// calefacción que la incluye (solo si están calentando de verdad: hvac_action = heating).
    static func modos(_ p: Manifiesto.Pieza, _ casa: Casa) -> [Modo] {
        var out: [Modo] = []
        if let e = casa.e(p.ac) {
            switch e.texto("hvac_action") ?? "" {
            case "cooling", "drying": out.append(.frio)
            case "heating", "preheating": out.append(.calor)
            case "idle", "off", "fan": break
            default:
                if ["cool", "dry"].contains(e.estado) { out.append(.frio) } else if e.estado == "heat" { out.append(.calor) }
            }
        }
        let nombres = Set([p.nombre, p.titulo, p.nombreCorto])
        let circuitos = (casa.manifiesto?.clima?.calefaccion ?? []).filter { !nombres.isDisjoint(with: $0.espacios) }.map(\.e)
        if !out.contains(.calor), (p.termostatos.map(\.e) + circuitos).contains(where: { casa.calentando($0) }) {
            out.append(.calor)
        }
        return out
    }

    @ViewBuilder static func iconosModo(_ modos: [Modo], tam: CGFloat = 14) -> some View {
        ForEach(Array(modos.enumerated()), id: \.offset) { _, m in
            Icono(nombre: m == .frio ? "mdi:snowflake" : "mdi:fire", tam: tam)
                .foregroundStyle(m == .frio ? Climatizacion.frio : Color.hogar("orange"))
                .accessibilityLabel(m == .frio ? "Enfriando" : "Calentando")
        }
    }

    static func colorTemp(_ t: Double?) -> Color {
        guard let t else { return .secondary }
        return t < 17 ? .hogar("blue") : t > 26 ? .hogar("red") : t > 24 ? .hogar("amber") : .primary
    }

    static func colorHum(_ h: Double?) -> Color {
        guard let h else { return .secondary }
        return h > 65 || h < 30 ? .hogar("amber") : .secondary
    }
}

/// Tarjeta de una pieza en «Piezas»: nombre + 🔥/❄️, temperatura grande, humedad y CO₂, curva de 24 h.
struct TarjetaClimaPieza: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let pieza: Manifiesto.Pieza
    let curva: [Casa.Punto]?

    var body: some View {
        let t = casa.e(pieza.temp)?.numero
        let h = casa.e(pieza.hum)?.numero
        let co2 = casa.e(pieza.co2)?.numero
        let modos = ClimaView.modos(pieza, casa)
        let ac = casa.e(pieza.ac)
        let acOn = ac.map { !["off", "unavailable", "unknown"].contains($0.estado) } ?? false
        let abierta = pieza.vanos.contains { casa.e($0.e)?.estado == "on" }
        // 0.80 (FilaMedidas): fila de dato —la temperatura grande con su color, «Pieza · 56 % · ● 577 ppm» chico— y a la derecha
        // lo que pasa (❄/🔥, ventana) y la curva de 24 h en miniatura
        let color = ClimaView.colorTemp(t)
        Button { nav.entidad = pieza.temp ?? pieza.hum ?? pieza.co2 } label: {
            HStack(spacing: FilaMedidas.espacio) {
                CirculoFila(icono: pieza.icono, color: acOn ? (Climatizacion.color(ac) ?? .hogar("teal")) : .hogar("teal"), activo: acOn || !modos.isEmpty)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.map { Fmt.grados($0) } ?? "–").font(.headline).monospacedDigit()
                        .foregroundStyle(color == .primary ? Color.primary : color)
                    HStack(spacing: 4) {
                        Text(pieza.nombreCorto)
                        if let h { Text("· \(Fmt.num(h)) %").foregroundStyle(ClimaView.colorHum(h)) }
                        if let co2 {
                            Text("·")
                            Circle().fill(FichaPieza.colorCO2(co2)).frame(width: 6, height: 6)
                            Text("\(Fmt.num(co2)) ppm")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        ClimaView.iconosModo(modos, tam: 14)
                        if abierta { Icono(nombre: "mdi:window-open-variant", tam: 14).foregroundStyle(Color.hogar("orange")) }
                    }
                    if let c = curva, c.count >= 3 { linea(c).frame(width: 90, height: 22) }
                }
            }
            .frame(minHeight: FilaMedidas.contenido)
            .padding(.horizontal, FilaMedidas.margenH).padding(.vertical, FilaMedidas.margenV)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous))
        }
        .buttonStyle(.tocable)
    }

    private func linea(_ pts: [Casa.Punto]) -> some View {
        let vs = pts.map(\.v)
        let lo = (vs.min() ?? 0) - 0.3, hi = (vs.max() ?? 1) + 0.3
        let color = ClimaExteriorView.colorTemp(vs.last ?? 20)
        return Chart(pts) { p in
            AreaMark(x: .value("t", p.t), yStart: .value("v", lo), yEnd: .value("v", p.v))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.30), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("t", p.t), y: .value("v", p.v)).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.6))
                .interpolationMethod(.monotone)
        }
        .chartYScale(domain: lo...max(hi, lo + 0.5))
        .chartXAxis(.hidden).chartYAxis(.hidden)
    }
}

/// Gráfico por pieza: magnitud, rango, selección con el valor de cada pieza a esa hora, leyenda que oculta series.
struct GraficoClima: View {
    @Environment(Casa.self) private var casa
    let piezas: [Manifiesto.Pieza]
    @State private var magnitud = 0
    @State private var dias = 1
    @State private var datos: [String: [Casa.Punto]]?
    @State private var seleccion: Date?
    @State private var ocultas: Set<String> = []

    private static let paleta: [Color] = [.hogar("blue"), .hogar("orange"), .hogar("green"), .hogar("purple"), .hogar("#FF375F"),
                                          .hogar("teal"), .hogar("amber"), .hogar("#5E5CE6"), .hogar("#64D2FF")]

    private struct Serie: Identifiable { let id: String; let nombre: String; let color: Color }

    private var series: [Serie] {
        piezas.enumerated().compactMap { i, p in
            let id = magnitud == 0 ? (p.temp_lenta == true ? nil : p.temp) : magnitud == 1 ? p.hum : p.co2
            return id.map { Serie(id: $0, nombre: p.nombreCorto, color: Self.paleta[i % Self.paleta.count]) }
        }
    }

    private var unidad: String { ["°", " %", " ppm"][magnitud] }

    var body: some View {
        VStack(spacing: 12) {
            SelectorVidrio(opciones: [(0, "Temperatura"), (1, "Humedad"), (2, "CO₂")], seleccion: $magnitud)
            Tarjeta {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(seleccion.map { $0.formatted(.dateTime.weekday(.abbreviated).hour().minute()) }
                             ?? ["Temperatura", "Humedad", "CO₂"][magnitud])
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                        Spacer()
                        SelectorVidrio(opciones: [(1, "Hoy"), (7, "Semana")], seleccion: $dias, compacto: true).frame(width: 150)
                    }
                    grafico.frame(height: 240)
                    leyenda
                }
            }
        }
        .task(id: "\(magnitud)-\(dias)-\(casa.fase == .conectada)") {
            guard casa.fase == .conectada else { return }
            datos = nil
            seleccion = nil
            // fuera de rango físico = lectura mala del sensor (una de 6.000° en la Oficina aplastaba todo el gráfico)
            let rango: ClosedRange<Double> = [-30...60, 0...100, 250...10000][magnitud]
            datos = await casa.estadisticas(series.map(\.id), desde: Date().addingTimeInterval(-86400 * Double(dias)),
                                            periodo: dias == 1 ? "5minute" : "hour", tipo: "mean")
                .mapValues { $0.filter { rango.contains($0.v) } }
        }
    }

    @ViewBuilder private var grafico: some View {
        if let datos {
            let vis = series.filter { !ocultas.contains($0.id) }
            let vs = vis.flatMap { datos[$0.id] ?? [] }.map(\.v)
            if vs.isEmpty {
                Text("Sin datos en este rango.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let margen = magnitud == 2 ? 50.0 : 0.5
                Chart {
                    ForEach(vis) { s in
                        ForEach(datos[s.id] ?? []) { p in
                            LineMark(x: .value("Hora", p.t), y: .value("Valor", p.v), series: .value("Pieza", s.nombre))
                                .foregroundStyle(s.color)
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                                .interpolationMethod(.monotone)
                        }
                    }
                    if let seleccion {
                        RuleMark(x: .value("Hora", seleccion)).foregroundStyle(Color.secondary.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartXSelection(value: $seleccion)
                .chartYScale(domain: ((vs.min() ?? 0) - margen).rounded(.down)...((vs.max() ?? 1) + margen).rounded(.up))
                .chartXAxis {
                    AxisMarks(values: .stride(by: dias == 1 ? .hour : .day, count: dias == 1 ? 6 : 1)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: dias == 1 ? .dateTime.hour() : .dateTime.weekday(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { v in
                        AxisGridLine()
                        AxisValueLabel { if let d = v.as(Double.self) { Text("\(Fmt.num(d))\(magnitud == 0 ? "°" : "")") } }
                    }
                }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Una fila por pieza: color, nombre y el valor (a la hora elegida o el actual); tocar = mostrar/ocultar la curva.
    private var leyenda: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
            ForEach(series) { s in
                let oculta = ocultas.contains(s.id)
                let v = seleccion.flatMap { t in datos?[s.id]?.min(by: { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) })?.v }
                    ?? casa.e(s.id)?.numero
                Button {
                    withAnimation(.snappy) { if oculta { ocultas.remove(s.id) } else { ocultas.insert(s.id) } }
                } label: {
                    HStack(spacing: 6) {
                        Capsule().fill(oculta ? Color.secondary.opacity(0.3) : s.color).frame(width: 12, height: 4)
                        Text(s.nombre).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(v.map { magnitud == 0 ? Fmt.grados($0) : "\(Fmt.num($0))\(unidad)" } ?? "–").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .opacity(oculta ? 0.45 : 1)
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.tocable)
            }
        }
    }
}

/// «Equipos»: A/C con su programa, calefacción, purificadores y extractores.
struct ClimaEquipos: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        let m = casa.manifiesto
        let ps = m?.piezas ?? []
        VStack(alignment: .leading, spacing: 22) {
            let acs = ps.filter { $0.ac != nil }
            if !acs.isEmpty {
                Seccion(titulo: "Aire acondicionado", icono: "mdi:air-conditioner") {
                    VStack(spacing: 10) {
                        ForEach(acs) { p in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(p.titulo).font(.subheadline.weight(.semibold))
                                    ClimaView.iconosModo(ClimaView.modos(p, casa))
                                }
                                .padding(.leading, 4)
                                AireAcondicionado(entidad: p.ac!)
                                if !["off", "unavailable", "unknown"].contains(casa.e(p.ac)?.estado ?? "off") {
                                    Tarjeta(padding: 12) {
                                        VStack(spacing: 8) {
                                            Rasgo(f: ["t": "climate-preset-modes"], id: p.ac!)
                                            Rasgo(f: ["t": "climate-fan-modes"], id: p.ac!)
                                        }
                                    }
                                }
                            }
                        }
                        if let aj = m?.clima?.ajustes_ac { ProgramaAC(ajustes: aj) }
                    }
                }
            }
            if let c = m?.clima, !c.calefaccion.isEmpty {
                Seccion(titulo: "Calefacción", icono: "mdi:radiator") {
                    VStack(spacing: 10) {
                        CalentarCasaFila()
                        if let cc = c.casa { CalefaccionCasa(cfg: cc) }
                        ForEach(c.calefaccion, id: \.e) { x in
                            VStack(alignment: .leading, spacing: 4) {
                                Termostato(nombre: x.n, entidad: x.e)
                                Text(x.espacios.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
                            }
                        }
                    }
                }
            } else {
                let termos = ps.flatMap { p in p.termostatos.map { (p.nombreCorto, $0) } }
                if !termos.isEmpty {
                    Seccion(titulo: "Calefacción", icono: "mdi:radiator") {
                        VStack(spacing: 10) {
                            CalentarCasaFila()
                            if m?.tado != nil { GasCalefaccionResumen() }   // tado X por la nube (Marbella, 1.0.21)
                            // un termostato por fila aunque esté en varias piezas (baño dentro del dormitorio, comedor en el living);
                            // nombre = el del equipo («Radiador Comedor» → «Comedor»), no el de la pieza (2026-11-22)
                            let unicos = termos.reduce(into: [(String, String)]()) { acc, x in
                                if !acc.contains(where: { $0.1 == x.1.e }) {
                                    // «Radiador Living Living» → «Living» (1.4.1: el nombre del equipo repetía la pieza)
                                    let n = (casa.e(x.1.e)?.nombre.replacingOccurrences(of: "Radiador ", with: "") ?? x.0)
                                        .split(separator: " ").reduce(into: [String]()) { a, w in if a.last != String(w) { a.append(String(w)) } }
                                        .joined(separator: " ")
                                    acc.append((n, x.1.e))
                                }
                            }
                            ForEach(unicos, id: \.1) { Termostato(nombre: $0.0, entidad: $0.1) }
                        }
                    }
                }
            }
            let pur = ps.filter { $0.purificador != nil }
            let ext = ps.filter { $0.extractor != nil }
            if !pur.isEmpty || !ext.isEmpty {
                Seccion(titulo: "Purificadores y extractores", icono: "mdi:air-purifier") {
                    VStack(spacing: 10) {
                        ForEach(pur) { p in
                            VStack(spacing: 6) {
                                FilaInterruptor(nombre: "Purificador · \(p.nombreCorto)", entidad: p.purificador!, icono: "mdi:air-purifier", presencia: p.presencia)
                                if casa.e(p.purificador)?.estado == "on" {
                                    Rasgo(f: ["t": "fan-preset-modes"], id: p.purificador!).padding(.horizontal, 12)
                                }
                            }
                        }
                        ForEach(ext) { FilaInterruptor(nombre: "Extractor · \($0.nombreCorto)", entidad: $0.extractor!, icono: "mdi:fan") }
                    }
                }
            }
            if let dh = m?.ahora?.deshumidificador ?? (casa.e("humidifier.deshumificador_marbella") != nil ? "humidifier.deshumificador_marbella" : nil) {
                Seccion(titulo: "Deshumidificador", icono: "mdi:air-humidifier") {
                    DeshumidificadorEquipoCard(entidad: dh)
                }
            }
        }
    }
}

// MARK: - Deshumidificador nativo (Marbella)

/// Vista gráfica nativa del Plan de Deshumidificación de Marbella (look Apple Home/Weather).
struct DeshumidificadorNativoView: View {
    @Environment(Casa.self) private var casa
    @State private var dias = 1
    @State private var datosHumedad: [Casa.Punto]?
    @State private var datosPotencia: [Casa.Punto]?
    @State private var seleccion: Date?

    private let idHum = "sensor.humedad_promedio_humedas"
    private let idPot = "sensor.deshumificador_power"
    private let idDeshu = "humidifier.deshumificador_marbella"
    private let idHoras = "sensor.hall_deshumificador_deshumidificador_horas_hoy"
    private let idCiclos = "sensor.hall_deshumificador_deshumidificador_ciclos_hoy"
    private let idExtraccion = "sensor.litros_extraidos_hoy"
    @State private var detalle: MetricaDeshum?
    private let idMes = "sensor.hall_deshumificador_deshumidificador_energia_mes"
    private let idFuga = "binary_sensor.hall_acceso_deshumificador_moisture"

    var body: some View {
        let humActual = casa.e(idHum)?.numero ?? casa.e(idDeshu)?.num("current_humidity") ?? 65
        let meta = casa.e(idDeshu)?.num("humidity") ?? 63
        // techo dinámico (2026-11-14): enciende al techo, apaga a la meta (= techo − 5); el motivo sale del muro estimado
        let eTecho = casa.e("sensor.deshumificador_techo")
        let techo = eTecho?.numero ?? (meta + 5)
        let motivo = eTecho?.texto("motivo")
        let piezaHumeda = casa.e(idHum)?.texto("pieza")
        let pot = casa.e(idPot)?.numero ?? 0
        let estadoDh = EstadoDeshum.de(casa, idDeshu, "binary_sensor.deshumificador_secando")
        let fuga = casa.e(idFuga)?.estado == "on"
        let horas = casa.e(idHoras)?.numero ?? 0
        let ciclos = Int(casa.e(idCiclos)?.numero ?? 0)
        let extrSensor = casa.e(idExtraccion)?.numero
        // litros de HA (2026-11-21): tasa por humedad absoluta del aire integrada con el compresor andando; sin el sensor,
        // horas de compresor × tasa actual
        let extr: Double? = extrSensor ?? casa.e("sensor.tasa_extraccion_deshumificador")?.numero.map { horas * $0 }
        let kwhMes = casa.e(idMes)?.numero ?? 0
        let prog = ProgramaDeshum.actual(casa)
        let deshab = prog == .deshabilitado

        VStack(spacing: 16) {
            BloqueoFugaDeshum()
            ProgramaDeshumCard()
            // MARK: Hero Card de Estado y Confort
            Tarjeta(padding: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center) {
                        Label("Deshumidificador", systemImage: "humidity.fill")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        if fuga {
                            Label("Fuga detectada", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 13).padding(.vertical, 5)
                                .background(Color.red, in: Capsule())
                        } else if deshab {
                            Label("Deshabilitado", systemImage: "power")
                                .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 13).padding(.vertical, 5)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        } else {
                            HStack(spacing: 5) {
                                if estadoDh == .secando { Icono(nombre: "mdi:water-minus", tam: 12).foregroundStyle(estadoDh.color) }
                                else { Circle().fill(estadoDh.color).frame(width: 8, height: 8) }
                                Text(estadoDh == .secando ? "Secando · \(Int(pot)) W" : estadoDh.texto)
                                    .font(.caption.weight(.bold)).foregroundStyle(estadoDh.color)
                            }
                            .padding(.horizontal, 13).padding(.vertical, 5)
                            .background(estadoDh.color.opacity(estadoDh == .secando ? 0.16 : 0.08), in: Capsule())
                        }
                    }

                    // por qué está (o no) secando (1.0.7, pedido del dueño): sensor.deshumificador_motivo de HA
                    MotivoDeshum()
                    ImpulsoDeshum()

                    // Valores principales: Humedad actual vs Meta
                    HStack(alignment: .lastTextBaseline, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(prog == .deposito ? "Pieza de Antonia (el equipo está ahí)"
                                 : piezaHumeda.map { "Pieza más húmeda · \($0)" } ?? "Pieza más húmeda").font(.caption).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(Fmt.num(humActual)).font(.system(size: 42, weight: .bold, design: .rounded))
                                Text("%").font(.title2.weight(.medium)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(deshab ? "Sin control" : "Enciende · apaga").font(.caption).foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                Image(systemName: deshab ? "power" : "target").font(.caption.bold())
                                Text(deshab ? "–" : "\(Int(techo)) · \(Int(meta)) %").font(.subheadline.bold())
                            }
                            .padding(.horizontal, 13).padding(.vertical, 7)
                            .background((deshab ? Color.secondary : Color.green).opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(deshab ? Color.secondary : Color.green)
                        }
                    }

                    // Barra visual de nivel de humedad respecto al plan
                    VStack(alignment: .leading, spacing: 6) {
                        GeometryReader { geo in
                            let w = geo.size.width
                            let pct = CGFloat(min(max((humActual - 40) / 45, 0), 1))
                            let metaPct = CGFloat(min(max((meta - 40) / 45, 0), 1))
                            ZStack(alignment: .leading) {
                                // Barra base degradada
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(LinearGradient(colors: [.green.opacity(0.35), Color.hogar("amber").opacity(0.4), Color.hogar("red").opacity(0.45)], startPoint: .leading, endPoint: .trailing))
                                    .frame(height: 10)
                                // Línea de meta (apaga) y del techo (enciende)
                                Rectangle()
                                    .fill(Color.green)
                                    .frame(width: 2.5, height: 16)
                                    .offset(x: metaPct * w - 1.25)
                                Rectangle()
                                    .fill(Color.hogar("amber"))
                                    .frame(width: 2.5, height: 16)
                                    .offset(x: CGFloat(min(max((techo - 40) / 45, 0), 1)) * w - 1.25)
                                // Indicador de valor actual
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 14, height: 14)
                                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                                    .overlay(Circle().stroke(Color.blue, lineWidth: 3))
                                    .offset(x: pct * w - 7)
                            }
                        }
                        .frame(height: 16)
                        HStack {
                            Text("40% Confort").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text("Meta \(Int(meta))%").font(.caption2.bold()).foregroundStyle(.green)
                            Text("Techo \(Int(techo))%").font(.caption2.bold()).foregroundStyle(Color.hogar("amber"))
                            Spacer()
                            Text("85% Alta").font(.caption2).foregroundStyle(.secondary)
                        }
                        if let motivo, !motivo.isEmpty {
                            Label("Techo dinámico: \(motivo)", systemImage: "wand.and.stars")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    // potencia en vivo (2026-11-21, pedido del dueño: «una parte sencilla con live watts»): la cifra del enchufe,
                    // qué la explica y la última hora en una línea
                    PotenciaVivaDeshum(watts: pot, enchufe: casa.e(ProgramaDeshum.idEnchufe)?.estado == "on",
                                       historia: (datosPotencia ?? []).filter { $0.t > Date().addingTimeInterval(-3600) })

                    // Grilla de métricas de hoy y del mes
                    GrillaFichas {   // 0.78: fichas horizontales, 2 por fila
                        boton(.horas) { metricaMini("Compresor", String(format: "%.1f h", horas), "mdi:clock-outline", .blue) }
                        boton(.ciclos) { metricaMini("Ciclos", "\(ciclos)", "mdi:sync", .purple) }
                        boton(.extraccion) { metricaMini("Extracción", extr.map { String(format: "%.1f L", $0) } ?? "–", "mdi:water", .teal) }
                        boton(.consumo) { metricaMini("Mes", String(format: "%.1f kWh", kwhMes), "mdi:lightning-bolt", .orange) }
                    }
                    // costos en pesos (hoy, mes y proyecciones): tocar abre el detalle por hora/día/mes/año
                    Button { detalle = .costo } label: { DeshumDetalle(metrica: .costo, compacto: true) }.buttonStyle(.tocable)
                }
            }

            // MARK: Gráfico de Correlación
            Tarjeta(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Correlación con el plan").font(.subheadline.bold())
                            if let s = seleccion, let datosH = datosHumedad {
                                let pH = datosH.min(by: { abs($0.t.timeIntervalSince(s)) < abs($1.t.timeIntervalSince(s)) })
                                let pP = datosPotencia?.min(by: { abs($0.t.timeIntervalSince(s)) < abs($1.t.timeIntervalSince(s)) })
                                let actS = (pP?.v ?? 0) > 20
                                HStack(spacing: 5) {
                                    Pildora(texto: s.formatted(.dateTime.weekday(.abbreviated).hour().minute()), color: .secondary).fixedSize()
                                    Pildora(texto: "\(Fmt.num(pH?.v)) %", color: .cyan).fixedSize()
                                    Pildora(texto: actS ? "Activo" : "En espera", color: actS ? Color.hogar("green") : .secondary).fixedSize()
                                }
                            } else {
                                Text("Humedad vs encendido del equipo").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        SelectorVidrio(opciones: [(1, "Hoy"), (7, "Semana")], seleccion: $dias)
                        .frame(width: 140)
                    }

                    if let datosH = datosHumedad, !datosH.isEmpty {
                        let vals = datosH.map(\.v) + [meta]
                        let yMin = max(40.0, ((vals.min() ?? 50.0) - 4.0).rounded(.down))
                        let yMax = min(95.0, ((vals.max() ?? 75.0) + 4.0).rounded(.up))

                        Chart {
                            // Bloques de funcionamiento del deshumidificador (franja sombreada tenue de fondo)
                            if let datosP = datosPotencia {
                                ForEach(datosP) { p in
                                    AreaMark(
                                        x: .value("Hora", p.t),
                                        yStart: .value("Piso", yMin),
                                        yEnd: .value("Techo", p.v > 20 ? (meta + 2.0) : yMin)
                                    )
                                    .interpolationMethod(.stepEnd)
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [Color.purple.opacity(0.35), Color.purple.opacity(0.08)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                }
                            }

                            // Línea de meta constante (63%)
                            RuleMark(y: .value("Meta", meta))
                                .foregroundStyle(Color.green)
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                                .annotation(position: .top, alignment: .trailing) {
                                    Text("Meta \(Int(meta))%").font(.caption2.bold()).foregroundStyle(.green).padding(.trailing, 4)
                                }

                            // Curva de humedad
                            ForEach(datosH) { p in
                                LineMark(
                                    x: .value("Hora", p.t),
                                    y: .value("Humedad", p.v)
                                )
                                .interpolationMethod(.monotone)
                                .foregroundStyle(Color.cyan)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            }

                            // Cursor de selección al tocar
                            if let seleccion {
                                RuleMark(x: .value("Hora", seleccion))
                                    .foregroundStyle(Color.secondary.opacity(0.6))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            }
                        }
                        .chartXSelection(value: $seleccion)
                        .chartYScale(domain: yMin...yMax)
                        .chartXAxis {
                            AxisMarks(values: .stride(by: dias == 1 ? .hour : .day, count: dias == 1 ? 6 : 1)) { _ in
                                AxisGridLine()
                                AxisValueLabel(format: dias == 1 ? .dateTime.hour() : .dateTime.weekday(.abbreviated))
                            }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { v in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let d = v.as(Double.self) {
                                        Text("\(Int(d))%").font(.caption2)
                                    }
                                }
                            }
                        }
                        .frame(height: 220)

                        // Leyenda interactiva abajo
                        HStack(spacing: 16) {
                            HStack(spacing: 6) {
                                Capsule().fill(Color.cyan).frame(width: 14, height: 4)
                                Text("Humedad").font(.caption).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 6) {
                                Rectangle().fill(Color.green).frame(width: 14, height: 2)
                                Text("Meta (\(Int(meta))%)").font(.caption).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2).fill(Color.purple.opacity(0.5)).frame(width: 14, height: 10)
                                Text("Deshumidificando").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 4)
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
            }
        }
        .task { await casa.suscribirExtra(["sensor.deshumificador_techo", idHum, idPot, ProgramaDeshum.idEnchufe, idExtraccion, idHoras, idCiclos,
                                           "sensor.tasa_extraccion_deshumificador", BloqueoFugaDeshum.idBloqueo, BloqueoFugaDeshum.idFuga]
                                          + ProgramaDeshum.ids) }
        .sheet(item: $detalle) { m in
            NavigationStack { DeshumDetalle(metrica: m).toolbar { Button("Listo") { detalle = nil } } }
                .environment(casa)
        }
        .task {   // DEBUG / simulador: HOGAR_RESUMEN=deshum-<métrica> abre ese detalle (horas, ciclos, extraccion, consumo, costo)
            if let k = ProcessInfo.processInfo.environment["HOGAR_RESUMEN"], k.hasPrefix("deshum-"),
               let m = MetricaDeshum(rawValue: String(k.dropFirst(7))) {
                try? await Task.sleep(for: .seconds(3)); detalle = m
            }
        }
        .task(id: "\(dias)-\(casa.fase == .conectada)") {
            guard casa.fase == .conectada else { return }
            await cargarDatos()
        }
    }

    private func boton<V: View>(_ m: MetricaDeshum, @ViewBuilder _ v: () -> V) -> some View {
        Button { detalle = m } label: { v() }.buttonStyle(.tocable)
    }

    private func metricaMini(_ titulo: String, _ valor: String, _ icono: String, _ color: Color) -> some View {
        Ficha(icono: icono, valor: valor, etiqueta: titulo, color: color)   // 0.78: el formato de fichas de toda la app
    }

    private func cargarDatos() async {
        let desde = Date().addingTimeInterval(-86400 * Double(dias))
        let periodo = dias == 1 ? "5minute" : "hour"
        let res = await casa.estadisticas([idHum, idPot], desde: desde, periodo: periodo, tipo: "mean")
        datosHumedad = res[idHum]?.filter { (30...95).contains($0.v) }
        datosPotencia = res[idPot]
    }
}

/// Fila nativa para el Deshumidificador en la pestaña «Equipos».
struct DeshumidificadorEquipoCard: View {
    @Environment(Casa.self) private var casa
    let entidad: String

    var body: some View {
        let e = casa.e(entidad)
        let on = e?.estado == "on"
        let pot = casa.e("sensor.deshumificador_power")?.numero ?? 0
        let estadoDh = EstadoDeshum.de(casa, entidad, "binary_sensor.deshumificador_secando")
        let hum = casa.e("sensor.humedad_promedio_humedas")?.numero ?? e?.num("current_humidity")
        let meta = e?.num("humidity") ?? 63
        let deshab = ProgramaDeshum.actual(casa) == .deshabilitado

        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Icono(nombre: "mdi:air-humidifier", tam: 22)
                        .foregroundStyle(on ? Color.hogar("blue") : .secondary)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Deshumidificador").font(.subheadline.weight(.semibold))
                        Text(deshab ? "Deshabilitado" : on ? "Sistema activo" : "Sistema apagado")
                            .font(.caption).foregroundStyle(on ? Color.hogar("blue") : .secondary)
                    }
                    Spacer()
                    // con el programa «Deshabilitado» HA revierte cualquier encendido: se cambia el programa, no esto
                    Toggle("", isOn: Binding(get: { on }, set: { _ in casa.alternar(entidad) }))
                        .labelsHidden()
                        .disabled(e?.disponible != true || deshab)
                }
                ProgramaDeshumCard(compacto: true)

                if on {
                    HStack(spacing: 6) {
                        Icono(nombre: "mdi:water-minus", tam: 13).foregroundStyle(estadoDh.color)
                        Text(estadoDh == .secando ? "Compresor funcionando · \(Int(pot)) W" : "Compresor parado")
                            .font(.caption.weight(estadoDh == .secando ? .bold : .regular)).foregroundStyle(estadoDh.color)
                        Spacer()
                    }
                }

                MotivoDeshum()
                ImpulsoDeshum()
                BloqueoFugaDeshum(compacto: true)
                if let hum {
                    HStack {
                        Text("Humedad actual: \(Fmt.num(hum))%").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text("Meta: \(Int(meta))%").font(.caption.bold()).foregroundStyle(.green)
                    }
                    .padding(.top, 2)
                }
            }
        }
        .menuEntidad(entidad)
        .task { await casa.suscribirExtra([BloqueoFugaDeshum.idBloqueo, BloqueoFugaDeshum.idFuga] + ProgramaDeshum.ids) }
    }
}

/// Programa del deshumidificador de Marbella (2026-11-21, pedido del dueño): lo define cómo está conectado el agua, no quién
/// está en casa, y se cambia a mano. HA ajusta el control (`input_select.deshumificador_programa`, ver
/// ha_automations/marbella-deshumidificador.md §6).
enum ProgramaDeshum: String, CaseIterable, Identifiable {
    case desague = "Desagüe continuo", deposito = "Depósito (Antonia)", deshabilitado = "Deshabilitado"
    var id: String { rawValue }
    static let idPrograma = "input_select.deshumificador_programa"
    static let idDeposito = "binary_sensor.deshumificador_deposito_lleno"
    static let idPausa = "binary_sensor.deshumificador_pausa_ventana"
    static let idMotivo = "sensor.deshumificador_motivo"
    static let idImpulso = "input_boolean.deshumificador_impulso"
    static let idEnchufe = "switch.smart_switch"
    static let ids = [idPrograma, idDeposito, idPausa, idMotivo, idImpulso]
    var corto: String { switch self { case .desague: "Desagüe"; case .deposito: "Depósito"; case .deshabilitado: "Deshabilitado" } }
    var descripcion: String {
        switch self {
        case .desague: "En el hall con la manguera. Controla la pieza más húmeda (Antonia o Visitas) y avisa si el compresor no parte."
        case .deposito: "En la pieza de Antonia con el depósito de 6 L. Controla solo esa pieza, se pausa con su ventana o la del baño abierta y avisa cuando hay que vaciarlo."
        case .deshabilitado: "Apagado: sin control de humedad ni avisos de depósito. La protección por fuga sigue activa."
        }
    }
    @MainActor static func actual(_ casa: Casa) -> ProgramaDeshum? { casa.e(idPrograma).flatMap { ProgramaDeshum(rawValue: $0.estado) } }
}

/// Impulso manual (2026-11-21, pedido del dueño: «si está pegado en 67 % y quiero que baje, lo pueda lanzar»): seca ahora hasta
/// la meta aunque no llegue al techo y vuelve solo a lo normal (`input_boolean.deshumificador_impulso`, automatización
/// «Impulso» de ha_automations/marbella_deshumidificador_apply.py). Solo aparece si sirve: sobre la meta y con el compresor parado.
struct ImpulsoDeshum: View {
    @Environment(Casa.self) private var casa
    @State private var enviado = false
    var body: some View {
        let activo = casa.e(ProgramaDeshum.idImpulso)?.estado == "on"
        let meta = casa.e("humidifier.deshumificador_marbella")?.num("humidity")
        let hum = casa.e("sensor.humedad_promedio_humedas")?.numero
        let clave = casa.e(ProgramaDeshum.idMotivo)?.texto("clave") ?? ""
        let sirve = ["espera", "noche"].contains(clave) && (hum ?? 0) > (meta ?? 100)
        Group {
            if activo || sirve, let meta, casa.e(ProgramaDeshum.idImpulso) != nil {
                Button {
                    enviado = true
                    casa.servicio("input_boolean", activo ? "turn_off" : "turn_on", entidad: ProgramaDeshum.idImpulso)
                    Task { try? await Task.sleep(for: .seconds(6)); enviado = false }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: activo ? "stop.fill" : "bolt.fill")
                        Text(activo ? "Detener impulso" : "Impulso · secar hasta \(Int(meta)) %")
                        Spacer(minLength: 0)
                        if enviado { ProgressView().controlSize(.mini) }
                    }
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                }
                .botonVidrio().tint(activo ? .secondary : Color.hogar("blue"))
                .disabled(enviado)
            }
        }
        .onChange(of: activo) { _, _ in enviado = false }
    }
}

/// Potencia del deshumidificador en vivo: watts grandes, qué los explica (compresor ~530–590 W; al partir ~55 W solo el
/// ventilador; enchufe apagado = 0) y la última hora como línea escalonada con el valor de ahora al final.
struct PotenciaVivaDeshum: View {
    let watts: Double
    let enchufe: Bool
    let historia: [Casa.Punto]
    var body: some View {
        let (texto, color): (String, Color) = !enchufe ? ("Enchufe apagado", .secondary)
            : watts > 100 ? ("Compresor", Color.hogar("blue"))
            : watts > 20 ? ("Ventilador · partiendo", Color.hogar("teal"))
            : ("Enchufe encendido · sin consumo", Color.hogar("amber"))
        let puntos = historia.map { ($0.t, $0.v) } + [(Date(), watts)]
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Image(systemName: "bolt.fill").font(.caption).foregroundStyle(color)
                    Text("\(Int(watts.rounded()))").font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit().contentTransition(.numericText()).animation(.default, value: watts)
                    Text("W").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                Text(texto).font(.caption).foregroundStyle(color).lineLimit(1)
            }
            .fixedSize()
            Chart {
                ForEach(Array(puntos.enumerated()), id: \.offset) { _, p in
                    AreaMark(x: .value("Hora", p.0), y: .value("W", p.1))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Hora", p.0), y: .value("W", p.1))
                        .interpolationMethod(.stepEnd).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            .chartXScale(domain: Date().addingTimeInterval(-3600)...Date())
            .chartYScale(domain: 0...max(650, (puntos.map(\.1).max() ?? 0) * 1.1))
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .frame(height: 40)
            .overlay(alignment: .bottomTrailing) { Text("última hora").font(.caption2).foregroundStyle(.tertiary).offset(y: 12) }
        }
        .padding(.bottom, 6)
    }
}

/// La frase de HA que explica el estado: secando, en espera (a cuánto parte), pausa por ventana, depósito lleno, de noche…
struct MotivoDeshum: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        if let e = casa.e(ProgramaDeshum.idMotivo), e.disponible, !e.estado.isEmpty {
            let (icono, color) = Self.estilo(e.texto("clave") ?? "")
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: icono).font(.subheadline).foregroundStyle(color).frame(width: 20)
                Text(e.estado).font(.subheadline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
    static func estilo(_ clave: String) -> (String, Color) {
        switch clave {
        case "bloqueo": ("drop.triangle.fill", Color.hogar("red"))
        case "deposito": ("cup.and.saucer.fill", Color.hogar("amber"))
        case "pausa": ("window.vertical.open", Color.hogar("teal"))
        case "secando", "partiendo": ("humidity.fill", Color.hogar("blue"))
        case "impulso": ("bolt.fill", Color.hogar("blue"))
        case "noche": ("moon.fill", Color.secondary)
        case "deshabilitado", "apagado": ("power", Color.secondary)
        default: ("clock", Color.hogar("teal"))
        }
    }
}

/// Selector del programa + avisos del momento (depósito lleno, pausa por ventana). «Deshabilitado» pide confirmación.
struct ProgramaDeshumCard: View {
    @Environment(Casa.self) private var casa
    var compacto = false
    @State private var confirmar = false
    @State private var pendiente: ProgramaDeshum?

    var body: some View {
        let actual = ProgramaDeshum.actual(casa)
        let contenido = VStack(alignment: .leading, spacing: 10) {
            if !compacto {
                HStack {
                    Label("Programa", systemImage: "drop.halffull").font(.subheadline.bold())
                    Spacer()
                    if pendiente != nil { ProgressView().controlSize(.small) }
                    // qué hace cada programa, en la ⓘ (2026-11-21, system-wide)
                    InfoBoton(texto: ProgramaDeshum.allCases.map { "**\($0.corto):** \($0.descripcion)" }.joined(separator: "\n\n"),
                              titulo: "Programas")
                }
            }
            SelectorVidrio(opciones: ProgramaDeshum.allCases.map { ($0, $0.corto) }, seleccion: Binding(get: { pendiente ?? actual ?? .desague }, set: elegir))
            .disabled(actual == nil)
            // el estado del momento (depósito lleno, pausa por ventana…) lo dice MotivoDeshum, arriba del detalle
        }
        Group {
            if compacto { contenido } else { Tarjeta(padding: 16) { contenido } }
        }
        .alert("¿Deshabilitar el deshumidificador?", isPresented: $confirmar) {
            Button("Deshabilitar", role: .destructive) { aplicar(.deshabilitado) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Queda apagado: sin control de humedad ni avisos de depósito hasta que elijas otro programa. La protección por fuga sigue activa.")
        }
        .onChange(of: actual) { _, _ in pendiente = nil }
    }

    private func elegir(_ p: ProgramaDeshum) {
        guard p != (pendiente ?? ProgramaDeshum.actual(casa)) else { return }
        if p == .deshabilitado { confirmar = true } else { aplicar(p) }
    }

    private func aplicar(_ p: ProgramaDeshum) {
        pendiente = p
        casa.servicio("input_select", "select_option", entidad: ProgramaDeshum.idPrograma, datos: ["option": p.rawValue])
        Task { try? await Task.sleep(for: .seconds(8)); pendiente = nil }   // sin respuesta de HA, vuelve a lo real
    }
}

/// Bloqueo por fuga (2026-11-21, pedido del dueño: el sensor de agua bloqueó el equipo de madrugada y no había cómo
/// rearmarlo desde el teléfono). Solo aparece con el bloqueo activo. «Rearmar» manda la misma acción que el botón del push
/// (`script.hogar_app_accion` → `REARMAR_DESHUMIFICADOR`): HA rearma solo si el sensor ya está seco y responde con un aviso.
struct BloqueoFugaDeshum: View {
    @Environment(Casa.self) private var casa
    var compacto = false
    @State private var enviado = false
    static let idBloqueo = "input_boolean.deshumificador_bloqueado_por_fuga"
    static let idFuga = "binary_sensor.hall_acceso_deshumificador_moisture"

    var body: some View {
        let bloqueado = casa.e(Self.idBloqueo)?.estado == "on"
        let mojado = casa.e(Self.idFuga)?.estado == "on"
        Group {
            if bloqueado {
                let contenido = VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "drop.triangle.fill").font(.title3).foregroundStyle(Color.hogar("red"))
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 2) {
                                Text("Bloqueado por fuga").font(.subheadline.bold())
                                InfoBoton(texto: mojado ? "El sensor junto al equipo sigue detectando agua. Sécalo antes de rearmar."
                                                        : "El sensor detectó agua y apagó el equipo. Ya está seco: revisa el estanque y la manguera y rearma.")
                            }
                            Pildora(texto: mojado ? "Sigue mojado" : "Seco · listo para rearmar", color: mojado ? Color.hogar("red") : Color.hogar("green")).fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                    Button {
                        enviado = true
                        casa.servicio("script", "hogar_app_accion", datos: ["action": "REARMAR_DESHUMIFICADOR"])
                    } label: {
                        Label(enviado ? "Rearmando…" : "Rearmar", systemImage: "arrow.clockwise")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .botonVidrio(true).tint(Color.hogar("red"))
                    .disabled(mojado || enviado)
                }
                if compacto {
                    contenido.padding(12).background(Color.hogar("red").opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    Tarjeta(padding: 16) { contenido }
                }
            }
        }
        .onChange(of: bloqueado) { _, b in if !b { enviado = false } }
        // ojo: sin bloqueo esta vista queda vacía y su .task no corre; la suscripción la hacen las vistas que la contienen
    }
}

/// Sistema activo ≠ secando (2026-11-14): el sistema vigila la humedad (`humidifier` on) y el compresor funciona solo a
/// ratos (`binary_sensor.deshumificador_secando`, > 20 W). Sin el binary_sensor, la potencia.
@MainActor enum EstadoDeshum {
    case apagado, espera, secando
    static func de(_ casa: Casa, _ humidifier: String?, _ secando: String?) -> EstadoDeshum {
        guard let h = humidifier, casa.e(h)?.estado == "on" else { return .apagado }
        if let s = secando, let e = casa.e(s), e.disponible { return e.estado == "on" ? .secando : .espera }
        return (casa.e("sensor.deshumificador_power")?.numero ?? 0) > 20 ? .secando : .espera
    }
    var texto: String { switch self { case .apagado: "Apagado"; case .espera: "En espera"; case .secando: "Secando" } }
    var color: Color { switch self { case .apagado: .secondary; case .espera: Color.hogar("blue").opacity(0.7); case .secando: Color.hogar("blue") } }
}
