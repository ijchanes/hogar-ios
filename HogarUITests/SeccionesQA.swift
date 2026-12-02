import XCTest

/// Todas las secciones (antes AppQA.testTodasLasSecciones, 352 s en serie). 2026-12-02 («los QA se demoran mucho, optimízalo»):
/// repartida en tres clases para que `xcodebuild -parallel-testing-enabled` las corra en simuladores distintos a la vez, y cada
/// pantalla espera la marca `hogar-listo` de la app (conectada y con manifiesto) + 1,5 s de dibujo, no 7 s fijos.
class SeccionesBase: XCTestCase {
    var dir: String { ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory() }
    var sitio: String { ProcessInfo.processInfo.environment["HOGAR_SITIO"] ?? "terralta" }

    func recorrer(_ secciones: [String]) {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let solo = (env["HOGAR_SECCIONES"] ?? "").split(separator: ",").map(String.init)
        let extra = Double(env["HOGAR_ESPERA"] ?? "") ?? 1.5
        for s in secciones where solo.isEmpty || solo.contains(s) {
            if sitio == "marbella" && ["auto", "docker"].contains(s) { continue }
            let app = XCUIApplication()
            app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": s]
            app.launchArguments = ["-sitio", sitio]
            app.launch()
            XCTAssertTrue(app.otherElements["hogar-listo"].waitForExistence(timeout: 20), "\(s): la app no conectó en 20 s")
            Thread.sleep(forTimeInterval: extra)
            foto("\(s)-0")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.80))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.25)))
            Thread.sleep(forTimeInterval: 1)
            foto("\(s)-1")
            app.terminate()
        }
    }

    func foto(_ n: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(sitio)-app-\(n).png"))
    }
}

final class SeccionesQA1: SeccionesBase {
    func testSecciones1() { recorrer(["inicio", "habitaciones", "luces", "clima", "energia", "homelab"]) }
}
final class SeccionesQA2: SeccionesBase {
    func testSecciones2() { recorrer(["seguridad", "camaras", "musica", "actividad", "movimiento", "baterias", "dispositivos"]) }
}
final class SeccionesQA3: SeccionesBase {
    func testSecciones3() { recorrer(["auto", "docker", "gestion-servidor", "gestion-integraciones", "gestion-automatizaciones", "gestion-familia"]) }
}
