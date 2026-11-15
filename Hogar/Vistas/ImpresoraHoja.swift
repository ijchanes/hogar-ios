import SwiftUI

/// Detalle de una impresora (2026-11-14, Brother HL-L3270CDW de la Sala de estar de Terralta): estado en palabras, los cuatro
/// tóner con su color, tambor, páginas y las alertas que estén activas. Entidades hermanas por nombre:
/// `sensor.<base>` (estado), `sensor.<base>_toner_{negro,cian,magenta,amarillo}`, `sensor.<base>_tambor`,
/// `sensor.<base>_paginas`, `binary_sensor.<base>_{sin_toner,atasco,servicio,toner_bajo,sin_papel,tapa_abierta}`.
struct ImpresoraHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String

    static func es(_ id: String) -> Bool {
        id.hasPrefix("sensor.impresora_") && !["_toner_", "_tambor", "_paginas"].contains { id.contains($0) }
    }

    static func estado(_ s: String?) -> String {
        guard let s, !s.isEmpty, s != "unavailable", s != "unknown" else { return "Apagada" }
        return ["idle": "En espera", "ready": "En espera", "sleep": "En reposo", "deep sleep": "En reposo", "printing": "Imprimiendo",
                "warming up": "Calentando", "cooling down": "Enfriando"][s.lowercased()] ?? s.capitalized
    }

    private var base: String { String(entidad.dropFirst("sensor.".count)) }
    private let toners: [(String, String, Color)] = [("negro", "Negro", .primary), ("cian", "Cian", .cyan),
                                                      ("magenta", "Magenta", Color(red: 0.86, green: 0.2, blue: 0.6)),
                                                      ("amarillo", "Amarillo", .yellow)]
    private let alertas: [(String, String, String)] = [("sin_toner", "Sin tóner", "red"), ("atasco", "Atasco de papel", "red"),
                                                       ("servicio", "Pide servicio", "red"), ("toner_bajo", "Tóner bajo", "amber"),
                                                       ("sin_papel", "Sin papel", "amber"), ("tapa_abierta", "Tapa abierta", "amber")]

    private var ids: [String] {
        [entidad, "sensor.\(base)_tambor", "sensor.\(base)_paginas"] + toners.map { "sensor.\(base)_toner_\($0.0)" }
            + alertas.map { "binary_sensor.\(base)_\($0.0)" }
    }

    var body: some View {
        let e = casa.e(entidad)
        let vivo = e?.disponible ?? false
        let imprimiendo = ["printing", "warming up"].contains((e?.estado ?? "").lowercased())
        let activas = alertas.filter { casa.e("binary_sensor.\(base)_\($0.0)")?.estado == "on" }
        let salud = casa.saludDe(entidad)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Tarjeta(padding: 16, encendido: vivo ? true : nil, tinte: .hogar("blue"), suave: !imprimiendo) {
                        HStack(spacing: 14) {
                            Icono(nombre: "mdi:printer", tam: 28).foregroundStyle(vivo ? Color.hogar("blue") : .secondary)
                                .frame(width: 54, height: 54).background(Color.hogar("blue").opacity(0.16), in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(Self.estado(e?.estado)).font(.title2.bold())
                                if let e { Text("Desde \(Fmt.hace(e.cambio))").font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if let salud {
                                Circle().fill(NivelSalud(salud.disponible ? salud.estado : nil).color).frame(width: 12, height: 12)
                            }
                        }
                    }
                    if !activas.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(activas, id: \.0) { a in
                                Label(a.1, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.hogar(a.2))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(14).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Tóner").font(.headline)
                        ForEach(toners, id: \.0) { t in barra(t.1, casa.e("sensor.\(base)_toner_\(t.0)")?.numero, t.2) }
                        Divider()
                        barra("Tambor", casa.e("sensor.\(base)_tambor")?.numero, .hogar("blue"))
                        if let p = casa.e("sensor.\(base)_paginas")?.numero {
                            HStack { Text("Páginas impresas").foregroundStyle(.secondary); Spacer(); Text(Fmt.num(p, 0)).monospacedDigit() }
                                .font(.subheadline)
                        }
                    }
                    .padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Impresora").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
            .task { await casa.suscribirExtra(ids) }
        }
    }

    private func barra(_ n: String, _ v: Double?, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(n).font(.subheadline); Spacer()
                Text(v.map { "\(Int($0)) %" } ?? "–").font(.subheadline.monospacedDigit())
                    .foregroundStyle((v ?? 100) <= 10 ? Color.hogar("red") : (v ?? 100) <= 20 ? Color.hogar("amber") : .secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule().fill(c.opacity(0.85)).frame(width: g.size.width * CGFloat(min(max((v ?? 0) / 100, 0), 1)))
                }
            }
            .frame(height: 8)
        }
    }
}
