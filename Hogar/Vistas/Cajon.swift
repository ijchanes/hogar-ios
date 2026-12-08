import SwiftUI

/// Cajón inferior personalizable (2026-10-30, pedido del dueño: «la posibilidad de customizar en la app el orden y qué
/// elementos van en el drawer de abajo»). Cada persona elige, por sitio, qué destinos van en la fila 1 (siempre visible,
/// máx. 5), en la fila 2 (al deslizar, máx. 4), en «Más» y cuáles oculta del todo (no aparecen en ninguna parte).
/// Se guarda en el teléfono y en HA (`PrefsUsuario`): sigue a la persona, no al teléfono.
struct PrefsCajon: Codable, Equatable {
    var fila1: [String] = []
    var fila2: [String] = []
    var mas: [String] = []
    var ocultos: [String] = []
}

@MainActor @Observable
final class Cajon {
    static let shared = Cajon()
    static let maxFila1 = 5
    static let maxFila2 = 4
    /// nil = sin elegir todavía: valen los de `porDefecto` (distintos para quien no es administrador)
    private(set) var prefs: PrefsCajon?
    private var sitio = ""

    func cargar(_ s: String) {
        guard s != sitio else { return }
        sitio = s
        prefs = UserDefaults.standard.data(forKey: "cajon.\(s)").flatMap { try? JSONDecoder().decode(PrefsCajon.self, from: $0) }
    }

    func guardar(_ p: PrefsCajon?, subir: Bool = true) {
        prefs = p
        if let p, let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "cajon.\(sitio)") }
        else { UserDefaults.standard.removeObject(forKey: "cajon.\(sitio)") }
        if subir { PrefsUsuario.subirLuego() }
    }

    /// Todo destino posible en este sitio: los nativos y las vistas del modelo (vistas.json) que no son subvistas.
    /// Una vista nueva del modelo aparece sola en «Más», sin recompilar.
    static func catalogo(_ casa: Casa) -> [Destino] {
        let v = casa.vistas
        var out = [Destino(id: "inicio", nombre: "Inicio", icono: "mdi:home-variant"),
                   Destino(id: "habitaciones", nombre: "Piezas", icono: "mdi:floor-plan"),
                   Destino(id: "luces", nombre: "Luces", icono: "mdi:lightbulb-group"),
                   Destino(id: "energia", nombre: "Energía", icono: "mdi:lightning-bolt"),
                   Destino(id: "homelab", nombre: "Homelab", icono: "mdi:server"),
                   Destino(id: "seguridad", nombre: "Seguridad", icono: "mdi:shield-home"),
                   Destino(id: "clima", nombre: "Clima", icono: "mdi:home-thermometer-outline")]
        if casa.auto != nil || casa.esAdmin { out.append(Destino(id: "auto", nombre: "Auto", icono: AnillosAudi.nombre)) }
        if casa.manifiesto?.ahora?.wallbox != nil { out.append(Destino(id: "wallbox", nombre: "Wallbox", icono: "mdi:ev-station")) }
        out += [Destino(id: "camaras", nombre: "Cámaras", icono: "mdi:cctv"),
                Destino(id: "noc", nombre: "NOC", icono: "mdi:server-network"),
                Destino(id: "energia-plus", nombre: "Energía · Total", icono: "mdi:lightning-bolt-circle"),
                Destino(id: "musica", nombre: "Música", icono: "mdi:speaker"),
                Destino(id: "actividad", nombre: "Actividad", icono: "mdi:timeline-clock-outline"),
                Destino(id: "resumen", nombre: "Insights", icono: "mdi:chart-box-outline"),   // 1.60.3: los «insights», fuera del Inicio; 1.64.0: se llama así (el dueño la buscaba por ese nombre)
                Destino(id: "movimiento", nombre: "Movimiento", icono: "mdi:motion-sensor"),
                Destino(id: "baterias", nombre: "Baterías", icono: "mdi:battery-50"),
                Destino(id: "docker", nombre: "Docker", icono: "mdi:docker"),
                Destino(id: "homelab-nas", nombre: "ORICO", icono: "mdi:nas"),
                Destino(id: "homelab-ms01", nombre: "MS-01", icono: "mdi:server"),
                Destino(id: "homelab-haos", nombre: "Home Assistant", icono: "mdi:home-assistant")]
        // vistas del web que este sitio no tiene (Marbella: sin NAS ni Docker)
        out = out.filter { !Pestanas.esWeb($0.id) || v[$0.id] != nil }
        let ids = Set(out.map(\.id))
        for (k, x) in v.sorted(by: { $0.key < $1.key }) where !ids.contains(k) && !subvistas.contains(k) {
            out.append(Destino(id: k, nombre: x["titulo"] as? String ?? k, icono: x["icono"] as? String ?? "mdi:view-dashboard"))
        }
        return out
    }

    /// vistas del modelo que la app ya muestra dentro de otra (pestañas, Clima, Energía…): no son destinos
    static let subvistas: Set<String> = ["inicio", "habitaciones", "energia", "seguridad", "aire", "clima-extra",
                                         "homelab-discos", "homelab-invitados", "homelab-red", "homelab-gabinete",
                                         "homelab-ms01-discos", "homelab-ms01-invitados", "homelab-ms01-red", "homelab-ms01-gabinete",
                                         "homelab-energia", "energia-plus-wallbox", "energia-plus-infra"]

    /// Menú original del dueño (2026-10-23). Para quien no es administrador, sin Homelab ni NOC a la vista (quedan en
    /// «Más» y cada una decide).
    static func porDefecto(_ casa: Casa) -> PrefsCajon {
        let tieneAuto = casa.auto != nil || casa.esAdmin
        let tieneWallbox = casa.manifiesto?.ahora?.wallbox != nil
        let tercero = tieneAuto ? "auto" : tieneWallbox ? "wallbox" : "camaras"
        if casa.esAdmin {
            if casa.sitio.id == "marbella" {
                return PrefsCajon(fila1: ["inicio", "habitaciones", "luces", "energia", tieneAuto ? "auto" : "seguridad"],
                                  fila2: [tieneAuto ? "seguridad" : "camaras", "clima", tieneWallbox ? "wallbox" : "camaras", "actividad"])
            }
            return PrefsCajon(fila1: ["inicio", "habitaciones", "luces", "energia", "homelab"],
                              fila2: ["seguridad", "clima", tercero, "noc"])
        }
        return PrefsCajon(fila1: ["inicio", "habitaciones", "luces", "energia", "seguridad"],
                          fila2: ["clima", tercero, tercero == "camaras" ? "actividad" : "camaras", "musica"])
    }

    /// Lo que se dibuja: lo elegido (o el valor por defecto) contra el catálogo de hoy; lo nuevo va a «Más».
    func efectivo(_ casa: Casa) -> (fila1: [Destino], fila2: [Destino], mas: [Destino]) {
        let cat = Self.catalogo(casa)
        let porId = Dictionary(cat.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let p = prefs ?? Self.porDefecto(casa)
        let ocultos = Set(p.ocultos)
        var usados = Set<String>()
        func tomar(_ ids: [String], max: Int) -> [Destino] {
            var r: [Destino] = []
            for id in ids where r.count < max && !ocultos.contains(id) && !usados.contains(id) {
                if let d = porId[id] { r.append(d); usados.insert(id) }
            }
            return r
        }
        var f1 = tomar(p.fila1, max: Self.maxFila1)
        if f1.isEmpty, let i = porId["inicio"] { f1 = [i]; usados.insert("inicio") }   // nunca un cajón vacío
        // si en la fila 1 sobra espacio (ej. Marbella sin Homelab) y Auto no está usado ni oculto, Auto entra a fila 1
        if f1.count < Self.maxFila1, let a = porId["auto"], !usados.contains("auto"), !ocultos.contains("auto") {
            f1.append(a); usados.insert("auto")
        }
        let f2 = tomar(p.fila2, max: Self.maxFila2)
        let mas = tomar(p.mas + cat.map(\.id), max: .max)
        return (f1, f2, mas)
    }
}

/// Ajustes → Menú: una sola lista que se arrastra, con separadores fijos entre fila 1, fila 2, «Más» y ocultos.
struct EditarCajonView: View {
    @Environment(Casa.self) private var casa
    @State private var filas: [Fila] = []

    enum Fila: Identifiable, Equatable {
        case destino(Destino)
        case corte(String, String)       // id, título
        var id: String {
            switch self {
            case .destino(let d): return d.id
            case .corte(let id, _): return "§" + id
            }
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(filas) { f in
                    switch f {
                    case .destino(let d):
                        HStack(spacing: 12) {
                            Icono(nombre: d.icono, tam: 20).frame(width: 28)
                            Text(d.nombre)
                        }
                    case .corte(_, let t):
                        Text(t).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                            .moveDisabled(true)
                    }
                }
                .onMove { desde, hasta in
                    filas.move(fromOffsets: desde, toOffset: hasta)
                    if filas.first?.id.hasPrefix("§") == true || !cortesEnOrden { filas = construir(prefsActuales) }   // un corte no puede quedar arriba ni cambiar de orden
                    guardar()
                }
            } header: {
                Text("Fila 1 (siempre visible, máx. \(Cajon.maxFila1))")
            } footer: {
                NotaInfo(texto: "Arrastra para ordenar o mover entre filas. Lo que sobre de una fila pasa a la siguiente. "
                     + "Lo que está en «Ocultos» no aparece en ninguna parte de la app.")
            }
            Section {
                Button("Restablecer menú") { Cajon.shared.guardar(nil); filas = construir(nil) }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Menú")
        .onAppear { filas = construir(Cajon.shared.prefs) }
    }

    private var cortesEnOrden: Bool {
        filas.compactMap { if case .corte(let id, _) = $0 { return id } else { return nil } } == ["f2", "mas", "ocultos"]
    }

    private var prefsActuales: PrefsCajon? { Cajon.shared.prefs }

    private func construir(_ p: PrefsCajon?) -> [Fila] {
        let e = Cajon.shared.efectivo(casa)
        let cat = Dictionary(Cajon.catalogo(casa).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let ocultos = (p?.ocultos ?? []).compactMap { cat[$0] }
        return e.fila1.map(Fila.destino) + [.corte("f2", "Fila 2 (al deslizar, máx. \(Cajon.maxFila2))")]
            + e.fila2.map(Fila.destino) + [.corte("mas", "En «Más»")]
            + e.mas.map(Fila.destino) + [.corte("ocultos", "Ocultos")] + ocultos.map(Fila.destino)
    }

    /// La lista → PrefsCajon, con los topes: lo que sobra de la fila 1 baja a la 2 y lo que sobra de la 2, a «Más».
    private func guardar() {
        var grupos: [[String]] = [[]]
        for f in filas {
            switch f {
            case .destino(let d): grupos[grupos.count - 1].append(d.id)
            case .corte: grupos.append([])
            }
        }
        while grupos.count < 4 { grupos.append([]) }
        var f1 = grupos[0], f2 = grupos[1], mas = grupos[2]
        if f1.count > Cajon.maxFila1 { f2.insert(contentsOf: f1[Cajon.maxFila1...], at: 0); f1 = Array(f1.prefix(Cajon.maxFila1)) }
        if f2.count > Cajon.maxFila2 { mas.insert(contentsOf: f2[Cajon.maxFila2...], at: 0); f2 = Array(f2.prefix(Cajon.maxFila2)) }
        var ocultos = grupos[3]
        if f1.isEmpty {   // nunca un cajón vacío: Inicio vuelve a la fila 1 desde donde esté
            f1 = ["inicio"]
            for i in ["inicio"] { f2.removeAll { $0 == i }; mas.removeAll { $0 == i }; ocultos.removeAll { $0 == i } }
        }
        Cajon.shared.guardar(PrefsCajon(fila1: f1, fila2: f2, mas: mas, ocultos: ocultos))
        filas = construir(Cajon.shared.prefs)
    }
}

/// Preferencias de la persona en HA (`frontend/set_user_data`, clave «hogar_app»): el cajón y lo de Personalizar.
/// Cada HA guarda las de su sitio. Al conectarse se bajan (si no hay nada en HA, se suben las del teléfono).
@MainActor enum PrefsUsuario {
    static let clave = "hogar_app"
    static weak var casa: Casa?
    private static var envio: Task<Void, Never>?

    static func bajar(_ c: Casa) async {
        casa = c
        guard let v = await c.datoUsuario(clave) as? [String: Any] else { await subir(); return }
        if let x = v["cajon"], let d = try? JSONSerialization.data(withJSONObject: x),
           let p = try? JSONDecoder().decode(PrefsCajon.self, from: d) { Cajon.shared.guardar(p, subir: false) }
        if let x = v["diseno"], let d = try? JSONSerialization.data(withJSONObject: x),
           let p = try? JSONDecoder().decode([String: PrefsVista].self, from: d) { Diseno.shared.importar(p) }
    }

    /// junta los cambios seguidos (arrastrar varias filas) en un solo envío
    static func subirLuego() {
        envio?.cancel()
        envio = Task { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { await subir() } }
    }

    static func subir() async {
        guard let c = casa else { return }
        var v: [String: Any] = [:]
        if let p = Cajon.shared.prefs, let d = try? JSONEncoder().encode(p), let o = try? JSONSerialization.jsonObject(with: d) { v["cajon"] = o }
        if let d = try? JSONEncoder().encode(Diseno.shared.prefs), let o = try? JSONSerialization.jsonObject(with: d) { v["diseno"] = o }
        await c.guardarDatoUsuario(clave, v)
    }
}
