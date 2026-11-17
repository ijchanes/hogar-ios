import SwiftUI

/// Salud de los equipos siempre encendidos (2026-11-14, pedido del dueño): punto verde (ok) · ámbar (atención) · rojo (problema) · gris (sin datos),
/// del `sensor.salud_<id>` que arma HA (hogar_paquete.salud_equipos). El detalle la explica (`motivo`).
enum NivelSalud {
    case ok, atencion, problema, sinDatos
    init(_ estado: String?) {
        switch estado { case "ok": self = .ok; case "atencion": self = .atencion; case "problema": self = .problema; default: self = .sinDatos }
    }
    var color: Color {
        switch self { case .ok: .hogar("green"); case .atencion: .hogar("amber"); case .problema: .hogar("red"); case .sinDatos: .secondary }
    }
    var texto: String {
        switch self { case .ok: "Normal"; case .atencion: "Atención"; case .problema: "Problema"; case .sinDatos: "Sin datos" }
    }
}

extension Casa {
    /// El `sensor.salud_<id>` del equipo cuya ficha usa esta entidad (nil si no es un siempre-encendido).
    func saludDe(_ entidad: String?) -> Entidad? {
        guard let entidad else { return nil }
        for p in manifiesto?.piezas ?? [] {
            if let q = p.equipos.first(where: { $0.e == entidad }), let s = q.salud { return e(s) }
        }
        return nil
    }

    /// El `sensor.salud_<id>` de un equipo de Consumos por su potencia o su lista de entidades asociadas.
    func saludDeEquipo(_ eq: Manifiesto.Consumos.Eq) -> Entidad? {
        for pot in eq.p {
            if let s = saludDe(pot) { return s }
        }
        for ent in eq.e {
            if let s = saludDe(ent) { return s }
        }
        return nil
    }
}

/// Tarjeta de salud en el detalle de un equipo.
struct SaludTarjeta: View {
    let salud: Entidad
    var titulo: String? = nil
    var body: some View {
        let n = NivelSalud(salud.disponible ? salud.estado : nil)
        let nombre = titulo ?? salud.attrs["equipo"] as? String
        Tarjeta(padding: 14) {
            HStack(spacing: 12) {
                Circle().fill(n.color).frame(width: 14, height: 14).shadow(color: n.color.opacity(0.6), radius: 4)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(nombre.map { "Salud \($0) · \(n.texto)" } ?? "Salud · \(n.texto)").font(.subheadline.weight(.semibold))
                        Spacer()
                        if let r = salud.texto("resumen") { Text(r).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                    }
                    if let m = salud.texto("motivo") { Text(m).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }
}
