import SwiftUI

/// Personalización de las vistas (2026-10-22, pedido del dueño): en cada vista se pueden reordenar, ocultar y volver a
/// agregar secciones —también traer secciones de otras vistas— y reordenar u ocultar los tiles de cada grupo. Se guarda
/// por sitio y por vista en el dispositivo (UserDefaults «diseno.<sitio>») y, desde 2026-10-30, también en HA por persona
/// (`PrefsUsuario`, junto con el cajón). El orden de las piezas va a HA.
struct PrefsVista: Codable, Equatable {
    var orden: [String] = []                       // ids de sección en el orden elegido (las nuevas van al final)
    var ocultas: [String] = []
    var extra: [String] = []                       // «vista|sección» traídas de otras vistas
    var tiles: [String: [String]] = [:]            // grupo → ids de tile en orden
    var tilesOcultos: [String: [String]] = [:]
}

@MainActor @Observable
final class Diseno {
    static let shared = Diseno()
    private(set) var prefs: [String: PrefsVista] = [:]
    private var sitio = ""

    func cargar(_ s: String) {
        guard s != sitio else { return }
        sitio = s
        let d = UserDefaults.standard.data(forKey: "diseno.\(s)")
        prefs = d.flatMap { try? JSONDecoder().decode([String: PrefsVista].self, from: $0) } ?? [:]
    }

    func de(_ vista: String) -> PrefsVista { prefs[vista] ?? PrefsVista() }

    func guardar(_ vista: String, _ p: PrefsVista) {
        prefs[vista] = p
        if let d = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(d, forKey: "diseno.\(sitio)") }
        PrefsUsuario.subirLuego()
    }

    /// Lo que la persona tiene guardado en HA reemplaza lo del teléfono (PrefsUsuario.bajar).
    func importar(_ p: [String: PrefsVista]) {
        prefs = p
        if let d = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(d, forKey: "diseno.\(sitio)") }
    }

    func restablecer(_ vista: String) { guardar(vista, PrefsVista()) }
}

/// Una sección reordenable de una vista: lo que el usuario mueve, oculta o trae de otra vista.
struct Unidad: Identifiable {
    let id: String
    let titulo: String
    let nodos: [Nodo]
}

enum Unidades {
    /// Secciones de una vista del web. Si la vista es una sola sección con «secciones» adentro (hogar-secciones),
    /// la unidad es cada subsección (lo que se ve como bloque).
    static func de(_ v: Nodo) -> [Unidad] {
        var out: [Unidad] = []
        for (i, s) in v.ns("secciones").enumerated() {
            let c = s.ns("c")
            if c.count == 1, c[0].s("t") == "secciones" {
                for (j, x) in c[0].ns("s").enumerated() { out.append(unidad(x.ns("c"), sugerido: x.s("id") ?? "\(i).\(j)", titulo: x.s("titulo"))) }
            } else {
                out.append(unidad(c, sugerido: "\(i)", titulo: nil))
            }
        }
        // ids únicos aunque dos secciones tengan el mismo título
        var vistos: [String: Int] = [:]
        return out.map { u in
            let n = vistos[u.id, default: 0]
            vistos[u.id] = n + 1
            return n == 0 ? u : Unidad(id: "\(u.id)~\(n)", titulo: u.titulo, nodos: u.nodos)
        }
    }

    private static func unidad(_ nodos: [Nodo], sugerido: String, titulo: String?) -> Unidad {
        let t = titulo ?? primero(nodos) { $0.s("t") == "cab" ? $0.s("x") : nil }
            ?? primero(nodos) { $0.s("t") == "graf" ? $0.s("x") : nil }
            ?? primero(nodos) { $0.s("t") == "hf" ? $0.s("titulo") : nil }
            ?? primero(nodos) { $0.s("t") == "ficha" ? $0.s("s") : nil }
        let titulo = (t?.isEmpty == false ? t : nil) ?? "Sección \(sugerido)"
        return Unidad(id: "s:" + titulo, titulo: titulo, nodos: nodos)
    }

    static func primero(_ x: Any, _ f: (Nodo) -> String?) -> String? {
        if let d = x as? Nodo {
            if let r = f(d), !r.isEmpty {
                if !r.contains("{") { return r }
                // plantilla: el texto fijo antes de ella («UPS {{ … }} %» → «UPS»)
                let fijo = r.components(separatedBy: "{").first?.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) ?? ""
                if fijo.count >= 2 { return fijo }
            }
            for k in ["c", "s", "tabs", "g"] { if let r = primero(d[k] as Any, f) { return r } }
        } else if let a = x as? [Any] {
            for v in a { if let r = primero(v, f) { return r } }
        }
        return nil
    }

    /// Aplica orden, ocultas y extras. `catalogo` resuelve «vista|sección» de otras vistas.
    static func ordenar(_ base: [Unidad], _ p: PrefsVista, catalogo: (String) -> Unidad?) -> [Unidad] {
        var todas = base + p.extra.compactMap { k in catalogo(k).map { Unidad(id: "x:" + k, titulo: $0.titulo, nodos: $0.nodos) } }
        let pos = Dictionary(uniqueKeysWithValues: p.orden.enumerated().map { ($1, $0) })
        // un bloque que el usuario aún no ordenó (p. ej. «auto_edge», 2026-11-13) queda justo detrás del que lo precede en el orden base
        var clave: [String: Double] = [:]
        var previo = -1.0
        for u in todas { if let q = pos[u.id] { previo = Double(q) } else { previo += 0.001 }; clave[u.id] = previo }
        todas = todas.sorted { (clave[$0.id] ?? 0) < (clave[$1.id] ?? 0) }
        return todas.filter { !p.ocultas.contains($0.id) }
    }

    // MARK: tiles de cada grupo (grillas), identificados por el orden en que aparecen en la sección

    static func idTile(_ n: Nodo, _ i: Int) -> String {
        n.s("e") ?? n.s("p") ?? n.s("x") ?? n.s("n") ?? "\(n.s("t") ?? "?")#\(i)"
    }

    @MainActor static func nombreTile(_ n: Nodo, casa: Casa) -> String {
        if let x = n.s("n"), !x.isEmpty { return x }
        if let p = n.s("p"), !p.contains("{") { return p }
        if let e = n.s("e"), let ent = casa.e(e) { return ent.nombre }
        if let s = n.s("s"), !s.isEmpty, !s.contains("{") { return s }
        return n.s("e") ?? n.s("t") ?? "Tile"
    }

    /// Grillas de una sección, en orden: (clave, título del encabezado anterior, hijos).
    static func grillas(_ nodos: [Nodo], unidad: String) -> [(clave: String, titulo: String, hijos: [Nodo])] {
        var out: [(String, String, [Nodo])] = []
        var ultimoTitulo = ""
        func walk(_ ns: [Nodo]) {
            for n in ns {
                if n.s("t") == "cab", let x = n.s("x") { ultimoTitulo = x }
                if n.s("t") == "grid" { out.append(("\(unidad)#g\(out.count)", ultimoTitulo, n.ns("c"))) }
                else { walk(n.ns("c")) }
            }
        }
        walk(nodos)
        return out
    }

    /// Los nodos de una sección con sus grillas reordenadas / filtradas según las preferencias.
    static func conTiles(_ nodos: [Nodo], unidad: String, _ p: PrefsVista) -> [Nodo] {
        guard !p.tiles.isEmpty || !p.tilesOcultos.isEmpty else { return nodos }
        var k = 0
        func walk(_ ns: [Nodo]) -> [Nodo] {
            ns.map { n in
                var x = n
                if n.s("t") == "grid" {
                    let clave = "\(unidad)#g\(k)"
                    k += 1
                    let hijos = n.ns("c")
                    let ids = hijos.enumerated().map { idTile($1, $0) }
                    let pos = Dictionary((p.tiles[clave] ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
                    let ocultos = Set(p.tilesOcultos[clave] ?? [])
                    x["c"] = zip(ids, hijos).enumerated()
                        .sorted { (pos[$0.element.0] ?? 10_000 + $0.offset) < (pos[$1.element.0] ?? 10_000 + $1.offset) }
                        .map(\.element).filter { !ocultos.contains($0.0) }.map(\.1)
                } else if n["c"] != nil {
                    x["c"] = walk(n.ns("c"))
                }
                return x
            }
        }
        return walk(nodos)
    }
}

/// Hoja «Personalizar»: secciones (arrastrar para ordenar, ojo para ocultar), agregar desde otras vistas y, dentro de
/// cada sección, los tiles de sus grupos.
struct PersonalizarView: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let vista: String
    let titulo: String
    let base: [Unidad]                 // secciones propias de la vista (sin ordenar)
    var permiteTiles = true
    @State private var p = PrefsVista()
    @State private var agregar = false

    var body: some View {
        let todas = Unidades.ordenar(base, PrefsVista(orden: p.orden, ocultas: [], extra: p.extra), catalogo: Self.catalogo(casa))
        NavigationStack {
            List {
                Section {
                    ForEach(todas) { u in
                        HStack {
                            Button { alternar(u.id) } label: {
                                Image(systemName: p.ocultas.contains(u.id) ? "eye.slash" : "eye")
                                    .foregroundStyle(p.ocultas.contains(u.id) ? Color.secondary : Color.accentColor)
                            }
                            .buttonStyle(.tocable)
                            if permiteTiles, !Unidades.grillas(u.nodos, unidad: u.id).isEmpty {
                                NavigationLink {
                                    TilesView(unidad: u, p: $p)
                                } label: { textoUnidad(u) }
                            } else {
                                textoUnidad(u)
                            }
                        }
                    }
                    .onMove { de, a in
                        var ids = todas.map(\.id)
                        ids.move(fromOffsets: de, toOffset: a)
                        p.orden = ids
                    }
                    .onDelete { idx in
                        for i in idx {
                            let id = todas[i].id
                            if id.hasPrefix("x:") { p.extra.removeAll { "x:" + $0 == id } } else if !p.ocultas.contains(id) { p.ocultas.append(id) }
                        }
                    }
                } header: {
                    Text("Secciones")
                } footer: {
                    NotaInfo(texto: "Arrastra para ordenar · el ojo oculta o muestra · desliza para quitar. Toca una sección para ordenar u ocultar sus ítems.")
                }
                if !permiteTiles || vista != "habitaciones" {
                    Section {
                        Button { agregar = true } label: { Label("Agregar sección de otra vista", systemImage: "plus.circle") }
                        Button("Restablecer esta vista", role: .destructive) { p = PrefsVista() }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Personalizar · \(titulo)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { Diseno.shared.guardar(vista, p); cerrar() }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
            }
            .sheet(isPresented: $agregar) { AgregarSeccion(vista: vista) { k in if !p.extra.contains(k) { p.extra.append(k) } } }
        }
        .onAppear { p = Diseno.shared.de(vista) }
    }

    private func textoUnidad(_ u: Unidad) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(u.titulo).foregroundStyle(p.ocultas.contains(u.id) ? .secondary : .primary)
            if u.id.hasPrefix("x:") {
                Text("De «\(casa.vistas[String(u.id.dropFirst(2).split(separator: "|").first ?? "")]?.s("titulo") ?? "otra vista")»")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func alternar(_ id: String) {
        if let i = p.ocultas.firstIndex(of: id) { p.ocultas.remove(at: i) } else { p.ocultas.append(id) }
    }

    /// «vista|sección» → la sección de esa vista del web
    static func catalogo(_ casa: Casa) -> (String) -> Unidad? {
        { k in
            let partes = k.split(separator: "|", maxSplits: 1).map(String.init)
            guard partes.count == 2, let v = casa.vistas[partes[0]] else { return nil }
            return Unidades.de(v).first { $0.id == partes[1] }
        }
    }
}

/// Tiles de los grupos de una sección: arrastrar para ordenar, ojo para ocultar.
struct TilesView: View {
    @Environment(Casa.self) private var casa
    let unidad: Unidad
    @Binding var p: PrefsVista

    var body: some View {
        List {
            ForEach(Unidades.grillas(unidad.nodos, unidad: unidad.id), id: \.clave) { g in
                let ids = g.hijos.enumerated().map { Unidades.idTile($1, $0) }
                let nombres = Dictionary(zip(ids, g.hijos.map { Unidades.nombreTile($0, casa: casa) }), uniquingKeysWith: { a, _ in a })
                let pos = Dictionary((p.tiles[g.clave] ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
                let orden = ids.enumerated().sorted { (pos[$0.element] ?? 10_000 + $0.offset) < (pos[$1.element] ?? 10_000 + $1.offset) }.map(\.element)
                Section(g.titulo.isEmpty ? "Grupo" : g.titulo) {
                    ForEach(orden, id: \.self) { id in
                        let oculto = (p.tilesOcultos[g.clave] ?? []).contains(id)
                        HStack {
                            Button {
                                var o = p.tilesOcultos[g.clave] ?? []
                                if let i = o.firstIndex(of: id) { o.remove(at: i) } else { o.append(id) }
                                p.tilesOcultos[g.clave] = o
                            } label: { Image(systemName: oculto ? "eye.slash" : "eye").foregroundStyle(oculto ? Color.secondary : Color.accentColor) }
                            .buttonStyle(.tocable)
                            Text(nombres[id] ?? id).foregroundStyle(oculto ? .secondary : .primary)
                        }
                    }
                    .onMove { de, a in
                        var o = orden
                        o.move(fromOffsets: de, toOffset: a)
                        p.tiles[g.clave] = o
                    }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(unidad.titulo)
    }
}

/// Elegir una sección de cualquier otra vista para traerla a esta.
struct AgregarSeccion: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let vista: String
    let elegir: (String) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(casa.vistas.keys.sorted().filter { $0 != vista && $0 != "clima-extra" }, id: \.self) { k in
                    let v = casa.vistas[k]!
                    Section(v.s("titulo") ?? k) {
                        ForEach(Unidades.de(v)) { u in
                            Button { elegir("\(k)|\(u.id)"); cerrar() } label: { Text(u.titulo) }
                        }
                    }
                }
            }
            .navigationTitle("Agregar sección")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cerrar") { cerrar() } }
        }
    }
}

/// Orden de las piezas: se guarda en HA (input_number.hogar_orden_*, el mismo que usa el Hogar web), así queda igual
/// en la app y en el web, en todos los teléfonos.
struct OrdenPiezas: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    @State private var piezas: [Manifiesto.Pieza] = []
    @State private var secciones: [String] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(secciones, id: \.self) { s in Text(HabitacionesView.nombresSeccion[s] ?? s) }
                        .onMove { secciones.move(fromOffsets: $0, toOffset: $1) }
                } header: { Text("Secciones") } footer: { Text("Se guarda para tu usuario.") }
                Section {
                    ForEach(piezas) { p in
                        Label { Text(p.titulo) } icon: { Icono(nombre: p.icono, tam: 18) }
                    }
                    .onMove { piezas.move(fromOffsets: $0, toOffset: $1) }
                } header: { Text("Piezas") } footer: {
                    NotaInfo(texto: "El orden de las piezas se guarda en Home Assistant: cambia también en el Hogar web y en los demás teléfonos.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Ordenar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        var pv = Diseno.shared.de("habitaciones"); pv.orden = secciones
                        if pv != Diseno.shared.de("habitaciones") { Diseno.shared.guardar("habitaciones", pv) }
                        for (i, p) in piezas.enumerated() {
                            guard let o = p.orden, let e = casa.e(o) else { continue }
                            let v = Double(i + 1)
                            if e.numero != v { casa.servicio("input_number", "set_value", entidad: o, datos: ["value": min(v, e.num("max") ?? v)]) }
                        }
                        cerrar()
                    }
                }
            }
        }
        .onAppear { piezas = casa.piezasOrdenadas; secciones = HabitacionesView.secciones(Diseno.shared.de("habitaciones")) }
    }
}
