import XCTest

/// QA visual de toda la app (1.7.0, pedido del dueño: «todas las secciones de la app con el mismo lenguaje»): abre cada
/// sección y la captura arriba y una pantalla más abajo, en modo oscuro. Para comparar antes/después y ver lo que no calza.
final class AppQA: XCTestCase {
    private let dir = ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory()
    private var sitio: String { ProcessInfo.processInfo.environment["HOGAR_SITIO"] ?? "terralta" }
    static let secciones = ["inicio", "habitaciones", "luces", "clima", "energia", "homelab", "seguridad", "camaras", "musica",
                            "actividad", "movimiento", "baterias", "dispositivos", "auto", "docker",
                            "gestion-servidor", "gestion-integraciones", "gestion-automatizaciones", "gestion-familia"]

    private func foto(_ n: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(sitio)-app-\(n).png"))
    }

    func testTodasLasSecciones() {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let solo = (env["HOGAR_SECCIONES"] ?? "").split(separator: ",").map(String.init)
        for s in Self.secciones where solo.isEmpty || solo.contains(s) {
            if sitio == "marbella" && ["auto", "docker"].contains(s) { continue }
            let app = XCUIApplication()
            app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": s]
            app.launchArguments = ["-sitio", sitio]
            app.launch()
            sleep(UInt32(env["HOGAR_ESPERA"] ?? "7") ?? 7)
            foto("\(s)-0")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.80))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.25)))
            sleep(2)
            foto("\(s)-1")
            app.terminate()
        }
    }
}
