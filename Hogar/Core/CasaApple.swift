import Foundation
import HomeKit
import Observation

/// «Ordenar Casa de Apple» (2026-10-31, pedido del dueño: el espejo Matter deja todo en la habitación por omisión y son
/// muchos accesorios). Matter no transmite habitaciones; HA publica `casa.json` (ha_automations/casa_apple.py: nombre
/// con que llega cada accesorio a Casa → pieza de Hogar y nombre limpio) y la app, con permiso de HomeKit, crea las
/// habitaciones que falten, mueve cada accesorio a la suya y le pone el nombre limpio. Un nombre repetido que va a
/// piezas distintas se deja como está. Se puede repetir: lo ya ordenado no cambia.
@MainActor @Observable
final class CasaApple: NSObject {
    static let compartido = CasaApple()
    private(set) var estado: String?
    private(set) var trabajando = false
    @ObservationIgnored private var manager: HMHomeManager?
    @ObservationIgnored private var esperaCasas: CheckedContinuation<Void, Never>?

    struct Tabla: Decodable {
        let casa: String
        let accesorios: [Fila]
        struct Fila: Decodable { let accesorio: String; let habitacion: String; let nombre: String? }
    }

    func ordenar(_ datos: Data) async {
        trabajando = true
        defer { trabajando = false }
        guard let t = try? JSONDecoder().decode(Tabla.self, from: datos) else { estado = "No pude leer la tabla de HA."; return }
        if manager == nil {
            let m = HMHomeManager()
            manager = m
            await withCheckedContinuation { c in esperaCasas = c; m.delegate = self }
        }
        guard let m = manager else { return }
        guard let casa = m.homes.first(where: { $0.name.localizedCaseInsensitiveContains(t.casa) })
                ?? (m.homes.count == 1 ? m.homes.first : nil) else {
            estado = "No encontré la casa «\(t.casa)» en Casa (hay: \(m.homes.map(\.name).joined(separator: ", ")))."
            return
        }
        // nombre → fila; los nombres repetidos que van a piezas distintas no se tocan
        var filas: [String: Tabla.Fila] = [:], ambiguos = Set<String>()
        for f in t.accesorios {
            if let ya = filas[f.accesorio], ya.habitacion != f.habitacion { ambiguos.insert(f.accesorio) } else { filas[f.accesorio] = f }
        }
        var movidos = 0, renombrados = 0, nuevas = 0, fallas = 0
        for acc in casa.accessories {
            guard let f = filas[acc.name], !ambiguos.contains(acc.name) else { continue }
            var pieza = casa.rooms.first { $0.name == f.habitacion }
            if pieza == nil {
                do { pieza = try await casa.addRoom(named: f.habitacion); nuevas += 1 } catch { fallas += 1; continue }
            }
            if let pieza, acc.room?.uniqueIdentifier != pieza.uniqueIdentifier {
                do { try await casa.assignAccessory(acc, to: pieza); movidos += 1 } catch { fallas += 1 }
            }
            if let n = f.nombre, !n.isEmpty, n != acc.name {
                do { try await acc.updateName(n); renombrados += 1 } catch { fallas += 1 }
            }
        }
        estado = "\(casa.name): \(movidos) movidos, \(renombrados) renombrados, \(nuevas) habitaciones nuevas"
            + (ambiguos.isEmpty ? "" : ", \(ambiguos.count) nombres repetidos sin tocar")
            + (fallas > 0 ? ", \(fallas) fallas" : "") + "."
    }
}

extension CasaApple: HMHomeManagerDelegate {
    nonisolated func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        MainActor.assumeIsolated {
            esperaCasas?.resume()
            esperaCasas = nil
        }
    }
}
