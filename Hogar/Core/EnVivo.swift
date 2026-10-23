import ActivityKit
import UIKit
import WidgetKit

/// Enciende y apaga la Live Activity «Consumo en vivo» (2026-10-23) y reporta sus tokens de push a HA Terralta con el
/// script `hogar_app_push_token`, que reemite el evento `hogar_push_token` ({tipo: actividad|inicio, token, dispositivo}), que escucha el servicio hogar-push.
/// Mientras la app está abierta la actualiza ella misma; cerrada, solo por push.
@MainActor
final class EnVivo {
    static let shared = EnVivo()
    private var observando = Set<String>()
    private var inicioObservado = false

    var encendida: Bool { !Activity<ConsumoAtributos>.activities.isEmpty }
    var permitida: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Al abrir la app: retoma la observación de tokens de la actividad viva y del push-to-start.
    func arrancar() {
        Activity<ConsumoAtributos>.activities.forEach(observar)
        // las que enciende hogar-push por push-to-start (al renovarla a las 8 h): iOS despierta la app y llegan aquí
        Task { for await a in Activity<ConsumoAtributos>.activityUpdates { observar(a) } }
        if #available(iOS 17.2, *), !inicioObservado {
            inicioObservado = true
            Task { for await t in Activity<ConsumoAtributos>.pushToStartTokenUpdates { await registrar("inicio", t) } }
        }
    }

    func encender() async throws {
        let l = await Lector.leerTodo()
        let a = try Activity.request(attributes: ConsumoAtributos(), content: contenido(l), pushType: .token)
        observar(a)
    }

    func apagar() async {
        for a in Activity<ConsumoAtributos>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        await Lector.script("hogar_app_push_token", datos: ["tipo": "apagada", "dispositivo": dispositivo], sitio: .terralta)
    }

    /// Al volver a la app: lectura fresca para la actividad y los widgets.
    func actualizar() async {
        WidgetCenter.shared.reloadAllTimelines()
        guard let a = Activity<ConsumoAtributos>.activities.first else { return }
        let l = await Lector.leerTodo()
        guard !l.isEmpty else { return }
        Lector.guardarUltima(l)
        await a.update(contenido(l))
    }

    private func contenido(_ l: [LecturaSitio]) -> ActivityContent<ConsumoAtributos.ContentState> {
        ActivityContent(state: .init(sitios: l, t: Date().timeIntervalSince1970),
                        staleDate: Date().addingTimeInterval(10 * 60))
    }

    private func observar(_ a: Activity<ConsumoAtributos>) {
        guard observando.insert(a.id).inserted else { return }
        Task { for await t in a.pushTokenUpdates { await registrar("actividad", t) } }
    }

    private var dispositivo: String { UIDevice.current.identifierForVendor?.uuidString ?? "desconocido" }

    private func registrar(_ tipo: String, _ token: Data) async {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        guard Lector.compartidos.string(forKey: "apns.\(tipo)") != hex
              || Lector.compartidos.double(forKey: "apns.\(tipo).t") < Date().timeIntervalSince1970 - 86_400 else { return }
        if await Lector.script("hogar_app_push_token", datos: ["tipo": tipo, "token": hex, "dispositivo": dispositivo],
                               sitio: .terralta) {
            Lector.compartidos.set(hex, forKey: "apns.\(tipo)")
            Lector.compartidos.set(Date().timeIntervalSince1970, forKey: "apns.\(tipo).t")
        }
    }
}
