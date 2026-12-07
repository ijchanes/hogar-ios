import XCTest

/// QA del editor de tableros (1.55.3): abrir el editor y mantener apretada una fila (el dueño: «al dejar presionado se cae la app»).
final class TableroQA: XCTestCase {
    private var app: XCUIApplication!
    private let dir = ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory()

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "energia", "HOGAR_DET": "tablero-editar"]
        app.launchArguments = ["-sitio", "terralta"]
    }

    private func foto(_ n: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("tablero-\(n).png"))
    }

    func testMantenerFila() throws {
        app.launch()
        XCTAssertTrue(app.navigationBars["Editar tableros"].waitForExistence(timeout: 30), "no abrió el editor")
        sleep(2); foto("0-editor")
        let fila = app.staticTexts["General B42"].firstMatch
        XCTAssertTrue(fila.waitForExistence(timeout: 5))
        fila.press(forDuration: 1.5)
        sleep(2); foto("1-mantener")
        XCTAssertEqual(app.state, .runningForeground, "la app se cayó al mantener apretado")
        // arrastrar una fila sobre otra
        let a = app.staticTexts["Piloto"].firstMatch, b = app.staticTexts["General B42"].firstMatch
        if a.exists && b.exists { a.press(forDuration: 1.0, thenDragTo: b); sleep(2); foto("2-arrastre") }
        XCTAssertEqual(app.state, .runningForeground, "la app se cayó al arrastrar")
    }
}
