import XCTest

/// QA de la sección Auto (1.6.0): la pantalla completa de cada auto, de arriba abajo, en modo oscuro (como la usa el dueño).
final class AutoQA: XCTestCase {
    private var app: XCUIApplication!
    private let dir = ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory()
    private var sitio: String { ProcessInfo.processInfo.environment["HOGAR_SITIO"] ?? "terralta" }

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "auto"]
        app.launchArguments = ["-sitio", sitio]
        XCUIDevice.shared.appearance = .dark
    }

    private func foto(_ n: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(sitio)-auto-\(n).png"))
    }

    private func recorrer(_ auto: String) {
        let sel = app.buttons[auto].firstMatch
        XCTAssertTrue(sel.waitForExistence(timeout: 30), "falta el selector \(auto)")
        sel.tap(); sleep(3)
        for i in 0..<7 {
            foto("\(auto)-\(i)")
            // por el margen izquierdo (fuera del mapa, que se queda con el gesto)
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.80))
            a.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.30)))
            sleep(1)
        }
        for _ in 0..<8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.25))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.9)))
        }
        sleep(1)
    }

    func testAutoCompleto() throws {
        try XCTSkipIf(sitio == "marbella", "los autos viven en Terralta")
        app.launch()
        sleep(6)
        recorrer("Q6")
        recorrer("Edge")
    }
}
