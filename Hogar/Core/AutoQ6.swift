import Foundation
import CoreBluetooth
import CoreLocation
import UIKit
import Observation

/// Audi Q6 desde el iPhone (2026-10-30, pedido del dueño: «no depender del Otto», que queda como tablet de respaldo).
///
/// - **OBD:** la app es un tubo ELM327 por Bluetooth LE hacia el adaptador del auto (`IOS-Vlink`). Al encender el auto
///   el adaptador aparece e iOS conecta solo (conexión pendiente + restauración del estado de Core Bluetooth, también
///   con la app en segundo plano). Cada `cada` s corre los grupos del manifiesto (`auto.obd`: comandos AT y pedidos UDS)
///   y sube las respuestas **crudas** a HA (script `hogar_app_auto`, tipo `obd`). Las decodifica stacks/otto-telemetria:
///   cambiar un pedido o una fórmula no exige recompilar.
/// - **GPS del viaje:** mientras el auto está encendido (adaptador conectado o CarPlay) actualiza la ubicación en segundo
///   plano y la manda cada ~10 s (tipo `gps` → device_tracker.audi_q6). Eso además mantiene viva la app entre lecturas.
/// - **CarPlay:** la acción «Audi Q6: CarPlay» (AutoIntents.swift) la corre un atajo de iOS al conectar/desconectar
///   (tipo `carplay` → binary_sensor.audi_q6_carplay): el estado «en marcha» llega al instante.
/// - **Cola sin señal** (2026-10-31: Entel cortó la conexión a Cloudflare un viaje entero y se perdió): lecturas OBD y
///   puntos GPS que no se pudieron enviar quedan en un archivo y se mandan en orden (lo atrasado primero) al volver la red.
/// El adaptador acepta una sola conexión: con el iPhone conectado, Car Scanner del Otto no lo alcanza (acordado).
@MainActor @Observable
final class AutoQ6: NSObject {
    static let compartido = AutoQ6()

    struct OBD: Codable {
        let adaptador: String
        let cada: Double
        let inicio: [String]
        let grupos: [Grupo]
        /// voltaje del adaptador (`ATRV`, pin 16) desde el que el auto se da por encendido (DC/DC cargando la 12 V)
        let encendido: Double?
        /// auto apagado: tras una lectura se suelta el adaptador por estos segundos
        let pausaApagado: Double?
        struct Grupo: Codable { let tx: String; let at: [String]; let pedidos: [String] }
        enum CodingKeys: String, CodingKey { case adaptador, cada, inicio = "init", grupos, encendido, pausaApagado = "pausa_apagado" }
    }

    // estado para Ajustes
    private(set) var estado = "Apagado"
    private(set) var ultimoEnvio: Date?
    private(set) var ultimoError: String?
    private(set) var porEnviar = 0

    var activo: Bool { UserDefaults.standard.bool(forKey: "auto.activo") }

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var periferico: CBPeripheral?
    @ObservationIgnored private var escribir: CBCharacteristic?
    @ObservationIgnored private var leer: CBCharacteristic?
    @ObservationIgnored private var buffer = ""
    @ObservationIgnored private var espera: CheckedContinuation<String, Never>?
    @ObservationIgnored private var sesion: Task<Void, Never>?
    @ObservationIgnored private var pausaHasta = Date.distantPast
    @ObservationIgnored private let gps = CLLocationManager()
    @ObservationIgnored private var gpsActivo = false
    @ObservationIgnored private var carplay = false
    @ObservationIgnored private var ultimoGps: (t: Date, l: CLLocation)?
    @ObservationIgnored private var token: (base: URL, access: String, vence: Date)?
    @ObservationIgnored private var pendientes: [[String: Any]] = []
    /// Una sola vuelta vacía la cola: el GPS y el OBD llaman a `reportar` a la vez y dos vueltas mandaban el mismo
    /// dato y el segundo `removeFirst` caía sobre la cola vacía (cierre de la 0.14.2, 31-oct)
    @ObservationIgnored private var vaciando = false
    @ObservationIgnored private var vigia: Task<Void, Never>?

    /// Lo que no se pudo enviar (OBD y GPS, en orden). Tope ~2 h de viaje: lo más viejo se descarta primero.
    private static let maxPendientes = 1000
    private static let archivoPendientes = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("auto-pendientes.json")

    override init() {
        super.init()
        gps.delegate = self
        gps.activityType = .automotiveNavigation
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.distanceFilter = 20
        gps.pausesLocationUpdatesAutomatically = false
        if let d = try? Data(contentsOf: Self.archivoPendientes),
           let l = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] { pendientes = l }
        porEnviar = pendientes.count
        if activo { encender() }
    }

    // MARK: configuración

    private var config: OBD? {
        guard let d = UserDefaults.standard.data(forKey: "auto.obd") else { return nil }
        return try? JSONDecoder().decode(OBD.self, from: d)
    }
    private var sitio: Sitio { Sitio.porId(UserDefaults.standard.string(forKey: "auto.sitio")) }

    /// La guarda Casa al bajar el manifiesto (si el sitio tiene auto y el usuario está autorizado): iOS puede lanzar la
    /// app en segundo plano por el Bluetooth sin que la interfaz cargue nada.
    func configurar(_ o: OBD, sitio: String) {
        if let d = try? JSONEncoder().encode(o) { UserDefaults.standard.set(d, forKey: "auto.obd") }
        UserDefaults.standard.set(sitio, forKey: "auto.sitio")
    }

    func activar(_ si: Bool) {
        UserDefaults.standard.set(si, forKey: "auto.activo")
        if si {
            gps.requestAlwaysAuthorization()   // el GPS del viaje corre con la app en segundo plano
            encender()
        } else {
            sesion?.cancel()
            if let p = periferico { central?.cancelPeripheralConnection(p) }
            detenerGPS()
            gps.stopMonitoringSignificantLocationChanges()
            estado = "Apagado"
        }
    }

    private func encender() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: nil,
                                       options: [CBCentralManagerOptionRestoreIdentifierKey: "cl.terralta.hogar.auto"])
        }
        // cambios significativos de ubicación: despiertan la app (también cerrada) para reintentar la conexión
        if gps.authorizationStatus == .authorizedAlways { gps.startMonitoringSignificantLocationChanges() }
        conectar()
    }

    /// Olvida el adaptador guardado (si se cambia por otro) y busca de nuevo por nombre.
    func olvidarAdaptador() {
        UserDefaults.standard.removeObject(forKey: "auto.periferico")
        if let p = periferico { central?.cancelPeripheralConnection(p) }
        periferico = nil
        conectar()
    }

    // MARK: CarPlay (atajo de iOS)

    func carplay(_ conectado: Bool) async {
        carplay = conectado
        if conectado {
            pausaHasta = .distantPast
            if activo { encender(); iniciarGPS(); vigilarAdaptador() }
        } else {
            vigia?.cancel(); vigia = nil
            if sesion == nil { detenerGPS() }
        }
        await reportar(["tipo": "carplay", "conectado": conectado])
    }

    /// Escaneo preventivo (2026-10-31, pedido del dueño: con CarPlay ya enchufado el adaptador a veces no conectaba).
    /// Con CarPlay conectado el auto está encendido: si el adaptador no está conectado, cada 20 s se cancela la conexión
    /// pendiente (iOS a veces no la concreta) y se escanea de nuevo. El GPS del viaje mantiene viva la app en el fondo.
    private func vigilarAdaptador() {
        vigia?.cancel()
        vigia = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self, !Task.isCancelled, self.carplay, self.activo else { return }
                if self.periferico?.state != .connected { self.reintentar() }
            }
        }
    }

    private func reintentar() {
        guard let c = central, c.state == .poweredOn else { return }
        if let p = periferico, p.state == .connecting { c.cancelPeripheralConnection(p) }
        pausaHasta = .distantPast
        if c.isScanning { c.stopScan() }
        // además de la conexión pendiente por identificador: un escaneo por los servicios ELM327 (por nombre al frente)
        let enFrente = UIApplication.shared.applicationState == .active
        c.scanForPeripherals(withServices: enFrente ? nil : Self.serviciosELM)
        conectar()
        estado = "Buscando el adaptador (CarPlay)…"
    }

    // MARK: Bluetooth

    static let serviciosELM = ["FFF0", "FFE0", "18F0", "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"].map { CBUUID(string: $0) }

    private func conectar() {
        guard activo, let c = central, c.state == .poweredOn, Date() >= pausaHasta else { return }
        if let p = periferico, p.state == .connected || p.state == .connecting { return }
        if let id = UserDefaults.standard.string(forKey: "auto.periferico").flatMap(UUID.init),
           let p = c.retrievePeripherals(withIdentifiers: [id]).first {
            periferico = p
            p.delegate = self
            c.connect(p)   // pendiente: iOS conecta cuando el adaptador aparezca (auto encendido), sin plazo
            estado = "Esperando el auto"
        } else if !c.isScanning {
            // la primera vez se busca por nombre. En segundo plano iOS exige UUID de servicio: se piden los de los
            // adaptadores ELM327 BLE conocidos (Vgate/vLinker y genéricos), así no hace falta abrir la app en el auto
            let enFrente = UIApplication.shared.applicationState == .active
            c.scanForPeripherals(withServices: enFrente ? nil : Self.serviciosELM)
            estado = "Buscando \(config?.adaptador ?? "el adaptador")…"
        }
    }

    private func preparado(_ p: CBPeripheral) {
        guard escribir != nil, leer != nil, sesion == nil else { return }
        estado = "Conectado al auto"
        sesion = Task { await self.leerAuto() }
    }

    /// Un comando al ELM327 → su respuesta hasta el «>» (sin el eco ni el prompt).
    private func enviar(_ cmd: String, espera seg: Double = 2) async -> String {
        guard let p = periferico, let w = escribir, p.state == .connected else { return "" }
        buffer = ""
        espera?.resume(returning: "")
        let datos = Data((cmd + "\r").utf8)
        p.writeValue(datos, for: w, type: w.properties.contains(.write) ? .withResponse : .withoutResponse)
        let plazo = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seg))
            guard !Task.isCancelled else { return }
            self?.terminar(timeout: true)
        }
        let r = await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in espera = c }
        plazo.cancel()
        return r
    }

    private func terminar(timeout: Bool = false) {
        guard let c = espera else { return }
        espera = nil
        let texto = buffer.replacingOccurrences(of: ">", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        buffer = ""
        c.resume(returning: timeout && texto.isEmpty ? "TIMEOUT" : texto)
    }

    private func leerAuto() async {
        guard let o = config else { estado = "Falta el manifiesto (abrir la app en casa)"; sesion = nil; return }
        for c in o.inicio { _ = await enviar(c, espera: c == "ATZ" ? 3 : 2) }
        var vacias = 0
        while !Task.isCancelled, periferico?.state == .connected {
            // auto apagado (1-nov, pedido del dueño): el OBD tiene 12 V siempre y el gateway contesta aunque el auto esté
            // apagado (los pedidos despiertan el bus CAN). Con el iPhone cerca (bodega) la app lo mantenía despierto
            // sin fin. El `ATRV` lo contesta el adaptador sin tocar el bus: bajo `encendido` (sin DC/DC) se hace una
            // sola lectura y se suelta el adaptador por `pausaApagado`. Con CarPlay siempre se lee
            let atrv = await enviar("ATRV", espera: 1)
            let voltaje = Double(atrv.filter { $0.isNumber || $0 == "." })
            let apagado = !carplay && (voltaje ?? .infinity) < (o.encendido ?? 13.0)
            if !apagado { iniciarGPS() }
            var crudo: [String: String] = ["ELM:ATRV": atrv]
            for g in o.grupos {
                for c in g.at { _ = await enviar(c) }
                for p in g.pedidos { crudo["\(g.tx):\(p)"] = await enviar(p, espera: 3) }
            }
            // el auto apagado no contesta (NO DATA / CAN ERROR): 3 vueltas sin nada → se suelta el adaptador por 10 min
            // (si sigue alimentado no se reconecta en bucle); CarPlay o un cambio de ubicación lo retoman antes
            let alguna = crudo.values.contains { $0.contains("62") || $0.contains("41") }
            vacias = alguna ? 0 : vacias + 1
            if alguna {
                await reportar(["tipo": "obd", "crudo": crudo, "t": Date().timeIntervalSince1970])
            }
            if apagado {
                estado = "Auto apagado: una lectura y pausa"
                pausaHasta = Date().addingTimeInterval(o.pausaApagado ?? 3600)
                if let p = periferico { central?.cancelPeripheralConnection(p) }
                break
            } else if !alguna && vacias >= 3 {
                estado = "El auto no contesta (apagado)"
                pausaHasta = Date().addingTimeInterval(600)
                if let p = periferico { central?.cancelPeripheralConnection(p) }
                break
            }
            // en segundo plano iOS suspende la app y un sleep de `cada` s se estiraba a ~5 min (30-oct: lecturas y GPS a
            // saltos): la espera se hace con «ATRV» cada 2 s; cada respuesta del adaptador por BLE despierta la app
            // (modo bluetooth-central) y con ella siguen llegando las ubicaciones del GPS
            let hasta = Date().addingTimeInterval(o.cada)
            while Date() < hasta, !Task.isCancelled, periferico?.state == .connected {
                _ = await enviar("ATRV", espera: 1)
                try? await Task.sleep(for: .seconds(2))
            }
        }
        sesion = nil
        if !carplay { detenerGPS() }
    }

    // MARK: GPS del viaje

    private func iniciarGPS() {
        guard !gpsActivo, gps.authorizationStatus == .authorizedAlways else { return }
        gps.allowsBackgroundLocationUpdates = true
        gps.showsBackgroundLocationIndicator = false
        gps.startUpdatingLocation()
        gpsActivo = true
    }

    private func detenerGPS() {
        guard gpsActivo else { return }
        gps.stopUpdatingLocation()
        gps.allowsBackgroundLocationUpdates = false
        gpsActivo = false
    }

    private func nuevaUbicacion(_ l: CLLocation) async {
        if !gpsActivo {   // cambio significativo con el auto quieto: solo reintenta el Bluetooth
            conectar()
            return
        }
        guard l.horizontalAccuracy >= 0, l.horizontalAccuracy <= 100 else { return }
        if let u = ultimoGps, l.timestamp.timeIntervalSince(u.t) < 10, l.distance(from: u.l) < 150 { return }
        ultimoGps = (l.timestamp, l)
        await reportar(["tipo": "gps", "lat": l.coordinate.latitude, "lon": l.coordinate.longitude,
                        "precision": Int(l.horizontalAccuracy),
                        "velocidad": l.speed >= 0 ? Int((l.speed * 3.6).rounded()) : 0,
                        "rumbo": l.course >= 0 ? Int(l.course) : 0, "t": l.timestamp.timeIntervalSince1970])
    }

    // MARK: HA

    /// OBD y GPS pasan por la cola (si algo quedó atrasado, lo nuevo va detrás); CarPlay se manda directo y no se guarda
    /// (atrasado ya no sirve). Cada envío que funciona vacía la cola, hasta 40 por vez para no frenar la lectura.
    private func reportar(_ datos: [String: Any]) async {
        let tarea = UIApplication.shared.beginBackgroundTask(withName: "auto")
        defer { UIApplication.shared.endBackgroundTask(tarea) }
        if ["obd", "gps"].contains(datos["tipo"] as? String ?? "") {
            pendientes.append(datos)
            if pendientes.count > Self.maxPendientes { pendientes.removeFirst(pendientes.count - Self.maxPendientes) }
        } else {
            guard await enviar(datos) else { return }
        }
        porEnviar = pendientes.count
        guard !vaciando else { guardarPendientes(); return }
        vaciando = true
        defer { vaciando = false }
        var enviados = 0
        while enviados < 40, let d = pendientes.first {
            guard await enviar(d) else { break }
            if !pendientes.isEmpty { pendientes.removeFirst() }
            enviados += 1
        }
        porEnviar = pendientes.count
        guardarPendientes()
    }

    private func guardarPendientes() {
        if let d = try? JSONSerialization.data(withJSONObject: pendientes) {
            try? d.write(to: Self.archivoPendientes, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// POST al script del paquete Hogar con la sesión del llavero (refresh token del sitio; mTLS fuera de casa).
    private func enviar(_ datos: [String: Any]) async -> Bool {
        let s = sitio
        guard let refresh = Llavero.texto("refresh.\(s.id)") else { ultimoError = "Sin sesión en \(s.nombre)"; return false }
        let (sesion, _) = Red.sesion(identidad: Llavero.identidadGuardada(), espera: 8)
        let bases = token.map { t in [t.base] + [s.local, s.remota].filter { $0 != t.base } } ?? [s.local, s.remota]
        var causa = ""   // de la URL de afuera: «tiempo de espera» = la red (Entel, 31-oct); un código = Cloudflare/HA
        for base in bases {
            if token?.base != base || (token?.vence ?? .distantPast) < Date() {
                do {
                    let t = try await Auth.refrescar(base: base, refresh: refresh, sesion: sesion)
                    token = (base, t.access, t.vence)
                } catch {
                    if base == s.remota { causa = Self.causa(error) }
                    continue
                }
            }
            guard let t = token else { continue }
            var r = URLRequest(url: base.appendingPathComponent("api/services/script/hogar_app_auto"))
            r.httpMethod = "POST"
            r.setValue("Bearer \(t.access)", forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: datos)
            do {
                let (_, resp) = try await sesion.data(for: r)
                let codigo = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if codigo == 200 {
                    ultimoEnvio = Date(); ultimoError = nil
                    return true
                }
                if base == s.remota { causa = "HTTP \(codigo)" }
            } catch {
                if base == s.remota { causa = Self.causa(error) }
            }
            token = nil
        }
        ultimoError = "No se pudo avisar a \(s.nombre)\(causa.isEmpty ? "" : " (\(causa))") · "
            + Date().formatted(date: .omitted, time: .shortened)
        return false
    }

    private static func causa(_ e: Error) -> String {
        switch (e as? URLError)?.code {
        case .timedOut?: return "tiempo de espera"
        case .notConnectedToInternet?, .networkConnectionLost?: return "sin red"
        case .cannotFindHost?, .dnsLookupFailed?: return "DNS"
        case .secureConnectionFailed?, .clientCertificateRejected?, .clientCertificateRequired?: return "certificado"
        default: return e.localizedDescription
        }
    }
}

// MARK: delegados (Core Bluetooth y Core Location entregan en el hilo principal: cola nil / delegado creado en él)

extension AutoQ6: CBCentralManagerDelegate, CBPeripheralDelegate, CLLocationManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ c: CBCentralManager) {
        MainActor.assumeIsolated {
            if c.state == .poweredOn { conectar() } else { estado = "Bluetooth apagado" }
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, willRestoreState dict: [String: Any]) {
        MainActor.assumeIsolated {
            if let p = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first {
                periferico = p
                p.delegate = self
                if p.state == .connected { p.discoverServices(nil) }
            }
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        MainActor.assumeIsolated {
            let nombre = p.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
            guard let n = nombre, n == (config?.adaptador ?? "IOS-Vlink") else { return }
            c.stopScan()
            UserDefaults.standard.set(p.identifier.uuidString, forKey: "auto.periferico")
            periferico = p
            p.delegate = self
            c.connect(p)
            estado = "Conectando con \(n)…"
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        MainActor.assumeIsolated {
            if c.isScanning { c.stopScan() }
            escribir = nil; leer = nil
            p.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            sesion?.cancel(); sesion = nil
            terminar()
            escribir = nil; leer = nil
            if !carplay { detenerGPS() }
            estado = Date() < pausaHasta ? "En pausa (auto apagado)" : "Esperando el auto"
            conectar()   // vuelve a quedar pendiente
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { conectar() }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated { p.services?.forEach { p.discoverCharacteristics(nil, for: $0) } }
    }

    /// El adaptador expone una característica para escribir y otra (o la misma) que notifica: se toman las primeras
    /// que sirvan, preferentemente del mismo servicio.
    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        MainActor.assumeIsolated {
            let cs = s.characteristics ?? []
            let w = cs.first { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) }
            let n = cs.first { $0.properties.contains(.notify) }
            guard let w, let n, escribir == nil || leer == nil else { return }
            escribir = w; leer = n
            p.setNotifyValue(true, for: n)
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated { if ch.isNotifying { preparado(p) } }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard let d = ch.value, let s = String(data: d, encoding: .ascii) else { return }
            buffer += s
            if buffer.contains(">") { terminar() }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations ls: [CLLocation]) {
        guard let l = ls.last else { return }
        Task { @MainActor in await self.nuevaUbicacion(l) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in
            if self.activo, m.authorizationStatus == .authorizedAlways { m.startMonitoringSignificantLocationChanges() }
        }
    }
}
