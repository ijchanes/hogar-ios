import SwiftUI

/// 1.50.0 (dueño: «tablero eléctrico en vivo», «considera todos los paneles», «en Marbella el tablero ya diseñado»): cada tablero
/// de la casa dibujado riel por riel, módulo a módulo (stacks/ha_dashboards/tablero.json, del Proyecto Tableros). Cada automático
/// muestra su potencia en vivo como una barra contra lo que aguanta su calibre: completa si hay medidor del circuito, «≈» si es
/// la suma de lo medido que cuelga de él, «—» si todavía no se mide (y el medidor previsto en su ficha). Rojo = sin señal.
struct TableroVista: View {
    @Environment(Casa.self) private var casa
    @State private var abierto: CircuitoSel?
    /// 1.50.2 (dueño: «los tableros quedaron ok pero anchos para la pantalla», opción A): por omisión cada tablero cabe en el
    /// ancho (automáticos angostos con su número y su barra); «Detalle» vuelve al dibujo ancho con texto, desplazable
    @AppStorage("tablero.detalle") private var detalle = false

    struct CircuitoSel: Identifiable, Hashable { let id: String; let calibre: String }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let t = casa.manifiesto?.tablero {
                    resumen(t)
                    ForEach(t.tableros) { p in panel(p, t) }
                    leyenda
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Tableros")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(detalle ? "Ajustar" : "Detalle") { withAnimation(.snappy) { detalle.toggle() } }
            }
            ToolbarItem(placement: .topBarLeading) {
                InfoBoton(texto: "Cada tablero de la casa como es (o como quedó diseñado), riel por riel. Cada automático muestra su consumo ahora: la barra llena es lo máximo que aguanta su calibre. Número sólo = el circuito tiene medidor propio; «≈» = suma de los equipos medidos que cuelgan de él; «—» = todavía sin medir (su ficha dice qué medidor está previsto). Rojo = sus equipos no responden: puede haber saltado. Toca un automático para ver qué alimenta. «Detalle» muestra el tablero ancho con los textos de cada módulo.")
            }
        }
        .task(id: casa.sitio) {
            let t = casa.manifiesto?.tablero
            let ids = (t?.circuitos.values.flatMap(\.w) ?? []) + (t?.tableros.compactMap(\.total) ?? [])
            await casa.suscribirExtra(Array(Set(ids)))
        }
        .sheet(item: $abierto) { s in
            if let c = casa.manifiesto?.tablero?.circuitos[s.id] {
                CircuitoHoja(id: s.id, c: c, calibre: s.calibre).presentationDetents([.medium, .large]).hojaOpaca()
            }
        }
    }

    // MARK: datos

    private func w(_ c: Manifiesto.Tablero.Circuito) -> Double? {
        let vs = c.w.compactMap { casa.e($0)?.numero }
        return vs.isEmpty ? nil : vs.reduce(0, +)
    }

    /// sin señal: tiene entidades y ninguna responde
    private func caido(_ c: Manifiesto.Tablero.Circuito) -> Bool {
        !c.w.isEmpty && c.w.allSatisfy { ["unavailable", "unknown"].contains(casa.e($0)?.estado ?? "") }
    }

    /// «C16», «RCBO C32 Tipo A», «C40 → C25»: el último C<n>
    static func amperes(_ calibre: String) -> Double? {
        calibre.matches(of: /C(\d+)/).last.flatMap { Double($0.1) }
    }

    // MARK: vistas

    private func resumen(_ t: Manifiesto.Tablero) -> some View {
        let cs = Array(t.circuitos.values)
        let medidos = cs.filter { !$0.w.isEmpty }.count, enteros = cs.filter { $0.completo == true }.count
        let caidos = cs.filter(caido).count
        return HStack(spacing: 8) {
            ChipDato(icono: "bolt.fill", texto: "\(medidos) de \(cs.filter { $0.vacante != true }.count) con datos", color: .hogar("amber"))
            ChipDato(icono: "gauge.with.needle", texto: enteros == 1 ? "1 medido entero" : "\(enteros) medidos enteros", color: .hogar("green"))
            if caidos > 0 { ChipDato(icono: "exclamationmark.triangle.fill", texto: "\(caidos) sin señal", color: Casa.EfectosPlano.rojo) }
        }
    }

    private func panel(_ p: Manifiesto.Tablero.Panel, _ t: Manifiesto.Tablero) -> some View {
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.n).font(.headline)
                        if let s = p.sub { Text(s).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if let tot = p.total, let v = casa.e(tot)?.numero {
                        ChipDato(icono: "bolt.fill", texto: Fmt.watts(v), color: .hogar("amber"))
                    }
                }
                let maxMod = p.rieles.map { $0.m.reduce(0) { $0 + $1.ancho } }.max() ?? 12
                if detalle {
                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(p.rieles.enumerated()), id: \.offset) { _, r in riel(r, t, maxMod: maxMod) }
                        }
                        .padding(.vertical, 2)
                    }
                } else {
                    // ajustado: el riel más largo ocupa el ancho; los demás, a la misma escala (como en el tablero)
                    let alto: CGFloat = 58
                    GeometryReader { g in
                        let u = (g.size.width - 6) / CGFloat(maxMod)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(p.rieles.enumerated()), id: \.offset) { _, r in rielAjustado(r, t, u: u, alto: alto) }
                        }
                    }
                    .frame(height: CGFloat(p.rieles.count) * (12 + 2 + alto + 6 + 6) - 6)   // rótulo + espacio + módulo + relleno del riel + separación
                }
                // los circuitos del tablero, del que más consume al que menos
                let ids = p.rieles.flatMap(\.m).compactMap(\.c)
                let filas = ids.compactMap { id in t.circuitos[id].map { (id, $0) } }.filter { $0.1.vacante != true }
                    .sorted { (w($0.1) ?? -1) > (w($1.1) ?? -1) }
                VStack(spacing: 0) {
                    ForEach(filas, id: \.0) { id, c in
                        let cal = p.rieles.flatMap(\.m).first { $0.c == id }?.texto ?? ""
                        Button { abierto = CircuitoSel(id: id, calibre: cal) } label: { fila(id, c, cal) }
                            .buttonStyle(.tocable)
                        if id != filas.last?.0 { Divider().padding(.leading, 40) }
                    }
                }
            }
        }
    }

    private func rielAjustado(_ r: Manifiesto.Tablero.Riel, _ t: Manifiesto.Tablero, u: CGFloat, alto: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(r.n.uppercased()).font(.system(size: 8.5, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary)
                .frame(height: 12)
            HStack(spacing: 1) {
                ForEach(Array(r.m.enumerated()), id: \.offset) { _, m in
                    moduloAjustado(m, t, alto: alto).frame(width: max(1, u * CGFloat(m.ancho) - 1), height: alto)
                }
            }
            .padding(3)
            .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }

    /// Un módulo angosto: el automático con su número arriba y la barra de su consumo; lo demás, un bloque liso del color de su tipo
    @ViewBuilder private func moduloAjustado(_ m: Manifiesto.Tablero.Modulo, _ t: Manifiesto.Tablero, alto: CGFloat) -> some View {
        let base = Self.color(m.tipo)
        let forma = RoundedRectangle(cornerRadius: 2.5, style: .continuous)
        if m.tipo == "libre" {
            forma.strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 0.8, dash: [2, 2]))
        } else if let id = m.c, let c = t.circuitos[id] {
            let v = w(c), cae = caido(c)
            let frac = min(1, max(0, (v ?? 0) / ((Self.amperes(m.texto) ?? 16) * 230)))
            let tinte: Color = cae ? Casa.EfectosPlano.rojo : (v ?? 0) > 20 ? .hogar("amber") : base
            Button { abierto = CircuitoSel(id: id, calibre: m.texto) } label: {
                ZStack(alignment: .bottom) {
                    forma.fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    // un mínimo visible si consume algo
                    forma.fill(tinte.opacity(0.75)).frame(height: (v ?? 0) > 1 ? max(3, alto * frac) : 0)
                    VStack(spacing: 0) {
                        Text(numero(id)).font(.system(size: 9, weight: .bold, design: .monospaced))
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(cae ? Casa.EfectosPlano.rojo : c.w.isEmpty || c.vacante == true ? Color.secondary : Color.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 3)
                }
                .overlay(forma.strokeBorder(cae ? Casa.EfectosPlano.rojo : base.opacity(0.55), lineWidth: cae ? 1.3 : 0.8))
                .overlay(alignment: .top) {
                    if c.nunca == true { Rectangle().fill(Color.hogar("green")).frame(height: 2) }
                }
                .clipShape(forma)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(c.n), \(v.map { Fmt.watts($0) } ?? "sin medir")")
        } else {
            forma.fill(base.opacity(m.tipo == "gen" || m.tipo == "pil" || m.tipo == "mcb" ? 0.18 : 0.32))
        }
    }

    private func riel(_ r: Manifiesto.Tablero.Riel, _ t: Manifiesto.Tablero, maxMod: Int) -> some View {
        let u: CGFloat = 34   // un módulo DIN
        return VStack(alignment: .leading, spacing: 3) {
            Text(r.n.uppercased()).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary)
            HStack(spacing: 1.5) {
                ForEach(Array(r.m.enumerated()), id: \.offset) { _, m in
                    modulo(m, t).frame(width: u * CGFloat(m.ancho) - 1.5, height: 86)
                }
            }
            .padding(3)
            .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    static func color(_ tipo: String) -> Color {
        switch tipo {
        case "dif": return .hogar("blue")
        case "shelly": return .hogar("green")
        case "red": return Color(red: 0.4, green: 0.75, blue: 0.5)
        case "rele": return .hogar("orange")
        case "resp", "fut": return Color(red: 0.62, green: 0.52, blue: 0.85)
        case "libre": return .clear
        default: return .secondary   // gen, mcb, pil
        }
    }

    @ViewBuilder private func modulo(_ m: Manifiesto.Tablero.Modulo, _ t: Manifiesto.Tablero) -> some View {
        let c = m.c.flatMap { t.circuitos[$0] }
        let base = Self.color(m.tipo)
        let forma = RoundedRectangle(cornerRadius: 4, style: .continuous)
        if m.tipo == "libre" {
            forma.strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .overlay(Text("libre").font(.system(size: 9)).foregroundStyle(.tertiary))
        } else if let c, let id = m.c {
            let v = w(c), cae = caido(c)
            let tope = (Self.amperes(m.texto) ?? 16) * 230
            let frac = min(1, max(0, (v ?? 0) / tope))
            let tinte: Color = cae ? Casa.EfectosPlano.rojo : (v ?? 0) > 20 ? .hogar("amber") : base
            Button { abierto = CircuitoSel(id: id, calibre: m.texto) } label: {
                ZStack(alignment: .bottom) {
                    forma.fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    // la barra: cuánto del calibre se está usando
                    forma.fill(tinte.opacity(0.35)).frame(height: max(0, 86 * frac)).clipShape(forma)
                    VStack(spacing: 2) {
                        Text(m.texto.components(separatedBy: "\n").first ?? m.texto)
                            .font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(numero(id)).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text(c.vacante == true ? "—" : cae ? "!" : v.map { (c.completo == true ? "" : "≈") + Self.corto($0) } ?? "—")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(cae ? Casa.EfectosPlano.rojo : (v ?? 0) > 20 ? Color.hogar("amber") : .secondary)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .padding(.vertical, 6).padding(.horizontal, 2)
                }
                .overlay(forma.strokeBorder(cae ? Casa.EfectosPlano.rojo : base.opacity(0.6), lineWidth: cae ? 1.5 : 1))
                .overlay(alignment: .top) {
                    if c.nunca == true { Rectangle().fill(Color.hogar("green")).frame(height: 3).clipShape(forma) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(c.n), \(v.map { Fmt.watts($0) } ?? "sin medir")")
        } else {
            forma.fill(base.opacity(m.tipo == "gen" || m.tipo == "pil" || m.tipo == "mcb" ? 0.16 : 0.22))
                .overlay(forma.strokeBorder(base.opacity(0.5), lineWidth: 1))
                .overlay(Text(m.texto).font(.system(size: 8.5, weight: .medium)).multilineTextAlignment(.center)
                    .lineLimit(4).minimumScaleFactor(0.55).padding(3))
        }
    }

    /// «b17» → «17», «m3» → «3», «e2» → «E2»
    private func numero(_ id: String) -> String {
        let n = id.drop { $0.isLetter }
        return ["b", "m"].contains(id.first.map(String.init) ?? "") ? String(n) : id.uppercased()
    }

    static func corto(_ w: Double) -> String { w >= 1000 ? "\(Fmt.num(w / 1000, 1)) kW" : "\(Int(w.rounded())) W" }

    private func fila(_ id: String, _ c: Manifiesto.Tablero.Circuito, _ cal: String) -> some View {
        let v = w(c), cae = caido(c)
        return HStack(spacing: 10) {
            Text(numero(id)).font(.system(size: 11, weight: .bold, design: .monospaced))
                .frame(width: 30, height: 24).background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(c.n).font(.subheadline).lineLimit(1)
                Text([cal.components(separatedBy: "\n").first, c.completo == true ? "medido" : c.w.isEmpty ? "sin medir" : "parcial",
                      c.corte.map { "corta \($0)" }, c.nunca == true ? "nunca se corta" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(cae ? "sin señal" : v.map { (c.completo == true ? "" : "≈ ") + Fmt.watts($0) } ?? "—")
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(cae ? Casa.EfectosPlano.rojo : (v ?? 0) > 20 ? Color.hogar("amber") : .secondary)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    private var leyenda: some View {
        HStack(spacing: 12) {
            ForEach([("Diferencial", "dif"), ("Automático", "mcb"), ("Medidor", "shelly"), ("Respaldo", "resp"), ("Protección", "rele")], id: \.1) { n, t in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(Self.color(t).opacity(0.5)).frame(width: 10, height: 10)
                    Text(n).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Ficha de un circuito: qué alimenta, cuánto consume cada cosa medida, y qué medidor viene
struct CircuitoHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let id: String
    let c: Manifiesto.Tablero.Circuito
    let calibre: String

    var body: some View {
        NavigationStack {
            List {
                Section {
                    let vs = c.w.compactMap { casa.e($0)?.numero }
                    LabeledContent("Ahora", value: vs.isEmpty ? "sin datos" : (c.completo == true ? "" : "≈ ") + Fmt.watts(vs.reduce(0, +)))
                    LabeledContent("Protección", value: calibre.replacingOccurrences(of: "\n", with: " "))
                    LabeledContent("Medición", value: c.completo == true ? "medidor del circuito" : c.w.isEmpty ? "sin medir" : "suma de \(c.w.count) medidos")
                    if let p = c.plan { LabeledContent("Medidor previsto", value: p) }
                    if let k = c.corte { LabeledContent("Corte", value: "contactor \(k)") }
                    if c.nunca == true { Label("No se corta: queda con energía siempre", systemImage: "bolt.shield").foregroundStyle(Color.hogar("green")) }
                    if let n = c.nota { Text(n).font(.footnote).foregroundStyle(.secondary) }
                }
                if !c.w.isEmpty {
                    Section(c.completo == true ? "Medidor" : "Lo que se mide de este circuito") {
                        ForEach(c.w.sorted { (casa.e($0)?.numero ?? -1) > (casa.e($1)?.numero ?? -1) }, id: \.self) { e in
                            Button { nav.entidad = e } label: {
                                LabeledContent(casa.e(e)?.attrs["friendly_name"] as? String ?? e,
                                               value: casa.e(e)?.numero.map { Fmt.watts($0) } ?? "sin señal")
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .navigationTitle(c.n)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Entrada a los tableros en Energía (bajo «Ahora»)
struct TableroTarjeta: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        let t = casa.manifiesto?.tablero
        let cs = Array(t?.circuitos.values ?? [:].values)
        let caidos = cs.filter { c in !c.w.isEmpty && c.w.allSatisfy { ["unavailable", "unknown"].contains(casa.e($0)?.estado ?? "") } }.count
        Tarjeta(padding: 12) {
            FilaDato(icono: "mdi:electric-switch", color: caidos > 0 ? Casa.EfectosPlano.rojo : .hogar("amber"), titulo: "Tableros",
                     sub: "\(t?.tableros.count ?? 0) tableros · \(cs.filter { $0.vacante != true }.count) circuitos" + (caidos > 0 ? " · \(caidos) sin señal" : ""),
                     valor: "", flecha: true)
        }
    }
}
