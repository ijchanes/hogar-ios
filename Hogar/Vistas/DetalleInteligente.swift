import SwiftUI

/// El detalle de CUALQUIER entidad (2026-11-14, pedido del dueño; regla: un drill-down no puede llegar a una tarjeta incompleta o sin
/// los controles que corresponden). Elige la tarjeta completa:
///   · un dato del auto (ubicación, carga, velocidad…)  → el detalle del auto (el mismo del Inicio)
///   · el Wallbox                                       → su panel con controles
///   · un equipo del registro de Consumos               → potencia en vivo, kWh y $ por hora/día/mes/año, proyecciones, salud
///   · todo lo demás                                    → `DetalleEntidad`: estado, controles del dominio (luz, parlante, alarma…),
///                                                         historial/gráfico y atributos
struct DetalleInteligente: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String

    private var auto: Manifiesto.Auto? {
        casa.autos.first { a in
            [a.ubicacion, a.en_linea, a.carga, a.autonomia, a.velocidad, a.lectura, a.odometro, a.v12, a.wallbox, a.sesion].contains { $0 == entidad }
        }
    }

    var body: some View {
        if let a = auto {
            NavigationStack {
                AutoDetalle(a: a).environment(Navegador())
                    .toolbar { Button("Listo") { cerrar() } }
            }
            .onAppear { if let id = a.id { casa.autoSel = id } }
        } else if entidad.contains("wallbox") {
            NavigationStack {
                ScrollView { WallboxPanel().padding() }
                    .background(Color(uiColor: .systemGroupedBackground))
                    .navigationTitle("Wallbox").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Listo") { cerrar() } }
            }
        } else {
            EquipoConsumoHoja(entidad: entidad).environment(Navegador())
        }
    }
}
