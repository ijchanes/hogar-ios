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
        let id = reservarId()
        var m = msg
        m["id"] = id
        return try await withCheckedThrowingContinuation { (k: CheckedContinuation<Any, Error>) in
            lock.lock()
            if cerrada { lock.unlock(); k.resume(throwing: Falla.cerrada); return }
            pendientes[id] = k
            lock.unlock()
            Task { do { try await self.enviarCrudo(m) } catch { self.responder(id, .failure(error)) } }
        }
    }

    /// Suscripción: `alEvento` recibe cada `event`. Devuelve el id (para desuscribir).
    @discardableResult
    func suscribir(_ msg: [String: Any], alEvento: @escaping Evento) async throws -> Int {
        let id = reservarId()
        lock.lock(); suscripciones[id] = alEvento; lock.unlock()
        var m = msg
        m["id"] = id
        do {
            _ = try await withCheckedThrowingContinuation { (k: CheckedContinuation<Any, Error>) in
                lock.lock(); pendientes[id] = k; lock.unlock()
                Task { do { try await self.enviarCrudo(m) } catch { self.responder(id, .failure(error)) } }
            }
        } catch {
            lock.lock(); suscripciones[id] = nil; lock.unlock()
            throw error
        }
        return id
    }

    func desuscribir(_ id: Int) {
        lock.lock(); suscripciones[id] = nil; lock.unlock()
        Task { try? await comando(["type": "unsubscribe_events", "subscription": id]) }
    }

    // MARK: interno

    private func reservarId() -> Int {
        lock.lock(); defer { lock.unlock() }
        siguiente += 1
        return siguiente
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
            lock.lock(); let fin = cerrada; lock.unlock()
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
            lock.lock(); let f = suscripciones[id]; lock.unlock()
            if let ev = m["event"] as? [String: Any] { f?(ev) }
        default:
            break
        }
    }

    private func responder(_ id: Int, _ r: Result<Any, Error>) {
        lock.lock()
        let k = pendientes.removeValue(forKey: id)
        lock.unlock()
        k?.resume(with: r)
    }

    private func terminar() {
        lock.lock()
        if cerrada { lock.unlock(); return }
        cerrada = true
        let ks = pendientes.values
        pendientes.removeAll()
        suscripciones.removeAll()
        lock.unlock()
        ks.forEach { $0.resume(throwing: Falla.cerrada) }
        alCerrar?()
    }
}
