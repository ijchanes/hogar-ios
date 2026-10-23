import ActivityKit
import Foundation

/// Live Activity «Consumo en vivo» (2026-10-23): consumo de los dos departamentos en la pantalla bloqueada y en la
/// Dynamic Island. La app la enciende; la actualiza el servicio de push del homelab (hogar-push) por APNs con el token
/// que la app le reporta a HA (evento `hogar_push_token`). iOS la cierra a las 8 h: hogar-push la vuelve a encender
/// con el token push-to-start (iOS 17.2+).
struct ConsumoAtributos: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var sitios: [LecturaSitio]
        var t: Double            // hora de la lectura (epoch, s)
    }
}
