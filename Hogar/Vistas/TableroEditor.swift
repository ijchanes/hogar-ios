import SwiftUI

/// 1.55.0 (2026-12-07): editor de los tableros (solo administrador). Se trabaja sobre una copia; «Guardar» la escribe en HA
/// (`hogar_tableros`, para todos) y copia la jerarquía a Energía de HA (dispositivo aguas arriba).
struct TableroEditor: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let semilla: ArbolT?
    let alGuardar: (ArbolT) async -> Void
    @State private var a: ArbolT
    @State private var ruta: [String] = []
    @State private var guardando = false
    @State private var resultado: String?
    @State private var error: String?
    @State private var energia = true
    @State private var confirmarSemilla = false
    @State private var busqueda = ""
    @State private var mover: String?
    private let original: ArbolT
    private let inicio: [String]

    init(inicial: ArbolT, semilla: ArbolT?, ruta: [String] = [], alGuardar: @escaping (ArbolT) async -> Void) {
        self.semilla = semilla; self.alGuardar = alGuardar
        _a = State(initialValue: inicial); original = inicial; inicio = ruta
    }

    var body: some View {
        NavigationStack(path: $ruta) {
            List {
                Section {
                    Toggle("Copiar la jerarquía a Energía de HA", isOn: $energia)
                } footer: {
                    Text("Cada dispositivo de Energía que esté en el árbol toma como «aguas arriba» el nodo con kWh más cercano por encima.")
                }
                Section {
                    Button { ruta.append(agregarRaiz("tablero")) } label: { Label("Tablero nuevo", systemImage: "square.grid.3x3.topleft.filled") }
                    Button { ruta.append(agregarRaiz("empalme")) } label: { Label("Empalme nuevo", systemImage: "bolt.horizontal.circle") }
                    if semilla != nil {
                        Button(role: .destructive) { confirmarSemilla = true } label: { Label("Volver al diseño original", systemImage: "arrow.counterclockwise") }
                    }
                }
                Section("Jerarquía") {
                    ForEach(filtradas, id: \.0.id) { n, nivel in
                        NavigationLink(value: n.id) { FilaArbol(n: n, nivel: nivel, a: a) }
                            .swipeActions {
                                Button(role: .destructive) { a.borrar(n.id) } label: { Label("Borrar", systemImage: "trash") }
                                Button { mover = n.id } label: { Label("Mover", systemImage: "arrow.turn.down.right") }.tint(.blue)
                            }
                            .contextMenu {
                                Button { mover = n.id } label: { Label("Mover a otro circuito o tablero…", systemImage: "arrow.turn.down.right") }
                                Button { a.correr(n.id, -1) } label: { Label("Subir", systemImage: "arrow.up") }
                                Button { a.correr(n.id, 1) } label: { Label("Bajar", systemImage: "arrow.down") }
                                Button { ruta.append(agregarHijo(de: n)) } label: { Label("Agregar dentro", systemImage: "plus") }
                                Button(role: .destructive) { a.borrar(n.id) } label: { Label("Borrar", systemImage: "trash") }
                            }
                    }
                }
                let sueltos = a.nodos.filter { $0.esDin && a.ubicacion($0.id) == nil }
                if !sueltos.isEmpty {
                    Section("Módulos sin riel") {
                        ForEach(sueltos) { n in NavigationLink(value: n.id) { FilaArbol(n: n, nivel: 0, a: a) } }
                    }
                }
            }
            .searchable(text: $busqueda, prompt: "Buscar")
            .task {   // abrir directo en el nodo pedido (desde «Editar» de su ficha), ya montada la pila
                guard !inicio.isEmpty, ruta.isEmpty else { return }
                try? await Task.sleep(for: .milliseconds(350))
                ruta = inicio
            }
            .navigationTitle("Editar tableros")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in NodoEditor(id: id, a: $a, ruta: $ruta) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() }.disabled(guardando) }
                ToolbarItem(placement: .confirmationAction) {
                    if guardando { ProgressView() } else { Button("Guardar") { Task { await guardar() } }.bold().disabled(a == original) }
                }
                ToolbarItem(placement: .principal) {
                    if a != original, ProcessInfo.processInfo.environment["HOGAR_DET"] != nil {
                        Text(Self.diferencia(a, original)).font(.caption2).lineLimit(2)
                    }
                }
            }
            .sheet(item: Binding(get: { mover.map { TableroVista.NodoSel(id: $0) } }, set: { mover = $0?.id })) { s in
                PadreElegir(a: a, id: s.id) { p in a.mover(s.id, aPadre: p) }
            }
            .confirmationDialog("¿Volver al diseño original (tablero.json)? Se pierde lo editado al guardar.", isPresented: $confirmarSemilla, titleVisibility: .visible) {
                Button("Volver al original", role: .destructive) { if let s = semilla { a = s } }
            }
            .alert("Guardado", isPresented: .init(get: { resultado != nil }, set: { if !$0 { resultado = nil; cerrar() } })) {
                Button("Listo") { resultado = nil; cerrar() }
            } message: { Text(resultado ?? "") }
            .alert("No se pudo guardar", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    /// DEBUG: primer nodo que difiere
    static func diferencia(_ x: ArbolT, _ y: ArbolT) -> String {
        if x.nodos.count != y.nodos.count { return "cantidad \(x.nodos.count)≠\(y.nodos.count)" }
        for (p, q) in zip(x.nodos, y.nodos) where p != q { return "\(p.id): \(String(describing: p).prefix(60)) / \(String(describing: q).prefix(60))" }
        return "v"
    }

    private var filtradas: [(NodoT, Int)] {
        let todo = a.recorrido()
        guard !busqueda.isEmpty else { return todo }
        return todo.filter { $0.0.n.localizedCaseInsensitiveContains(busqueda) || ($0.0.num ?? "") == busqueda }.map { ($0.0, 0) }
    }

    private func agregarRaiz(_ t: String) -> String {
        let n = NodoT(id: ArbolT.idNuevo(), p: t == "empalme" ? nil : a.raices.first?.id, t: t,
                      n: t == "empalme" ? "Empalme" : "Tablero nuevo", rieles: t == "tablero" ? [.init(n: "Riel 1", m: [])] : nil)
        a.agregar(n)
        return n.id
    }

    private func agregarHijo(de p: NodoT) -> String {
        NodoEditor.agregarHijo(de: p, en: &a)
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        do {
            let r = try await casa.guardarTableros(a, sincronizarEnergia: energia)
            await alGuardar(a)
            resultado = r
        } catch {
            self.error = "\(error.localizedDescription). Revisa la conexión y que tu usuario sea administrador."
        }
    }
}

private struct FilaArbol: View {
    @Environment(Casa.self) private var casa
    let n: NodoT
    let nivel: Int
    let a: ArbolT
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: ArbolT.iconoTipo[n.t] ?? "circle").font(.caption).foregroundStyle(TableroVista.color(n.t) == .clear ? .secondary : TableroVista.color(n.t))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    if let r = n.num { Text(r).font(.caption2.weight(.bold).monospaced()).foregroundStyle(.secondary) }
                    Text(n.n).font(.subheadline).lineLimit(1)
                }
                Text([ArbolT.nombreTipo[n.t], n.cal, n.ws.isEmpty ? nil : "\(n.ws.count) medidor\(n.ws.count == 1 ? "" : "es")",
                      n.ha == true ? "Energía HA" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.leading, CGFloat(min(nivel, 7)) * 12)
    }
}

/// Ficha editable de un nodo
struct NodoEditor: View {
    @Environment(Casa.self) private var casa
    let id: String
    @Binding var a: ArbolT
    @Binding var ruta: [String]
    @State private var elegirW = false
    @State private var elegirKwh = false
    @State private var elegirPadre = false

    private var n: Binding<NodoT> {
        Binding(get: { a.nodo(id) ?? NodoT(id: id, t: "equipo", n: "") }, set: { a.set($0) })
    }
    private func texto(_ k: WritableKeyPath<NodoT, String?>) -> Binding<String> {
        Binding(get: { n.wrappedValue[keyPath: k] ?? "" }, set: { var x = n.wrappedValue; x[keyPath: k] = $0.isEmpty ? nil : $0; n.wrappedValue = x })
    }
    private func marca(_ k: WritableKeyPath<NodoT, Bool?>) -> Binding<Bool> {
        Binding(get: { n.wrappedValue[keyPath: k] == true }, set: { var x = n.wrappedValue; x[keyPath: k] = $0 ? true : nil; n.wrappedValue = x })
    }

    var body: some View {
        if let nodo = a.nodo(id) {
            Form {
                Section {
                    TextField("Nombre", text: n.n)
                    if ["tablero", "empalme"].contains(nodo.t) { TextField("Subtítulo", text: texto(\.sub)) }
                    Picker("Tipo", selection: n.t) {
                        ForEach(["empalme", "tablero"] + ArbolT.din + ["equipo", "grupo"], id: \.self) { Text(ArbolT.nombreTipo[$0] ?? $0).tag($0) }
                    }
                }
                Section {
                    Button { elegirPadre = true } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Conectado a").font(.caption).foregroundStyle(.secondary)
                                Text([a.nodo(nodo.p)?.num, a.nodo(nodo.p)?.n].compactMap { $0 }.joined(separator: " · ").ifEmpty("— (raíz)"))
                            }
                            Spacer()
                            Text("Mover…").foregroundStyle(Color.accentColor)
                        }
                    }
                    .foregroundStyle(.primary)
                    HStack {
                        Button { a.correr(id, -1) } label: { Label("Subir", systemImage: "arrow.up") }.buttonStyle(.bordered)
                        Button { a.correr(id, 1) } label: { Label("Bajar", systemImage: "arrow.down") }.buttonStyle(.bordered)
                        Spacer()
                        Text("orden entre hermanos").font(.caption).foregroundStyle(.secondary)
                    }
                } header: { Text("Alimentado desde") } footer: {
                    Text("Si cambiaste un equipo de circuito en el tablero, «Mover…» y elige el circuito nuevo. Después «Guardar».")
                }
                if nodo.esDin { seccionModulo(nodo) }
                if nodo.t == "tablero" { seccionRieles(nodo) }
                seccionMedicion(nodo)
                Section("Notas") {
                    TextField("Medidor previsto", text: texto(\.plan))
                    TextField("Nota", text: texto(\.nota), axis: .vertical)
                    if nodo.esDin {
                        TextField("Contactor que lo corta (K1…)", text: texto(\.corte))
                        Toggle("Nunca se corta", isOn: marca(\.nunca))
                        Toggle("Vacante", isOn: marca(\.vacante))
                    }
                }
                let hs = a.hijos(id)
                Section("Debajo (\(hs.count))") {
                    ForEach(hs) { h in
                        NavigationLink(value: h.id) { Label(h.n, systemImage: ArbolT.iconoTipo[h.t] ?? "circle") }
                    }
                    Button { ruta.append(Self.agregarHijo(de: nodo, en: &a)) } label: { Label("Agregar dentro", systemImage: "plus") }
                }
                Section {
                    Button(role: .destructive) {
                        a.borrar(id)
                        if !ruta.isEmpty { ruta.removeLast() }
                    } label: { Label("Borrar (lo de debajo sube un nivel)", systemImage: "trash") }
                }
            }
            .navigationTitle(nodo.n.isEmpty ? "Nodo" : nodo.n)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $elegirW) {
                EntidadElegir(titulo: "Sensor de potencia (W)", clase: .potencia) { e in
                    var x = n.wrappedValue
                    x.w = (x.w ?? []) + [e]
                    if x.kwhs.isEmpty, let k = Self.sugerirKwh(e, casa: casa) { x.kwh = [k] }
                    n.wrappedValue = x
                }
            }
            .sheet(isPresented: $elegirKwh) {
                EntidadElegir(titulo: "Sensor de energía (kWh)", clase: .energia) { e in
                    var x = n.wrappedValue; x.kwh = (x.kwh ?? []) + [e]; n.wrappedValue = x
                }
            }
            .sheet(isPresented: $elegirPadre) {
                PadreElegir(a: a, id: id) { p in a.mover(id, aPadre: p) }
            }
        }
    }

    // MARK: secciones

    @ViewBuilder private func seccionModulo(_ nodo: NodoT) -> some View {
        Section("Módulo") {
            TextField("Protección (C16, DX³ 40 A 30 mA…)", text: texto(\.cal))
            TextField("Número en el tablero", text: texto(\.num))
            Stepper("Ancho: \(nodo.ancho) módulo\(nodo.ancho == 1 ? "" : "s")", value: Binding(get: { nodo.ancho }, set: { var x = nodo; x.a = $0; n.wrappedValue = x }), in: 1...12)
            let ub = a.ubicacion(id)
            let tablero = ub.flatMap { a.nodo($0.tablero) } ?? a.tableroDe(id)
            if let t = tablero {
                let rs = t.rieles ?? []
                Picker("Riel de «\(t.n)»", selection: Binding(get: { ub?.riel ?? -1 }, set: { r in
                    if r < 0 { a.quitarDeRieles(id) } else { a.ubicar(id, tablero: t.id, riel: r, pos: nil) }
                })) {
                    Text("Sin riel").tag(-1)
                    ForEach(Array(rs.enumerated()), id: \.offset) { i, r in Text(r.n).tag(i) }
                }
                if let ub {
                    let total = rs[ub.riel].m.count
                    HStack {
                        Button { a.ubicar(id, tablero: t.id, riel: ub.riel, pos: ub.pos - 1) } label: { Image(systemName: "arrow.left") }
                            .buttonStyle(.bordered).disabled(ub.pos == 0)
                        Spacer()
                        Text("Posición \(ub.pos + 1) de \(total)").monospacedDigit()
                        Spacer()
                        Button { a.ubicar(id, tablero: t.id, riel: ub.riel, pos: ub.pos + 1) } label: { Image(systemName: "arrow.right") }
                            .buttonStyle(.bordered).disabled(ub.pos >= total - 1)
                    }
                    MiniRiel(a: a, tablero: t, riel: ub.riel, marcado: id)
                }
            } else {
                Text("Cuélgalo de un tablero (o de algo dentro de uno) para ubicarlo en un riel.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func seccionRieles(_ nodo: NodoT) -> some View {
        Section("Rieles") {
            ForEach(Array((nodo.rieles ?? []).enumerated()), id: \.offset) { i, r in
                HStack {
                    TextField("Riel", text: Binding(get: { r.n }, set: { var x = nodo; x.rieles?[i].n = $0; n.wrappedValue = x }))
                    Text("\(r.m.count) módulos").font(.caption).foregroundStyle(.secondary)
                    if r.m.isEmpty {
                        Button(role: .destructive) { var x = nodo; x.rieles?.remove(at: i); n.wrappedValue = x } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
            }
            Button { var x = nodo; x.rieles = (x.rieles ?? []) + [.init(n: "Riel \((x.rieles?.count ?? 0) + 1)", m: [])]; n.wrappedValue = x } label: {
                Label("Agregar riel", systemImage: "plus")
            }
        }
    }

    @ViewBuilder private func seccionMedicion(_ nodo: NodoT) -> some View {
        Section {
            ForEach(nodo.ws, id: \.self) { e in
                LabeledContent(casa.e(e)?.attrs["friendly_name"] as? String ?? e, value: casa.e(e).map { NodoHoja.valorTexto($0) } ?? "—")
            }
            .onDelete { idx in var x = nodo; x.w?.remove(atOffsets: idx); if x.w?.isEmpty == true { x.w = nil }; n.wrappedValue = x }
            Button { elegirW = true } label: { Label("Agregar sensor de potencia (W)", systemImage: "plus") }
            ForEach(nodo.kwhs, id: \.self) { e in
                LabeledContent(casa.e(e)?.attrs["friendly_name"] as? String ?? e, value: "kWh")
            }
            .onDelete { idx in var x = nodo; x.kwh?.remove(atOffsets: idx); if x.kwh?.isEmpty == true { x.kwh = nil }; n.wrappedValue = x }
            Button { elegirKwh = true } label: { Label("Agregar sensor de energía (kWh)", systemImage: "plus") }
            Toggle("Agregar a Energía de HA", isOn: marca(\.ha)).disabled(nodo.kwhs.isEmpty)
        } header: { Text("Medición") } footer: {
            Text(nodo.t == "grupo" ? "Un grupo no suma en la app: solo ordena Energía de HA (sumas o estimaciones que ya están en otros nodos)."
                 : "Con medidor, el nodo muestra lo que marca y lo «sin identificar»; sin medidor, la suma de lo medido debajo. Desliza para quitar.")
        }
    }

    // MARK: utilidades

    static func agregarHijo(de p: NodoT, en a: inout ArbolT) -> String {
        let t: String = switch p.t {
        case "empalme": "tablero"
        case "tablero", "dif", "gen", "rele": "mcb"
        default: "equipo"
        }
        let n = NodoT(id: ArbolT.idNuevo(), p: p.id, t: t, n: t == "tablero" ? "Tablero nuevo" : t == "mcb" ? "Circuito nuevo" : "Equipo nuevo",
                      cal: t == "mcb" ? "C16" : nil, rieles: t == "tablero" ? [.init(n: "Riel 1", m: [])] : nil)
        let ultimo = a.descendientes(p.id).last?.id ?? p.id
        a.agregar(n, despuesDe: ultimo)
        if n.esDin, let tb = (p.t == "tablero" ? p : a.tableroDe(p.id)) {
            // junto a su padre en el riel, o al final del primer riel
            if let ub = a.ubicacion(p.id) {
                let hermanos = a.hijos(p.id).compactMap { a.ubicacion($0.id) }.filter { $0.riel == ub.riel }.map(\.pos)
                a.ubicar(n.id, tablero: tb.id, riel: ub.riel, pos: (hermanos.max() ?? ub.pos) + 1)
            } else {
                a.ubicar(n.id, tablero: tb.id, riel: 0, pos: nil)
            }
        }
        return n.id
    }

    @MainActor static func sugerirKwh(_ w: String, casa: Casa) -> String? {
        let cands = [w.replacingOccurrences(of: "_power", with: "_energy"),
                     w.replacingOccurrences(of: "_power", with: "_total_active_energy"),
                     w.replacingOccurrences(of: "_power", with: "_total_energy"),
                     w.replacingOccurrences(of: "_potencia", with: "_energia"),
                     w + "_energia"]
        return cands.first { $0 != w && casa.e($0) != nil } ?? EntidadElegir.cache[casa.sitio.id]?.first { cands.contains($0.id) && $0.id != w }?.id
    }
}

/// Un riel en chico con el módulo marcado (para ver la posición al moverlo)
private struct MiniRiel: View {
    let a: ArbolT
    let tablero: NodoT
    let riel: Int
    let marcado: String
    var body: some View {
        let ms = (tablero.rieles?[riel].m ?? []).compactMap { a.nodo($0) }
        let total = max(1, ms.reduce(0) { $0 + $1.ancho })
        GeometryReader { g in
            HStack(spacing: 1) {
                ForEach(ms) { m in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(m.id == marcado ? Color.hogar("amber") : TableroVista.color(m.t).opacity(m.t == "libre" ? 0 : 0.35))
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.secondary.opacity(0.3), lineWidth: 0.5))
                        .overlay(Text(m.num ?? "").font(.system(size: 7, weight: .bold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.5))
                        .frame(width: max(1, (g.size.width - CGFloat(ms.count)) * CGFloat(m.ancho) / CGFloat(total)))
                }
            }
        }
        .frame(height: 26)
    }
}

/// Elegir de qué cuelga un nodo (no puede ser él mismo ni algo que cuelga de él)
private struct PadreElegir: View {
    @Environment(\.dismiss) private var cerrar
    let a: ArbolT
    let id: String
    let elegido: (String?) -> Void
    @State private var busqueda = ""
    var body: some View {
        let prohibidos = Set(a.descendientes(id).map(\.id) + [id])
        let filas = a.recorrido().filter { !prohibidos.contains($0.0.id) && $0.0.t != "libre" }
            .filter { busqueda.isEmpty || $0.0.n.localizedCaseInsensitiveContains(busqueda) }
        NavigationStack {
            List {
                Button("— Ninguno (raíz)") { elegido(nil); cerrar() }
                ForEach(filas, id: \.0.id) { n, nivel in
                    Button { elegido(n.id); cerrar() } label: { FilaArbolSimple(n: n, nivel: busqueda.isEmpty ? nivel : 0, actual: a.nodo(id)?.p == n.id) }
                        .foregroundStyle(.primary)
                }
            }
            .searchable(text: $busqueda)
            .navigationTitle("Conectado a").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } } }
        }
        .hojaOpaca()
    }
}

private struct FilaArbolSimple: View {
    let n: NodoT
    let nivel: Int
    let actual: Bool
    var body: some View {
        HStack {
            Image(systemName: ArbolT.iconoTipo[n.t] ?? "circle").font(.caption).foregroundStyle(.secondary).frame(width: 18)
            if let r = n.num { Text(r).font(.caption2.weight(.bold).monospaced()).foregroundStyle(.secondary) }
            Text(n.n).lineLimit(1)
            Spacer()
            if actual { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
        }
        .padding(.leading, CGFloat(min(nivel, 7)) * 12)
    }
}

/// Elegir un sensor de HA por clase (potencia en W / energía en kWh)
struct EntidadElegir: View {
    enum Clase { case potencia, energia }
    struct Item: Identifiable, Hashable { let id, nombre, valor: String; let unidad: String }
    @MainActor static var cache: [String: [Item]] = [:]   // por sitio

    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let titulo: String
    let clase: Clase
    let elegido: (String) -> Void
    @State private var items: [Item] = []
    @State private var busqueda = ""

    var body: some View {
        let unidades: Set<String> = clase == .potencia ? ["W", "kW"] : ["kWh", "Wh", "MWh"]
        let lista = items.filter { unidades.contains($0.unidad) }
            .filter { busqueda.isEmpty || $0.nombre.localizedCaseInsensitiveContains(busqueda) || $0.id.localizedCaseInsensitiveContains(busqueda) }
        NavigationStack {
            List(lista) { i in
                Button { elegido(i.id); cerrar() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text(i.nombre).lineLimit(1); Spacer(); Text(i.valor + " " + i.unidad).monospacedDigit().foregroundStyle(.secondary) }
                        Text(i.id).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .foregroundStyle(.primary)
            }
            .overlay { if items.isEmpty { ProgressView() } }
            .searchable(text: $busqueda, prompt: "Nombre o entity_id")
            .navigationTitle(titulo).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } } }
        }
        .hojaOpaca()
        .task {
            if let c = EntidadElegir.cache[casa.sitio.id] { items = c; return }
            guard let es = try? await casa.comando(["type": "get_states"]) as? [[String: Any]] else { return }
            let r: [Item] = es.compactMap { s in
                guard let id = s["entity_id"] as? String, id.hasPrefix("sensor."),
                      let at = s["attributes"] as? [String: Any], let u = at["unit_of_measurement"] as? String else { return nil }
                return Item(id: id, nombre: at["friendly_name"] as? String ?? id, valor: s["state"] as? String ?? "", unidad: u)
            }
            .sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
            EntidadElegir.cache[casa.sitio.id] = r
            items = r
        }
    }
}
