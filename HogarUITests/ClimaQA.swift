import XCTest

/// QA funcional de Clima (1.4.1): lo que el dueño hace con el dedo. Token y sitio llegan por TEST_RUNNER_HOGAR_LLAT / _SITIO.
final class ClimaQA: XCTestCase {
    private var app: XCUIApplication!
    private let dir = ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory()
    private var sitio: String { ProcessInfo.processInfo.environment["HOGAR_SITIO"] ?? "terralta" }

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "clima"]
        app.launchArguments = ["-sitio", sitio]
    }

    private func foto(_ n: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(sitio)-\(n).png"))
    }

    private func pestana(_ t: String) {
        let b = app.buttons[t].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 30), "falta la pestaña \(t)")
        b.tap()
    }

    private func cerrar() {
        let l = app.buttons["Listo"].firstMatch
        if l.waitForExistence(timeout: 5) { l.tap() }
        sleep(1)
    }

    /// Clima › Equipos: tocar el NOMBRE de la tarjeta (no el ícono) abre el panel
    func testEquiposTocarTarjeta() {
        app.launch()
        pestana("Equipos")
        sleep(3)
        foto("1-equipos")
        let termo = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Calefacción · ' AND NOT (label CONTAINS 'casa')")).firstMatch
        XCTAssertTrue(termo.waitForExistence(timeout: 15), "no hay termostatos en Equipos")
        termo.tap()
        XCTAssertTrue(app.navigationBars["Calefacción"].waitForExistence(timeout: 10), "tocar el termostato no abrió el panel")
        sleep(4); foto("2-panel-calefaccion")
        // ficha → detalle por hora/día/mes/año
        let ciclos = app.staticTexts["Ciclos"].firstMatch
        if ciclos.waitForExistence(timeout: 10) {
            ciclos.tap()
            XCTAssertTrue(app.navigationBars["Ciclos"].waitForExistence(timeout: 10), "la ficha Ciclos no abrió su detalle")
            sleep(3); foto("3-ficha-ciclos"); cerrar()
        }
        cerrar()
        if sitio == "marbella" {
            // filas de «Caldera en reposo/quemando» (gas por pieza): abren el panel de esa pieza
            let fila = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Antonia'")).firstMatch
            XCTAssertTrue(fila.waitForExistence(timeout: 10), "no está la fila Antonia del gas")
            fila.tap()
            XCTAssertTrue(app.navigationBars["Calefacción"].waitForExistence(timeout: 10), "la fila de gas no abrió el panel")
            sleep(3); foto("4-fila-gas"); cerrar()
        }
        if sitio == "terralta" {
            app.swipeDown(); app.swipeDown(); sleep(1)
            // la tarjeta del A/C (su línea «Ahora …»), no el título de la sección
            let ac = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Ahora'")).firstMatch
            XCTAssertTrue(ac.waitForExistence(timeout: 10), "no hay A/C en Equipos")
            ac.tap()
            let abierto = app.navigationBars["A/C Living"].waitForExistence(timeout: 10) || app.navigationBars["A/C Master"].exists
            XCTAssertTrue(abierto, "tocar el A/C no abrió el panel")
            sleep(4); foto("4-panel-ac"); cerrar()
        }
    }

    /// Clima › Detalle: el selector muestra cada equipo y su panel; Smart/Manual en los dos A/C
    func testPestanaDetalle() {
        app.launch()
        pestana("Detalle")
        sleep(4); foto("5-detalle")
        let nombres = sitio == "terralta" ? ["A/C Living", "A/C Master", "Calefacción"] : ["Deshumidificador", "Calefacción"]
        for (i, n) in nombres.enumerated() {
            let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", n)).firstMatch
            XCTAssertTrue(chip.waitForExistence(timeout: 10), "falta el equipo \(n)")
            chip.tap(); sleep(4)
            if n.hasPrefix("A/C") {
                XCTAssertTrue(app.buttons["Smart"].exists && app.buttons["Manual"].exists, "\(n) sin Smart/Manual")
            }
            foto("6-detalle-\(i)")
            app.swipeUp(); sleep(2); foto("6-detalle-\(i)-b")
            app.swipeUp(); sleep(2); foto("6-detalle-\(i)-c")
            app.swipeDown(); app.swipeDown(); sleep(1)
        }
    }
}
