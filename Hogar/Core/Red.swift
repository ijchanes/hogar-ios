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

    static func json(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}
