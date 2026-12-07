import SwiftUI

/// Tableros eléctricos de la casa.
/// 1.50.0: cada tablero dibujado riel por riel (stacks/ha_dashboards/tablero.json).
/// 1.55.0 (2026-12-07, dueño: «tiene bastantes inconsistencias; dame la posibilidad de editar nombre, posiciones, tableros… como
/// lo tiene Home Assistant: jerárquicamente desde el empalme a los dispositivos que van reportando aguas abajo»): todo sale de un
/// árbol (`ArbolT`): Empalme → tableros → diferenciales → automáticos → equipos. Cada nodo muestra su medidor o la suma de lo
/// medido debajo (≈), y con medidor propio, lo «sin identificar». Editable por un administrador (`TableroEditor`), guardado en
/// HA para todos, y la jerarquía se copia a Energía de HA (dispositivo aguas arriba).
struct TableroVista: View {
    @Environment(Casa.self) private var casa
    @State private var guardado: ArbolT?          // lo editado en HA (nil = semilla del manifiesto)
    @State private var cargado = false
    @State private var leido = false               // se sabe qué hay guardado en HA (sin esto no se edita)
    @State private var abierto: NodoSel?
    @State private var editando = false
    @State private var editarNodo: String?        // 1.55.1: «Editar» desde la ficha abre el editor en ese nodo
    @State private var plegados: Set<String> = []
    @AppStorage("tablero.detalle") private var detalle = false
    @AppStorage("tablero.modo") private var modo = "tableros"

    struct NodoSel: Identifiable, Hashable { let id: String }

    private var arbol: ArbolT? { guardado ?? casa.manifiesto?.tablero?.arbol }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let a = arbol {
                    let v = valores(a)
                    // 1.55.0 (dueño: «igual quiero mantener la vista de tablero que ya teníamos»): los tableros como antes, y la
                    // jerarquía aparte
                    Picker("Vista", selection: $modo) {
                        Text("Tableros").tag("tableros")
                        Text("Jerarquía").tag("jerarquia")
                    }
                    .pickerStyle(.segmented)
                    resumen(a, v)
                    if modo == "jerarquia" {
                        jerarquia(a, v)
                    } else {
                        ForEach(a.nodos.filter { $0.t == "tablero" }) { t in panel(t, a, v) }   // orden de siempre (B42 primero)
                        leyenda
                    }
                } else if cargado {
                    Tarjeta { Text("Este sitio no tiene tableros en el manifiesto.").foregroundStyle(.secondary) }
                }
            }
            .padding(16)
        }
        .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" ? .bottom : .top)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Tableros")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                InfoBoton(texto: "La red eléctrica de la casa de arriba hacia abajo, como el «dispositivo aguas arriba» de Energía de Home Assistant: el empalme alimenta los tableros, cada tablero sus diferenciales y automáticos, y de cada automático cuelgan los equipos que se miden. Con medidor propio se muestra lo que marca y lo «sin identificar» (lo que el medidor ve y no está medido debajo); sin medidor, «≈» = la suma de lo medido debajo. La barra de cada automático es cuánto de su calibre se está usando. Rojo = sin señal. Un administrador puede editar nombres, posiciones en los rieles y de qué cuelga cada cosa: se guarda en Home Assistant para todos y la jerarquía se copia a Energía de HA.")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if modo == "tableros" { Button(detalle ? "Ajustar" : "Detalle") { withAnimation(.snappy) { detalle.toggle() } } }
                if casa.esAdmin, arbol != nil {
                    Button { editarNodo = nil; editando = true } label: { Image(systemName: "pencil") }.disabled(!leido).accessibilityLabel("Editar tableros")
                }
            }
        }
        .task(id: casa.sitio) {
            // reintenta mientras la conexión no esté lista; el ✏️ espera a saber qué hay guardado en HA
            leido = false
            for intento in 0..<20 {
                switch await casa.leerTableros() {
                case .editado(let a): guardado = a; leido = true
                case .sinEdiciones: guardado = nil; leido = true
                case .fallo: try? await Task.sleep(for: .seconds(intento < 5 ? 1 : 3))
                }
                if leido || Task.isCancelled { break }
            }
            cargado = true
            if let a = arbol {
                await casa.suscribirExtra(ValoresT.entidades(a))
                if plegados.isEmpty {   // por omisión, abierto hasta los circuitos de cada tablero
                    plegados = Set(a.nodos.filter { ["mcb", "dif", "resp", "rele"].contains($0.t) && !a.hijos($0.id).isEmpty }.map(\.id))
                }
            }
        }
        .sheet(item: $abierto) { s in
            if let a = arbol {
                NavigationStack {
                    NodoHoja(id: s.id, arbol: a, editar: casa.esAdmin && leido ? { id in
                        abierto = nil; editarNodo = id
                        Task { try? await Task.sleep(for: .milliseconds(450)); editando = true }
                    } : nil)
                }
                .presentationDetents([.medium, .large]).hojaOpaca()
            }
        }
        .sheet(isPresented: $editando) {
            if let a = arbol {
                TableroEditor(inicial: a, semilla: casa.manifiesto?.tablero?.arbol, ruta: editarNodo.map { [$0] } ?? []) { nuevo in
                    guardado = nuevo
                    await casa.suscribirExtra(ValoresT.entidades(nuevo))
                }
                .interactiveDismissDisabled()
            }
        }
        .onAppear {
            // DEBUG (capturas): HOGAR_DET=tablero-editar abre el editor; tablero-nodo:<id> la ficha de un nodo
            let det = ProcessInfo.processInfo.environment["HOGAR_DET"] ?? ""
            if det.hasPrefix("tablero-editar") {
                if det.hasPrefix("tablero-editar:") { editarNodo = String(det.dropFirst(15)) }
                Task { while !leido { try? await Task.sleep(for: .milliseconds(300)) }; editando = true }
            }
            if det == "tablero-jerarquia" { modo = "jerarquia" }
            if det.hasPrefix("tablero-nodo:") { abierto = NodoSel(id: String(det.dropFirst(13))) }
        }
    }

    // MARK: datos

    private func valores(_ a: ArbolT) -> ValoresT {
        ValoresT(arbol: a, lectura: { casa.e($0)?.numero },
                 caidaE: { ["unavailable", "unknown"].contains(casa.e($0)?.estado ?? "") })
    }

    /// un circuito = módulo DIN con número, medidor o algo colgando
    static func esCircuito(_ n: NodoT, _ a: ArbolT) -> Bool {
        n.esDin && n.t != "libre" && (n.num != nil || !n.ws.isEmpty || a.hijos(n.id).contains { $0.t == "equipo" || $0.t == "tablero" })
    }

    static func amperes(_ calibre: String?) -> Double? {
        (calibre ?? "").matches(of: /C(\d+)/).last.flatMap { Double($0.1) }
    }

    // MARK: resumen

    private func resumen(_ a: ArbolT, _ v: ValoresT) -> some View {
        let cs = a.nodos.filter { Self.esCircuito($0, a) && $0.vacante != true }
        let medidos = cs.filter(v.medido).count, enteros = cs.filter(v.completo).count
        let caidos = a.nodos.filter(v.caido).count
        return HStack(spacing: 8) {
            ChipDato(icono: "bolt.fill", texto: "\(medidos)/\(cs.count) con datos", color: .hogar("amber"))
            ChipDato(icono: "gauge.with.needle", texto: "\(enteros) enteros", color: .hogar("green"))
            if caidos > 0 { ChipDato(icono: "exclamationmark.triangle.fill", texto: "\(caidos) sin señal", color: Casa.EfectosPlano.rojo) }
        }
    }

    // MARK: jerarquía (como el diagrama de Energía de HA, en lista)

    /// los generales y borneras no son un nivel: sus hijos suben
    private func visibles(_ id: String?, _ a: ArbolT) -> [NodoT] {
        a.hijosOrdenados(id).flatMap { n -> [NodoT] in
            if n.t == "gen" { return visibles(n.id, a) }
            if n.t == "grupo" || n.t == "libre" { return [] }
            if n.esDin && !Self.esCircuito(n, a) && visibles(n.id, a).isEmpty { return [] }
            return [n]
        }
    }

    private func jerarquia(_ a: ArbolT, _ v: ValoresT) -> some View {
        let filas = filasJerarquia(nil, a, nivel: 0)
        let tope = a.raices.compactMap(v.valor).max() ?? 1
        return Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Label("De dónde viene la energía", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
                    Spacer()
                    Button(plegados.isEmpty ? "Plegar" : "Abrir todo") {
                        withAnimation(.snappy) {
                            plegados = plegados.isEmpty ? Set(a.nodos.filter { $0.t != "empalme" && !visibles($0.id, a).isEmpty }.map(\.id)) : []
                        }
                    }
                    .font(.caption)
                }
                .padding(.bottom, 8)
                ForEach(filas, id: \.clave) { f in
                    filaJerarquia(f, a, v, tope: tope)
                }
            }
        }
    }

    private struct FilaJ { let clave: String; let nodo: NodoT?; let padre: NodoT?; let nivel: Int }

    private func filasJerarquia(_ id: String?, _ a: ArbolT, nivel: Int) -> [FilaJ] {
        var out: [FilaJ] = []
        for n in visibles(id, a) {
            out.append(FilaJ(clave: n.id, nodo: n, padre: nil, nivel: nivel))
            if !plegados.contains(n.id) {
                out += filasJerarquia(n.id, a, nivel: nivel + 1)
                if !n.ws.isEmpty, !visibles(n.id, a).isEmpty {
                    out.append(FilaJ(clave: n.id + "#sin", nodo: nil, padre: n, nivel: nivel + 1))
                }
            }
        }
        return out
    }

    @ViewBuilder private func filaJerarquia(_ f: FilaJ, _ a: ArbolT, _ v: ValoresT, tope: Double) -> some View {
        let sangria = CGFloat(min(f.nivel, 6)) * 14
        if let n = f.nodo {
            let val = v.valor(n), cae = v.caido(n), tieneHijos = !visibles(n.id, a).isEmpty
            HStack(spacing: 8) {
                Button {
                    withAnimation(.snappy) { if plegados.contains(n.id) { plegados.remove(n.id) } else { plegados.insert(n.id) } }
                } label: {
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(plegados.contains(n.id) ? 0 : 90))
                        .frame(width: 14, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.tocable).opacity(tieneHijos ? 1 : 0).disabled(!tieneHijos)
                Button { abierto = NodoSel(id: n.id) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: ArbolT.iconoTipo[n.t] ?? "circle").font(.caption).foregroundStyle(Self.colorTipo(n.t)).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                CapsulaTipo(n: n)
                                // diferenciales con nombre genérico: la cápsula ya dice «DIF 40A»; se muestran los automáticos que protege
                                let ns = (n.t == "dif" || n.t == "rele") ? a.descendientes(n.id).compactMap(\.num) : []
                                let generico = n.t == "dif" && n.n.lowercased().hasPrefix("diferencial")
                                if !(generico && !ns.isEmpty) {
                                    Text(n.n).font(n.t == "tablero" || n.t == "empalme" ? .subheadline.weight(.semibold) : .subheadline).lineLimit(1)
                                }
                                if !ns.isEmpty {
                                    Text((generico ? "protege " : "") + Self.rangos(ns)).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            // barra contra lo mayor de la casa
                            GeometryReader { g in
                                Capsule().fill(Color.secondary.opacity(0.12))
                                    .overlay(alignment: .leading) {
                                        Capsule().fill((cae ? Casa.EfectosPlano.rojo : Color.hogar("amber")).opacity(0.7))
                                            .frame(width: g.size.width * min(1, max(0, (val ?? 0) / max(tope, 1))))
                                    }
                            }
                            .frame(height: 3)
                        }
                        Spacer(minLength: 4)
                        Text(cae ? "sin señal" : val.map { (v.completo(n) ? "" : "≈ ") + Fmt.watts($0) } ?? "—")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(cae ? Casa.EfectosPlano.rojo : (val ?? 0) > 20 ? Color.hogar("amber") : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
            }
            .padding(.leading, sangria).padding(.vertical, 3)
        } else if let p = f.padre {
            let s = v.sinIdentificar(p)
            HStack(spacing: 8) {
                Color.clear.frame(width: 14)
                Image(systemName: "questionmark.circle").font(.caption).foregroundStyle(.tertiary).frame(width: 18)
                Text("Sin identificar").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(s.map { Fmt.watts($0) } ?? "—").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.leading, sangria).padding(.vertical, 3)
        }
    }

    // MARK: un tablero

    private func panel(_ t: NodoT, _ a: ArbolT, _ v: ValoresT) -> some View {
        let ruta = a.ancestros(t.id).reversed().filter { $0.t == "empalme" || $0.t == "tablero" || Self.esCircuito($0, a) }
        let rieles = (t.rieles ?? []).map { r in (r.n, r.m.compactMap { a.nodo($0) }) }
        let maxMod = max(1, rieles.map { $0.1.reduce(0) { $0 + $1.ancho } }.max() ?? 12)
        return Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        if !ruta.isEmpty {
                            Text(ruta.map(\.n).joined(separator: " › ")).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        Button { abierto = NodoSel(id: t.id) } label: { Text(t.n).font(.headline) }.buttonStyle(.tocable)
                        if let s = t.sub { Text(s).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if let val = v.valor(t) {
                        ChipDato(icono: "bolt.fill", texto: (v.completo(t) ? "" : "≈ ") + Fmt.watts(val), color: .hogar("amber"))
                    }
                }
                if !rieles.isEmpty {
                    if detalle {
                        ScrollView(.horizontal, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(rieles.enumerated()), id: \.offset) { _, r in riel(r.0, r.1, a, v) }
                            }
                            .padding(.vertical, 2)
                        }
                    } else {
                        let alto: CGFloat = 58
                        GeometryReader { g in
                            let u = (g.size.width - 6) / CGFloat(maxMod)
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(rieles.enumerated()), id: \.offset) { _, r in rielAjustado(r.0, r.1, a, v, u: u, alto: alto) }
                            }
                        }
                        .frame(height: CGFloat(rieles.count) * (12 + 2 + alto + 6 + 6) - 6)
                    }
                }
                // los circuitos del tablero, del que más consume al que menos
                let filas = rieles.flatMap(\.1).filter { Self.esCircuito($0, a) && $0.vacante != true }
                    .sorted { (v.valor($0) ?? -1) > (v.valor($1) ?? -1) }
                VStack(spacing: 0) {
                    ForEach(filas) { c in
                        Button { abierto = NodoSel(id: c.id) } label: { fila(c, a, v) }.buttonStyle(.tocable)
                        if c.id != filas.last?.id { Divider().padding(.leading, 40) }
                    }
                }
            }
        }
    }

    private func rielAjustado(_ nombre: String, _ ms: [NodoT], _ a: ArbolT, _ v: ValoresT, u: CGFloat, alto: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(nombre.uppercased()).font(.system(size: 8.5, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary)
                .frame(height: 12)
            HStack(spacing: 1) {
                ForEach(ms) { m in moduloAjustado(m, a, v, alto: alto).frame(width: max(1, u * CGFloat(m.ancho) - 1), height: alto) }
            }
            .padding(3)
            .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }

    @ViewBuilder private func moduloAjustado(_ m: NodoT, _ a: ArbolT, _ v: ValoresT, alto: CGFloat) -> some View {
        let base = Self.color(m.t)
        let forma = RoundedRectangle(cornerRadius: 2.5, style: .continuous)
        if m.t == "libre" {
            forma.strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 0.8, dash: [2, 2]))
        } else if Self.esCircuito(m, a) {
            let val = v.valor(m), cae = v.caido(m)
            let frac = min(1, max(0, (val ?? 0) / ((Self.amperes(m.cal) ?? 16) * 230)))
            let tinte: Color = cae ? Casa.EfectosPlano.rojo : (val ?? 0) > 20 ? .hogar("amber") : base
            Button { abierto = NodoSel(id: m.id) } label: {
                ZStack(alignment: .bottom) {
                    forma.fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    forma.fill(tinte.opacity(0.75)).frame(height: (val ?? 0) > 1 ? max(3, alto * frac) : 0)
                    VStack(spacing: 0) {
                        Text(m.rotulo).font(.system(size: 9, weight: .bold, design: .monospaced))
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(cae ? Casa.EfectosPlano.rojo : val == nil || m.vacante == true ? Color.secondary : Color.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 3)
                }
                .overlay(forma.strokeBorder(cae ? Casa.EfectosPlano.rojo : base.opacity(0.55), lineWidth: cae ? 1.3 : 0.8))
                .overlay(alignment: .top) { if m.nunca == true { Rectangle().fill(Color.hogar("green")).frame(height: 2) } }
                .clipShape(forma)
            }
            .buttonStyle(.tocable)
            .accessibilityLabel("\(m.n), \(val.map { Fmt.watts($0) } ?? "sin medir")")
        } else {
            Button { abierto = NodoSel(id: m.id) } label: {
                forma.fill(base.opacity(m.t == "gen" || m.t == "pil" || m.t == "mcb" ? 0.18 : 0.32))
            }
            .buttonStyle(.tocable)
            .accessibilityLabel(m.n)
        }
    }

    private func riel(_ nombre: String, _ ms: [NodoT], _ a: ArbolT, _ v: ValoresT) -> some View {
        let u: CGFloat = 34
        return VStack(alignment: .leading, spacing: 3) {
            Text(nombre.uppercased()).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary)
            HStack(spacing: 1.5) {
                ForEach(ms) { m in modulo(m, a, v).frame(width: u * CGFloat(m.ancho) - 1.5, height: 86) }
            }
            .padding(3)
            .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    /// color de un tipo en listas (jerarquía y editor): diferencial azul, automático gris, medidor verde, contactor naranja,
    /// respaldo violeta, equipo turquesa, tablero/empalme ámbar (1.55.2, pedido del dueño)
    static func colorTipo(_ tipo: String) -> Color {
        switch tipo {
        case "equipo": return .hogar("teal")
        case "tablero", "empalme": return .hogar("amber")
        case "grupo": return .secondary
        case "mcb": return Color(white: 0.6)
        default: return color(tipo) == .clear ? .secondary : color(tipo)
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
        default: return .secondary
        }
    }

    @ViewBuilder private func modulo(_ m: NodoT, _ a: ArbolT, _ v: ValoresT) -> some View {
        let base = Self.color(m.t)
        let forma = RoundedRectangle(cornerRadius: 4, style: .continuous)
        if m.t == "libre" {
            forma.strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .overlay(Text("libre").font(.system(size: 9)).foregroundStyle(.tertiary))
        } else if Self.esCircuito(m, a) {
            let val = v.valor(m), cae = v.caido(m)
            let frac = min(1, max(0, (val ?? 0) / ((Self.amperes(m.cal) ?? 16) * 230)))
            let tinte: Color = cae ? Casa.EfectosPlano.rojo : (val ?? 0) > 20 ? .hogar("amber") : base
            Button { abierto = NodoSel(id: m.id) } label: {
                ZStack(alignment: .bottom) {
                    forma.fill(Color(uiColor: .tertiarySystemGroupedBackground))
                    forma.fill(tinte.opacity(0.35)).frame(height: max(0, 86 * frac)).clipShape(forma)
                    VStack(spacing: 2) {
                        Text(m.cal?.components(separatedBy: " ").first ?? "")
                            .font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(m.num ?? "").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text(m.vacante == true ? "—" : cae ? "!" : val.map { (v.completo(m) ? "" : "≈") + Self.corto($0) } ?? "—")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(cae ? Casa.EfectosPlano.rojo : (val ?? 0) > 20 ? Color.hogar("amber") : .secondary)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .padding(.vertical, 6).padding(.horizontal, 2)
                }
                .overlay(forma.strokeBorder(cae ? Casa.EfectosPlano.rojo : base.opacity(0.6), lineWidth: cae ? 1.5 : 1))
                .overlay(alignment: .top) { if m.nunca == true { Rectangle().fill(Color.hogar("green")).frame(height: 3).clipShape(forma) } }
            }
            .buttonStyle(.tocable)
            .accessibilityLabel("\(m.n), \(val.map { Fmt.watts($0) } ?? "sin medir")")
        } else {
            Button { abierto = NodoSel(id: m.id) } label: {
                forma.fill(base.opacity(m.t == "gen" || m.t == "pil" || m.t == "mcb" ? 0.16 : 0.22))
                    .overlay(forma.strokeBorder(base.opacity(0.5), lineWidth: 1))
                    .overlay(Text(m.n).font(.system(size: 8.5, weight: .medium)).multilineTextAlignment(.center)
                        .lineLimit(4).minimumScaleFactor(0.55).padding(3).foregroundStyle(.primary))
            }
            .buttonStyle(.tocable)
        }
    }

    /// «1, 2, 3, 5» → «1–3 · 5» (los no numéricos tal cual)
    static func rangos(_ ns: [String]) -> String {
        let nums = ns.compactMap { Int($0) }.sorted(), otros = ns.filter { Int($0) == nil }
        var partes: [String] = [], i = 0
        while i < nums.count {
            var j = i
            while j + 1 < nums.count, nums[j + 1] == nums[j] + 1 { j += 1 }
            partes.append(j - i >= 2 ? "\(nums[i])–\(nums[j])" : (i...j).map { String(nums[$0]) }.joined(separator: " · "))
            i = j + 1
        }
        return (partes + otros).joined(separator: " · ")
    }

    static func corto(_ w: Double) -> String { w >= 1000 ? "\(Fmt.num(w / 1000, 1)) kW" : "\(Int(w.rounded())) W" }

    private func fila(_ c: NodoT, _ a: ArbolT, _ v: ValoresT) -> some View {
        let val = v.valor(c), cae = v.caido(c)
        return HStack(spacing: 10) {
            Text(c.rotulo).font(.system(size: 11, weight: .bold, design: .monospaced))
                .frame(width: 30, height: 24).background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(c.n).font(.subheadline).lineLimit(1)
                Text([c.cal?.components(separatedBy: " ").first,
                      v.completo(c) ? "medido" : val == nil ? "sin medir" : "parcial",
                      c.corte.map { "corta \($0)" }, c.nunca == true ? "nunca se corta" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(cae ? "sin señal" : val.map { (v.completo(c) ? "" : "≈ ") + Fmt.watts($0) } ?? "—")
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(cae ? Casa.EfectosPlano.rojo : (val ?? 0) > 20 ? Color.hogar("amber") : .secondary)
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

/// Ficha de un nodo: dónde está, qué lo alimenta, cuánto marca, qué cuelga de él (con lo sin identificar) y sus sensores.
/// Tocar algo de abajo baja a su ficha (misma pila).
struct NodoHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let id: String
    let arbol: ArbolT
    /// administrador: abre el editor en este nodo
    var editar: ((String) -> Void)? = nil

    var body: some View {
        let v = ValoresT(arbol: arbol, lectura: { casa.e($0)?.numero },
                         caidaE: { ["unavailable", "unknown"].contains(casa.e($0)?.estado ?? "") })
        if let n = arbol.nodo(id) {
            List {
                Section {
                    let val = v.valor(n)
                    LabeledContent("Ahora", value: v.caido(n) ? "sin señal" : val.map { (v.completo(n) ? "" : "≈ ") + Fmt.watts($0) } ?? "sin datos")
                    LabeledContent("Tipo", value: ArbolT.nombreTipo[n.t] ?? n.t)
                    if let c = n.cal { LabeledContent("Protección", value: c) }
                    if let a = TableroVista.amperes(n.cal), let val {
                        LabeledContent("Uso del calibre", value: "\(Int((val / (a * 230) * 100).rounded())) %")
                    }
                    LabeledContent("Medición", value: v.completo(n) ? "medidor propio" : val == nil ? "sin medir" : "suma de lo medido debajo")
                    if let p = n.plan { LabeledContent("Medidor previsto", value: p) }
                    if let k = n.corte { LabeledContent("Corte", value: "contactor \(k)") }
                    if n.nunca == true { Label("No se corta: queda con energía siempre", systemImage: "bolt.shield").foregroundStyle(Color.hogar("green")) }
                    if let t = n.nota { Text(t).font(.footnote).foregroundStyle(.secondary) }
                }
                let ruta = arbol.ancestros(n.id).reversed()
                if !ruta.isEmpty {
                    Section("Alimentado desde") {
                        ForEach(Array(ruta)) { a in
                            NavigationLink(value: a.id) { Label(a.n, systemImage: ArbolT.iconoTipo[a.t] ?? "circle") }
                        }
                    }
                }
                let hs = arbol.hijos(n.id).filter { $0.t != "libre" }
                    .sorted { (v.valor($0) ?? -1) > (v.valor($1) ?? -1) }
                if !hs.isEmpty {
                    Section("Debajo") {
                        ForEach(hs) { h in
                            NavigationLink(value: h.id) {
                                LabeledContent {
                                    Text(v.caido(h) ? "sin señal" : v.valor(h).map { (v.completo(h) ? "" : "≈ ") + Fmt.watts($0) } ?? "—")
                                        .monospacedDigit()
                                } label: {
                                    Label(h.n + (h.t == "grupo" ? " (no suma)" : ""), systemImage: ArbolT.iconoTipo[h.t] ?? "circle")
                                }
                            }
                        }
                        if let s = v.sinIdentificar(n) {
                            LabeledContent("Sin identificar", value: Fmt.watts(s)).foregroundStyle(.secondary)
                        }
                    }
                }
                if !n.ws.isEmpty || !n.kwhs.isEmpty {
                    Section("Sensores") {
                        ForEach(n.ws + n.kwhs, id: \.self) { e in
                            Button { nav.entidad = e } label: {
                                LabeledContent(casa.e(e)?.attrs["friendly_name"] as? String ?? e,
                                               value: casa.e(e).map { Self.valorTexto($0) } ?? "sin señal")
                            }
                            .foregroundStyle(.primary)
                        }
                        if n.ha == true { Label("También en Energía de Home Assistant", systemImage: "chart.bar.doc.horizontal").font(.footnote) }
                    }
                }
            }
            .navigationTitle(n.n)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { NodoHoja(id: $0, arbol: arbol, editar: editar) }
            .toolbar {
                if let editar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Editar") { editar(n.id) } }
                }
            }
        }
    }

    static func valorTexto(_ e: Entidad) -> String {
        guard let x = e.numero else { return e.estado }
        let u = e.attrs["unit_of_measurement"] as? String ?? ""
        return u == "W" ? Fmt.watts(x) : "\(Fmt.num(x, x < 10 ? 2 : 1)) \(u)"
    }
}

/// Entrada a los tableros en Energía (bajo «Ahora»)
struct TableroTarjeta: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        let a = casa.manifiesto?.tablero?.arbol
        let tabs = a?.tableros.count ?? casa.manifiesto?.tablero?.tableros.count ?? 0
        let circ = a.map { x in x.nodos.filter { TableroVista.esCircuito($0, x) && $0.vacante != true }.count }
            ?? casa.manifiesto?.tablero?.circuitos.count ?? 0
        Tarjeta(padding: 12) {
            FilaDato(icono: "mdi:electric-switch", color: .hogar("amber"), titulo: "Tableros",
                     sub: "\(tabs) tableros · \(circ) circuitos", valor: "", flecha: true)
        }
    }
}

/// Cápsula de color con el tipo y el número: «DIF 40A», «16», «MED» (1.55.2)
struct CapsulaTipo: View {
    let n: NodoT
    var body: some View {
        let c = TableroVista.colorTipo(n.t)
        let texto: String? = switch n.t {
        case "mcb", "resp": n.num ?? n.cal?.components(separatedBy: " ").first
        case "dif": n.num ?? (n.cal?.matches(of: /(\d+)\s*A/).first.map { "DIF \($0.1)A" } ?? "DIF")
        case "tablero", "empalme", "equipo", "grupo", "gen": nil
        default: n.num ?? ArbolT.siglaTipo[n.t]
        }
        if let texto {
            Text(texto).font(.caption2.weight(.bold).monospaced()).foregroundStyle(c)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(c.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                .fixedSize()
        }
    }
}
