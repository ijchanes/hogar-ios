import Foundation

/// Inicio de sesión nativo contra HA (el mismo login flow del frontend web): usuario y contraseña → código →
/// access token (30 min) + refresh token (guardado en el llavero; HA lo muestra en el perfil como «hogar.terralta.app»).
enum Auth {
    // client_id y redirect_uri con el mismo host: HA los acepta sin ir a buscar la página del cliente (IndieAuth)
    static let clientID = "https://hogar.terralta.app/"
    static let redirect = "https://hogar.terralta.app/auth"

    struct Tokens {
        let access: String
        let refresh: String
        let vence: Date
    }

    enum Falla: LocalizedError {
        case credenciales, servidor(String)
        var errorDescription: String? {
            switch self {
            case .credenciales: return "Usuario o contraseña incorrectos."
            case .servidor(let m): return m
            }
        }
    }

    static func login(base: URL, usuario: String, clave: String, sesion: URLSession) async throws -> Tokens {
        let flujo = try await post(base.appendingPathComponent("auth/login_flow"), json: [
            "client_id": clientID, "handler": ["homeassistant", NSNull()], "redirect_uri": redirect], sesion: sesion)
        guard let id = flujo["flow_id"] as? String else { throw Falla.servidor("HA no inició el login.") }
        let paso = try await post(base.appendingPathComponent("auth/login_flow/\(id)"), json: [
            "username": usuario, "password": clave, "client_id": clientID], sesion: sesion)
        guard paso["type"] as? String == "create_entry", let codigo = paso["result"] as? String else {
            throw Falla.credenciales
        }
        return try await token(base: base, campos: ["grant_type": "authorization_code", "code": codigo], refresh: nil, sesion: sesion)
    }

    static func refrescar(base: URL, refresh: String, sesion: URLSession) async throws -> Tokens {
        try await token(base: base, campos: ["grant_type": "refresh_token", "refresh_token": refresh], refresh: refresh, sesion: sesion)
    }

    private static func token(base: URL, campos: [String: String], refresh: String?, sesion: URLSession) async throws -> Tokens {
        var r = URLRequest(url: base.appendingPathComponent("auth/token"))
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = (campos.merging(["client_id": clientID]) { a, _ in a }).map { URLQueryItem(name: $0.key, value: $0.value) }
        r.httpBody = Data((c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, resp) = try await sesion.data(for: r)
        let j = Red.json(data)
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let access = j["access_token"] as? String else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 400 { throw Falla.credenciales }
            // 5xx = no llegó a HA (Cloudflare sin túnel, HA reiniciando): no es un token rechazado (2026-12-07)
            if code >= 500 { throw Falla.servidor("HA no responde (\(code)).") }
            throw Falla.servidor("HA rechazó el token (\(code)).")
        }
        let vida = (j["expires_in"] as? Double) ?? 1800
        return Tokens(access: access, refresh: (j["refresh_token"] as? String) ?? refresh ?? "",
                      vence: Date().addingTimeInterval(vida - 60))
    }

    private static func post(_ url: URL, json: [String: Any], sesion: URLSession) async throws -> [String: Any] {
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: json)
        let (data, resp) = try await sesion.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            if code == 403 { throw Falla.servidor("Acceso bloqueado (¿falta el certificado para fuera de casa?).") }
            throw Falla.servidor("HA respondió \(code).")
        }
        return Red.json(data)
    }
}
