import SwiftUI
import Charts

// Clima 10/10 (2026-11-24, propuesta con el dueño: «nivelar el A/C, la calefacción central de Terralta y los radiadores de
// Marbella al panel del deshumidificador»). Un solo esqueleto para todos los equipos de clima (manifiesto `clima.equipos`):
//   1. bloqueo / alerta (unidad exterior apagada, pausa por ventana, termostato sin señal) con el botón que lo arregla
//   2. hero: estado con verbo (sensor de HA), motivo, temperatura que decide, barra con consigna y umbral
//   3. modo y control (Smart/Manual del A/C; programa de la casa y termostato del circuito)
//   4. potencia en vivo (unidad exterior / llama de la caldera)
//   5. fichas de hoy (horas, ciclos, kWh, $) → detalle por hora/día/mes/año + Hoy · Mes · Fin de mes · Fin de año
//   6. correlación: temperatura vs consigna con las franjas de encendido y el exterior
//   7. aprendizaje (modelo térmico del circuito / uso típico del A/C)
// Se abre tocando el A/C o un termostato en cualquier parte (DetalleInteligente).

// MARK: - datos

/// Serie de un equipo para fichas y detalle: tramos de 1 h (hasta 800 días) y de 5 min (10 días) con potencia media, kWh y $.
struct SerieEquipo {
    struct Bin { let t: Date; let dt: Double; let w: Double; let kwh: Double; let costo: Double }
    let horarios: [Bin]
    let finos: [Bin]
    let onW: Double

    enum Metrica: String, Identifiable, CaseIterable {
        case horas, ciclos, energia, costo
        var id: String { rawValue }
    }

    @MainActor static func cargar(_ casa: Casa, _ q: Manifiesto.Clima.Equipo) async -> SerieEquipo {
        let ahora = Date()
        let largo = ahora.addingTimeInterval(-86400 * 800), corto = ahora.addingTimeInterval(-86400 * 10)
        let ids = [q.energia, q.costo].compactMap { $0 }
        async let hp = casa.estadisticas([q.potencia], desde: largo, periodo: "hour", tipo: "mean", crudo: true)
        async let he = casa.estadisticas(ids, desde: largo, periodo: "hour", tipo: "change", crudo: true)
        async let fp = casa.estadisticas([q.potencia], desde: corto, periodo: "5minute", tipo: "mean", crudo: true)
        async let fe = casa.estadisticas(ids, desde: corto, periodo: "5minute", tipo: "change", crudo: true)
        let (a, b, c, d) = await (hp, he, fp, fe)
        var p: [String: [Casa.Punto]] = [:]
        if let id = q.precio { p = await casa.estadisticas([id], desde: largo, periodo: "hour", tipo: "mean", crudo: true) }
        let precioActual = q.precio.flatMap { casa.e($0)?.numero } ?? 185
        let precios = Dictionary((q.precio.flatMap { p[$0] } ?? []).map { ($0.t, $0.v) }, uniquingKeysWith: { x, _ in x })
        func bins(_ pw: [Casa.Punto], _ ch: [String: [Casa.Punto]], dt: Double) -> [Bin] {
            let kwh = Dictionary((q.energia.flatMap { ch[$0] } ?? []).map { ($0.t, max(0, $0.v)) }, uniquingKeysWith: { x, _ in x })
            let pesos = Dictionary((q.costo.flatMap { ch[$0] } ?? []).map { ($0.t, max(0, $0.v)) }, uniquingKeysWith: { x, _ in x })
            let cal = Calendar.current
            return pw.sorted { $0.t < $1.t }.map { x in
                let k = kwh[x.t] ?? 0
                let hora = cal.dateInterval(of: .hour, for: x.t)?.start ?? x.t
                let costo = q.costo != nil ? (pesos[x.t] ?? 0) : k * (precios[hora] ?? precioActual)
                return Bin(t: x.t, dt: dt, w: x.v, kwh: k, costo: costo)
            }
        }
        let h = bins(a[q.potencia] ?? [], b, dt: 1)
        let f = bins(c[q.potencia] ?? [], d, dt: 5.0 / 60)
        let todo = f.first.map { ini in h.filter { $0.t < ini.t } + f } ?? h
        return SerieEquipo(horarios: todo, finos: f, onW: q.on_w)
    }

    /// (t, horas en marcha, ciclos, kWh, $) por tramo. Ciclos: arranques en los tramos de 5 min; en los de 1 h, horas ÷ ciclo medio.
    func medir(_ bins: [Bin]) -> [(t: Date, h: Double, c: Double, k: Double, p: Double)] {
        let on = bins.map(\.w).filter { $0 > onW }.sorted()
        let pRun = max(onW * 1.5, on.isEmpty ? onW * 2 : on[Int(Double(on.count - 1) * 0.9)])
        var prev = 0.0
        let base = bins.map { b -> (t: Date, h: Double, arr: Bool, fino: Bool, k: Double, p: Double) in
            let fr = b.w > onW ? min(1, b.w / pRun) : 0
            defer { prev = fr }
            return (b.t, fr * b.dt, prev == 0 && fr > 0, b.dt < 1, b.kwh, b.costo)
        }
        let finos = base.filter(\.fino)
        let n = Double(finos.filter(\.arr).count)
        let durCiclo = n > 0 ? max(0.1, finos.reduce(0) { $0 + $1.h } / n) : 1
        return base.map { ($0.t, $0.h, $0.fino ? ($0.arr ? 1 : 0) : $0.h / durCiclo, $0.k, $0.p) }
    }

    static func valor(_ m: Metrica, _ x: (t: Date, h: Double, c: Double, k: Double, p: Double)) -> Double {
        switch m { case .horas: x.h; case .ciclos: x.c; case .energia: x.k; case .costo: x.p }
    }

    func agrupar(_ bins: [Bin], _ comp: Calendar.Component, _ m: Metrica) -> [(Date, Double)] {
        let cal = Calendar.current
        var acc: [Date: Double] = [:]
        for x in medir(bins) {
            guard let ini = cal.dateInterval(of: comp, for: x.t)?.start else { continue }
            acc[ini, default: 0] += Self.valor(m, x)
        }
        return acc.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    func total(_ comp: Calendar.Component, _ m: Metrica) -> Double {
        let ini = Calendar.current.dateInterval(of: comp, for: Date())?.start ?? Date()
        let bins = comp == .hour ? finos : horarios
        return agrupar(bins.filter { $0.t >= ini }, comp, m).first(where: { $0.0 == ini })?.1 ?? 0
    }

    /// Fin de mes = lo del mes + días que faltan × promedio de 7 días. Fin de año = lo del año + resto del mes + cada mes que falta
    /// según el mismo mes del año pasado (estacional: la calefacción no se proyecta con el ritmo de noviembre); sin año pasado, al
    /// ritmo de los últimos 30 días.
    func proyecciones(_ m: Metrica) -> (mes: Double, anio: Double, conHistoria: Bool) {
        let cal = Calendar.current, hoy = Date()
        let mes = total(.month, m), anio = total(.year, m)
        let dia = cal.component(.day, from: hoy), dias = cal.range(of: .day, in: .month, for: hoy)?.count ?? 30
        let sem = agrupar(horarios.filter { $0.t >= hoy.addingTimeInterval(-7 * 86400) }, .day, m).reduce(0) { $0 + $1.1 } / 7
        let proyMes = mes + sem * Double(max(0, dias - dia))
        let mensual = Dictionary(agrupar(horarios, .month, m).map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
        let ritmo = agrupar(horarios.filter { $0.t >= hoy.addingTimeInterval(-30 * 86400) }, .day, m).reduce(0) { $0 + $1.1 } / 30
        let mesActual = cal.component(.month, from: hoy)
        var faltan = 0.0, conHistoria = false
        if mesActual < 12 {
            for k in (mesActual + 1)...12 {
                var c = DateComponents(); c.year = cal.component(.year, from: hoy) - 1; c.month = k; c.day = 1
                if let ini = cal.date(from: c), let v = mensual[ini] { faltan += v; conHistoria = true }
                else { faltan += ritmo * 30.4 }
            }
        }
        return (proyMes, anio - mes + proyMes + faltan, conHistoria)
    }

    /// Uso típico (últimos 30 días): días con uso y, por día de uso, horas, kWh y $.
    func usoTipico() -> (dias: Int, h: Double, kwh: Double, p: Double) {
        let desde = Date().addingTimeInterval(-30 * 86400)
        let b = horarios.filter { $0.t >= desde }
        let h = agrupar(b, .day, .horas), k = agrupar(b, .day, .energia), p = agrupar(b, .day, .costo)
        let usados = Set(h.filter { $0.1 >= 0.25 }.map(\.0))
        let n = max(1, usados.count)
        func suma(_ xs: [(Date, Double)]) -> Double { xs.filter { usados.contains($0.0) }.reduce(0) { $0 + $1.1 } }
        return (usados.count, suma(h) / Double(n), suma(k) / Double(n), suma(p) / Double(n))
    }
}

extension Casa {
    /// Valores de atributos de una entidad en el tiempo (para un climate: temperatura actual, consigna, hvac_action), del historial
    /// del recorder (30 días). Los climate no guardan estadísticas de sus atributos.
    func historialAtributos(_ id: String, _ attrs: [String], horas: Double) async -> [String: [(Date, String)]] {
        let f = ISO8601DateFormatter()
        let r = try? await comando(["type": "history/history_during_period", "entity_ids": [id], "minimal_response": false,
                                    "no_attributes": false, "significant_changes_only": false,
                                    "start_time": f.string(from: Date().addingTimeInterval(-horas * 3600))])
        let filas = ((r as? [String: Any])?[id] as? [[String: Any]]) ?? []
        var out: [String: [(Date, String)]] = [:]
        for x in filas {
            let t = Date(timeIntervalSince1970: (x["lu"] as? Double) ?? (x["lc"] as? Double) ?? 0)
            let a = x["a"] as? [String: Any] ?? [:]
            for k in attrs {
                let v: String? = k == "state" ? x["s"] as? String : a[k].map { "\($0)" }
                if let v, out[k]?.last?.1 != v { out[k, default: []].append((t, v)) }
            }
        }
        return out
    }
}

// MARK: - panel

struct ClimaDetalleHoja: View {
    @Environment(\.dismiss) private var cerrar
    let equipo: Manifiesto.Clima.Equipo
    let entidad: String
    var body: some View {
        NavigationStack {
            ScrollView { ClimaDetalle(equipo: equipo, inicial: entidad).padding().environment(Navegador()) }
                .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" ? .bottom
                                     : ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "2" ? .center
                                     : ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "3" ? UnitPoint(x: 0.5, y: 0.78) : nil)   // DEBUG (capturas)
                .background(Color(uiColor: .systemGroupedBackground))
                .navigationTitle(equipo.esAC ? equipo.n : "Calefacción").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Listo") { cerrar() } }
        }
        .presentationDetents([.large])
    }
}

struct ClimaDetalle: View {
    @Environment(Casa.self) private var casa
    let equipo: Manifiesto.Clima.Equipo
    let inicial: String
    @State private var circuito: String = ""
    @State private var ajustando = false
    @State private var serie: SerieEquipo?
    @State private var detalle: SerieEquipo.Metrica?
    @State private var vivo: [Casa.Punto] = []

    private var circ: Manifiesto.Clima.Equipo.Circuito? {
        equipo.circuitos.first { $0.e == circuito } ?? equipo.circuitos.first
    }
    /// el climate que se controla y cuya temperatura/consigna se muestra
    private var climate: String? { equipo.esAC ? equipo.e : circ?.e }

    var body: some View {
        VStack(spacing: 16) {
            alerta
            modo          // arriba, como el «Programa» del deshumidificador
            if !equipo.esAC, equipo.circuitos.count > 1 { selectorCircuito }
            hero
            control
            // 2026-12-11 (pedido del dueño): el reparto de la unidad exterior en la misma hoja del control
            if equipo.esAC { RepartoACTarjeta(pieza: equipo.id) }
            CorrelacionClima(equipo: equipo, circuito: circ)
            aprendizaje
            NotaInfo(texto: nota).font(.caption2)
        }
        .environment(\.enClimaDetalle, true)
        .onAppear { if circuito.isEmpty { circuito = equipo.circuitos.first { $0.e == inicial || $0.accion == inicial }?.e ?? equipo.circuitos.first?.e ?? "" } }
        .task { await casa.suscribirExtra(idsVivos) }
        .task(id: casa.fase == .conectada) {
            guard casa.fase == .conectada else { return }
            serie = await SerieEquipo.cargar(casa, equipo)
            await cargarVivo()
        }
        .sheet(item: $detalle) { m in
            NavigationStack { EquipoDetalle(equipo: equipo, metrica: m, serie: serie).toolbar { Button("Listo") { detalle = nil } } }
                .environment(casa)
        }
    }

    private var idsVivos: [String] {
        [equipo.estado, equipo.potencia, equipo.enchufe, equipo.enchufe_w, equipo.llama, equipo.modo, equipo.anticipo, equipo.e]
            .compactMap { $0 } + equipo.circuitos.flatMap { [$0.e, $0.accion, $0.temp, $0.termico].compactMap { $0 } }
    }

    private var idVivo: String? { equipo.esAC ? (equipo.enchufe_w ?? equipo.potencia) : (equipo.llama ?? equipo.potencia) }

    private func cargarVivo() async {
        guard let id = idVivo else { return }
        let r = await casa.estadisticas([id], desde: Date().addingTimeInterval(-3600), periodo: "5minute", tipo: "mean")
        vivo = r[id] ?? []
    }

    // MARK: 1. alerta

    @ViewBuilder private var alerta: some View {
        let est = casa.e(equipo.estado)
        let clave = est?.texto("clave") ?? ""
        if equipo.esAC && clave == "exterior" {
            AvisoClima(icono: "powerplug.portrait", color: .hogar("red"), titulo: "Unidad exterior apagada",
                       texto: est?.texto("motivo") ?? "Los A/C no tienen compresor.",
                       boton: equipo.enchufe.map { e in ("Prender unidad exterior", { casa.servicio("switch", "turn_on", entidad: e) }) })
        } else if clave == "ventana" {   // 1.39.0
            AvisoClima(icono: "window.vertical.open", color: .hogar("teal"), titulo: "Ventana abierta",
                       texto: est?.texto("motivo") ?? "No se prende hasta cerrarla.", boton: nil)
        } else if clave == "pausa" {
            AvisoClima(icono: "window.vertical.open", color: .hogar("teal"), titulo: "Pausado por ventana",
                       texto: est?.texto("motivo") ?? "", boton: nil)
        } else if let c = climate, casa.e(c)?.disponible == false {
            AvisoClima(icono: "wifi.slash", color: .hogar("amber"), titulo: "Sin señal",
                       texto: equipo.esAC ? "SmartThings no responde: el A/C no se puede controlar." : "El termostato no responde.", boton: nil)
        }
    }

    // MARK: 2. hero

    private var hero: some View {
        let est = casa.e(equipo.estado)
        let clave = est?.texto("clave") ?? ""
        let color = Self.colorEstado(clave, ac: equipo.esAC)
        let e = climate.flatMap { casa.e($0) }
        let temp: Double? = equipo.esAC ? (est?.num("temperatura") ?? e?.num("current_temperature"))
            : (circ?.temp.flatMap { casa.e($0)?.numero } ?? casa.tempAhora(climate))
        let consigna: Double? = equipo.esAC ? est?.num("consigna") : e?.num("temperature")
        let umbral: Double? = equipo.esAC ? est?.num("umbral") : nil
        return Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label {
                        Text(equipo.esAC ? equipo.n : "Calefacción · \(circ?.nombre ?? "")").foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: equipo.esAC ? "air.conditioner.horizontal.fill" : "heater.vertical.fill")
                            .foregroundStyle(equipo.esAC ? Climatizacion.frio : Climatizacion.calor)
                    }
                    .font(.headline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer()
                    Pildora(texto: est?.estado ?? "–", color: color, icono: Self.icono(clave),
                            activo: ["enfriando", "calentando", "llama", "funcionando", "pide"].contains(clave))
                }
                // con el aviso arriba (unidad exterior, pausa) el motivo diría lo mismo
                if let m = est?.texto("motivo"), !m.isEmpty, !["exterior", "pausa", "ventana"].contains(clave) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: Self.icono(clave)).foregroundStyle(color).frame(width: 20)
                        Text(m).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        // 2026-12-06: qué sensores entraron, del propio cálculo de HA (atributo `fuente` del estado del A/C)
                        Text(equipo.esAC ? "Pieza" + (est?.texto("fuente").map { " (\($0))" } ?? "") : "Pieza · \(circ?.nombre ?? "")")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(temp.map { Fmt.num($0, 1) } ?? "–").font(.system(size: 42, weight: .bold, design: .rounded)).monospacedDigit()
                            Text("°").font(.title2.weight(.medium)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let consigna {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(equipo.esAC ? "Confort · prende a" : "Consigna").font(.caption).foregroundStyle(.secondary)
                            Button { ajustando = true } label: {
                                HStack(spacing: 5) {
                                    Text(umbral.map { "\(Fmt.num(consigna, 1)) · \(Fmt.num($0, 1))°" } ?? "\(Fmt.num(consigna, 1))°")
                                    if equipo.consigna_h != nil { Image(systemName: "slider.horizontal.3").font(.caption2) }
                                }
                                .font(.subheadline.bold())
                                .padding(.horizontal, 13).padding(.vertical, 7)
                                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(equipo.esAC ? Climatizacion.frio : Climatizacion.calor)
                            }
                            .buttonStyle(.plain).disabled(equipo.consigna_h == nil)
                            .sheet(isPresented: $ajustando) { AjusteConfort(equipo: equipo).environment(casa).presentationDetents([.height(260)]) }
                        }
                    }
                }
                if let temp, let consigna {
                    BarraConsigna(valor: temp, consigna: consigna, umbral: umbral, rango: equipo.esAC ? 16...30 : 10...28,
                                  colorConsigna: equipo.esAC ? Climatizacion.frio : Climatizacion.calor)
                }
                if !equipo.esAC, let llega = llegaEn(temp: temp, consigna: consigna) {
                    Label(llega, systemImage: "timer").font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                potenciaViva
                fichas
            }
        }
    }

    private func llegaEn(temp: Double?, consigna: Double?) -> String? {
        guard let temp, let consigna, consigna - temp >= 0.3, let t = circ?.termico.flatMap({ casa.e($0) }) else { return nil }
        if let m = t.numero, m > 0 { return "Llega a \(Fmt.num(consigna, 1))° en ~\(TermicoTarjeta.duracion(m)) (modelo aprendido)" }
        if let r = t.num("calienta_c_h"), r > 0.05 { return "Llega a \(Fmt.num(consigna, 1))° en ~\(TermicoTarjeta.duracion((consigna - temp) / r * 60))" }
        return nil
    }

    private var selectorCircuito: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(equipo.circuitos, id: \.e) { c in
                    let sel = c.e == circ?.e
                    let pide = casa.calentando(c.e) || casa.e(c.accion)?.texto("hvac_action") == "heating"
                    Button { withAnimation(.snappy) { circuito = c.e } } label: {
                        HStack(spacing: 5) {
                            if pide { Image(systemName: "flame.fill").font(.caption2).foregroundStyle(Climatizacion.calor) }
                            Text(c.nombre).lineLimit(1)
                            Text(Fmt.grados(casa.tempAhora(c.e))).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.subheadline.weight(sel ? .semibold : .regular))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(sel ? Climatizacion.calor.opacity(0.15) : Color.secondary.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.tocable)
                }
            }
        }
    }

    // MARK: 3. modo y control

    @ViewBuilder private var modo: some View {
        if equipo.esAC {
            if let m = equipo.modo { ModoSmartManual(entidad: m) }
        } else if let cc = casa.manifiesto?.clima?.casa {
            CalefaccionCasa(cfg: cc)
        } else if let nube = equipo.nube, !nube.isEmpty {
            CasaTado(nube: nube)
        }
    }

    @ViewBuilder private var control: some View {
        if equipo.esAC, let ac = equipo.e {
            VStack(spacing: 10) {
                AireAcondicionado(entidad: ac)
                if let aj = casa.manifiesto?.clima?.ajustes_ac {
                    DisclosureGroup("Ajustes del programa") { ProgramaAC(ajustes: aj).padding(.top, 6) }
                        .font(.subheadline).padding(.horizontal, 4)
                }
            }
        } else if let c = circ {
            VStack(spacing: 10) {
                Termostato(nombre: c.nombre, entidad: c.e)
                if casa.tado(c.e) != nil { TadoPiezaTarjeta(entidad: c.e) }
            }
        }
    }

    // MARK: 4. potencia en vivo

    @ViewBuilder private var potenciaViva: some View {
        if let id = idVivo, let w = casa.e(id)?.numero {
            let (texto, color): (String, Color) = {
                if equipo.esAC {
                    if casa.e(equipo.enchufe)?.estado != "on" { return ("Unidad exterior sin corriente", .secondary) }
                    return w > equipo.on_w ? ("Unidad exterior · compresor", Climatizacion.frio) : ("Unidad exterior en reposo", .secondary)
                }
                let llama = equipo.llama_w ?? 100, bomba = equipo.bomba_w ?? 40
                return w > llama ? ("Caldera quemando", Climatizacion.calor) : w > bomba ? ("Bomba sin llama", Color.hogar("amber"))
                    : ("Caldera en reposo", .secondary)
            }()
            PotenciaVivaClima(watts: w, texto: texto, color: color, historia: vivo, tope: equipo.esAC ? 1500 : 200)
        }
    }

    // MARK: 5. fichas

    @ViewBuilder private var fichas: some View {
        if let s = serie {
            let pr = s.proyecciones(.costo)
            VStack(alignment: .leading, spacing: 12) {
                    GrillaFichas {
                        boton(.horas) { Ficha(icono: "mdi:clock-outline", valor: "\(Fmt.num(s.total(.day, .horas), 1)) h",
                                             etiqueta: equipo.esAC ? "Compresor" : "Calefacción", color: .blue) }
                        boton(.ciclos) { Ficha(icono: "mdi:sync", valor: Fmt.num(s.total(.day, .ciclos)), etiqueta: "Ciclos", color: .purple) }
                        boton(.energia) { Ficha(icono: equipo.esAC ? "mdi:lightning-bolt" : "mdi:fire",
                                               valor: "\(Fmt.num(s.total(.day, .energia), 1)) kWh",
                                               etiqueta: equipo.esAC ? "Electricidad" : "Gas", color: .orange) }
                        boton(.costo) { Ficha(icono: "mdi:cash", valor: Fmt.pesos(s.total(.day, .costo)), etiqueta: "Costo", color: .green) }
                    }
                    Button { detalle = .costo } label: {
                        HStack(spacing: 8) {
                            ForEach([("Mes", s.total(.month, .costo)), ("Fin de mes", pr.mes), ("Fin de año", pr.anio)], id: \.0) { it in
                                VStack(spacing: 4) {
                                    Icono(nombre: "mdi:cash", tam: 14).foregroundStyle(.green)
                                    Text(Fmt.pesos(it.1)).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                                    Text(it.0).font(.caption2).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                    .buttonStyle(.tocable)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func boton<V: View>(_ m: SerieEquipo.Metrica, @ViewBuilder _ v: () -> V) -> some View {
        Button { detalle = m } label: { v() }.buttonStyle(.tocable)
    }

    // MARK: 7. aprendizaje

    @ViewBuilder private var aprendizaje: some View {
        if !equipo.esAC {
            if let t = circ?.termico, casa.e(t) != nil { TermicoTarjeta(entidad: t) }
            if let a = equipo.anticipo.flatMap({ casa.e($0) }), let d = a.texto("detalle"), !d.isEmpty {
                Tarjeta(padding: 12) {
                    Label("Para una llegada programada: partir \(TermicoTarjeta.duracion(a.numero ?? 0)) antes · \(d)", systemImage: "car.fill")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if let s = serie {
            let u = s.usoTipico()
            Tarjeta(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Uso típico").font(.subheadline.bold())
                        Spacer()
                        InfoBoton(texto: "Últimos 30 días: cuántos días se usó (al menos 15 min de compresor) y, en esos días, el promedio de horas "
                                         + "de compresor, kWh y costo con la tarifa de cada hora.", titulo: "Uso típico")
                    }
                    if u.dias == 0 {
                        Text("Sin uso en los últimos 30 días.").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 8) {
                            dato("\(u.dias)", "días de uso")
                            dato("\(Fmt.num(u.h, 1)) h", "por día")
                            dato("\(Fmt.num(u.kwh, 1)) kWh", "por día")
                            dato(Fmt.pesos(u.p), "por día")
                        }
                    }
                }
            }
        }
    }

    private func dato(_ v: String, _ t: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Climatizacion.frio.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var nota: String {
        equipo.esAC
            ? "Estado y motivo: Home Assistant (clima_terralta). La temperatura es la que usa la automatización para decidir"
              + (equipo.id == "ac_master" ? " (promedio del Qingping y el Netatmo del Master)" : "") + ". Potencia y kWh: la parte de la "
              + "unidad exterior que le toca a este split. Costo: kWh × la tarifa de cada hora. Fin de año: los meses que faltan según el "
              + "mismo mes del año pasado (sin historia, al ritmo de los últimos 30 días)."
            : "Estado y motivo: la caldera medida por su Shelly (llama, bomba, reposo) y qué termostatos piden calor. Gas y costo: el "
              + "modelo de gas de la casa (solo calefacción; el agua caliente va aparte). Horas y ciclos: con gas de calefacción. "
              + "«Llega en» sale del modelo térmico de cada circuito, que guarda cada calentamiento."
    }

    static func color(_ clave: String) -> Color {
        switch clave {
        case "enfriando": Climatizacion.frio
        case "calentando", "llama", "pide": Climatizacion.calor
        case "ventilando": Climatizacion.ventilacion
        case "agua", "bomba": Color.hogar("amber")
        case "pausa", "ventana": Color.hogar("teal")
        case "exterior", "senal": Color.hogar("red")
        default: .secondary
        }
    }

    /// El color del estado; en reposo/apagado el del equipo, tenue (como «En espera» del deshumidificador): A/C azul, calefacción
    /// naranja (el rojo queda para calentando y para las fallas)
    static func colorEstado(_ clave: String, ac: Bool) -> Color {
        let c = color(clave)
        return c == .secondary ? (ac ? Climatizacion.frio : Color.hogar("orange")) : c
    }

    static func icono(_ clave: String) -> String {
        switch clave {
        case "enfriando": "snowflake"
        case "calentando", "llama", "pide": "flame.fill"
        case "ventilando": "fan.fill"
        case "agua": "drop.fill"
        case "bomba": "arrow.triangle.2.circlepath"
        case "pausa", "ventana": "window.vertical.open"
        case "exterior": "powerplug.portrait"
        case "senal": "wifi.slash"
        case "frost_guard": "snowflake.circle"
        case "away": "house"
        case "apagado", "apagada": "power"
        default: "clock"
        }
    }
}

// MARK: - pestaña «Detalle» de Clima

/// Clima › Detalle (1.4.1): un selector con cada equipo y su panel completo en la misma pestaña (como «Deshum.» en Marbella).
struct PanelesClima: View {
    @Environment(Casa.self) private var casa
    let equipos: [Manifiesto.Clima.Equipo]
    let deshum: Bool
    @State private var sel = ProcessInfo.processInfo.environment["HOGAR_EQUIPO"] ?? ""

    var body: some View {
        let ids = (deshum ? ["deshum"] : []) + equipos.map(\.id)
        let actual = ids.contains(sel) ? sel : (ids.first ?? "")
        VStack(spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ids, id: \.self) { id in chip(id, activo: id == actual) }
                }
            }
            if actual == "deshum" {
                DeshumidificadorNativoView()
            } else if let q = equipos.first(where: { $0.id == actual }) {
                ClimaDetalle(equipo: q, inicial: q.e ?? q.circuitos.first?.e ?? "").id(q.id).environment(Navegador())
            }
        }
    }

    private func chip(_ id: String, activo: Bool) -> some View {
        let q = equipos.first { $0.id == id }
        let est = q.flatMap { casa.e($0.estado) }
        let clave = est?.texto("clave") ?? ""
        let color = id == "deshum" ? Color.hogar("blue") : ClimaDetalle.colorEstado(clave, ac: q?.esAC == true)
        let nombre = id == "deshum" ? "Deshumidificador" : (q?.n ?? id)
        let icono = id == "deshum" ? "humidity.fill" : q?.esAC == true ? "air.conditioner.horizontal.fill" : "heater.vertical.fill"
        return Button { withAnimation(.snappy) { sel = id } } label: {
            HStack(spacing: 6) {
                Image(systemName: icono).font(.caption).foregroundStyle(activo ? .white : color)
                Text(nombre).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let e = est, id != "deshum" { Text(e.estado).font(.caption).opacity(0.8).lineLimit(1) }
            }
            .foregroundStyle(activo ? Color.white : Color.primary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(activo ? AnyShapeStyle(color.gradient)
                               : AnyShapeStyle(Color.secondary.opacity(0.1)), in: Capsule())
        }
        .buttonStyle(.tocable)
    }
}

// MARK: - piezas del panel

struct EnClimaDetalleKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// dentro del panel de un equipo: el ícono del termostato/A/C no vuelve a abrir el mismo panel
    var enClimaDetalle: Bool {
        get { self[EnClimaDetalleKey.self] }
        set { self[EnClimaDetalleKey.self] = newValue }
    }
}

struct Pildora: View {
    let texto: String
    let color: Color
    var icono: String? = nil
    var activo = false
    var body: some View {
        HStack(spacing: 5) {
            if activo, let icono {
                Image(systemName: icono).font(.caption2.weight(.bold)).foregroundStyle(color).symbolEffect(.pulse, options: .repeating)
            } else {
                Circle().fill(color).frame(width: 8, height: 8)
            }
            Text(texto).font(.caption.weight(.bold)).foregroundStyle(color).lineLimit(1)
        }
        .padding(.horizontal, 13).padding(.vertical, 5)
        .background(color.opacity(activo ? 0.16 : 0.08), in: Capsule())
    }
}

struct AvisoClima: View {
    let icono: String
    let color: Color
    let titulo: String
    let texto: String
    let boton: (String, () -> Void)?
    var body: some View {
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icono).font(.title3).foregroundStyle(color).frame(width: 26)
                    HStack(spacing: 2) {
                        Text(titulo).font(.subheadline.bold())
                        if !texto.isEmpty { InfoBoton(texto: texto, titulo: titulo) }
                    }
                    Spacer(minLength: 0)
                }
                if let b = boton {
                    Button(action: b.1) { Text(b.0).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(color)
                }
            }
        }
    }
}

/// Barra de la temperatura de la pieza con la consigna (y el umbral que prende el A/C).
struct BarraConsigna: View {
    let valor: Double
    let consigna: Double
    let umbral: Double?
    let rango: ClosedRange<Double>
    let colorConsigna: Color
    var body: some View {
        let pos = { (v: Double) in CGFloat(min(max((v - rango.lowerBound) / (rango.upperBound - rango.lowerBound), 0), 1)) }
        VStack(spacing: 6) {
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: [Climatizacion.frio.opacity(0.35), .green.opacity(0.3), Climatizacion.calor.opacity(0.4)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 10)
                    Rectangle().fill(colorConsigna).frame(width: 2.5, height: 16).offset(x: pos(consigna) * w - 1.25)
                    if let umbral {
                        Rectangle().fill(Color.hogar("amber")).frame(width: 2.5, height: 16).offset(x: pos(umbral) * w - 1.25)
                    }
                    Circle().fill(Color.white).frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                        .overlay(Circle().stroke(Color.primary.opacity(0.7), lineWidth: 3))
                        .offset(x: pos(valor) * w - 7)
                }
            }
            .frame(height: 16)
            HStack {
                Text("\(Int(rango.lowerBound))°").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text(umbral == nil ? "Consigna \(Fmt.num(consigna, 1))°" : "Confort \(Fmt.num(consigna, 1))°").font(.caption2.bold()).foregroundStyle(colorConsigna)
                if let umbral { Text("Prende \(Fmt.num(umbral, 1))°").font(.caption2.bold()).foregroundStyle(Color.hogar("amber")) }
                Spacer()
                Text("\(Int(rango.upperBound))°").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// Smart | Manual del A/C (input_select): Manual = ninguna automatización lo toca.
struct ModoSmartManual: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    var body: some View {
        let actual = casa.e(entidad)?.estado ?? "Smart"
        Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Modo", systemImage: actual == "Manual" ? "hand.raised.fill" : "wand.and.stars")
                        .font(.subheadline.bold()).foregroundStyle(.primary)
                    Spacer()
                    InfoBoton(texto: "Smart: la casa lo prende al llegar, al acercarte (pre-enfriar) y con calor en casa, lo ajusta (escalonado) "
                                     + "y lo apaga al llegar a la consigna. Manual: ninguna automatización lo toca hasta que vuelvas a Smart; "
                                     + "siguen la pausa por ventana abierta y el apagado al armar la alarma en ausente.", titulo: "Modo del A/C")
                }
                SelectorVidrio(opciones: [("Smart", "Smart"), ("Manual", "Manual")],
                               seleccion: Binding(get: { actual }, set: {
                                   casa.servicio("input_select", "select_option", entidad: entidad, datos: ["option": $0])
                               }))
            }
        }
    }
}

/// Toda la casa (tado X por la nube): Programa (auto en cada pieza) o Apagada.
struct CasaTado: View {
    @Environment(Casa.self) private var casa
    let nube: [String]
    var body: some View {
        let apagadas = nube.filter { casa.e($0)?.estado == "off" }.count
        Tarjeta(padding: 12) {
            HStack(spacing: 10) {
                Icono(nombre: "mdi:home-thermometer-outline", tam: 20).foregroundStyle(.secondary).frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Calefacción · casa")
                    Text(apagadas == nube.count ? "Toda la casa apagada" : apagadas == 0 ? "Todas las piezas en su programa"
                         : "\(apagadas) de \(nube.count) piezas apagadas").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button("Programa en todas") { casa.servicio("climate", "set_hvac_mode", entidad: nube.joined(separator: ","), datos: ["hvac_mode": "auto"]) }
                    Button("Apagar todas", role: .destructive) { casa.servicio("climate", "set_hvac_mode", entidad: nube.joined(separator: ","), datos: ["hvac_mode": "off"]) }
                } label: { Text("Cambiar").font(.subheadline.weight(.semibold)) }
                .botonVidrio()
            }
        }
    }
}

struct PotenciaVivaClima: View {
    let watts: Double
    let texto: String
    let color: Color
    let historia: [Casa.Punto]
    let tope: Double
    var body: some View {
        let puntos = historia.map { ($0.t, $0.v) } + [(Date(), watts)]
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Image(systemName: "bolt.fill").font(.caption).foregroundStyle(color)
                    Text("\(Int(watts.rounded()))").font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit().contentTransition(.numericText()).animation(.default, value: watts)
                    Text("W").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                Text(texto).font(.caption).foregroundStyle(color).lineLimit(1)
            }
            .fixedSize()
            Chart {
                ForEach(Array(puntos.enumerated()), id: \.offset) { _, p in
                    AreaMark(x: .value("Hora", p.0), y: .value("W", p.1)).interpolationMethod(.stepEnd)
                        .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Hora", p.0), y: .value("W", p.1)).interpolationMethod(.stepEnd)
                        .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            .chartXScale(domain: Date().addingTimeInterval(-3600)...Date())
            .chartYScale(domain: 0...max(tope, (puntos.map(\.1).max() ?? 0) * 1.1))
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .frame(height: 40)
            .overlay(alignment: .bottomTrailing) { Text("última hora").font(.caption2).foregroundStyle(.tertiary).offset(y: 12) }
        }
        .padding(.bottom, 6)
    }
}

// MARK: - 6. correlación

struct CorrelacionClima: View {
    @Environment(Casa.self) private var casa
    let equipo: Manifiesto.Clima.Equipo
    let circuito: Manifiesto.Clima.Equipo.Circuito?
    @State private var dias = 1
    @State private var temp: [Casa.Punto]?
    @State private var consigna: [Casa.Punto] = []
    @State private var exterior: [Casa.Punto] = []
    @State private var bandas: [(Date, Date)] = []
    @State private var seleccion: Date?
    // A/C (1.17.0): setpoint del equipo por tramos encendidos (tramo, t, °C) y los cambios (ClimaCambios.swift)
    @State private var setpoint: [(Int, Date, Double)] = []
    @State private var cambiosHist: [CambioAC] = []

    private var cambios: [CambioAC] {
        guard let b = equipo.bitacora, let ev = casa.e(b)?.attrs["eventos"] as? [[String: Any]] else { return cambiosHist }
        return CambioAC.conOrigen(cambiosHist, eventos: ev, clave: String(equipo.id.dropFirst(3)))
    }

    private var climate: String? { equipo.esAC ? equipo.e : circuito?.e }

    var body: some View {
        VStack(spacing: 16) {
            tarjeta
            if equipo.esAC, temp != nil { CambiosAC(cambios: cambios, dias: dias) }
        }
        .task { if let b = equipo.bitacora { await casa.suscribirExtra([b]) } }
    }

    private var tarjeta: some View {
        Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("¿Cumple?").font(.subheadline.bold())
                        Text(subtitulo).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer()
                    SelectorVidrio(opciones: [(1, "Hoy"), (7, "Semana")], seleccion: $dias, compacto: true).frame(width: 160)
                }
                if let temp {
                    if temp.isEmpty { Text("Sin datos de temperatura.").font(.footnote).foregroundStyle(.secondary).frame(height: 60) }
                    else { grafico(temp).frame(height: 220); leyenda }
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 220) }
            }
        }
        .task(id: "\(dias)-\(circuito?.e ?? "")-\(casa.fase == .conectada)") {
            guard casa.fase == .conectada else { return }
            temp = nil
            await cargar()
        }
    }

    private var subtitulo: String {
        guard let s = seleccion, let temp else { return "Temperatura vs consigna, con el equipo encendido" }
        let v = temp.min { abs($0.t.timeIntervalSince(s)) < abs($1.t.timeIntervalSince(s)) }?.v
        let c = consigna.last { $0.t <= s }?.v
        let on = bandas.contains { $0.0 <= s && s <= $0.1 }
        let sp = setpoint.last { $0.1 <= s }.flatMap { p in setpoint.contains { $0.0 == p.0 && $0.1 >= s } ? p.2 : nil }
        let cerca = cambios.filter { abs($0.t.timeIntervalSince(s)) <= (dias == 1 ? 600 : 3600) }
            .min { abs($0.t.timeIntervalSince(s)) < abs($1.t.timeIntervalSince(s)) }
        return "\(s.formatted(.dateTime.weekday(.abbreviated).hour().minute())) · \(Fmt.grados(v))" + (c.map { " · consigna \(Fmt.grados($0))" } ?? "")
            + (sp.map { " · equipo \(Fmt.grados($0))" } ?? "") + (on ? " · encendido" : "")
            + (cerca.map { " · \($0.texto) (\($0.quien ?? "—"))" } ?? "")
    }

    private func cargar() async {
        let horas = Double(dias * 24), desde = Date().addingTimeInterval(-horas * 3600)
        let periodo = dias == 1 ? "5minute" : "hour"
        let tempSensor = equipo.esAC ? equipo.temp : circuito?.temp
        let ids = [tempSensor, equipo.esAC ? equipo.consigna : nil, equipo.exterior, equipo.potencia].compactMap { $0 }
        async let st = casa.estadisticas(ids, desde: desde, periodo: periodo, tipo: "mean")
        var h: [String: [(Date, String)]] = [:]
        if let c = climate { h = await casa.historialAtributos(c, ["current_temperature", "temperature"], horas: horas) }
        if equipo.esAC, let c = climate {
            let filas = await casa.historialClima(c, horas: horas)
            cambiosHist = CambioAC.desde(filas).filter { $0.t >= desde }
            // setpoint mientras el equipo enfría/calienta (no apagado ni solo ventilador): un tramo por encendido
            var out: [(Int, Date, Double)] = [], tramo = 0, ult: Double?
            for f in filas where !["unavailable", "unknown"].contains(f.estado) {
                let on = ["cool", "heat", "dry", "auto", "heat_cool"].contains(f.estado)
                if on, let v = f.sp { out.append((tramo, max(f.t, desde), v)); ult = v }
                else if !on, let u = ult { out.append((tramo, f.t, u)); tramo += 1; ult = nil }
            }
            if let u = ult { out.append((tramo, Date(), u)) }
            setpoint = out.filter { $0.1 >= desde }
        }
        let s = await st
        func pts(_ xs: [(Date, String)]?) -> [Casa.Punto] { (xs ?? []).compactMap { x in Double(x.1).map { Casa.Punto(t: x.0, v: $0) } } }
        var t = tempSensor.flatMap { s[$0] } ?? []
        if t.isEmpty { t = Casa.reducir(pts(h["current_temperature"])) }
        temp = t.filter { (-10...45).contains($0.v) }
        let cSensor = equipo.esAC ? equipo.consigna.flatMap { s[$0] } : nil
        consigna = cSensor ?? pts(h["temperature"])
        exterior = equipo.exterior.flatMap { s[$0] } ?? []
        // franjas: el equipo (A/C: su parte del compresor; calefacción: gas de calefacción) por sobre su umbral
        let pw = s[equipo.potencia] ?? []
        var out: [(Date, Date)] = [], ini: Date?
        let paso: TimeInterval = dias == 1 ? 300 : 3600
        for p in pw {
            if p.v > equipo.on_w { if ini == nil { ini = p.t } }
            else if let i = ini { out.append((i, p.t)); ini = nil }
        }
        if let i = ini, let u = pw.last { out.append((i, u.t.addingTimeInterval(paso))) }
        bandas = out
    }

    private func grafico(_ temp: [Casa.Punto]) -> some View {
        let color = equipo.esAC ? Climatizacion.frio : Climatizacion.calor
        let vs = temp.map(\.v) + consigna.map(\.v) + exterior.map(\.v)
        let lo = ((vs.min() ?? 15) - 1).rounded(.down), hi = ((vs.max() ?? 25) + 1).rounded(.up)
        let desde = Date().addingTimeInterval(-Double(dias) * 86400)
        let cons = consigna.isEmpty ? [] : [Casa.Punto(t: max(desde, consigna.first!.t), v: consigna.first!.v)] + consigna.dropFirst() + [Casa.Punto(t: Date(), v: consigna.last!.v)]
        return Chart {
            ForEach(Array(bandas.enumerated()), id: \.offset) { _, b in
                RectangleMark(xStart: .value("Desde", max(b.0, desde)), xEnd: .value("Hasta", b.1), yStart: .value("lo", lo), yEnd: .value("hi", hi))
                    .foregroundStyle(LinearGradient(colors: [Color.purple.opacity(0.32), Color.purple.opacity(0.08)], startPoint: .top, endPoint: .bottom))
            }
            ForEach(exterior) { p in
                LineMark(x: .value("Hora", p.t), y: .value("°C", p.v), series: .value("s", "Exterior"))
                    .foregroundStyle(Color.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1.2, dash: [2, 3]))
                    .interpolationMethod(.monotone)
            }
            ForEach(Array(cons.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("Hora", p.t), y: .value("°C", p.v), series: .value("s", "Consigna"))
                    .foregroundStyle(Color.green).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .interpolationMethod(.stepEnd)
            }
            ForEach(temp) { p in
                AreaMark(x: .value("Hora", p.t), yStart: .value("lo", lo), yEnd: .value("°C", p.v), series: .value("s", "Área"))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.10), color.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
            }
            // setpoint del equipo (1.17.0), recortado al rango del gráfico (16 °C del escalonado quedaría fuera de escala)
            ForEach(Array(setpoint.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("Hora", p.1), y: .value("°C", min(max(p.2, lo), hi)), series: .value("s", "Equipo \(p.0)"))
                    .foregroundStyle(Color.primary.opacity(0.45)).lineStyle(StrokeStyle(lineWidth: 1.3))
                    .interpolationMethod(.stepEnd)
            }
            ForEach(cambios.filter { $0.t >= desde }) { c in
                PointMark(x: .value("Hora", c.t), y: .value("°C", hi - (hi - lo) * 0.04))
                    .foregroundStyle(c.color).symbolSize(16)
            }
            ForEach(temp) { p in
                LineMark(x: .value("Hora", p.t), y: .value("°C", p.v), series: .value("s", "Pieza"))
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let seleccion {
                RuleMark(x: .value("Hora", seleccion)).foregroundStyle(Color.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
        }
        .chartXSelection(value: $seleccion)
        .chartXScale(domain: desde...Date())
        .chartYScale(domain: lo...hi)
        .chartXAxis {
            AxisMarks(values: .stride(by: dias == 1 ? .hour : .day, count: dias == 1 ? 6 : 1)) { _ in
                AxisGridLine(); AxisValueLabel(format: dias == 1 ? .dateTime.hour() : .dateTime.weekday(.abbreviated))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { v in
                AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text("\(Fmt.num(d))°").font(.caption2) } }
            }
        }
    }

    private var leyenda: some View {
        let color = equipo.esAC ? Climatizacion.frio : Climatizacion.calor
        return ViewThatFits(in: .horizontal) { leyendaFila(color, 11).font(.caption); leyendaFila(color, 6).font(.caption2) }
    }

    private func leyendaFila(_ color: Color, _ esp: CGFloat) -> some View {
        HStack(spacing: esp) {
            item(Capsule().fill(color).frame(width: 14, height: 4), "Pieza")
            item(Rectangle().fill(Color.green).frame(width: 14, height: 2), equipo.esAC ? "Confort" : "Consigna")
            if equipo.esAC, !setpoint.isEmpty { item(Rectangle().fill(Color.primary.opacity(0.45)).frame(width: 14, height: 1.5), "Equipo") }
            if !exterior.isEmpty { item(Rectangle().fill(Color.secondary).frame(width: 14, height: 1.5), "Exterior") }
            item(RoundedRectangle(cornerRadius: 2).fill(Color.purple.opacity(0.4)).frame(width: 14, height: 10), equipo.esAC ? "Compresor" : "Caldera")
        }
        .frame(maxWidth: .infinity)
    }

    private func item<V: View>(_ v: V, _ t: String) -> some View {
        HStack(spacing: 4) { v; Text(t).foregroundStyle(.secondary).lineLimit(1).fixedSize() }
    }
}

// MARK: - detalle por métrica

struct EquipoDetalle: View {
    @Environment(Casa.self) private var casa
    let equipo: Manifiesto.Clima.Equipo
    let metrica: SerieEquipo.Metrica
    let serie: SerieEquipo?
    @State private var rango: Calendar.Component = .day
    @State private var seleccion: Date?

    private var titulo: String {
        switch metrica {
        case .horas: equipo.esAC ? "Tiempo del compresor" : "Tiempo calentando"
        case .ciclos: "Ciclos"
        case .energia: equipo.esAC ? "Electricidad" : "Gas de calefacción"
        case .costo: "Costo"
        }
    }
    private var color: Color { [.horas: Color.blue, .ciclos: .purple, .energia: .orange, .costo: .green][metrica] ?? .blue }

    private func texto(_ v: Double) -> String {
        switch metrica {
        case .horas: "\(Fmt.num(v, 1)) h"
        case .ciclos: Fmt.num(v)
        case .energia: "\(Fmt.num(v, v < 10 ? 2 : 1)) kWh"
        case .costo: Fmt.pesos(v)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let s = serie {
                    Tarjeta(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Acumulado").font(.subheadline.bold())
                            fila([("Esta hora", s.total(.hour, metrica)), ("Hoy", s.total(.day, metrica)),
                                  ("Este mes", s.total(.month, metrica)), ("Este año", s.total(.year, metrica))])
                            if metrica == .costo || metrica == .energia {
                                let pr = s.proyecciones(metrica)
                                HStack(spacing: 2) {
                                    Text("Proyección").font(.subheadline.bold())
                                    if !pr.conHistoria { InfoBoton(texto: "Sin datos del año pasado: los meses que faltan van al ritmo de los últimos 30 días.") }
                                }
                                .padding(.top, 4)
                                fila([("Fin de mes", pr.mes), ("Fin de año", pr.anio)])
                            }
                        }
                    }
                    Tarjeta(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            SelectorVidrio(opciones: [(Calendar.Component.hour, "Hora"), (.day, "Día"), (.month, "Mes"), (.year, "Año")], seleccion: $rango)
                            grafico(s)
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(titulo).navigationBarTitleDisplayMode(.inline)
    }

    private func fila(_ items: [(String, Double)]) -> some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.0) { it in
                VStack(spacing: 4) {
                    Text(texto(it.1)).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text(it.0).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func grafico(_ s: SerieEquipo) -> some View {
        let cal = Calendar.current
        let cuantas = [Calendar.Component.hour: 24, .day: 30, .month: 12, .year: 5][rango] ?? 30
        let d = Dictionary(s.agrupar(rango == .hour ? s.finos : s.horarios, rango, metrica).map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
        var serie: [(Date, Double)] = []
        var t = cal.dateInterval(of: rango, for: Date())?.start ?? Date()
        for _ in 0..<cuantas {
            serie.insert((t, d[t] ?? 0), at: 0)
            t = cal.date(byAdding: rango, value: -1, to: t) ?? t
        }
        let sel = seleccion.flatMap { x in serie.min { abs($0.0.timeIntervalSince(x)) < abs($1.0.timeIntervalSince(x)) } }
        let formato: Date.FormatStyle = rango == .hour ? .dateTime.hour() : rango == .day ? .dateTime.day().month(.abbreviated)
            : rango == .month ? .dateTime.month(.abbreviated) : .dateTime.year()
        return VStack(alignment: .leading, spacing: 8) {
            Text(sel.map { "\($0.0.formatted(formato)) · \(texto($0.1))" } ?? "Total \(texto(serie.reduce(0) { $0 + $1.1 }))")
                .font(.caption.bold()).foregroundStyle(sel == nil ? .secondary : color)
            Chart {
                ForEach(serie, id: \.0) { p in
                    BarMark(x: .value("Tramo", p.0, unit: rango), y: .value(titulo, p.1))
                        .foregroundStyle(color.gradient).opacity(sel == nil || sel?.0 == p.0 ? 1 : 0.4)
                }
            }
            .chartXSelection(value: $seleccion)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) { _ in AxisGridLine(); AxisValueLabel(format: formato) } }
            .frame(height: 240)
        }
    }
}


/// Confort y «prende a» de un A/C (2026-12-06, pedido del dueño: cambiarlos de forma permanente sin pedirlo): los input_number de
/// HA (sin `initial`: el valor queda guardado), de a 0,5 °C. «Prende a» nunca queda bajo el Confort.
struct AjusteConfort: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let equipo: Manifiesto.Clima.Equipo
    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if let c = equipo.consigna_h { fila("Confort", "Temperatura a la que lo mantiene", c, otro: nil) }
                if let u = equipo.umbral_h { fila("Prende a", "Se enciende solo desde esta temperatura", u, otro: equipo.consigna_h) }
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle(equipo.n).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
    }
    private func fila(_ titulo: String, _ ayuda: String, _ id: String, otro: String?) -> some View {
        let v = casa.e(id)?.numero ?? 0
        let minimo = otro.flatMap { casa.e($0)?.numero } ?? (casa.e(id)?.num("min") ?? 16)
        return Tarjeta(padding: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.subheadline.weight(.semibold))
                    Text(ayuda).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { poner(id, v - 0.5, min: minimo) } label: { Image(systemName: "minus.circle.fill").font(.title2) }
                Text("\(Fmt.num(v, 1))°").font(.title3.bold()).monospacedDigit().frame(minWidth: 56)
                Button { poner(id, v + 0.5, min: minimo) } label: { Image(systemName: "plus.circle.fill").font(.title2) }
            }
            .buttonStyle(.plain).foregroundStyle(Climatizacion.frio)
        }
    }
    private func poner(_ id: String, _ nv: Double, min minimo: Double) {
        let maximo = casa.e(id)?.num("max") ?? 30
        let v = Swift.min(Swift.max(nv, minimo), maximo)
        casa.servicio("input_number", "set_value", entidad: id, datos: ["value": v])
        // si sube el Confort por sobre «prende a», «prende a» sube con él
        if id == equipo.consigna_h, let u = equipo.umbral_h, let vu = casa.e(u)?.numero, vu < v {
            casa.servicio("input_number", "set_value", entidad: u, datos: ["value": v])
        }
    }
}
