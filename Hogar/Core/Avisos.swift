import UIKit
import UserNotifications

/// Avisos push de la app (2026-10-25, pedido del dueño: «HA solo como backend»). HA llama script.hogar_aviso →
/// evento hogar_aviso → hogar-push → APNs (topic = el bundle). La app pide permiso, registra su token de alertas con
/// el script hogar_app_push_token (tipo «alerta» + la persona) y los botones de un aviso vuelven a HA como
/// mobile_app_notification_action (script hogar_app_accion), igual que con la app de HA.
@MainActor
final class Avisos: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Avisos()

    func arrancar() {
        let c = UNUserNotificationCenter.current()
        c.delegate = self
        // capturas del simulador (mac.sh simulador, token por HOGAR_LLAT): sin el diálogo de permisos tapando la vista
        if ProcessInfo.processInfo.environment["HOGAR_LLAT"] != nil { return }
        Task {
            if (try? await c.requestAuthorization(options: [.alert, .sound, .badge])) == true {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    /// La persona del usuario (la arma Casa al conectarse, la misma de la geocerca): hogar-push solo manda a las de
    /// PERSONAS_AVISO. Si cambia (otra sesión), se vuelve a registrar.
    func registrar(_ token: Data) async {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        let zonas = Geocerca.compartida.zonas
        let persona = zonas["terralta"]?.persona ?? zonas.values.first?.persona ?? ""
        let clave = hex + "|" + persona
        guard Lector.compartidos.string(forKey: "apns.alerta") != clave
              || Lector.compartidos.double(forKey: "apns.alerta.t") < Date().timeIntervalSince1970 - 86_400 else { return }
        let dispositivo = UIDevice.current.identifierForVendor?.uuidString ?? "desconocido"
        if await Lector.script("hogar_app_push_token", datos: ["tipo": "alerta", "token": hex, "dispositivo": dispositivo,
                                                               "persona": persona], sitio: .terralta) {
            Lector.compartidos.set(clave, forKey: "apns.alerta")
            Lector.compartidos.set(Date().timeIntervalSince1970, forKey: "apns.alerta.t")
        }
    }

    /// Con la app abierta también se muestra (si no, iOS lo descarta en silencio).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    /// Botón de un aviso → el HA que lo mandó.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.actionIdentifier
        guard id != UNNotificationDefaultActionIdentifier, id != UNNotificationDismissActionIdentifier else { return }
        let sitio = Sitio.porId(response.notification.request.content.userInfo["sitio"] as? String)
        _ = await Lector.script("hogar_app_accion", datos: ["action": id], sitio: sitio)
    }
}

final class AppDelegado: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Avisos.shared.arrancar()   // el delegado de notificaciones debe existir antes de que llegue la respuesta a un botón
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await Avisos.shared.registrar(deviceToken) }
    }
}
