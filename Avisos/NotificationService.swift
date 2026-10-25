import UserNotifications

/// Extensión de avisos (2026-10-25): un aviso con botones (`acciones` = [{id, titulo}] fuera de «aps», mutable-content)
/// registra su categoría antes de mostrarse —como hace la app de HA— para que los botones aparezcan sin categorías fijas.
final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(_ request: UNNotificationRequest, withContentHandler entregar: @escaping (UNNotificationContent) -> Void) {
        guard let c = request.content.mutableCopy() as? UNMutableNotificationContent,
              let lista = request.content.userInfo["acciones"] as? [[String: Any]], !lista.isEmpty else {
            entregar(request.content)
            return
        }
        // sin .foreground: el botón corre en segundo plano (la app llama al script de HA sin abrirse)
        let acciones = lista.compactMap { a -> UNNotificationAction? in
            guard let id = a["id"] as? String else { return nil }
            return UNNotificationAction(identifier: id, title: a["titulo"] as? String ?? id, options: [])
        }
        let categoria = "hogar." + acciones.map(\.identifier).joined(separator: ".")
        let centro = UNUserNotificationCenter.current()
        centro.getNotificationCategories { ya in
            var todas = ya.filter { $0.identifier != categoria }
            todas.insert(UNNotificationCategory(identifier: categoria, actions: acciones, intentIdentifiers: []))
            centro.setNotificationCategories(todas)
            c.categoryIdentifier = categoria
            // setNotificationCategories no avisa cuándo termina: un respiro antes de entregar
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { entregar(c) }
        }
    }
}
