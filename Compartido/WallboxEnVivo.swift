import ActivityKit
import Foundation

/// Live Activity «Wallbox cargando» (2026-10-24, pedido del dueño): convive con «Consumo en vivo» y cada una se activa
/// en Ajustes. La enciende hogar-push por push-to-start cuando el auto empieza a cargar (o la app, si está abierta) y la
/// termina con el resumen de la carga. Las claves del `ContentState` son las de `lectura_wb` en
/// `stacks/hogar-push/hogar_push.py`: si cambian aquí, cambian allá.
struct WallboxAtributos: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var w: Double?          // potencia ahora (0 al terminar)
        var kwh: Double?        // energía de la sesión
        var km: Double?         // autonomía agregada
        var clp: Double?        // kWh × tarifa actual
        var estado: String?     // estado del Wallbox («Charging», «Paused by user»…) o «Terminada»
        var soc: Double? = nil  // % estimado del auto (sensor.audi_q6_carga_estimada; 2026-10-29)
        var eta80: Double? = nil // cuándo llega a 80 % (epoch, s), si todavía no llega
        var t: Double           // hora de la lectura (epoch, s)
    }
    var inicio: Double          // cuándo empezó la carga (epoch, s): el cronómetro corre solo en la pantalla
    var sitio: String
}
