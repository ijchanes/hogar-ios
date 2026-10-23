import Foundation
import CoreLocation
import UIKit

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
        guard let refresh = Llavero.texto("refresh.\(sitio.id)") else { return }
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
                return
            }
        }
        ultimo = "No se pudo avisar a \(sitio.nombre) (\(dentro ? "llegada" : "salida")) · \(Date().formatted(date: .omitted, time: .shortened))"
    }
}
