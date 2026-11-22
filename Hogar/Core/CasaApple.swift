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
        /// habitación → otros nombres con que puede existir en Casa: se juntan en una sola (2026-11-22)
        let alias: [String: [String]]?
        struct Fila: Decodable { let accesorio: String; let habitacion: String; let nombre: String?; let serie: String? }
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
        var movidos = 0, renombrados = 0, nuevas = 0, fallas = 0, juntadas = 0
        // 1) habitaciones equivalentes («Antonia» y «Dormitorio Antonia») → una sola con el nombre de Hogar: la que ya existe se
        // renombra, lo que haya en las demás (también lo que no viene de HA) se mueve allí y la vacía se borra
        let norm = { (x: String) in x.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) }
        for hab in Set(t.accesorios.map(\.habitacion)) {
            let nombres = Set(([hab] + (t.alias?[hab] ?? [])).map(norm))
            let candidatas = casa.rooms.filter { nombres.contains(norm($0.name)) }
            guard !candidatas.isEmpty else { continue }
            let destino = candidatas.first { norm($0.name) == norm(hab) }
                ?? candidatas.max { $0.accessories.count < $1.accessories.count }!
            if destino.name != hab {
                do { try await destino.updateName(hab) } catch { fallas += 1 }
            }
            for r in candidatas where r.uniqueIdentifier != destino.uniqueIdentifier {
                for a in r.accessories {
                    do { try await casa.assignAccessory(a, to: destino); movidos += 1 } catch { fallas += 1 }
                }
                if r.accessories.isEmpty {
                    do { try await casa.removeRoom(r); juntadas += 1 } catch { fallas += 1 }
                }
            }
        }
        // 2026-11-22: primero por el número de serie (el puente Matter pone el entity_id, cortado a 32), que no cambia al renombrar
        // ni cuando Casa agrega « 2» a un nombre repetido; si no hay serie, por el nombre sin ese sufijo
        let porSerie = Dictionary(t.accesorios.compactMap { f in f.serie.map { ($0, f) } }, uniquingKeysWith: { a, _ in a })
        for acc in casa.accessories {
            let limpio = acc.name.replacingOccurrences(of: #" \d+$"#, with: "", options: .regularExpression)
            let porNombre = [acc.name, limpio].lazy.compactMap { n in ambiguos.contains(n) ? nil : filas[n] }.first
            guard let f = Self.serie(acc).flatMap({ porSerie[$0] }) ?? porNombre else { continue }
            var pieza = casa.rooms.first { norm($0.name) == norm(f.habitacion) }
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
            + (juntadas > 0 ? ", \(juntadas) habitaciones repetidas juntadas" : "")
            + (ambiguos.isEmpty ? "" : ", \(ambiguos.count) nombres repetidos sin tocar")
            + (fallas > 0 ? ", \(fallas) fallas" : "") + "."
    }
}

extension CasaApple {
    /// Número de serie del accesorio (servicio «Información del accesorio»).
    nonisolated static func serie(_ a: HMAccessory) -> String? {
        a.services.first { $0.serviceType == HMServiceTypeAccessoryInformation }?
            .characteristics.first { $0.characteristicType == HMCharacteristicTypeSerialNumber }?.value as? String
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
