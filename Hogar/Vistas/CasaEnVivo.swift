import SwiftUI

// MARK: Casa en vivo (1.49.0, 2026-12-05, pedido del dueño: «no la quiero para qué falta para salir sino como un visualizador
// de estado»; propuesta «Casa en vivo», opción A elegida, con capas, línea de tiempo y la pantalla de reposo del iPad).
// Reemplaza a Ronda: el plano de la casa con capas (Ahora · Clima · Aire · Energía · Presencia · Seguridad) que cambian lo que
// pinta el piso de cada pieza, el estado general en la cabecera, «Lo que cambió» en la última hora y una línea de tiempo de
// 24 h que repinta el plano como estaba. «Apagar todo» vive en Modo casa (Antes de salir).

enum CapaCasa: String, CaseIterable, Identifiable {
    case ahora, clima, aire, energia, presencia, seguridad, wifi
    var id: String { rawValue }
    /// 1.53.0 (dueño: «solo el nombre de las piezas en la vista general y solo datos en las capas»): la unidad de la capa se dice
    /// una vez, en la esquina del plano, no en cada pieza
    var unidad: String? {
        switch self {
        case .clima: return "°C"
        case .aire: return "% humedad"
        case .energia: return "W"
        case .presencia: return "minutos"
        default: return nil
        }
    }
    var titulo: String {
        switch self {
        case .ahora: return "Ahora"
        case .clima: return "Clima"
        case .aire: return "Aire"
        case .energia: return "Energía"
        case .presencia: return "Presencia"
        case .seguridad: return "Seguridad"
        case .wifi: return "Wi-Fi"
        }
    }
}

extension Casa {
    /// Lo que conviene mirar: ventanas o puertas abiertas y alertas (detectores, puerta principal abierta > 2 min)
    func paraMirar() -> (abiertas: Int, alertas: [String]) {
        let ab = ronda().filter(\.alerta).count
        let al = (manifiesto?.piezas ?? []).filter { efectosPlano($0.id).alerta }.map(\.id)
        return (ab, al)
    }

    /// Recintos de una pieza en el plano (sin huecos)
    func recintos(_ id: String) -> [Manifiesto.Plano.Recinto] {
        (manifiesto?.plano?.recintos ?? []).filter { $0.p == id && $0.hueco != true }
    }

    /// Piezas que aparecen en el plano, en el orden del dueño
    var piezasPlano: [Manifiesto.Pieza] {
        let ids = Set((manifiesto?.plano?.recintos ?? []).compactMap(\.p))
        let orden = piezasOrdenadas
        let todas = orden + (manifiesto?.piezas ?? []).filter { p in !orden.contains { $0.id == p.id } }
        return todas.filter { ids.contains($0.id) }
    }

    /// Potencia de la pieza; si dos piezas comparten sensor (Walk-in y Clóset), cuenta solo para la primera del plano
    func potenciaPieza(_ id: String) -> Double? {
        guard let mapa = manifiesto?.plano?.potencia, let s = mapa[id] else { return nil }
        if let primera = piezasPlano.first(where: { mapa[$0.id] == s }), primera.id != id { return nil }
        return e(s)?.numero
    }
}

/// Escalas de color de las capas (fijas: el mismo color quiere decir lo mismo todos los días)
enum EscalaCapa {
    /// 18 °C azul → 27 °C rojo anaranjado
    static func temp(_ t: Double) -> Color {
        let u = max(0, min(1, (t - 18) / 9))
        return Color(hue: (215 - u * 200) / 360, saturation: 0.72, brightness: 0.92)
    }
    /// humedad: seca (arena) → buena (verde) → húmeda (azul)
    static func hum(_ h: Double) -> Color {
        let u = max(0, min(1, (h - 30) / 50))
        return Color(hue: (40 + u * 175) / 360, saturation: 0.62, brightness: 0.9)
    }
    static func co2(_ c: Double) -> Color { c >= 1300 ? ItemRonda.coral : c >= 1000 ? .hogar("amber") : .hogar("green") }
    static let presencia = Color(red: 0.36, green: 0.86, blue: 0.55)
}

/// Línea de tiempo de 24 h: los estados de luces, ventanas, duchas y A/C para repintar el plano en un momento dado
@MainActor @Observable final class LineaCasa {
    var cargada = false
    private(set) var desde = Date().addingTimeInterval(-86400)
    private var est: [String: [(Date, String)]] = [:]

    func estado(_ id: String, _ t: Date) -> String? {
        guard let xs = est[id] else { return nil }
        var r: String? = nil
        for (d, s) in xs { if d <= t { r = s } else { break } }
        return r
    }

    func cargar(_ casa: Casa, ids: [String]) async {
        guard !ids.isEmpty else { return }
        desde = Date().addingTimeInterval(-86400)
        let f = ISO8601DateFormatter()
        let r = try? await casa.comando(["type": "history/history_during_period", "entity_ids": ids, "minimal_response": true,
                                         "no_attributes": true, "significant_changes_only": false,
                                         "start_time": f.string(from: desde)])
        var out: [String: [(Date, String)]] = [:]
        for (id, v) in (r as? [String: Any]) ?? [:] {
            let filas = (v as? [[String: Any]]) ?? []
            out[id] = filas.compactMap { x in
                guard let s = x["s"] as? String else { return nil }
                let t = (x["lc"] as? Double) ?? (x["lu"] as? Double) ?? 0
                return (Date(timeIntervalSince1970: t), s)
            }
        }
        est = out
        cargada = true
    }
}

struct CasaEnVivoView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @Environment(\.dismiss) private var cerrar
    /// 1.52.0 (dueño: «en el iPad solo se muestra vertical; aprovechemos la pantalla con un botón de full screen»): apaisada, el
    /// plano grande a la izquierda (capas arriba, línea de 24 h abajo) y la columna de estado, fichas y cambios a la derecha
    var completa = false
    @State private var pantallaCompleta = ProcessInfo.processInfo.environment["HOGAR_DET"] == "casa-completa"
    private var maxPlano: CGFloat { completa ? 1600 : 720 }
    @AppStorage("casaVivo.capa") private var capaRaw = CapaCasa.ahora.rawValue
    /// DEBUG (capturas/QA): HOGAR_DET=calendario abre el calendario
    @State private var abrirCalendario = ProcessInfo.processInfo.environment["HOGAR_DET"] == "calendario"
    /// 1.50.0: access point abierto en la capa Wi-Fi
    @State private var apAbierto: Manifiesto.Plano.AP?
    @State private var abrir: String? = ProcessInfo.processInfo.environment["HOGAR_DET"].flatMap { $0.hasPrefix("plano:") ? String($0.dropFirst(6).split(separator: ":").first ?? "") : nil }
    @State private var linea = LineaCasa()
    /// momento elegido en la línea de tiempo (nil = ahora)
    @State private var momento: Date?
    @State private var reproduciendo = false
    @State private var cambios: [Casa.Evento] = []

    private var capa: CapaCasa { CapaCasa(rawValue: capaRaw) ?? .ahora }

    @Environment(\.colorScheme) private var esquemaCasa
    /// 1.53.1 (dueño: «no hemos usado el fondo negro»): en oscuro la pantalla es negra y el plano va sin tarjeta, flotando;
    /// en claro sigue en su tarjeta
    @ViewBuilder private func marcoPlano<V: View>(_ padding: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        if esquemaCasa == .dark { v().clipped() } else { Tarjeta(padding: padding) { v().clipped() } }
    }

    var body: some View {
        let todos = casa.ronda()
        let mirar = casa.paraMirar()
        Group {
            if completa { apaisada(todos, mirar) } else { vertical(todos, mirar) }
        }
        .background(esquemaCasa == .dark ? Color.black : Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Casa en vivo")
        .navigationBarTitleDisplayMode(completa ? .inline : .automatic)
        .fullScreenCover(isPresented: $pantallaCompleta) {
            NavigationStack { CasaEnVivoView(completa: true) }.environment(casa).environment(nav)
        }
        .task { await casa.cargarRegistro() }
        .navigationDestination(isPresented: $abrirCalendario) { CalendarioVista() }
        .sheet(item: $apAbierto) { a in WifiAPHoja(ap: a).presentationDetents([.medium, .large]).hojaOpaca() }
        .task(id: casa.sitio) { await cargar() }
        .navigationDestination(item: $abrir) { id in
            if let p = casa.manifiesto?.piezas.first(where: { $0.id == id }) { PiezaPlanoView(pieza: p) }
        }
        .toolbar {
            if completa {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { cerrar() } label: { Image(systemName: "arrow.down.right.and.arrow.up.left") }
                        .accessibilityLabel("Salir de pantalla completa")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { pantallaCompleta = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .accessibilityLabel("Pantalla completa")
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                InfoBoton(texto: "La casa en el plano. Cada capa pinta el piso de las piezas con lo suyo: Ahora (luces, clima, ducha y lavado), Clima (temperatura), Aire (humedad y CO₂), Energía (consumo), Presencia (dónde hay alguien), Seguridad (lo abierto y las alertas) y Wi-Fi (cada access point en su pieza con sus equipos conectados y la señal: verde buena, ámbar justa, rojo débil). La línea de tiempo muestra cómo estaba la casa en las últimas 24 h. Toca una pieza para abrirla con sus equipos.")
            }
        }
        .onAppear {   // DEBUG (capturas): HOGAR_CAPA=clima abre esa capa
            if let c = ProcessInfo.processInfo.environment["HOGAR_CAPA"], CapaCasa(rawValue: c) != nil { capaRaw = c }
        }
    }


    // MARK: disposición

    @ViewBuilder private func vertical(_ todos: [ItemRonda], _ mirar: (abiertas: Int, alertas: [String])) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                cabecera(mirar)
                selectorCapas
                if let pl = casa.manifiesto?.plano {
                    marcoPlano(10) { plano(pl, todos) }
                }
                if momento == nil { fichas(todos, mirar) }
                if momento == nil && capa == .wifi { WifiLista(tocar: { apAbierto = $0 }) }
                lineaTiempo
                if momento == nil { loQueCambio }
                // 1.51.0: el largo plazo (cortes, uso, humedad…) en el calendario de la casa
                if momento == nil {
                    NavigationLink { CalendarioVista() } label: {
                        Tarjeta(padding: 12) {
                            FilaDato(icono: "mdi:calendar-month", color: .hogar("blue"), titulo: "Calendario de la casa",
                                     sub: "Cortes, uso, humedad y energía día a día", valor: "", flecha: true)
                        }
                    }
                    .buttonStyle(.tocable)
                }
            }
            .padding(16)
        }
    }

    /// 1.52.0: pantalla completa del iPad. Izquierda (2/3): capas, el plano tan grande como quepa y la línea de 24 h; derecha:
    /// estado, fichas de la capa, lista de Wi-Fi, lo que cambió y el calendario (desplazable)
    /// 1.52.2: el plano de la pantalla completa. En la capa Ahora (sin momento elegido) es el de la vista sola, interactivo
    /// (pellizco, arrastre, giro, doble toque, luces al acercarse); en las demás capas, el plano con la capa
    @ViewBuilder private func planoGrande(_ pl: Manifiesto.Plano, _ todos: [ItemRonda]) -> some View {
        if capa == .ahora && momento == nil {
            marcoPlano(0) { PlanoCompleto(incrustado: true).frame(maxWidth: .infinity, maxHeight: .infinity) }
                .frame(maxHeight: .infinity)
        } else {
            marcoPlano(10) { plano(pl, todos).frame(maxWidth: .infinity, maxHeight: .infinity) }
                .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder private func apaisada(_ todos: [ItemRonda], _ mirar: (abiertas: Int, alertas: [String])) -> some View {
        GeometryReader { g in
          // 1.53.2 (dueño, foto del iPad en vertical: el plano y la columna derecha cortados): bajo 1000 pt (iPad vertical,
          // iPhone) va apilado; en horizontal, dos columnas de ancho fijo que suman exactamente la pantalla
          if g.size.width < 1000 {
            // iPhone: el plano grande arriba y lo demás debajo, desplazable
            VStack(alignment: .leading, spacing: 10) {
                selectorCapas
                if let pl = casa.manifiesto?.plano { planoGrande(pl, todos).frame(height: g.size.height * 0.55) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        cabecera(mirar)
                        if momento == nil { fichas(todos, mirar) }
                        if momento == nil && capa == .wifi { WifiLista(tocar: { apAbierto = $0 }) }
                        lineaTiempo
                        if momento == nil { loQueCambio }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
          } else {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { cabecera(mirar); selectorCapas }
                    if let pl = casa.manifiesto?.plano { planoGrande(pl, todos) }
                    lineaTiempo
                }
                .frame(width: (g.size.width - 58) * 0.66)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if momento == nil { fichas(todos, mirar) }
                        if momento == nil && capa == .wifi { WifiLista(tocar: { apAbierto = $0 }) }
                        if momento == nil { loQueCambio }
                        if momento == nil {
                            NavigationLink { CalendarioVista() } label: {
                                Tarjeta(padding: 12) {
                                    FilaDato(icono: "mdi:calendar-month", color: .hogar("blue"), titulo: "Calendario de la casa",
                                             sub: "Cortes, uso, humedad y energía día a día", valor: "", flecha: true)
                                }
                            }
                            .buttonStyle(.tocable)
                        }
                    }
                }
                .frame(width: (g.size.width - 58) * 0.34)
            }
            .padding(20)
          }
        }
    }

    // MARK: datos

    private var idsLinea: [String] {
        var ids: [String] = []
        guard let pl = casa.manifiesto?.plano else { return ids }
        for p in casa.piezasPlano {
            ids += p.luces.map(\.e)
            ids += p.vanos.map(\.e).filter { !$0.isEmpty }
            if let a = p.ac { ids.append(a) }
            if let pr = p.presencia { ids.append(pr) }   // 1.60.0 (idea 2): por dónde anduvo la gente
            ids += casa.equiposPlano(p, plano: pl, conHijas: false).map(\.id).filter { $0.hasPrefix("binary_sensor.ducha_") }
        }
        return Array(Set(ids))
    }

    private func cargar() async {
        let pl = casa.manifiesto?.plano
        let extra = casa.piezasPlano.flatMap { p in [p.temp, p.hum, p.co2, p.presencia, pl?.potencia?[p.id]].compactMap { $0 } } + (pl?.aps ?? []).map(\.e)
        await casa.suscribirExtra(extra)
        async let l: Void = linea.cargar(casa, ids: idsLinea)
        cambios = await casa.registro(idsLinea, horas: 1)
        await l
    }

    // MARK: cabecera

    private func cabecera(_ m: (abiertas: Int, alertas: [String])) -> some View {
        let n = m.abiertas + m.alertas.count
        return HStack(spacing: 8) {
            Button { withAnimation(.snappy) { capaRaw = CapaCasa.seguridad.rawValue; momento = nil } } label: {
                if let momento {
                    ChipDato(icono: "clock.arrow.circlepath", texto: Self.cuando(momento), color: Idioma.auto)
                } else if n == 0 {
                    ChipDato(icono: "checkmark", texto: "Todo en orden", color: .hogar("green"))
                } else {
                    ChipDato(icono: m.alertas.isEmpty ? "eye" : "exclamationmark.triangle.fill",
                             texto: "\(n) para mirar", color: m.alertas.isEmpty ? ItemRonda.coral : Casa.EfectosPlano.rojo)
                }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
    }

    private var selectorCapas: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(CapaCasa.allCases) { c in
                    let on = c == capa && momento == nil
                    Button { withAnimation(.snappy) { capaRaw = c.rawValue; momento = nil; reproduciendo = false } } label: {
                        Text(c.titulo).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 13).padding(.vertical, 7)
                            .foregroundStyle(on ? Color.white : Color.secondary)
                            .background(on ? Color.hogar("blue") : Color.secondary.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: plano

    @ViewBuilder private func plano(_ pl: Manifiesto.Plano, _ todos: [ItemRonda]) -> some View {
        if let t = momento {
            PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { linea.estado($0, t) == "on" },
                     tinte: { id in tinteEn(id, t, pl) }, tocar: { abrir = $0 }, maxAncho: maxPlano)
        } else {
            switch capa {
            case .ahora:
                PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { casa.e($0)?.estado == "on" },
                         tinte: { id in casa.tintePlano(id, todos) }, tocar: { abrir = $0 }, maxAncho: maxPlano,
                         capa: { f, _ in AnyView(EfectosPlanoCapa(plano: pl, f: f)) })
            case .wifi:
                PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { casa.e($0)?.estado == "on" },
                         tinte: { id in valor(id)?.tinte }, tocar: { abrir = $0 }, maxAncho: maxPlano, nombres: false,
                         capa: { f, _ in AnyView(WifiPlano(plano: pl, f: f, tocar: { apAbierto = $0 })) })
            default:
                PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { casa.e($0)?.estado == "on" },
                         tinte: { id in valor(id)?.tinte }, tocar: { abrir = $0 }, maxAncho: maxPlano, nombres: false,
                         capa: { f, _ in AnyView(CifrasPlano(plano: pl, f: f, cifra: { id in valor(id).flatMap { v in Self.soloCifra(v.texto).map { ($0, v.color) } } })) })
            }
        }
    }

    /// 1.53.0: en el plano de una capa va solo el número (la unidad está en la esquina); lo que no es número no se escribe
    /// (Seguridad y «ahora» en Presencia: el color de la pieza lo dice) y «hace 12 min» queda «12»
    /// 1.53.1 (dueño: «el texto sin los porcentajes… una W flotando»): la cifra va con su unidad («104 W», «64 %», «23,4°»);
    /// en Aire solo la humedad (el CO₂ alto ya tiñe la pieza)
    static func soloCifra(_ t: String) -> String? {
        let s = (t.hasPrefix("hace ") ? String(t.dropFirst(5)) : t).components(separatedBy: " · ").first ?? t
        guard s.first?.isNumber == true else { return nil }
        return s
    }

    /// Valor de la capa en una pieza: color del piso (con su opacidad), cifra y color de la cifra
    private func valor(_ id: String) -> (tinte: (Color, Double), texto: String, color: Color)? {
        guard let p = casa.manifiesto?.piezas.first(where: { $0.id == id }) else { return nil }
        // el clóset de networking mide equipos, no la casa (como en los promedios del Clima)
        if (capa == .clima || capa == .aire) && p.tecnica == true { return nil }
        switch capa {
        case .ahora: return nil
        case .clima:
            guard let t = casa.e(p.temp)?.numero else { return nil }
            let c = EscalaCapa.temp(t)
            return ((c, 0.5), "\(Fmt.num(t, 1))°", c)
        case .aire:
            // el CO₂ solo se escribe cuando conviene mirarlo (≥ 800 ppm); si no, la etiqueta se alarga sin decir nada
            if let co2 = casa.e(p.co2)?.numero, co2 >= 800, let h = casa.e(p.hum)?.numero {
                return ((EscalaCapa.hum(h), 0.45), "\(Int(h.rounded())) % · \(Int(co2)) ppm", EscalaCapa.co2(co2))
            }
            guard let h = casa.e(p.hum)?.numero else { return nil }
            let c = EscalaCapa.hum(h)
            return ((c, 0.45), "\(Int(h.rounded())) %", c)
        case .energia:
            guard let w = casa.potenciaPieza(id), w >= 5 else { return nil }
            return ((.hogar("amber"), min(0.6, 0.1 + w / 2500)), Fmt.watts(w), w > 500 ? .hogar("amber") : .secondary)
        case .presencia:
            guard let en = casa.e(p.presencia) else { return nil }
            if en.estado == "on" { return ((EscalaCapa.presencia, 0.38), "ahora", EscalaCapa.presencia) }
            let s = Date().timeIntervalSince(en.cambio)
            guard s < 3 * 3600 else { return nil }
            return ((EscalaCapa.presencia, s < 1800 ? 0.14 : 0.06), Fmt.hace(en.cambio), .secondary)
        case .seguridad:
            if casa.efectosPlano(id).alerta { return ((Casa.EfectosPlano.rojo, 0.45), "alerta", Casa.EfectosPlano.rojo) }
            let ab = casa.ronda().filter { $0.pieza == id && $0.alerta }.count
            guard ab > 0 else { return nil }
            return ((ItemRonda.coral, 0.3), ab == 1 ? "abierta" : "\(ab) abiertas", ItemRonda.coral)
        case .wifi:
            // 1.50.0: la pieza con su access point se tiñe con la señal de sus clientes
            guard let ap = (casa.manifiesto?.plano?.aps ?? []).first(where: { a in a.k.map { k in casa.manifiesto?.plano?.recintos.first { $0.k == k }?.p == id } ?? false }),
                  let s = casa.e(ap.e).flatMap({ WifiAP($0).senal }) else { return nil }
            let c = WifiAP.color(s)
            return ((c, 0.32), "", c)
        }
    }

    /// El piso de una pieza en un momento pasado: ducha, A/C y luces (como la capa Ahora)
    private func tinteEn(_ id: String, _ t: Date, _ pl: Manifiesto.Plano) -> (Color, Double)? {
        guard let p = casa.manifiesto?.piezas.first(where: { $0.id == id }) else { return nil }
        let eqs = casa.equiposPlano(p, plano: pl, conHijas: false)
        if eqs.contains(where: { $0.id.hasPrefix("binary_sensor.ducha_") && linea.estado($0.id, t) == "on" }) {
            return (Casa.ClimaPlano.ducha.color, 0.36)
        }
        if let a = p.ac, let s = linea.estado(a, t) {
            if s == "cool" { return (Casa.ClimaPlano.frio.color, 0.36) }
            if s == "heat" { return (Casa.ClimaPlano.calor.color, 0.36) }
        }
        let n = p.luces.filter { linea.estado($0.e, t) == "on" }.count
        if n > 0 { return (.hogar("amber"), min(0.34, 0.14 + 0.05 * Double(n))) }
        // 1.60.0 (idea 2, rastro): alguien en la pieza en ese momento = verde; estuvo en los 30 min anteriores = huella tenue
        if let pr = p.presencia {
            if linea.estado(pr, t) == "on" { return (EscalaCapa.presencia, 0.32) }
            if linea.estado(pr, t.addingTimeInterval(-900)) == "on" || linea.estado(pr, t.addingTimeInterval(-1800)) == "on" {
                return (EscalaCapa.presencia, 0.12)
            }
        }
        return nil
    }

    // MARK: fichas de la capa

    @ViewBuilder private func fichas(_ todos: [ItemRonda], _ m: (abiertas: Int, alertas: [String])) -> some View {
        let r = casa.manifiesto?.resumen
        let ps = casa.piezasPlano
        GrillaFichas {
            switch capa {
            case .ahora:
                let luces = todos.filter { $0.tipo == .luz }.count
                Ficha(icono: "mdi:lightbulb-group", valor: "\(luces)", etiqueta: luces == 1 ? "luz" : "luces", color: .hogar("amber"), activa: luces > 0)
                Ficha(icono: "mdi:window-open-variant", valor: "\(m.abiertas)", etiqueta: m.abiertas == 1 ? "abierta" : "abiertas",
                      color: m.abiertas > 0 ? ItemRonda.coral : .hogar("green"), activa: m.abiertas > 0)
                Ficha(icono: "mdi:flash", valor: Fmt.watts(casa.e(r?.potencia)?.numero), etiqueta: "la casa", color: .hogar("amber"))
            case .clima:
                let ts = ps.compactMap { p in casa.e(p.temp)?.numero.map { (p, $0) } }.filter { $0.0.tecnica != true && !$0.0.exterior }
                if let a = ts.max(by: { $0.1 < $1.1 }) { Ficha(icono: "mdi:thermometer-high", valor: Fmt.grados(a.1), etiqueta: a.0.nombreCorto, color: EscalaCapa.temp(a.1)) }
                if let b = ts.min(by: { $0.1 < $1.1 }) { Ficha(icono: "mdi:thermometer-low", valor: Fmt.grados(b.1), etiqueta: b.0.nombreCorto, color: EscalaCapa.temp(b.1)) }
                if let w = casa.e(r?.clima) { Ficha(icono: "mdi:weather-partly-cloudy", valor: Fmt.grados(w.num("temperature")), etiqueta: "afuera", color: .hogar("blue")) }
            case .aire:
                let hs = ps.compactMap { p in casa.e(p.hum)?.numero.map { (p, $0) } }.filter { $0.0.tecnica != true && !$0.0.exterior }
                let cs = ps.compactMap { p in casa.e(p.co2)?.numero.map { (p, $0) } }
                if let a = hs.max(by: { $0.1 < $1.1 }) { Ficha(icono: "mdi:water-percent", valor: "\(Int(a.1.rounded())) %", etiqueta: a.0.nombreCorto, color: EscalaCapa.hum(a.1)) }
                if let c = cs.max(by: { $0.1 < $1.1 }) { Ficha(icono: "mdi:molecule-co2", valor: "\(Int(c.1)) ppm", etiqueta: c.0.nombreCorto, color: EscalaCapa.co2(c.1)) }
                if let b = hs.min(by: { $0.1 < $1.1 }) { Ficha(icono: "mdi:water-outline", valor: "\(Int(b.1.rounded())) %", etiqueta: b.0.nombreCorto, color: EscalaCapa.hum(b.1)) }
            case .energia:
                let ws = ps.compactMap { p in casa.potenciaPieza(p.id).map { (p, $0) } }.filter { $0.1 >= 1 }.sorted { $0.1 > $1.1 }
                ForEach(Array(ws.prefix(3)), id: \.0.id) { p, w in
                    Ficha(icono: "mdi:flash", valor: Fmt.watts(w), etiqueta: p.nombreCorto, color: .hogar("amber"))
                }
            case .presencia:
                let con = ps.filter { casa.e($0.presencia)?.estado == "on" }
                Ficha(icono: "mdi:account-group", valor: Fmt.num(casa.e(r?.personas)?.numero), etiqueta: "en casa", color: EscalaCapa.presencia)
                Ficha(icono: "mdi:motion-sensor", valor: "\(con.count)", etiqueta: con.count == 1 ? "pieza con alguien" : "piezas con alguien", color: EscalaCapa.presencia, activa: !con.isEmpty)
                if let u = ps.compactMap({ p in casa.e(p.presencia).map { (p, $0) } }).filter({ $0.1.estado == "off" }).max(by: { $0.1.cambio < $1.1.cambio }) {
                    Ficha(icono: "mdi:history", valor: Fmt.hace(u.1.cambio), etiqueta: u.0.nombreCorto, color: .secondary)
                }
            case .seguridad:
                let al = casa.e(r?.alarma)?.estado ?? ""
                let armada = al.hasPrefix("armed")
                Ficha(icono: armada ? "mdi:shield-lock" : "mdi:shield-off-outline", valor: armada ? "Armada" : al == "triggered" ? "Disparada" : "Desarmada",
                      etiqueta: "alarma", color: al == "triggered" ? Casa.EfectosPlano.rojo : armada ? .hogar("green") : .secondary)
                Ficha(icono: "mdi:window-open-variant", valor: "\(m.abiertas)", etiqueta: m.abiertas == 1 ? "abierta" : "abiertas",
                      color: m.abiertas > 0 ? ItemRonda.coral : .hogar("green"), activa: m.abiertas > 0)
                Ficha(icono: m.alertas.isEmpty ? "mdi:smoke-detector-variant" : "mdi:smoke-detector-variant-alert",
                      valor: m.alertas.isEmpty ? "Sin alertas" : "\(m.alertas.count)", etiqueta: "detectores",
                      color: m.alertas.isEmpty ? .hogar("green") : Casa.EfectosPlano.rojo)
            case .wifi:
                let aps = (casa.manifiesto?.plano?.aps ?? []).compactMap { a in casa.e(a.e).map { (a, WifiAP($0)) } }
                let total = aps.reduce(0) { $0 + $1.1.clientes }, deb = aps.reduce(0) { $0 + $1.1.debiles }
                Ficha(icono: "mdi:devices", valor: "\(total)", etiqueta: "conectados", color: .hogar("blue"))
                Ficha(icono: "mdi:wifi-strength-1-alert", valor: "\(deb)", etiqueta: "con señal débil",
                      color: deb > 0 ? .hogar("amber") : .hogar("green"), activa: deb > 0)
                if let peor = aps.filter({ $0.1.senal != nil }).min(by: { ($0.1.senal ?? 0) < ($1.1.senal ?? 0) }) {
                    Ficha(icono: "mdi:access-point", valor: "\(Int(peor.1.senal ?? 0)) dBm", etiqueta: peor.0.n, color: WifiAP.color(peor.1.senal ?? -50))
                }
            }
        }
    }

    // MARK: línea de tiempo

    private var lineaTiempo: some View {
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Últimas 24 h", systemImage: "clock.arrow.circlepath").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(momento.map(Self.cuando) ?? "Ahora").font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(momento == nil ? Color.secondary : Idioma.auto)
                }
                GeometryReader { g in
                    let ancho = g.size.width
                    let fr = momento.map { CGFloat($0.timeIntervalSince(linea.desde) / 86400) } ?? 1
                    ZStack(alignment: .leading) {
                        cinta.frame(width: ancho, height: 40)
                        RoundedRectangle(cornerRadius: 2).fill(Color.primary).frame(width: 3, height: 46)
                            .shadow(color: .black.opacity(0.25), radius: 2)
                            .offset(x: max(0, min(ancho - 3, fr * ancho - 1.5)))
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                        reproduciendo = false
                        let u = max(0, min(1, v.location.x / max(ancho, 1)))
                        momento = u > 0.995 ? nil : linea.desde.addingTimeInterval(Double(u) * 86400)
                    })
                }
                .frame(height: 46)
                .opacity(linea.cargada ? 1 : 0.35)
                HStack {
                    Text("ayer \(Fmt.hora24(linea.desde))").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("ahora").font(.caption2).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    boton("−1 h", "gobackward.60") { reproduciendo = false; momento = max(linea.desde, (momento ?? Date()).addingTimeInterval(-3600)) }
                    boton(reproduciendo ? "Pausa" : "Reproducir", reproduciendo ? "pause.fill" : "play.fill", activo: reproduciendo) {
                        reproduciendo.toggle()
                        if reproduciendo { if momento == nil { momento = linea.desde }; Task { await reproducir() } }
                    }
                    boton("Ahora", "dot.radiowaves.left.and.right") { reproduciendo = false; momento = nil }
                }
                .disabled(!linea.cargada)
            }
        }
    }

    /// Actividad por media hora: cuántas luces había encendidas (alto) y si hubo ducha o A/C (color)
    private var cinta: some View {
        Canvas { ctx, size in
            guard linea.cargada, let pl = casa.manifiesto?.plano else { return }
            let luces = casa.piezasPlano.flatMap { $0.luces.map(\.e) }
            let duchas = casa.piezasPlano.flatMap { p in casa.equiposPlano(p, plano: pl, conHijas: false).map(\.id).filter { $0.hasPrefix("binary_sensor.ducha_") } }
            let n = 48, w = size.width / CGFloat(n)
            let vals: [Int] = (0..<n).map { i in
                let t = linea.desde.addingTimeInterval((Double(i) + 0.5) * 1800)
                return luces.filter { linea.estado($0, t) == "on" }.count
            }
            let tope = CGFloat(max(4, vals.max() ?? 1))
            for i in 0..<n {
                let h = max(3, CGFloat(vals[i]) / tope * (size.height - 8))
                let r = CGRect(x: CGFloat(i) * w + 0.6, y: size.height - h, width: w - 1.2, height: h)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(Color.hogar("amber").opacity(vals[i] == 0 ? 0.15 : 0.35 + 0.5 * Double(vals[i]) / Double(tope))))
                let t = linea.desde.addingTimeInterval((Double(i) + 0.5) * 1800)
                if duchas.contains(where: { linea.estado($0, t) == "on" }) {
                    ctx.fill(Path(ellipseIn: CGRect(x: CGFloat(i) * w + w / 2 - 2.2, y: 0, width: 4.4, height: 4.4)), with: .color(Casa.ClimaPlano.ducha.color))
                }
            }
        }
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    /// 24 h en ~16 s
    private func reproducir() async {
        while reproduciendo {
            try? await Task.sleep(for: .milliseconds(80))
            guard reproduciendo else { return }
            let t = (momento ?? linea.desde).addingTimeInterval(450)
            if t >= Date() { momento = nil; reproduciendo = false; return }
            momento = t
        }
    }

    private func boton(_ t: String, _ icono: String, activo: Bool = false, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Label(t, systemImage: icono).font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                .foregroundStyle(activo ? Idioma.auto : Color.primary)
                .background((activo ? Idioma.auto : Color.secondary).opacity(activo ? 0.2 : 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    static func cuando(_ d: Date) -> String {
        (Calendar.current.isDateInToday(d) ? "Hoy " : "Ayer ") + Fmt.hora24(d)
    }

    // MARK: lo que cambió

    private var loQueCambio: some View {
        let mapa = descripciones
        let xs = cambios.filter { mapa[$0.entidad] != nil }.prefix(6)
        return VStack(alignment: .leading, spacing: 8) {
            TituloGrupo(titulo: "Lo que cambió", icono: "mdi:history", color: .secondary)
            Tarjeta(padding: 12) {
                VStack(spacing: 0) {
                    if xs.isEmpty {
                        HStack { Text("Sin cambios en la última hora").font(.subheadline).foregroundStyle(.secondary); Spacer() }.padding(.vertical, 6)
                    }
                    ForEach(Array(xs.enumerated()), id: \.element.id) { i, ev in
                        let d = mapa[ev.entidad]!
                        let (texto, color) = d.texto(ev.estado)
                        Button { nav.entidad = ev.entidad } label: {
                            HStack(spacing: 10) {
                                Text(Fmt.hora24(ev.cuando)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 42, alignment: .leading)
                                Circle().fill(color).frame(width: 8, height: 8)
                                Text(texto).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 7).contentShape(Rectangle())
                        }
                        .buttonStyle(.tocable)
                        if i < xs.count - 1 { Divider() }
                    }
                }
            }
        }
    }

    private struct Desc {
        let nombre, pieza: String
        let tipo: ItemRonda.Tipo
        let ducha: Bool
        func texto(_ s: String) -> (String, Color) {
            if ducha { return (s == "on" ? "Ducha en \(pieza)" : "Terminó la ducha · \(pieza)", Casa.ClimaPlano.ducha.color) }
            switch tipo {
            case .apertura: return ("\(nombre) · \(pieza) \(s == "on" ? "abierta" : "cerrada")", s == "on" ? ItemRonda.coral : .secondary)
            case .ac:
                let modo = ["cool": "enfriando", "heat": "calentando", "dry": "secando", "fan_only": "ventilando", "off": "apagado"][s] ?? s
                return ("A/C \(pieza) \(modo)", s == "off" ? .secondary : .hogar("blue"))
            default: return ("\(nombre) · \(pieza) \(s == "on" ? "encendida" : "apagada")", s == "on" ? .hogar("amber") : .secondary)
            }
        }
    }

    private var descripciones: [String: Desc] {
        var m: [String: Desc] = [:]
        guard let pl = casa.manifiesto?.plano else { return m }
        for p in casa.piezasPlano {
            let pn = p.nombreCorto
            for l in p.luces { m[l.e] = Desc(nombre: l.n, pieza: pn, tipo: .luz, ducha: false) }
            for v in p.vanos where !v.e.isEmpty { m[v.e] = Desc(nombre: casa.nombreVano(v, en: p), pieza: pn, tipo: .apertura, ducha: false) }
            if let a = p.ac { m[a] = Desc(nombre: "A/C", pieza: pn, tipo: .ac, ducha: false) }
            for q in casa.equiposPlano(p, plano: pl, conHijas: false) where q.id.hasPrefix("binary_sensor.ducha_") {
                m[q.id] = Desc(nombre: "Ducha", pieza: pn, tipo: .extractor, ducha: true)
            }
        }
        return m
    }
}

/// Cifras de una capa sobre el plano, bajo el nombre de cada pieza
struct CifrasPlano: View {
    @Environment(\.colorScheme) private var esquema
    let plano: Manifiesto.Plano
    let f: (CGPoint) -> CGPoint
    let cifra: (String) -> (String, Color)?

    var body: some View {
        let oscuro = esquema == .dark
        let piezas = Array(Set(plano.recintos.compactMap(\.p))).sorted()
        // 1.53.0 (dueño, propuesta B + «solo datos en las capas»): la cifra sola pintada en el piso de su pieza, en la perspectiva
        // del plano, sin cápsula, sin nombre y sin unidad; grande y delgada en las piezas grandes, chica en las chicas
        // 1.53.1 (dueño: «el 36 parece ser el que más consume»): el tamaño sigue al valor (en Energía, raíz del valor sobre el
        // mayor) y no al tamaño de la pieza; en las demás capas, todas iguales
        let valores = piezas.compactMap { cifra($0).flatMap { Self.numero($0.0) } }
        let mayor = max(1, valores.max() ?? 1)
        Canvas { ctx, size in
            // 1.53.1 (dueño: «si la pieza es muy chica usa el modelo A y lo sacas fuera de la pieza»): rótulo al margen con
            // una línea fina hasta su pieza
            var fuera: [(p: CGPoint, nombre: String, t: String, c: Color, izq: Bool)] = []
            for id in piezas {
                let rs = plano.recintos.filter { $0.p == id && $0.hueco != true }
                guard let (t, c) = cifra(id), let r = rs.first(where: { $0.lab != nil }) ?? rs.max(by: { $0.puntos.count < $1.puntos.count }) else { continue }
                let piso = Self.piso(r, f)
                let watts = t.hasSuffix("W")
                let v = Self.numero(t) ?? 0
                let tam: CGFloat = watts ? 13 + 15 * CGFloat((v / mayor).squareRoot()) : 17
                let tinta = oscuro ? Color.white.opacity(watts ? 0.55 + 0.4 * (v / mayor).squareRoot() : 0.92) : Color(red: 0.16, green: 0.18, blue: 0.24)
                let partes = t.split(separator: " ", maxSplits: 1).map(String.init)
                let txt = ctx.resolve((Text(partes[0]).font(.system(size: tam, weight: .light).monospacedDigit())
                    + Text(partes.count > 1 ? " " + partes[1] : "").font(.system(size: tam * 0.55, weight: .regular)))
                    .foregroundStyle(tinta))
                // largo de la pieza a lo largo del texto: lo que no cabe se omite (dueño: «prefiero que se omitan»); la pieza
                // queda con su tono y el valor sigue en las fichas y al tocarla
                // si cabe con poco ajuste va en el piso; si no, al margen (modelo A)
                let medida = txt.measure(in: CGSize(width: 1000, height: 200))
                let escala = min(1, piso.largo * 0.8 / max(1, medida.width), piso.lado * 0.75 / max(1, medida.height))
                guard escala >= 0.8 else {
                    let nombre = plano.recintos.first { $0.p == id && $0.lab != nil }?.lab ?? r.lab ?? ""
                    fuera.append((piso.c, nombre, t, c, piso.c.x < size.width / 2)); continue
                }
                // 1.53.2: si la cifra se sale del borde del plano (pieza pegada al borde), se corre hacia adentro
                let w2 = medida.width * escala / 2, h2 = medida.height * escala / 2
                let xs = [-1.0, 1.0].flatMap { a in [-1.0, 1.0].map { b in piso.c.x + piso.u.x * w2 * a + piso.v.x * h2 * b } }
                let ys = [-1.0, 1.0].flatMap { a in [-1.0, 1.0].map { b in piso.c.y + piso.u.y * w2 * a + piso.v.y * h2 * b } }
                let corre = CGPoint(x: max(0, 4 - xs.min()!) - max(0, xs.max()! - (size.width - 4)),
                                    y: max(0, 4 - ys.min()!) - max(0, ys.max()! - (size.height - 4)))
                var l = ctx
                l.translateBy(x: piso.c.x + corre.x, y: piso.c.y + corre.y)
                l.concatenate(piso.t)
                l.scaleBy(x: escala, y: escala)
                if oscuro { l.addFilter(.shadow(color: c.opacity(0.55), radius: 6)) }
                l.draw(txt, at: .zero, anchor: .center)
            }
            // rótulos al margen, en las esquinas de arriba (el plano en diamante las deja libres), uno bajo otro
            let gris = oscuro ? Color.white.opacity(0.45) : Color.black.opacity(0.4)
            let tinta = oscuro ? Color.white.opacity(0.92) : Color(red: 0.16, green: 0.18, blue: 0.24)
            for izq in [true, false] {
                var ly: CGFloat = 4
                for f in fuera.filter({ $0.izq == izq }).sorted(by: { $0.p.y < $1.p.y }) {
                    ly += 30
                    let x: CGFloat = izq ? 4 : size.width - 4
                    let nom = ctx.resolve(Text(f.nombre.uppercased()).font(.system(size: 8.5, weight: .medium, design: .monospaced)).tracking(1.1).foregroundStyle(gris))
                    let partes = f.t.split(separator: " ", maxSplits: 1).map(String.init)
                    let val = ctx.resolve((Text(partes[0]).font(.system(size: 15, weight: .light).monospacedDigit())
                        + Text(partes.count > 1 ? " " + partes[1] : "").font(.system(size: 9, weight: .regular))).foregroundStyle(tinta))
                    let ancho = max(nom.measure(in: CGSize(width: 300, height: 40)).width, val.measure(in: CGSize(width: 300, height: 40)).width)
                    let borde = izq ? x + ancho + 6 : x - ancho - 6
                    // la línea: del punto de la pieza al borde interior del rótulo, con un subrayado fino bajo la cifra
                    var linea = Path(); linea.move(to: f.p); linea.addLine(to: CGPoint(x: borde, y: ly + 2))
                    linea.addLine(to: CGPoint(x: x, y: ly + 2))
                    ctx.stroke(linea, with: .color(gris), lineWidth: 0.7)
                    ctx.fill(Path(ellipseIn: CGRect(x: f.p.x - 2.5, y: f.p.y - 2.5, width: 5, height: 5)), with: .color(f.c))
                    ctx.draw(nom, at: CGPoint(x: x, y: ly - 15), anchor: izq ? .leading : .trailing)
                    ctx.draw(val, at: CGPoint(x: x, y: ly - 4), anchor: izq ? .leading : .trailing)
                }
            }
        }
        .allowsHitTesting(false)
        .transaction { $0.animation = nil }
    }

    /// el número de una cifra («1,2 kW» → 1200, «104 W» → 104, «23,4°» → 23.4)
    static func numero(_ t: String) -> Double? {
        let n = t.prefix { $0.isNumber || $0 == "," || $0 == "." }.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        guard let d = Double(n) else { return nil }
        return t.hasSuffix("kW") ? d * 1000 : d
    }

    /// el plano del piso de una pieza en pantalla: centro, ejes unitarios (u a lo largo del texto, v hacia abajo del texto),
    /// la transformación que acuesta el texto en el piso (sin espejar ni dejarlo de cabeza, con cualquier giro) y su lado menor
    static func piso(_ r: Manifiesto.Plano.Recinto, _ f: (CGPoint) -> CGPoint) -> (c: CGPoint, u: CGPoint, v: CGPoint, t: CGAffineTransform, lado: CGFloat, largo: CGFloat) {
        let c0 = r.centro, c = f(c0)
        func eje(_ d: CGPoint) -> CGPoint { let q = f(CGPoint(x: c0.x + d.x * 10, y: c0.y + d.y * 10)); return CGPoint(x: (q.x - c.x) / 10, y: (q.y - c.y) / 10) }
        let ex = eje(CGPoint(x: 1, y: 0)), ey = eje(CGPoint(x: 0, y: 1))
        let k = max(0.0001, hypot(ex.x, ex.y))
        // 1.53.1: u sigue el lado LARGO de la pieza (la cifra cabe en las angostas, como la cocina), en el sentido que se lee
        // (hacia la derecha en pantalla); v es el otro eje, hacia abajo del texto (sin espejar)
        let xs = r.puntos.map(\.x), ys = r.puntos.map(\.y)
        let ax = CGFloat(xs.max()! - xs.min()!), ay = CGFloat(ys.max()! - ys.min()!)
        let n = { (p: CGPoint) in CGPoint(x: p.x / k, y: p.y / k) }
        let (largoEje, cortoEje) = ax >= ay ? (n(ex), n(ey)) : (n(ey), n(ex))
        let u = largoEje.x >= 0 ? largoEje : CGPoint(x: -largoEje.x, y: -largoEje.y)
        let v = u.x * cortoEje.y - u.y * cortoEje.x > 0 ? cortoEje : CGPoint(x: -cortoEje.x, y: -cortoEje.y)
        return (c, u, v, CGAffineTransform(a: u.x, b: u.y, c: v.x, d: v.y, tx: 0, ty: 0), min(ax, ay) * k, max(ax, ay) * k)
    }
}

/// 1.49.0 (dueño: «pantalla en reposo, probémosla»): el panel de la pared en reposo muestra la casa (capa Ahora, sin
/// nombres) con la hora chica en un rincón; se corre un poco cada minuto para no marcar la pantalla.
struct ReposoPlano: View {
    @Environment(Casa.self) private var casa
    private let control = ControlPared.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TimelineView(.periodic(from: .now, by: 20)) { t in
                let m = Calendar.current.component(.minute, from: t.date)
                ZStack(alignment: .bottomLeading) {
                    if let pl = casa.manifiesto?.plano {
                        let todos = casa.ronda()
                        PlanoIso(plano: pl, ventanas: casa.ventanasEfectivas(pl), abierta: { casa.e($0)?.estado == "on" },
                                 tinte: { id in casa.tintePlano(id, todos) }, maxAncho: 1100, nombres: false,
                                 capa: { f, _ in AnyView(EfectosPlanoCapa(plano: pl, f: f)) })
                            .padding(60)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.hora24(t.date)).font(.system(size: 64, weight: .thin, design: .rounded)).monospacedDigit()
                        if let w = casa.e(casa.manifiesto?.resumen.clima) {
                            Text("\(Fmt.grados(w.num("temperature"))) afuera").font(.title3).foregroundStyle(.secondary)
                        }
                    }
                    .padding(40)
                    RelojEnergia(tam: 190)   // 1.57.0: el consumo de las últimas 24 h, abajo a la derecha
                        .padding(40)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
                .offset(x: CGFloat(m % 7 - 3) * 6, y: CGFloat(m % 5 - 2) * 6)
            }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .opacity(control.esNoche ? 0.5 : 0.9)
        }
        .contentShape(Rectangle())
    }
}
