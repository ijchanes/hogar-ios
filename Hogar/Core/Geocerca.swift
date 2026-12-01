import Foundation
import CoreLocation
import MapKit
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

    /// Anillos de llegada (2026-11-24, pedido del dueño): 80 y 25 km alrededor de cada casa, solo para quien programa la
    /// llegada (decisión del dueño: Ignacio). Al entrar, la app calcula la hora de llegada con Apple Maps y HA pregunta
    /// «¿Abro la casa?» (casa_modo.py → llegada()). iOS monitorea hasta 20 regiones: 3 por sitio.
    /// 1.20.0 (2026-11-29, pedido del dueño: «geocercas de distinto tamaño para prender el aire según cómo me voy acercando»):
    /// + 10, 5 y 2 km. Cada cruce hacia adentro manda la llegada estimada (Apple Maps) y HA prende cada A/C cuando la llegada
    /// es menor que lo que esa pieza tarda en enfriarse (clima_terralta.py → preenfriar_eta). 6 regiones por sitio (≤ 20).
    static let anillosKm: [Double] = [80, 25, 10, 5, 2]
    static let personaAnillos = "ignacio"

    private func monitorear() {
        // permiso para la bienvenida al llegar (iOS lo pregunta una sola vez)
        #if !targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["HOGAR_LLAT"] == nil {   // no en las capturas del simulador
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        #endif
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        var regiones: [CLCircularRegion] = []
        for z in zonas.values {
            let c = CLLocationCoordinate2D(latitude: z.lat, longitude: z.lon)
            regiones.append(CLCircularRegion(center: c, radius: min(max(z.radio, 150), lm.maximumRegionMonitoringDistance),
                                             identifier: "hogar.\(z.sitio)"))
            if z.persona == Self.personaAnillos {
                for km in Self.anillosKm {
                    regiones.append(CLCircularRegion(center: c, radius: min(km * 1000, lm.maximumRegionMonitoringDistance),
                                                     identifier: "anillo\(Int(km)).\(z.sitio)"))
                }
            }
        }
        // Partida desde cerca (1.20.0, «estoy en el colegio, cerca, quieto»): dentro de un anillo no se cruza ninguno;
        // las visitas de iOS (llegada/salida de un lugar, bajo consumo) avisan cuándo parte
        if zonas.values.contains(where: { $0.persona == Self.personaAnillos }) { lm.startMonitoringVisits() }
        let ids = Set(regiones.map(\.identifier))
        lm.monitoredRegions.filter { !ids.contains($0.identifier) }.forEach { lm.stopMonitoring(for: $0) }
        for r in regiones {
            r.notifyOnEntry = true
            r.notifyOnExit = true
            lm.startMonitoring(for: r)
        }
    }

    // MARK: eventos (iOS puede lanzar la app solo para esto)

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        Task { @MainActor in
            if region.identifier.hasPrefix("anillo") { await self.anillo(region.identifier, dentro: true, ubicacion: manager.location) }
            else { await self.reportar(region.identifier, dentro: true, ubicacion: manager.location) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        Task { @MainActor in
            if region.identifier.hasPrefix("anillo") { await self.anillo(region.identifier, dentro: false, ubicacion: manager.location) }
            else { await self.reportar(region.identifier, dentro: false, ubicacion: manager.location) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        guard visit.departureDate != .distantFuture else { return }   // solo las salidas
        let lugar = CLLocation(latitude: visit.coordinate.latitude, longitude: visit.coordinate.longitude)
        Task { @MainActor in await self.partida(desde: manager.location ?? lugar) }
    }

    /// Salió de un lugar a menos de 25 km de una casa (y no es la casa): avisa a HA con la llegada estimada.
    func partida(desde u: CLLocation) async {
        for z in zonas.values where z.persona == Self.personaAnillos {
            let d = u.distance(from: CLLocation(latitude: z.lat, longitude: z.lon))
            guard d > max(z.radio, 150) + 150, d < 25_000 else { continue }
            await enviar(z, tipo: "partida", km: Int((d / 1000).rounded(.up)), dentro: true, ubicacion: u)
        }
    }

    /// «Voy a casa» (botón, Siri o Atajos): la casa más cercana con la ubicación de ahora → HA prende lo que haga falta ya.
    func voyACasa() async -> String {
        var u = lm.location
        if u == nil || Date().timeIntervalSince(u!.timestamp) > 300 {
            u = try? await withThrowingTaskGroup(of: CLLocation?.self) { g in
                g.addTask { for try await a in CLLocationUpdate.liveUpdates() { if let l = a.location { return l } }; return nil }
                g.addTask { try await Task.sleep(for: .seconds(10)); return nil }
                let r = try await g.next() ?? nil
                g.cancelAll()
                return r
            } ?? u
        }
        guard let u else { return "No tengo tu ubicación" }
        guard let z = zonas.values.filter({ $0.persona == Self.personaAnillos })
            .min(by: { u.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lon)) < u.distance(from: CLLocation(latitude: $1.lat, longitude: $1.lon)) })
        else { return "La geocerca no está configurada" }
        let km = Int((u.distance(from: CLLocation(latitude: z.lat, longitude: z.lon)) / 1000).rounded(.up))
        let ok = await enviar(z, tipo: "voy", km: km, dentro: true, ubicacion: u)
        return ok ? "Avisé a \(Sitio.porId(z.sitio).nombre): voy a casa" : "No pude avisar a la casa"
    }

    /// Cruce de un anillo de llegada («anillo80.marbella»): minutos a la casa por Apple Maps (con tráfico) o, si no responde,
    /// por la distancia en línea recta × 1,3 a 70 km/h; HA decide si pregunta o adelanta la llegada (script hogar_app_anillo).
    func anillo(_ id: String, dentro: Bool, ubicacion: CLLocation?) async {
        let partes = id.dropFirst("anillo".count).split(separator: ".", maxSplits: 1)
        guard partes.count == 2, let km = Int(partes[0]), let z = zonas[String(partes[1])] else { return }
        await enviar(z, tipo: "anillo", km: km, dentro: dentro, ubicacion: ubicacion)
    }

    @discardableResult
    func enviar(_ z: Zona, tipo: String, km: Int, dentro: Bool, ubicacion: CLLocation?) async -> Bool {
        let tarea = UIApplication.shared.beginBackgroundTask(withName: "anillo")
        defer { UIApplication.shared.endBackgroundTask(tarea) }
        var datos: [String: Any] = ["persona": z.persona, "anillo": km, "dentro": dentro, "tipo": tipo]
        if let u = ubicacion {
            datos["lat"] = u.coordinate.latitude
            datos["lon"] = u.coordinate.longitude
            if dentro { datos["eta"] = await Self.minutosA(z, desde: u) }
        } else if dentro {
            datos["eta"] = Double(km) * 1.3 / 70 * 60
        }
        let sitio = Sitio.porId(z.sitio)
        guard await llamar(sitio, "hogar_app_anillo", datos, bases: [sitio.remota, sitio.local]) else { return false }
        let que = tipo == "voy" ? "Voy a casa" : tipo == "partida" ? "Partió a \(km) km" : "\(dentro ? "Entró a" : "Salió de") \(km) km"
        ultimo = "\(que) de \(sitio.nombre) · \(Date().formatted(date: .omitted, time: .shortened))"
        return true
    }

    static func minutosA(_ z: Zona, desde u: CLLocation) async -> Double {
        let destino = CLLocation(latitude: z.lat, longitude: z.lon)
        let recta = u.distance(from: destino) / 1000 * 1.3 / 70 * 60
        let pedido = MKDirections.Request()
        pedido.source = MKMapItem(placemark: MKPlacemark(coordinate: u.coordinate))
        pedido.destination = MKMapItem(placemark: MKPlacemark(coordinate: destino.coordinate))
        pedido.transportType = .automobile
        pedido.departureDate = Date()
        let tiempo = try? await withThrowingTaskGroup(of: TimeInterval?.self) { g in
            g.addTask { try await MKDirections(request: pedido).calculateETA().expectedTravelTime }
            g.addTask { try await Task.sleep(for: .seconds(8)); return nil }
            let r = try await g.next() ?? nil
            g.cancelAll()
            return r
        }
        return tiempo.map { ($0 / 60).rounded() } ?? recta.rounded()
    }

    /// POST a un script del HA del sitio con la sesión del llavero (refresh token + mTLS fuera de casa).
    private func llamar(_ sitio: Sitio, _ script: String, _ datos: [String: Any], bases: [URL]) async -> Bool {
        guard let refresh = Llavero.texto("refresh.\(sitio.id)") else { return false }
        let (sesion, _) = Red.sesion(identidad: Llavero.identidadGuardada(), espera: 12)
        for base in bases {
            guard let t = try? await Auth.refrescar(base: base, refresh: refresh, sesion: sesion) else { continue }
            var r = URLRequest(url: base.appendingPathComponent("api/services/script/\(script)"))
            r.httpMethod = "POST"
            r.setValue("Bearer \(t.access)", forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: datos)
            if let (_, resp) = try? await sesion.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 { return true }
        }
        return false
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
