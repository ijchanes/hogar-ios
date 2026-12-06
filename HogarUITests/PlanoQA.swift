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

    /// 1.49.2 (dueño: «5 de cada 10 veces dejo de poder arrastrar»): apretar 0,7 s ANTES de mover (el «mantener» de 0,4 s le
    /// ganaba al arrastre) y arrastrar dos veces seguidas. No guarda: cierra la app sin «Listo» (el plano en HA no cambia).
    func testUbicarArrastraConPausa() {
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_HOJA": "ronda", "HOGAR_DET": "plano:master:ubicar"]
        app.launchArguments = ["-sitio", "terralta"]
        app.launch()
        sleep(10)
        let v = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[cd] 'velador mama'")).firstMatch
        XCTAssertTrue(v.waitForExistence(timeout: 10), "no está Velador mamá")
        for (i, d) in [CGVector(dx: -1.5, dy: 2.5), CGVector(dx: 2.0, dy: -1.0)].enumerated() {
            let ini = v.frame
            v.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.7, thenDragTo: v.coordinate(withNormalizedOffset: d))
            sleep(1)
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("plano-pausa-\(i).png"))
            XCTAssertNotEqual(v.frame.midX, ini.midX, "arrastre \(i + 1) con pausa: no se movió")
        }
        app.terminate()
    }

    /// 1.49.3 (dueño: «la corredera de Living–Comedor no se puede editar en ninguna de las dos»): el lápiz aparece en las dos
    func testCorrederaEditable() {
        for pieza in ["living", "comedor"] {
            let env = ProcessInfo.processInfo.environment
            let app = XCUIApplication()
            app.launchEnvironment = ["HOGAR_LLAT": env["HOGAR_LLAT"] ?? "", "HOGAR_HOJA": "ronda", "HOGAR_DET": "plano:\(pieza):ubicar"]
            app.launchArguments = ["-sitio", "terralta"]
            app.launch()
            sleep(10)
            let lapiz = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Editar Corredera'")).firstMatch
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("corredera-\(pieza).png"))
            let hay = lapiz.waitForExistence(timeout: 8)
            XCTAssertTrue(hay, "\(pieza): sin lápiz en la corredera; botones: \(app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.hasPrefix("Editar") })")
            if !hay { app.terminate(); continue }
            lapiz.tap(); sleep(2)
            XCTAssertTrue(app.buttons["Guardar"].firstMatch.waitForExistence(timeout: 5), "\(pieza): no abrió el editor")
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("corredera-\(pieza)-editor.png"))
            app.terminate()
        }
    }
}
