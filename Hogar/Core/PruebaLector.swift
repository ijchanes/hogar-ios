#if DEBUG
import Foundation

/// Prueba de punta a punta de la lectura de los widgets (2026-12-04): con `HOGAR_PRUEBA_LECTOR=<refresh token>` (de un
/// usuario NO administrador, p. ej. «Pared») guarda la sesión de Terralta en el llavero, corre cada lectura del `Lector`
/// y escribe el resultado en la consola (`simctl launch --stdout`). Solo en Debug.
enum PruebaLector {
    static func arrancarSiCorresponde() {
        guard let r = ProcessInfo.processInfo.environment["HOGAR_PRUEBA_LECTOR"], !r.isEmpty else { return }
        Llavero.guardar(texto: r, cuenta: "refresh.\(Sitio.terralta.id)")
        Task.detached {
            func linea(_ n: String, _ v: Any?) { print("LECTOR \(n): \(v.map { String(describing: $0) } ?? "nil")") }
            linea("leer", await Lector.leer(.terralta))
            linea("wallbox", await Lector.leerWallbox(.terralta))
            linea("energia", await Lector.leerEnergia(.terralta))
            linea("humedad", await Lector.leerHumedad(.terralta))
            linea("auto", await Lector.leerAuto())
            linea("edge", await Lector.leerAuto("edge"))
            linea("aires", await Lector.leerAires())
            linea("casa", await Lector.leerCasa(.terralta))
            print("LECTOR fin")
            fflush(stdout)
        }
    }
}
#endif
