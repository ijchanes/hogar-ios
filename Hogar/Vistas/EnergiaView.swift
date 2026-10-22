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
                            .buttonStyle(.plain)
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

// MARK: tarifa — franja de 24 h por tramo con el marcador «ahora» animado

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
                Tarjeta {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Icono(nombre: e.texto("icon") ?? "mdi:transmission-tower", tam: 22)
                                .foregroundStyle(color).frame(width: 40, height: 40)
                                .background(color.opacity(0.18), in: Circle())
                                .symbolEffect(.pulse)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ahora: \(Self.nombre(e.estado))").font(.headline)
                                Text(falta(e, ahora: ctx.date)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("$\(Fmt.num(e.num("precio")))").font(.title2.bold()).foregroundStyle(color)
                            + Text(" /kWh").font(.caption).foregroundStyle(.secondary)
                        }
                        if !hoy.isEmpty { Franja(hoy: hoy, actual: e.estado, hora: h) }
                    }
                    .padding(.bottom, 10)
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
    @State private var brillo = false

    var body: some View {
        // tramos contiguos → segmentos con su hora de inicio
        let seg = hoy.enumerated().reduce(into: [(b: String, h: Int, n: Int)]()) { acc, x in
            if let u = acc.last, u.b == x.element { acc[acc.count - 1].n += 1 } else { acc.append((x.element, x.offset, 1)) }
        }
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(Array(seg.enumerated()), id: \.offset) { _, s in
                        let activo = s.b == actual && Int(hora) >= s.h && Int(hora) < s.h + s.n
                        Rectangle()
                            .fill((Tarifa.colores[s.b] ?? .gray).opacity(activo ? 1 : 0.38))
                            .overlay {
                                if activo {
                                    LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                                        .offset(x: brillo ? w : -w)
                                }
                            }
                            .clipped()
                            .frame(width: w * Double(s.n) / Double(max(1, hoy.count)))
                            .overlay(alignment: .bottomLeading) {
                                Text(String(format: "%02d", s.h)).font(.system(size: 10)).foregroundStyle(.secondary).offset(x: 3, y: 15)
                            }
                    }
                }
                .frame(height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                // marcador «ahora»
                let x = w * hora / 24
                Capsule().fill(.primary).frame(width: 3, height: 36).offset(x: x - 1.5, y: -5)
                Circle().fill(.primary).frame(width: 11, height: 11).offset(x: x - 5.5, y: -10)
                    .phaseAnimator([1.0, 1.6]) { c, f in c.shadow(color: .primary.opacity(f == 1 ? 0.5 : 0), radius: f * 4) }
                    animation: { _ in .easeOut(duration: 1.8) }
            }
        }
        .frame(height: 26)
        .onAppear { withAnimation(.linear(duration: 3.2).repeatForever(autoreverses: false)) { brillo = true } }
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
        let u: (Double) -> String = { hoy ? Fmt.kwh($0) : Fmt.watts($0) }
        let hijos = energia.always.map { ($0, val($0)) }.sorted { $0.1 > $1.1 }
        let siempre = hijos.reduce(0) { $0 + $1.1 }
        let filas = energia.items.map { ($0, val($0)) }.filter { $0.1 >= (hoy ? 0.005 : 1) }.sorted { $0.1 > $1.1 }
        let total = max(0, casa.e(hoy ? energia.total_hoy : energia.total)?.numero ?? 0)
        let medido = siempre + filas.reduce(0) { $0 + $1.1 }
        let tope = max(total, medido, hoy ? 0.01 : 1)
        let pct: (Double) -> String = { "\(Int(($0 / tope * 100).rounded())) %" }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Distribución").font(.title3.weight(.semibold))
                Spacer()
                Picker("", selection: $hoy) { Text("En vivo").tag(false); Text("Hoy").tag(true) }
                    .pickerStyle(.segmented).frame(width: 170)
            }
            .padding(.horizontal, 4)
            if total > 0 {
                Text("Casa \(u(total)) · medido \(min(100, Int((medido / total * 100).rounded()))) %")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            if !hijos.isEmpty {
                Tarjeta {
                    VStack(spacing: 12) {
                        BarraValor(nombre: "Always On", texto: "\(u(siempre)) · \(pct(siempre))", fraccion: siempre / tope,
                                   color: .hogar("purple"), icono: "mdi:power-plug-battery-outline")
                            .fontWeight(.semibold)
                        ForEach(hijos, id: \.0) { x, v in
                            BarraValor(nombre: x.n, texto: "\(u(v)) · \(pct(v))", fraccion: v / tope, color: .hogar("purple"), icono: x.i)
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
    @State private var horas = 24
    @State private var puntos: [Casa.Punto]?

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Potencia de la casa").font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker("", selection: $horas) { Text("1 h").tag(1); Text("24 h").tag(24); Text("7 d").tag(168) }
                        .pickerStyle(.segmented).frame(width: 160)
                }
                if let puntos, !puntos.isEmpty {
                    Chart(puntos) { p in
                        AreaMark(x: .value("Hora", p.t), y: .value("W", p.v)).foregroundStyle(Color.hogar("amber").opacity(0.2).gradient)
                        LineMark(x: .value("Hora", p.t), y: .value("W", p.v)).foregroundStyle(Color.hogar("amber"))
                            .interpolationMethod(.monotone)
                    }
                    .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { Text(Fmt.watts(v.as(Double.self))) } } }
                    .frame(height: 180)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 180)
                }
            }
        }
        .task(id: horas) {
            puntos = nil
            let r = await casa.estadisticas([entidad], desde: Date().addingTimeInterval(-Double(horas) * 3600),
                                            periodo: horas <= 24 ? "5minute" : "hour", tipo: "mean")
            puntos = r[entidad] ?? []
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
                    Chart(dias) { BarMark(x: .value("Día", $0.t, unit: .day), y: .value("kWh", $0.v)).foregroundStyle(Color.hogar("blue")) }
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

/// Pestaña Energía (2026-10-22): selector [Departamento | Total + Wallbox]. Departamento = la vista «energia» del Hogar
/// (consumo neto del depto: canal propio, sin wallbox ni bodega); Total = Energía+ (empalme, wallbox, bodega, análisis).
struct EnergiaTab: View {
    @Environment(Casa.self) private var casa
    @AppStorage("energia.total") private var total = false

    var body: some View {
        let hayTotal = casa.vistas["energia-plus"] != nil
        Group {
            if total && hayTotal { VistaGenerica(clave: "energia-plus") }
            else if casa.vistas["energia"] != nil { VistaGenerica(clave: "energia") }
            else { EnergiaView() }
        }
        .id(total)
        .safeAreaInset(edge: .top, spacing: 0) {
            if hayTotal {
                Picker("", selection: $total) {
                    Text("Departamento").tag(false)
                    Text(casa.manifiesto?.ahora?.wallbox != nil ? "Total + Wallbox" : "Total").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal).padding(.vertical, 8)
                .background(.bar)
            }
        }
    }
}
