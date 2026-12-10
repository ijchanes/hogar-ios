import XCTest

/// QA funcional de Docker (1.5.0): Homelab → Docker → un contenedor → logs → reiniciar, como lo haría el dueño.
/// Reinicia `iperf3_port_5202` (servidor de pruebas de red, sin usuarios). Token y sitio: TEST_RUNNER_HOGAR_LLAT / _SITIO.
final class DockerQA: XCTestCase {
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
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(sitio)-docker-\(n).png"))
    }

    func testGestionDocker() throws {
        try XCTSkipIf(sitio == "marbella", "Marbella no tiene Docker")
        app.launch()
        sleep(6)
        foto("0-homelab")
        // la ficha del Homelab que lleva a Docker (su texto empieza con «Docker»)
        // 1.65.0: en el Homelab integrado es la rama «Contenedores» del flujo
        let rama = app.buttons["homelab-rama-Contenedores"].firstMatch
        let ficha = rama.waitForExistence(timeout: 4) ? rama
            : app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] 'Contenedores'")).firstMatch
        for _ in 0..<10 where !(ficha.exists && ficha.isHittable) { app.swipeUp(); sleep(1) }
        foto("0b-ficha")
        XCTAssertTrue(ficha.waitForExistence(timeout: 10), "no está la ficha Docker en Homelab")
        ficha.tap()
        XCTAssertTrue(app.navigationBars["Docker"].waitForExistence(timeout: 15), "la ficha Docker no abrió la gestión nativa")
        sleep(3); foto("1-lista")

        // filtro «Actualizar»
        let seg = app.segmentedControls.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Actualizar'")).firstMatch
        if seg.waitForExistence(timeout: 5) { seg.tap(); sleep(1); foto("2-filtro-actualizar") }
        app.segmentedControls.buttons["Todos"].firstMatch.tap()

        // un contenedor: la hoja con datos, logs y acciones
        let fila = app.buttons["docker-iperf3_port_5202"].firstMatch
        // que quede sobre el menú inferior (isHittable no ve que el menú la tapa)
        for _ in 0..<12 where !(fila.exists && fila.isHittable && fila.frame.maxY < app.frame.height * 0.7) { app.swipeUp(); usleep(400_000) }
        XCTAssertTrue(fila.waitForExistence(timeout: 10), "no está la fila de iperf3_port_5202")
        fila.tap()
        XCTAssertTrue(app.navigationBars["iperf3_port_5202"].waitForExistence(timeout: 10), "la fila no abrió la hoja del contenedor")
        sleep(1); foto("3-hoja")

        let logs = app.buttons["docker-logs"].firstMatch
        XCTAssertTrue(logs.waitForExistence(timeout: 5), "falta el botón de logs (¿usuario no administrador?)")
        logs.tap()
        let lineas = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' líneas'")).firstMatch
        XCTAssertTrue(lineas.waitForExistence(timeout: 30), "los logs no llegaron")
        app.swipeUp(); sleep(1); foto("4-logs")

        let reiniciar = app.buttons["docker-accion-restart"].firstMatch
        for _ in 0..<3 where !reiniciar.isHittable { app.swipeDown() }
        XCTAssertTrue(reiniciar.waitForExistence(timeout: 5), "falta Reiniciar")
        reiniciar.tap()
        // el botón del diálogo, no el de la hoja (los dos dicen «Reiniciar»)
        let confirmar = app.buttons.matching(NSPredicate(format: "label == 'Reiniciar' AND identifier != 'docker-accion-restart'")).firstMatch
        XCTAssertTrue(confirmar.waitForExistence(timeout: 5), "no pidió confirmación")
        confirmar.tap()
        XCTAssertTrue(app.staticTexts["Reiniciado"].waitForExistence(timeout: 60), "el reinicio no confirmó")
        sleep(1); foto("5-reiniciado")
        app.buttons["Listo"].firstMatch.tap()

        // al final de la lista: los gráficos web siguen a un toque
        let graficos = app.buttons["Gráficos de CPU y RAM"].firstMatch
        for _ in 0..<12 where !graficos.isHittable { app.swipeUp() }
        if graficos.waitForExistence(timeout: 5) {
            graficos.tap(); sleep(4); foto("6-graficos")
        }
    }
}
