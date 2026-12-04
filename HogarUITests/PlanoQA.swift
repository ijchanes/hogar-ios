import XCTest

/// 1.30.0: Ubicar en el plano: abre el Master en modo Ubicar, arrastra «Velador mamá» y guarda (Listo).
/// El LXC verifica después en HA (`frontend/system_data` «hogar_plano») y restablece.
final class PlanoQA: XCTestCase {
    private let dir = ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory()

    func testUbicarArrastra() {
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_HOJA": "ronda", "HOGAR_DET": "plano:master:ubicar"]
        app.launchArguments = ["-sitio", "terralta"]
        app.launch()
        sleep(10)
        let v = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Velador mamá, inactivo' OR label == 'Velador mamá, activo'")).firstMatch
        XCTAssertTrue(v.waitForExistence(timeout: 10), "no está Velador mamá")
        let ini = v.frame
        v.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: v.coordinate(withNormalizedOffset: CGVector(dx: -1.5, dy: 2.5)))
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("plano-ubicar.png"))
        XCTAssertNotEqual(v.frame.midX, ini.midX, "no se movió")
        app.buttons["Listo"].firstMatch.tap()
        sleep(3)
        XCTAssertTrue(app.buttons["Ubicar"].firstMatch.waitForExistence(timeout: 5), "no guardó (sigue en modo Ubicar)")
    }
}
