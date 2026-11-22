import SwiftUI
import Charts

/// custom:hogar-fichas del web en nativo. Los valores salen de la entidad («entidad») o del JS de la tarjeta
/// («js» + «lib»), que la app ejecuta en el motor JS con el mismo `hass` del navegador.
struct HogarFichasNodo: View {
    @Environment(Casa.self) private var casa
    @Environment(\.pestanaId) private var pestana
    let n: Nodo
    // resultados del JS ya convertidos (2026-10-22: guardar el NSArray crudo y convertirlo en cada redibujo —con puntos de
    // id nuevo cada vez— congelaba la pestaña Total + Wallbox en el iPhone)
    @State private var valores: [Int: Resultado] = [:]
    @State private var total: Double?

    enum Resultado: Equatable {
        case numero(Double?)
        case serie([Casa.Punto], ultimo: Double?)
        var valor: Double? { switch self { case .numero(let v): return v; case .serie(_, let u): return u } }
        var puntos: [Casa.Punto] { if case .serie(let p, _) = self { return p }; return [] }
        static func de(_ r: Any?) -> Resultado {
            let s = MotorJS.serie(r)
            return s.isEmpty ? .numero(MotorJS.numero(r)) : .serie(s, ultimo: MotorJS.numero(r))
        }
    }
    @State private var dinamicas: [Nodo]?   // dona por «areas» (consumo de una pieza)

    var body: some View {
        Group {
            switch n.s("modo") ?? "fichas" {
            case "barras": barras
            case "dona": dona
            case "columnas": columnas
            case "flujo": FlujoEnergia(n: n)
            case "estado": estado
            case "unifi": UnifiNodo(n: n)
            case "discos": DiscosNodo(n: n)
            case "tareas": TareasNodo(n: n)
            default: fichasKPI
            }
        }
        .task(id: n.s("titulo") ?? "") { await refrescar() }
    }

    private var fichas: [Nodo] { n["areas"] != nil ? (dinamicas ?? []) : n.ns("fichas") }

    private func valor(_ i: Int) -> Double? {
        let f = fichas[i]
        if let e = f.s("entidad") { return casa.e(e)?.numero }
        if let v = f.d("valor") { return v }
        if let (e, div) = Self.simple(f.s("js")) { return casa.e(e)?.numero.map { $0 / div } }   // en vivo, sin JS
        return valores[i]?.valor
    }

    /// Los JS más comunes del web solo leen un estado: «hass.states['X']?.state … parseFloat» (÷1000 a veces).
    static func simple(_ js: String?) -> (String, Double)? {
        guard let js, js.count < 160, !js.contains("await"), !js.contains("_ST") else { return nil }
        let rx = #/^\s*(?:const x = hass\.states\['([^']+)'\]\?\.state; return parseFloat\(x\);|return parseFloat\(hass\.states\['([^']+)'\]\?\.state\)(?: / (\d+))?;)\s*$/#
        guard let m = js.firstMatch(of: rx) else { return nil }
        let e = String(m.1 ?? m.2 ?? "")
        return e.isEmpty ? nil : (e, m.3.flatMap { Double($0) } ?? 1)
    }

    /// Re-evalúa los JS cada «actualizar» segundos (como el web).
    private func refrescar() async {
        // los JS que consultan estadísticas (await, _ST, _COMBO) cada 60 s como mínimo: cada consulta trae miles de filas
        let pesados = fichas.contains { ($0.s("js").flatMap { casa.motor.resolver($0) } ?? "").contains("await") }
            || (n.n("total")?.s("js").flatMap { casa.motor.resolver($0) } ?? "").contains("await")
        let cada = max(pesados || n.s("clase") == "energy" ? 60 : 10, n.d("actualizar") ?? 30)
        var primera = true
        var reintentos = 0
        // 2026-11-22: los JS leen `hass.states[...]` de entidades que ninguna vista suscribe (Infra · «Ahora» quedaba en 0 W):
        // suscribir las que nombran antes de evaluar
        let fuentes = (fichas.compactMap { $0.s("js") } + [n.n("total")?.s("js")].compactMap { $0 }).compactMap { casa.motor.resolver($0) }
        let nombradas = Set(fuentes.flatMap { $0.matches(of: #/sensor\.[a-z0-9_]+/#).map { String($0.output) } })
        if !nombradas.isEmpty { await casa.suscribirExtra(Array(nombradas)) }
        repeat {
            // pestaña oculta o app en segundo plano: no calcular (la primera vez sí, para no mostrar vacío)
            if !primera && !Actividad.shared.activa(pestana) {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                continue
            }
            primera = false
            var faltan = false
            if n["areas"] != nil {   // estados de los medidores recién suscritos: reintentar pronto, pocas veces
                faltan = await porAreas() && reintentos < 3
                reintentos += 1
            }
            for (i, f) in fichas.enumerated() where f.s("js") != nil && Self.simple(f.s("js")) == nil {
                let r = Resultado.de(await casa.motor.evaluar(lib: n.s("lib"), js: f.s("js")))
                if valores[i] != r { valores[i] = r }   // sin cambios: no redibujar
                if r.valor == nil && r.puntos.isEmpty { faltan = true }
            }
            if let t = n.n("total"), t.s("js") != nil {
                let v = MotorJS.numero(await casa.motor.evaluar(lib: n.s("lib"), js: t.s("js")))
                if total != v { total = v }
                if v == nil { faltan = true }
            }
            // recién conectado los estados pueden no haber llegado: reintentar pronto
            try? await Task.sleep(nanoseconds: UInt64((faltan ? 3 : cada) * 1e9))
        } while !Task.isCancelled
    }

    /// `_porAreas()` del web: los medidores de potencia (W) de las áreas de la pieza, con las luces sumadas en «Luces»;
    /// con `clase: energy`, el kWh de hoy del sensor de energía de cada medidor. Devuelve true si faltan estados.
    private func porAreas() async -> Bool {
        await casa.cargarRegistro()
        let areas = Set((n["areas"] as? [String]) ?? [])
        let excluir = Set(((n["excluir"] as? [Any]) ?? []).map { "\($0)" })   // enchufe del aire exterior, potencias Samsung crudas
        let cands = casa.registro.keys.filter {
            $0.hasPrefix("sensor.") && !$0.hasPrefix("sensor.hogar_") && $0 != "sensor.wallbox_wallbox_ich_charging_power"
                && !excluir.contains($0)
                && casa.area($0).map(areas.contains) == true
        }
        await casa.suscribirExtra(Array(cands))
        let pot = cands.compactMap { casa.e($0) }.filter { $0.texto("device_class") == "power" && $0.unidad == "W" }
        let faltan = cands.contains { casa.e($0) == nil }
        var luces: [Entidad] = [], otros: [Entidad] = []
        for e in pot { if Self.esLuz(e) { luces.append(e) } else { otros.append(e) } }
        var lista: [Nodo] = []
        if n.s("clase") == "energy" {
            let res = otros.compactMap { e in energia(e.id).map { (e, $0) } }
            let resL = luces.compactMap { energia($0.id) }
            let hoy = await casa.cambioDeHoy(Array(Set(res.map(\.1) + resL)))
            if !resL.isEmpty {
                let cada: [Nodo] = luces.compactMap { e in energia(e.id).map { ["nombre": Self.limpiar(e.nombre), "unidad": "kWh", "decimales": 3, "valor": hoy[$0] ?? 0, "abrir": $0] } }
                lista.append(["nombre": "Luces", "unidad": "kWh", "decimales": 2, "color": "#FFB300", "valor": resL.reduce(0) { $0 + (hoy[$1] ?? 0) },
                              "detalle": Self.detalleLuces(cada, "hoy")])
            }
            for (e, eid) in res {
                lista.append(["nombre": Self.limpiar(e.nombre), "unidad": "kWh", "decimales": 2, "valor": hoy[eid] ?? 0, "abrir": eid])
            }
        } else {
            if !luces.isEmpty {
                let cada: [Nodo] = luces.map { ["nombre": Self.limpiar($0.nombre), "entidad": $0.id, "unidad": "W", "decimales": 0] }
                lista.append(["nombre": "Luces", "unidad": "W", "decimales": 0, "color": "#FFB300", "valor": luces.reduce(0) { $0 + ($1.numero ?? 0) },
                              "detalle": Self.detalleLuces(cada, "ahora")])
            }
            for e in otros { lista.append(["nombre": Self.limpiar(e.nombre), "entidad": e.id, "unidad": "W", "decimales": 0]) }
        }
        dinamicas = lista
        return faltan
    }

    /// Sensor de energía de un medidor de potencia (mismos candidatos que el web).
    private func energia(_ pid: String) -> String? {
        let existe = { (id: String) in casa.registro[id] != nil || casa.e(id) != nil }
        var cands: [String] = []
        if let a = casa.e(pid)?.texto("energy_sensor_entity_id") { cands.append(a) }
        if let r = pid.firstRange(of: #/_power(?=_|$)/#) {
            for x in ["_energy", "_total_energy", "_total_active_energy"] { cands.append(pid.replacingCharacters(in: r, with: x)) }
        }
        if pid.hasSuffix("_charging_power") { cands.append(String(pid.dropLast("_charging_power".count)) + "_added_energy") }
        return cands.first(where: existe)
    }

    /// «Luces» de la dona de una pieza: al tocarla, la dona de cada luz y de ahí su gráfico (2026-10-25, pedido del dueño:
    /// el último toque siempre llega a un gráfico, nunca a una ficha sin acción).
    static func detalleLuces(_ cada: [Nodo], _ centro: String) -> Nodo {
        ["titulo": "Luces", "tabs": [["n": "Luces", "c": [["t": "hf", "modo": "dona", "titulo": "Por luz", "centro": centro, "fichas": cada] as Nodo]] as Nodo]]
    }

    static func esLuz(_ e: Entidad) -> Bool {
        if e.texto("source_domain") == "light" || (e.texto("source_entity") ?? "").hasPrefix("light.") { return true }
        return e.nombre.range(of: #"(?i)\b(luz|luces|lámpara|lampara|velador|spot|plafón|plafon)\b"#, options: .regularExpression) != nil
    }

    static func limpiar(_ n: String) -> String {
        n.replacingOccurrences(of: #"(?i)\s+(power|potencia|energy|energía|total\s+energy|active\s+energy)$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)^Sonoff\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)^Smart\s+Plug\s+Mini\s*\d*\s*"#, with: "Enchufe ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private func texto(_ v: Double?, _ f: Nodo) -> String {
        guard let v else { return "–" }
        let u = f.s("unidad") ?? ""
        let d = Int(f.d("decimales") ?? 0)
        if u == "CLP" || u == "$" { return "$\(Fmt.num(v, d))" }
        if u == "CLP/kWh" { return "$\(Fmt.num(v, d))/kWh" }
        if u == "Δ%" { return (v > 0 ? "+" : v < 0 ? "−" : "") + "\(Fmt.num(abs(v), d)) %" }   // antes «-12 Δ%»
        if u == "W" { return Fmt.watts(v) }
        return "\(Fmt.num(v, d))\(u.isEmpty ? "" : " \(u)")"
    }

    @ViewBuilder private var titulo: some View {
        if let t = n.s("titulo"), !t.isEmpty { Text(t).font(.headline).padding(.horizontal, 4) }   // 0.82: subtítulo de sección = headline
    }

    // MARK: fichas KPI

    private var fichasKPI: some View {
        let cols = max(1, Int(n.d("columnas") ?? 3))
        let compacta = n.b("compacta")
        return VStack(alignment: .leading, spacing: 8) {
            titulo
            // 0.78 (system wide): 3+ columnas → fichas horizontales 2 por fila (GrillaFichas), también las compactas
            let fila = FichaFila.activa && cols >= 2   // 0.80: también las de 2 (las de 1 van en fila a todo el ancho)
            // 0.82: la primera ficha como cifra de apertura de la pestaña (Wallbox, Infra)
            let heroe = n.b("heroe") && !fichas.isEmpty
            if heroe {
                BotonDetalle(ficha: fichas[0]) {
                    Heroe(etiqueta: fichas[0].s("nombre"), icono: fichas[0].s("icono"), color: .hogar(fichas[0].s("color")),
                          cifra: texto(valor(0), fichas[0]))
                }
            }
            let celdas = ForEach(Array(fichas.indices.dropFirst(heroe ? 1 : 0)), id: \.self) { i in
                    BotonDetalle(ficha: fichas[i]) {
                        if compacta && !fila {
                            FichaCompacta(icono: fichas[i].s("icono") ?? "mdi:flash", valor: texto(valor(i), fichas[i]),
                                          etiqueta: fichas[i].s("nombre") ?? "", color: .hogar(fichas[i].s("color")))
                        } else {
                            Ficha(icono: fichas[i].s("icono") ?? "mdi:flash", valor: texto(valor(i), fichas[i]),
                                  etiqueta: fichas[i].s("nombre") ?? "", color: .hogar(fichas[i].s("color")))
                        }
                    }
                }
            if fila {
                GrillaFichas { celdas }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: compacta ? 8 : 10), count: cols), spacing: compacta ? 8 : 10) { celdas }
                    .environment(\.fichaFila, FichaFila.activa)
            }
        }
    }

    // MARK: barras

    private var barras: some View {
        let vs = fichas.indices.map { valor($0) ?? 0 }
        let tope = max(n.d("max") ?? (vs.max() ?? 1), 0.0001)
        // «ordenar: true» (Reparto del mes de Energía+): de mayor a menor después de calcular, como el web
        let orden = n.b("ordenar") ? fichas.indices.sorted { vs[$0] > vs[$1] } : Array(fichas.indices)
        // «pct: true» (Iluminación): «valor · N %» del total de las barras, como el web
        let suma = vs.reduce(0) { $0 + max(0, $1) }
        let parte = { (i: Int) -> String in n.b("pct") && suma > 0 ? " · \(Int((max(0, vs[i]) / suma * 100).rounded())) %" : "" }
        return VStack(alignment: .leading, spacing: 8) {
            titulo
            Tarjeta {
                VStack(spacing: 12) {
                    ForEach(orden, id: \.self) { i in
                        BotonDetalle(ficha: fichas[i]) {
                            BarraValor(nombre: fichas[i].s("nombre") ?? "", texto: texto(valor(i), fichas[i]) + parte(i), fraccion: vs[i] / tope,
                                       color: .hogar(fichas[i].s("color")), icono: fichas[i].s("icono"))
                        }
                    }
                }
            }
        }
    }

    // MARK: dona

    private var dona: some View {
        var items = fichas.indices.map { (i: $0, f: fichas[$0], v: max(0, valor($0) ?? 0)) }.filter { $0.v > 0 }
        var suma = items.reduce(0) { $0 + $1.v }
        let tot = max(n.n("total").flatMap { t in t.s("entidad").flatMap { casa.e($0)?.numero } } ?? total ?? suma, suma)
        let f0 = fichas.first ?? (n["areas"] != nil ? ["unidad": n.s("clase") == "energy" ? "kWh" : "W", "decimales": 2] : [:])
        // lo que el total tiene y los medidores no = «Sin medir» (2026-11-22: antes «Sin asignar» se agregaba al final y el límite
        // de 8 filas lo dejaba fuera de la leyenda: un gris enorme sin nombre); va ordenado con el resto
        if n.n("total") != nil, tot - suma > 1e-6 {
            var f: Nodo = ["nombre": "Sin medir", "color": "#8E8E93", "unidad": f0.s("unidad") ?? "", "decimales": f0.d("decimales") ?? 0]
            if let e = n.n("total")?.s("entidad") { f["abrir"] = e }   // el gráfico del total
            items.append((i: 999, f: f, v: tot - suma))
            suma = tot
        }
        items = items.filter { tot > 0 && $0.v / tot >= 0.005 }.sorted { $0.v > $1.v }
        let color = { (x: (i: Int, f: Nodo, v: Double)) in Color.hogar(x.f.s("color") ?? GrafNodo.paleta[x.i % GrafNodo.paleta.count]) }
        // dona grande arriba y la lista completa debajo, cada fila con su barra (2026-11-22, pedido del dueño: usaba media página)
        return VStack(alignment: .leading, spacing: 8) {
            titulo
            Tarjeta {
                VStack(spacing: 14) {
                    Chart(items, id: \.i) { x in
                        SectorMark(angle: .value("v", x.v), innerRadius: .ratio(0.64), angularInset: 1.5)
                            .foregroundStyle(color(x)).cornerRadius(4)
                    }
                    .frame(width: 210, height: 210)
                    .overlay {
                        VStack(spacing: 2) {
                            Text(texto(tot, f0)).font(.title2.bold()).minimumScaleFactor(0.6).lineLimit(1)
                            Text(n.s("centro") ?? "Total").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(width: 130)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 10) {
                        ForEach(items, id: \.i) { x in
                            BotonDetalle(ficha: x.f) {
                                VStack(spacing: 4) {
                                    HStack(spacing: 8) {
                                        Circle().fill(color(x)).frame(width: 9, height: 9)
                                        Text(x.f.s("nombre") ?? "").font(.subheadline).lineLimit(1).minimumScaleFactor(0.75)
                                        Spacer(minLength: 4)
                                        Text(texto(x.v, x.f)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                        Text("\(Int((x.v / max(suma, 0.0001) * 100).rounded())) %").font(.caption).foregroundStyle(.secondary)
                                            .frame(width: 38, alignment: .trailing)
                                    }
                                    GeometryReader { g in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.gray.opacity(0.12))
                                            Capsule().fill(color(x).opacity(0.85)).frame(width: max(4, g.size.width * x.v / max(suma, 0.0001)))
                                        }
                                    }
                                    .frame(height: 5).padding(.leading, 17)
                                }
                            }
                        }
                        if items.isEmpty {
                            Text(n["areas"] != nil && dinamicas == nil ? "Calculando…" : "Sin consumo.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: columnas

    /// 15.000 → «15k», 1.250.000 → «1,3M»; con `pesos`, con «$». Para ejes (no para valores exactos).
    static func compacto(_ v: Double, pesos: Bool) -> String {
        let a = abs(v), p = pesos ? "$" : ""
        if a == 0 { return p + "0" }
        if a >= 1_000_000 { return p + Fmt.num(v / 1_000_000, 1) + "M" }
        if a >= 10_000 { return p + Fmt.num(v / 1000, 0) + "k" }
        if a >= 1_000 { return p + Fmt.num(v / 1000, 1) + "k" }
        return p + Fmt.num(v, a < 10 ? 1 : 0)
    }

    private var columnas: some View {
        let serie = fichas.count == 1 ? (valores[0]?.puntos ?? []) : []
        let unidad = fichas.first ?? [:]
        let porFicha = fichas.indices.map { (i: $0, n: fichas[$0].s("nombre") ?? "", v: valor($0) ?? 0, c: fichas[$0].s("color")) }
        let diario = n.s("etiqueta") == "dia"
        return VStack(alignment: .leading, spacing: 8) {
            titulo
            Tarjeta {
                Group {
                    if !serie.isEmpty {
                        let c = Color.hogar(unidad.s("color") ?? "#0A84FF")
                        let pesos = (unidad.s("unidad") ?? "") == "CLP"
                        Chart(serie) { p in
                            BarMark(x: .value("t", p.t, unit: diario ? .day : .month), y: .value("v", p.v), width: .fixed(diario ? 12 : 18))
                                .foregroundStyle(LinearGradient(colors: [c, c.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                                .cornerRadius(4)
                        }
                        .chartYAxis {
                            AxisMarks(values: .automatic(desiredCount: 3)) { v in
                                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                                AxisValueLabel { if let d = v.as(Double.self) { Text(Self.compacto(d, pesos: pesos)).font(.caption2).foregroundStyle(.secondary) } }
                            }
                        }
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                                AxisValueLabel {
                                    if let d = v.as(Date.self) {
                                        Text(d.formatted(diario ? .dateTime.day().month(.abbreviated) : .dateTime.month(.abbreviated)))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } else if porFicha.contains(where: { $0.v > 0 }) {
                        Chart(porFicha, id: \.i) { x in
                            BarMark(x: .value("n", x.n), y: .value("v", x.v)).foregroundStyle(Color.hogar(x.c ?? "#0A84FF")).cornerRadius(4)
                        }
                    } else if !valores.isEmpty {
                        Text(n.s("vacio") ?? "Sin datos.").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .frame(height: n.d("alto") ?? 160)
            }
        }
    }

    // MARK: estado (APs, servicios)

    private var estado: some View {
        let cols = max(1, Int(n.d("columnas") ?? 2))
        return VStack(alignment: .leading, spacing: 8) {
            titulo
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: cols), spacing: 10) {
                ForEach(fichas.indices, id: \.self) { i in
                    let f = fichas[i]
                    let st = casa.e(f.s("state"))?.estado ?? ""
                    let ok = ["connected", "online", "on", "ok"].contains(st.lowercased())
                    BotonDetalle(ficha: f) {
                        FichaEstado(nombre: f.s("nombre") ?? "", modelo: f.s("modelo"), ok: ok,
                                    clientes: casa.e(f.s("clients"))?.numero, airtime: casa.e(f.s("airtime"))?.numero)
                    }
                }
            }
        }
    }
}

/// Ficha de un AP / servicio (2026-11-18, rehecha a pedido del dueño: el «· 88% 2…» cortado en una línea era ilegible).
/// Arriba punto de estado + nombre y los clientes a la derecha; abajo el modelo; y, si el AP publica airtime de 2,4 GHz
/// (unifi_airtime_sync.py), una barra de ocupación del canal con su % — verde < 40, ámbar < 70, rojo ≥ 70.
struct FichaEstado: View {
    let nombre: String
    let modelo: String?
    let ok: Bool
    let clientes: Double?
    let airtime: Double?

    private var nivel: Color {
        let a = airtime ?? 0
        return a >= 70 ? .hogar("red") : a >= 40 ? .hogar("amber") : .hogar("green")
    }

    var body: some View {
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Circle().fill(ok ? Color.hogar("green") : Color.hogar("red")).frame(width: 8, height: 8)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    Text(nombre).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    if ok, let c = clientes {
                        HStack(spacing: 3) {
                            Image(systemName: "person.2.fill").font(.system(size: 9, weight: .semibold))
                            Text("\(Int(c))").font(.caption.weight(.semibold)).monospacedDigit()
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                }
                if let m = modelo, !m.isEmpty {
                    Text(m).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                        .padding(.leading, 15)
                }
                if !ok {
                    Label("Sin conexión", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.hogar("red")).padding(.leading, 15)
                } else if let a = airtime {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Airtime 2,4 GHz").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            Text("\(Int(a.rounded())) %").font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(nivel)
                        }
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule().fill(LinearGradient(colors: [nivel.opacity(0.75), nivel], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(4, g.size.width * min(max(a, 0), 100) / 100))
                            }
                        }
                        .frame(height: 5)
                        .animation(.easeOut(duration: 0.4), value: a)
                    }
                    .padding(.leading, 15)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Airtime 2,4 gigahertz \(Int(a.rounded())) por ciento")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Ficha que abre su detalle del web («detalle» con pestañas) o, si no, la entidad («abrir» / «entidad»).
struct BotonDetalle<C: View>: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let ficha: Nodo
    @ViewBuilder let contenido: () -> C

    var body: some View {
        Button {
            if let d = ficha.n("detalle") {
                nav.det = HojaDet(titulo: d.s("titulo") ?? ficha.s("nombre"), entidad: ficha.s("abrir") ?? ficha.s("entidad"), tabs: d.ns("tabs"))
            } else if let e = ficha.s("abrir") ?? ficha.s("entidad") ?? ficha.s("state") {
                nav.entidad = e
            }
        } label: { contenido() }
        .buttonStyle(.tocable)
    }
}

/// Distribución eléctrica en vivo: Empalme → Depto / EV / Bodega (mismo diseño del web).
struct FlujoEnergia: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let n: Nodo
    /// W · A · V (2026-11-15, pedido del dueño; reemplaza a «Corriente del empalme»): corriente y voltaje medidos donde la rama
    /// es un canal del medidor; si no, W ÷ voltaje del empalme y el voltaje del empalme. Las barras siguen siendo la potencia
    @AppStorage("flujo.unidad") private var unidad = "W"
    /// $ de hoy y del mes del empalme (`js_costo`, cada 5 min; 2026-11-16, reemplaza a la sección «Ahora»)
    @State private var costo: [Double]?

    private func num(_ e: String?) -> Double? { e.flatMap { casa.e($0)?.numero } }

    private func valor(_ w: Double, _ x: Nodo) -> String {
        let volt = num(n.s("voltaje")) ?? 220
        switch unidad {
        case "A":
            let a = num(x.s("corriente")) ?? w / volt
            return Fmt.num(a, a < 10 ? 1 : 0) + " A"
        case "V":
            return (num(x.s("voltaje")) ?? num(n.s("voltaje"))).map { "\(Int($0.rounded())) V" } ?? "–"
        default:
            return Fmt.watts(w)
        }
    }

    /// corriente de una rama: la medida si es un canal del medidor; si no, W ÷ voltaje del empalme
    private func amperes(_ w: Double, _ x: Nodo) -> Double { num(x.s("corriente")) ?? w / (num(n.s("voltaje")) ?? 220) }

    /// al tocar: el gráfico de la magnitud elegida si la rama la mide; si no, el de su potencia
    private func abrir(_ x: Nodo) -> String? {
        let m = unidad == "A" ? x.s("corriente") : unidad == "V" ? x.s("voltaje") : nil
        return m ?? x.s("abrir") ?? x.s("entidad")
    }

    var body: some View {
        let o = n.n("origen") ?? [:]
        // total = el mayor entre el empalme y la suma de las ramas (2026-11-16, como el web): la pinza del empalme de
        // Terralta lee ~3 % menos que Depto + Bodega y los % no sumaban 100 («93 % del empalme» con el auto sin cargar)
        let empalme = max(0, casa.e(o.s("entidad"))?.numero ?? 0)
        let sumaRamas = n.ns("fichas").filter { $0["resto"] as? Bool != true }
            .reduce(0.0) { $0 + max(0, casa.e($1.s("entidad"))?.numero ?? 0) }
        // sin rama «resto» las ramas cubren el empalme entero (Terralta: Depto + EV + Bodega = canal 1 + canal 0) → su
        // suma es el total (el canal del empalme se lee en otro instante y su pinza marca ~3 % menos); con «resto», el empalme
        let cubren = !n.ns("fichas").contains { $0["resto"] as? Bool == true }
        let total = max(cubren ? sumaRamas : max(empalme, sumaRamas), 1)
        // «% del empalme» = uso de su capacidad (63 A en Terralta, 2026-11-16, pedido del dueño), aparte del % del consumo
        let cap = (o["capacidad_a"] as? NSNumber)?.doubleValue ?? 0
        let empA = max(num(o.s("corriente")) ?? 0, total / (num(n.s("voltaje")) ?? 220))
        let capPct = { (a: Double) in Int((a / cap * 100).rounded()) }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let t = n.s("titulo") { Text(t).font(.headline) }
                Spacer()
                if n.s("voltaje") != nil {
                    Picker("Unidad", selection: $unidad) { ForEach(["W", "A", "V"], id: \.self) { Text($0).tag($0) } }
                        .pickerStyle(.segmented).frame(width: 130)
                }
            }
            .padding(.horizontal, 4)
            Tarjeta(padding: 12) {
                VStack(spacing: 10) {
                    Button { nav.entidad = abrir(o) } label: {
                        HStack(spacing: 10) {
                            CirculoFila(icono: o.s("icono") ?? "mdi:transmission-tower", color: Color.hogar(o.s("color") ?? "orange"))   // 0.82
                            VStack(alignment: .leading) {
                                Text(o.s("nombre") ?? "Empalme").font(.headline)
                                Text(unidad == "A" ? "Corriente por rama" : unidad == "V" ? "Voltaje por rama" : "En tiempo real")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            // la cifra de apertura de Total, con la tipografía del héroe
                            Text(valor(total, o)).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(Color.hogar(o.s("color") ?? "orange"))
                        }
                        .padding(10)
                        .background(Color.hogar(o.s("color") ?? "orange").opacity(0.10), in: RoundedRectangle(cornerRadius: FilaMedidas.radio - 4, style: .continuous))
                    }
                    .buttonStyle(.tocable)
                    if cap > 0 {
                        let p = capPct(empA)
                        VStack(spacing: 4) {
                            HStack {
                                Text("Uso del empalme").foregroundStyle(.secondary)
                                Spacer()
                                Text("\(p) % de \(Int(cap)) A").bold()
                            }
                            .font(.caption).monospacedDigit()
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.08))
                                    Capsule().fill(Color.hogar(p >= 90 ? "red" : p >= 70 ? "amber" : (o.s("color") ?? "orange")))
                                        .frame(width: max(4, g.size.width * min(1, Double(p) / 100)))
                                }
                            }
                            .frame(height: 6)
                        }
                        .padding(.horizontal, 4)
                    }
                    if n.s("js_costo") != nil {
                        BotonDetalle(ficha: ["nombre": "Costo", "detalle": n["detalle_total"] as Any]) {
                            let t = casa.e(n.s("tarifa"))
                            HStack {
                                if let t {
                                    Text((t.estado == "Valle" ? "Día" : t.estado) + (t.num("precio").map { " · $\(Int($0.rounded()))/kWh" } ?? ""))
                                }
                                Spacer()
                                Text("Hoy ") + Text(costo.map { pesosCL($0[0]) } ?? "…").bold().foregroundColor(.primary)
                                Text("Mes ") + Text(costo.map { pesosCL($0[1]) } ?? "…").bold().foregroundColor(.primary)
                            }
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit().padding(.horizontal, 4)
                        }
                    }
                    // «resto» (Casa en Marbella, sin medidor propio) = empalme − las ramas medidas
                    let medidas = n.ns("fichas").filter { $0["resto"] as? Bool != true }
                        .reduce(0.0) { $0 + max(0, casa.e($1.s("entidad"))?.numero ?? 0) }
                    ForEach(NodoID.lista(n.ns("fichas"))) { x in
                        let f = x.nodo
                        let w = f["resto"] as? Bool == true ? max(0, (casa.e(o.s("entidad"))?.numero ?? 0) - medidas)
                                                            : max(0, casa.e(f.s("entidad"))?.numero ?? 0)
                        Button { nav.entidad = abrir(f) } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Rectangle().fill(Color.hogar(f.s("color")).opacity(w > 5 ? 0.8 : 0.25)).frame(width: 2).padding(.leading, 17)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Icono(nombre: f.s("icono") ?? "mdi:flash", tam: 17).foregroundStyle(Color.hogar(f.s("color")))
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text(f.s("nombre") ?? "").font(.subheadline.weight(.semibold))
                                            Text("\(Int((w / total * 100).rounded())) % del uso · " + (cap > 0 ? "\(capPct(amperes(w, f))) % del empalme" : w > 5 ? "activo" : "en espera"))
                                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                                        }
                                        Spacer()
                                        Text(valor(w, f)).font(.subheadline.bold()).monospacedDigit()
                                    }
                                    GeometryReader { g in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(.quaternary)
                                            Capsule().fill(Color.hogar(f.s("color"))).frame(width: max(3, g.size.width * min(1, w / total)))
                                        }
                                    }
                                    .frame(height: 5)
                                }
                            }
                        }
                        .buttonStyle(.tocable)
                    }
                }
            }
        }
        .task {
            guard n.s("js_costo") != nil else { return }
            while !Task.isCancelled {
                let r = await casa.motor.evaluar(lib: n.s("lib"), js: n.s("js_costo")) as? [Any]
                if let r, r.count >= 2 { costo = r.map { ($0 as? NSNumber)?.doubleValue ?? 0 } }
                // hasta tener el dato, reintenta pronto (el motor JS puede no tener los estados todavía)
                try? await Task.sleep(for: .seconds(costo == nil ? 5 : 300))
            }
        }
    }
}

/// Panel UniFi de Internet: estado WAN, IP, uptime, latencias y clientes.
/// Panel UniFi de Internet, como el «unifi» de hogar-fichas.js (2026-10-23, pedido del dueño: faltaba la barra verde):
/// estado, IP y uptime de la WAN, disponibilidad de 24 h en 48 bloques de 30 min (rojo = caída, ámbar = latencia
/// > 85 ms), latencias y clientes Wi-Fi/LAN. «unavailable»/«unknown» no cuentan como caída (reinicios de HA o UniFi).
struct UnifiNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    @State private var tramos: [Int] = []   // 0 ok · 1 latencia alta · 2 caída

    var body: some View {
        let wan = n.n("wan") ?? [:]
        let lat = (wan["latencias"] as? [[String]]) ?? []
        let wifi = ((n["wifi_ents"] as? [String]) ?? []).reduce(0) { $0 + (casa.e($1)?.numero ?? 0) }
        let lan = ((n["lan_ents"] as? [String]) ?? []).reduce(0) { $0 + (casa.e($1)?.numero ?? 0) }
        let online = Self.sinCaida.contains(casa.e(wan.s("internet") ?? wan.s("state"))?.estado ?? "unknown")
        let verde = Color.hogar("green"), rojo = Color.hogar("red"), ambar = Color.hogar("amber")
        let caidas = tramos.filter { $0 == 2 }.count
        let eventos = tramos.filter { $0 > 0 }.count
        VStack(alignment: .leading, spacing: 8) {
            if let t = n.s("titulo") { Text(t).font(.subheadline.weight(.semibold)).padding(.horizontal, 4) }
            Tarjeta(padding: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Circle().fill(online ? verde : rojo).frame(width: 10, height: 10)
                            .background(Circle().fill((online ? verde : rojo).opacity(0.2)).frame(width: 16, height: 16))
                            .padding(.top, 5)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(online ? "Internet activo" : "Internet sin conexión").font(.subheadline.weight(.semibold))
                            // la IP solo si el sensor existe (hoy ninguno de los dos sitios lo tiene)
                            Text(((casa.e(wan.s("ip"))?.estado).map { "WAN \($0) · " } ?? "") + "Uptime \(uptime(wan.s("uptime")))")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(tramos.isEmpty ? "–" : Fmt.num(Double(48 - caidas) / 48 * 100, caidas == 0 ? 0 : 1) + " %")
                                .font(.subheadline.weight(.bold)).foregroundStyle(eventos == 0 ? verde : ambar)
                            Text(eventos == 0 ? "sin interrupciones" : "\(eventos) eventos").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    VStack(spacing: 4) {
                        HStack(spacing: 2) {
                            ForEach(0..<48, id: \.self) { i in
                                let v = tramos.isEmpty ? (online ? 0 : 2) : tramos[i]
                                RoundedRectangle(cornerRadius: 2).fill(v == 0 ? verde : v == 1 ? ambar : rojo).opacity(0.92)
                            }
                        }
                        .frame(height: 16)
                        HStack { Text("Hace 24 h"); Spacer(); Text("Ahora") }.font(.caption2).foregroundStyle(.secondary)
                    }
                    if !lat.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(lat, id: \.self) { l in
                                HStack {
                                    Text(l.last ?? "").foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                                    Spacer(minLength: 2)
                                    Text("\(Fmt.num(casa.e(l.first)?.numero)) ms").fontWeight(.semibold).monospacedDigit()
                                }
                                .font(.caption2).padding(.horizontal, 8).padding(.vertical, 5)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                            }
                        }
                    }
                }
            }
            GrillaFichas {   // 0.80: fichas en fila
                Ficha(icono: "mdi:wifi", valor: "\(Int(wifi))", etiqueta: "Clientes Wi-Fi", color: .hogar("blue"))
                Ficha(icono: "mdi:lan", valor: "\(Int(lan))", etiqueta: "Clientes LAN", color: .hogar("indigo"))
            }
        }
        .task {
            // como el web: se recalcula cada 5 min mientras la vista está abierta
            while !Task.isCancelled {
                await cargar(wan, latencias: lat.compactMap(\.first))
                try? await Task.sleep(nanoseconds: 300_000_000_000)
            }
        }
    }

    static let sinCaida: Set<String> = ["on", "connected", "unavailable", "unknown"]

    private func cargar(_ wan: [String: Any], latencias: [String]) async {
        guard let id = wan.s("internet") ?? wan.s("state") else { return }
        let ahora = Date(), inicio = ahora.addingTimeInterval(-86_400)
        let est = await casa.historial(id, horas: 24).estados
        var t = Array(repeating: 0, count: 48)
        for b in 0..<48 {
            let t0 = inicio.addingTimeInterval(Double(b) * 1800), t1 = t0.addingTimeInterval(1800)
            for (k, ev) in est.enumerated() {
                let fin = k + 1 < est.count ? est[k + 1].0 : ahora
                if ev.0 <= t1, fin >= t0, !Self.sinCaida.contains(ev.1) { t[b] = 2; break }
            }
        }
        for l in latencias {
            for p in await casa.historial(l, horas: 24).puntos where p.v > 85 {
                let b = Int(p.t.timeIntervalSince(inicio) / 1800)
                if (0..<48).contains(b), t[b] == 0 { t[b] = 1 }
            }
        }
        tramos = t
    }

    private func uptime(_ id: String?) -> String {
        guard let s = casa.e(id)?.estado, let d = ISO8601DateFormatter().date(from: s) else { return "–" }
        let seg = max(0, Date().timeIntervalSince(d))
        let dias = Int(seg / 86_400), h = Int(seg.truncatingRemainder(dividingBy: 86_400) / 3600)
        return dias > 0 ? "\(dias) d \(h) h" : "\(h) h \(Int(seg.truncatingRemainder(dividingBy: 3600) / 60)) m"
    }
}

/// Discos como íconos (2026-10-23, pedido del dueño: «más gráfico»), como el modo «discos» de hogar-fichas.js: verde =
/// girando / activo, negro = en reposo (atributo `exos_discos` del publicador, por serial), temperatura en ámbar o rojo
/// sobre sus umbrales; tocar = su gráfico. Arriba, la barra de 24 h de los Exos (verde todos girando, negro dormidos).
struct DiscosNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    @State private var tramos: [Int] = []   // 0 sin datos · 1 girando · 2 algunos · 3 en reposo

    private static let verde = Color(red: 0.19, green: 0.82, blue: 0.35)
    private static let negro = Color(red: 0.11, green: 0.11, blue: 0.12)

    var body: some View {
        let fichas = n.ns("fichas")
        let rep = (casa.e(n.s("reposo"))?.attrs["exos_discos"] as? [[String: Any]]) ?? []
        let grupos = fichas.reduce(into: [String]()) { r, f in if let g = f.s("grupo"), !r.contains(g) { r.append(g) } }
        let dormido: (Nodo) -> Bool = { f in
            guard let ser = casa.e(f.s("entidad"))?.attrs["serial"] as? String else { return false }
            return rep.contains { ($0["s"] as? String) == ser && ($0["reposo"] as? Bool) == true }
        }
        let activos = fichas.filter { casa.e($0.s("entidad"))?.numero != nil && !dormido($0) }.count
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 12) {
                barra(activos: activos, total: fichas.count)
                ForEach(grupos, id: \.self) { g in
                    let fs = fichas.filter { $0.s("grupo") == g }
                    Divider()
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            let partes = g.components(separatedBy: " · ")
                            Text(partes.first ?? g).font(.caption.weight(.semibold))
                            Text(partes.dropFirst().joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            Text("\(fs.filter { casa.e($0.s("entidad"))?.numero != nil && !dormido($0) }.count)/\(fs.count) activos")
                                .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .frame(width: 92, alignment: .leading)
                        HStack(spacing: 6) {
                            ForEach(fs.indices, id: \.self) { i in disco(fs[i], dormido: dormido(fs[i])) }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .task {
            // sin datos (todavía conectando) reintenta a los 5 s; con datos, cada 5 min
            while !Task.isCancelled {
                await cargar()
                try? await Task.sleep(nanoseconds: tramos.contains { $0 > 0 } ? 300_000_000_000 : 5_000_000_000)
            }
        }
    }

    private func disco(_ f: Nodo, dormido: Bool) -> some View {
        let t = casa.e(f.s("entidad"))?.numero
        let sin = t == nil
        let icono = f.s("tipo") == "nvme" ? "mdi:expansion-card-variant" : "mdi:harddisk"
        let tc: Color = sin ? .secondary : (t! >= (f.d("critico") ?? 99) ? .hogar("red") : t! >= (f.d("aviso") ?? 99) ? .hogar("amber") : .primary)
        return BotonDetalle(ficha: f) {
            VStack(spacing: 2) {
                Icono(nombre: icono, tam: 24)
                    .foregroundStyle(sin ? Color.secondary : dormido ? Color(white: 0.82) : Self.verde)
                    .frame(width: 42, height: 42)
                    .background(sin ? AnyShapeStyle(Color.gray.opacity(0.15)) : dormido ? AnyShapeStyle(Self.negro) : AnyShapeStyle(Self.verde.opacity(0.18)),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(t.map { "\(Int($0.rounded()))°" } ?? "–").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(tc)
                Text(f.s("nombre") ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 54)
        }
    }

    private func barra(activos: Int, total: Int) -> some View {
        let dormidos = tramos.filter { $0 == 3 }.count
        return VStack(spacing: 4) {
            HStack {
                Text("\(activos)/\(total) activos").font(.subheadline.weight(.semibold))
                Spacer()
                Text("Exos 24 h · \(Int((Double(dormidos) / 48 * 100).rounded())) % en reposo").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 2) {
                ForEach(0..<48, id: \.self) { i in
                    let v = tramos.isEmpty ? 0 : tramos[i]
                    RoundedRectangle(cornerRadius: 2)
                        .fill(v == 1 ? Self.verde : v == 2 ? Self.verde.opacity(0.45) : v == 3 ? Self.negro : Color.gray.opacity(0.15))
                }
            }
            .frame(height: 14)
            HStack { Text("Hace 24 h"); Spacer(); Text("Ahora") }.font(.caption2).foregroundStyle(.secondary)
        }
    }

    /// Historial del texto «N/T encendidos»: por bloque de 30 min, todos girando · algunos · todos dormidos.
    private func cargar() async {
        guard let id = n.s("historia") else { return }
        let ahora = Date(), inicio = ahora.addingTimeInterval(-86_400)
        // «3/3 encendidos» = girando; «2/3 apagados · 14 min» = dormidos → se pasa a girando
        let ev: [(Date, Int, Int)] = await casa.historial(id, horas: 24).estados.compactMap { t, s in
            let p = s.split(separator: " ").first?.split(separator: "/").compactMap { Int($0) } ?? []
            guard p.count == 2 else { return nil }
            return (t, s.contains("apagad") ? p[1] - p[0] : p[0], p[1])
        }
        var r = Array(repeating: 0, count: 48)
        for b in 0..<48 {
            let t0 = inicio.addingTimeInterval(Double(b) * 1800), t1 = t0.addingTimeInterval(1800)
            var mn: Int?, mx: Int?, tot = 0
            for (k, e) in ev.enumerated() {
                let fin = k + 1 < ev.count ? ev[k + 1].0 : ahora
                guard e.0 <= t1, fin >= t0 else { continue }
                mn = min(mn ?? e.1, e.1); mx = max(mx ?? e.1, e.1); tot = e.2
            }
            if let mn, let mx { r[b] = mn == tot ? 1 : mx == 0 ? 3 : 2 }
        }
        tramos = r
    }
}

/// Protección de datos en fichas chicas (2026-10-23, modo «tareas» de hogar-fichas.js): nombre y n/total con el color
/// del peor estado; tocar despliega debajo la lista ordenada (problemas primero) con estado y hace cuánto.
struct TareasNodo: View {
    @Environment(Casa.self) private var casa
    let n: Nodo
    @State private var abierto: Int?

    private struct Fila { let nombre: String; let nivel: Int; let texto: String; let orden: Int }

    var body: some View {
        let grupos = n.ns("grupos")
        let filas = grupos.map(filasDe)
        let colores = [Color.hogar("green"), Color.hogar("amber"), Color.hogar("red")]
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(grupos.indices, id: \.self) { i in
                    let peor = filas[i].map(\.nivel).max() ?? 0
                    Button { withAnimation(.snappy) { abierto = abierto == i ? nil : i } } label: {
                        HStack(spacing: 6) {
                            Icono(nombre: grupos[i].s("icono") ?? "mdi:check", tam: 14).foregroundStyle(colores[peor])
                                .frame(width: 26, height: 26).background(colores[peor].opacity(0.16), in: Circle())
                            VStack(alignment: .leading, spacing: 0) {
                                // mismo tamaño en las tres (con minimumScaleFactor cada una se achicaba distinto)
                                Text(grupos[i].s("nombre") ?? "").font(.caption.weight(.bold)).lineLimit(1)
                                Text("\(filas[i].filter { $0.nivel < 2 }.count)/\(filas[i].count)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(abierto == i ? Color.primary.opacity(0.25) : .clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.tocable)
                }
            }
            if let a = abierto, a < filas.count {
                Tarjeta(padding: 12) {
                    VStack(spacing: 0) {
                        let lista = filas[a].sorted { ($0.nivel, -$0.orden) > ($1.nivel, -$1.orden) }
                        ForEach(lista.indices, id: \.self) { k in
                            if k > 0 { Divider() }
                            HStack(spacing: 8) {
                                Circle().fill(colores[lista[k].nivel]).frame(width: 8, height: 8)
                                Text(lista[k].nombre).font(.footnote).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(lista[k].texto).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .padding(.vertical, 7)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func filasDe(_ g: Nodo) -> [Fila] {
        let ok = (g["ok"] as? [String]) ?? [], curso = (g["curso"] as? [String]) ?? []
        let nombres = ["SUCCESS": "OK", "FINISHED": "OK", "on": "activo", "off": "detenido", "FAILED": "falló", "ERROR": "error", "ABORTED": "abortada"]
        return g.ns("items").enumerated().map { k, it in
            let e = casa.e(it.s("e"))
            let s = e?.estado ?? "unknown"
            let nivel = ok.contains(s) ? 0 : curso.contains(s) ? 1 : 2
            var texto = nivel == 1 ? "en curso" : (nombres[s] ?? s.lowercased())
            if let a = g.s("hora"), let iso = e?.attrs[a] as? String, let d = ISO8601DateFormatter().date(from: iso) {
                let m = max(0, Date().timeIntervalSince(d) / 60)
                texto += " · hace " + (m < 60 ? "\(Int(m)) min" : m < 2880 ? "\(Int((m / 60).rounded())) h" : "\(Int((m / 1440).rounded())) d")
            }
            return Fila(nombre: it.s("n") ?? "", nivel: nivel, texto: texto, orden: k)
        }
    }
}
