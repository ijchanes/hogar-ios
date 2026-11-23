import SwiftUI
import Charts

/// Botón ⓘ que muestra una explicación en un globo (2026-11-18, pedido del dueño: «menos explicación o déjalo escondido como
/// popup en una í de información»). Para notas de supuestos, cómo se calcula algo, etc.
struct InfoBoton: View {
    let texto: String
    var titulo: String? = nil
    /// 2026-11-21: con etiqueta («Cómo funciona») el botón es la etiqueta + ⓘ (notas largas de los pop-ups, system-wide)
    var etiqueta: String? = nil
    @State private var abierto = false
    var body: some View {
        Button { abierto = true } label: {
            HStack(spacing: 4) {
                if let etiqueta { Text(etiqueta).font(.caption) }
                Image(systemName: "info.circle").font(.footnote)
            }
            .foregroundStyle(.secondary)
            .frame(minWidth: 26, minHeight: 26).contentShape(Rectangle())
        }
        .buttonStyle(.tocable)
        .accessibilityLabel("Más información")
        .popover(isPresented: $abierto) {
            VStack(alignment: .leading, spacing: 8) {
                if let titulo { Text(titulo).font(.subheadline.bold()) }
                Text((try? AttributedString(markdown: texto, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                     ?? AttributedString(texto))
                    .font(.footnote).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16).frame(idealWidth: 320, maxWidth: 340)
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// Texto explicativo de una pantalla (2026-11-21, pedido del dueño, system-wide: «si hay algo que informar, en una í como
/// popup»): una línea «Más información ⓘ» a la derecha; el texto va en el globo. Reemplaza a los Text largos de notas y footers.
struct NotaInfo: View {
    let texto: String
    var body: some View {
        HStack { Spacer(minLength: 0); InfoBoton(texto: texto, etiqueta: "Más información") }
    }
}

/// Detalle de la ducha de un baño (2026-11-18, pedido del dueño: «está horrible… termínalo»): en vez del registro de estados
/// (Inactivo / Sin respuesta con cada recarga), lo que importa: duchándose ahora o la última, hoy · 7 · 30 días, duración de las
/// últimas duchas y la lista con minutos, gas y costo. Lo explicativo (cómo se detecta, supuesto del gas) va detrás de la ⓘ.
/// Datos: `binary_sensor.ducha_<baño>` (inicio) y `sensor.ducha_<baño>_registro` (historial [inicio, min, kWh, m³, $], como).
struct DuchaHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String

    static func es(_ id: String) -> Bool { id.hasPrefix("binary_sensor.ducha_") }

    /// 2026-11-21: cada ducha con su gas, su agua (litros × precio del m³ de la boleta) y su luz (Shelly del aparato)
    struct Ducha: Identifiable {
        let inicio: Date, min: Double, m3: Double, gas: Double
        var litros = 0.0, agua = 0.0, kwh = 0.0, luz = 0.0
        var clp: Double { gas + agua + luz }
        var id: Date { inicio }
    }

    private var registro: String { "sensor." + entidad.dropFirst("binary_sensor.".count) + "_registro" }

    private var duchas: [Ducha] {
        let h = (casa.e(registro)?.attrs["historial"] as? [Any]) ?? []
        let n = { (x: Any) -> Double in (x as? NSNumber)?.doubleValue ?? Double("\(x)") ?? 0 }
        // historial: [inicio, min, kWh gas, m³ gas, $ gas, litros, $ agua, kWh luz, $ luz] (los 4 últimos desde el 2026-11-21;
        // en las anteriores el agua sale de los minutos × caudal × precio del registro, y la luz queda en 0)
        let reg = casa.e(registro)
        let lpm = reg?.num("agua_lpm") ?? 0, pm3 = reg?.num("agua_precio_m3") ?? 0
        return h.compactMap { f -> Ducha? in
            guard let a = f as? [Any], a.count >= 5 else { return nil }
            var d = Ducha(inicio: Date(timeIntervalSince1970: n(a[0])), min: n(a[1]), m3: n(a[3]), gas: n(a[4]))
            if a.count >= 9 { d.litros = n(a[5]); d.agua = n(a[6]); d.kwh = n(a[7]); d.luz = n(a[8]) }
            else { d.litros = d.min * lpm; d.agua = d.litros / 1000 * pm3 }
            return d
        }.sorted { $0.inicio > $1.inicio }
    }

    var body: some View {
        let e = casa.e(entidad)
        let reg = casa.e(registro)
        let ds = duchas
        let nombre = reg?.texto("bano") ?? e?.nombre.replacingOccurrences(of: "Ducha ", with: "") ?? "Ducha"
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    cabecera(e, ds)
                    HStack(spacing: 10) {
                        periodo("Hoy", ds.filter { Calendar.current.isDateInToday($0.inicio) })
                        periodo("7 días", ds.filter { $0.inicio > Date().addingTimeInterval(-7 * 86400) })
                        periodo("30 días", ds.filter { $0.inicio > Date().addingTimeInterval(-30 * 86400) })
                    }
                    composicion(ds.filter { $0.inicio > Date().addingTimeInterval(-30 * 86400) }, reg)
                    if ds.count >= 2 { grafico(Array(ds.prefix(14)).reversed()) }
                    lista(ds)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Ducha · \(nombre)").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let c = reg?.texto("como") {
                    ToolbarItem(placement: .topBarLeading) { InfoBoton(texto: c, titulo: "Cómo se mide") }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } }
            }
            .task { await casa.suscribirExtra([entidad, registro]) }
        }
        .presentationDetents([.large]).hojaOpaca()
    }

    @ViewBuilder private func cabecera(_ e: Entidad?, _ ds: [Ducha]) -> some View {
        let on = e?.estado == "on"
        let vivo = e?.disponible ?? false
        Tarjeta(padding: 16, encendido: on ? true : nil, tinte: .hogar("blue")) {
            HStack(spacing: 14) {
                Icono(nombre: "mdi:shower-head", tam: 28).foregroundStyle(on ? Color.hogar("blue") : .secondary)
                    .frame(width: 54, height: 54).background(Color.hogar("blue").opacity(on ? 0.22 : 0.10), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    if on {
                        TimelineView(.periodic(from: .now, by: 30)) { t in
                            let ini = e?.num("inicio").map { Date(timeIntervalSince1970: $0) } ?? e?.cambio ?? t.date
                            Text("Duchándose · \(Int(max(0, t.date.timeIntervalSince(ini)) / 60)) min").font(.title2.bold())
                        }
                        Text("Desde las \(Fmt.hora24(e?.num("inicio").map { Date(timeIntervalSince1970: $0) } ?? e?.cambio ?? Date()))")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if let u = ds.first {
                        Text("\(Fmt.num(u.min, 0)) min").font(.title2.bold())
                        Text("Última ducha · \(Self.cuando(u.inicio)) · \(pesosCL(u.clp))").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(vivo ? "Sin duchas aún" : "Sin señal").font(.title2.bold())
                    }
                }
                Spacer()
                if !vivo {
                    Label("Sin señal", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Color.hogar("red"))
                }
            }
        }
    }

    private func periodo(_ t: String, _ l: [Ducha]) -> some View {
        VStack(spacing: 4) {
            Text(t).font(.caption).foregroundStyle(.secondary)
            Text(l.isEmpty ? "–" : "\(l.count)").font(.title3.bold()).monospacedDigit()
            Text(l.isEmpty ? " " : "\(Fmt.num(l.map(\.min).reduce(0, +) / Double(l.count), 0)) min · \(pesosCL(l.map(\.clp).reduce(0, +)))")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Cómo se compone el costo de las duchas de 30 días (2026-11-21, pedido del dueño): gas + agua + luz, con su barra
    @ViewBuilder private func composicion(_ l: [Ducha], _ reg: Entidad?) -> some View {
        if !l.isEmpty {
            let gas = l.map(\.gas).reduce(0, +), agua = l.map(\.agua).reduce(0, +), luz = l.map(\.luz).reduce(0, +)
            let total = gas + agua + luz
            let partes: [(String, Double, String, String, Color)] = [
                ("Gas", gas, "\(Fmt.num(l.map(\.m3).reduce(0, +), 2)) m³", "flame.fill", Color.hogar("red")),
                ("Agua", agua, "\(Fmt.num(l.map(\.litros).reduce(0, +), 0)) L", "drop.fill", .cyan),
                ("Electricidad", luz, reg?.texto("electricidad") == "sin medición" ? "sin medición" : "\(kwhTexto(l.map(\.kwh).reduce(0, +))) kWh",
                 "bolt.fill", Color.hogar("amber"))]
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Cómo se compone · 30 días").font(.subheadline.bold())
                    Spacer()
                    Text(pesosCL(total)).font(.subheadline.bold()).monospacedDigit()
                }
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(partes, id: \.0) { p in p.4.frame(width: total > 0 ? max(0, geo.size.width * p.1 / total - 2) : 0) }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10)
                ForEach(partes, id: \.0) { p in
                    HStack(spacing: 8) {
                        Image(systemName: p.3).font(.footnote).foregroundStyle(p.4).frame(width: 22)
                        Text(p.0).font(.subheadline)
                        Text(p.2).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(total > 0 ? "\(Int((p.1 / total * 100).rounded())) %" : "–").font(.caption).foregroundStyle(.secondary)
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                        Text(pesosCL(p.1)).font(.subheadline.bold()).monospacedDigit().frame(minWidth: 60, alignment: .trailing)
                    }
                }
                Text("Promedio por ducha: \(pesosCL(total / Double(l.count)))").font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func grafico(_ l: [Ducha]) -> some View {
        let prom = l.map(\.min).reduce(0, +) / Double(max(1, l.count))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Duración").font(.subheadline.bold())
                Spacer()
                Text("promedio \(Fmt.num(prom, 0)) min").font(.caption).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(Array(l.enumerated()), id: \.offset) { i, d in
                    BarMark(x: .value("Ducha", "\(i)"), y: .value("min", d.min), width: .ratio(0.6))
                        .foregroundStyle(Color.hogar("blue").gradient).cornerRadius(4)
                }
                RuleMark(y: .value("Promedio", prom)).foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .chartXAxis {
                AxisMarks(values: l.indices.map { "\($0)" }) { v in
                    if let i = v.as(String.self).flatMap(Int.init), i < l.count, l.count <= 7 || i % 2 == (l.count - 1) % 2 {
                        AxisValueLabel { Text(Self.dia(l[i].inicio)).font(.caption2) }
                    }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 140)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func lista(_ l: [Ducha]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Duchas").font(.subheadline.bold())
            if l.isEmpty {
                Text("Todavía no hay duchas registradas.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(l.prefix(30)) { d in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(Self.cuando(d.inicio)).font(.subheadline)
                        Spacer()
                        Text("\(Fmt.num(d.min, 0)) min").font(.subheadline.monospacedDigit())
                        Text(pesosCL(d.clp)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                    }
                    Text("gas \(pesosCL(d.gas)) · agua \(pesosCL(d.agua)) (\(Fmt.num(d.litros, 0)) L)\(d.luz > 0 ? " · electricidad \(pesosCL(d.luz))" : "")")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if d.id != l.prefix(30).last?.id { Divider() }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// «hoy 06:29», «ayer 08:08», «lun 16, 21:40»
    static func cuando(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return "Hoy \(Fmt.hora24(d))" }
        if c.isDateInYesterday(d) { return "Ayer \(Fmt.hora24(d))" }
        return "\(dia(d)), \(Fmt.hora24(d))"
    }

    static func dia(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "EEE d"
        return f.string(from: d).replacingOccurrences(of: ".", with: "").capitalized
    }
}
