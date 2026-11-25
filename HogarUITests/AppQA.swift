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

    /// Energía por pestaña (Depto, Consumos, Total, Wallbox, Infra): arriba y dos pantallas más abajo
    func testEnergiaPestanas() {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "energia"]
        app.launchArguments = ["-sitio", sitio]
        app.launch()
        sleep(8)
        for p in ["Depto", "Consumos", "Total", "Wallbox"] {
            let b = app.buttons[p].firstMatch
            guard b.waitForExistence(timeout: 10) else { continue }
            b.tap(); sleep(6)
            foto("energia-\(p)-0")
            for i in 1...2 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.85))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.2)))
                sleep(3); foto("energia-\(p)-\(i)")
            }
            for _ in 0..<4 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.25))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.9)))
            }
            sleep(1)
        }
    }

    /// 1.9.1: el final de Consumos (Cuentas del ciclo, antes en el Depto)
    func testConsumosFinal() {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "energia"]
        app.launchArguments = ["-sitio", sitio]
        app.launch()
        sleep(8)
        let b = app.buttons["Consumos"].firstMatch
        guard b.waitForExistence(timeout: 10) else { return }
        b.tap(); sleep(8)
        for _ in 0..<8 { app.swipeUp(velocity: .fast) }
        sleep(3); foto("consumos-final-0")
        app.swipeDown(); sleep(2); foto("consumos-final-1")
    }

    /// 1.8.0: cada pestaña de Energía en Día · Mes · Año (arriba y una pantalla más abajo)
    func testEnergiaLapsos() {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "energia"]
        app.launchArguments = ["-sitio", sitio]
        app.launch()
        sleep(20)   // la carga larga (días del año pasado)
        for p in (env["HOGAR_PESTANAS"] ?? "Depto,Consumos,Total,Wallbox,Infra").split(separator: ",").map(String.init) {
            let b = app.buttons[p].firstMatch
            guard b.waitForExistence(timeout: 10) else { continue }
            b.tap(); sleep(3)
            for l in ["Día", "Mes", "Año"] {
                let lb = app.buttons[l].firstMatch
                guard lb.waitForExistence(timeout: 5) else { continue }
                lb.tap(); sleep(4)
                foto("lapso-\(p)-\(l)-0")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.85))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.25)))
                sleep(2); foto("lapso-\(p)-\(l)-1")
                for _ in 0..<3 {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.25))
                        .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.9)))
                }
                sleep(1)
            }
        }
    }

    /// 1.9.0: Energía → Depto → «Sin medir» → qué hay adentro (cinco pantallas hacia abajo)
    func testSinMedir() {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "energia"]
        app.launchArguments = ["-sitio", sitio]
        app.launch()
        sleep(12)
        if app.buttons["Depto"].firstMatch.waitForExistence(timeout: 10) { app.buttons["Depto"].firstMatch.tap(); sleep(3) }
        let fila = app.staticTexts["Sin medir"].firstMatch
        for _ in 0..<8 where !(fila.exists && fila.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.4)))
            sleep(1)
        }
        guard fila.exists else { foto("sinmedir-no"); return }
        fila.tap(); sleep(4)
        for i in 0..<6 {
            foto("sinmedir-\(i)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            sleep(2)
        }
    }
}
