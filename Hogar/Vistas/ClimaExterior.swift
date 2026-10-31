import SwiftUI
import Charts

/// Clima exterior (2026-10-31, pedido del dueño: el bloque del pronóstico era plano y tocarlo llevaba a la humedad del
/// depto). Tarjeta compacta a la derecha de la familia, con el fondo del cielo de ahora y símbolos a color; al tocarla,
/// hoja con dos pestañas: «Ahora» (detalle de las mediciones) y «Pronóstico» (24 h con gráfico y 6 días con rangos).
enum Cielo {
    static func simbolo(_ c: String, noche: Bool = false) -> String {
        switch c {
        case "sunny": return noche ? "moon.stars.fill" : "sun.max.fill"
        case "clear-night": return "moon.stars.fill"
        case "partlycloudy": return noche ? "cloud.moon.fill" : "cloud.sun.fill"
        case "cloudy": return "cloud.fill"
        case "fog": return "cloud.fog.fill"
        case "rainy": return "cloud.rain.fill"
        case "pouring": return "cloud.heavyrain.fill"
        case "snowy", "snowy-rainy": return "cloud.snow.fill"
        case "hail": return "cloud.hail.fill"
        case "lightning": return "cloud.bolt.fill"
        case "lightning-rainy": return "cloud.bolt.rain.fill"
        case "windy", "windy-variant": return "wind"
        default: return "cloud.fill"
        }
    }

    /// Fondo del cielo: azul de día despejado, azul noche, gris azulado con nubes o niebla, pizarra con lluvia.
    static func fondo(_ c: String, noche: Bool) -> LinearGradient {
        let (a, b): (Color, Color)
        if noche || c == "clear-night" {
            (a, b) = (Color(red: 0.07, green: 0.11, blue: 0.27), Color(red: 0.20, green: 0.25, blue: 0.47))
        } else if ["rainy", "pouring", "lightning", "lightning-rainy", "hail", "snowy", "snowy-rainy"].contains(c) {
            (a, b) = (Color(red: 0.27, green: 0.33, blue: 0.42), Color(red: 0.45, green: 0.52, blue: 0.60))
        } else if ["cloudy", "fog", "windy", "windy-variant"].contains(c) {
            (a, b) = (Color(red: 0.42, green: 0.52, blue: 0.64), Color(red: 0.62, green: 0.70, blue: 0.79))
        } else {
            (a, b) = (Color(red: 0.16, green: 0.47, blue: 0.91), Color(red: 0.42, green: 0.70, blue: 0.98))
        }
        return LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// De noche según sun.sun (ahora) o la hora del pronóstico (20:00–07:00).
    @MainActor static func esNoche(_ casa: Casa, _ fecha: Date? = nil) -> Bool {
        if let fecha {
            let h = Calendar.current.component(.hour, from: fecha)
            return h < 7 || h >= 20
        }
        if let s = casa.e("sun.sun")?.estado { return s == "below_horizon" }
        return esNoche(casa, .now)
    }

    /// Símbolo sobre fondo claro (en multicolor las nubes son blancas y se pierden): un color por condición.
    static func color(_ c: String, noche: Bool = false) -> Color {
        switch c {
        case "sunny": return noche ? .hogar("indigo") : .hogar("amber")
        case "clear-night": return .hogar("indigo")
        case "partlycloudy": return noche ? .hogar("indigo") : .hogar("orange")
        case "rainy", "pouring", "hail": return .hogar("blue")
        case "lightning", "lightning-rainy": return .hogar("purple")
        case "snowy", "snowy-rainy": return .hogar("teal")
        default: return .gray
        }
    }

    /// Hora en 24 h siempre («HH»), sin depender del formato regional
    static let hora: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH"; return f }()

    static func fecha(_ d: [String: Any]) -> Date? { d.s("datetime").flatMap { ISO8601DateFormatter.conFraccion($0) } }
}

/// Tarjeta del clima de la cabecera: símbolo, temperatura, condición y máx./mín. de hoy.
struct TiempoCompacto: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let entidad: String
    @State private var hoy: [String: Any]?
    @State private var abierta = ProcessInfo.processInfo.environment["HOGAR_HOJA"] == "tiempo"   // DEBUG: capturas

    var body: some View {
        let w = casa.e(entidad)
        let c = w?.estado ?? ""
        let noche = Cielo.esNoche(casa)
        Button { abierta = true } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top) {
                    Image(systemName: Cielo.simbolo(c, noche: noche)).symbolRenderingMode(.multicolor).font(.system(size: 24))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                Text(Fmt.grados(w?.num("temperature"))).font(.system(size: 30, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(InicioView.clima(c)).font(.caption.weight(.semibold)).lineLimit(1)
                if let hoy {
                    Text("↑\(Fmt.num(hoy.d("temperature")))°  ↓\(Fmt.num(hoy.d("templow")))°").font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .foregroundStyle(.white)
            .padding(12)
            .frame(width: 128, height: 112, alignment: .topLeading)
            .background(Cielo.fondo(c, noche: noche), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clima, \(Fmt.grados(w?.num("temperature"))), \(InicioView.clima(c))")
        .sheet(isPresented: $abierta) {
            NavigationStack {
                ClimaExteriorView(entidad: entidad)
                    .toolbar { Button("Listo") { abierta = false } }
            }
            .environment(nav)
            .presentationDetents([.large])
        }
        .task(id: casa.fase == .conectada) {
            guard casa.fase == .conectada else { return }
            let r = await casa.respuesta("weather", "get_forecasts", entidad: entidad, datos: ["type": "daily"])
            hoy = (r?["forecast"] as? [[String: Any]])?.first
        }
    }
}

struct ClimaExteriorView: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    @State private var pestana = ProcessInfo.processInfo.environment["HOGAR_DET"] == "pronostico" ? 1 : 0   // DEBUG: capturas
    @State private var horas: [[String: Any]] = []
    @State private var dias: [[String: Any]] = []

    var body: some View {
        let w = casa.e(entidad)
        let c = w?.estado ?? ""
        let noche = Cielo.esNoche(casa)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                portada(w, c, noche)
                Picker("", selection: $pestana) { Text("Ahora").tag(0); Text("Pronóstico").tag(1) }.pickerStyle(.segmented)
                if pestana == 0 { ahora(w) } else { pronostico }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Clima")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: casa.fase == .conectada) {
            guard casa.fase == .conectada else { return }
            async let h = casa.respuesta("weather", "get_forecasts", entidad: entidad, datos: ["type": "hourly"])
            async let d = casa.respuesta("weather", "get_forecasts", entidad: entidad, datos: ["type": "daily"])
            horas = Array(((await h)?["forecast"] as? [[String: Any]] ?? []).prefix(24))
            dias = (await d)?["forecast"] as? [[String: Any]] ?? []
        }
    }

    private func portada(_ w: Entidad?, _ c: String, _ noche: Bool) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(casa.sitio.nombre).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                Text(Fmt.grados(w?.num("temperature"))).font(.system(size: 60, weight: .thin, design: .rounded))
                Text(InicioView.clima(c)).font(.headline)
                if let d = dias.first {
                    Text("Máx. \(Fmt.num(d.d("temperature")))°  Mín. \(Fmt.num(d.d("templow")))°").font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            Spacer()
            Image(systemName: Cielo.simbolo(c, noche: noche)).symbolRenderingMode(.multicolor).font(.system(size: 64))
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(Cielo.fondo(c, noche: noche), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: Ahora

    @ViewBuilder
    private func ahora(_ w: Entidad?) -> some View {
        let r = casa.manifiesto?.resumen
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        LazyVGrid(columns: cols, spacing: 10) {
            medida("humidity", "Humedad", "\(Fmt.num(w?.num("humidity"))) %",
                   "Rocío \(Fmt.grados(w?.num("dew_point")))", fraccion: (w?.num("humidity") ?? 0) / 100, color: .hogar("blue"))
            viento(w)
            medida("sun.max", "Índice UV", Fmt.num(w?.num("uv_index"), 1), Self.uv(w?.num("uv_index")),
                   fraccion: min(1, (w?.num("uv_index") ?? 0) / 11), color: Self.colorUV(w?.num("uv_index")))
            medida("cloud", "Nubosidad", "\(Fmt.num(w?.num("cloud_coverage"))) %", nil,
                   fraccion: (w?.num("cloud_coverage") ?? 0) / 100, color: .gray)
            medida("gauge.with.dots.needle.33percent", "Presión", "\(Fmt.num(w?.num("pressure"))) hPa", nil, fraccion: nil, color: .hogar("purple"))
            if let t = casa.e(r?.temp)?.numero {
                Button { if let id = r?.temp { Presentador.hoja(casa) { DetalleEntidad(entidad: id) } } } label: {
                    medida("house", "Interior", Fmt.grados(t), casa.e(r?.hum)?.numero.map { "Humedad \(Fmt.num($0)) %" },
                           fraccion: nil, color: .hogar("green"))
                }
                .buttonStyle(.plain)
            }
        }
        if let st = casa.manifiesto?.ahora?.estacion {
            NavigationLink { EstacionView() } label: {
                HStack(spacing: 12) {
                    Icono(nombre: "mdi:weather-partly-snowy-rainy", tam: 22).foregroundStyle(Color.hogar("teal"))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Estación meteorológica").font(.subheadline.weight(.semibold))
                        Text(EstacionView.relevante(casa, st).1).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        if let a = w?.texto("attribution") { Text(a).font(.caption2).foregroundStyle(.tertiary) }
    }

    private func medida(_ simbolo: String, _ titulo: String, _ valor: String, _ sub: String?, fraccion: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(titulo.uppercased(), systemImage: simbolo).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(valor).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            if let fraccion {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.15))
                        Capsule().fill(color).frame(width: max(4, g.size.width * min(1, max(0, fraccion))))
                    }
                }
                .frame(height: 5)
            }
            Text(sub ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func viento(_ w: Entidad?) -> some View {
        let b = w?.num("wind_bearing")
        return VStack(alignment: .leading, spacing: 6) {
            Label("VIENTO", systemImage: "wind").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Fmt.num(w?.num("wind_speed"))).font(.title2.weight(.semibold))
                Text("km/h").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let b {
                    // la flecha apunta hacia donde va el viento (viene desde `wind_bearing`)
                    Image(systemName: "location.north.fill").rotationEffect(.degrees(b + 180)).foregroundStyle(Color.hogar("teal"))
                }
            }
            Spacer(minLength: 0)
            Text(b.map { "Desde el \(EstacionView.direccion($0))" } ?? " ").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    static func uv(_ v: Double?) -> String {
        guard let v else { return " " }
        return v < 3 ? "Bajo" : v < 6 ? "Moderado" : v < 8 ? "Alto" : v < 11 ? "Muy alto" : "Extremo"
    }
    static func colorUV(_ v: Double?) -> Color {
        guard let v else { return .gray }
        return v < 3 ? .hogar("green") : v < 6 ? .hogar("amber") : v < 8 ? .hogar("orange") : .hogar("red")
    }

    // MARK: Pronóstico

    @ViewBuilder
    private var pronostico: some View {
        if horas.isEmpty && dias.isEmpty {
            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
        } else {
            if !horas.isEmpty { proximasHoras }
            if !dias.isEmpty { proximosDias }
        }
    }

    private var proximasHoras: some View {
        let pts = horas.compactMap { h -> (Date, Double, Double)? in
            guard let f = Cielo.fecha(h), let t = h.d("temperature") else { return nil }
            return (f, t, h.d("precipitation") ?? 0)
        }
        let ts = pts.map(\.1)
        let lo = (ts.min() ?? 0) - 2, hi = (ts.max() ?? 1) + 2
        let lluviaMax = max(1, pts.map(\.2).max() ?? 0)
        return VStack(alignment: .leading, spacing: 10) {
            Label("PRÓXIMAS 24 HORAS", systemImage: "clock").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(horas.indices, id: \.self) { i in
                        let h = horas[i]
                        let f = Cielo.fecha(h)
                        VStack(spacing: 6) {
                            Text(i == 0 ? "Ahora" : f.map { Cielo.hora.string(from: $0) } ?? "")
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            let noche = f.map { Cielo.esNoche(casa, $0) } ?? false
                            Image(systemName: Cielo.simbolo(h.s("condition") ?? "", noche: noche))
                                .symbolRenderingMode(.hierarchical).foregroundStyle(Cielo.color(h.s("condition") ?? "", noche: noche))
                                .font(.system(size: 20)).frame(height: 24)
                            Text("\(Fmt.num(h.d("temperature")))°").font(.subheadline.weight(.semibold))
                            Text((h.d("precipitation") ?? 0) > 0 ? "\(Fmt.num(h.d("precipitation"), 1))" : " ")
                                .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.hogar("blue"))
                        }
                        .frame(minWidth: 36)
                    }
                }
            }
            // temperatura (línea) y lluvia en mm (barras, escaladas al eje de temperatura)
            Chart {
                ForEach(pts, id: \.0) { p in
                    if p.2 > 0 {
                        BarMark(x: .value("h", p.0, unit: .hour), yStart: .value("t", lo),
                                yEnd: .value("t", lo + (hi - lo) * 0.45 * p.2 / lluviaMax))
                            .foregroundStyle(Color.hogar("blue").opacity(0.35))
                    }
                    AreaMark(x: .value("h", p.0), yStart: .value("t", lo), yEnd: .value("t", p.1))
                        .foregroundStyle(LinearGradient(colors: [Color.hogar("orange").opacity(0.28), Color.hogar("orange").opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("h", p.0), y: .value("t", p.1))
                        .foregroundStyle(Color.hogar("orange")).lineStyle(StrokeStyle(lineWidth: 2.5)).interpolationMethod(.monotone)
                }
            }
            .chartYScale(domain: lo...max(hi, lo + 1))
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 6)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let d = v.as(Date.self) { Text(Cielo.hora.string(from: d)) } }
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(); AxisValueLabel() } }
            .frame(height: 150)
            if pts.contains(where: { $0.2 > 0 }) {
                Label("Lluvia en mm", systemImage: "drop.fill").font(.caption2).foregroundStyle(Color.hogar("blue"))
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var proximosDias: some View {
        let mn = dias.compactMap { $0.d("templow") }.min() ?? 0
        let mx = dias.compactMap { $0.d("temperature") }.max() ?? 1
        return VStack(alignment: .leading, spacing: 8) {
            Label("PRÓXIMOS \(dias.count) DÍAS", systemImage: "calendar").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(dias.indices, id: \.self) { i in
                let d = dias[i]
                let bajo = d.d("templow") ?? mn, alto = d.d("temperature") ?? mx
                HStack(spacing: 10) {
                    Text(TiempoNodo.dia(d.s("datetime"), i)).font(.subheadline.weight(.semibold)).frame(width: 44, alignment: .leading)
                    VStack(spacing: 0) {
                        Image(systemName: Cielo.simbolo(d.s("condition") ?? "")).symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Cielo.color(d.s("condition") ?? "")).font(.system(size: 18))
                        if let pp = d.d("precipitation"), pp > 0 {
                            Text("\(Fmt.num(pp, 1)) mm").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.hogar("blue"))
                        }
                    }
                    .frame(width: 44)
                    Text("\(Fmt.num(bajo))°").font(.subheadline).foregroundStyle(.secondary).frame(width: 32, alignment: .trailing)
                    // rango del día dentro del rango de la semana, con el color de la temperatura (como Tiempo de iOS)
                    GeometryReader { g in
                        let ancho = g.size.width, total = max(1, mx - mn)
                        let x0 = ancho * (bajo - mn) / total, x1 = ancho * (alto - mn) / total
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.08))
                            Capsule().fill(LinearGradient(colors: [Self.colorTemp(bajo), Self.colorTemp(alto)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, x1 - x0)).offset(x: x0)
                        }
                    }
                    .frame(height: 6)
                    Text("\(Fmt.num(alto))°").font(.subheadline.weight(.semibold)).frame(width: 32, alignment: .trailing)
                }
                .frame(height: 36)
                if i < dias.count - 1 { Divider() }
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    static func colorTemp(_ t: Double) -> Color {
        t < 8 ? Color(red: 0.35, green: 0.62, blue: 1) : t < 14 ? .hogar("teal") : t < 20 ? .hogar("green")
            : t < 26 ? .hogar("amber") : .hogar("orange")
    }
}
