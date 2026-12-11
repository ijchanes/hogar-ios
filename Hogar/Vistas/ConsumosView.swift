import SwiftUI
import Charts

/// Pestaña «Consumos» de Energía (2026-11-14, pedido del dueño): una ficha por categoría (iluminación, clima, calefacción,
/// agua caliente, lavado, secado, planchado, cocina, infraestructura…) con kWh y pesos del mes, cuánto pesa, comparación con el
/// mes anterior a la misma fecha y proyecciones. Los equipos salen del registro del sitio (`consumos` del manifiesto):
/// sumar un sensor = editar `consumos.json`, sin tocar la app. Equipos sin sensor: «Sin medir».
/// Electricidad: kWh de cada hora × precio de esa hora de la tarifa. Gas: costo del sensor de gas (estimado, con Metrobolsa).
@MainActor @Observable final class ConsumosDatos {
    /// kwh = solo electricidad; m3 = gas en su unidad (m³s Metrogas, m³ Gasco). Antes el gas sumaba kWh con la luz (2026-11-16)
    struct Horas { var kwh: [Date: Double] = [:]; var clp: [Date: Double] = [:]; var m3: [Date: Double] = [:]
                   var agua: [Date: Double] = [:] }   // m³ de agua potable (2026-11-21)
    var unidadGas = "m³s"
    var porEquipo: [String: Horas] = [:]
    var precioHoras: [Date: Double] = [:]
    var deptoKwh: [Date: Double] = [:]
    var potHoras: [String: [Date: Double]] = [:]   // potencia media por hora de los equipos con ciclos (lavado, secado)
    var wallboxClp: [Date: Double] = [:]   // costo del auto por hora (aparte, fuera de la dona)
    var wallboxKwh: [Date: Double] = [:]   // kWh del auto por hora (sesiones de la pestaña Wallbox)
    var luzClp: [Date: Double] = [:]       // costo de la luz del medidor sin el auto, por hora (energia:costo_casa)
    var precioActual = 185.0
    var inicioCarga = Date()
    var cargado = false
    /// 1.8.0 (pedido del dueño: «separar día, mes y año en toda Energía»): días desde el 1 de enero del año pasado, antes de la
    /// ventana por hora, en los MISMOS diccionarios (clave = inicio del día). Así `suma`, `reparto`, `wallbox`… valen para un año.
    var inicioLargo: Date?
    var cargadoLargo = false
    /// series acumuladas por rango (EnergiaLapso.swift); fuera de la observación: se llenan al dibujar
    @ObservationIgnored var cache: [String: Acumulado] = [:] { didSet { if cache.isEmpty { boletas = nil } } }
    /// la historia por boletas (1.11.1: se arma una vez por carga, no en cada dibujo)
    @ObservationIgnored var boletas: (dia: Date, s: [HistoriaBoletas.Servicio])?
    /// sitio de los datos cargados (1.2.1): al cambiar de casa se cargan de nuevo (en la 1.2.0 quedaban los del otro sitio)
    var sitio: String?
    /// 1.9.2 (2026-11-26): cada carga lleva su número y solo la última escribe. Dos cargas a la vez (la tarea de Energía y la de
    /// Consumos, o tirar para actualizar mientras cargaba) sumaban dos veces los días del año (`+=` en `cargarLargo`): el Año
    /// del Depto salió en $2,6 M en vez de $1,5 M
    @ObservationIgnored private var generacion = 0
    static let conCiclos: Set<String> = ["lavado", "secado", "planchado"]

    func cargar(_ casa: Casa, _ c: Manifiesto.Consumos) async {
        let clave = "\(casa.sitio)"
        generacion += 1
        let gen = generacion
        if sitio != clave { cargado = false; cargadoLargo = false; porEquipo = [:]; luzClp = [:]; wallboxClp = [:]; wallboxKwh = [:]; deptoKwh = [:] }
        let ahora = Date()
        // 2026-11-22: desde el inicio del mes anterior (o 35 días si es antes): con 35 días fijos «el mes anterior a la misma
        // fecha» quedaba con 5 días de datos y todas las flechas salían ▲ 300-400 %
        let cal = Calendar.current
        let mesAnt = cal.date(byAdding: .month, value: -1, to: cal.dateInterval(of: .month, for: ahora)!.start)!
        let desde = cal.startOfDay(for: min(ahora.addingTimeInterval(-86400 * 35), mesAnt))   // 1.8.0: al inicio del día (empalma con los días)
        inicioCarga = desde
        let eq = c.categorias.flatMap(\.equipos).flatMap { [$0] + ($0.partes ?? []) }.filter(\.conSensor)
        let ids = Array(Set(eq.flatMap(\.e)))
        let costos = eq.compactMap(\.costo) + eq.filter(\.esAgua).compactMap(\.volumen)
        async let a = casa.estadisticas(ids, desde: desde, periodo: "hour", tipo: "change", crudo: true)
        async let b = casa.estadisticas(costos + [c.precio], desde: desde, periodo: "hour", tipo: "change", crudo: true)
        async let p = casa.estadisticas([c.precio], desde: desde, periodo: "hour", tipo: "mean", crudo: true)
        async let d = casa.estadisticas(c.depto?.e ?? [], desde: desde, periodo: "hour", tipo: "change", crudo: true)
        async let wbq = casa.estadisticas(c.wallbox.map { [$0] } ?? [], desde: desde, periodo: "hour", tipo: "change", crudo: true)
        async let lzq = casa.estadisticas(c.luz.map { [$0] } ?? [], desde: desde, periodo: "hour", tipo: "change", crudo: true)
        async let wkq = casa.estadisticas(casa.manifiesto?.energia2?.kwh_wallbox.map { [$0] } ?? [], desde: desde, periodo: "hour", tipo: "change", crudo: true)
        // por equipo (`ciclos` del manifiesto, 2026-11-15: el lavavajillas pasó a Cocina) o por categoría (manifiestos anteriores)
        let ciclosEq = c.categorias.flatMap { cat in cat.equipos.filter { $0.ciclos == true || Self.conCiclos.contains(cat.id) } }
            .filter { !$0.p.isEmpty && $0.conSensor }
        async let w = casa.estadisticas(ciclosEq.flatMap(\.p), desde: ahora.addingTimeInterval(-86400 * 35), periodo: "hour", tipo: "mean", crudo: true)
        let (en, co, pr, dp, pw, wq, lz, wk) = await (a, b, p, d, w, wbq, lzq, wkq)
        guard gen == generacion else { return }   // otra carga empezó después: esa manda
        wallboxKwh = [:]
        for (_, pts) in wk { for pt in pts { wallboxKwh[pt.t, default: 0] += max(0, pt.v) } }
        luzClp = [:]
        for (_, pts) in lz { for pt in pts { luzClp[pt.t, default: 0] += max(0, pt.v) } }
        wallboxClp = [:]
        for (_, pts) in wq { for pt in pts { wallboxClp[pt.t, default: 0] += max(0, pt.v) } }
        deptoKwh = [:]
        for (_, pts) in dp { for pt in pts { deptoKwh[pt.t, default: 0] += max(0, pt.v) } }
        for q in ciclosEq { var m: [Date: Double] = [:]; for id in q.p { for pt in pw[id] ?? [] { m[pt.t, default: 0] += pt.v } }; potHoras[q.id] = m }
        let actual = casa.e(c.precio)?.numero ?? 185
        precioActual = actual
        let precio = Dictionary((pr[c.precio] ?? []).map { ($0.t, $0.v) }, uniquingKeysWith: { x, _ in x })
        precioHoras = precio
        var out: [String: Horas] = [:]
        unidadGas = c.gas?.unidad ?? "m³s"
        let kwhUnidad = c.gas?.kwh_unidad ?? 0
        for q in eq {
            var h = Horas()
            if q.esAgua {
                if let vid = q.volumen { for pt in co[vid] ?? [] { h.agua[pt.t, default: 0] += max(0, pt.v) } }
            } else if q.esGas {
                // gas: su volumen (kWh ÷ kWh por unidad); sin el factor (manifiesto viejo) no se muestra cantidad
                if kwhUnidad > 0 { for id in q.e { for pt in en[id] ?? [] { h.m3[pt.t, default: 0] += max(0, pt.v) / kwhUnidad } } }
            } else {
                for id in q.e { for pt in en[id] ?? [] { h.kwh[pt.t, default: 0] += max(0, pt.v) } }
            }
            if q.esGas || q.esAgua, let cid = q.costo {
                for pt in co[cid] ?? [] { h.clp[pt.t, default: 0] += max(0, pt.v) }
            } else {
                for (t, k) in h.kwh { h.clp[t] = k * (precio[t] ?? actual) }
            }
            out[q.id] = h
        }
        guard "\(casa.sitio)" == clave else { return }   // cambió de casa mientras cargaba: la otra carga manda
        porEquipo = out
        cache = [:]
        sitio = clave
        cargado = true
        cargadoLargo = false
        await cargarLargo(casa, c, eq: eq, hasta: desde, gen: gen)
    }

    /// Los días desde el 1 de enero del año pasado hasta `hasta` (donde parte la ventana por hora): año en curso, año anterior a
    /// la misma fecha y los meses que faltan según el año pasado (proyección). Estadísticas diarias de HA (livianas).
    private func cargarLargo(_ casa: Casa, _ c: Manifiesto.Consumos, eq: [Manifiesto.Consumos.Eq], hasta: Date, gen: Int) async {
        let clave = "\(casa.sitio)", cal = Calendar.current
        let anio = cal.component(.year, from: Date())
        guard let desde = cal.date(from: DateComponents(year: anio - 1, month: 1, day: 1)), desde < hasta else { cargadoLargo = true; return }
        let ids = Array(Set(eq.flatMap(\.e)))
        let costos = eq.compactMap(\.costo) + eq.filter(\.esAgua).compactMap(\.volumen)
        async let a = casa.estadisticas(ids, desde: desde, periodo: "day", tipo: "change", crudo: true)
        async let b = casa.estadisticas(costos, desde: desde, periodo: "day", tipo: "change", crudo: true)
        async let p = casa.estadisticas([c.precio], desde: desde, periodo: "day", tipo: "mean", crudo: true)
        async let d = casa.estadisticas(c.depto?.e ?? [], desde: desde, periodo: "day", tipo: "change", crudo: true)
        async let wbq = casa.estadisticas(c.wallbox.map { [$0] } ?? [], desde: desde, periodo: "day", tipo: "change", crudo: true)
        async let lzq = casa.estadisticas(c.luz.map { [$0] } ?? [], desde: desde, periodo: "day", tipo: "change", crudo: true)
        async let wkq = casa.estadisticas(casa.manifiesto?.energia2?.kwh_wallbox.map { [$0] } ?? [], desde: desde, periodo: "day", tipo: "change", crudo: true)
        let (en, co, pr, dp, wq, lz, wk) = await (a, b, p, d, wbq, lzq, wkq)
        guard gen == generacion, "\(casa.sitio)" == clave, sitio == clave else { return }
        for (_, pts) in wk { for pt in pts where pt.t < hasta { wallboxKwh[pt.t, default: 0] += max(0, pt.v) } }
        for (_, pts) in lz { for pt in pts where pt.t < hasta { luzClp[pt.t, default: 0] += max(0, pt.v) } }
        for (_, pts) in wq { for pt in pts where pt.t < hasta { wallboxClp[pt.t, default: 0] += max(0, pt.v) } }
        for (_, pts) in dp { for pt in pts where pt.t < hasta { deptoKwh[pt.t, default: 0] += max(0, pt.v) } }
        for pt in pr[c.precio] ?? [] where pt.t < hasta { precioHoras[pt.t] = pt.v }
        let kwhUnidad = c.gas?.kwh_unidad ?? 0
        for q in eq {
            var h = porEquipo[q.id] ?? Horas()
            if q.esAgua {
                if let vid = q.volumen { for pt in co[vid] ?? [] where pt.t < hasta { h.agua[pt.t, default: 0] += max(0, pt.v) } }
            } else if q.esGas {
                if kwhUnidad > 0 { for id in q.e { for pt in en[id] ?? [] where pt.t < hasta { h.m3[pt.t, default: 0] += max(0, pt.v) / kwhUnidad } } }
            } else {
                for id in q.e { for pt in en[id] ?? [] where pt.t < hasta { h.kwh[pt.t, default: 0] += max(0, pt.v) } }
            }
            if q.esGas || q.esAgua, let cid = q.costo {
                for pt in co[cid] ?? [] where pt.t < hasta { h.clp[pt.t, default: 0] += max(0, pt.v) }
            } else {
                for (t, k) in h.kwh where t < hasta { h.clp[t] = k * (precioHoras[t] ?? precioActual) }
            }
            porEquipo[q.id] = h
        }
        inicioLargo = desde
        cache = [:]
        cargadoLargo = true
    }

    /// Suma (kWh, $) de los equipos entre dos instantes. 1.11.1 (2026-11-26, «Energía tarda ~3 s»): con sumas acumuladas por
    /// equipo (búsqueda binaria, en caché hasta la próxima carga); antes recorría los ~2.100 días+horas de cada equipo en cada llamada
    func suma(_ eqs: [Manifiesto.Consumos.Eq], _ desde: Date, _ hasta: Date) -> (kwh: Double, clp: Double) {
        var k = 0.0, c = 0.0
        for q in eqs where porEquipo[q.id] != nil {
            k += serie(q.id, "kwh", \.kwh).suma(desde, hasta)
            c += serie(q.id, "clp", \.clp).suma(desde, hasta)
        }
        return (k, c)
    }

    /// serie acumulada de un campo de un equipo (en caché)
    func serie(_ id: String, _ campo: String, _ kp: KeyPath<Horas, [Date: Double]>) -> Acumulado {
        acumulado("eq\(campo):\(id)") { porEquipo[id]?[keyPath: kp] ?? [:] }
    }

    /// Volumen de gas de los equipos entre dos instantes (en `unidadGas`).
    func vol(_ eqs: [Manifiesto.Consumos.Eq], _ desde: Date, _ hasta: Date) -> Double {
        eqs.reduce(0) { a, q in a + serie(q.id, "m3", \.m3).suma(desde, hasta) }
    }

    /// m³ de agua potable de los equipos entre dos instantes.
    func aguaM3(_ eqs: [Manifiesto.Consumos.Eq], _ desde: Date, _ hasta: Date) -> Double {
        eqs.reduce(0) { a, q in a + serie(q.id, "agua", \.agua).suma(desde, hasta) }
    }

    /// «12 kWh», «0,049 m³s gas», «0,23 m³ agua» o combinados según lo que tengan los equipos.
    func cantidad(_ eqs: [Manifiesto.Consumos.Eq], _ desde: Date, _ hasta: Date) -> String {
        let k = suma(eqs.filter(\.esLuz), desde, hasta).kwh, g = vol(eqs, desde, hasta), a = aguaM3(eqs, desde, hasta)
        let hayE = eqs.contains(where: \.esLuz), hayG = eqs.contains(where: \.esGas), hayA = eqs.contains(where: \.esAgua)
        var p: [String] = []
        if hayE { p.append("\(kwhTexto(k)) kWh") }
        if hayG { p.append("\(Fmt.num(g, g < 1 ? 3 : 1)) \(unidadGas)\(hayA ? " gas" : "")") }
        if hayA { p.append("\(Fmt.num(a, a < 1 ? 3 : 1)) m³\(hayG ? " agua" : "")") }
        return p.joined(separator: " · ")
    }

    /// Cómo se compone el gasto (2026-11-21, pedido del dueño): por tipo (Agua · Electricidad · Gas), $ y cantidad.
    struct Parte: Identifiable { let id: String; let clp: Double; let cantidad: String; let icono: String; let color: Color }
    static let colorTipo: [String: Color] = ["Agua": .cyan, "Electricidad": Color.hogar("amber"), "Gas": Color.hogar("red")]
    func partes(_ eqs: [Manifiesto.Consumos.Eq], _ desde: Date, _ hasta: Date) -> [Parte] {
        ["Agua", "Electricidad", "Gas"].compactMap { t in
            let qs = eqs.filter { $0.tipo == t && $0.conSensor }
            guard !qs.isEmpty else { return nil }
            let c = suma(qs, desde, hasta).clp
            let cant: String
            switch t {
            case "Agua": let a = aguaM3(qs, desde, hasta); cant = "\(Fmt.num(a * 1000, 0)) L"
            case "Gas": let g = vol(qs, desde, hasta); cant = "\(Fmt.num(g, g < 1 ? 3 : 1)) \(unidadGas)"
            default: cant = "\(kwhTexto(suma(qs, desde, hasta).kwh)) kWh"
            }
            return Parte(id: t, clp: c, cantidad: cant, icono: t == "Agua" ? "drop.fill" : t == "Gas" ? "flame.fill" : "bolt.fill",
                         color: Self.colorTipo[t] ?? .gray)
        }
    }

    /// Hoy y últimos 30 días por tramo de tarifa (barata / media / cara según el precio de cada hora). nil si la tarifa es plana.
    struct Tramo: Identifiable { let id: String; var kwh = 0.0; var clp = 0.0 }
    func tramos(_ eqs: [Manifiesto.Consumos.Eq], desde ventana: Date? = nil) -> (lista: [Tramo], ahorro: Double)? {
        let ahora = Date(), desde = ventana ?? ahora.addingTimeInterval(-30 * 86400)
        // el precio «mediano» (para clasificar barata / media / cara) se toma de los últimos 30 días; la suma, de la ventana pedida
        let ps = precioHoras.filter { $0.key >= ahora.addingTimeInterval(-30 * 86400) }.map(\.value).sorted()
        guard ps.count > 48 else { return nil }
        let med = ps[ps.count / 2]
        guard (ps.last! - ps.first!) > med * 0.15 else { return nil }
        func nivel(_ p: Double) -> String { p < med * 0.9 ? "Barata" : (p > med * 1.1 ? "Cara" : "Media") }
        var t: [String: Tramo] = ["Barata": Tramo(id: "Barata"), "Media": Tramo(id: "Media"), "Cara": Tramo(id: "Cara")]
        for q in eqs where q.esLuz {
            guard let h = porEquipo[q.id] else { continue }
            for (hora, k) in h.kwh where hora >= desde {
                let n = nivel(precioHoras[hora] ?? med)
                t[n]!.kwh += k; t[n]!.clp += h.clp[hora] ?? 0
            }
        }
        let barata = t["Barata"]!, cara = t["Cara"]!
        let pB = barata.kwh > 0 ? barata.clp / barata.kwh : ps.first!, pC = cara.kwh > 0 ? cara.clp / cara.kwh : ps.last!
        return (["Barata", "Media", "Cara"].map { t[$0]! }, max(0, cara.kwh * (pC - pB)))
    }

    /// $ por día de los equipos, los últimos `dias` días (el último = hoy, en curso): la serie de la fila de cada rubro.
    func porDia(_ eqs: [Manifiesto.Consumos.Eq], dias: Int = 30) -> [Double] {
        let cal = Calendar.current, hoy = cal.startOfDay(for: Date())
        let a = clpDe(eqs)
        return (0..<dias).map { i in
            let d0 = cal.date(byAdding: .day, value: i - dias + 1, to: hoy)!
            return a.suma(d0, cal.date(byAdding: .day, value: 1, to: d0)!)
        }
    }

    /// $ de la luz del medidor del depto entre dos instantes (kWh de cada hora × precio de esa hora).
    func deptoClp(_ desde: Date, _ hasta: Date) -> Double {
        acumulado("deptoClp") { deptoKwh.reduce(into: [:]) { m, x in m[x.key] = x.value * (precioHoras[x.key] ?? precioActual) } }.suma(desde, hasta)
    }

    /// $ del auto entre dos instantes.
    func wallbox(_ desde: Date, _ hasta: Date) -> Double {
        wallboxClp.reduce(0) { a, x in x.key >= desde && x.key < hasta ? a + x.value : a }
    }

    /// El total del mes (2026-11-22, pedido del dueño: «un idioma»): luz del medidor del depto + lo medido fuera de él
    /// (bodega) + gas + agua. Lo que la luz del medidor tiene y los equipos no = «Sin medir». Sin datos del medidor, lo medido.
    struct Reparto { var total = 0.0, luz = 0.0, gas = 0.0, agua = 0.0, sinMedir = 0.0, medido = 0.0 }
    func reparto(_ eqs: [Manifiesto.Consumos.Eq], _ desde: Date, _ hasta: Date) -> Reparto {
        var r = Reparto()
        let luzEq = eqs.filter { $0.esLuz && $0.conSensor }
        let medidoLuz = suma(luzEq, desde, hasta).clp
        let fuera = suma(luzEq.filter { $0.fuera == true }, desde, hasta).clp
        // la luz del medidor: la estadística exacta (empalme − auto, el «Este mes» del Depto); si no, canal del depto + lo de fuera
        let luzMedidor = luzClp.isEmpty ? (deptoKwh.isEmpty ? 0 : deptoClp(desde, hasta) + fuera)
                                        : acumulado("luzClp") { luzClp }.suma(desde, hasta)
        r.luz = max(luzMedidor, medidoLuz)
        r.gas = suma(eqs.filter { $0.esGas && $0.conSensor }, desde, hasta).clp
        r.agua = suma(eqs.filter { $0.esAgua && $0.conSensor }, desde, hasta).clp
        r.sinMedir = max(0, r.luz - medidoLuz)
        r.medido = medidoLuz + r.gas + r.agua
        r.total = r.luz + r.gas + r.agua
        return r
    }

    /// Ciclos de los últimos 30 días (bloques de horas seguidas con potencia media > 10 W) y su costo promedio.
    func ciclos(_ q: Manifiesto.Consumos.Eq) -> (n: Int, clpPorCiclo: Double)? {
        guard let pw = potHoras[q.id], let h = porEquipo[q.id] else { return nil }
        let desde = Date().addingTimeInterval(-30 * 86400)
        var n = 0, prev = false, costo = 0.0
        for t in pw.keys.sorted() where t >= desde {
            let on = (pw[t] ?? 0) > 10
            if on { costo += h.clp[t] ?? 0; if !prev { n += 1 } }
            prev = on
        }
        return n > 0 ? (n, costo / Double(n)) : nil
    }

    struct Resumen { var hoy = (kwh: 0.0, clp: 0.0), mes = (kwh: 0.0, clp: 0.0), antes = (kwh: 0.0, clp: 0.0)
                     var proyMes = (kwh: 0.0, clp: 0.0), proyAnio = (kwh: 0.0, clp: 0.0)
                     /// hay datos desde el inicio del mes anterior: la comparación vale (si no, «Nuevo» en vez de la flecha)
                     var comparable = false }

    /// Hoy, mes, mes anterior a la misma fecha, proyección de fin de mes (a la fecha + días que faltan × promedio de 7 días) y de fin de
    /// año (a la fecha + resto del mes proyectado + meses que faltan como fueron el año anterior; si no hay, como el mes proyectado).
    func resumen(_ eqs: [Manifiesto.Consumos.Eq]) -> Resumen {
        let cal = Calendar.current, ahora = Date()
        let hoyIni = cal.startOfDay(for: ahora)
        let mesIni = cal.dateInterval(of: .month, for: ahora)!.start
        let mesAnt = cal.date(byAdding: .month, value: -1, to: mesIni)!
        let mismaFecha = min(cal.date(byAdding: .month, value: -1, to: ahora) ?? ahora, mesIni)
        var r = Resumen()
        r.hoy = suma(eqs, hoyIni, ahora.addingTimeInterval(3600))
        r.mes = suma(eqs, mesIni, ahora.addingTimeInterval(3600))
        r.antes = suma(eqs, mesAnt, mismaFecha.addingTimeInterval(3600))
        // comparable: todos los equipos medidos tienen datos desde el primer día del mes anterior (± 36 h)
        let medidos = eqs.filter(\.conSensor)
        r.comparable = !medidos.isEmpty && inicioCarga <= mesAnt.addingTimeInterval(3600) && medidos.allSatisfy { q in
            guard let h = porEquipo[q.id] else { return false }
            let primera = [h.kwh.keys.min(), h.clp.keys.min(), h.agua.keys.min()].compactMap { $0 }.min()
            return primera.map { $0 <= mesAnt.addingTimeInterval(36 * 3600) } ?? false
        }
        let sem = suma(eqs, ahora.addingTimeInterval(-7 * 86400), ahora.addingTimeInterval(3600))
        let dias = Double(cal.range(of: .day, in: .month, for: ahora)?.count ?? 30)
        let restan = max(0, dias - Double(cal.component(.day, from: ahora)))
        r.proyMes = (r.mes.kwh + sem.kwh / 7 * restan, r.mes.clp + sem.clp / 7 * restan)
        // año proyectado = ritmo de los últimos 30 días × 365/30 (igual que la antigua sección Iluminación), salvo que ya haya 12 meses
        // de historia: entonces, lo real de los últimos 365 días
        let primera = eqs.compactMap { porEquipo[$0.id]?.kwh.keys.min() }.min() ?? ahora
        if ahora.timeIntervalSince(primera) >= 365 * 86400 {
            r.proyAnio = suma(eqs, ahora.addingTimeInterval(-365 * 86400), ahora.addingTimeInterval(3600))
        } else {
            let m30 = suma(eqs, ahora.addingTimeInterval(-30 * 86400), ahora.addingTimeInterval(3600))
            r.proyAnio = (m30.kwh * 365 / 30, m30.clp * 365 / 30)
        }
        return r
    }
}

func pesosCL(_ v: Double) -> String { "$" + Fmt.num(v.rounded(), 0) }

/// kWh con los decimales que hacen falta: un refrigerador con 16 Wh no puede decir «0,0 kWh».
func kwhTexto(_ v: Double) -> String { Fmt.num(v, v < 0.1 ? 3 : v < 1 ? 2 : v < 10 ? 1 : 0) }

struct ConsumosView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    /// los datos de toda la pestaña Energía (1.2.0: Depto, Total, Wallbox e Infra usan los mismos); sin ellos, propios
    var compartidos: ConsumosDatos? = nil
    @State private var propios = ConsumosDatos()
    private var datos: ConsumosDatos { compartidos ?? propios }
    @State private var detalle: Manifiesto.Consumos.Cat?
    @State private var detalleGas = false
    @State private var sinMedir = false
    @AppStorage("energia.vista") private var vista = "energia"
    @AppStorage("energia.lapso") private var lapsoRaw = "mes"
    @AppStorage("energia.desfase") private var desfaseRaw = 0

    var body: some View {
        if let c = casa.manifiesto?.consumos {
            let cats = c.categorias
            let todos = cats.flatMap(\.equipos)
            // 1.8.0: todo del periodo elegido (Día · Mes · Año); 1.24.0: respeta desfase (meses/días/años anteriores)
            let lapso = compartidos == nil ? Lapso.mes : (Lapso(rawValue: lapsoRaw) ?? .mes)
            let desfase = compartidos == nil ? 0 : desfaseRaw
            let ahoraL = Date()
            let iniL = lapso.inicio(ahoraL, desfase: desfase), finL = lapso.fin(ahoraL, desfase: desfase)
            let valorCat: (Manifiesto.Consumos.Cat) -> Double = { datos.clpDe($0.equipos.filter(\.conSensor)).suma(iniL, finL) }
            let ordenadas = cats.map { ($0, valorCat($0)) }.sorted { $0.1 > $1.1 }.map(\.0)   // 1.11.1: un valor por categoría, no por comparación
            VStack(alignment: .leading, spacing: 12) {
                if lapso.listo(datos, desfase: desfase, ahora: ahoraL) {
                    // 2026-11-22 (pedido del dueño: «un idioma» + «ver en una dona la distribución»): el total del mes es la luz
                    // del medidor del depto + gas + agua; la dona lo reparte por rubro (colores de consumos.json, los mismos de
                    // Total y la Distribución) con «Sin medir» incluido. 1.2.3 (pedido del dueño): el auto entra a la dona y al total (en el mes
                    // pesa ~15 %, no la deforma); el título dice «Total del mes»
                    let ahora = ahoraL, mesIni = iniL, fin = finL
                    let rep = datos.reparto(todos, mesIni, fin)
                    let fT = datos.totalCasa(todos, conAuto: c.wallbox != nil)
                    let (a0, a1) = lapso.rangoAnterior(ahora, desfase: desfase)
                    let porCat = ordenadas.map { ($0, valorCat($0)) }.filter { $0.1 > 0.5 }
                    let auto = c.wallbox != nil ? datos.autoClp.suma(mesIni, fin) : 0
                    let gran = rep.total + auto
                    let proy = desfase == 0 ? lapso.proyectar(fT, ahora: ahora) : nil
                    let serieDe: (Acumulado) -> [Double] = { a in
                        lapso.columnas(ahora, desfase: desfase).map { t in
                            (desfase == 0 && t > ahora) ? 0 : a.suma(t, Calendar.current.date(byAdding: lapso.columna, value: 1, to: t)!)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        // 1.11.0: en el Año, primero la historia por boletas (este año vs el anterior, lo que de verdad se pagó)
                        if lapso == .anio, desfase == 0, c.boletas != nil {
                            let hb = HistoriaBoletas.armar(c, datos)
                            if !hb.isEmpty { BoletasAnio(servicios: hb) }
                        }
                        Heroe(etiqueta: "Total · \(lapso.titulo(desfase, ahora: ahora))", icono: "mdi:cash-multiple", color: .hogar("amber"), cifra: pesosCL(gran),
                              detalle: (auto > 0.5 ? "electricidad, auto" : "electricidad") + (rep.gas > 0.5 ? ", gas" : "") + (rep.agua > 0.5 ? " y agua" : "")) {
                            VStack(alignment: .leading, spacing: 12) {
                                DonaConsumos(rep: rep, porCat: porCat, auto: auto, abrir: { detalle = $0 }) { id in
                                    // 1.2.2: los trozos sin rubro también abren algo (pedido del dueño: «todo termina en un detalle»)
                                    switch id {
                                    case "sin": sinMedir = true
                                    case "gas": if c.gas != nil { detalleGas = true }
                                    case "agua": detalle = cats.first { $0.equipos.contains(where: \.esAgua) }
                                    case "auto": if compartidos != nil { vista = "energia-plus-wallbox" }
                                    default: if compartidos != nil { vista = "energia" }   // Electricidad → el Depto
                                    }
                                }
                                CompararLapso(lapso: lapso, actual: gran, antes: lapso.comparable(datos.luzDe(todos).primera, ahora: ahora, desfase: desfase) ? fT(a0, a1) : nil,
                                              antesAnio: lapso.mismoMesAnioAnterior(datos.luzDe(todos).primera, fT, ahora: ahora, desfase: desfase), desfase: desfase)
                                ColumnasLapso(lapso: lapso, color: .hogar("amber"), f: fT, desfase: desfase)
                                HStack(spacing: 8) {
                                    mini(lapso.porColumna, pesosCL(gran / lapso.transcurridas(ahora, desde: datos.luzDe(todos).primera, desfase: desfase)))
                                    if let proy {
                                        mini(etiquetaProyeccion(lapso, proy), pesosCL(proy.valor))
                                    } else {
                                        let pctMed = gran > 0 ? (rep.medido + auto) / gran * 100 : 100
                                        mini("Medido", "\(Fmt.num(pctMed, 0)) %")
                                    }
                                }
                                NotaInfo(texto: "Total = electricidad del medidor del depto (por la tarifa de cada hora) + la carga del auto + gas + agua. «Sin medir» es la electricidad que el medidor ve y ningún equipo registra. Gas estimado por su encendido, en \(datos.unidadGas); agua de las duchas por sus minutos y la boleta. Cierre del día: cada hora que falta como esa hora en los últimos 7 días. Fin de mes: al ritmo de los últimos 7 días. Fin de año: los meses que faltan como el año pasado; sin ese historial, al ritmo de los últimos 30 días (≈).")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        if let g = c.gas {
                            Button { detalleGas = true } label: {
                                GasCiclo(gas: g)
                            }
                            .buttonStyle(.tocable)
                        }
                        ForEach(ordenadas) { cat in
                            Button { detalle = cat } label: {
                                fila(cat, clp: valorCat(cat), total: gran, serie: serieDe(datos.clpDe(cat.equipos.filter(\.conSensor))), lapso: lapso, desfase: desfase)
                            }.buttonStyle(.tocable)
                        }
                        if auto > 0.5 {
                            // el auto, como un rubro más (1.2.3): abre la pestaña Wallbox
                            Button { if compartidos != nil { vista = "energia-plus-wallbox" } } label: {
                                FilaDato(icono: "mdi:car-electric", color: Idioma.auto, titulo: "Auto",
                                         sub: "\(pesosCL(auto / lapso.transcurridas(ahora, desfase: desfase)))\(lapso.sufijo) · Wallbox", valor: pesosCL(auto),
                                         nota: "\(Idioma.pct(auto, gran)) del total", fraccion: auto / max(gran, 1),
                                         serie: serieDe(datos.autoClp),
                                         flecha: compartidos != nil)
                            }.buttonStyle(.tocable)
                        }
                        if rep.sinMedir > 0.5 {
                            Button { sinMedir = true } label: { filaSinMedir(rep, gran) }.buttonStyle(.tocable)
                        }
                        // las boletas del ciclo (1.9.1, antes en el Depto): no siguen el Día · Mes · Año, van por su ciclo de facturación
                        let cuentas = (casa.manifiesto?.energia2?.cuentas ?? []).filter { casa.e($0)?.numero != nil }
                        if !cuentas.isEmpty {
                            TituloGrupo(titulo: "Cuentas del ciclo · proyectadas", icono: "mdi:receipt-text-outline")
                            ForEach(cuentas, id: \.self) { id in
                                Button { nav.entidad = id } label: { FilaCuenta(id: id) }.buttonStyle(.tocable)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .sheet(item: $detalle) { cat in
                NavigationStack { ConsumoDetalle(cat: cat, datos: datos).toolbar { Button("Listo") { detalle = nil } } }.environment(casa)
            }
            .sheet(isPresented: $sinMedir) {
                NavigationStack { SinMedirHoja(datos: datos).toolbar { Button("Listo") { sinMedir = false } } }
                    .environment(casa).environment(Navegador()).hojaOpaca()
            }
            .sheet(isPresented: $detalleGas) {
                if let g = c.gas {
                    NavigationStack {
                        GasDetalle(gas: g, consumos: c, datos: datos)
                            .toolbar { Button("Listo") { detalleGas = false } }
                    }
                    .environment(casa)
                }
            }
            .task(id: "\(casa.sitio)|\(casa.fase == .conectada)") {
                guard casa.fase == .conectada else { return }
                await casa.suscribirExtra(casa.manifiesto?.energia2?.cuentas ?? [])
                if !datos.cargado || datos.sitio != "\(casa.sitio)" { await datos.cargar(casa, c) }
                // DEBUG (capturas): HOGAR_FILTRO=cat:<id> abre esa categoría
                if let f = ProcessInfo.processInfo.environment["HOGAR_FILTRO"], f.hasPrefix("cat:"), detalle == nil { let k = String(f.dropFirst(4))
                    detalle = cats.first { $0.id == k }
                }
            }
        } else {
            Text("Este sitio no tiene consumos configurados.").foregroundStyle(.secondary)
        }
    }

    private func mini(_ t: String, _ v: String) -> some View {
        VStack(spacing: 3) {
            Text(v).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// W de ahora de la categoría (suma de la potencia de sus equipos).
    private func ahoraW(_ cat: Manifiesto.Consumos.Cat) -> Double {
        cat.equipos.flatMap(\.p).reduce(0) { $0 + max(0, casa.e($1)?.numero ?? 0) }
    }

    /// «N % del depto» (kWh eléctricos del mes de la categoría ÷ kWh del mes del depto/casa); sin la base, % del total.
    private func pctDepto(_ cat: Manifiesto.Consumos.Cat, _ r: ConsumosDatos.Resumen) -> String {
        let mesIni = Calendar.current.dateInterval(of: .month, for: Date())!.start
        let d = datos.deptoKwh.filter { $0.key >= mesIni }.values.reduce(0, +)
        let k = datos.suma(cat.equipos.filter(\.esLuz), mesIni, Date().addingTimeInterval(3600)).kwh
        if d > 1, let n = casa.manifiesto?.consumos?.depto?.nombre {
            return "\(Fmt.num(k / d * 100, 1)) % \(n.lowercased() == "casa" ? "de la" : "del") \(n.lowercased() == "casa" ? "casa" : n)"
        }
        return ""
    }

    /// Fila de un rubro (2026-11-22, aprobada por el dueño): cuánto pesa en el total del mes (barra y %), su gasto día a día
    /// (30 días, en su color) y lo que cuesta por día. Las proyecciones viven en su detalle.
    private func fila(_ cat: Manifiesto.Consumos.Cat, clp: Double, total totalMes: Double, serie: [Double], lapso: Lapso, desfase: Int) -> some View {
        let color = Color.hogar(cat.color)
        let sin = cat.equipos.filter { !$0.conSensor }
        let medidos = cat.equipos.filter(\.conSensor)
        let w = ahoraW(cat)
        let parte = totalMes > 0 ? clp / totalMes : 0
        let dia = lapso.transcurridas(desfase: desfase)
        return Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Icono(nombre: cat.icono, tam: 18).foregroundStyle(color).frame(width: 34, height: 34)
                        .background(color.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cat.nombre).font(.subheadline.weight(.semibold))
                        Text(medidos.isEmpty ? "Sin medir" : "\(pesosCL(clp / dia))\(lapso.sufijo)" + (w > 1 ? " · \(Fmt.num(w, 0)) W ahora" : ""))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(medidos.isEmpty ? "–" : pesosCL(clp)).font(.headline.bold()).monospacedDigit()
                        if !medidos.isEmpty {
                            Text("\(Fmt.num(parte * 100, parte < 0.01 ? 1 : 0)) % del total").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                if !medidos.isEmpty {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(color.opacity(0.15))
                            Capsule().fill(color).frame(width: max(4, g.size.width * CGFloat(min(1, parte))))
                        }
                    }.frame(height: 6)
                    SerieDias(valores: serie, color: color)
                }
                ForEach(sin) { q in
                    HStack(spacing: 6) {
                        Icono(nombre: q.i, tam: 12)
                        Text("\(q.n) · Sin medir").font(.caption2).lineLimit(1)
                        Spacer(minLength: 0)
                        if let n = q.nota { InfoBoton(texto: n, titulo: q.n) }   // la nota en la ⓘ (2026-11-21)
                    }.foregroundStyle(.tertiary)
                }
            }
        }
    }

    /// «Sin medir»: la electricidad del medidor que ningún equipo registra; abre `SinMedirHoja` (1.2.2).
    private func filaSinMedir(_ rep: ConsumosDatos.Reparto, _ total: Double) -> some View {
        let parte = total > 0 ? rep.sinMedir / total : 0
        return Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Image(systemName: "questionmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(DonaConsumos.gris)
                        .frame(width: 34, height: 34).background(DonaConsumos.gris.opacity(0.18), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text("Sin medir").font(.subheadline.weight(.semibold))
                            InfoBoton(texto: "La electricidad que el medidor del depto registra y ningún equipo con medidor explica: enchufes sin medir, standby, cargadores, la cocina sin pinza… Baja a medida que se suman medidores.", titulo: "Sin medir")
                        }
                        Text("Electricidad sin equipo identificado").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(pesosCL(rep.sinMedir)).font(.headline.bold()).monospacedDigit()
                        Text("\(Fmt.num(parte * 100, 0)) % del total").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DonaConsumos.gris.opacity(0.15))
                        Capsule().fill(DonaConsumos.gris).frame(width: max(4, g.size.width * CGFloat(min(1, parte))))
                    }
                }.frame(height: 6)
            }
        }
    }

    private func miniDelta(_ t: String, _ ahora: Double, _ antes: Double) -> some View {
        let p = (ahora - antes) / antes * 100
        let color: Color = abs(p) < 5 ? .primary : (p > 0 ? .hogar("red") : .hogar("green"))
        return VStack(spacing: 3) {
            Text("\(p > 0 ? "▲" : "▼") \(Int(abs(p).rounded())) %").font(.subheadline.bold()).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(t).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Gasto por día de un rubro, 30 días, columnas finas en su color (la última = hoy, en curso).
struct SerieDias: View {
    let valores: [Double]
    let color: Color
    var body: some View {
        let mx = max(valores.max() ?? 0, 0.01)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(valores.indices, id: \.self) { i in
                let v = valores[i]
                UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2)
                    .fill(color.opacity(v > 0 ? (i == valores.count - 1 ? 0.5 : 0.85) : 0.18))
                    .frame(height: max(2, 24 * CGFloat(v / mx)))
            }
        }
        .frame(height: 24, alignment: .bottom)
        .accessibilityLabel("Gasto por día, últimos 30 días")
    }
}

/// Dona del mes (2026-11-22): «Por uso» (rubros + Sin medir) o «Por servicio» (Luz · Gas · Agua). Tocar un rubro de la
/// leyenda o de la dona abre su detalle.
struct DonaConsumos: View {
    let rep: ConsumosDatos.Reparto
    let porCat: [(Manifiesto.Consumos.Cat, Double)]
    /// el auto del mes (1.2.3): un trozo más en «Por uso» y dentro de Electricidad en «Por servicio»
    var auto: Double = 0
    let abrir: (Manifiesto.Consumos.Cat) -> Void
    /// trozos sin rubro: "sin" · "luz" · "gas" · "agua" (1.2.2)
    var otro: (String) -> Void = { _ in }
    @AppStorage("consumos.dona") private var vista = "uso"
    @AppStorage("consumos.dona.auto") private var conAuto = true
    @State private var angulo: Double?
    static let gris = Color(red: 0.42, green: 0.42, blue: 0.44)
    struct Trozo: Identifiable { let id: String; let n: String; let v: Double; let color: Color; let cat: Manifiesto.Consumos.Cat? }

    var body: some View {
        let aVal = (auto > 0.5 && conAuto) ? auto : 0.0
        let trozos: [Trozo] = vista == "uso"
            ? porCat.map { Trozo(id: $0.0.id, n: $0.0.nombre, v: $0.1, color: .hogar($0.0.color), cat: $0.0) }
                + (aVal > 0.5 ? [Trozo(id: "auto", n: "Auto (EV)", v: aVal, color: Idioma.auto, cat: nil)] : [])
                + (rep.sinMedir > 0.5 ? [Trozo(id: "sin", n: "Sin medir", v: rep.sinMedir, color: Self.gris, cat: nil)] : [])
            : [Trozo(id: "luz", n: "Electricidad", v: rep.luz + aVal, color: Color(red: 1, green: 0.84, blue: 0.04), cat: nil),
               Trozo(id: "gas", n: "Gas", v: rep.gas, color: Color(red: 1, green: 0.48, blue: 0.27), cat: nil),
               Trozo(id: "agua", n: "Agua", v: rep.agua, color: Color(red: 0.31, green: 0.76, blue: 0.97), cat: nil)].filter { $0.v > 0.5 }
        let tot = max(1, trozos.reduce(0) { $0 + $1.v })
        let leyenda = trozos.sorted { $0.v > $1.v }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SelectorVidrio(opciones: [("uso", "Por uso"), ("servicio", "Por servicio")], seleccion: $vista, compacto: true)
                if auto > 0.5 {
                    SelectorVidrio(opciones: [(true, "Con auto (EV)"), (false, "Sin auto")], seleccion: $conAuto, compacto: true)
                }
            }
            HStack(alignment: .center, spacing: 14) {
                Chart(trozos) { x in
                    SectorMark(angle: .value("$", x.v), innerRadius: .ratio(0.62), angularInset: 1.2)
                        .cornerRadius(2)
                        .foregroundStyle(x.color)
                }
                .chartLegend(.hidden)
                .chartAngleSelection(value: $angulo)
                .onChange(of: angulo) { _, a in
                    guard let a else { return }
                    var acc = 0.0
                    for x in trozos { acc += x.v; if a <= acc { if let c = x.cat { abrir(c) } else { otro(x.id) }; break } }
                    angulo = nil
                }
                .chartBackground { _ in
                    VStack(spacing: 1) {
                        let totMed = rep.medido + aVal
                        let totGen = rep.total + aVal
                        Text("\(Fmt.num((totGen > 0 ? totMed / totGen : 1) * 100, 0)) %").font(.headline.bold()).monospacedDigit()
                        Text("medido").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 136, height: 136)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(leyenda.prefix(vista == "uso" ? 8 : 3)) { x in
                        Button { if let c = x.cat { abrir(c) } else { otro(x.id) } } label: {
                            HStack(spacing: 6) {
                                Circle().fill(x.color).frame(width: 8, height: 8)
                                Text(x.n).font(.caption).lineLimit(1)
                                Spacer(minLength: 2)
                                Text("\(Fmt.num(x.v / tot * 100, x.v / tot < 0.01 ? 1 : 0)) %").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.tocable)
                    }
                    if vista == "uso" && trozos.count > 8 {
                        Text("+ \(trozos.count - 8) más abajo").font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }
}

/// ▲ / ▼ contra el mes anterior a la misma fecha.
struct Delta: View {
    let ahora: Double, antes: Double
    var body: some View {
        if antes > 50 {
            let p = (ahora - antes) / antes * 100
            let sube = p > 0
            Text("\(sube ? "▲" : "▼") \(Int(abs(p).rounded())) %").font(.caption.weight(.semibold))
                .foregroundStyle(abs(p) < 5 ? Color.secondary : (sube ? Color.hogar("red") : Color.hogar("green")))
        } else {
            Text("vs mes ant.").font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

/// Metrogas (Terralta): cuánto del ciclo va contra los m³s base; pasado el base, el gas sale de la Metrobolsa prepagada.
struct GasCiclo: View {
    @Environment(Casa.self) private var casa
    let gas: Manifiesto.Consumos.Gas
    var body: some View {
        let usado = casa.e(gas.ciclo)?.numero ?? 0
        let precio = casa.e(gas.precio)?.numero
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Icono(nombre: "mdi:fire", tam: 14).foregroundStyle(Color.hogar("orange"))
                    Text("Gas · \(gas.proveedor)").font(.subheadline.weight(.semibold))
                    Spacer()
                    if let p = precio { Text("\(pesosCL(p))/\(gas.unidad)").font(.caption.bold()).monospacedDigit() }
                    Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
                }
                if let base = gas.base, gas.modelo == "metrobolsa" {
                    ProgressView(value: min(usado, base), total: base).tint(Color.hogar("orange"))
                    // las explicaciones de la tarifa viven en el detalle del gas (ⓘ), aquí solo la cifra (2026-11-21, system-wide)
                    Text(usado < base ? "Ciclo \(Fmt.num(usado, usado < 1 ? 2 : 1)) de \(Fmt.num(base, 0)) \(gas.unidad)"
                                      : "Ciclo \(Fmt.num(usado, 1)) \(gas.unidad) · desde la Metrobolsa")
                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                } else if let base = gas.base {
                    ProgressView(value: min(usado, base), total: base).tint(Color.hogar("orange"))
                    Text("Ciclo \(Fmt.num(usado, usado < 1 ? 2 : 1)) de \(Fmt.num(base, 0)) \(gas.unidad) con bonificación")
                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }
}

/// Detalle completo del servicio y consumo de gas: tarifa, ciclo actual, y detalle por equipo (caldera calefacción, caldera agua, calefón).
struct GasDetalle: View {
    @Environment(Casa.self) private var casa
    let gas: Manifiesto.Consumos.Gas
    let consumos: Manifiesto.Consumos
    let datos: ConsumosDatos

    var body: some View {
        let usado = casa.e(gas.ciclo)?.numero ?? 0
        let precio = casa.e(gas.precio)?.numero
        let equiposGas = consumos.categorias.flatMap(\.equipos).filter(\.esGas)
        let totalCosto = equiposGas.compactMap { $0.costo }.reduce(0.0) { $0 + (casa.e($1)?.numero ?? 0) }
        let totalVol = equiposGas.compactMap { $0.volumen }.reduce(0.0) { $0 + (casa.e($1)?.numero ?? 0) }

        ScrollView {
            VStack(spacing: 16) {
                // Tarjeta 1: Ciclo y Tarifa
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Icono(nombre: "mdi:fire", tam: 22).foregroundStyle(Color.hogar("orange"))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Gas · \(gas.proveedor)").font(.headline)
                                Text(gas.modelo == "metrobolsa" ? "Tarifa Metrobolsa (prepagada)" : "Tarifa medidor R049").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let p = precio {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(pesosCL(p)).font(.headline.bold()).monospacedDigit()
                                    Text("por \(gas.unidad)").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }

                        if let base = gas.base, gas.modelo == "metrobolsa" {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Ciclo actual").font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text("\(Fmt.num(usado, usado < 1 ? 2 : 1)) / \(Fmt.num(base, 0)) \(gas.unidad)")
                                        .font(.subheadline.bold()).monospacedDigit()
                                }
                                ProgressView(value: min(usado, base), total: base).tint(Color.hogar("orange"))
                                Text(usado < base
                                     ? "Los primeros \(Fmt.num(base, 0)) \(gas.unidad) se cobran a tarifa de boleta (\(pesosCL(precio ?? 0))). Pasado ese volumen, el exceso descuenta de la Metrobolsa prepagada a $970/\(gas.unidad)."
                                     : "Consumo sobre el base: \(Fmt.num(usado - base, 1)) \(gas.unidad) adicionales descontados de la Metrobolsa prepagada ($970/\(gas.unidad)).")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        } else if let base = gas.base {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Ciclo actual").font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text("\(Fmt.num(usado, 1)) \(gas.unidad)").font(.subheadline.bold()).monospacedDigit()
                                }
                                NotaInfo(texto: "Tarifa con bonificación hasta \(Fmt.num(base, 0)) \(gas.unidad) y tramo rebajado en meses de invierno. Cargo fijo de medidor aparte.")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Tarjeta 2: Resumen Acumulado
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Consumo del ciclo").font(.subheadline.bold())
                        HStack(spacing: 8) {
                            VStack(spacing: 3) {
                                Text("\(Fmt.num(totalVol > 0 ? totalVol : usado, 2)) \(gas.unidad)").font(.subheadline.bold()).monospacedDigit()
                                Text("Volumen").font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(spacing: 3) {
                                Text(pesosCL(totalCosto)).font(.subheadline.bold()).monospacedDigit()
                                Text("Costo estimado").font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                // Tarjeta 3: Equipos de Gas
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Equipos de gas").font(.subheadline.bold())
                        ForEach(equiposGas) { eq in
                            let estadoQuema = estadoEquipoGas(eq)
                            let volEq = eq.volumen.flatMap { casa.e($0)?.numero } ?? 0
                            let costoEq = eq.costo.flatMap { casa.e($0)?.numero } ?? 0
                            let potTermica = eq.p.first.flatMap { casa.e($0)?.numero } ?? 0

                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    Icono(nombre: eq.i, tam: 18).foregroundStyle(Color.hogar("orange")).frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 2) {
                                            Text(eq.n.replacingOccurrences(of: " · gas", with: "")).font(.subheadline.weight(.semibold))
                                            if let nota = eq.nota { InfoBoton(texto: nota) }
                                        }
                                        HStack(spacing: 6) {
                                            Circle().fill(estadoQuema.activo ? Color.green : Color.secondary.opacity(0.4)).frame(width: 7, height: 7)
                                            Text(estadoQuema.texto).font(.caption2).foregroundStyle(estadoQuema.activo ? .primary : .secondary)
                                        }
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        if costoEq > 0 {
                                            Text(pesosCL(costoEq)).font(.subheadline.bold()).monospacedDigit()
                                        }
                                        if volEq > 0 {
                                            Text("\(Fmt.num(volEq, volEq < 1 ? 3 : 1)) \(gas.unidad)").font(.caption2).foregroundStyle(.secondary)
                                        } else if potTermica > 0 {
                                            Text("\(Fmt.num(potTermica / 1000.0, 1)) kW").font(.caption2.bold()).foregroundStyle(.orange)
                                        }
                                    }
                                }
                            }
                            if eq.id != equiposGas.last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("Gas · \(gas.proveedor)")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func estadoEquipoGas(_ eq: Manifiesto.Consumos.Eq) -> (activo: Bool, texto: String) {
        if let pTermica = eq.p.first, let w = casa.e(pTermica)?.numero, w > 100 {
            return (true, "Quemando gas (\(Fmt.num(w / 1000.0, 1)) kW)")
        }
        if eq.id.contains("caldera_agua") {
            return (false, "En espera de ducha")
        }
        if eq.id.contains("caldera") {
            if let pw = casa.e("sensor.caldera_power")?.numero {
                if pw >= 74 { return (true, "Quemando gas (\(Fmt.num(pw, 0)) W elec)") }
                if pw >= 60 { return (false, "Bomba recirculando (\(Fmt.num(pw, 0)) W)") }
                return (false, "En reposo (\(Fmt.num(pw, 1)) W)")
            }
        }
        if eq.id.contains("calefon") {
            if let pw = casa.e("sensor.calefon_power")?.numero {
                if pw >= 20 { return (true, "Quemando gas (\(Fmt.num(pw, 0)) W elec)") }
                return (false, "En reposo (\(Fmt.num(pw, 1)) W)")
            }
        }
        return (false, "En reposo")
    }
}

/// Detalle de una categoría: acumulados, barras apiladas por equipo (kWh o $) por hora / día / mes / año y la lista de equipos.
struct ConsumoDetalle: View {
    @Environment(Casa.self) private var casa
    let cat: Manifiesto.Consumos.Cat
    let datos: ConsumosDatos
    /// potencia en vivo del equipo (gráfico de W arriba) cuando se abre desde su ficha de la pieza
    var potencia: String? = nil
    /// el control del equipo (purificador, enchufe, A/C…) arriba de su consumo, y su estado (lavadora: «Lavando»…)
    var control: String? = nil
    var estado: String? = nil
    private enum Rango: String, CaseIterable, Identifiable {
        case hora = "Hora", dia = "Día", mes = "Mes", anio = "Año"
        var id: String { rawValue }
        var comp: Calendar.Component { switch self { case .hora: .hour; case .dia: .day; case .mes: .month; case .anio: .year } }
        var cuantas: Int { switch self { case .hora: 24; case .dia: 30; case .mes: 12; case .anio: 3 } }
    }
    @State private var rango: Rango = .dia
    @State private var pesos = true
    @State private var porTipo = true   // gráfico por tipo (agua · electricidad · gas) o por equipo
    @State private var equipoSeleccionado: Manifiesto.Consumos.Eq?

    /// La ventana que dibuja el gráfico (24 horas · 30 días · 12 meses · 3 años): los totales de abajo suman exactamente lo mismo.
    private var desde: Date {
        let cal = Calendar.current
        var t = cal.dateInterval(of: rango.comp, for: Date())?.start ?? Date()
        for _ in 1..<rango.cuantas { t = cal.date(byAdding: rango.comp, value: -1, to: t) ?? t }
        return t
    }
    private var etiquetaVentana: String {
        switch rango { case .hora: "últimas 24 h"; case .dia: "últimos 30 días"; case .mes: "últimos 12 meses"; case .anio: "últimos 3 años" }
    }

    /// equipo o categoría sin electricidad (gas, agua): se muestra en $ (la cantidad, en su unidad, va en la lista)
    private var soloGas: Bool { !cat.equipos.isEmpty && !cat.equipos.contains(where: \.esLuz) }
    /// la categoría mezcla tipos (agua · electricidad · gas): duchas, agua caliente, calefacción
    private var mixta: Bool { Set(cat.equipos.filter(\.conSensor).map(\.tipo)).count > 1 }

    var body: some View {
        let medidos = cat.equipos.filter(\.conSensor)
        let r = datos.resumen(cat.equipos)
        ScrollView {
            VStack(spacing: 16) {
                if let est = estado, let ee = casa.e(est) {
                    Tarjeta(padding: 14) {
                        HStack {
                            Icono(nombre: cat.icono, tam: 20).foregroundStyle(Color.hogar(cat.color))
                            Text(ContenidoPieza.equipo(ee).0).font(.headline)
                            Spacer()
                            Text("desde \(Fmt.hace(ee.cambio))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let control { ControlesEntidad(entidad: control) }
                if cat.equipos.count <= 1, let s = casa.saludDe(potencia) {
                    SaludTarjeta(salud: s)
                } else if potencia == nil && cat.equipos.count > 1 && !["duchas", "agua_caliente", "calefaccion"].contains(cat.id) {
                    // Si es una categoría agrupada (p. ej. Refrigeración) con equipos que tienen salud, mostrar sus tarjetas arriba
                    let saludes = cat.equipos.compactMap { q -> (Manifiesto.Consumos.Eq, Entidad)? in
                        guard let s = casa.saludDeEquipo(q) else { return nil }
                        return (q, s)
                    }
                    if !saludes.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(saludes, id: \.0.id) { eq, s in
                                SaludTarjeta(salud: s, titulo: eq.n)
                            }
                        }
                    }
                }
                // 1.26.0 (pedido del dueño): uso de luces agregado por habitación (horas de luz, kWh, costo)
                if cat.id == "iluminacion", casa.manifiesto?.luces_uso != nil { IluminacionUso(datos: datos) }
                if let potencia { GraficoPotencia(entidad: potencia, titulo: "Potencia") }
                if cat.equipos.count == 1, let q = cat.equipos.first, q.partes?.isEmpty == false {
                    PorPiezaTarjeta(q: q, datos: datos, desde: desde, etiqueta: etiquetaVentana, pesos: pesos || soloGas)
                }
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Acumulado").font(.subheadline.bold())
                        HStack(spacing: 8) {
                            ForEach([("Hoy", r.hoy), ("Mes", r.mes), ("Fin de mes", r.proyMes), ("12 meses", r.proyAnio)], id: \.0) { it in
                                VStack(spacing: 3) {
                                    Text(valor(it.1)).font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                                    Text(it.0).font(.caption2).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(Color.hogar(cat.color).opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        SelectorVidrio(opciones: Rango.allCases.map { ($0, $0.rawValue) }, seleccion: $rango, compacto: true)
                        HStack {
                            if !soloGas {
                                SelectorVidrio(opciones: [(true, "$"), (false, mixta ? "kWh eléctricos" : "kWh")], seleccion: $pesos, compacto: true).frame(width: mixta ? 210 : 150)
                            }
                            Spacer()
                            if mixta && (pesos || soloGas) {
                                SelectorVidrio(opciones: [(true, "Tipo"), (false, "Equipo")], seleccion: $porTipo, compacto: true).frame(width: 150)
                            }
                        }
                        grafico(medidos)
                    }
                }
                if mixta { composicion(medidos) }
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Equipos · \(etiquetaVentana)").font(.subheadline.bold())
                        ForEach(cat.equipos) { q in
                            let s = datos.suma([q], desde, Date().addingTimeInterval(3600))
                            let saludEq = casa.saludDeEquipo(q)
                            let nivelSalud = saludEq.map { NivelSalud($0.disponible ? $0.estado : nil) }
                            Button {
                                if cat.equipos.count > 1 {
                                    equipoSeleccionado = q
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Icono(nombre: q.i, tam: 15).foregroundStyle(q.conSensor ? Color.hogar(cat.color) : .secondary).frame(width: 24)
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 6) {
                                            Text(q.n).font(.subheadline).foregroundStyle(.primary)
                                            if let nivelSalud {
                                                Circle().fill(nivelSalud.color).frame(width: 7, height: 7)
                                            }
                                            if let n = q.nota { InfoBoton(texto: n) }
                                        }
                                        if let cc = datos.ciclos(q) {
                                            Flujo(espacio: 6) {   // 1.26.5: salta de línea (en fila ensanchaba la hoja)
                                                Pildora(texto: "\(cc.n) ciclos · 30 d", color: Color.hogar(cat.color)).fixedSize()
                                                Pildora(texto: "≈ \(pesosCL(cc.clpPorCiclo)) / ciclo", color: Color.hogar(cat.color)).fixedSize()
                                                Pildora(texto: "≈ \(pesosCL(cc.clpPorCiclo * Double(cc.n))) / mes", color: Color.hogar(cat.color)).fixedSize()
                                            }
                                        }
                                    }
                                    Spacer()
                                    if q.conSensor {
                                        VStack(alignment: .trailing, spacing: 1) {
                                            Text(pesosCL(s.clp)).font(.subheadline.bold()).monospacedDigit().foregroundStyle(.primary)
                                            Text(datos.cantidad([q], desde, Date().addingTimeInterval(3600))).font(.caption2).foregroundStyle(.secondary)
                                        }
                                    } else { Text("Sin medir").font(.caption).foregroundStyle(.tertiary) }
                                    if cat.equipos.count > 1 {
                                        Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(cat.equipos.count <= 1)
                        }
                        if cat.equipos.filter(\.conSensor).count > 1 {
                            let t = datos.suma(cat.equipos, desde, Date().addingTimeInterval(3600))
                            Divider()
                            HStack {
                                Text("Total").font(.subheadline.weight(.semibold))
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(pesosCL(t.clp)).font(.subheadline.bold()).monospacedDigit()
                                    Text(datos.cantidad(cat.equipos, desde, Date().addingTimeInterval(3600))).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(cat.nombre)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $equipoSeleccionado) { eq in
            NavigationStack {
                ConsumoDetalle(cat: Manifiesto.Consumos.Cat(id: cat.id, nombre: eq.n, icono: eq.i, color: cat.color, equipos: [eq]),
                               datos: datos,
                               potencia: eq.p.first,
                               control: nil,
                               estado: eq.estado)
                .toolbar { Button("Listo") { equipoSeleccionado = nil } }
            }
            .environment(casa)
        }
    }

    private func valor(_ x: (kwh: Double, clp: Double)) -> String { pesos || soloGas ? pesosCL(x.clp) : "\(kwhTexto(x.kwh)) kWh" }

    private func grafico(_ eqs: [Manifiesto.Consumos.Eq]) -> some View {
        let cal = Calendar.current
        var inicios: [Date] = []
        var t = cal.dateInterval(of: rango.comp, for: Date())?.start ?? Date()
        for _ in 0..<rango.cuantas { inicios.insert(t, at: 0); t = cal.date(byAdding: rango.comp, value: -1, to: t) ?? t }
        var barras: [(Date, String, Double)] = []
        let enPesos = pesos || soloGas
        // por tipo (2026-11-21): agua · electricidad · gas apilados; en kWh solo cuenta la luz
        let tipo = mixta && porTipo && enPesos
        var acumTipo: [String: [Date: Double]] = [:]
        for q in eqs {
            guard let h = datos.porEquipo[q.id], enPesos || q.esLuz else { continue }
            var acc: [Date: Double] = [:]
            for (hora, v) in (enPesos ? h.clp : h.kwh) {
                if let ini = cal.dateInterval(of: rango.comp, for: hora)?.start { acc[ini, default: 0] += v }
            }
            if tipo { for (k, v) in acc { acumTipo[q.tipo, default: [:]][k, default: 0] += v } }
            else { for i in inicios { barras.append((i, q.n, acc[i] ?? 0)) } }
        }
        if tipo {
            for t in ["Agua", "Electricidad", "Gas"] where acumTipo[t] != nil {
                for i in inicios { barras.append((i, t, acumTipo[t]?[i] ?? 0)) }
            }
        }
        let formato: Date.FormatStyle = {
            switch rango { case .hora: .dateTime.hour(); case .dia: .dateTime.day().month(.abbreviated)
                           case .mes: .dateTime.month(.abbreviated); case .anio: .dateTime.year() }
        }()
        let presentes = ["Agua", "Electricidad", "Gas"].filter { acumTipo[$0] != nil }
        let dominio = tipo ? presentes : barras.map(\.1).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return Chart {
            ForEach(Array(barras.enumerated()), id: \.offset) { _, b in
                BarMark(x: .value("Tramo", b.0, unit: rango.comp), y: .value(enPesos ? "$" : "kWh", b.2))
                    .foregroundStyle(by: .value(tipo ? "Tipo" : "Equipo", b.1))
            }
        }
        .chartForegroundStyleScale(domain: dominio, range: tipo ? presentes.map { ConsumosDatos.colorTipo[$0] ?? .gray }
                                                                  : dominio.indices.map { Self.paleta[$0 % Self.paleta.count] })
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) { _ in AxisValueLabel(format: formato) } }
        .frame(height: 260)
    }

    private static let paleta: [Color] = [.blue, .green, .orange, .purple, .pink, .teal, .yellow, .indigo, .mint, .brown]

    /// Cómo se compone el total de la ventana (2026-11-21, pedido del dueño): agua + electricidad + gas, con su barra.
    private func composicion(_ eqs: [Manifiesto.Consumos.Eq]) -> some View {
        let ps = datos.partes(eqs, desde, Date().addingTimeInterval(3600))
        let total = ps.map(\.clp).reduce(0, +)
        return Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Cómo se compone · \(etiquetaVentana)").font(.subheadline.bold())
                    Spacer()
                    Text(pesosCL(total)).font(.subheadline.bold()).monospacedDigit()
                }
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(ps) { p in
                            p.color.frame(width: total > 0 ? max(2, geo.size.width * p.clp / total - 2) : 0)
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10)
                ForEach(ps) { p in
                    HStack(spacing: 8) {
                        Image(systemName: p.icono).font(.footnote).foregroundStyle(p.color).frame(width: 22)
                        Text(p.id).font(.subheadline)
                        Text(p.cantidad).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(total > 0 ? "\(Int((p.clp / total * 100).rounded())) %" : "–").font(.caption).foregroundStyle(.secondary)
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                        Text(pesosCL(p.clp)).font(.subheadline.bold()).monospacedDigit().frame(minWidth: 64, alignment: .trailing)
                    }
                }
            }
        }
    }
}


/// Hoja de un equipo de la pieza (tocar su ficha en Equipos): si el equipo está en el registro de Consumos, todo su detalle (potencia en
/// vivo, kWh y $ por hora/día/mes/año, acumulados, proyecciones, tramos de tarifa); si no, el detalle genérico de la entidad.
/// 2026-11-14: todo equipo medido nuevo (refrigerador, plancha, caldera…) se anota en consumos.json y su ficha de la pieza abre esto.
struct EquipoConsumoHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String
    @State private var datos = ConsumosDatos()

    private var hallado: (Manifiesto.Consumos, Manifiesto.Consumos.Cat)? {
        guard let c = casa.manifiesto?.consumos else { return nil }
        // 1.10.0 (pedido del dueño): una ficha que agrupa un circuito («Electrodomésticos» de la cocina) abre su categoría entera:
        // el detalle por equipo vive ahí, donde un error entre ellos no cambia el total
        if let cat = c.categorias.first(where: { $0.abre?.contains(entidad) ?? false }) { return (c, cat) }
        let pot = casa.manifiesto?.potencias?[entidad]
        for cat in c.categorias {
            if let q = cat.equipos.first(where: { x in x.p.contains(entidad) || x.e.contains(entidad) || x.estado == entidad
                                                    || (pot.map { x.p.contains($0) } ?? false) }) {
                return (c, Manifiesto.Consumos.Cat(id: cat.id, nombre: q.n, icono: q.i, color: cat.color, equipos: [q]))
            }
        }
        return nil
    }

    var body: some View {
        if let (c, cat) = hallado {
            NavigationStack {
                Group {
                    if datos.cargado {
                        let dom = String(entidad.split(separator: ".").first ?? "")
                        let controlable = ["fan", "switch", "light", "climate", "media_player", "humidifier"].contains(dom)
                        ConsumoDetalle(cat: cat, datos: datos, potencia: (cat.abre?.contains(entidad) ?? false) ? entidad : cat.equipos.first?.p.first,
                                       control: controlable ? entidad : nil, estado: cat.equipos.first?.estado)
                    }
                    else { ProgressView().frame(maxWidth: .infinity, minHeight: 300) }
                }
                .toolbar { Button("Listo") { cerrar() } }
            }
            .task { await datos.cargar(casa, c) }
        } else {
            DetalleEntidad(entidad: entidad)
        }
    }
}


/// Reparto del gasto por tipo (2026-11-21): barra apilada Electricidad · Gas · Agua y una cápsula por tipo con su cantidad y $.
struct RepartoTipos: View {
    let partes: [ConsumosDatos.Parte]
    var body: some View {
        let suma = max(1, partes.reduce(0) { $0 + $1.clp })
        if !partes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(partes) { p in
                            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(p.color.gradient)
                                .frame(width: max(6, (g.size.width - CGFloat(partes.count - 1) * 2) * CGFloat(p.clp / suma)))
                        }
                    }
                }
                .frame(height: 10)
                HStack(spacing: 6) {
                    ForEach(partes) { p in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Image(systemName: p.icono).font(.caption2).foregroundStyle(p.color)
                                Text(p.cantidad).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                            }
                            Text(pesosCL(p.clp)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(p.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }
}


/// Reparto de un medidor por pieza (A/C multi-split: la unidad exterior entre Master y Living, por la potencia que informa cada
/// split; 2026-12-11, ≥ 1.69.0): barra apilada y una fila por pieza con W ahora, % y lo de la ventana; lo que queda = la unidad
/// sola (en espera, deshielo). Va en el detalle del equipo en Consumos y en el panel del A/C (`RepartoACTarjeta`).
struct PorPiezaTarjeta: View {
    @Environment(Casa.self) private var casa
    let q: Manifiesto.Consumos.Eq
    let datos: ConsumosDatos
    let desde: Date
    let etiqueta: String
    var pesos = true
    /// la pieza a destacar (el panel del A/C de esa pieza)
    var destacar: String? = nil
    var titulo = "Por pieza"
    static let colores = [Color.hogar("blue"), Color.hogar("teal"), Color.hogar("indigo"), Color.hogar("purple")]

    var body: some View {
        let ps = q.partes ?? []
        let hasta = Date().addingTimeInterval(3600)
        let tot = datos.suma([q], desde, hasta)
        let filas: [(id: String, n: String, x: (kwh: Double, clp: Double), w: Double?, c: Color)] = ps.enumerated().map { i, p in
            (p.id, p.n, datos.suma([p], desde, hasta), p.p.first.flatMap { casa.e($0)?.numero }, Self.colores[i % Self.colores.count])
        }
        let resto = (kwh: max(0, tot.kwh - filas.reduce(0) { $0 + $1.x.kwh }), clp: max(0, tot.clp - filas.reduce(0) { $0 + $1.x.clp }))
        let todas = filas + (resto.kwh > 0.05 ? [("resto", "Unidad sola", resto, nil as Double?, Color.secondary.opacity(0.5))] : [])
        let base = max(0.0001, todas.reduce(0) { $0 + $1.x.kwh })
        Tarjeta(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(titulo) · \(etiqueta)").font(.subheadline.bold())
                    Spacer()
                    InfoBoton(texto: "El medidor está en la unidad exterior (una sola para los dos equipos). Cada hora se reparte entre las piezas "
                              + "según la potencia que informa cada equipo; «Unidad sola» es lo que consume la unidad cuando ningún equipo está prendido.")
                }
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(todas, id: \.id) { f in
                            RoundedRectangle(cornerRadius: 4).fill(f.c)
                                .frame(width: max(4, (g.size.width - CGFloat(todas.count - 1) * 2) * CGFloat(f.x.kwh / base)))
                        }
                    }
                }
                .frame(height: 10)
                ForEach(todas, id: \.id) { f in
                    HStack(spacing: 8) {
                        Circle().fill(f.c).frame(width: 8, height: 8)
                        Text(f.n).font(.subheadline.weight(f.id == destacar ? .bold : .regular))
                        if let w = f.w, w >= 1 { Text("\(Fmt.num(w, 0)) W").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text("\(Fmt.num(f.x.kwh / base * 100, 0)) %").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        Text(pesos ? pesosCL(f.x.clp) : "\(kwhTexto(f.x.kwh)) kWh").font(.subheadline.bold()).monospacedDigit()
                    }
                }
            }
        }
    }
}

/// En el panel del A/C (ClimaDetalle, 2026-12-11, pedido del dueño: «en la misma hoja del control del A/C»): el reparto de la
/// unidad exterior Hoy / Mes, con la pieza del panel destacada. Carga los datos de Consumos (los mismos de la pestaña).
struct RepartoACTarjeta: View {
    @Environment(Casa.self) private var casa
    /// id de la parte de esta pieza (`ac_master`, `ac_living`)
    let pieza: String?
    @State private var datos = ConsumosDatos()
    @State private var mes = false

    var body: some View {
        if let c = casa.manifiesto?.consumos,
           let q = c.categorias.flatMap(\.equipos).first(where: { $0.partes?.isEmpty == false }) {
            VStack(spacing: 8) {
                SelectorVidrio(opciones: [(false, "Hoy"), (true, "Mes")], seleccion: $mes, compacto: true).frame(width: 150)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if datos.cargado {
                    let cal = Calendar.current
                    PorPiezaTarjeta(q: q, datos: datos,
                                    desde: mes ? cal.dateInterval(of: .month, for: Date())!.start : cal.startOfDay(for: Date()),
                                    etiqueta: mes ? "este mes" : "hoy", destacar: pieza, titulo: "Unidad exterior")
                } else {
                    Tarjeta(padding: 16) { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
                }
            }
            .task(id: casa.fase == .conectada) {
                guard casa.fase == .conectada else { return }
                await datos.cargar(casa, c)
            }
        }
    }
}
