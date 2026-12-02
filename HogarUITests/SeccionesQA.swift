import XCTest

/// Todas las secciones (antes AppQA.testTodasLasSecciones, 352 s en serie). 2026-12-02 («los QA se demoran mucho, optimízalo»):
/// repartida en tres clases para que `xcodebuild -parallel-testing-enabled` las corra en simuladores distintos a la vez, y cada
/// pantalla espera la marca `hogar-listo` de la app (conectada y con manifiesto) + 1,5 s de dibujo, no 7 s fijos.
class SeccionesBase: XCTestCase {
    var dir: String { ProcessInfo.processInfo.environment["HOGAR_QA_DIR"] ?? NSTemporaryDirectory() }
    var sitio: String { ProcessInfo.processInfo.environment["HOGAR_SITIO"] ?? "terralta" }

    /// cada pantalla: «tab» o «tab+CLAVE=valor+…» (variables HOGAR_* extra, p. ej. «energia+DET=energia:respaldo»)
    func recorrer(_ secciones: [String], sitio st: String? = nil, llat: String? = nil) {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
        let env = ProcessInfo.processInfo.environment
        let sitio = st ?? self.sitio
        let solo = (env["HOGAR_SECCIONES"] ?? "").split(separator: ",").map(String.init)
        let extra = Double(env["HOGAR_ESPERA"] ?? "") ?? 1.5
        for token in secciones where solo.isEmpty || solo.contains(token) {
            let partes = token.split(separator: "+").map(String.init)
            let s = partes[0]
            if sitio == "marbella" && ["auto", "docker"].contains(s) && partes.count == 1 { continue }
            let app = XCUIApplication()
            var le = ["HOGAR_LLAT": llat ?? env["HOGAR_LLAT"] ?? "", "HOGAR_TAB": s]
            for kv in partes.dropFirst() { let x = kv.split(separator: "=", maxSplits: 1); if x.count == 2 { le["HOGAR_\(x[0])"] = String(x[1]) } }
            app.launchEnvironment = le
            app.launchArguments = ["-sitio", sitio]
            app.launch()
            XCTAssertTrue(app.otherElements["hogar-listo"].waitForExistence(timeout: 20), "\(sitio) \(token): la app no conectó en 20 s")
            Thread.sleep(forTimeInterval: extra)
            let n = token.replacingOccurrences(of: "+", with: "_").replacingOccurrences(of: "=", with: "-").replacingOccurrences(of: ":", with: "-")
            foto("\(n)-0", sitio)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.80))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.25)))
            Thread.sleep(forTimeInterval: 1)
            foto("\(n)-1", sitio)
            app.terminate()
        }
    }

    func foto(_ n: String, _ st: String? = nil) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(st ?? sitio)-app-\(n).png"))
    }
}

final class SeccionesQA1: SeccionesBase {
    func testSecciones1() { recorrer(["inicio", "habitaciones", "luces", "clima", "energia", "homelab"]) }
}
final class SeccionesQA2: SeccionesBase {
    func testSecciones2() { recorrer(["seguridad", "camaras", "musica", "actividad", "movimiento", "baterias", "dispositivos"]) }
}
final class SeccionesQA3: SeccionesBase {
    func testSecciones3() { recorrer(["auto", "docker", "gestion-servidor", "gestion-integraciones", "gestion-automatizaciones", "gestion-familia"]) }
}

/// QA rápido (2026-12-02, pedido del dueño: «este tipo de cambios debiera tardar un par de minutos»): solo las pantallas que tocó
/// el cambio (HOGAR_RAPIDO, lo arma `mac.sh` desde el diff) en los dos sitios, en un solo simulador. El completo queda para
/// versiones grandes (`mac.sh publicar completo`).
final class RapidoQA: SeccionesBase {
    func testRapido() {
        let env = ProcessInfo.processInfo.environment
        let pantallas = (env["HOGAR_RAPIDO"] ?? "inicio").split(separator: ",").map(String.init)
        recorrer(pantallas, sitio: "terralta", llat: env["HOGAR_LLAT"])
        if let m = env["HOGAR_LLAT_MARBELLA"], !m.isEmpty { recorrer(pantallas, sitio: "marbella", llat: m) }
    }
}
