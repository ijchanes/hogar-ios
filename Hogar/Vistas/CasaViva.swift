import SwiftUI

/// «Casa viva» (proyectos-futuros, 2026-11-18): cuentas del ciclo, modelo térmico y sueño de la casa.

/// Cuenta del ciclo (`sensor.cuenta_<sitio>_<luz|gas|agua>`, ha_dashboards/cuentas.py): proyección, a la fecha, la anterior,
/// el avance del ciclo y de dónde sale el número (en la ⓘ).
struct CuentaHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String

    static func es(_ id: String) -> Bool { id.hasPrefix("sensor.cuenta_") }

    var body: some View {
        let e = casa.e(entidad)
        let svc = String(entidad.split(separator: "_").last ?? "")
        let (titulo, icono, color): (String, String, String) =
            svc == "luz" ? ("Electricidad", "bolt.fill", "amber") : svc == "gas" ? ("Gas", "flame.fill", "orange") : ("Agua", "drop.fill", "blue")
        let proy = e?.numero ?? 0
        let fecha = e?.num("a_la_fecha") ?? 0
        let ant = e?.num("anterior")
        let dias = e?.num("dias") ?? 0, total = max(1, e?.num("dias_ciclo") ?? 30)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Tarjeta(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                Image(systemName: icono).font(.title2).foregroundStyle(Color.hogar(color))
                                    .frame(width: 48, height: 48).background(Color.hogar(color).opacity(0.15), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pesosCL(proy)).font(.largeTitle.bold()).monospacedDigit()
                                    Text("Proyección del ciclo · \(e?.texto("proveedor") ?? "")").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.secondary.opacity(0.18))
                                        Capsule().fill(Color.hogar(color)).frame(width: g.size.width * CGFloat(min(1, dias / total)))
                                    }
                                }.frame(height: 8)
                                HStack {
                                    Text("Día \(Int(dias)) de \(Int(total))").font(.caption)
                                    Spacer()
                                    Text("\(Self.fecha(e?.texto("ciclo_desde"))) → \(Self.fecha(e?.texto("ciclo_hasta")))").font(.caption)
                                }.foregroundStyle(.secondary)
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        cuadro("A la fecha", pesosCL(fecha), nil)
                        cuadro("Ciclo anterior", ant.map(pesosCL) ?? "–", nil)
                        if let p = e?.num("sobre_anterior") {
                            cuadro("Diferencia", "\(p > 0 ? "+" : "")\(Int(p)) %", p > 20 ? Color.hogar("amber") : p < 0 ? Color.hogar("green") : nil)
                        }
                    }
                    if let m = e?.num("m3_proyeccion") {
                        Tarjeta(padding: 14) {
                            HStack {
                                Text(svc == "gas" ? "Gas del ciclo" : "Agua del ciclo").font(.subheadline)
                                Spacer()
                                Text("\(Fmt.num(e?.num("m3_fecha") ?? 0, 1)) → \(Fmt.num(m, 1)) m³").font(.subheadline.monospacedDigit())
                            }
                        }
                    }
                    if let b = e?.num("bolsa"), b > 0 {
                        Tarjeta(padding: 14) {
                            HStack { Text("Metrobolsa").font(.subheadline); Spacer(); Text(pesosCL(b)).font(.subheadline.monospacedDigit()) }
                        }
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Cuenta de \(titulo.lowercased())").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let d = e?.texto("detalle") {
                    ToolbarItem(placement: .topBarLeading) {
                        InfoBoton(texto: d + ((e?.attrs["estimado"] as? Bool) == true ? ". Es una estimación: la boleta manda." : "."),
                                  titulo: "De dónde sale")
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } }
            }
            .task { await casa.suscribirExtra([entidad]) }
        }
        .presentationDetents([.medium, .large]).hojaOpaca()
    }

    private func cuadro(_ t: String, _ v: String, _ c: Color?) -> some View {
        VStack(spacing: 4) {
            Text(t).font(.caption).foregroundStyle(.secondary)
            Text(v).font(.headline.monospacedDigit()).foregroundStyle(c ?? .primary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    static func fecha(_ s: String?) -> String {
        guard let s, let d = ISO8601DateFormatter.fecha.date(from: s) else { return "–" }
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "d MMM"
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }
}

extension ISO8601DateFormatter {
    /// «2026-11-13»
    static let fecha: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withFullDate]; f.timeZone = .current; return f }()
}

/// Modelo térmico del circuito de un termostato (`sensor.termico_*`, ha_dashboards/termico.py): cuánto pierde de noche,
/// cuánto sube con la calefacción y cuánto le falta para la consigna.
struct TermicoTarjeta: View {
    @Environment(Casa.self) private var casa
    let entidad: String

    var body: some View {
        let e = casa.e(entidad)
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Cómo se comporta la pieza").font(.subheadline.bold())
                    Spacer()
                    InfoBoton(texto: "Modelo aprendido de este termostato y la temperatura exterior: de noche, con todo apagado, mide "
                                     + "cuánto se enfría (últimos 30 días); con la calefacción encendida, cuánto sube. Cada calentamiento se "
                                     + "guarda sin fecha de vencimiento, así el invierno sirve para el próximo. Se recalcula cada hora.",
                                     titulo: "Modelo térmico")
                }
                if let e {
                    HStack(spacing: 8) {
                        dato("Pierde de noche", e.num("perdida_noche").map { "\(Fmt.num($0, 1)) °C" } ?? "–", "en 8 h")
                        dato("Con calefacción", e.num("calienta_c_h").map { "+\(Fmt.num($0, 1)) °C" } ?? "–", "por hora")
                        dato("Para la consigna", e.numero.map { $0 > 0 ? Self.duracion($0) : "Lista" } ?? "–", "calentando")
                    }
                    // calentamientos medidos (2026-11-24): se guardan sin el límite de 30 días, para la llegada programada
                    let n = Int(e.num("calentamientos") ?? 0)
                    HStack {
                        Text(n > 0 ? "\(n) \(n == 1 ? "calentamiento medido" : "calentamientos medidos")" : "Aún sin calentamientos medidos")
                        Spacer()
                        if let m = e.num("sube_3c_min") { Text("Subir 3 °C: \(Self.duracion(m))").monospacedDigit() }
                    }
                    .font(.caption.weight(.semibold))
                    if let u = e.attrs["ultimo"] as? String { Text("Último: \(u)").font(.caption).foregroundStyle(.secondary) }
                    if (e.num("muestras_calor") ?? 0) < 20 {
                        NotaInfo(texto: "Todavía hay pocas horas de calefacción encendida para medir cuánto sube.").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Calculando…").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .task { await casa.suscribirExtra([entidad]) }
    }

    private func dato(_ t: String, _ v: String, _ s: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(t).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(s).font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Color.hogar("orange").opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    static func duracion(_ m: Double) -> String { m < 90 ? "\(Int(m)) min" : "\(Fmt.num(m / 60, 1)) h" }
}

/// Última noche de la casa (`sensor.sueno_<sitio>`): horas y de qué hora a qué hora; promedio de 7 noches.
struct SuenoFila: View {
    let sensor: Entidad
    var body: some View {
        let h = (sensor.attrs["historial"] as? [Any] ?? []).compactMap { x -> (Date, Date)? in
            guard let a = x as? [Any], a.count >= 2, let i = (a[0] as? NSNumber)?.doubleValue, let f = (a[1] as? NSNumber)?.doubleValue else { return nil }
            return (Date(timeIntervalSince1970: i), Date(timeIntervalSince1970: f))
        }
        let sem = h.filter { $0.1 > Date().addingTimeInterval(-7 * 86400) }
        HStack {
            Image(systemName: "moon.zzz.fill").foregroundStyle(Color.hogar("indigo"))
            VStack(alignment: .leading, spacing: 2) {
                Text("Anoche \(Fmt.num(sensor.numero ?? 0, 1)) h").font(.headline)
                if let u = h.last {
                    Text("\(Fmt.hora24(u.0)) → \(Fmt.hora24(u.1))").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if sem.count >= 3 {
                let prom = sem.map { $0.1.timeIntervalSince($0.0) }.reduce(0, +) / Double(sem.count) / 3600
                Text("7 noches: \(Fmt.num(prom, 1)) h").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
