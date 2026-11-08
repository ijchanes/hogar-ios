import Foundation

/// Cliente de la API WebSocket de HA: autenticación, comandos con respuesta (id → continuation) y suscripciones
/// (subscribe_entities, render_template). Sin dependencias externas: URLSessionWebSocketTask + el DelegadoTLS (mTLS).
final class Conexion: @unchecked Sendable {
    enum Falla: LocalizedError {
        case auth, cerrada, ha(String)
        var errorDescription: String? {
            switch self {
            case .auth: return "HA rechazó la sesión."
            case .cerrada: return "Se cortó la conexión con HA."
            case .ha(let m): return m
            }
        }
    }

    typealias Evento = ([String: Any]) -> Void

    private let tarea: URLSessionWebSocketTask
    private let lock = NSLock()
    private var siguiente = 1
    private var pendientes: [Int: CheckedContinuation<Any, Error>] = [:]
    private var suscripciones: [Int: Evento] = [:]
    private var cerrada = false
    var alCerrar: (() -> Void)?

    init(base: URL, sesion: URLSession) {
        var c = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        c.scheme = base.scheme == "https" ? "wss" : "ws"
        c.path = "/api/websocket"
        tarea = sesion.webSocketTask(with: c.url!)
        tarea.maximumMessageSize = 32 * 1024 * 1024   // subscribe_entities inicial con atributos completos
    }

    func conectar(token: String) async throws {
        tarea.resume()
        _ = try await recibir()                                       // auth_required
        try await enviarCrudo(["type": "auth", "access_token": token])
        let r = try await recibir()
        guard r["type"] as? String == "auth_ok" else { throw Falla.auth }
        Task.detached { [weak self] in await self?.bucle() }
        Task.detached { [weak self] in await self?.latido() }
    }

    func cerrar() {
        tarea.cancel(with: .goingAway, reason: nil)
        terminar()
    }

    /// Comando con respuesta: devuelve `result` o lanza el error de HA.
    @discardableResult
    func comando(_ msg: [String: Any]) async throws -> Any {
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Any, Error>) in
            if enviar(msg, registrar: { pendientes[$0] = k }) == nil { k.resume(throwing: Falla.cerrada) }
        }
    }

    /// Suscripción: `alEvento` recibe cada `event`. Devuelve el id (para desuscribir).
    @discardableResult
    func suscribir(_ msg: [String: Any], alEvento: @escaping Evento) async throws -> Int {
        var id = 0
        _ = try await withCheckedThrowingContinuation { (k: CheckedContinuation<Any, Error>) in
            if let i = enviar(msg, registrar: { suscripciones[$0] = alEvento; pendientes[$0] = k }) { id = i }
            else { k.resume(throwing: Falla.cerrada) }
        }
        return id
    }

    func desuscribir(_ id: Int) {
        lock.withLock { suscripciones[id] = nil }
        Task { try? await comando(["type": "unsubscribe_events", "subscription": id]) }
    }

    // MARK: interno

    /// HA exige ids crecientes EN EL ORDEN EN QUE LLEGAN (si no, responde `id_reuse` y el comando falla): antes cada
    /// comando reservaba su id y lo enviaba desde su propia Task, y con varios a la vez (kWh de hoy de cada equipo,
    /// 2026-11-07) salían desordenados → la mitad volvía en error y se leía como 0. Ahora el id se asigna y el mensaje
    /// entra a la cola del socket (que respeta el orden de `send`) dentro del mismo candado.
    /// Devuelve el id, o nil si la conexión está cerrada (entonces no registra nada).
    private func enviar(_ msg: [String: Any], registrar: (Int) -> Void) -> Int? {
        lock.withLock { () -> Int? in
            if cerrada { return nil }
            siguiente += 1
            let id = siguiente
            var m = msg
            m["id"] = id
            registrar(id)
            let texto = (try? JSONSerialization.data(withJSONObject: m)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            tarea.send(.string(texto)) { [weak self] error in
                guard let self, let error else { return }
                lock.withLock { self.suscripciones[id] = nil }
                self.responder(id, .failure(error))
            }
            return id
        }
    }

    private func enviarCrudo(_ m: [String: Any]) async throws {
        let d = try JSONSerialization.data(withJSONObject: m)
        try await tarea.send(.string(String(decoding: d, as: UTF8.self)))
    }

    private func recibir() async throws -> [String: Any] {
        switch try await tarea.receive() {
        case .string(let s): return Red.json(Data(s.utf8))
        case .data(let d): return Red.json(d)
        @unknown default: return [:]
        }
    }

    private func bucle() async {
        while true {
            do {
                let m = try await recibir()
                despachar(m)
            } catch {
                terminar()
                return
            }
        }
    }

    /// Ping cada 30 s: detecta conexiones muertas (cambio de Wi-Fi a datos) antes que el sistema.
    private func latido() async {
        while true {
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            let fin = lock.withLock { cerrada }
            if fin { return }
            do {
                try await withThrowingTaskGroup(of: Void.self) { g in
                    g.addTask { _ = try await self.comando(["type": "ping"]) }
                    g.addTask { try await Task.sleep(nanoseconds: 10_000_000_000); throw Falla.cerrada }
                    try await g.next()
                    g.cancelAll()
                }
            } catch {
                cerrar()
                return
            }
        }
    }

    private func despachar(_ m: [String: Any]) {
        let id = (m["id"] as? Int) ?? 0
        switch m["type"] as? String {
        case "result":
            if m["success"] as? Bool == true {
                responder(id, .success(m["result"] ?? NSNull()))
            } else {
                let e = (m["error"] as? [String: Any])?["message"] as? String ?? "Error de HA"
                responder(id, .failure(Falla.ha(e)))
            }
        case "pong":
            responder(id, .success(NSNull()))
        case "event":
            let f = lock.withLock { suscripciones[id] }
            if let ev = m["event"] as? [String: Any] { f?(ev) }
        default:
            break
        }
    }

    private func responder(_ id: Int, _ r: Result<Any, Error>) {
        let k = lock.withLock { pendientes.removeValue(forKey: id) }
        k?.resume(with: r)
    }

    private func terminar() {
        let ks: [CheckedContinuation<Any, Error>]? = lock.withLock {
            if cerrada { return nil }
            cerrada = true
            let v = Array(pendientes.values)
            pendientes.removeAll()
            suscripciones.removeAll()
            return v
        }
        guard let ks else { return }
        ks.forEach { $0.resume(throwing: Falla.cerrada) }
        alCerrar?()
    }
}
