import SwiftUI

/// Estación meteorológica (WeatherFlow Tempest de Marbella): la ficha del «Ahora» muestra la temperatura y lo más
/// relevante del momento; la hoja, todas las mediciones con su gráfico al tocarlas.
struct EstacionView: View {
    @Environment(Casa.self) private var casa
    @State private var detalle: String?
    @State private var lluviaHoy: Double?

    /// Lo que más importa ahora, en orden: rayos cerca, lluvia, ráfagas fuertes, UV alto; si no, sensación, humedad y viento.
    static func relevante(_ casa: Casa, _ st: [String: String]) -> (String, String) {
        let n = { (k: String) in casa.e(st[k])?.numero }
        if let r = n("rayos"), r > 0 {
            return ("mdi:weather-lightning", "Rayos\(n("rayos_km").map { " a \(Int($0)) km" } ?? "") · \(Int(r))")
        }
        if let i = n("intensidad"), i > 0 { return ("mdi:weather-pouring", "Lloviendo · \(Fmt.num(i, 1)) mm/h") }
        if let g = n("rafaga"), g >= 30 { return ("mdi:weather-windy", "Ráfagas \(Int(g.rounded())) km/h") }
        if let uv = n("uv"), uv >= 6 { return ("mdi:weather-sunny-alert", "UV \(Fmt.num(uv, 0)) · \(uv >= 8 ? "muy alto" : "alto")") }
        var partes: [String] = []
        if let s = n("sensacion"), let t = n("temp"), abs(s - t) >= 1.5 { partes.append("Sens. \(Fmt.grados(s))") }
        if let h = n("hum") { partes.append("\(Int(h.rounded())) %") }
        if let v = n("viento") { partes.append("\(Int(v.rounded())) km/h") }
        return ("mdi:weather-partly-cloudy", partes.isEmpty ? "Estación" : partes.joined(separator: " · "))
    }

    static func direccion(_ g: Double?) -> String {
        guard let g else { return "" }
        let d = ["N", "NE", "E", "SE", "S", "SO", "O", "NO"]
        return d[Int(((g.truncatingRemainder(dividingBy: 360)) / 45).rounded()) % 8]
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

