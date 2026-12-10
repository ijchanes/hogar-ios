import XCTest

/// QA funcional del Homelab integrado (1.65.0): entra a la pestaña como una persona, revisa que estén las seis secciones y
/// toca cada rama del flujo (HA, Contenedores, Discos): cada una debe abrir su detalle y volver. Capturas en HOGAR_QA_DIR.
final class HomelabQA: XCTestCase {
    private var app: XCUIApplication!
    private let dir = ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory()
    private var sitio: String { ProcessInfo.processInfo.environment["HOGAR_SITIO"] ?? "terralta" }

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "homelab"]
        app.launchArguments = ["-sitio", sitio]
    }

    private func foto(_ n: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(sitio)-homelab-\(n).png"))
    }

    private func texto(_ t: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", t)).firstMatch
    }

    func testHomelabIntegrado() throws {
        try XCTSkipIf(sitio == "marbella", "el Homelab integrado es de Terralta")
        app.launch()
        sleep(8)
        foto("0-arriba")
        XCTAssertTrue(texto("Flujo").waitForExistence(timeout: 10), "falta la sección Flujo")
        for (k, rama) in ["Home Assistant", "Contenedores", "Discos"].enumerated() {
            let b = app.buttons["homelab-rama-\(rama)"].firstMatch
            for _ in 0..<4 where !(b.exists && b.isHittable) { app.swipeUp(); sleep(1) }
            XCTAssertTrue(b.waitForExistence(timeout: 8), "falta la rama \(rama)")
            b.tap()
            sleep(3)
            foto("\(k + 1)-\(rama)")
            let atras = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(atras.waitForExistence(timeout: 10), "la rama \(rama) no abrió su detalle")
            atras.tap()
            sleep(2)
        }
        for s in ["Pulso del ORICO", "Almacenamiento", "Ruta del respaldo", "Esta noche", "Marbella"] {
            let e = texto(s)
            for _ in 0..<8 where !(e.exists && e.isHittable) { app.swipeUp(); usleep(500_000) }
            XCTAssertTrue(e.exists, "falta la sección \(s)")
        }
        foto("9-abajo")
    }
}
