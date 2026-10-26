import Foundation
import CoreLocation
import UIKit
import UserNotifications

/// Presencia que sobrevive al cierre forzado (2026-10-22): monitoreo de regiones (CLCircularRegion) alrededor de cada
/// casa. iOS despierta a la app en segundo plano al cruzar el límite —también tras cerrarla a la fuerza, desde iOS 7.1—
/// y la app avisa a HA con el script `hogar_app_presencia` (→ device_tracker.hogar_app_<persona>), con la sesión del llavero:
/// refresh token del sitio + certificado mTLS si está fuera de casa. Sin URL de webhook secreta que proteger.
@MainActor
final class Geocerca: NSObject, CLLocationManagerDelegate {
    static let compartida = Geocerca()

    struct Zona: Codable {
        let sitio: String
        let lat: Double
        let lon: Double
        let radio: Double
        let persona: String      // slug de person.* del usuario de la app en ese HA
    }

    private let lm = CLLocationManager()
    private(set) var ultimo: String? {
        get { UserDefaults.standard.string(forKey: "geocerca.ultimo") }
        set { UserDefaults.standard.set(newValue, forKey: "geocerca.ultimo") }
    }

    override init() {
        super.init()
        lm.delegate = self   // debe existir apenas arranca la app: iOS entrega el evento de región a este delegado
    }

    var activa: Bool { UserDefaults.standard.bool(forKey: "geocerca.activa") }
    var autorizacion: CLAuthorizationStatus { lm.authorizationStatus }
    var regiones: Int { lm.monitoredRegions.count }

    /// Guarda la zona de un sitio (la arma Casa al conectarse: coordenadas de zone.home y la persona del usuario).
    func guardar(_ z: Zona) {
        var zs = zonas
        zs[z.sitio] = z
        if let d = try? JSONEncoder().encode(zs) { UserDefaults.standard.set(d, forKey: "geocerca.zonas") }
        if activa { monitorear() }
    }

    var zonas: [String: Zona] {
        guard let d = UserDefaults.standard.data(forKey: "geocerca.zonas") else { return [:] }
        return (try? JSONDecoder().decode([String: Zona].self, from: d)) ?? [:]
    }

    func activar(_ si: Bool) {
        UserDefaults.standard.set(si, forKey: "geocerca.activa")
        if si {
            lm.requestAlwaysAuthorization()   // «Siempre»: sin esto iOS no despierta la app al cruzar el límite
            monitorear()
        } else {
            lm.monitoredRegions.forEach { lm.stopMonitoring(for: $0) }
        }
    }

    private func monitorear() {
        // permiso para la bienvenida al llegar (iOS lo pregunta una sola vez)
        if ProcessInfo.processInfo.environment["HOGAR_LLAT"] == nil {   // no en las capturas del simulador
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        let ids = Set(zonas.keys.map { "hogar.\($0)" })
        lm.monitoredRegions.filter { !ids.contains($0.identifier) }.forEach { lm.stopMonitoring(for: $0) }
        for z in zonas.values {
            let r = CLCircularRegion(center: CLLocationCoordinate2D(latitude: z.lat, longitude: z.lon),
                                     radius: min(max(z.radio, 150), lm.maximumRegionMonitoringDistance), identifier: "hogar.\(z.sitio)")
            r.notifyOnEntry = true
            r.notifyOnExit = true
            lm.startMonitoring(for: r)
        }
    }

    // MARK: eventos (iOS puede lanzar la app solo para esto)

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        Task { @MainActor in await self.reportar(region.identifier, dentro: true, ubicacion: manager.location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        Task { @MainActor in await self.reportar(region.identifier, dentro: false, ubicacion: manager.location) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in if self.activa { self.monitorear() } }
    }

    /// Avisa a HA del sitio. Con la app en segundo plano iOS da ~30 s: se pide tiempo extra para terminar el POST.
    func reportar(_ region: String, dentro: Bool, ubicacion: CLLocation?) async {
        guard region.hasPrefix("hogar."), let z = zonas[String(region.dropFirst(6))] else { return }
        let tarea = UIApplication.shared.beginBackgroundTask(withName: "geocerca")
        defer { UIApplication.shared.endBackgroundTask(tarea) }
        let sitio = Sitio.porId(z.sitio)
        if !dentro { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "geocerca.salida.\(z.sitio)") }
        guard let refresh = Llavero.texto("refresh.\(sitio.id)") else { if dentro { bienvenida(z, temp: nil) }; return }
        let (sesion, _) = Red.sesion(identidad: Llavero.identidadGuardada(), espera: 12)
        // al llegar casi siempre se está en el Wi-Fi de la casa; al salir, por Cloudflare
        for base in (dentro ? [sitio.local, sitio.remota] : [sitio.remota, sitio.local]) {
            guard let t = try? await Auth.refrescar(base: base, refresh: refresh, sesion: sesion) else { continue }
            // script del paquete Hogar → evento → device_tracker.hogar_app_<persona> de plantilla (device_tracker.see
            // está obsoleta desde HA 2026.10 y se elimina en 2027.5)
            var datos: [String: Any] = ["persona": z.persona, "dentro": dentro]
            if let u = ubicacion {
                datos["lat"] = u.coordinate.latitude
                datos["lon"] = u.coordinate.longitude
                datos["precision"] = Int(u.horizontalAccuracy)
            }
            var r = URLRequest(url: base.appendingPathComponent("api/services/script/hogar_app_presencia"))
            r.httpMethod = "POST"
            r.setValue("Bearer \(t.access)", forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: datos)
            if let (_, resp) = try? await sesion.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 {
                ultimo = "\(dentro ? "Llegó a" : "Salió de") \(sitio.nombre) · \(Date().formatted(date: .abbreviated, time: .shortened))"
                if dentro { bienvenida(z, temp: await temperatura(base, t.access, sesion)) }
                return
            }
        }
        ultimo = "No se pudo avisar a \(sitio.nombre) (\(dentro ? "llegada" : "salida")) · \(Date().formatted(date: .omitted, time: .shortened))"
        if dentro { bienvenida(z, temp: nil) }
    }

    // MARK: bienvenida (2026-10-23, pedido del dueño)

    static let femeninas: Set<String> = ["antonia", "francisca"]

    /// Notificación local en el teléfono de quien llega: «Ignacio, bienvenido a Terralta» (el hogar de Santiago) o
    /// «Antonia, bienvenida a Bahía Bonita» (la casa de la playa, sitio marbella), con la temperatura de adentro.
    /// Un rebote del borde (salir y volver en menos de 15 min) no es una llegada.
    private func bienvenida(_ z: Zona, temp: Double?) {
        let salida = UserDefaults.standard.double(forKey: "geocerca.salida.\(z.sitio)")
        guard salida == 0 || Date().timeIntervalSince1970 - salida > 15 * 60 else { return }
        let nombre = z.persona.prefix(1).uppercased() + z.persona.dropFirst()
        let o = Self.femeninas.contains(z.persona) ? "a" : "o"
        let grados = temp.map { " Adentro hay \(Fmt.grados($0))." } ?? ""
        let c = UNMutableNotificationContent()
        if z.sitio == "marbella" {
            c.title = "\(nombre), bienvenid\(o) a Bahía Bonita 🌊"
            c.body = "La casa de la playa te estaba esperando.\(grados) Que disfrutes el mar."
        } else {
            c.title = "\(nombre), bienvenid\(o) a Terralta 🏡"
            c.body = "Qué bueno tenerte de vuelta en casa.\(grados)"
        }
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "bienvenida.\(z.sitio)", content: c, trigger: nil))
    }

    /// Temperatura promedio de la casa (el `resumen.temp` del manifiesto es el mismo sensor en los dos sitios).
    private func temperatura(_ base: URL, _ token: String, _ sesion: URLSession) async -> Double? {
        var r = URLRequest(url: base.appendingPathComponent("api/states/sensor.hogar_temperatura_promedio"))
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (d, _) = try? await sesion.data(for: r),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return Double(j["state"] as? String ?? "")
    }
}
