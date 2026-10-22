import Foundation
import Security

/// Keychain: refresh token de cada sitio y el certificado de cliente (.p12 + su clave) para el mTLS de Cloudflare.
enum Llavero {
    private static let servicio = "cl.terralta.hogar"

    static func guardar(_ datos: Data, cuenta: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: servicio, kSecAttrAccount as String: cuenta]
        SecItemDelete(base as CFDictionary)
        var nuevo = base
        nuevo[kSecValueData as String] = datos
        nuevo[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(nuevo as CFDictionary, nil)
    }

    static func leer(_ cuenta: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servicio,
                                kSecAttrAccount as String: cuenta, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var r: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess ? r as? Data : nil
    }

    static func borrar(_ cuenta: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servicio,
                                kSecAttrAccount as String: cuenta]
        SecItemDelete(q as CFDictionary)
    }

    static func texto(_ cuenta: String) -> String? { leer(cuenta).flatMap { String(data: $0, encoding: .utf8) } }
    static func guardar(texto: String, cuenta: String) { guardar(Data(texto.utf8), cuenta: cuenta) }

    // MARK: certificado de cliente

    enum ErrorCertificado: LocalizedError {
        case clave, formato
        var errorDescription: String? {
            switch self {
            case .clave: return "La contraseña del certificado no es correcta."
            case .formato: return "El archivo no es un certificado .p12 válido."
            }
        }
    }

    /// Valida el .p12 con su contraseña y lo guarda; la identidad se reconstruye en cada arranque.
    static func importarCertificado(_ p12: Data, clave: String) throws {
        _ = try identidad(p12, clave: clave)
        guardar(p12, cuenta: "mtls.p12")
        guardar(texto: clave, cuenta: "mtls.clave")
    }

    static func identidadGuardada() -> SecIdentity? {
        guard let p12 = leer("mtls.p12"), let clave = texto("mtls.clave") else { return nil }
        return try? identidad(p12, clave: clave)
    }

    static var hayCertificado: Bool { leer("mtls.p12") != nil }

    private static func identidad(_ p12: Data, clave: String) throws -> SecIdentity {
        var items: CFArray?
        let st = SecPKCS12Import(p12 as CFData, [kSecImportExportPassphrase as String: clave] as CFDictionary, &items)
        if st == errSecAuthFailed { throw ErrorCertificado.clave }
        guard st == errSecSuccess, let lista = items as? [[String: Any]], let primero = lista.first,
              let id = primero[kSecImportItemIdentity as String] else { throw ErrorCertificado.formato }
        return id as! SecIdentity   // swiftlint:disable:this force_cast — CFType: el cast condicional siempre falla
    }
}
