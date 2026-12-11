import SwiftUI

// Cambios del A/C (2026-11-27, app 1.17.0, pedido del dueño: «una vista de los cambios de modo / setpoint / y otros para ver
// cómo se comporta el programa»; cada orden al equipo suena con un pitido). Los cambios salen del historial del climate
// (30 días); el origen (programa con el nombre de la automatización, a mano, el propio equipo) de la bitácora de HA
// `sensor.clima_ac_bitacora` (hogar_paquete.clima_bitacora), que existe desde el 27-nov: lo anterior queda «—».
// Se dibujan en «¿Cumple?» (setpoint del equipo + marcas) y en la tarjeta «Cambios».

struct CambioAC: Identifiable {
    let id = UUID()
    let t: Date
    let campo: String      // estado | sp | fan | preset
    let de, a: String
    var origen: String?    // programa | mano | equipo
    var quien: String?
    var pieza: Double?

    var texto: String {
        switch campo {
        case "estado": return CambioAC.modo(a)
        case "sp": return "\(Fmt.grados(Double(de))) → \(Fmt.grados(Double(a)))"
        case "fan": return "Ventilador \(CambioAC.vent(a))"
        default: return a == "wind_free" ? "Wind free" : de == "wind_free" ? "Sin wind free" : "Preset \(a)"
        }
    }
    var icono: String {
        switch campo { case "estado": "power"; case "sp": "thermometer.medium"; case "fan": "fan"; default: "wind" }
    }
    var color: Color { CambioAC.color(origen) }

    static func color(_ o: String?) -> Color {
        switch o { case "programa": Climatizacion.frio; case "mano": .orange; case "equipo": .gray; default: .secondary }
    }
    static func modo(_ s: String) -> String {
        ["cool": "Frío", "heat": "Calor", "off": "Apagado", "fan_only": "Ventilador", "dry": "Secar", "auto": "Auto",
         "heat_cool": "Auto"][s] ?? s
    }
    static func vent(_ s: String) -> String {
        ["low": "bajo", "medium": "medio", "high": "alto", "turbo": "turbo", "auto": "auto"][s] ?? s
    }

    /// Cambios entre filas consecutivas del historial; los pasos por unavailable (recargas de SmartThings) no cuentan.
    static func desde(_ filas: [Casa.FilaClima]) -> [CambioAC] {
        var out: [CambioAC] = [], prev: Casa.FilaClima?
        for f in filas where !["unavailable", "unknown"].contains(f.estado) {
            if let p = prev {
                if p.estado != f.estado { out.append(.init(t: f.t, campo: "estado", de: p.estado, a: f.estado)) }
                if let a = f.sp, a != p.sp { out.append(.init(t: f.t, campo: "sp", de: p.sp.map { "\($0)" } ?? "", a: "\(a)")) }
                if let a = f.fan, a != p.fan { out.append(.init(t: f.t, campo: "fan", de: p.fan ?? "", a: a)) }
                if let a = f.preset, a != p.preset { out.append(.init(t: f.t, campo: "preset", de: p.preset ?? "", a: a)) }
            }
            prev = f
        }
        return out
    }

    /// Suma el origen de la bitácora de HA (mismo equipo y campo, ± 10 s).
    static func conOrigen(_ cs: [CambioAC], eventos: [[String: Any]], clave: String) -> [CambioAC] {
        let ev = eventos.filter { ($0["e"] as? String) == clave }
        return cs.map { c in
            var c = c
            if let x = ev.first(where: { ($0["c"] as? String) == c.campo
                && abs((($0["t"] as? NSNumber)?.doubleValue ?? 0) - c.t.timeIntervalSince1970) <= 10 }) {
                c.origen = x["o"] as? String; c.quien = x["n"] as? String; c.pieza = (x["p"] as? NSNumber)?.doubleValue
            }
            return c
        }
    }
}

extension Casa {
    struct FilaClima { let t: Date; let estado: String; let sp: Double?; let fan, preset: String? }

    /// Estado, setpoint, ventilador y preset de un climate en el tiempo (historial del recorder).
    func historialClima(_ id: String, horas: Double) async -> [FilaClima] {
        let f = ISO8601DateFormatter()
        // 2026-12-11 (LocalThings): el wind free es su propio switch (`switch.<climate>_wind_free`), no un preset del climate
        let wf = id.replacingOccurrences(of: "climate.", with: "switch.") + "_wind_free"
        let r = try? await comando(["type": "history/history_during_period", "entity_ids": [id, wf], "minimal_response": false,
                                    "no_attributes": false, "significant_changes_only": false,
                                    "start_time": f.string(from: Date().addingTimeInterval(-horas * 3600))])
        let t = { (x: [String: Any]) in Date(timeIntervalSince1970: (x["lu"] as? Double) ?? (x["lc"] as? Double) ?? 0) }
        let filas = ((r as? [String: Any])?[id] as? [[String: Any]]) ?? []
        let base = filas.map { x in
            let a = x["a"] as? [String: Any] ?? [:]
            return FilaClima(t: t(x), estado: x["s"] as? String ?? "", sp: a["temperature"].flatMap { Double("\($0)") },
                             fan: a["fan_mode"] as? String, preset: a["preset_mode"] as? String)
        }
        let sw = (((r as? [String: Any])?[wf] as? [[String: Any]]) ?? [])
            .compactMap { x -> (Date, String)? in
                guard let s = x["s"] as? String, ["on", "off"].contains(s) else { return nil }
                return (t(x), s == "on" ? "wind_free" : "none")
            }
        guard !sw.isEmpty else { return base }
        // línea de tiempo única: cada fila del climate toma el último estado del switch y cada cambio del switch es una fila
        var out: [FilaClima] = [], i = 0, j = 0
        var ult: FilaClima? = nil, pre: String? = nil
        while i < base.count || j < sw.count {
            if j >= sw.count || (i < base.count && base[i].t <= sw[j].0) {
                let b = base[i]; i += 1
                let x = FilaClima(t: b.t, estado: b.estado, sp: b.sp, fan: b.fan, preset: pre ?? b.preset)
                out.append(x); ult = x
            } else {
                let (ts, p) = sw[j]; j += 1; pre = p
                if let u = ult { let x = FilaClima(t: ts, estado: u.estado, sp: u.sp, fan: u.fan, preset: p); out.append(x); ult = x }
            }
        }
        return out
    }
}

/// Tarjeta «Cambios»: conteo (en la ventana, de noche) y la lista, del más nuevo al más viejo.
struct CambiosAC: View {
    let cambios: [CambioAC]
    let dias: Int
    @State private var todo = false
    static let hora: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "HH:mm"; return f }()
    static let diaHora: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "EEE HH:mm"; return f }()

    var body: some View {
        let orden = Array(cambios.reversed())
        let noche = cambios.filter { let h = Calendar.current.component(.hour, from: $0.t); return h >= 22 || h < 8 }.count
        Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Cambios").font(.subheadline.bold())
                    InfoBoton(texto: "Cada cambio de modo, setpoint, ventilador o wind free del equipo, con quién lo hizo: en azul el "
                              + "programa (con el nombre de la automatización), en naranjo a mano (app o HA) y en gris el propio equipo "
                              + "(control remoto, o lo que ajusta solo, como el ventilador en auto al entrar en wind free). Cada orden "
                              + "al equipo suena con un pitido. «De noche» = 22 a 08 h. El origen se registra desde el 27-nov; lo "
                              + "anterior aparece con «—». En «¿Cumple?», la línea «Equipo» es el setpoint del A/C y los puntos de "
                              + "arriba marcan cada cambio.")
                    Spacer(minLength: 4)
                    Pildora(texto: "\(cambios.count) \(dias == 1 ? "en 24 h" : "en 7 días")", color: .secondary)
                    Pildora(texto: "\(noche) de noche", color: .indigo)
                }
                if orden.isEmpty {
                    Text("Sin cambios.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 8) { ForEach(orden.prefix(todo ? orden.count : 5)) { fila($0) } }
                    if orden.count > 5 {
                        Button(todo ? "Ver menos" : "Ver todo (\(orden.count))") { withAnimation { todo.toggle() } }
                            .font(.caption.weight(.semibold)).frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func fila(_ c: CambioAC) -> some View {
        HStack(spacing: 8) {
            Text((dias == 1 ? CambiosAC.hora : CambiosAC.diaHora).string(from: c.t))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: dias == 1 ? 42 : 74, alignment: .leading)
            Image(systemName: c.icono).font(.caption).foregroundStyle(c.color).frame(width: 16)
            Text(c.texto).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if let p = c.pieza, p > 0 { Text(Fmt.grados(p)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            Text(c.quien ?? "—").font(.caption2.weight(.semibold)).foregroundStyle(c.color).lineLimit(1)
                .padding(.horizontal, 8).padding(.vertical, 3).background(c.color.opacity(0.12), in: Capsule())
        }
    }
}
