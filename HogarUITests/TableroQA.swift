import XCTest

/// QA del editor de tableros (1.56.0, edición sobre el dibujo): mantener y mover un módulo, y arrastrar un equipo a otro automático.
/// No guarda (no escribe en HA). El dueño: «al dejar presionado se cae la app» (1.55.2).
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

    func testArrastrar() throws {
        app.launch()
        XCTAssertTrue(app.navigationBars["Editando"].waitForExistence(timeout: 40), "no entró en edición")
        sleep(2); foto("0-edicion")
        // 1) el automático 15 sobre el 17 (queda antes del 17)
        let m15 = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Emergencia'")).firstMatch
        let m17 = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Horno'")).firstMatch
        XCTAssertTrue(m15.waitForExistence(timeout: 5)); XCTAssertTrue(m17.exists)
        m15.press(forDuration: 0.8, thenDragTo: m17)
        sleep(2); foto("1-modulo-movido")
        XCTAssertEqual(app.state, .runningForeground, "se cayó al mover un módulo")
        // 2) elegir el automático 1 (fila 1, a la vista) y arrastrar una de sus luces al 2
        let m1 = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Alumbrado living'")).firstMatch
        let m2 = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Alumbrado dormitorio ·'")).firstMatch
        XCTAssertTrue(m1.waitForExistence(timeout: 5)); m1.tap(); sleep(1); foto("2-elegido")
        let luz = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Luces · Living'")).firstMatch
        if luz.waitForExistence(timeout: 5), m2.exists {
            luz.press(forDuration: 0.8, thenDragTo: m2)
            sleep(2); foto("3-equipo-movido")
            m2.tap(); sleep(1); foto("4-destino")
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Luces · Living'")).firstMatch.exists,
                          "la luz no quedó en el automático 2")
        }
        XCTAssertEqual(app.state, .runningForeground, "se cayó al arrastrar un equipo")
        XCTAssertTrue(app.buttons["Guardar"].isEnabled, "no quedó nada por guardar tras arrastrar")
    }
}
