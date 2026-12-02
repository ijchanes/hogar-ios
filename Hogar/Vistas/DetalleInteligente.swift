import SwiftUI

/// El detalle de CUALQUIER entidad (2026-11-14, pedido del dueño; regla: un drill-down no puede llegar a una tarjeta incompleta o sin
/// los controles que corresponden). Elige la tarjeta completa:
///   · un dato del auto (ubicación, carga, velocidad…)  → el detalle del auto (el mismo del Inicio)
///   · el Wallbox                                       → su panel con controles
///   · la aspiradora                                    → sus controles + batería, depósito, limpiezas de la semana
///   · el clima exterior                                → el pronóstico
///   · un A/C o un termostato (clima.equipos)        → ClimaDetalle: estado y motivo, modo, potencia, costos, aprendizaje
///   · el deshumidificador                              → su vista completa (humedad vs. meta, compresor, costos)
///   · un equipo del registro de Consumos (o su estado, o un control cuyo medidor es un equipo) → controles arriba + potencia en
///     vivo, kWh y $ por hora/día/mes/año, proyecciones, salud
///   · todo lo demás                                    → `DetalleEntidad`: estado, controles del dominio (luz, parlante, alarma…),
///                                                         historial/gráfico y atributos
struct DetalleInteligente: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String

    private var auto: Manifiesto.Auto? {
        casa.autos.first { a in
            // solo lo general del auto abre su vista; cada medida (odómetro, consumo, velocidad, 12 V, exterior…) abre SU gráfico
            // e historial (2026-11-15, pedido del dueño: «llevan de vuelta a una vista general del auto»)
            [a.ubicacion, a.en_linea, a.lectura].contains { $0 == entidad }
        }
    }

    var body: some View {
        if let a = auto {
            NavigationStack {
                AutoDetalle(a: a).environment(Navegador())
                    .toolbar { Button("Listo") { cerrar() } }
            }
            .onAppear { if let id = a.id { casa.autoSel = id } }
        } else if let q = casa.manifiesto?.clima?.equipos?.first(where: { $0.abre(entidad) }) {
            // Clima 10/10 (1.4.0): el A/C o un termostato abre el panel de su equipo (estado, motivo, modo, costos, aprendizaje)
            ClimaDetalleHoja(equipo: q, entidad: entidad)
        } else if casa.vano(entidad) != nil {
            NavigationStack {
                AperturaDetalle(entidad: entidad).toolbar { Button("Listo") { cerrar() } }
            }
        } else if ParedHoja.es(entidad) {
            // 1.22.0: el iPad de la pared (batería, carga, pantalla, entorno, equipo) y su cargador
            ParedHoja(cargador: entidad.contains("cargador_ipad") ? entidad : "switch.dormitorio_principal_cargador_ipad")
        } else if entidad.contains("wallbox") {
            NavigationStack {
                ScrollView { WallboxPanel().padding() }
                    .background(Color(uiColor: .systemGroupedBackground))
                    .navigationTitle("Wallbox").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Listo") { cerrar() } }
            }
        } else if entidad.hasPrefix("vacuum.") {
            AspiradoraHoja(entidad: entidad)
        } else if CuentaHoja.es(entidad) {
            CuentaHoja(entidad: entidad)
        } else if DuchaHoja.es(entidad) {
            DuchaHoja(entidad: entidad)
        } else if ImpresoraHoja.es(entidad) {
            ImpresoraHoja(entidad: entidad)
        } else if entidad.hasPrefix("weather.") {
            NavigationStack {
                ClimaExteriorView(entidad: entidad).toolbar { Button("Listo") { cerrar() } }
            }
        } else if entidad.hasPrefix("humidifier.") && entidad.contains("deshum") {
            NavigationStack {
                ScrollView { DeshumidificadorNativoView().padding() }
                    .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" ? .center : nil)   // DEBUG (capturas)
                    .background(Color(uiColor: .systemGroupedBackground))
                    .navigationTitle("Deshumidificador").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Listo") { cerrar() } }
            }
        } else if entidad == "sensor.siem_red" || entidad == "input_boolean.avisos_push_red" {
            NavigationStack {
                SiemDetalleHoja().toolbar { Button("Listo") { cerrar() } }
            }
        } else {
            EquipoConsumoHoja(entidad: entidad).environment(Navegador())
        }
    }
}
