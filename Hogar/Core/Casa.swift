import Foundation
import Network
import Observation

/// Una entidad (o una plantilla) en su propia caja observable: una vista se redibuja solo cuando cambia lo que lee.
/// Antes los ~480 estados vivían en un solo diccionario observado y cada cambio (el empalme cambia cada segundo)
/// invalidaba la app entera: ~30 % de CPU (2026-10-22).
@MainActor @Observable
final class CajaEntidad { var e: Entidad? }

@MainActor @Observable
final class CajaTexto { var v: String? }

/// Qué está a la vista: el trabajo periódico (JS de las fichas, cámaras, actividad) se pausa en pestañas ocultas y con la
/// app en segundo plano.
@MainActor
final class Actividad {
    static let shared = Actividad()
    var app = true
    var pestana = "inicio"
    func activa(_ id: String?) -> Bool { app && (id == nil || id == pestana) }
}

/// Estado de la app: sitio elegido, conexión, manifiesto y estados de las entidades (en vivo).
@MainActor @Observable
final class Casa {
    enum Fase: Equatable { case iniciando, sinSesion, conectando, conectada, error(String) }

    private(set) var sitio: Sitio
    private(set) var fase: Fase = .iniciando
    private(set) var manifiesto: Manifiesto?
    @ObservationIgnored private var cajas: [String: CajaEntidad] = [:]
    @ObservationIgnored private var cajasTpl: [String: CajaTexto] = [:]
    private(set) var remoto = false              // conectado por Cloudflare (fuera de casa)
    private(set) var vistas: [String: [String: Any]] = [:]   // vistas.json: vistas del Hogar web traducidas
    private(set) var popups: [String: [String: Any]] = [:]
    private(set) var usuario: String?
    /// 1.30.0: ubicación de los equipos en el plano que puso el dueño (HA `frontend/system_data` «hogar_plano», común a todos)
    var ubicPlano: [String: [Double]] = [:]
    /// 1.40.0: hacia dónde mira cada equipo fijo que el dueño giró (0 +y · 1 +x · 2 −y · 3 −x); sin dato = el muro más cercano
    var giroPlano: [String: Int] = [:]
    /// 1.46.0: tamaño de cada equipo o luz en la maqueta (1 = normal) y los fijados por el dueño (no se mueven ni giran)
    var tamPlano: [String: Double] = [:]
    var fijoPlano: Set<String> = []
    /// 1.42.0: ventanas y puertas editadas o agregadas por el dueño (id → cambios); se guardan en «hogar_plano» → `ventanas`
    var ventanasEdit: [String: VentanaEdit] = [:]
    struct VentanaEdit: Codable, Hashable {
        var a, b: [Double]?
        var tipo, n: String?
        var z: [Double]?
        var borrada: Bool?
    }

    /// Las ventanas del plano con las ediciones aplicadas (borradas fuera, agregadas al final)
    /// 1.49.3: puertas del plano tal como vienen del manifiesto (sin ediciones); `manifiesto.plano.puertas` lleva las editadas
    @ObservationIgnored private var puertasPlano: [Manifiesto.Plano.Puerta]?
    /// Aplica a los tramos abiertos con `id` (corredera Living–Comedor) lo que el dueño editó en Ubicar (mismo «hogar_plano» →
    /// `ventanas` que las ventanas): muro, posición, ancho y nombre; borrada = vuelve el muro
    private func aplicarPuertas() {
        guard manifiesto?.plano != nil else { return }
        manifiesto?.plano?.puertas = puertasPlano?.compactMap { p in
            guard let id = p.id, let ed = ventanasEdit[id] else { return p }
            if ed.borrada == true { return nil }
            var q = p
            q.a = ed.a ?? q.a; q.b = ed.b ?? q.b; q.n = ed.n ?? q.n
            return q
        }
    }

    /// 1.50.1: dónde va un access point en la planta: lo que el dueño ubicó en Ubicar > `pos` del plano > centro de su recinto
    func posAP(_ a: Manifiesto.Plano.AP, _ pl: Manifiesto.Plano) -> CGPoint? {
        if let u = ubicPlano[a.e], u.count == 2 { return CGPoint(x: u[0], y: u[1]) }
        if let p = a.pos, p.count == 2 { return CGPoint(x: p[0], y: p[1]) }
        return a.k.flatMap { k in pl.recintos.first { $0.k == k }?.centro }
    }

    func ventanasEfectivas(_ pl: Manifiesto.Plano) -> [Manifiesto.Plano.Ventana] {
        typealias V = Manifiesto.Plano.Ventana
        var out: [V] = []
        var vistos = Set<String>()
        for v in pl.ventanas ?? [] {
            if let id = v.id { vistos.insert(id) }
            guard let id = v.id, let ed = ventanasEdit[id] else { out.append(v); continue }
            if ed.borrada == true { continue }
            out.append(V(a: ed.a ?? v.a, b: ed.b ?? v.b, e: v.e, n: ed.n ?? v.n, tipo: ed.tipo ?? v.tipo, id: id, z: ed.z ?? v.z, exterior: v.exterior))
        }
        // las ediciones de una puerta del plano (1.49.3) no son ventanas nuevas
        let dePuertas = Set((puertasPlano ?? []).compactMap(\.id))
        for (id, ed) in ventanasEdit.sorted(by: { $0.key < $1.key }) where !vistos.contains(id) && !dePuertas.contains(id) && ed.borrada != true {
            guard let a = ed.a, let b = ed.b else { continue }
            out.append(V(a: a, b: b, e: nil, n: ed.n ?? "Ventana", tipo: ed.tipo ?? "corredera", id: id, z: ed.z))
        }
        return out
    }

    func guardarVentana(_ id: String, _ ed: VentanaEdit?) async -> Bool {
        var v = ventanasEdit
        v[id] = ed
        return await escribirPlano(ubicPlano, giroPlano, v)
    }

    private func escribirPlano(_ u: [String: [Double]], _ g: [String: Int], _ v: [String: VentanaEdit],
                               tam: [String: Double]? = nil, fijo: Set<String>? = nil) async -> Bool {
        let vj = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(v))) ?? [:]
        let t = tam ?? tamPlano, fj = fijo ?? fijoPlano
        do {
            _ = try await conexion?.comando(["type": "frontend/set_system_data", "key": "hogar_plano",
                                             "value": ["ubic": u, "giro": g, "ventanas": vj, "tam": t, "fijo": fj.sorted()] as [String: Any]])
            ubicPlano = u; giroPlano = g; ventanasEdit = v; tamPlano = t; fijoPlano = fj
            aplicarPuertas()
            return true
        } catch { return false }
    }
    private(set) var esAdmin = false             // del usuario de HA (Cajon.porDefecto: sin Homelab/NOC a la vista si no)
    @ObservationIgnored private(set) var motor: MotorJS!

    @ObservationIgnored private var conexion: Conexion?
    @ObservationIgnored private var sesion: URLSession
    @ObservationIgnored private var delegado: DelegadoTLS
    @ObservationIgnored private var base: URL
    @ObservationIgnored private var tokens: Auth.Tokens?
    @ObservationIgnored private var subsPlantilla: [String: Int] = [:]
    @ObservationIgnored private var reintento: Task<Void, Never>?
    @ObservationIgnored private var intentos = 0
    @ObservationIgnored private var extras = Set<String>()
    @ObservationIgnored private var entidadesVistas: [String] = []
    @ObservationIgnored private var origenPlantilla: [String: (String, String?)] = [:]
    /// Registro de entidades de HA (área, dispositivo, etiquetas, nombre e ícono propios): lo usan la dona por pieza,
    /// los favoritos y el menú contextual. Se baja una vez por conexión, al primer uso (~0,7 MB).
    private(set) var registro: [String: Reg] = [:]
    /// Auto que se ve en la pestaña Auto cuando el sitio tiene más de uno (se guarda en el iPhone)
    var autoSel: String = UserDefaults.standard.string(forKey: "auto.sel") ?? "" {
        didSet { UserDefaults.standard.set(autoSel, forKey: "auto.sel") }
    }
    /// Renombrados hechos desde esta app (2026-11-13): se ven al instante en los tiles; el manifiesto trae el nombre nuevo
    /// recién cuando el timer `hogar-areas` republica (hasta 5 min), y mientras tanto mandaba el nombre fijo de la tarjeta.
    private(set) var renombradosAqui: [String: String] = [:]
    private(set) var areasHA: [(id: String, nombre: String)] = []
    @ObservationIgnored private var areaDispositivo: [String: String] = [:]
    @ObservationIgnored private var cargaRegistro: Task<Void, Never>?
    /// Cambios de `sensor.*` en espera: se aplican juntos cada `esperaSensores` s (2026-10-23, pedido del dueño: el
    /// empalme y los medidores cambian cada segundo y cada cambio redibujaba fichas y gráficos mientras se desplazaba).
    /// Luces, interruptores y binary_sensor siguen al instante.
    static let esperaSensores: Double = Rendimiento.liviano ? 30 : 15   // 1.22.0: el iPad 2019 de la pared redibuja la mitad
    @ObservationIgnored private var pendientes: [String: [[String: Any]]] = [:]
    @ObservationIgnored private var descarga: Task<Void, Never>?
    /// ¿Hay Wi-Fi, cable o VPN? En datos móviles la IP local no responde: no esperar sus 2,5 s
    private let ruta = NWPathMonitor()
    @ObservationIgnored nonisolated(unsafe) private var redLocalPosible = true

    /// La Casa viva de la app (para presentar detalles desde cualquier pantalla: ver `Navegador.entidad`).
    nonisolated(unsafe) static weak var actual: Casa?

    init() {
        let s = Sitio.porId(UserDefaults.standard.string(forKey: "sitio"))
        sitio = s
        base = s.local
        (sesion, delegado) = Red.sesion(identidad: Llavero.identidadGuardada())
        motor = MotorJS(casa: self)
        ruta.pathUpdateHandler = { [weak self] r in
            self?.redLocalPosible = r.status == .satisfied
                && (r.usesInterfaceType(.wifi) || r.usesInterfaceType(.wiredEthernet) || r.usesInterfaceType(.other))
        }
        ruta.start(queue: .global(qos: .utility))
        Casa.actual = self
    }

    private var cuentaToken: String { "refresh.\(sitio.id)" }
    var tieneSesion: Bool { Llavero.texto(cuentaToken) != nil }

    // MARK: ciclo de vida

    func arrancar() async {
        #if DEBUG
        // pruebas en el simulador (mac.sh simulador): token de larga duración por entorno, sin login
        if let t = ProcessInfo.processInfo.environment["HOGAR_LLAT"], !t.isEmpty {
            tokens = Auth.Tokens(access: t, refresh: "", vence: .distantFuture)
            await conectar()
            return
        }
        #endif
        guard tieneSesion else { fase = .sinSesion; return }
        await conectar()
    }

    func cambiarSitio(_ s: Sitio) async {
        guard s != sitio else { return }
        // 1) cerrar la conexión y olvidar TODO lo del sitio anterior: el access token vigente es de otro HA
        //    (presentarlo al nuevo daba «HA rechazó la sesión» hasta reiniciar la app)
        desconectar()
        tokens = nil
        usuario = nil
        fase = .conectando
        // 2) el sitio nuevo y su refresh token propio (Llavero «refresh.<sitio>»), 3) handshake limpio en arrancar()
        sitio = s
        base = s.local
        UserDefaults.standard.set(s.id, forKey: "sitio")
        manifiesto = nil
        vistas = [:]
        popups = [:]
        cajas.values.forEach { $0.e = nil }
        cajasTpl.values.forEach { $0.v = nil }
        origenPlantilla = [:]
        extras = []
        registro = [:]
        areasHA = []
        cargaRegistro = nil
        // 1.49.4 (dueño: «al entrar por primera vez a Marbella aparece así; luego se arregla»): las ventanas editadas y los
        // lugares del plano son del sitio anterior (coordenadas de Terralta flotando fuera de la casa de Marbella) hasta que
        // algo recargaba «hogar_plano»; se olvidan acá y se piden al conectar
        ventanasEdit = [:]; ubicPlano = [:]; giroPlano = [:]; tamPlano = [:]; fijoPlano = []; puertasPlano = nil
        await arrancar()
    }

    func iniciarSesion(usuario: String, clave: String) async throws {
        fase = .conectando
        base = await elegirBase()
        do {
            let t = try await Auth.login(base: base, usuario: usuario, clave: clave, sesion: sesion)
            Llavero.guardar(texto: t.refresh, cuenta: cuentaToken)
            tokens = t
        } catch {
            fase = .sinSesion
            throw error
        }
        await conectar()
    }

    func cerrarSesion() {
        desconectar()
        Llavero.borrar(cuentaToken)
        tokens = nil
        fase = .sinSesion
    }

    /// Tras importar o borrar el certificado: sesión HTTP nueva con la identidad vigente.
    func recargarCertificado() async {
        desconectar()
        (sesion, delegado) = Red.sesion(identidad: Llavero.identidadGuardada())
        await arrancar()
    }

    /// Volver de segundo plano: si la conexión murió, reconectar sin esperar el reintento.
    func activa() async {
        if conexion == nil, tieneSesion, fase != .conectando { await conectar() }
    }

    // MARK: conexión

    private func elegirBase() async -> URL {
        if redLocalPosible, await Red.responde(sitio.local, sesion: sesion) { remoto = false; return sitio.local }
        remoto = true
        return sitio.remota
    }

    private func conectar() async {
        reintento?.cancel()
        fase = .conectando
        // la última copia del manifiesto y las vistas: la app se dibuja al tiro y los estados llegan después
        if manifiesto == nil { cargarDeCache() }
        do {
            base = await elegirBase()
            if tokens == nil || tokens!.vence < Date() {
                guard let r = Llavero.texto(cuentaToken) else { fase = .sinSesion; return }
                tokens = try await Auth.refrescar(base: base, refresh: r, sesion: sesion)
            }
            let c = Conexion(base: base, sesion: sesion)
            c.alCerrar = { [weak self] in Task { @MainActor in self?.cayo() } }
            try await c.conectar(token: tokens!.access)
            conexion = c
            try await cargarManifiesto()
            await cargarUbicPlano()   // 1.49.4: las ediciones del plano de ESTE sitio antes de dibujarlo
            await cargarVistas()
            try await suscribirEntidades()
            if usuario == nil, let u = try? await c.comando(["type": "auth/current_user"]) as? [String: Any] {
                usuario = u["name"] as? String
                esAdmin = (u["is_admin"] as? Bool ?? false) && ProcessInfo.processInfo.environment["HOGAR_FAMILIA"] != "1"   // DEBUG: ver la app como la familia
                Task { await PrefsUsuario.bajar(self) }   // cajón y Personalizar de esta persona (2026-10-30)
                // get_states trae todo HA (~480 estados): en segundo plano, no antes de mostrar «conectada»
                Task { await guardarZona(c, idUsuario: u["id"] as? String) }
            }
            subsPlantilla = [:]
            for (tpl, ent) in origenPlantilla.values { await suscribirPlantilla(tpl, entidad: ent) }
            if !extras.isEmpty {   // las suscripciones mueren con la conexión: volver a pedir los favoritos
                _ = try? await c.suscribir(["type": "subscribe_entities", "entity_ids": Array(extras)]) { [weak self] ev in
                    Task { @MainActor in self?.aplicar(ev) }
                }
            }
            intentos = 0
            fase = .conectada
            Task { await cargarRegistro() }   // favoritos, áreas y etiquetas (en segundo plano)
        } catch Auth.Falla.credenciales {
            cerrarSesion()       // el refresh token fue revocado en HA
        } catch {
            // una conexión a medias (WebSocket abierto pero falló el manifiesto o la suscripción) se cierra: si no,
            // activa() la ve viva y no reconecta al volver a la app
            conexion?.alCerrar = nil
            conexion?.cerrar()
            conexion = nil
            fase = .error(await motivoCaida(error))
            programarReintento()
        }
    }

    /// Un solo cartel con la causa real en vez del error técnico del paso que falló (2026-12-07).
    private func motivoCaida(_ error: Error) async -> String {
        switch await Red.diagnosticar(base, sesion: sesion) {
        case .casaSinInternet: return "\(sitio.nombre) sin internet · la app muestra lo último que vio"
        case .iphoneSinInternet: return "El iPhone no tiene internet"
        case .otra: return error.localizedDescription
        }
    }

    private func desconectar() {
        reintento?.cancel()
        conexion?.alCerrar = nil
        conexion?.cerrar()
        conexion = nil
        subsPlantilla = [:]
        descarga?.cancel()
        descarga = nil
        pendientes = [:]
    }

    private func cayo() {
        conexion = nil
        subsPlantilla = [:]
        if fase == .conectada { fase = .error("Reconectando…") }
        programarReintento()
    }

    private func programarReintento() {
        reintento?.cancel()
        intentos += 1
        let espera = min(30.0, pow(2.0, Double(min(intentos, 5))))
        reintento = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(espera * 1e9))
            guard !Task.isCancelled, let self else { return }
            // conectar() cancela `reintento`, y esa es esta misma tarea: sin soltarla antes, cada petición del reintento
            // fallaba con «operación cancelada» y volvía a programar otro igual, para siempre (arreglo 2026-10-23)
            self.reintento = nil
            await self.conectar()
        }
    }

    /// casa.json de HA (habitaciones para «Ordenar Casa de Apple», ha_automations/casa_apple.py)
    func bajarCasaApple() async throws -> Data {
        var r = URLRequest(url: base.appendingPathComponent("local/hogar-app/casa.json"))
        r.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await sesion.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw Conexion.Falla.ha("Falta casa.json en HA (ha_automations/casa_apple.py).")
        }
        return data
    }

    /// 1.51.0: un archivo de /local/hogar-app/ del HA del sitio (calendario.json…), sin caché
    func bajarLocal(_ nombre: String) async -> (Data, URLResponse)? {
        var r = URLRequest(url: base.appendingPathComponent("local/hogar-app/\(nombre)"))
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (d, resp) = try? await sesion.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (d, resp)
    }

    private func cargarManifiesto() async throws {
        // DEBUG / simulador: HOGAR_MANIFIESTO=manifest-prueba.json (hogar_app.py --prueba) sin tocar el publicado
        let archivo = ProcessInfo.processInfo.environment["HOGAR_MANIFIESTO"].flatMap { $0.isEmpty ? nil : $0 } ?? "manifest.json"
        var r = URLRequest(url: base.appendingPathComponent("local/hogar-app/\(archivo)"))
        r.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await sesion.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw Conexion.Falla.ha("Falta el manifiesto de la app en HA (ha_dashboards/hogar_app.py).")
        }
        manifiesto = try JSONDecoder().decode(Manifiesto.self, from: data)
        puertasPlano = manifiesto?.plano?.puertas; aplicarPuertas()
        Climatizacion.calefactores = Set(manifiesto?.calor ?? [])
        guardarEnCache(data, "manifest")
        // pedidos OBD del Audi (AutoQ6): iOS puede lanzar la app en segundo plano por el Bluetooth sin la interfaz
        if !autos.isEmpty { AutoQ6.compartido.configurar(autos: autos.compactMap { a in a.obd.map { AutoQ6.Cfg(id: a.id ?? "q6", vin: a.vin, nombre: a.nombre, obd: $0) } }, sitio: sitio.id) }
    }

    // MARK: caché del manifiesto y las vistas (por sitio, en Caches: iOS puede borrarla, se vuelve a bajar)

    private func archivoCache(_ nombre: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("hogar-\(sitio.id)-\(nombre).json")
    }

    private func guardarEnCache(_ d: Data, _ nombre: String) {
        if let u = archivoCache(nombre) { try? d.write(to: u, options: .atomic) }
    }

    private func cargarDeCache() {
        guard let u = archivoCache("manifest"), let d = try? Data(contentsOf: u),
              let m = try? JSONDecoder().decode(Manifiesto.self, from: d) else { return }
        if let u = archivoCache("vistas"), let v = try? Data(contentsOf: u) { aplicarVistas(v) }
        manifiesto = m
        puertasPlano = manifiesto?.plano?.puertas; aplicarPuertas()
        Climatizacion.calefactores = Set(manifiesto?.calor ?? [])
    }

    /// Coordenadas de la casa (zone.home) y la persona del usuario de la app, para la geocerca de este sitio.
    /// Datos de la persona en HA (`frontend/user_data`): siguen al usuario de HA, no al teléfono (2026-10-30).
    func datoUsuario(_ clave: String) async -> Any? {
        guard let c = conexion, let r = try? await c.comando(["type": "frontend/get_user_data", "key": clave]) as? [String: Any]
        else { return nil }
        return r["value"]
    }

    func cargarUbicPlano() async {
        // 1.49.1 (dueño: «ventanas fantasma en Marbella»): lo que no trae el sitio se vacía; antes quedaban las ventanas
        // editadas de Terralta (sus coordenadas, flotando fuera de la casa) al cambiar a Marbella, que no tenía `ventanas`
        guard let r = try? await conexion?.comando(["type": "frontend/get_system_data", "key": "hogar_plano"]) as? [String: Any] else { return }
        let v = r["value"] as? [String: Any] ?? [:]
        ventanasEdit = [:]
        let u = v["ubic"] as? [String: Any] ?? [:]
        ubicPlano = u.compactMapValues { ($0 as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue } }.filter { $0.value.count == 2 }
        giroPlano = (v["giro"] as? [String: Any] ?? [:]).compactMapValues { ($0 as? NSNumber)?.intValue }
        tamPlano = (v["tam"] as? [String: Any] ?? [:]).compactMapValues { ($0 as? NSNumber)?.doubleValue }
        fijoPlano = Set(v["fijo"] as? [String] ?? [])
        if let vj = v["ventanas"], let d = try? JSONSerialization.data(withJSONObject: vj),
           let ed = try? JSONDecoder().decode([String: VentanaEdit].self, from: d) { ventanasEdit = ed }
        aplicarPuertas()
    }

    /// Guarda cambios (nil = vuelve al reparto automático). Escribir system_data exige administrador.
    func guardarUbicPlano(_ cambios: [String: [Double]?], giros: [String: Int?] = [:],
                          tams: [String: Double?] = [:], fijos: [String: Bool] = [:]) async -> Bool {
        var u = ubicPlano, g = giroPlano, t = tamPlano, fj = fijoPlano
        for (k, v) in cambios { u[k] = v }
        for (k, v) in giros { g[k] = v }
        for (k, v) in tams { t[k] = v.flatMap { abs($0 - 1) < 0.01 ? nil : $0 } }
        for (k, v) in fijos { if v { fj.insert(k) } else { fj.remove(k) } }
        return await escribirPlano(u, g, ventanasEdit, tam: t, fijo: fj)
    }

    func guardarDatoUsuario(_ clave: String, _ valor: Any) async {
        _ = try? await conexion?.comando(["type": "frontend/set_user_data", "key": clave, "value": valor])
    }

    private func guardarZona(_ c: Conexion, idUsuario: String?) async {
        guard let idUsuario, Geocerca.compartida.zonas[sitio.id] == nil || Geocerca.compartida.activa,
              let estados = try? await c.comando(["type": "get_states"]) as? [[String: Any]] else { return }
        let zona = estados.first { $0["entity_id"] as? String == "zone.home" }?["attributes"] as? [String: Any]
        let persona = estados.first {
            ($0["entity_id"] as? String)?.hasPrefix("person.") == true && ($0["attributes"] as? [String: Any])?["user_id"] as? String == idUsuario
        }?["entity_id"] as? String
        guard let lat = zona?["latitude"] as? Double, let lon = zona?["longitude"] as? Double, let persona else { return }
        Geocerca.compartida.guardar(.init(sitio: sitio.id, lat: lat, lon: lon, radio: (zona?["radius"] as? Double) ?? 150,
                                          persona: String(persona.dropFirst("person.".count))))
    }

    private func cargarVistas() async {
        // DEBUG / simulador: HOGAR_VISTAS=vistas-prueba.json lee el modelo de prueba (hogar_app.py --prueba) sin tocar el publicado
        let archivo = ProcessInfo.processInfo.environment["HOGAR_VISTAS"].flatMap { $0.isEmpty ? nil : $0 } ?? "vistas.json"
        var r = URLRequest(url: base.appendingPathComponent("local/hogar-app/\(archivo)"))
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await sesion.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
        aplicarVistas(data)
        guardarEnCache(data, "vistas")
    }

    private func aplicarVistas(_ data: Data) {
        let j = Red.json(data)
        vistas = j["vistas"] as? [String: [String: Any]] ?? [:]
        popups = j["popups"] as? [String: [String: Any]] ?? [:]
        motor.cargarLibs(j["libs"] as? [String: String] ?? [:])
        entidadesVistas = j["entidades"] as? [String] ?? []
    }

    private func suscribirEntidades() async throws {
        guard let c = conexion, let m = manifiesto else { return }
        // las del manifiesto + las que usan las vistas del web (vistas.json)
        let ids = Array(Set(m.entidades).union(entidadesVistas))
        do {
            try await c.suscribir(["type": "subscribe_entities", "entity_ids": ids]) { [weak self] ev in
                Task { @MainActor in self?.aplicar(ev) }
            }
        } catch Conexion.Falla.ha {
            // HA rechaza la lista entera si un ID no es válido: seguir al menos con las del manifiesto
            try await c.suscribir(["type": "subscribe_entities", "entity_ids": m.entidades]) { [weak self] ev in
                Task { @MainActor in self?.aplicar(ev) }
            }
        }
    }

    private func aplicar(_ ev: [String: Any]) {
        if let a = ev["a"] as? [String: [String: Any]] {
            for (id, c) in a { pendientes[id] = nil; caja(id).e = Entidad(id: id, comprimida: c) }
        }
        if let c = ev["c"] as? [String: [String: Any]] {
            for (id, diff) in c {
                if id.hasPrefix("sensor."), cajas[id]?.e != nil { pendientes[id, default: []].append(diff) }
                else { cajas[id]?.e?.aplicar(diff) }
            }
            if !pendientes.isEmpty, descarga == nil {
                descarga = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(Self.esperaSensores * 1e9))
                    guard !Task.isCancelled else { return }
                    self?.aplicarPendientes()
                }
            }
        }
        if let r = ev["r"] as? [String] { r.forEach { pendientes[$0] = nil; cajas[$0]?.e = nil } }
    }

    /// Un solo redibujo por sensor con todos sus cambios en espera.
    private func aplicarPendientes() {
        descarga = nil
        let p = pendientes
        pendientes = [:]
        for (id, diffs) in p {
            guard var e = cajas[id]?.e else { continue }
            diffs.forEach { e.aplicar($0) }
            cajas[id]?.e = e
        }
    }

    private func caja(_ id: String) -> CajaEntidad {
        if let c = cajas[id] { return c }
        let c = CajaEntidad()
        cajas[id] = c
        return c
    }

    private func cajaTpl(_ k: String) -> CajaTexto {
        if let c = cajasTpl[k] { return c }
        let c = CajaTexto()
        cajasTpl[k] = c
        return c
    }

    // MARK: lectura

    func e(_ id: String?) -> Entidad? { id.flatMap { caja($0).e } }
    /// temperatura «ahora» de un climate: la de su pieza si el manifiesto la mapea (`temp_clima`), si no su current_temperature
    func tempAhora(_ id: String?) -> Double? {
        guard let id else { return nil }
        if let s = manifiesto?.temp_clima?[id], let v = e(s)?.numero { return v }
        return e(id)?.num("current_temperature")
    }

    /// Consumo en W de un equipo funcionando, o nil si está apagado, sin medidor o bajo 1 W (2026-10-25, pedido del
    /// dueño: «si hay un dispositivo funcionando quiero que muestre su consumo en watts»).
    func consumoW(_ id: String) -> Double? {
        if let m = e(id), m.dominio == "sensor", m.texto("device_class") == "power" {   // el tile es el propio medidor
            guard m.disponible, var w = m.numero else { return nil }
            if m.unidad == "kW" { w *= 1000 }
            return w >= 5 ? w : nil   // desde 5 W: el standby del horno o la encimera no cuenta
        }
        guard let p = manifiesto?.potencias?[id], let eq = e(id), eq.disponible,
              !["off", "idle", "standby", "docked", "paused", "closed"].contains(eq.estado),
              let m = e(p), var w = m.numero else { return nil }
        if m.unidad == "kW" { w *= 1000 }
        return w >= 1 ? w : nil
    }
    func consumo(_ id: String) -> String? { consumoW(id).map { Fmt.watts($0) } }

    /// Plantilla Jinja renderizada por HA (las fichas del Homelab). Llamar `suscribirPlantilla` en `.task` de la vista.
    func plantilla(_ t: String, entidad: String? = nil) -> String? {
        t.contains("{") ? cajaTpl(Self.clave(t, entidad)).v : t
    }

    private static func clave(_ t: String, _ e: String?) -> String { e.map { "\($0)|\(t)" } ?? t }

    /// Suscribe una plantilla Jinja; `entidad` llena las variables `entity` / `config.entity` (como mushroom).
    func suscribirPlantilla(_ tpl: String, entidad: String? = nil) async {
        let t = Self.clave(tpl, entidad)
        guard tpl.contains("{"), subsPlantilla[t] == nil else { return }
        // se anota aunque todavía no haya conexión: conectar() suscribe todo `origenPlantilla`. Antes salía sin anotarla
        // y una pantalla abierta durante la conexión (p. ej. el NOC al arrancar) quedaba con las fichas vacías (2026-10-23)
        origenPlantilla[t] = (tpl, entidad)
        if cajaTpl(t).v == nil { cajaTpl(t).v = "" }
        guard let c = conexion else { return }
        subsPlantilla[t] = -1
        var msg: [String: Any] = ["type": "render_template", "template": tpl, "report_errors": false]
        if let entidad { msg["variables"] = ["entity": entidad, "config": ["entity": entidad]] }
        do {
            let id = try await c.suscribir(msg) { [weak self] ev in
                let r: String
                switch ev["result"] {
                case let t as String: r = t
                case let x? where JSONSerialization.isValidJSONObject(x):
                    r = (try? JSONSerialization.data(withJSONObject: x)).map { String(decoding: $0, as: UTF8.self) } ?? ""
                case let x?: r = "\(x)"
                default: r = ""
                }
                Task { @MainActor in if self?.cajaTpl(t).v != r { self?.cajaTpl(t).v = r } }
            }
            subsPlantilla[t] = id
        } catch {
            subsPlantilla[t] = nil
        }
    }

    /// Plantilla que devuelve una lista JSON (baterías, movimiento, favoritos…), ya decodificada.
    /// Resultado de una plantilla de una línea por ítem (Dinamica.atencion)
    func lineas(_ t: String) -> [String] {
        (cajaTpl(t).v ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    func lista(_ t: String) -> [Any]? {
        guard let r = cajaTpl(t).v, let d = r.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [Any]
    }

    /// Suscribe entidades que no vienen en el manifiesto (favoritos de la etiqueta «Favorito»).
    func suscribirExtra(_ ids: [String]) async {
        let nuevos = ids.filter { cajas[$0]?.e == nil && !extras.contains($0) && !(manifiesto?.entidades.contains($0) ?? false) }
        guard !nuevos.isEmpty, let c = conexion else { return }
        nuevos.forEach { extras.insert($0) }
        _ = try? await c.suscribir(["type": "subscribe_entities", "entity_ids": nuevos]) { [weak self] ev in
            Task { @MainActor in self?.aplicar(ev) }
        }
    }

    @ObservationIgnored private var refrescandoToken: Task<String?, Never>?

    /// Devuelve un access token vigente; si venció (los OAuth de HA duran 30 min) o `forzar` tras un 401, lo renueva una sola
    /// vez aunque varias cámaras pidan a la vez (1.24.1: evita ráfagas de 401 / http.ban en /api/camera_proxy).
    private func accessTokenValido(forzar: Bool = false) async -> String? {
        if !forzar, let t = tokens, t.vence > Date() { return t.access }
        if let tarea = refrescandoToken { return await tarea.value }
        guard let refresh = Llavero.texto(cuentaToken), !refresh.isEmpty else { return tokens?.access }
        let tarea = Task<String?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            defer { self.refrescandoToken = nil }
            if let nuevos = try? await Auth.refrescar(base: self.base, refresh: refresh, sesion: self.sesion) {
                self.tokens = nuevos
                return nuevos.access
            }
            return self.tokens?.access
        }
        refrescandoToken = tarea
        return await tarea.value
    }

    /// GET autenticado contra HA (imágenes de cámaras, carátulas): pasa por la misma sesión (mTLS fuera de casa).
    func datos(_ ruta: String) async -> Data? {
        guard let url = URL(string: ruta, relativeTo: base),
              let t = await accessTokenValido() else { return nil }
        func pedir(_ tok: String) async -> (Data, Int)? {
            var r = URLRequest(url: url)
            r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 10
            guard let (d, resp) = try? await sesion.data(for: r), let code = (resp as? HTTPURLResponse)?.statusCode else { return nil }
            return (d, code)
        }
        guard let (d, code) = await pedir(t) else { return nil }
        if code == 200 { return d }
        if code == 401, let nuevo = await accessTokenValido(forzar: true), nuevo != t,
           let (d2, code2) = await pedir(nuevo), code2 == 200 {
            return d2
        }
        return nil
    }

    /// Video en vivo (HLS) de una cámara. Solo en la red local: AVPlayer no presenta el certificado de cliente de Cloudflare.
    func hls(_ camara: String) async -> URL? {
        guard !remoto, let c = conexion else { return nil }
        let r = try? await c.comando(["type": "camera/stream", "entity_id": camara, "format": "hls"])
        guard let u = (r as? [String: Any])?["url"] as? String else { return nil }
        return URL(string: u, relativeTo: base)?.absoluteURL
    }

    struct Evento: Identifiable {
        let id = UUID()
        let entidad: String
        let estado: String
        let cuando: Date
        let nombre: String
        let mensaje: String?
    }

    /// Registro (logbook) de las entidades en las últimas `horas`. `limpio` (por defecto) quita los cambios que no pasaron:
    /// ver `Casa.limpiar`. El detalle de una entidad lo pide crudo (ahí sí interesa ver «Sin conexión»).
    func registro(_ ids: [String], horas: Double, limpio: Bool = true) async -> [Evento] {
        guard let c = conexion, !ids.isEmpty else { return [] }
        let f = ISO8601DateFormatter()
        let r = try? await c.comando(["type": "logbook/get_events", "entity_ids": ids,
                                      "start_time": f.string(from: Date().addingTimeInterval(-horas * 3600))])
        let ev = ((r as? [[String: Any]]) ?? []).compactMap { x -> Evento? in
            guard let e = x["entity_id"] as? String, let w = x["when"] as? Double else { return nil }
            return Evento(entidad: e, estado: x["state"] as? String ?? "", cuando: Date(timeIntervalSince1970: w),
                          nombre: x["name"] as? String ?? e, mensaje: x["message"] as? String)
        }
        return (limpio ? Self.limpiar(ev) : ev).sorted { $0.cuando > $1.cuando }
    }

    /// Eventos fantasma fuera (2026-11-04, pedido del dueño: «Se abrió la ventana · Living» y «Agua abierta» a la misma
    /// hora sin que nadie tocara nada). Al recargarse una integración (Ajax: 11:40 y 16:39 de ese día) o reiniciar HA,
    /// las entidades pasan unos segundos a `unavailable` y vuelven a su estado: el logbook lo anota como un cambio nuevo.
    /// Mismo criterio que `hogar-actividad` del web, más la vuelta tras una caída corta:
    /// - fuera `unavailable`/`unknown`
    /// - fuera la vuelta tras una caída de < 10 min si queda igual que antes de caer o si no se sabe cómo estaba
    /// - fuera los rebotes (< 30 s antes del siguiente cambio de la misma entidad, típico de los Aqara)
    /// - fuera la repetición del mismo estado
    /// - deduplicación de eventos y mensajes repetidos (< 5 min entre la misma automatización o mensaje)
    nonisolated static func limpiar(_ ev: [Evento]) -> [Evento] {
        let malos: Set<String> = ["unavailable", "unknown", ""]
        var porEntidad: [String: [Evento]] = [:]
        var mensajes: [Evento] = []
        for e in ev.sorted(by: { $0.cuando < $1.cuando }) {
            if e.mensaje != nil { mensajes.append(e) } else { porEntidad[e.entidad, default: []].append(e) }
        }
        var mensajesLimpios: [Evento] = []
        for e in mensajes {
            if let u = mensajesLimpios.last,
               (u.entidad == e.entidad || u.nombre == e.nombre),
               abs(e.cuando.timeIntervalSince(u.cuando)) < 300 {
                let eEsRaw = e.mensaje?.hasPrefix("triggered by") ?? false
                let uEsRaw = u.mensaje?.hasPrefix("triggered by") ?? false
                if !eEsRaw && uEsRaw {
                    mensajesLimpios[mensajesLimpios.count - 1] = e
                }
                continue
            }
            mensajesLimpios.append(e)
        }
        var out: [Evento] = mensajesLimpios
        for (_, l) in porEntidad {
            var real: String?            // último estado válido visto
            var caida: Date?             // desde cuándo está sin conexión
            for (i, e) in l.enumerated() {
                if malos.contains(e.estado) { if caida == nil { caida = e.cuando }; continue }
                defer { real = e.estado; caida = nil }
                if let c = caida, e.cuando.timeIntervalSince(c) < 600, real == nil || real == e.estado { continue }
                if i + 1 < l.count, l[i + 1].cuando.timeIntervalSince(e.cuando) < 30 { continue }
                if real == e.estado { continue }
                out.append(e)
            }
        }
        let ordenados = out.sorted { $0.cuando > $1.cuando }
        var resultado: [Evento] = []
        for e in ordenados {
            if let u = resultado.last,
               u.entidad == e.entidad,
               abs(u.cuando.timeIntervalSince(e.cuando)) < 180 {
                continue
            }
            resultado.append(e)
        }
        return resultado
    }

    /// Volver a bajar el manifiesto (tirar hacia abajo para actualizar).
    func recargar() async {
        descarga?.cancel()
        aplicarPendientes()   // tirar para refrescar = los valores al día, sin esperar los 15 s
        guard conexion != nil else { await conectar(); return }
        try? await cargarManifiesto()
        try? await suscribirEntidades()
    }

    /// Piezas principales en el orden de los input_number.hogar_orden_* (el mismo del Hogar web).
    var piezasOrdenadas: [Manifiesto.Pieza] {
        (manifiesto?.principales ?? []).enumerated()
            .sorted { (e($0.element.orden)?.numero ?? Double(100 + $0.offset)) < (e($1.element.orden)?.numero ?? Double(100 + $1.offset)) }
            .map(\.element)
    }

    /// Comando WebSocket directo (lo usa el motor JS para hass.callWS).
    func comando(_ m: [String: Any]) async throws -> Any {
        guard let c = await conexionLista() else { throw Conexion.Falla.cerrada }
        return try await c.comando(m)
    }

    /// Servicio con respuesta (weather.get_forecasts, etc.).
    func respuesta(_ dominio: String, _ servicio: String, entidad: String, datos: [String: Any] = [:]) async -> [String: Any]? {
        let r = try? await comando(["type": "call_service", "domain": dominio, "service": servicio, "service_data": datos,
                                    "target": ["entity_id": entidad], "return_response": true])
        return ((r as? [String: Any])?["response"] as? [String: Any])?[entidad] as? [String: Any]
    }

    /// Historial crudo (para sensores sin estadísticas): puntos numéricos o, si no son números, los cambios de estado.
    func historial(_ id: String, horas: Double) async -> (puntos: [Punto], estados: [(Date, String)]) {
        // máx. 48 h y solo cambios significativos: el historial crudo de una potencia de 30 días son cientos de miles de
        // filas y procesarlas colgaba la app (pantalla negra, 2026-10-22)
        let f = ISO8601DateFormatter()
        let r = try? await comando(["type": "history/history_during_period", "entity_ids": [id], "minimal_response": true,
                                    "no_attributes": true, "significant_changes_only": true,
                                    "start_time": f.string(from: Date().addingTimeInterval(-min(horas, 48) * 3600))])
        let filas = ((r as? [String: Any])?[id] as? [[String: Any]]) ?? []
        var pts: [Punto] = [], est: [(Date, String)] = []
        for x in filas {
            let t = Date(timeIntervalSince1970: (x["lu"] as? Double) ?? (x["lc"] as? Double) ?? 0)
            let s = x["s"] as? String ?? ""
            if let v = Double(s) { pts.append(Punto(t: t, v: v)) } else { est.append((t, s)) }
        }
        // 24 h de un estado de texto que cambia cada minuto (reposo de los Exos) son ~500 filas: no recortar a 300
        return (Self.reducir(pts), Array(est.suffix(1500)))
    }

    /// Momentos en que `id` pasó a `estado` (p. ej. el enchufe del deshumidificador a «on» = arranque del compresor), de los últimos
    /// `dias`. Solo cambios de estado: pocas filas aunque sean días.
    func encendidos(_ id: String, dias: Double, estado: String = "on") async -> [Date] {
        let f = ISO8601DateFormatter()
        let r = try? await comando(["type": "history/history_during_period", "entity_ids": [id], "minimal_response": true,
                                    "no_attributes": true, "significant_changes_only": true,
                                    "start_time": f.string(from: Date().addingTimeInterval(-dias * 86400))])
        let filas = ((r as? [String: Any])?[id] as? [[String: Any]]) ?? []
        var out: [Date] = [], prev = ""
        for (i, x) in filas.enumerated() {
            let st = x["s"] as? String ?? ""
            if st == estado && (i > 0 && prev != estado) { out.append(Date(timeIntervalSince1970: (x["lc"] as? Double) ?? (x["lu"] as? Double) ?? 0)) }
            prev = st
        }
        return out
    }

    /// A lo más `max` puntos (promedio por tramo): Swift Charts con decenas de miles de puntos bloquea la pantalla.
    nonisolated static func reducir(_ pts: [Punto], max: Int = 500) -> [Punto] {
        guard pts.count > max else { return pts }
        let paso = Int((Double(pts.count) / Double(max)).rounded(.up))
        return stride(from: 0, to: pts.count, by: paso).map { i in
            let tramo = pts[i..<min(i + paso, pts.count)]
            return Punto(t: tramo.first!.t, v: tramo.reduce(0) { $0 + $1.v } / Double(tramo.count))
        }
    }

    // MARK: acciones

    /// `silencioso`: llamadas de fondo que nadie pidió (el reporte de la pared): si HA las rechaza —p. ej. mientras arranca
    /// o recarga los scripts— no se muestra aviso (1.66.1, 10-dic: «script.hogar_pared_estado not found» tras reiniciar el NAS).
    func servicio(_ dominio: String, _ servicio: String, entidad: String? = nil, datos: [String: Any] = [:], silencioso: Bool = false) {
        guard let c = conexion else { return }
        // Control local primero (2026-12-11, pedido del dueño): un termostato de la nube con par local disponible recibe la
        // consigna y el apagado por el local; los programas siguen por la nube y además pasan el local a «heat» (por HomeKit,
        // «off» apaga la pieza de verdad y la nube no lo deshace; «heat» la devuelve al programa). Sin el local, todo por la nube.
        if dominio == "climate", let ent = entidad, !ent.contains(","), let loc = manifiesto?.local_primero?[ent],
           e(loc)?.disponible == true {
            let modo = datos["hvac_mode"] as? String, preset = datos["preset_mode"] as? String
            switch servicio {
            case "set_temperature" where datos["hvac_mode"] == nil, "turn_off":
                return self.servicio(dominio, servicio, entidad: loc, datos: datos, silencioso: silencioso)
            case "set_hvac_mode" where modo == "off":
                return self.servicio(dominio, servicio, entidad: loc, datos: datos, silencioso: silencioso)
            case "set_hvac_mode" where modo == "auto", "set_preset_mode" where preset == "schedule", "turn_on":
                self.servicio(dominio, "set_hvac_mode", entidad: loc, datos: ["hvac_mode": "heat"], silencioso: true)
            default: break
            }
        }
        var m: [String: Any] = ["type": "call_service", "domain": dominio, "service": servicio, "service_data": datos]
        if let entidad { m["target"] = ["entity_id": entidad] }
        // si HA rechaza la orden, decirlo (2026-11-16, pedido del dueño: el termostato «volvía al preset» sin explicación
        // cuando la API de Netatmo no alcanzaba el equipo); antes el error se perdía
        let nombre = entidad.flatMap { e($0)?.nombre } ?? entidad ?? dominio
        Task {
            do { _ = try await c.comando(m) }
            catch Conexion.Falla.ha(let msg) {
                if silencioso { return }
                await MainActor.run { Presentador.aviso("No se pudo", Casa.textoFalla(msg, nombre)) }
            } catch {}
        }
    }

    /// Mensajes de error de HA en palabras (los más comunes); el resto, tal cual.
    nonisolated static func textoFalla(_ msg: String, _ nombre: String) -> String {
        let m = msg.lowercased()
        if m.contains("unable to reach device") || m.contains("device_unreachable") {
            return "\(nombre): la nube del fabricante no logra comunicarse con el equipo (sin señal, o pilas bajas). Prueba de nuevo en unos minutos."
        }
        if m.contains("timeout") || m.contains("timed out") { return "\(nombre) no respondió a tiempo. Prueba de nuevo." }
        if m.contains("unavailable") { return "\(nombre) no está disponible ahora." }
        return "\(nombre): \(msg)"
    }

    func alternar(_ id: String, confirmado: Bool = false) {
        let dom = String(id.split(separator: ".").first ?? "")
        // interruptores protegidos (etiquetas del web): «Siempre encendido» no se apaga; «crítico» pide confirmación
        if dom == "switch", !confirmado {
            if esSiempre(id), e(id)?.estado == "on" {
                Presentador.aviso("Siempre encendido", "\(e(id)?.nombre ?? id) está marcado como Siempre encendido: no se apaga desde la app.")
                return
            }
            if esCritico(id) {
                Presentador.confirmar(e(id)?.nombre ?? id, "¿Confirmas cambiar el estado de este circuito crítico?", boton: "Cambiar") { [weak self] in
                    self?.alternar(id, confirmado: true)
                }
                return
            }
        }
        switch dom {
        case "light", "switch", "fan", "input_boolean", "humidifier":
            servicio(dom, "toggle", entidad: id)
        case "media_player":
            // TV: encender/apagar (play/pausa en una TV no hace nada útil); parlantes: play/pausa
            if let e = e(id), e.esTV { servicio(dom, e.estado == "off" || !e.disponible ? "turn_on" : "turn_off", entidad: id) }
            else { servicio(dom, "media_play_pause", entidad: id) }
        case "scene", "script":
            servicio(dom, "turn_on", entidad: id)
        default:
            servicio("homeassistant", "toggle", entidad: id)
        }
    }

    // MARK: estadísticas (recorder)

    /// id = el instante: estable entre recálculos (con UUID cada conversión creaba puntos «nuevos» y Swift Charts
    /// rehacía el gráfico entero en cada redibujo).
    struct Punto: Identifiable, Equatable {
        let t: Date
        let v: Double
        var id: Date { t }
    }

    /// Serie de estadísticas: `tipo` = "mean" (potencia, temperatura) o "change" (energía por período).
    /// Una pantalla abierta junto con la app (o recién reconectada) pide datos antes de que exista la conexión: esperarla
    /// hasta 10 s en vez de devolver vacío («Sin datos en este período», 2026-11-08).
    func conexionLista() async -> Conexion? {
        for _ in 0..<40 where conexion == nil { try? await Task.sleep(for: .milliseconds(250)) }
        return conexion
    }

    func estadisticas(_ ids: [String], desde: Date, periodo: String, tipo: String, crudo: Bool = false) async -> [String: [Punto]] {
        guard let c = await conexionLista() else { return [:] }
        let f = ISO8601DateFormatter()
        let r = try? await c.comando(["type": "recorder/statistics_during_period", "start_time": f.string(from: desde),
                                      "statistic_ids": ids, "period": periodo, "types": [tipo],
                                      "units": ["energy": "kWh"]])   // un contador en Wh (MSS715) llega convertido a kWh
        guard let d = r as? [String: [[String: Any]]] else { return [:] }
        return d.mapValues { filas in
            let pts = filas.compactMap { x -> Punto? in
                guard let ms = x["start"] as? Double, let v = x[tipo] as? Double else { return nil }
                return Punto(t: Date(timeIntervalSince1970: ms / 1000), v: v)
            }
            return (tipo == "change" || crudo) ? pts : Self.reducir(pts)   // las barras de energía se suman: no se promedian
        }
    }

    /// Cambio de cada estadística en el mes o el año en curso (periodo «month» | «year»), 1.25.0 (Respaldo › Uso).
    func cambioPeriodo(_ ids: [String], periodo: String) async -> [String: Double] {
        guard let c = await conexionLista() else { return [:] }
        var out: [String: Double] = [:]
        for id in ids {
            let r = try? await c.comando(["type": "recorder/statistic_during_period", "statistic_id": id,
                                          "calendar": ["period": periodo], "types": ["change"]])
            out[id] = max(0, ((r as? [String: Any])?["change"] as? Double) ?? 0)
        }
        return out
    }

    /// kWh de hoy de cada estadística (cambio desde la medianoche).
    func cambioDeHoy(_ ids: [String]) async -> [String: Double] {
        guard let c = await conexionLista() else { return [:] }
        return await withTaskGroup(of: (String, Double).self) { g in
            for id in ids {
                g.addTask {
                    let r = try? await c.comando(["type": "recorder/statistic_during_period", "statistic_id": id,
                                                  "calendar": ["period": "day"], "types": ["change"]])
                    return (id, max(0, ((r as? [String: Any])?["change"] as? Double) ?? 0))
                }
            }
            var out: [String: Double] = [:]
            for await (id, v) in g { out[id] = v }
            return out
        }
    }

    // MARK: registro de entidades (áreas y etiquetas)

    struct Reg {
        var area: String?
        var dispositivo: String?
        var etiquetas: [String]
        var nombre: String?
        var icono: String?
        var dp: Int? = nil   // display_precision del registro (CPU con 2 decimales)
        /// gestión (2026-11-15): diagnóstico/configuración, oculta y plataforma (Dispositivos elige la entidad principal sin estas)
        var categoria = false
        var oculta = false
        var plataforma: String? = nil
    }

    /// Tras un cambio de gestión (área de un dispositivo, nombre): el registro se vuelve a bajar.
    func cargaRegistroInvalida() {
        cargaRegistro = nil
        Task { await cargarRegistro() }
    }

    /// Área de un dispositivo (registro de dispositivos).
    func areaDe(dispositivo d: String) -> String? { areaDispositivo[d] }

    func cargarRegistro() async {
        if let t = cargaRegistro { await t.value; return }
        let t = Task { @MainActor in
            guard let c = conexion else { return }
            let ents = try? await c.comando(["type": "config/entity_registry/list_for_display"])
            let devs = try? await c.comando(["type": "config/device_registry/list"])
            let ars = try? await c.comando(["type": "config/area_registry/list"])
            var reg: [String: Reg] = [:]
            for x in ((ents as? [String: Any])?["entities"] as? [[String: Any]]) ?? [] {
                guard let id = x["ei"] as? String else { continue }
                reg[id] = Reg(area: x["ai"] as? String, dispositivo: x["di"] as? String, etiquetas: x["lb"] as? [String] ?? [],
                              nombre: x["en"] as? String, icono: x["ic"] as? String, dp: x["dp"] as? Int,
                              categoria: x["ec"] != nil, oculta: x["hb"] != nil, plataforma: x["pl"] as? String)
            }
            var ad: [String: String] = [:]
            for d in (devs as? [[String: Any]]) ?? [] {
                if let id = d["id"] as? String, let a = d["area_id"] as? String { ad[id] = a }
            }
            areaDispositivo = ad
            areasHA = ((ars as? [[String: Any]]) ?? []).compactMap { a in
                (a["area_id"] as? String).map { ($0, a["name"] as? String ?? $0) }
            }.sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
            registro = reg
        }
        cargaRegistro = t
        await t.value
        if registro.isEmpty { cargaRegistro = nil }   // sin conexión: reintentar la próxima vez
    }

    /// Área de una entidad: la suya o la de su dispositivo (como el frontend).
    func area(_ id: String) -> String? {
        guard let r = registro[id] else { return nil }
        return r.area ?? r.dispositivo.flatMap { areaDispositivo[$0] }
    }

    /// Ícono de una entidad: el elegido con «Cambiar ícono» (registro; también llega como atributo `icon`) o el de su
    /// clase/dominio. Lo usan los tiles para que el ícono elegido se mantenga (2026-10-23).
    func icono(_ id: String) -> String { registro[id]?.icono ?? FichaEntidad.icono(e(id)) }

    func tiene(_ id: String, etiqueta: String) -> Bool { registro[id]?.etiquetas.contains(etiqueta) ?? false }

    /// Pone o quita una etiqueta del registro (la crea si no existe), como `alternarEtiqueta` del web.
    func alternar(_ id: String, etiqueta: String, nombre: String, icono: String, color: String) async {
        await cargarRegistro()
        guard var ls = registro[id]?.etiquetas else { return }
        if ls.contains(etiqueta) {
            ls.removeAll { $0 == etiqueta }
        } else {
            let todas = (try? await comando(["type": "config/label_registry/list"])) as? [[String: Any]] ?? []
            if !todas.contains(where: { $0["label_id"] as? String == etiqueta }) {
                _ = try? await comando(["type": "config/label_registry/create", "name": nombre, "icon": icono, "color": color])
            }
            ls.append(etiqueta)
        }
        await actualizarRegistro(id, ["labels": ls])
    }

    /// `config/entity_registry/update` (labels, name, icon, area_id; nil = volver al de la integración).
    func actualizarRegistro(_ id: String, _ campos: [String: Any]) async {
        var m: [String: Any] = ["type": "config/entity_registry/update", "entity_id": id]
        m.merge(campos) { _, b in b }
        guard let r = (try? await comando(m)) as? [String: Any], let x = r["entity_entry"] as? [String: Any] else { return }
        if campos["name"] != nil { renombradosAqui[id] = x["name"] as? String }   // nil (nombre original) lo quita
        registro[id] = Reg(area: x["area_id"] as? String, dispositivo: x["device_id"] as? String,
                           etiquetas: x["labels"] as? [String] ?? [], nombre: x["name"] as? String, icono: x["icon"] as? String)
    }
}
