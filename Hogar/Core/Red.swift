import Foundation

/// URLSession que presenta el certificado de cliente cuando el servidor lo pide (Cloudflare mTLS) y valida el
/// certificado del servidor de forma normal.
final class DelegadoTLS: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let identidad: SecIdentity?

    init(identidad: SecIdentity?) { self.identidad = identidad }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        responder(challenge, completionHandler)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        responder(challenge, completionHandler)
    }

    private func responder(_ c: URLAuthenticationChallenge,
                           _ fin: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if c.protectionSpace.authenticationMethod == NSURLAuthenticationMethodClientCertificate, let id = identidad {
            fin(.useCredential, URLCredential(identity: id, certificates: nil, persistence: .forSession))
        } else {
            fin(.performDefaultHandling, nil)
        }
    }
}

enum Red {
    static func sesion(identidad: SecIdentity?, espera: TimeInterval = 15) -> (URLSession, DelegadoTLS) {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = espera
        cfg.waitsForConnectivity = false
        let d = DelegadoTLS(identidad: identidad)
        return (URLSession(configuration: cfg, delegate: d, delegateQueue: nil), d)
    }

    /// ¿Responde HA en esta URL? (GET /manifest.json del frontend, público, sin token)
    static func responde(_ base: URL, sesion: URLSession) async -> Bool {
        var r = URLRequest(url: base.appendingPathComponent("manifest.json"))
        r.timeoutInterval = 2.5
        guard let (_, resp) = try? await sesion.data(for: r) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }

    /// Por qué no se llega a una casa (2026-12-07, pedido del dueño: con GTD caído en Marbella la app decía «HA rechazó el
    /// token (530)» y Terralta «Servicio web caído · HA Marbella»). Fuera de casa se entra por Cloudflare: si Cloudflare
    /// contesta 502/521–524/530 es que el túnel de la casa no llega (la casa sin internet, o su HA y su UDM caídos); si
    /// el iPhone no tiene red, el problema es el iPhone. Cualquier otra respuesta = HA contesta y el problema es otro.
    enum Caida { case casaSinInternet, iphoneSinInternet, otra }
    static let codigosTunel: Set<Int> = [502, 521, 522, 523, 524, 530]

    static func diagnosticar(_ base: URL, sesion: URLSession) async -> Caida {
        var r = URLRequest(url: base.appendingPathComponent("manifest.json"))
        r.timeoutInterval = 6
        do {
            let (_, resp) = try await sesion.data(for: r)
            return codigosTunel.contains((resp as? HTTPURLResponse)?.statusCode ?? 0) ? .casaSinInternet : .otra
        } catch let e as URLError where [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(e.code) {
            return .iphoneSinInternet
        } catch let e as URLError where [.timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(e.code) {
            return .casaSinInternet
        } catch {
            return .otra
        }
    }

    static func json(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}
