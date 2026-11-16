import Foundation
import CoreBluetooth
import Network
import CoreLocation
import UIKit
import AVFoundation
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
        /// segundos que, con el auto apagado, se sigue conectado mirando solo el voltaje (`ATRV`, no toca el bus) para leer apenas arranque
        /// (2026-11-14: el Edge no tiene CarPlay y la pausa de 1 h lo dejaba ciego al salir)
        let vigilarApagado: Double?
        struct Grupo: Codable { let tx: String; let at: [String]; let pedidos: [String] }
        enum CodingKeys: String, CodingKey { case adaptador, cada, inicio = "init", grupos, encendido, pausaApagado = "pausa_apagado", vigilarApagado = "vigilar_apagado" }
    }

    /// Un auto del sitio con su adaptador (2026-11-13, app ≥ 0.36): el manifiesto trae uno por auto; la app lee el VIN
    /// del adaptador que conecta (modo 09 PID 02) y elige la configuración de ese auto.
    struct Cfg: Codable { let id: String; let vin: String?; let nombre: String; let obd: OBD }

    // estado para Ajustes
    private(set) var estado = "Apagado"
    /// Auto reconocido en la conexión actual (nombre), para Ajustes
    private(set) var conectadoA: String?
    private(set) var ultimoEnvio: Date?
    private(set) var ultimoError: String?
    private(set) var porEnviar = 0

    var activo: Bool { UserDefaults.standard.bool(forKey: "auto.activo") }

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var periferico: CBPeripheral?
    /// adaptadores conocidos en espera de conexión (uno por auto) y el auto de la conexión actual
    @ObservationIgnored private var candidatos: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var actual: Cfg?
    @ObservationIgnored private var escribir: CBCharacteristic?
    @ObservationIgnored private var leer: CBCharacteristic?
    @ObservationIgnored private var buffer = ""
    @ObservationIgnored private var espera: CheckedContinuation<String, Never>?
    @ObservationIgnored private var sesion: Task<Void, Never>?
    @ObservationIgnored private var pausaHasta = Date.distantPast
    @ObservationIgnored private let gps = CLLocationManager()
    @ObservationIgnored private var gpsActivo = false
    @ObservationIgnored private var carplay = false
    @ObservationIgnored private var audioCarplay = false
    @ObservationIgnored private var ultimoSondeo = Date.distantPast
    /// última vez que el motor estaba andando (voltaje de carga o RPM > 300). 2026-11-15: el start-stop del Edge apaga el motor
    /// en cada semáforo (RPM 0, 12,1 V) y la app lo daba por apagado → soltaba el adaptador a mitad de viaje
    @ObservationIgnored private var ultimoMotor = Date.distantPast
    @ObservationIgnored private var ultimoGps: (t: Date, l: CLLocation)?
    @ObservationIgnored private var token: (base: URL, access: String, vence: Date)?
    @ObservationIgnored private let monitorRed = NWPathMonitor()
    @ObservationIgnored private var pendientes: [[String: Any]] = []
    /// último CarPlay que no se pudo avisar (2026-11-15: en el subterráneo sin señal se perdió la desconexión y la casa
    /// siguió viendo el Audi «encendido» horas). Solo vale el último; se reintenta con la cola, al volver la red
    @ObservationIgnored private var carplayPendiente: [String: Any]?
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
        vigilarCola()
        vigilarAudio()
        if activo { encender() }
    }

    // MARK: configuración

    /// Los autos que este usuario puede leer (los guarda Casa al bajar el manifiesto).
    private var cfgs: [Cfg] {
        if let d = UserDefaults.standard.data(forKey: "auto.cfg"), let l = try? JSONDecoder().decode([Cfg].self, from: d) { return l }
        // manifiesto de antes del 0.36: un solo auto (el Q6)
        if let d = UserDefaults.standard.data(forKey: "auto.obd"), let o = try? JSONDecoder().decode(OBD.self, from: d) {
            return [Cfg(id: "q6", vin: nil, nombre: "Audi Q6", obd: o)]
        }
        return []
    }
    private var adaptador: String { cfgs.first?.obd.adaptador ?? "IOS-Vlink" }
    private var sitio: Sitio { Sitio.porId(UserDefaults.standard.string(forKey: "auto.sitio")) }

    /// adaptador (UUID en este iPhone) → id del auto, o «-» si es de un auto que este usuario no lee
    private var mapa: [String: String] {
        get { (UserDefaults.standard.dictionary(forKey: "auto.mapa") as? [String: String]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "auto.mapa") }
    }

    /// La guarda Casa al bajar el manifiesto (si el sitio tiene autos y el usuario está autorizado): iOS puede lanzar la
    /// app en segundo plano por el Bluetooth sin que la interfaz cargue nada.
    func configurar(autos: [Cfg], sitio: String) {
        if let d = try? JSONEncoder().encode(autos) { UserDefaults.standard.set(d, forKey: "auto.cfg") }
        UserDefaults.standard.set(sitio, forKey: "auto.sitio")
        // el adaptador que ya estaba guardado (antes del 0.36 había un solo auto, el Q6) queda asignado al Q6
        if let u = UserDefaults.standard.string(forKey: "auto.periferico"), mapa[u] == nil, autos.contains(where: { $0.id == "q6" }) {
            mapa[u] = "q6"
        }
    }

    /// «Conectar a» (Ajustes, 2026-11-13): «auto» = el primer adaptador que aparezca (de cualquiera de los autos) o el id de un
    /// auto para conectarse solo a su adaptador (los dos autos duermen en el mismo garage y el iPhone conectaba antes al otro).
    var destino: String {
        get { UserDefaults.standard.string(forKey: "auto.destino") ?? "auto" }
        set { UserDefaults.standard.set(newValue, forKey: "auto.destino") }
    }

    /// Cambia el destino: suelta el adaptador que esté conectado si no es el elegido y deja pendiente solo el del auto elegido.
    func elegirDestino(_ id: String) {
        destino = id
        if let p = periferico, p.state != .disconnected, id != "auto", mapa[p.identifier.uuidString] != id {
            central?.cancelPeripheralConnection(p)
        }
        candidatos.values.filter { $0.state == .connecting && (id != "auto") && mapa[$0.identifier.uuidString] != id }
            .forEach { central?.cancelPeripheralConnection($0) }
        sesion?.cancel(); sesion = nil
        actual = nil; conectadoA = nil
        pausaHasta = .distantPast
        if central?.isScanning == true { central?.stopScan() }
        estado = id == "auto" ? "Buscando el auto…" : "Esperando el adaptador elegido"
        conectar()
    }

    /// Modo «Explorar» (Ajustes): en la próxima conexión con el auto encendido lee el VIN, los PID soportados y pedidos de
    /// prueba de Ford, y los sube a HA para decidir qué mostrar (se apaga solo al terminar).
    var explorar: Bool {
        get { UserDefaults.standard.bool(forKey: "auto.explorar") }
        set { UserDefaults.standard.set(newValue, forKey: "auto.explorar") }
    }

    func activar(_ si: Bool) {
        UserDefaults.standard.set(si, forKey: "auto.activo")
        if si {
            gps.requestAlwaysAuthorization()   // el GPS del viaje corre con la app en segundo plano
            encender()
        } else {
            sesion?.cancel()
            if let p = periferico { central?.cancelPeripheralConnection(p) }
            candidatos.values.forEach { central?.cancelPeripheralConnection($0) }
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

    /// «Seguir la carga» (2026-11-16): conecta el adaptador aunque no haya CarPlay. Cargando, el DC/DC del auto mantiene
    /// los 12 V sobre `encendido`, así que el bucle de lectura sigue solo mientras dure la carga (curva para otto-telemetria)
    func seguirCarga() {
        pausaHasta = .distantPast
        estado = "Buscando el adaptador para seguir la carga…"
        encender()
    }

    /// Olvida los adaptadores guardados (si se cambian por otros) y busca de nuevo por nombre.
    func olvidarAdaptador() {
        UserDefaults.standard.removeObject(forKey: "auto.periferico")
        UserDefaults.standard.removeObject(forKey: "auto.mapa")
        if let p = periferico { central?.cancelPeripheralConnection(p) }
        candidatos.values.forEach { central?.cancelPeripheralConnection($0) }
        candidatos = [:]
        periferico = nil
        actual = nil
        conectar()
    }

    // MARK: CarPlay por la salida de audio (refuerzo del atajo, 2026-11-14)

    /// Sin el atajo de Atajos (o si no corrió), CarPlay se detecta porque iOS cambia la salida de audio a «audio del auto»
    /// (`.carAudio`). Solo cuenta con la app viva (en segundo plano la despiertan el GPS o el Bluetooth); con dos autos y sin
    /// «Conectar a» elegido no se sabe cuál es y solo vale el atajo.
    private func vigilarAudio() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.revisarAudio() }
        }
        revisarAudio()
    }

    private func revisarAudio() {
        let enAuto = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio }
        guard enAuto != audioCarplay else { return }
        audioCarplay = enAuto
        guard enAuto != carplay else { return }   // el atajo ya lo avisó
        let todos = cfgs
        let id = todos.count == 1 ? todos[0].id : (destino != "auto" ? destino : nil)
        guard let id, activo else { return }
        Task { await carplay(enAuto, auto: id) }
    }

    // MARK: CarPlay (atajo de iOS)

    func carplay(_ conectado: Bool, auto: String = "q6") async {
        carplay = conectado
        if conectado {
            actual = cfgs.first { $0.id == auto } ?? actual
            pausaHasta = .distantPast
            if activo { encender(); iniciarGPS(); vigilarAdaptador() }
        } else {
            vigia?.cancel(); vigia = nil
            if sesion == nil { detenerGPS() }
        }
        await reportar(["tipo": "carplay", "conectado": conectado, "auto": auto])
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
        candidatos.values.filter { $0.state == .connecting }.forEach { c.cancelPeripheralConnection($0) }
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
        // conexión pendiente a cada adaptador conocido de un auto que este usuario lee: iOS conecta cuando alguno aparezca
        let elegido = destino
        let autos = Set(cfgs.map { $0.id }).filter { elegido == "auto" || $0 == elegido }
        let ids = mapa.filter { autos.contains($0.value) }.compactMap { UUID(uuidString: $0.key) }
        let ps = c.retrievePeripherals(withIdentifiers: ids)
        for p in ps {
            p.delegate = self
            candidatos[p.identifier] = p
            if p.state == .disconnected { c.connect(p) }
        }
        if !ps.isEmpty { estado = "Esperando el auto" }
        // si a algún auto le falta su adaptador (primera vez), se busca por nombre; los conocidos pasan por el mapa
        let faltan = autos.subtracting(mapa.values)
        if !faltan.isEmpty, !c.isScanning {
            // en segundo plano iOS exige UUID de servicio: se piden los de los adaptadores ELM327 BLE conocidos
            // (Vgate/vLinker y genéricos), así no hace falta abrir la app en el auto
            let enFrente = UIApplication.shared.applicationState == .active
            c.scanForPeripherals(withServices: enFrente ? nil : Self.serviciosELM)
            if ps.isEmpty { estado = "Buscando \(adaptador)…" }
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
        let todos = cfgs
        guard let base = todos.first else { estado = "Falta el manifiesto (abrir la app en casa)"; sesion = nil; return }
        for c in base.obd.inicio { _ = await enviar(c, espera: c == "ATZ" ? 3 : 2) }
        // ¿de qué auto es este adaptador? (el mismo modelo en los dos autos: se distingue por el VIN)
        guard let car = await identificar(todos) else {
            sesion = nil
            if let p = periferico { central?.cancelPeripheralConnection(p) }
            return
        }
        if destino != "auto", car.id != destino {   // este adaptador es de otro auto: se suelta y se sigue con el elegido
            estado = "Ese adaptador es del \(car.nombre): busco el elegido"
            sesion = nil
            if let p = periferico { central?.cancelPeripheralConnection(p) }
            return
        }
        actual = car
        conectadoA = car.nombre
        let o = car.obd
        if explorar { explorar = !(await explorarAuto(car)) }   // si no pudo leer los PID (sin motor, sin protocolo) se repite en la próxima conexión
        var vacias = 0
        while !Task.isCancelled, periferico?.state == .connected {
            // auto apagado (1-nov, pedido del dueño): el OBD tiene 12 V siempre y el gateway contesta aunque el auto esté
            // apagado (los pedidos despiertan el bus CAN). Con el iPhone cerca (bodega) la app lo mantenía despierto
            // sin fin. El `ATRV` lo contesta el adaptador sin tocar el bus: bajo `encendido` (sin DC/DC) se hace una
            // sola lectura y se suelta el adaptador por `pausaApagado`. Con CarPlay siempre se lee
            let atrv = await enviar("ATRV", espera: 1)
            let voltaje = Double(atrv.filter { $0.isNumber || $0 == "." })
            var apagado = !carplay && (voltaje ?? .infinity) < (o.encendido ?? 13.0)
            // alternador inteligente (2026-11-14: el Edge marca 12,7 V con el motor en ralentí): con voltaje bajo manda el RPM, no el voltaje
            if apagado, let rpm = await sondearRPM(o), rpm > 300 { apagado = false }
            if !apagado { ultimoMotor = Date() }
            // start-stop: detenido con el motor parado hace menos de 5 min = sigue el viaje (se sigue leyendo y con GPS)
            else if Date().timeIntervalSince(ultimoMotor) < 300 { apagado = false; estado = "Detenido (start-stop): leyendo" }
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
                if let ventana = o.vigilarApagado, ventana > 0 {
                    estado = "Auto apagado: vigilo el voltaje para leer al arrancar"
                    let limite = Date().addingTimeInterval(ventana)
                    var arranco = false
                    while Date() < limite, !Task.isCancelled, periferico?.state == .connected {
                        try? await Task.sleep(for: .seconds(4))
                        let r = await enviar("ATRV", espera: 1)
                        let v = Double(r.filter { $0.isNumber || $0 == "." }) ?? 0
                        if carplay || v >= (o.encendido ?? 13.0) { arranco = true; ultimoMotor = Date(); break }
                        // voltaje de batería con el motor andando (alternador inteligente): se mira el RPM cada ~16 s
                        if v >= 12.5, Date().timeIntervalSince(ultimoSondeo) > 15 {
                            ultimoSondeo = Date()
                            if let rpm = await sondearRPM(o), rpm > 300 { arranco = true; break }
                        }
                    }
                    if arranco { estado = "Auto encendido: leyendo"; continue }
                }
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
        conectadoA = nil
        if !carplay { detenerGPS(); actual = nil }
    }

    // MARK: identificar el auto (VIN) y modo «Explorar»

    /// RPM del motor por OBD (PID 010C con las cabeceras del primer grupo del auto); nil si no contesta (auto apagado: NO DATA).
    private func sondearRPM(_ o: OBD) async -> Double? {
        for c in o.grupos.first?.at ?? [] { _ = await enviar(c) }
        let r = await enviar("010C", espera: 2)
        let hex = r.uppercased().filter { $0.isHexDigit }
        guard let rg = hex.range(of: "410C"), hex.distance(from: rg.upperBound, to: hex.endIndex) >= 4,
              let v = Int(hex[rg.upperBound...].prefix(4), radix: 16) else { return nil }
        return Double(v) / 4
    }

    /// Id del auto de este adaptador: lo recordado en este iPhone (UUID → auto) o, la primera vez, el VIN (modo 09 PID 02);
    /// sin VIN, una sonda con el primer pedido de cada auto. nil = adaptador de un auto que este usuario no lee (queda ignorado).
    private func identificar(_ todos: [Cfg]) async -> Cfg? {
        let uuid = periferico?.identifier.uuidString ?? ""
        if let id = mapa[uuid] { return id == "-" ? nil : todos.first { $0.id == id } }
        if todos.count == 1, todos[0].vin == nil { mapa[uuid] = todos[0].id; return todos[0] }
        estado = "Identificando el auto…"
        _ = await enviar("ATH0"); _ = await enviar("ATSP0", espera: 3)
        let r = await enviar("0902", espera: 12)
        _ = await enviar("ATH1")
        if let vin = Self.vin(r) {
            if let c = todos.first(where: { $0.vin == vin }) { mapa[uuid] = c.id; return c }
            mapa[uuid] = "-"; estado = "Adaptador de otro auto (ignorado)"; return nil
        }
        for c in todos {   // sin VIN: ¿contesta el pedido de cabecera de este auto?
            guard let g = c.obd.grupos.first, let p = g.pedidos.first else { continue }
            for x in g.at { _ = await enviar(x) }
            let r = await enviar(p, espera: 3)
            if r.contains("62") || r.contains("41") { mapa[uuid] = c.id; return c }
        }
        pausaHasta = Date().addingTimeInterval(300)   // auto apagado o sin respuesta: se vuelve a intentar en 5 min
        estado = "No pude identificar el auto (¿apagado?)"
        return nil
    }

    /// VIN de la respuesta a `0902` con ATH0 («014» / «0: 49 02 01 …» / «1: …»); nil si no se lee.
    static func vin(_ r: String) -> String? {
        var bytes: [UInt8] = []
        for l in r.replacingOccurrences(of: "\r", with: "\n").split(separator: "\n") {
            var t = String(l).trimmingCharacters(in: .whitespaces)
            if let i = t.firstIndex(of: ":") { t = String(t[t.index(after: i)...]) }
            else if t.count <= 3, t.allSatisfy({ $0.isHexDigit }) { continue }   // la longitud, «014»
            for h in t.split(separator: " ") where h.count == 2 { if let b = UInt8(h, radix: 16) { bytes.append(b) } }
        }
        guard let i = bytes.firstIndex(of: 0x49), i + 3 < bytes.count, bytes[i + 1] == 0x02 else { return nil }
        let v = bytes[(i + 3)...].prefix(17)
        guard v.count == 17 else { return nil }
        let s = String(decoding: v, as: UTF8.self)
        return s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? s : nil
    }

    /// Mapa de PID soportados de una respuesta `01 <base>` (con encabezados): 4 bytes tras «41 <base>».
    static func bitmap(_ r: String, base: String) -> UInt32? {
        for l in r.replacingOccurrences(of: "\r", with: "\n").split(separator: "\n") {
            let t = l.split(separator: " ").map(String.init)
            guard let i = t.indices.first(where: { t[$0] == "41" && $0 + 5 < t.count && t[$0 + 1] == base }) else { continue }
            let b = t[(i + 2)...(i + 5)].compactMap { UInt32($0, radix: 16) }
            if b.count == 4 { return b[0] << 24 | b[1] << 16 | b[2] << 8 | b[3] }
        }
        return nil
    }

    /// «Explorar» (2026-11-13): para decidir qué pedidos agregar a un auto nuevo. Lee VIN, calibraciones, los PID de modo 01
    /// que el auto declara y su valor, los códigos de falla y, en los que no son el Q6, pedidos de Ford (odómetro, neumáticos,
    /// transmisión) por módulo. Todo crudo a HA (`tipo` «explorar» → exploracion_edge.jsonl). Con el auto encendido.
    private func explorarAuto(_ car: Cfg) async -> Bool {
        estado = "Explorando \(car.nombre)…"
        var crudo: [String: String] = [:]
        func pedir(_ k: String, _ cmd: String, _ seg: Double = 3) async { crudo[k] = await enviar(cmd, espera: seg) }
        // el Edge es CAN 11 bit (protocolo 6): con ATSP0 la búsqueda automática falló («UNABLE TO CONNECT», 13-nov)
        if car.id == "q6" { _ = await enviar("ATSP0", espera: 3) } else { for c in car.obd.grupos.first?.at ?? [] { _ = await enviar(c) } }
        await pedir("ATDP", "ATDP", 2); await pedir("ATDPN", "ATDPN", 2); await pedir("ELM:ATRV", "ATRV", 1)
        await pedir("0100", "0100", 12)
        // auto apagado («CAN ERROR»: el adaptador tiene corriente pero el motor no contesta): no sirve y no se reporta; se repite al encender
        if car.id != "q6", !(crudo["0100"] ?? "").contains("41") { for c in car.obd.grupos.first?.at ?? [] { _ = await enviar(c) }; return false }
        let bloques = ["00", "20", "40", "60", "80", "A0", "C0"]
        var soportados: [String] = []
        for base in bloques {
            let r: String
            if base == "00" { r = crudo["0100"] ?? "" } else { r = await enviar("01" + base, espera: 3); crudo["01" + base] = r }
            guard let m = Self.bitmap(r, base: base) else { break }
            let b0 = Int(base, radix: 16) ?? 0
            for i in 0..<32 where m & (UInt32(1) << UInt32(31 - i)) != 0 { soportados.append(String(format: "%02X", b0 + i + 1)) }
            if m & 1 == 0 { break }
        }
        let siguientes = Set(bloques.dropFirst().map { String(format: "%02X", (Int($0, radix: 16) ?? 0)) })
        for pid in soportados where !siguientes.contains(pid) { await pedir("01" + pid, "01" + pid, 2) }
        for c in ["0902", "0904", "090A", "03", "07", "0A"] { await pedir(c, c, 6) }
        if car.id != "q6" {
            let hex = { (tx: String, rx: String) in ["ATSP6", "ATST32", "ATSH" + tx, "ATCRA" + rx, "ATFCSH" + tx, "ATFCSD300000", "ATFCSM1"] }
            let modulos: [(String, String, [String])] = [
                ("7E0", "7E8", ["22F190", "22DD01", "22DD00", "22F40D", "22F42F"]),
                ("7E1", "7E9", ["22F190", "221E1C"]),
                ("726", "72E", ["22F190", "222813", "222814", "222815", "222816", "224140"]),
                ("720", "728", ["22F190", "22DD01", "22404C", "22DE00"]),
                ("760", "768", ["22F190"]), ("7D0", "7D8", ["22F190"]), ("727", "72F", ["22F190"]),
            ]
            for (tx, rx, ps) in modulos {
                for c in hex(tx, rx) { _ = await enviar(c) }
                for p in ps { await pedir("\(tx):\(p)", p, 3) }
            }
        }
        for c in car.obd.grupos.first?.at ?? [] { _ = await enviar(c) }   // deja el adaptador como lo espera la lectura normal
        await reportar(["tipo": "explorar", "crudo": crudo, "t": Date().timeIntervalSince1970])
        return !soportados.isEmpty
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
        var datos = datos
        if datos["auto"] == nil {
            datos["auto"] = actual?.id ?? "q6"
            if let v = actual?.vin { datos["vin"] = v }
        }
        if ["obd", "gps", "explorar"].contains(datos["tipo"] as? String ?? "") {
            pendientes.append(datos)
            if pendientes.count > Self.maxPendientes { pendientes.removeFirst(pendientes.count - Self.maxPendientes) }
        } else if datos["tipo"] as? String == "carplay" {
            carplayPendiente = datos   // reemplaza a cualquiera anterior: solo importa el último estado
            if await enviar(datos) { carplayPendiente = nil }
        } else {
            guard await enviar(datos) else { return }
        }
        porEnviar = pendientes.count
        await vaciarCola()
    }

    /// Sube lo guardado (hasta 40 por vez). Además de cada lectura nueva, se llama al volver la red, al abrir la app y cada
    /// minuto con cola (13-nov: con el auto apagado nada nuevo empujaba la cola y quedaban «5 por enviar» estando en casa).
    func vaciarCola() async {
        guard !vaciando else { return }
        guard !pendientes.isEmpty else { porEnviar = 0; await enviarCarplayPendiente(); return }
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
        await enviarCarplayPendiente()
    }

    /// CarPlay atrasado sigue siendo la verdad: va después del GPS de la cola. Si mientras tanto cambió, queda el nuevo
    private func enviarCarplayPendiente() async {
        guard let c = carplayPendiente else { return }
        guard await enviar(c) else { return }
        if let ahora = carplayPendiente, ahora["conectado"] as? Bool == c["conectado"] as? Bool, ahora["auto"] as? String == c["auto"] as? String {
            carplayPendiente = nil
        }
    }

    private func vigilarCola() {
        monitorRed.pathUpdateHandler = { [weak self] ruta in
            guard ruta.status == .satisfied else { return }
            Task { @MainActor in await self?.vaciarCola() }
        }
        monitorRed.start(queue: DispatchQueue(label: "auto.red"))
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.vaciarCola() }
        }
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.vaciarCola() }
        }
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
            for p in (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? [] {
                p.delegate = self
                candidatos[p.identifier] = p
                if p.state == .connected { periferico = p; p.discoverServices(nil) }
            }
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        MainActor.assumeIsolated {
            let nombre = p.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
            guard let n = nombre, n == adaptador else { return }
            if mapa[p.identifier.uuidString] == "-" { return }   // el adaptador de un auto que este usuario no lee
            if destino != "auto", let m = mapa[p.identifier.uuidString], m != destino { return }   // es del otro auto
            if let q = periferico, q.state == .connected || q.state == .connecting { return }
            c.stopScan()
            periferico = p
            p.delegate = self
            candidatos[p.identifier] = p
            c.connect(p)
            estado = "Conectando con \(n)…"
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        MainActor.assumeIsolated {
            if c.isScanning { c.stopScan() }
            periferico = p
            // una sola conexión por adaptador y un solo auto a la vez: se sueltan las demás conexiones pendientes
            candidatos.values.filter { $0.identifier != p.identifier && $0.state != .connected }.forEach { c.cancelPeripheralConnection($0) }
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
