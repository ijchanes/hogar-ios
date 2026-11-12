import SwiftUI

/// Estación meteorológica (WeatherFlow Tempest de Marbella): la ficha del «Ahora» muestra la temperatura y lo más
/// relevante del momento; la hoja, todas las mediciones con su gráfico al tocarlas.
struct EstacionView: View {
    @Environment(Casa.self) private var casa
    @State private var detalle: String?
    @State private var lluviaHoy: Double?

    /// «Exterior» de Ahora (2026-11-12, pedido del dueño: temperatura y viento siempre, lo demás cuando importa): ícono y color
    /// por lo más importante: rayos > lluvia > ráfaga fuerte (≥ 25 ámbar, ≥ 40 rojo) > UV desde 3 (ámbar, naranja desde 6, rojo
    /// desde 8, morado desde 11); el texto siempre trae el viento con su dirección y suma UV, ráfaga y lluvia si aplican.
    static func relevante(_ casa: Casa, _ st: [String: String]) -> (String, String, Color) {
        let n = { (k: String) in casa.e(st[k])?.numero }
        var partes: [String] = []
        if let v = n("viento") {
            let dir = direccion(n("direccion"))
            partes.append("\(Int(v.rounded())) km/h" + (dir.isEmpty ? "" : " \(dir)"))
            if let g = n("rafaga"), g - v >= 8 { partes.append("ráf. \(Int(g.rounded()))") }
        } else if let h = n("hum") { partes.append("\(Int(h.rounded())) %") }
        let uv = n("uv") ?? 0, g = n("rafaga") ?? 0
        let llueve = (n("intensidad") ?? 0) > 0
        let rayos = (n("rayos") ?? 0) > 0
        if uv >= 3 { partes.append("UV \(Fmt.num(uv, 0))") }
        if llueve { partes.append("lluvia") }
        if rayos { partes.append("rayos\(n("rayos_km").map { " a \(Int($0)) km" } ?? "")") }
        let sub = partes.isEmpty ? "Estación" : partes.joined(separator: " · ")
        let colorUV: Color = uv >= 11 ? .hogar("purple") : uv >= 8 ? .hogar("red") : uv >= 6 ? .hogar("orange") : .hogar("amber")
        if rayos { return ("mdi:weather-lightning", sub, .hogar("red")) }
        if llueve { return ("mdi:weather-pouring", sub, .hogar("blue")) }
        if g >= 25 { return ("mdi:weather-windy", sub, g >= 40 ? .hogar("red") : .hogar("amber")) }
        if uv >= 3 { return ("mdi:sun-wireless-outline", sub, colorUV) }
        return ("mdi:weather-partly-cloudy", sub, .hogar("teal"))
    }

    /// «Exterior» sin estación (Terralta): del pronóstico (`weather.*`: temperatura, viento y UV en sus atributos).
    static func exteriorPronostico(_ w: Entidad) -> (icono: String, valor: String, sub: String, color: Color)? {
        guard let t = w.num("temperature") else { return nil }
        let v = w.num("wind_speed") ?? 0, uv = w.num("uv_index") ?? 0
        let llueve = ["rainy", "pouring", "lightning-rainy", "snowy-rainy"].contains(w.estado)
        let rayos = ["lightning", "lightning-rainy"].contains(w.estado)
        var partes = ["\(Int(v.rounded())) km/h"]
        if uv >= 3 { partes.append("UV \(Fmt.num(uv, 0))") }
        if llueve { partes.append("lluvia") }
        if rayos { partes.append("tormenta") }
        let sub = partes.joined(separator: " · ")
        let colorUV: Color = uv >= 11 ? .hogar("purple") : uv >= 8 ? .hogar("red") : uv >= 6 ? .hogar("orange") : .hogar("amber")
        let valor = Fmt.grados(t)
        if rayos { return ("mdi:weather-lightning", valor, sub, .hogar("red")) }
        if llueve { return ("mdi:weather-pouring", valor, sub, .hogar("blue")) }
        if v >= 25 { return ("mdi:weather-windy", valor, sub, v >= 40 ? .hogar("red") : .hogar("amber")) }
        if uv >= 3 { return ("mdi:sun-wireless-outline", valor, sub, colorUV) }
        return (InicioView.iconoClima(w.estado), valor, sub, .hogar("teal"))
    }

    /// Rosa de 16 vientos en español (NNE, SSO…).
    static func direccion(_ g: Double?) -> String {
        guard let g else { return "" }
        let d = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSO", "SO", "OSO", "O", "ONO", "NO", "NNO"]
        return d[Int((g.truncatingRemainder(dividingBy: 360) / 22.5).rounded()) % 16]
    }

    var body: some View {
        let st = casa.manifiesto?.ahora?.estacion ?? [:]
        let n = { (k: String) in casa.e(st[k])?.numero }
        let filas: [(String, String, String, String?)] = [
            ("mdi:thermometer", "Temperatura", Fmt.grados(n("temp")), st["temp"]),
            ("mdi:thermometer-lines", "Sensación térmica", Fmt.grados(n("sensacion")), st["sensacion"]),
            ("mdi:water-percent", "Humedad", n("hum").map { "\(Int($0.rounded())) %" } ?? "–", st["hum"]),
            ("mdi:water-thermometer", "Punto de rocío", Fmt.grados(n("rocio")), st["rocio"]),
            ("mdi:weather-windy", "Viento", n("viento").map { "\(Fmt.num($0, 1)) km/h \(Self.direccion(n("direccion")))" } ?? "–", st["viento"]),
            ("mdi:weather-windy-variant", "Ráfagas", n("rafaga").map { "\(Fmt.num($0, 1)) km/h" } ?? "–", st["rafaga"]),
            ("mdi:weather-rainy", "Lluvia hoy", lluviaHoy.map { "\(Fmt.num($0, 1)) mm" } ?? "–", st["lluvia"]),
            ("mdi:weather-pouring", "Intensidad", n("intensidad").map { "\(Fmt.num($0, 1)) mm/h" } ?? "–", st["intensidad"]),
            ("mdi:sun-wireless", "Índice UV", n("uv").map { Fmt.num($0, 1) } ?? "–", st["uv"]),
            ("mdi:brightness-5", "Luz", n("luz").map { "\(Fmt.num($0, 0)) lx" } ?? "–", st["luz"]),
            ("mdi:gauge", "Presión", n("presion").map { "\(Fmt.num($0, 0)) hPa" } ?? "–", st["presion"]),
            ("mdi:weather-lightning", "Rayos", n("rayos").map { "\(Int($0))\(n("rayos_km").map { " · \(Int($0)) km" } ?? "")" } ?? "–", st["rayos"]),
            ("mdi:battery", "Batería", n("bateria").map { Fmt.num($0, 1) + " V" } ?? "–", st["bateria"]),
        ]
        List {
            ForEach(filas, id: \.1) { ico, nombre, valor, ent in
                Button { detalle = ent } label: {
                    HStack(spacing: 12) {
                        Icono(nombre: ico, tam: 20).foregroundStyle(Color.hogar("teal")).frame(width: 28)
                        Text(nombre).foregroundStyle(.primary)
                        Spacer()
                        Text(valor).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .disabled(ent == nil)
            }
        }
        .tint(.primary)
        .navigationTitle("Estación meteorológica")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(get: { detalle.map(IdTexto.init) }, set: { detalle = $0?.id })) { DetalleEntidad(entidad: $0.id) }
        .task {
            await casa.suscribirExtra(Array(st.values))
            if let l = st["lluvia"] { lluviaHoy = await casa.cambioDeHoy([l])[l] }
        }
    }
}

