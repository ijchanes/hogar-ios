import SwiftUI

/// CO₂ de la noche (2026-11-21, pedido del dueño: «si me voy a acostar y está muy alto, antes de apagar todas las luces me
/// sirve saber que tengo que abrir una ventana»). Base: sensor.co2_noche (hogar_paquete.co2_noche): por dormitorio el CO₂ de
/// ahora, el proyectado a las 07 h (+45 ppm/h de sueño con la ventana cerrada) y si va a amanecer sobre el umbral.
struct PiezaCO2: Identifiable {
    let n: String
    let ppm, proy: Int
    let abierta, alerta: Bool
    var id: String { n }

    @MainActor static func de(_ casa: Casa) -> (piezas: [PiezaCO2], frase: String, horas: Double, umbral: Int)? {
        guard let id = casa.manifiesto?.ahora?.co2_noche, let e = casa.e(id) else { return nil }
        let l = (e.attrs["piezas"] as? [[String: Any]]) ?? []
        let ps = l.compactMap { x -> PiezaCO2? in
            guard let n = x["n"] as? String else { return nil }
            let num = { (k: String) in (x[k] as? NSNumber)?.intValue ?? 0 }
            return PiezaCO2(n: n, ppm: num("ppm"), proy: num("proy"),
                            abierta: (x["abierta"] as? Bool) ?? false, alerta: (x["alerta"] as? Bool) ?? false)
        }
        let horas = (e.attrs["horas"] as? NSNumber)?.doubleValue ?? Double("\(e.attrs["horas"] ?? 0)") ?? 0
        let umbral = (e.attrs["umbral"] as? NSNumber)?.intValue ?? Int("\(e.attrs["umbral"] ?? 1000)") ?? 1000
        return (ps, e.texto("frase") ?? "", horas, umbral)
    }

    /// semáforo del anillo del Master: verde < 1.000, amarillo < 1.300, naranjo < 1.500, rojo
    static func color(_ v: Int) -> Color {
        v >= 1500 ? .red : v >= 1300 ? .orange : v >= 1000 ? Color(red: 1, green: 0.75, blue: 0) : .green
    }
}

struct AireBanda: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav

    var body: some View {
        if let d = PiezaCO2.de(casa), !d.piezas.isEmpty {
            let noche = d.horas > 0
            let alertas = d.piezas.filter(\.alerta)
            Button { nav.ruta.append(.nativa("clima")) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Icono(nombre: "mdi:molecule-co2", tam: 16).foregroundStyle(alertas.isEmpty ? Color.green : PiezaCO2.color(1000))
                        Text(noche ? "Aire esta noche" : "Aire").font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                        Text(noche ? "ahora → 07 h" : "ahora").font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    VStack(spacing: 6) {
                        ForEach(d.piezas) { p in
                            HStack(spacing: 8) {
                                Text(p.n).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(p.ppm)").font(.subheadline.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(PiezaCO2.color(p.ppm))
                                if noche {
                                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                                    Text("~\(p.proy)").font(.subheadline.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(p.abierta ? .secondary : PiezaCO2.color(p.proy))
                                        .frame(minWidth: 52, alignment: .trailing)
                                }
                                Icono(nombre: p.abierta ? "mdi:window-open-variant" : "mdi:window-closed-variant", tam: 15)
                                    .foregroundStyle(p.abierta ? Color.teal : (p.alerta ? PiezaCO2.color(p.proy) : .secondary))
                                    .frame(width: 22)
                            }
                        }
                    }
                    if !d.frase.isEmpty {
                        HStack(spacing: 6) {
                            Icono(nombre: alertas.isEmpty ? "mdi:check-circle-outline" : "mdi:window-open-variant", tam: 14)
                            Text(d.frase).lineLimit(2)
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(alertas.isEmpty ? Color.green : PiezaCO2.color(alertas.map(\.proy).max() ?? 1000))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.tocable)
        }
    }
}

extension Casa {
    /// Antes de apagar todo de noche (21–05 h): si algún dormitorio va a amanecer con el CO₂ alto y la ventana cerrada, pregunta
    /// («Abre la ventana de Antonia antes de dormir») con [Apagar igual] / [Cancelar]. `flujo`: solo los de co2_chequeo.
    func antesDeApagar(flujo: String? = nil, _ accion: @escaping () -> Void) {
        let h = Calendar.current.component(.hour, from: Date())
        let lista = manifiesto?.ahora?.co2_chequeo ?? []
        guard h >= 21 || h < 5, flujo.map({ lista.contains($0) }) ?? true, let d = PiezaCO2.de(self) else { accion(); return }
        let al = d.piezas.filter(\.alerta)
        guard !al.isEmpty else { accion(); return }
        let det = al.map { "\($0.n): \($0.ppm) ppm → ~\($0.proy) a las 07 h" }.joined(separator: "\n")
        Presentador.confirmar("¿Ventilar antes de dormir?", "\(d.frase).\n\n\(det)", boton: "Apagar igual", accion: accion)
    }
}
