import XCTest

/// QA de viajes (1.5.3): Auto → Edge / Q6 → «Consumo del viaje» → recorridos (km/L en el Edge, kWh/100 en el Q6).
final class ViajesQA: XCTestCase {
    private var app: XCUIApplication!
    private let dir = ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory()
    private var sitio: String { ProcessInfo.processInfo.environment["HOGAR_SITIO"] ?? "terralta" }

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": "auto"]
        app.launchArguments = ["-sitio", sitio]
        XCUIDevice.shared.appearance = .dark   // el dueño usa modo oscuro
    }

    private func foto(_ n: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(sitio)-viajes-\(n).png"))
    }

    private func abrirViajes(auto: String, ficha: String, unidad: String) {
        let sel = app.buttons[auto].firstMatch
        XCTAssertTrue(sel.waitForExistence(timeout: 30), "falta el selector \(auto)")
        sel.tap(); sleep(2)
        foto("\(auto)-0")
        let f = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", ficha)).firstMatch
        for _ in 0..<6 where !(f.exists && f.isHittable) { app.swipeUp() }
        XCTAssertTrue(f.waitForExistence(timeout: 10), "falta la ficha \(ficha) del \(auto)")
        f.tap()
        XCTAssertTrue(app.staticTexts["Últimos recorridos"].waitForExistence(timeout: 15), "\(auto): no abrió los recorridos")
        sleep(2); foto(auto)
        app.swipeUp(); sleep(2); foto("\(auto)-grafico")
        let listo = app.buttons["Listo"].firstMatch
        if listo.waitForExistence(timeout: 3) { listo.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(1)
    }

    func testViajesAmbosAutos() throws {
        try XCTSkipIf(sitio == "marbella", "los autos viven en Terralta")
        app.launch()
        sleep(6)
        abrirViajes(auto: "Edge", ficha: "Consumo del viaje", unidad: "km/L")
        abrirViajes(auto: "Q6", ficha: "Consumo del viaje", unidad: "kWh/100")
        // larga duración: el mismo gráfico, sin doble título
        let f = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Consumo histórico'")).firstMatch
        for _ in 0..<6 where !(f.exists && f.isHittable) { app.swipeUp() }
        XCTAssertTrue(f.waitForExistence(timeout: 10), "falta la ficha Consumo histórico")
        f.tap(); sleep(3); foto("Q6-largo")
    }
}
