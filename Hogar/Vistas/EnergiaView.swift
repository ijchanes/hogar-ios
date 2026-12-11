import SwiftUI
import Charts

struct EnergiaView: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EstadoConexion()
                    if let en = casa.manifiesto?.energia {
                        Tarifa(entidad: en.tarifa)
                        Distribucion(energia: en)
                        GraficoPotencia(entidad: en.total)
                        if casa.manifiesto?.ahora?.wallbox != nil {
                            NavigationLink { ScrollView { WallboxPanel().padding() }.navigationTitle("Wallbox") } label: {
                                FilaWallbox()
                            }
                            .buttonStyle(.tocable)
                        }
                        ConsumoPorPieza()
                        if let k = en.red_kwh { ConsumoDiario(entidad: k) }
                    }
                }
                .padding()
            }
            .refreshable { await casa.recargar() }
            .navigationTitle("Energía")
        }
    }
}

// MARK: tarifa — franja de 24 h por tramo con el marcador «ahora»
// Compacta (2026-10-23, pedido del dueño: «muy grotesca y grande, más elegante y pequeña»): una línea con punto de color,
// tramo, cuenta regresiva y precio; debajo una barra fina con las horas de cambio. Igual que hogar-tarifa del web.

struct Tarifa: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    static let colores = ["Noche": Color(red: 0.37, green: 0.36, blue: 0.90), "Valle": Color(red: 1, green: 0.62, blue: 0.04),
                          "Punta": Color(red: 1, green: 0.22, blue: 0.37), "Única": Color(red: 0.04, green: 0.52, blue: 1)]
    static func nombre(_ b: String) -> String { b == "Valle" ? "Día" : b }

    var body: some View {
        if let e = casa.e(entidad) {
            let hoy = (e.attrs["hoy"] as? [String]) ?? []
            let color = Self.colores[e.estado] ?? .gray
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                let cal = Calendar.current
                let h = Double(cal.component(.hour, from: ctx.date)) + Double(cal.component(.minute, from: ctx.date)) / 60
                Tarjeta(padding: 12) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 7) {
                            Circle().fill(color).frame(width: 8, height: 8)
                                .background(Circle().fill(color.opacity(0.22)).frame(width: 14, height: 14))
                            Text(Self.nombre(e.estado)).font(.subheadline.weight(.semibold))
                            Text("· " + falta(e, ahora: ctx.date)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 4)
                            (Text("$\(Fmt.num(e.num("precio")))").font(.subheadline.weight(.semibold)).foregroundStyle(color)
                             + Text("/kWh").font(.caption2).foregroundStyle(.secondary))
                                .monospacedDigit()
                        }
                        if !hoy.isEmpty { Franja(hoy: hoy, actual: e.estado, hora: h) }
                    }
                }
            }
        }
    }

    private func falta(_ e: Entidad, ahora: Date) -> String {
        guard let s = e.texto("proximo_cambio"), let t = ISO8601DateFormatter.conFraccion(s) else { return e.texto("tarifa") ?? "" }
        let m = max(0, Int(t.timeIntervalSince(ahora) / 60))
        return "\(Self.nombre(e.texto("proximo_bloque") ?? "")) en \(m >= 60 ? "\(m / 60) h " : "")\(m % 60) min"
    }
}

private struct Franja: View {
    let hoy: [String]
    let actual: String
    let hora: Double

    var body: some View {
        // tramos contiguos → segmentos con su hora de inicio
        let seg = hoy.enumerated().reduce(into: [(b: String, h: Int, n: Int)]()) { acc, x in
            if let u = acc.last, u.b == x.element { acc[acc.count - 1].n += 1 } else { acc.append((x.element, x.offset, 1)) }
        }
        GeometryReader { g in
            let w = g.size.width
            let hueco = 2.0
            let util = w - hueco * Double(max(0, seg.count - 1))
            ZStack(alignment: .topLeading) {
                HStack(spacing: hueco) {
                    ForEach(Array(seg.enumerated()), id: \.offset) { _, s in
                        let activo = s.b == actual && Int(hora) >= s.h && Int(hora) < s.h + s.n
                        Capsule()
                            .fill((Tarifa.colores[s.b] ?? .gray).opacity(activo ? 1 : 0.3))
                            .frame(width: util * Double(s.n) / Double(max(1, hoy.count)), height: 6)
                            .overlay(alignment: .topLeading) {
                                if s.h > 0 {
                                    Text(String(format: "%02d", s.h)).font(.system(size: 9)).monospacedDigit()
                                        .foregroundStyle(.secondary).offset(y: 9)
                                }
                            }
                    }
                }
                // marcador «ahora»
                Capsule().fill(.primary).frame(width: 2, height: 14).offset(x: w * hora / 24 - 1, y: -4)
            }
        }
        .frame(height: 20)
    }
}

extension ISO8601DateFormatter {
    static func conFraccion(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

// MARK: distribución — En vivo (W) | Hoy (kWh); Always On aparte con sus componentes

struct Distribucion: View {
    @Environment(Casa.self) private var casa
    let energia: Manifiesto.Energia
    @State private var hoy = false
    @State private var kwh: [String: Double] = [:]
    @State private var cargado: Date?

    var body: some View {
        let val: (Manifiesto.Energia.Item) -> Double = { x in
            hoy ? x.k.reduce(0) { $0 + (kwh[$1] ?? 0) } : x.e.reduce(0) { $0 + max(0, casa.e($1)?.numero ?? 0) }
        }
        // «Hoy»: kWh y su costo (≈ al precio de ahora; el detalle exacto por tarifa horaria está en el detalle de cada equipo)
        let precio = casa.e("sensor.costo_kwh_tarifa_variable")?.numero
        let u: (Double) -> String = { v in
            guard hoy else { return Fmt.watts(v) }
            return Fmt.kwh(v) + (precio.map { " · ≈$" + Fmt.num((v * $0).rounded(), 0) } ?? "")
        }
        let hijos = energia.always.map { ($0, val($0)) }.sorted { $0.1 > $1.1 }
        let siempre = hijos.reduce(0) { $0 + $1.1 }
        let filas = energia.items.map { ($0, val($0)) }.filter { $0.1 >= (hoy ? 0.005 : 1) }.sorted { $0.1 > $1.1 }
        let total = max(0, casa.e(hoy ? energia.total_hoy : energia.total)?.numero ?? 0)
        let medido = siempre + filas.reduce(0) { $0 + $1.1 }
        let tope = max(total, medido, hoy ? 0.01 : 1)
        let pct: (Double) -> String = { "\(Int(($0 / tope * 100).rounded())) %" }

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                // 0.82: el encabezado de sección de toda la app (ícono gris + título)
                Icono(nombre: "mdi:chart-donut", tam: 17).foregroundStyle(.secondary)
                Text("Distribución").font(.title3.weight(.semibold))
                Spacer()
                SelectorVidrio(opciones: [(false, "En vivo"), (true, "Hoy")], seleccion: $hoy).frame(width: 170)
            }
            .padding(.horizontal, 4)
            if total > 0 {
                HStack(spacing: 6) {
                    Pildora(texto: "Depto \(u(total))", color: .secondary).fixedSize()
                    Pildora(texto: "\(min(100, Int((medido / total * 100).rounded()))) % identificado", color: Color.hogar("green")).fixedSize()
                }
                .padding(.horizontal, 4)
            }
            if !hijos.isEmpty {
                Tarjeta {
                    VStack(spacing: 12) {
                        BarraValor(nombre: "Always On", texto: "\(u(siempre)) · \(pct(siempre))", fraccion: siempre / tope,
                                   color: .gray, icono: "mdi:power-plug-battery-outline")
                            .fontWeight(.semibold)
                        ForEach(hijos, id: \.0) { x, v in
                            BarraValor(nombre: x.n, texto: "\(u(v)) · \(pct(v))", fraccion: v / tope, color: .hogar(x.c ?? "gray"), icono: x.i)
                                .padding(.leading, 18)
                        }
                    }
                }
            }
            Tarjeta {
                VStack(spacing: 12) {
                    if filas.isEmpty {
                        Text(hoy ? "Sin consumo medido hoy." : "Nada medido consumiendo ahora.").font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(filas, id: \.0) { x, v in
                        BarraValor(nombre: x.n, texto: "\(u(v)) · \(pct(v))", fraccion: v / tope, color: .hogar(x.c ?? "blue"), icono: x.i)
                    }
                }
            }
        }
        .task(id: hoy) {
            guard hoy, cargado.map({ Date().timeIntervalSince($0) > 300 }) ?? true else { return }
            kwh = await casa.cambioDeHoy((energia.always + energia.items).flatMap(\.k))
            cargado = Date()
        }
    }
}

// MARK: potencia de la casa (24 h)

struct GraficoPotencia: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    var titulo = "Potencia del depto"
    @State private var horas = 24
    @State private var puntos: [Casa.Punto]?

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(titulo).font(.subheadline.weight(.semibold))
                    Spacer()
                    SelectorVidrio(opciones: [(1, "Hora"), (24, "Hoy"), (168, "Semana")], seleccion: $horas, compacto: true).frame(width: 195)
                }
                if let puntos, !puntos.isEmpty {
                    Chart(puntos) { p in
                        AreaMark(x: .value("Hora", p.t), y: .value("W", p.v)).foregroundStyle(LinearGradient(colors: [Color.hogar("amber").opacity(0.32), Color.hogar("amber").opacity(0.02)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.monotone)
                        LineMark(x: .value("Hora", p.t), y: .value("W", p.v)).foregroundStyle(Color.hogar("amber")).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).interpolationMethod(.monotone)
                            .interpolationMethod(.monotone)
                    }
                    .chartYAxis { AxisMarks(position: .trailing) { v in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2)); AxisValueLabel { Text(Fmt.watts(v.as(Double.self))) } } }
                    .frame(height: 180)
                } else if puntos != nil {
                    // 2026-12-11: sin datos quedaba girando para siempre (la consulta volvía vacía, p. ej. con HA reconectando)
                    Text("Sin datos todavía").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 180)
                }
            }
        }
        .task(id: "\(horas)-\(casa.fase == .conectada)") {
            guard casa.fase == .conectada else { return }
            puntos = nil
            for intento in 0..<3 {
                let r = await casa.estadisticas([entidad], desde: Date().addingTimeInterval(-Double(horas) * 3600),
                                                periodo: horas <= 24 ? "5minute" : "hour", tipo: "mean")
                if let p = r[entidad], !p.isEmpty { puntos = p; return }
                if intento < 2 { try? await Task.sleep(for: .seconds(2)) }
            }
            puntos = []
        }
    }
}

struct FilaWallbox: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        if let wb = casa.manifiesto?.ahora?.wallbox {
            let w = casa.e(wb.p)?.numero ?? 0
            Tarjeta(padding: 12) {
                HStack(spacing: 12) {
                    Icono(nombre: "mdi:ev-station", tam: 22).foregroundStyle(w > 200 ? Color.hogar("green") : .secondary)
                        .frame(width: 40, height: 40).background((w > 200 ? Color.hogar("green") : .gray).opacity(0.16), in: Circle())
                    VStack(alignment: .leading) {
                        Text("Wallbox").font(.headline)
                        Text(w > 200 ? "Cargando · \(Fmt.watts(w)) · \(WallboxPanel.amperes(casa, wb))" : "Sin cargar")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
    }
}

/// Potencia por habitación (sensor.hogar_potencia_*, zonas de Homey), de mayor a menor.
struct ConsumoPorPieza: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        let l = ((casa.lista(Dinamica.porPieza) as? [[Any]]) ?? []).filter { (($0[safe: 2] as? Double) ?? 0) >= 1 }
        let tope = max(1, l.compactMap { $0[safe: 2] as? Double }.max() ?? 1)
        Group {
            if !l.isEmpty {
                Seccion(titulo: "Por habitación", icono: "mdi:floor-plan") {
                    Tarjeta {
                        VStack(spacing: 12) {
                            ForEach(l.indices, id: \.self) { i in
                                let w = (l[i][safe: 2] as? Double) ?? 0
                                BarraValor(nombre: l[i][safe: 1] as? String ?? "–", texto: Fmt.watts(w), fraccion: w / tope,
                                           color: .hogar(w > 100 ? "amber" : "blue"), icono: l[i][safe: 3] as? String)
                            }
                        }
                    }
                }
            }
        }
        .task { await casa.suscribirPlantilla(Dinamica.porPieza) }
    }
}

/// kWh por día de los últimos 14 días (estadística del empalme).
struct ConsumoDiario: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    @State private var dias: [Casa.Punto]?

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 8) {
                Text("Consumo por día (14 d)").font(.subheadline.weight(.semibold))
                if let dias {
                    Chart(dias) { BarMark(x: .value("Día", $0.t, unit: .day), y: .value("kWh", $0.v)).foregroundStyle(Color.hogar("blue").gradient).cornerRadius(4) }
                        .frame(height: 170)
                    let total = dias.map(\.v).reduce(0, +)
                    Text("Total \(Fmt.kwh(total)) · promedio \(Fmt.kwh(total / Double(max(1, dias.count))))/día")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 170)
                }
            }
        }
        .task {
            let r = await casa.estadisticas([entidad], desde: Calendar.current.startOfDay(for: Date()).addingTimeInterval(-13 * 86400),
                                            periodo: "day", tipo: "change")
            dias = r[entidad] ?? []
        }
    }
}

/// Pestaña Energía (2026-10-22): selector [Depto | Total | Wallbox | Infra]. Depto = la vista «energia» del Hogar
/// (consumo neto del depto: canal propio, sin wallbox ni bodega); Total = Energía+ (empalme, bodega, análisis), y
/// Wallbox / Infraestructura sus subvistas (2026-10-23, pedido del dueño: «total + wallbox es muy largo, divide en tabs»).
struct EnergiaTab: View {
    @Environment(Casa.self) private var casa
    @AppStorage("energia.vista") private var vista = "energia"
    /// 1.8.0: Día · Mes · Año, el mismo para las cinco pestañas (se recuerda)
    @AppStorage("energia.lapso") private var lapso = "mes"
    /// 1.24.0: 0 = periodo actual, -1 = anterior (ayer / mes anterior / año anterior), …
    @AppStorage("energia.desfase") private var desfase = 0
    /// los datos de Consumos, una carga para las cinco pestañas (1.2.0)
    @State private var datos = ConsumosDatos()
    /// DEBUG (capturas/QA): HOGAR_DET=respaldo:<flujo|uso|equipo> abre la pantalla del respaldo
    @State private var flujoHoja = (ProcessInfo.processInfo.environment["HOGAR_DET"] ?? "").hasPrefix("flujo")
    @State private var abrirRespaldo = (ProcessInfo.processInfo.environment["HOGAR_DET"] ?? "").hasPrefix("respaldo")
    /// DEBUG (capturas/QA): HOGAR_DET=tablero abre los tableros
    @State private var abrirTablero = (ProcessInfo.processInfo.environment["HOGAR_DET"] ?? "").hasPrefix("tablero")
    @ViewBuilder private var pantallaAhora: some View {
        if casa.manifiesto?.respaldo != nil { RespaldoPantalla() } else { FlujoPantalla() }
    }

    var body: some View {
        // 1.8.1 (pedido del dueño: «por orden natural Depto, Wallbox, Total, Consumos»), Infra al final
        let orden = ["energia", "energia-plus-wallbox", "energia-plus", "consumos", "energia-plus-infra"]
        // 1.25.0 (pedido del dueño: «no me gusta el layout de los tabs… mantener un layout común»): las mismas cinco pestañas en
        // los dos sitios; el respaldo (Marbella) entra por su tarjeta arriba del Depto y abre su pantalla (Flujo · Uso · Equipo)
        let ps = ([("energia", "Depto"), ("consumos", "Consumos")] + VistaGenerica.energiaPlus)
            .sorted { (orden.firstIndex(of: $0.0) ?? 99) < (orden.firstIndex(of: $1.0) ?? 99) }
        let nativo = casa.manifiesto?.energia2 != nil && casa.manifiesto?.consumos != nil
        let hay = ps.filter { p in
            switch p.0 {
            case "consumos": return casa.manifiesto?.consumos != nil
            case "energia": return true
            // 1.48.0 (dueño: «los sitios espejados en lo que es igual»): Marbella también, con el VIARIS por conectar
            case "energia-plus-wallbox": return nativo ? (casa.manifiesto?.energia2?.costo_wallbox != nil || casa.manifiesto?.ahora?.cargador_previo != nil)
                                                       : casa.vistas[p.0] != nil
            default: return nativo || casa.vistas[p.0] != nil
            }
        }
        let actual = hay.contains { $0.0 == vista } ? vista : (hay.first?.0 ?? "energia")
        let selector = hay.count > 1 ? AnyView(SelectorVidrio(opciones: hay, seleccion: $vista)) : nil
        Group {
            if nativo || actual == "consumos" {
                // 1.2.0 (pedido del dueño: «toda la sección Energía en el idioma de Consumos»): las cinco pestañas nativas
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        // 1.26.4 (pedido del dueño): «Ahora» fija bajo el título, arriba de las pestañas, en todas (Marbella → Respaldo;
                        // Terralta → Flujo)
                        if casa.manifiesto?.respaldo != nil {
                            NavigationLink { pantallaAhora } label: { AhoraTarjeta() }.buttonStyle(.tocable)
                        } else if casa.manifiesto?.energia2 != nil {
                            // 1.27.2 (dueño: «Flujo se ve poco terminado; podría ser solo una vista flotante y no una sección»)
                            Button { flujoHoja = true } label: { AhoraTarjeta() }.buttonStyle(.tocable)
                        }
                        // 1.50.0 (dueño: «tablero eléctrico en vivo»): todos los tableros de la casa, riel por riel
                        if casa.manifiesto?.tablero != nil {
                            Button { abrirTablero = true } label: { TableroTarjeta() }.buttonStyle(.tocable)
                                .navigationDestination(isPresented: $abrirTablero) { TableroVista() }
                        }
                        if let selector { selector }
                        // 1.8.1 (pedido del dueño: «quedó algo grande»): compacto y centrado, subordinado a las pestañas
                        // 1.24.0: navegador de periodos anteriores (◀ Noviembre 2026 ▶) para todas las vistas de Energía
                        if true {   // (antes: sin selector de periodo en Respaldo; 1.25.0 el respaldo salió de las pestañas)
                            let l = Lapso(rawValue: lapso) ?? .mes
                            VStack(spacing: 8) {
                                SelectorVidrio(opciones: Lapso.opciones, seleccion: $lapso, compacto: true)
                                    .frame(width: 186)
                                NavegadorPeriodo(lapso: l, desfase: $desfase, minDesfase: l.minDesfase(datos))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        switch actual {
                        case "consumos": ConsumosView(compartidos: datos)
                        case "energia-plus": TotalVista(datos: datos)
                        case "energia-plus-wallbox": WallboxVista(datos: datos)
                        case "energia-plus-infra": InfraVista(datos: datos)
                        default:
                            // 1.25.0: el respaldo (Marbella) entra por aquí: tarjeta viva → pantalla Respaldo (Flujo · Uso · Equipo)
                            DeptoVista(datos: datos)
                        }
                    }
                    .padding(16)
                    .animation(.snappy, value: actual)
                }
                .background(Color(uiColor: .systemGroupedBackground))
                // DEBUG (capturas): HOGAR_ABAJO=1 abre la vista desplazada al final
                .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" ? .bottom : .top)
                .refreshable {
                    if let c = casa.manifiesto?.consumos { datos.cargado = false; await datos.cargar(casa, c) }
                }
                .navigationTitle("Energía")
                .navigationDestination(isPresented: $abrirRespaldo) { pantallaAhora }
                .sheet(isPresented: $flujoHoja) { FlujoHoja().environment(casa) }
                .task(id: "\(casa.sitio)|\(casa.fase == .conectada)") {
                    guard casa.fase == .conectada, let c = casa.manifiesto?.consumos,
                          !datos.cargado || datos.sitio != "\(casa.sitio)" else { return }
                    await datos.cargar(casa, c)
                }
            }
            else if casa.vistas[actual] != nil { VistaGenerica(clave: actual, cabeza: selector, conPestanas: false, titulo: "Energía", heroe: true).id(actual) }
            else { EnergiaView() }
        }
        .onChange(of: lapso) { _, _ in desfase = 0 }
        .onAppear {   // DEBUG (capturas): HOGAR_DET=energia:<vista> abre esa pestaña (consumos, energia-plus…)
            if let d = ProcessInfo.processInfo.environment["HOGAR_DET"], d.hasPrefix("energia:") { vista = String(d.dropFirst(8)) }
        }
    }
}
