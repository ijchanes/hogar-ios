import SwiftUI

/// Resumen de una pieza (2026-11-14, rediseño estilo Homey pedido por el dueño): tarjetas 2×N por categoría —Clima, Aire, Presencia,
/// Energía, Seguridad, Ruido— con su valor y un color que solo se enciende si algo pide atención. Cada tarjeta abre su apartado con
/// TODOS los sensores de esa categoría (gráfico de 24 h en las medidas, estado y desde cuándo en los binarios); Energía va a la dona
/// de consumo de la pieza. Los sensores ya no se repiten como fichas sueltas en la grilla. Modelo: `ha_piezas.resumen` (generador).
struct ResumenPieza: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let cfg: Nodo

    var body: some View {
        let cats = cfg.ns("cats")
        GrillaFichasLayout(espacio: FilaMedidas.espacio) {
            ForEach(NodoID.lista(cats)) { c in
                let r = ResumenPieza.evaluar(c.nodo, casa)
                Button { abrir(c.nodo) } label: {
                    // 1.0: la fila de toda la app; una medida va con la cifra arriba («22,9° · 47 % / Clima»), un estado con el
                    // nombre arriba («Presencia / Despejado»)
                    let dato = FichaNodo.esCifra(r.texto)
                    Tarjeta(padding: FilaMedidas.margenH, vertical: FilaMedidas.margenV) {
                        HStack(spacing: FilaMedidas.espacio) {
                            CirculoFila(icono: r.icono, color: r.color)
                            VStack(alignment: .leading, spacing: 1) {
                                if dato {
                                    Text(r.texto).font(.headline).monospacedDigit().foregroundStyle(r.destacar ? r.color : .primary)
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                    Text(c.nodo.s("t") ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                } else {
                                    Text(c.nodo.s("t") ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(r.texto).font(.caption).foregroundStyle(r.destacar ? r.color : .secondary)
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: FilaMedidas.contenido, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
            }
        }
        .task {   // DEBUG / simulador: HOGAR_RESUMEN=clima abre ese apartado
            if let k = ProcessInfo.processInfo.environment["HOGAR_RESUMEN"], !k.isEmpty,
               let c = cats.first(where: { $0.s("k") == k }) {
                try? await Task.sleep(for: .seconds(2)); abrir(c)
            }
        }
    }

    private func abrir(_ c: Nodo) {
        if let r = c.s("nav") { ejecutar(["nav": r], entidad: nil, casa: casa, nav: nav); return }
        let titulo = c.s("t") ?? "", items = c.ns("items")
        Presentador.hoja(casa) { SensoresHoja(titulo: titulo, items: items) }
    }

    // MARK: valores

    /// «AP Dormitorios (Antonia)» → «Antonia»; «AP Master (Ignacio, Francisca)» → «Ignacio y Francisca» (2026-11-14: el texto del
    /// AP cortaba el nombre de la persona, que es lo que importa); otra fuente («Baño», «Luces») queda igual, sin el «AP ».
    static func fuente(_ f: String) -> String {
        if let r = f.range(of: #"\(([^)]+)\)\s*$"#, options: .regularExpression) {
            let nombres = f[r].dropFirst().dropLast().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !nombres.isEmpty {
                return nombres.count == 1 ? nombres[0] : nombres.dropLast().joined(separator: ", ") + " y " + nombres.last!
            }
        }
        return f.replacingOccurrences(of: #"^AP\s+"#, with: "", options: .regularExpression)
    }

    /// «Baño · Ventana»: el prefijo de la pieza hija (`g`) + el nombre (que puede venir renombrado desde HA)
    static func nombre(_ it: Nodo) -> String {
        let n = it.s("n") ?? ""
        return it.s("g").map { "\($0) · \(n)" } ?? n
    }

    struct Resultado { let texto: String; let color: Color; let icono: String; let destacar: Bool }

    /// Valor de un ítem (`a` = atributo, p. ej. la temperatura del pronóstico en la terraza)
    static func valor(_ it: Nodo, _ casa: Casa) -> Double? {
        guard let e = casa.e(it.s("e")), e.disponible else { return nil }
        if let a = it.s("a") { return e.num(a) }
        return e.numero
    }

    /// «24,8°», «65 %», «616 ppm», «13 µg/m³», «71 dB»…
    static func texto(_ it: Nodo, _ casa: Casa) -> String {
        guard let v = valor(it, casa) else {
            if let e = casa.e(it.s("e")), it.s("e")?.hasPrefix("binary_sensor.") == true { return TileNodo.estado(e) ?? "–" }
            return "Sin señal"
        }
        let k = it.s("k") ?? ""
        switch k {
        case "temp": return Fmt.grados(v)
        case "hum": return "\(Fmt.num(v)) %"
        case "w": return Fmt.watts(v)
        case "uv": return Fmt.num(v, 1)
        case "viento": return "\(Fmt.num(v)) km/h"
        case "lluvia": return "\(Fmt.num(v, 1)) mm/h"
        default:
            let u = casa.e(it.s("e"))?.unidad ?? ""
            return "\(Fmt.num(v, abs(v) < 10 && v.rounded() != v ? 1 : 0)) \(u)".trimmingCharacters(in: .whitespaces)
        }
    }

    /// 0 bueno · 1 regular · 2 malo (CO₂ y PM según OMS, como los chips del web)
    static func nivelAire(_ it: Nodo, _ casa: Casa) -> Int? {
        guard let v = valor(it, casa) else { return nil }
        switch it.s("k") {
        case "co2": return v > 1500 ? 2 : v > 1000 ? 1 : 0
        case "pm25": return v > 35 ? 2 : v > 12 ? 1 : 0
        case "pm10": return v > 100 ? 2 : v > 45 ? 1 : 0
        default: return nil
        }
    }

    static func colorItem(_ k: String?) -> Color {
        switch k {
        case "temp": return .hogar("orange")
        case "hum": return .hogar("blue")
        case "co2", "aqi", "voc": return .hogar("green")
        case "pm25", "pm10": return .hogar("teal")
        case "lux": return .hogar("amber")
        case "ruido": return .hogar("purple")
        case "w": return .hogar("orange")
        default: return .hogar("blue")
        }
    }

    /// Ítem binario «activo»: ventana/puerta abierta (con el Ajax de respaldo si el Aqara no responde), alerta o diagnóstico encendido
    static func activo(_ it: Nodo, _ casa: Casa) -> Bool {
        let e = casa.e(it.s("e"))
        switch it.s("k") {
        case "ventana", "puerta":
            if e?.estado == "on" { return true }
            return e?.disponible != true && casa.e(it.s("r"))?.estado == "on"
        case "diag": return e?.estado == (it.s("on") ?? "on")
        default: return e?.estado == "on"
        }
    }

    static func evaluar(_ c: Nodo, _ casa: Casa) -> Resultado {
        let items = c.ns("items")
        let icono = c.s("i") ?? "mdi:information-outline"
        let primero = { (k: String) in items.first { $0.s("k") == k && valor($0, casa) != nil } }
        switch c.s("k") ?? "" {
        case "clima":
            var partes: [String] = []
            if let t = primero("temp") { partes.append(texto(t, casa)) }
            if let h = primero("hum") { partes.append(texto(h, casa)) }
            if partes.isEmpty, let x = items.first(where: { valor($0, casa) != nil }) { partes.append(texto(x, casa)) }
            return Resultado(texto: partes.isEmpty ? "Sin señal" : partes.joined(separator: " · "), color: .hogar("orange"),
                             icono: icono, destacar: false)
        case "aire":
            let peor = items.compactMap { nivelAire($0, casa) }.max()
            let base = primero("co2") ?? primero("pm25") ?? items.first { valor($0, casa) != nil }
            let palabra = peor.map { ["Bueno", "Regular", "Malo"][$0] }
            let t = [palabra, base.map { texto($0, casa) }].compactMap { $0 }.joined(separator: " · ")
            let color: Color = peor == 2 ? .hogar("red") : peor == 1 ? .hogar("amber") : .hogar("green")
            return Resultado(texto: t.isEmpty ? "Sin señal" : t, color: color, icono: icono, destacar: (peor ?? 0) > 0)
        case "presencia":
            if let on = items.first(where: { activo($0, casa) }) {
                let e = casa.e(on.s("e"))
                let donde = e?.texto("fuente").flatMap { $0.isEmpty ? nil : Self.fuente($0) } ?? on.s("g")
                return Resultado(texto: donde ?? "Detectado", color: .hogar("blue"),
                                 icono: "mdi:account-check-outline", destacar: true)
            }
            return Resultado(texto: "Despejado", color: .secondary,
                             icono: icono, destacar: false)
        case "energia":
            let w = items.first.flatMap { valor($0, casa) }
            let total = casa.e("sensor.hogar_casa_ahora")?.numero ?? 0
            var t = Fmt.watts(w)
            if let w, total > 0 { t += " · \(Int((w / total * 100).rounded())) %" }
            return Resultado(texto: t, color: (w ?? 0) > 100 ? .hogar("amber") : .secondary, icono: icono, destacar: false)
        case "seguridad":
            if let a = items.first(where: { $0.s("k") == "alerta" && activo($0, casa) }) {
                return Resultado(texto: "¡\(nombre(a))!", color: .hogar("red"), icono: "mdi:shield-alert", destacar: true)
            }
            if let d = items.first(where: { $0.s("k") == "diag" && activo($0, casa) }) {
                return Resultado(texto: nombre(d), color: .hogar("orange"), icono: "mdi:shield-alert-outline", destacar: true)
            }
            let abiertas = items.filter { ["ventana", "puerta"].contains($0.s("k") ?? "") && activo($0, casa) }
            if let x = abiertas.first {
                let t = abiertas.count > 1 ? "\(abiertas.count) abiertas" : (x.s("k") == "ventana" ? "Ventana abierta" : "Puerta abierta")
                return Resultado(texto: t, color: .hogar(x.s("k") == "ventana" ? "blue" : "orange"),
                                 icono: x.s("k") == "ventana" ? "mdi:window-open-variant" : "mdi:door-open", destacar: true)
            }
            return Resultado(texto: "Todo bien", color: .hogar("green"), icono: icono, destacar: false)
        case "ruido":
            let v = items.first.flatMap { valor($0, casa) }
            let color: Color = (v ?? 0) > 70 ? .hogar("red") : (v ?? 0) > 55 ? .hogar("amber") : .hogar("green")
            return Resultado(texto: v.map { "\(Fmt.num($0)) dB" } ?? "Sin señal", color: color, icono: icono, destacar: (v ?? 0) > 70)
        default:
            return Resultado(texto: items.first.map { texto($0, casa) } ?? "–", color: .secondary, icono: icono, destacar: false)
        }
    }
}

/// Apartado de una categoría del resumen: cada medida con su gráfico de 24 h; cada binario con su estado y desde cuándo.
/// Tocar cualquiera abre su detalle completo. Los diagnósticos (sabotaje, falla…) solo aparecen activos.
struct SensoresHoja: View {
    @Environment(Casa.self) private var casa
    let titulo: String
    let items: [Nodo]

    var body: some View {
        let visibles = items.filter { $0.s("k") != "diag" || ResumenPieza.activo($0, casa) }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(titulo).font(.title2.bold()).padding(.top, 20)
                ForEach(NodoID.lista(visibles)) { x in fila(x.nodo) }
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
        }
    }

    @ViewBuilder private func fila(_ it: Nodo) -> some View {
        let id = it.s("e") ?? ""
        let e = casa.e(id)
        let medida = it.s("a") == nil && e?.numero != nil && !id.hasPrefix("binary_sensor.")
        Button { Presentador.hoja(casa) { DetalleInteligente(entidad: id) } } label: {
            if medida {
                GraficoSensor(titulo: "\(ResumenPieza.nombre(it)) · \(ResumenPieza.texto(it, casa))", entidad: id, unidad: e?.unidad ?? "",
                              color: ResumenPieza.colorItem(it.s("k")), desdeCero: ["lux", "w", "pm25", "pm10", "lluvia"].contains(it.s("k") ?? ""))
            } else {
                let on = ResumenPieza.activo(it, casa)
                let alerta = ["alerta", "diag"].contains(it.s("k") ?? "") && on
                Tarjeta(padding: 12) {
                    HStack(spacing: 12) {
                        Icono(nombre: icono(it, on: on), tam: 22)
                            .foregroundStyle(alerta ? Color.hogar("red") : on ? Color.hogar("blue") : .secondary).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ResumenPieza.nombre(it)).font(.subheadline.weight(.semibold))
                            if let e, e.disponible, !id.hasPrefix("weather.") {
                                Text(Fmt.hace(e.desde).prefix(1).uppercased() + Fmt.hace(e.desde).dropFirst())
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(estado(it, on: on)).font(.subheadline.weight(.medium))
                            .foregroundStyle(alerta ? Color.hogar("red") : on ? Color.hogar("blue") : .secondary)
                    }
                }
            }
        }
        .buttonStyle(.tocable)
    }

    private func icono(_ it: Nodo, on: Bool) -> String {
        switch it.s("k") {
        case "ventana": return on ? "mdi:window-open-variant" : "mdi:window-closed-variant"
        case "puerta": return on ? "mdi:door-open" : "mdi:door-closed"
        default: return it.s("i") ?? "mdi:information-outline"
        }
    }

    private func estado(_ it: Nodo, on: Bool) -> String {
        guard let e = casa.e(it.s("e")) else { return "Sin datos" }
        switch it.s("k") {
        case "ventana", "puerta": return on ? "Abierta" : "Cerrada"
        case "alerta": return on ? "¡Alerta!" : "OK"
        case "diag": return "Activo"
        case "pres": return on ? "Detectado" : "Despejado"
        default:
            if it.s("a") != nil || e.numero != nil { return ResumenPieza.texto(it, casa) }
            return TileNodo.estado(e) ?? "–"
        }
    }
}
