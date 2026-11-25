import SwiftUI
import Charts

/// «Sin medir» por dentro (1.9.0, 2026-11-25, pedido del dueño: «que esta categoría vaya desapareciendo; dale una
/// inteligencia superior a la base que armé»). Lee `sensor.sin_medir_analisis` (ha_dashboards/sin_medir.py, cada día
/// 05:30): piso permanente, ráfagas, pistas, la base de Powercalc validada contra el medidor y qué medir primero.
/// Todo es estimado: no se suma a lo medido.
struct SinMedirDentro: View {
    @Environment(Casa.self) private var casa
    static let entidad = "sensor.sin_medir_analisis"
    static let cPiso = Color(red: 0.49, green: 0.58, blue: 0.72)
    static let cRafaga = Color(red: 1.0, green: 0.62, blue: 0.04)
    static let cDifuso = Color(red: 0.62, green: 0.60, blue: 0.70)

    var body: some View {
        // un VStack (no un Group): con el contenido vacío el .task de un Group no corre y nunca se suscribe
        VStack(alignment: .leading, spacing: 12) {
            Color.clear.frame(height: 0)
            if let e = casa.e(Self.entidad), e.disponible, let partes = e.attrs["partes"] as? [String: Any] {
                contenido(e.attrs, piso: e.numero ?? 0, partes: partes)
            }
        }
        .task { await casa.suscribirExtra([Self.entidad]) }
    }

    private func d(_ x: Any?) -> Double { (x as? Double) ?? (x as? Int).map(Double.init) ?? (x as? NSNumber)?.doubleValue ?? 0 }
    private func lista(_ a: [String: Any], _ k: String) -> [[String: Any]] { a[k] as? [[String: Any]] ?? [] }

    @ViewBuilder private func contenido(_ a: [String: Any], piso: Double, partes: [String: Any]) -> some View {
        let precio = max(1, d(a["precio"]))
        let kP = d(partes["piso"]), kR = d(partes["rafagas"]), kD = d(partes["resto"])
        let total = max(kP + kR + kD, 0.01)
        let perfil = (a["perfil"] as? [Any])?.map(d) ?? []
        let dias = Int(d(a["dias"]))

        // ---- qué hay adentro
        Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                EncabezadoTenido(icono: "mdi:layers-outline", titulo: "Qué hay adentro",
                                 subtitulo: "Ritmo de los últimos \(dias) días", color: Self.cDifuso) {
                    Text("≈ \(pesosCL(total * precio))/mes").font(.caption.bold()).monospacedDigit()
                        .padding(.horizontal, 9).padding(.vertical, 4).background(Self.cDifuso.opacity(0.16), in: Capsule())
                }
                BarraPartes(partes: [(Self.cPiso, kP), (Self.cRafaga, kR), (Self.cDifuso, kD)], alto: 12)
                VStack(spacing: 10) {
                    parte(Self.cPiso, "Piso permanente", "\(Fmt.watts(piso)) que nunca se apagan, ni de noche", kP, total, precio)
                    parte(Self.cRafaga, "Ráfagas", "Equipos fuertes por minutos: hervidor, microondas…", kR, total, precio)
                    parte(Self.cDifuso, "Uso difuso", "Lo que sube con la casa activa y nada explica aún", kD, total, precio)
                }
                if perfil.count == 24 {
                    Text("Sobre el piso, por hora del día").font(.caption).foregroundStyle(.secondary)
                    Chart {
                        ForEach(0..<24, id: \.self) { h in
                            BarMark(x: .value("Hora", h), y: .value("W", perfil[h]), width: .fixed(8))
                                .foregroundStyle(LinearGradient(colors: [Self.cDifuso.opacity(0.45), Self.cDifuso],
                                                                startPoint: .bottom, endPoint: .top))
                                .cornerRadius(3)
                        }
                    }
                    .chartXScale(domain: -0.5...23.5)
                    .chartXAxis {
                        AxisMarks(values: [0, 6, 12, 18, 23]) { v in
                            AxisValueLabel { if let h = v.as(Int.self) { Text("\(h) h").font(.caption2) } }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.white.opacity(0.08))
                            AxisValueLabel { if let w = v.as(Double.self) { Text("\(Int(w)) W").font(.caption2) } }
                        }
                    }
                    .frame(height: 110)
                }
                NotaInfo(texto: "Análisis de cada mañana: el medidor del depto menos todo lo que tiene medidor, minuto a minuto. El piso es el mínimo de cada noche; las ráfagas, subidas fuertes y cortas; el resto, lo que acompaña al uso de la casa. Es estimado y no se suma a lo medido.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }

        // ---- qué medir primero
        let medir = lista(a, "medir")
        if !medir.isEmpty {
            TituloGrupo(titulo: "Qué medir primero", icono: "mdi:target", color: .hogar("green"))
            ForEach(Array(medir.enumerated()), id: \.offset) { i, m in
                FilaDato(icono: "mdi:numeric-\(i + 1)-circle-outline", color: .hogar("green"), titulo: m["n"] as? String ?? "",
                         sub: m["como"] as? String, valor: "\(pesosCL(d(m["clp_mes"])))/mes",
                         nota: d(m["w"]) > 0 ? Fmt.watts(d(m["w"])) : nil)
            }
        }

        // ---- ráfagas
        let rafagas = lista(a, "rafagas").filter { d($0["clp_mes"]) >= 100 }
        if !rafagas.isEmpty {
            TituloGrupo(titulo: "Ráfagas", icono: "mdi:lightning-bolt", color: Self.cRafaga)
            ForEach(Array(rafagas.enumerated()), id: \.offset) { _, r in
                let w = d(r["w"]), min = Int(d(r["min"]))
                let donde = [r["pieza"] as? String, r["hora"] as? String]
                    .compactMap { $0 }.joined(separator: " ")
                FilaDato(icono: iconoRafaga(w, min), color: Self.cRafaga, titulo: r["n"] as? String ?? "",
                         sub: "~\(Fmt.watts(w)) · \(min) min · \(donde)",
                         valor: "\(pesosCL(d(r["clp_mes"])))/mes", nota: fmtVeces(d(r["por_dia"])))
            }
        }

        // ---- pistas
        let pistas = lista(a, "pistas").filter { d($0["clp_mes"]) >= 100 }
        if !pistas.isEmpty {
            TituloGrupo(titulo: "Pistas", icono: "mdi:magnify-scan", color: .hogar("purple"))
            ForEach(Array(pistas.enumerated()), id: \.offset) { _, p in
                let tipo = p["tipo"] as? String ?? ""
                let conf = d(p["confianza"])
                let n = p["n"] as? String ?? "", pieza = p["pieza"] as? String
                let nombre = pieza.map { n.localizedCaseInsensitiveContains($0) || $0.localizedCaseInsensitiveContains(n) ? n : "\(n) · \($0)" } ?? n
                let propia = p["propia_w"].map { d($0) }
                FilaDato(icono: tipo == "luz" ? "mdi:lightbulb-on-outline" : tipo == "presencia" ? "mdi:account-outline" :
                                tipo == "ventilador" ? "mdi:fan" : "mdi:television",
                         color: .hogar("purple"), titulo: propia != nil ? "Junto a \(nombre)" : nombre,
                         sub: "+\(Fmt.watts(d(p["alza_w"]))) \(tipo == "presencia" ? "ocupada" : "encendido") · \(String(format: "%.1f", d(p["horas_dia"])).replacingOccurrences(of: ".", with: ",")) h/día",
                         valor: "\(pesosCL(d(p["clp_mes"])))/mes",
                         nota: propia.map { "la luz: \(Fmt.watts($0))" } ?? (conf >= 0.9 ? "confianza alta" : conf >= 0.75 ? "confianza media" : "a confirmar"))
            }
            NotaInfo(texto: "Cuánto sube lo sin medir cuando esto está activo, comparado con la misma hora sin él. Puede ser el equipo mismo (si su estimación quedó baja) o algo que se usa junto con él.")
                .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 4)
        }

        // ---- la base de Powercalc validada
        let base = lista(a, "base")
        let validadas = base.filter { ($0["veredicto"] as? String) != "sin_validar" }
        if !base.isEmpty {
            TituloGrupo(titulo: "Tu base, contra el medidor", icono: "mdi:check-decagram-outline", color: .hogar("amber"))
            ForEach(Array(validadas.enumerated()), id: \.offset) { _, b in
                let v = b["veredicto"] as? String ?? ""
                let pc = d(b["powercalc_w"]), med = d(b["medido_w"]), uso = (b["metodo"] as? String) == "uso"
                let mas = med > pc
                let prueba = (b["metodo"] as? String) == "prueba"
                let (ic, col, txt): (String, Color, String) =
                    v == "ok" ? ("mdi:check-circle", .hogar("green"), "Calza") :
                    v == "cerca" ? ("mdi:approximately-equal", .hogar("amber"), "Cerca") :
                    v == "reciente" ? ("mdi:history", .secondary, "Recién corregida") :
                    v == "probable" ? ("mdi:help-circle-outline", .hogar("amber"), mas ? "¿Más?" : "¿Menos?") :
                                      ("mdi:alert-circle-outline", .hogar("red"), mas ? "Más" : "Menos")
                FilaDato(icono: ic, color: col, titulo: b["n"] as? String ?? "",
                         sub: v == "reciente" ? "Ahora \(Fmt.watts(pc)) · se valida en los próximos días"
                              : "Estimado \(Fmt.watts(pc)) · \(uso ? "el uso sugiere" : "medido") \(Fmt.watts(max(0, med)))",
                         valor: txt, nota: prueba ? "prueba directa" : uso ? "por uso" : "\(Int(d(b["veces"]))) veces")
            }
            let sinV = base.count - validadas.count
            if sinV > 0 {
                NotaInfo(texto: "\(sinV) luces quedan con tu estimación: son chicas (bajo el ruido del medidor, ±30 W) o se encienden junto con otras. Se validan solas a medida que haya cambios aislados. «Medido» = el salto en el medidor al prender o apagar; «por uso» = lo que sube el consumo mientras está encendida (más débil, a confirmar). Ninguna se corrige sola: dime cuáles.")
                    .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
        }
    }

    private func parte(_ c: Color, _ t: String, _ s: String, _ kwh: Double, _ total: Double, _ precio: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(c).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(t).font(.subheadline.weight(.semibold))
                Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(pesosCL(kwh * precio))/mes").font(.subheadline.bold()).monospacedDigit()
                Text(Idioma.pct(kwh, total)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private func iconoRafaga(_ w: Double, _ min: Int) -> String {
        if w >= 1400 { return min <= 12 ? "mdi:kettle" : "mdi:radiator" }
        if w >= 800 { return min <= 15 ? "mdi:microwave" : "mdi:radiator" }
        return "mdi:flash"
    }

    private func fmtVeces(_ x: Double) -> String {
        x >= 1 ? "\(String(format: "%.1f", x).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: ",0", with: ""))/día"
               : "\(Int((x * 7).rounded()))/semana"
    }
}
