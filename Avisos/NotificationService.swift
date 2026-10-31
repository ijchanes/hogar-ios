import UserNotifications

/// Extensión de avisos (2026-10-25): un aviso con botones (`acciones` = [{id, titulo}] fuera de «aps», mutable-content)
/// registra su categoría antes de mostrarse —como hace la app de HA— para que los botones aparezcan sin categorías fijas.
/// 2026-10-31: un aviso con `imagen` (= [URL local, URL de Cloudflare], la foto que analizó la IA de las cámaras,
/// ha_automations/camaras_ia.py → stacks/hogar-push) se muestra con la foto: la baja de la IP local de HA y, si no
/// responde (fuera de casa), de Cloudflare con el certificado de cliente del llavero compartido con la app.
final class NotificationService: UNNotificationServiceExtension {
    private var entregar: ((UNNotificationContent) -> Void)?
    private var contenido: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler entregar: @escaping (UNNotificationContent) -> Void) {
        guard let c = request.content.mutableCopy() as? UNMutableNotificationContent else {
            entregar(request.content)
            return
        }
        self.entregar = entregar
        contenido = c
        Task {
            if let urls = c.userInfo["imagen"] as? [String], let adjunto = await Self.foto(urls) {
                c.attachments = [adjunto]
            }
            if let lista = c.userInfo["acciones"] as? [[String: Any]], !lista.isEmpty {
                await Self.categoria(lista, c)
            }
            self.entregar?(c)
            self.entregar = nil
        }
    }

    /// iOS corta la extensión a los ~30 s: se entrega lo que haya (sin foto antes que nada)
    override func serviceExtensionTimeWillExpire() {
        if let c = contenido { entregar?(c) }
        entregar = nil
    }

    private static func foto(_ urls: [String]) async -> UNNotificationAttachment? {
        let identidad = Llavero.identidadGuardada()
        for (i, u) in urls.enumerated() {
            guard let url = URL(string: u) else { continue }
            let (sesion, _) = Red.sesion(identidad: identidad, espera: i == 0 ? 3 : 10)   // local corto, Cloudflare más
            guard let (data, resp) = try? await sesion.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200, data.count > 1000 else { continue }
            let archivo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
            guard (try? data.write(to: archivo)) != nil else { continue }
            return try? UNNotificationAttachment(identifier: "foto", url: archivo)
        }
        return nil
    }

    private static func categoria(_ lista: [[String: Any]], _ c: UNMutableNotificationContent) async {
        // sin .foreground: el botón corre en segundo plano (la app llama al script de HA sin abrirse)
        let acciones = lista.compactMap { a -> UNNotificationAction? in
            guard let id = a["id"] as? String else { return nil }
            return UNNotificationAction(identifier: id, title: a["titulo"] as? String ?? id, options: [])
        }
        let nombre = "hogar." + acciones.map(\.identifier).joined(separator: ".")
        let centro = UNUserNotificationCenter.current()
        let ya = await centro.notificationCategories()
        var todas = ya.filter { $0.identifier != nombre }
        todas.insert(UNNotificationCategory(identifier: nombre, actions: acciones, intentIdentifiers: []))
        centro.setNotificationCategories(todas)
        c.categoryIdentifier = nombre
        // setNotificationCategories no avisa cuándo termina: un respiro antes de entregar
        try? await Task.sleep(for: .milliseconds(300))
    }
}
