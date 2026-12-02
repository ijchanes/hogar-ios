import SwiftUI

/// El iPad de la pared (1.22.0, 2026-12-02, pedido del dueño: «agregar datos del iPad en la tarjeta de detalle; hoy solo el
/// switch»). Lo abre tocar el enchufe «Cargador iPad» o cualquier sensor de la pared. Datos de sensor.pared_bateria (los
/// reporta la app en modo pared cada 5 min: hogar_paquete.panel_pared) y del enchufe que lo carga entre 30 y 80 %.
struct ParedHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    var cargador = "switch.dormitorio_principal_cargador_ipad"

    static func es(_ e: String) -> Bool {
        e.contains("cargador_ipad") || e.hasPrefix("sensor.pared_") || e.hasPrefix("binary_sensor.pared_")
    }

    var body: some View {
        let b = casa.e("sensor.pared_bateria")
        let nivel = b?.numero
        let txt: (String) -> String? = { k in (b?.attrs[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        let num: (String) -> Double? = { k in (b?.attrs[k] as? NSNumber)?.doubleValue }
        let enLinea = casa.e("binary_sensor.pared_en_linea")?.estado == "on"
        let cargaOn = casa.e(cargador)?.estado == "on"
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(nivel.map { "\(Int($0))" } ?? "–").font(.system(size: 52, weight: .light, design: .rounded)).monospacedDigit()
                        Text("%").font(.title2).foregroundStyle(.secondary)
                        Spacer()
                        Pildora(texto: enLinea ? "En línea" : "Sin conexión", color: enLinea ? .hogar("green") : .hogar("red"))
                    }
                    BarraConTope(soc: nivel ?? 0, tope: 60, color: (nivel ?? 50) < 25 ? .hogar("amber") : .hogar("green"))
                        .padding(.vertical, 4)
                    // 2026-12-02: el programa es ha_automations/ipad_carga.py (Antigravity, 1-dic): banda diaria 45–60 %, sin cargar en Punta,
                    // silencio nocturno, almacenamiento 45–55 % con la casa cerrada y calibración mensual
                    Text("HA lo mantiene entre 45 y 60 % (lo que menos desgasta una batería siempre enchufada), evita cargar en horario Punta y de noche, y lo calibra una vez al mes.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Carga") {
                    LabeledContent("Estado", value: (txt("carga") ?? "–").capitalized)
                    Toggle(isOn: Binding(get: { cargaOn }, set: { v in casa.servicio("switch", v ? "turn_on" : "turn_off", entidad: cargador) })) {
                        Label("Cargador", systemImage: "powerplug.fill")
                    }
                }
                Section("Pantalla y entorno") {
                    LabeledContent("Pantalla", value: (txt("pantalla") ?? "–").capitalized)
                    if let br = num("brillo") ?? casa.e("sensor.pared_brillo")?.numero { LabeledContent("Brillo", value: "\(Int(br.rounded())) %") }
                    if let lx = num("luz") ?? casa.e("sensor.pared_luz")?.numero { LabeledContent("Luz ambiente", value: "\(Fmt.num(lx, lx < 10 ? 1 : 0)) lx") }
                    LabeledContent("Movimiento", value: casa.e("binary_sensor.pared_movimiento")?.estado == "on"
                                   ? ((b?.attrs["cara"] as? Bool) == true ? "Cara detectada" : "Detectado") : "Quieto")
                    if let h = txt("presencia_hace") { LabeledContent("Última presencia", value: h) }
                    LabeledContent("Cámara frontal", value: (txt("camara") ?? "–").capitalized)
                }
                Section("Equipo") {
                    LabeledContent("Temperatura", value: (txt("termico") ?? "–").capitalized)
                    if let v = txt("version") { LabeledContent("App Hogar", value: v) }
                    if let b { LabeledContent("Último reporte", value: Fmt.hace(b.cambio)) }
                    LabeledContent("Modelo", value: "iPad Pro 12,9\" (2019)")
                }
            }
            .navigationTitle("iPad de la pared").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
            .task { await casa.suscribirExtra(["sensor.pared_bateria", "sensor.pared_brillo", "sensor.pared_luz", "binary_sensor.pared_en_linea",
                                               "binary_sensor.pared_movimiento", cargador]) }
        }
    }
}
