import Charts
import SwiftUI

/// Consumo de una pieza (0.26, 2026-11-07; reemplaza el pop-up web `#sensor.hogar_potencia_<pieza>` dibujado tal cual —
/// pedido del dueño: «se desaprovecha la pantalla, textos cortados y de distintos tamaños, nombres repetidos»).
///   arriba    W ahora · kWh hoy · % de la casa
///   Hoy       dona + lista de equipos (kWh de hoy de su contador)
///   Ahora     dona + lista (W en vivo)
///   Historial potencia 24 h + kWh por día (14 d)
///   Casa      todas las piezas por kWh de hoy (la actual destacada; tocar = su consumo)
/// Equipos = medidores de potencia (W) de las áreas de la pieza (mismos `areas`/`excluir` del pop-up web), luces juntas
/// en «Luces» (se despliega), y lo que el total tiene y los medidores no, «Sin medidor».
struct ConsumoPiezaView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let hash: String
    @State private var pestana = "hoy"
    @State private var equipos: [Equipo] = []
    @State private var hoy: [String: Double] = [:]          // id de energía → kWh de hoy
    @State private var luzAbierta = false
    @State private var dias: [Casa.Punto] = []

    struct Equipo: Identifiable {
        let id: String           // clave (id del medidor, o «luces»)
        let nombre: String
        let icono: String
        let color: Color
        let potencias: [String]
        let energias: [String]
        var hijos: [Equipo] = []
    }

    private var slug: String { String(hash.dropFirst("#sensor.hogar_potencia_".count)) }
    private var pieza: Manifiesto.Pieza? { casa.manifiesto?.piezas.first { Self.slug($0.nombre) == slug } }
    private var idPotencia: String { "sensor.hogar_potencia_\(slug)" }
    private var idHoy: String { "sensor.hogar_energia_hoy_\(slug)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                resumen
                Picker("", selection: $pestana) {
                    Text("Hoy").tag("hoy"); Text("Ahora").tag("ahora"); Text("Historial").tag("historial"); Text("Casa").tag("casa")
                }
                .pickerStyle(.segmented)
                switch pestana {
                case "ahora": reparto(enVivo: true)
                case "historial": historial
                case "casa": ConsumoCasaLista(actual: slug)
                default: reparto(enVivo: false)
                }
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Consumo · \(pieza?.nombre ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        .task {   // equipos y kWh de hoy: cada 5 s el primer medio minuto (los estados llegan de a poco), luego cada minuto
            var i = 0
            while !Task.isCancelled {
                await cargar()
                try? await Task.sleep(for: .seconds(i < 6 ? 5 : 60))
                i += 1
            }
        }
    }

    // MARK: arriba: tres cifras

    private var resumen: some View {
        let w = casa.e(idPotencia)?.numero
        let k = casa.e(idHoy)?.numero
        let casaK = casa.e("sensor.hogar_casa_kwh_hoy")?.numero
        let pct = (k != nil && (casaK ?? 0) > 0) ? k! / casaK! * 100 : nil
        return HStack(spacing: 10) {
            cifra("Ahora", Fmt.watts(w), "mdi:flash", .hogar("amber")) { nav.entidad = idPotencia }
            cifra("Hoy", Fmt.kwh(k), "mdi:calendar-today", .hogar("blue")) { nav.entidad = idHoy }
            cifra("De la casa", pct.map { "\(Fmt.num($0)) %" } ?? "–", "mdi:home-percent-outline", .hogar("green")) { pestana = "casa" }
        }
    }

    private func cifra(_ t: String, _ v: String, _ i: String, _ c: Color, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            VStack(alignment: .leading, spacing: 6) {
                Icono(nombre: i, tam: 18).foregroundStyle(c)
                Text(v).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(t).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.tocable)
    }

    // MARK: Hoy / Ahora

    private struct Parte: Identifiable { let id: String; let eq: Equipo?; let v: Double }

    private func valor(_ e: Equipo, enVivo: Bool) -> Double {
        enVivo ? e.potencias.reduce(0) { $0 + max(0, casa.e($1)?.numero ?? 0) }
               : e.energias.reduce(0) { $0 + (hoy[$1] ?? 0) }
    }

    private func partes(enVivo: Bool) -> (lista: [Parte], total: Double) {
        let total = (enVivo ? casa.e(idPotencia)?.numero : casa.e(idHoy)?.numero) ?? 0
        var l = equipos.map { Parte(id: $0.id, eq: $0, v: valor($0, enVivo: enVivo)) }.filter { $0.v > 0 }
        l.sort { $0.v > $1.v }
        let suma = l.reduce(0) { $0 + $1.v }
        let base = max(total, suma)
        if base - suma > base * 0.02 { l.append(Parte(id: "sin", eq: nil, v: base - suma)) }
        return (l, base)
    }

    @ViewBuilder private func reparto(enVivo: Bool) -> some View {
        let (lista, total) = partes(enVivo: enVivo)
        let texto = { (v: Double) in enVivo ? Fmt.watts(v) : Fmt.kwh(v) }
        VStack(spacing: 0) {
            if lista.isEmpty {
                Text(equipos.isEmpty ? "Buscando medidores…" : (enVivo ? "Nada consumiendo ahora" : "Sin consumo medido hoy"))
                    .font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 40)
            } else {
                Chart(lista) { p in
                    SectorMark(angle: .value("v", p.v), innerRadius: .ratio(0.66), angularInset: 1.5)
                        .cornerRadius(4)
                        .foregroundStyle(p.eq?.color ?? Color.gray.opacity(0.5))
                }
                .chartLegend(.hidden)
                .frame(height: 210)
                .overlay {
                    VStack(spacing: 2) {
                        Text(texto(total)).font(.title2.weight(.semibold)).monospacedDigit()
                        Text(enVivo ? "ahora" : "hoy").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 16)
                Divider()
                ForEach(lista) { p in
                    fila(p, total: total, texto: texto, enVivo: enVivo)
                    if p.eq?.id == "luces", luzAbierta, let hijos = p.eq?.hijos {
                        ForEach(hijos.map { Parte(id: $0.id, eq: $0, v: valor($0, enVivo: enVivo)) }.sorted { $0.v > $1.v }) { h in
                            fila(h, total: total, texto: texto, enVivo: enVivo, sangria: true)
                        }
                    }
                    if p.id != lista.last?.id { Divider().padding(.leading, 60) }
                }
            }
        }
        .padding(.horizontal, 14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func fila(_ p: Parte, total: Double, texto: (Double) -> String, enVivo: Bool, sangria: Bool = false) -> some View {
        let color = p.eq?.color ?? .gray
        let frac = total > 0 ? p.v / total : 0
        return Button {
            guard let e = p.eq else { return }
            if e.id == "luces" { withAnimation(.snappy) { luzAbierta.toggle() }; return }
            nav.entidad = enVivo ? e.potencias.first : (e.energias.first ?? e.potencias.first)
        } label: {
            HStack(spacing: 12) {
                Icono(nombre: p.eq?.icono ?? "mdi:help-circle-outline", tam: sangria ? 16 : 20)
                    .foregroundStyle(color)
                    .frame(width: sangria ? 30 : 36, height: sangria ? 30 : 36)
                    .background(color.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(p.eq?.nombre ?? "Sin medidor").font(sangria ? .subheadline : .body).lineLimit(1)
                        if let eq = p.eq, (eq.potencias + eq.energias).contains(where: { $0.contains("estimad") }) {
                            Text("estimado").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 2).background(Color.secondary.opacity(0.14), in: Capsule())
                        }
                        if p.eq?.id == "luces" {
                            Image(systemName: luzAbierta ? "chevron.up" : "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 8)
                        Text(texto(p.v)).font((sangria ? Font.subheadline : .body).weight(.semibold)).monospacedDigit()
                    }
                    HStack(spacing: 8) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.secondary.opacity(0.12))
                                Capsule().fill(color).frame(width: max(3, g.size.width * frac))
                            }
                        }
                        .frame(height: 5)
                        Text("\(Fmt.num(frac * 100)) %").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.leading, sangria ? 24 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.tocable)
    }

    // MARK: Historial

    private var historial: some View {
        VStack(spacing: 16) {
            GraficoSensor(titulo: "Potencia · 24 h", entidad: idPotencia, unidad: "W", color: .hogar("amber"), desdeCero: true)
            Tarjeta {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("kWh por día · 14 días").font(.subheadline.weight(.semibold))
                        Spacer()
                        if !dias.isEmpty {
                            Text("prom. \(Fmt.kwh(dias.reduce(0) { $0 + $1.v } / Double(dias.count)))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Chart(dias) { d in
                        BarMark(x: .value("día", d.t, unit: .day), y: .value("kWh", d.v))
                            .foregroundStyle(Color.hogar("blue").gradient).cornerRadius(4)
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day, count: 3)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                    .frame(height: 180)
                }
            }
            .task {
                let desde = Calendar.current.date(byAdding: .day, value: -13, to: Calendar.current.startOfDay(for: .now))!
                dias = await casa.estadisticas(["sensor.hogar_energia_\(slug)"], desde: desde, periodo: "day", tipo: "change")
                    .first?.value.map { Casa.Punto(t: $0.t, v: max(0, $0.v)) } ?? []
            }
        }
    }

    // MARK: datos

    private func cargar() async {
        await casa.suscribirExtra([idPotencia, idHoy, "sensor.hogar_casa_kwh_hoy", "sensor.hogar_casa_ahora"])
        // al abrir la app directo aquí (o recién conectada) el pop-up y el registro pueden no estar todavía
        var areas = Set<String>(), excluir = Set<String>(), cands: [String] = []
        for _ in 0..<20 {
            await casa.cargarRegistro()
            let pop = casa.popups[hash] ?? [:]
            areas = Set(Self.buscar(pop, "areas") ?? [])
            excluir = Set(Self.buscar(pop, "excluir") ?? [])
            cands = casa.registro.keys.filter {
                $0.hasPrefix("sensor.") && !$0.hasPrefix("sensor.hogar_") && $0 != "sensor.wallbox_wallbox_ich_charging_power"
                    && !excluir.contains($0) && casa.area($0).map(areas.contains) == true
            }
            if !cands.isEmpty { break }
            try? await Task.sleep(for: .milliseconds(500))
        }
        await casa.suscribirExtra(Array(cands))
        // los estados recién suscritos llegan después: esperarlos (hasta ~6 s) antes de armar la lista
        for _ in 0..<12 where cands.contains(where: { casa.e($0) == nil }) { try? await Task.sleep(for: .milliseconds(500)) }
        let pot = cands.compactMap { casa.e($0) }.filter { $0.texto("device_class") == "power" && $0.unidad == "W" }
        let quitar = Self.palabras(pieza: pieza, areas: areas, casa: casa)
        var luces: [Equipo] = [], otros: [Equipo] = []
        for e in pot {
            let eq = Equipo(id: e.id, nombre: Self.nombre(e, quitar: quitar), icono: icono(e), color: .gray,
                            potencias: [e.id], energias: energia(e.id).map { [$0] } ?? [])
            if HogarFichasNodo.esLuz(e) { luces.append(eq) } else { otros.append(eq) }
        }
        var l = otros
        if !luces.isEmpty {
            l.append(Equipo(id: "luces", nombre: "Luces", icono: "mdi:lightbulb-group", color: .gray,
                            potencias: luces.flatMap(\.potencias), energias: luces.flatMap(\.energias), hijos: luces))
        }
        // color fijo por equipo (el mismo en Hoy y Ahora): luces ámbar, el resto de la paleta por nombre
        let paleta: [Color] = [.hogar("purple"), .hogar("blue"), .hogar("teal"), .hogar("#FF375F"), .hogar("green"),
                               .hogar("#5E5CE6"), .hogar("orange"), .hogar("#64D2FF"), .hogar("#BF5AF2")]
        let orden = l.filter { $0.id != "luces" }.map(\.id).sorted()
        equipos = l.map { e in
            var c = e
            c = Equipo(id: e.id, nombre: e.nombre, icono: e.icono,
                       color: e.id == "luces" ? .hogar("amber") : paleta[(orden.firstIndex(of: e.id) ?? 0) % paleta.count],
                       potencias: e.potencias, energias: e.energias,
                       hijos: e.hijos.map { Equipo(id: $0.id, nombre: $0.nombre, icono: $0.icono, color: .hogar("amber"),
                                                   potencias: $0.potencias, energias: $0.energias) })
            return c
        }
        await leerHoy()
    }

    private func leerHoy() async {
        let ids = equipos.flatMap { $0.energias + $0.hijos.flatMap(\.energias) }
        guard !ids.isEmpty else { return }
        hoy = await casa.cambioDeHoy(Array(Set(ids)))
    }

    /// Sensor de energía de un medidor (mismos candidatos que el web).
    private func energia(_ pid: String) -> String? {
        let existe = { (id: String) in casa.registro[id] != nil || casa.e(id) != nil }
        var c: [String] = []
        if let a = casa.e(pid)?.texto("energy_sensor_entity_id") { c.append(a) }
        if let r = pid.firstRange(of: #/_power(?=_|$)/#) {
            for x in ["_energy", "_total_energy", "_total_active_energy"] { c.append(pid.replacingCharacters(in: r, with: x)) }
        }
        return c.first(where: existe)
    }

    /// Ícono del equipo: el de la entidad principal de su dispositivo (A/C, TV, purificador…), el de la fuente de
    /// Powercalc, o el propio.
    private func icono(_ e: Entidad) -> String {
        if let i = e.texto("icon"), i != "mdi:flash", i != "mdi:lightning-bolt" { return i }
        if let s = e.texto("source_entity") { return casa.icono(s) }
        if let d = casa.registro[e.id]?.dispositivo {
            let dominios = ["climate", "media_player", "fan", "humidifier", "vacuum", "light", "switch"]
            for dom in dominios {
                if let par = casa.registro.first(where: { $0.value.dispositivo == d && $0.key.hasPrefix(dom + ".") }) {
                    return casa.icono(par.key)
                }
            }
        }
        return "mdi:power-plug-outline"
    }

    // MARK: utilidades

    static func slug(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es")).lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    static func buscar(_ x: Any, _ clave: String) -> [String]? {
        if let d = x as? [String: Any] {
            if let v = d[clave] as? [Any] { return v.map { "\($0)" } }
            for v in d.values { if let r = buscar(v, clave) { return r } }
        } else if let a = x as? [Any] {
            for v in a { if let r = buscar(v, clave) { return r } }
        }
        return nil
    }

    /// Lo que sobra en los nombres dentro de su propia pieza: el nombre de la pieza y de sus áreas.
    static func palabras(pieza: Manifiesto.Pieza?, areas: Set<String>, casa: Casa) -> [String] {
        var l = casa.areasHA.filter { areas.contains($0.id) }.map(\.nombre)
        if let p = pieza { l += [p.nombre, p.nombreCorto, p.titulo] }
        return Array(Set(l + l.flatMap { $0.split(separator: " ").map(String.init) }.filter { $0.count > 3 }))
            .sorted { $0.count > $1.count }
    }

    /// «Aire acondicionado Master» → «Aire acondicionado»; «Purificador Dormitorio Air Purifier» → «Purificador»;
    /// «Extractor Extractor» → «Extractor»; «Samsung The Frame 43» → «The Frame 43».
    static func nombre(_ e: Entidad, quitar: [String]) -> String {
        let base = HogarFichasNodo.limpiar(e.nombre)
        var n = base
            .replacingOccurrences(of: #"(?i)\s*air purifier\b"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)^samsung\s+"#, with: "", options: .regularExpression)
            // «… potencia estimada» / «… energía estimada» (The Frame, 2026-11-14): el nombre limpio y la etiqueta «estimado» aparte
            .replacingOccurrences(of: #"(?i)\s+(potencia|energ[ií]a)\s+estimad[ao]\b"#, with: "", options: .regularExpression)
        for q in quitar where !q.isEmpty {
            let r = n.replacingOccurrences(of: "(?i)\\b" + NSRegularExpression.escapedPattern(for: q) + "\\b", with: " ",
                                           options: .regularExpression)
            if !r.trimmingCharacters(in: .whitespaces).isEmpty { n = r }
        }
        var vistas = Set<String>(), out: [String] = []
        for p in n.split(separator: " ").map(String.init) where vistas.insert(p.lowercased()).inserted { out.append(p) }
        let r = out.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        // lo que queda es solo un pedazo del nombre de la pieza («Home Office» → «Home», 2026-11-07): no dice qué equipo es
        let dePieza = Set(quitar.flatMap { $0.lowercased().split(separator: " ").map(String.init) })
        let soloPieza = !out.isEmpty && out.allSatisfy { dePieza.contains($0.lowercased()) }
        let final = r.isEmpty || soloPieza ? (e.texto("source_entity") == nil ? "Enchufe" : base) : r
        return final.prefix(1).uppercased() + final.dropFirst()
    }
}

/// Todas las piezas por kWh de hoy (pestaña Casa): barra, % y la actual destacada; tocar = consumo de esa pieza.
struct ConsumoCasaLista: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let actual: String

    var body: some View {
        let piezas = (casa.manifiesto?.piezas ?? []).map { p -> (Manifiesto.Pieza, String, Double) in
            let s = ConsumoPiezaView.slug(p.nombre)
            return (p, s, casa.e("sensor.hogar_energia_hoy_\(s)")?.numero ?? 0)
        }
        .filter { $0.2 > 0 }.sorted { $0.2 > $1.2 }
        let casaK = casa.e("sensor.hogar_casa_kwh_hoy")?.numero ?? piezas.reduce(0) { $0 + $1.2 }
        VStack(spacing: 0) {
            ForEach(piezas, id: \.1) { p, s, v in
                let es = s == actual
                let frac = casaK > 0 ? v / casaK : 0
                Button {
                    if !es { nav.ruta.append(.popup("#sensor.hogar_potencia_\(s)")) }
                } label: {
                    HStack(spacing: 12) {
                        Icono(nombre: p.icono, tam: 20).foregroundStyle(es ? Color.accentColor : .secondary)
                            .frame(width: 36, height: 36)
                            .background((es ? Color.accentColor : .secondary).opacity(0.13), in: Circle())
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(p.nombre).font(.body.weight(es ? .semibold : .regular)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(Fmt.kwh(v)).font(.body.weight(.semibold)).monospacedDigit()
                            }
                            HStack(spacing: 8) {
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.secondary.opacity(0.12))
                                        Capsule().fill(es ? Color.accentColor : .hogar("blue").opacity(0.55))
                                            .frame(width: max(3, g.size.width * frac))
                                    }
                                }
                                .frame(height: 5)
                                Text("\(Fmt.num(frac * 100)) %").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                    .frame(width: 38, alignment: .trailing)
                            }
                        }
                        if !es { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
                if s != piezas.last?.1 { Divider().padding(.leading, 48) }
            }
        }
        .padding(.horizontal, 14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task {
            await casa.suscribirExtra((casa.manifiesto?.piezas ?? []).map { "sensor.hogar_energia_hoy_\(ConsumoPiezaView.slug($0.nombre))" }
                                      + ["sensor.hogar_casa_kwh_hoy"])
        }
    }
}
