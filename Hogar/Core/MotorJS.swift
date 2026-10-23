import Foundation
import JavaScriptCore

/// Ejecuta los fragmentos JS de las tarjetas hogar-fichas del web (campos `js`, `lib`, `total.js`) con un `hass`
/// equivalente al del navegador: `hass.states[id]` (estados en vivo de la app) y `hass.callWS(msg)` (WebSocket de HA,
/// devuelve una Promise). Incluye moment.js, que usan las funciones de energía. Así la app calcula exactamente lo mismo
/// que el Hogar web sin reescribir esa lógica en Swift.
@MainActor
final class MotorJS {
    private let ctx: JSContext
    private weak var casa: Casa?
    private var libs: [String: String] = [:]

    init(casa: Casa) {
        self.casa = casa
        ctx = JSContext()!
        ctx.exceptionHandler = { _, e in
            #if DEBUG
            depurar("JS:", e?.toString() ?? "?")
            #endif
        }
        if let url = Bundle.main.url(forResource: "moment.min", withExtension: "js"),
           let src = try? String(contentsOf: url, encoding: .utf8) {
            ctx.evaluateScript(src)
        }
        // estado de una entidad como objeto JS {entity_id, state, attributes, last_changed}
        let estado: @convention(block) (String) -> Any = { [weak self] id in
            MainActor.assumeIsolated {
                guard let e = self?.casa?.e(id) else { return NSNull() }
                let iso = ISO8601DateFormatter().string(from: e.cambio)
                return ["entity_id": id, "state": e.estado, "attributes": e.attrs, "last_changed": iso, "last_updated": iso]
            }
        }
        let ws: @convention(block) (JSValue) -> JSValue = { [weak self] msg in
            let ctx = JSContext.current()!
            return JSValue(newPromiseIn: ctx) { resolver, rejecter in
                let m = msg.toDictionary() as? [String: Any] ?? [:]
                Task { @MainActor in
                    do {
                        let r = try await self?.casa?.comando(m)
                        resolver?.call(withArguments: [r ?? NSNull()])
                    } catch {
                        rejecter?.call(withArguments: [error.localizedDescription])
                    }
                }
            }
        }
        ctx.setObject(estado, forKeyedSubscript: "__estado" as NSString)
        ctx.setObject(ws, forKeyedSubscript: "__ws" as NSString)
        ctx.evaluateScript("""
        var hass = {
          states: new Proxy({}, { get: function (_, id) { var e = __estado(String(id)); return e === null ? undefined : e; } }),
          callWS: function (m) { return __ws(m); },
          language: 'es', locale: { language: 'es' }
        };
        var window = this; var console = { log: function () {}, warn: function () {}, error: function () {} };
        """)
    }

    func cargarLibs(_ l: [String: String]) { libs = l }

    /// "@lib:N" → texto JS publicado una sola vez en vistas.json
    func resolver(_ s: String?) -> String? {
        guard let s else { return nil }
        if s.hasPrefix("@lib:") { return libs[String(s.dropFirst(5))] }
        return s
    }

    /// Evalúa `lib + js` como función async. Resultado: número, o la serie [[t, v], …] que devuelven las de energía.
    func evaluar(lib: String?, js: String?) async -> Any? {
        guard let cuerpo = resolver(js) else { return nil }
        let fuente = "(async function () {\n\(resolver(lib) ?? "")\n\(cuerpo)\n})()"
        guard let promesa = ctx.evaluateScript(fuente), !promesa.isUndefined else {
            #if DEBUG
            depurar("JS sin promesa:", cuerpo.prefix(80))
            #endif
            return nil
        }
        #if DEBUG
        depurar("JS promesa:", promesa.toString() ?? "?", "·", cuerpo.prefix(60))
        #endif
        return await withCheckedContinuation { (k: CheckedContinuation<Any?, Never>) in
            var listo = false
            let ok: @convention(block) (JSValue) -> Void = { v in
                guard !listo else { return }
                listo = true
                #if DEBUG
                depurar("JS ok:", v.toString() ?? "?")
                #endif
                k.resume(returning: v.toObject())
            }
            let mal: @convention(block) (JSValue) -> Void = { e in
                #if DEBUG
                depurar("JS error:", e.toString() ?? "?")
                #endif
                guard !listo else { return }
                listo = true
                k.resume(returning: nil)
            }
            promesa.invokeMethod("then", withArguments: [JSValue(object: ok, in: ctx)!, JSValue(object: mal, in: ctx)!])
        }
    }

    /// Último valor numérico de un resultado (número o serie [[t, v]]).
    nonisolated static func numero(_ r: Any?) -> Double? {
        if let d = r as? Double { return d.isFinite ? d : nil }
        if let n = r as? NSNumber { return n.doubleValue.isFinite ? n.doubleValue : nil }
        if let a = r as? [Any], let u = a.last {
            if let par = u as? [Any], par.count > 1 { return numero(par[1]) }
            return numero(u)
        }
        return nil
    }

    /// Serie [[t(ms), v]] → puntos.
    nonisolated static func serie(_ r: Any?) -> [Casa.Punto] {
        guard let a = r as? [Any] else { return [] }
        return a.compactMap { x in
            guard let p = x as? [Any], p.count > 1, let t = numero(p[0]), let v = numero(p[1]) else { return nil }
            return Casa.Punto(t: Date(timeIntervalSince1970: t / 1000), v: v)
        }
    }
}

func depurar(_ xs: Any...) {
    #if DEBUG
    FileHandle.standardError.write(Data((xs.map { "\($0)" }.joined(separator: " ") + "\n").utf8))
    #endif
}
