import ActivityKit
import Foundation

/// Live Activity «Nivel bajo» (2026-11-13, pedido del dueño): bencina del Ford Edge < 20 %, batería del Audi Q6 < 40 %
/// (umbrales en el manifiesto, `auto.alerta`). La enciende hogar-push por push-to-start (o la app, si está abierta) y queda en la
/// pantalla de bloqueo hasta que se la quita o el adaptador lee que el nivel subió. Una actividad por auto. Las claves de
/// `attributes` y `content-state` son las de `aps_nivel`/`encender_nivel` en `stacks/hogar-push/hogar_push.py`.
struct NivelAutoAtributos: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var nivel: Double?      // % ahora (combustible o batería)
        var km: Double? = nil   // autonomía estimada
        var t: Double           // hora de la lectura (epoch, s)
    }
    var auto: String            // id del auto («q6», «edge»)
    var nombre: String          // «Ford Edge ST»
    var gasolina: Bool
    var titulo: String          // «Bencina baja» / «Batería baja»
    var umbral: Double
    var inicio: Double          // cuándo bajó del umbral (epoch, s)
}
