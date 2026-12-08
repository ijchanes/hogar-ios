import Foundation

/// Los dos HA. En casa (o por el túnel S2S) se usa la IP local; fuera, el dominio de Cloudflare, que exige el
/// certificado de cliente (mTLS) importado en Ajustes.
struct Sitio: Identifiable, Hashable {
    let id: String
    let nombre: String
    let local: URL
    let remota: URL

    static let terralta = Sitio(id: "terralta", nombre: "Terralta",
                                local: URL(string: "http://10.10.31.6:8123")!,
                                remota: URL(string: "https://haos.globalhomelab.com")!)
    static let marbella = Sitio(id: "marbella", nombre: "Marbella",
                                local: URL(string: "http://10.10.71.6:8123")!,
                                remota: URL(string: "https://haos-marbella.globalhomelab.com")!)
    static let todos = [terralta, marbella]

    /// Nombre de la casa para títulos (1.64.0, dueño): Marbella es «Bahía Bonita»
    var titulo: String { id == "marbella" ? "Bahía Bonita" : nombre }

    static func porId(_ id: String?) -> Sitio { todos.first { $0.id == id } ?? terralta }
}
