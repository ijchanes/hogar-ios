import SwiftUI

// MARK: Respaldo con baterías (1.18.0, 2026-11-28, propuesta aprobada por el dueño: canvas «Respaldo en Hogar»)
// Marbella: BLUETTI Apex 300 + B500K en el closet de red; un ATS pasa toda la casa al Apex en un corte. Tres estados
// (input_select.respaldo_estado de ha_automations/respaldo_marbella.py): Red (verde) · Batería (ámbar) · Generador (naranja).
// Hasta que el Apex esté conectado (sin `sensor.apex_bateria`) la pestaña es una VISTA PREVIA con datos de ejemplo y un
// selector para recorrer los tres estados.

enum EstadoRespaldo: String, CaseIterable, Hashable {
    case red = "Red", bateria = "Batería", generador = "Generador"
    var color: Color {
        switch self {
        case .red: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .bateria: return Color(red: 1, green: 0.62, blue: 0.04)
        case .generador: return Color(red: 1, green: 0.45, blue: 0.1)
        }
    }
    var titulo: String {
        switch self {
        case .red: return "Con red"
        case .bateria: return "Sin luz · en batería"
        case .generador: return "Generador conectado"
        }
    }
    var sf: String {
        switch self {
        case .red: return "bolt.fill"
        case .bateria: return "bolt.slash.fill"
        case .generador: return "fuelpump.fill"
        }
    }
}

/// Lecturas del respaldo (reales o de ejemplo) en un solo lugar.
struct LecturaRespaldo {
    var estado: EstadoRespaldo
    var soc: Double            // %
    var entrada: Double        // W que entran al Apex (red o generador)
    var salida: Double         // W que salen del Apex (la red del closet; en un corte, la casa)
    var solar: Double
    var casa: Double?          // W de toda la casa (medidor general)
    var desde: Date?
    var previa: Bool
    var modoCarga: String?
    var salidaAC: Bool

    /// Horas que quedan a una carga dada (W en la salida): capacidad útil × SoC ÷ (carga / η + consumo propio del Apex)
    func horas(_ r: Manifiesto.Respaldo, carga w: Double) -> Double {
        r.util * 1000 * soc / 100 / (max(w, 0) / 0.9 + r.propio_w)
    }

    static func ejemplo(_ e: EstadoRespaldo) -> LecturaRespaldo {
        switch e {
        case .red: return .init(estado: .red, soc: 100, entrada: 104, salida: 92, solar: 0, casa: 238, desde: nil, previa: true,
                                modoCarga: "Standard", salidaAC: true)
        case .bateria: return .init(estado: .bateria, soc: 76, entrada: 0, salida: 168, solar: 0, casa: 168,
                                    desde: Date().addingTimeInterval(-2 * 3600 - 14 * 60), previa: true, modoCarga: "Standard", salidaAC: true)
        case .generador: return .init(estado: .generador, soc: 42, entrada: 2100, salida: 700, solar: 0, casa: 700,
                                      desde: Date().addingTimeInterval(-38 * 60), previa: true, modoCarga: "Standard", salidaAC: true)
        }
    }
}

extension Casa {
    func lecturaRespaldo(_ r: Manifiesto.Respaldo, previa ej: EstadoRespaldo) -> LecturaRespaldo {
        guard let soc = e(r.soc)?.numero else { return .ejemplo(ej) }
        let est = EstadoRespaldo(rawValue: e(r.estado)?.estado ?? "") ?? .red
        let n: (String?) -> Double? = { [self] id in e(id)?.numero }
        let desde = e(r.desde).flatMap { $0.disponible ? ISO8601DateFormatter.local($0.estado) : nil }
        return .init(estado: est, soc: soc, entrada: n(r.entrada) ?? 0, salida: n(r.salida) ?? 0, solar: n(r.solar) ?? 0,
                     casa: n(r.casa), desde: est == .red ? nil : desde, previa: false, modoCarga: e(r.modo_carga)?.estado,
                     salidaAC: e(r.salida_ac)?.estado != "off")
    }
}

private extension ISO8601DateFormatter {
    /// input_datetime trae «2026-11-28 21:40:00» (hora local, sin zona)
    static func local(_ s: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: s)
    }
}

struct RespaldoVista: View {
    @Environment(Casa.self) private var casa
    /// vista previa: el estado que se muestra mientras el Apex no está (DEBUG HOGAR_RESPALDO=bateria|generador para capturas)
    @State private var previa: EstadoRespaldo = {
        switch ProcessInfo.processInfo.environment["HOGAR_RESPALDO"] {
        case "bateria": return .bateria
        case "generador": return .generador
        default: return .red
        }
    }()

    var body: some View {
        if let r = casa.manifiesto?.respaldo {
            let l = casa.lecturaRespaldo(r, previa: previa)
            VStack(alignment: .leading, spacing: 12) {
                if l.previa {
                    VStack(alignment: .leading, spacing: 8) {
                        Pildora(texto: "Vista previa · el Apex aún no está conectado", color: .secondary)
                        SelectorVidrio(opciones: EstadoRespaldo.allCases.map { ($0, $0 == .red ? "Con red" : $0 == .bateria ? "Corte" : "Generador") },
                                       seleccion: $previa, compacto: true)
                    }
                }
                // 1.22.0: el equipo (foto, estilo auto) y por dónde se alimenta la casa ahora (animado)
                let tope = r.limite.flatMap { casa.e($0)?.numero } ?? 80
                let maxima = r.carga_max.flatMap { casa.e($0)?.estado } == "on"
                EquipoRespaldo(r: r, l: l, tope: tope, maxima: maxima)
                // 1.24.5: el flujo de la energía vive en su propia pestaña (Energía › Flujo), pedido del dueño
                switch l.estado {
                case .red: ConRed(r: r, l: l)
                case .bateria: EnBateria(r: r, l: l)
                case .generador: ConGenerador(r: r, l: l)
                }
                TituloGrupo(titulo: "Cuidar la batería", icono: "mdi:battery-heart-variant", color: EstadoRespaldo.red.color)
                CargaRespaldo(r: r, previa: l.previa)
                MantencionRespaldo(r: r, previa: l.previa)
                Button { Presentador.hoja(casa) { ApexHoja(r: r, previa: l.previa ? l : nil) } } label: {
                    FilaDato(icono: "mdi:home-battery-outline", color: l.estado.color, titulo: "Apex 300 + B500K",
                             sub: l.estado == .red ? "Salida \(Fmt.watts(l.salida)) · la red del closet" : "Salida \(Fmt.watts(l.salida))",
                             valor: "\(Fmt.num(l.soc)) %", nota: Fmt.kwh(r.capacidad), flecha: true)
                }.buttonStyle(.tocable)
                if let info = r.info { NotaInfo(texto: info) }
            }
            .animation(.snappy, value: previa)
            .task {
                await casa.suscribirExtra(r.entidades)
                // DEBUG (capturas): HOGAR_RESPALDO=apex abre el detalle del Apex
                if ProcessInfo.processInfo.environment["HOGAR_RESPALDO"] == "apex" {
                    try? await Task.sleep(for: .seconds(1))
                    Presentador.hoja(casa) { ApexHoja(r: r, previa: casa.e(r.soc) == nil ? .ejemplo(.red) : nil) }
                }
            }
        }
    }
}

// MARK: piezas

/// La batería partida en sus módulos (Apex · B500K), cada uno con su ancho según su capacidad y lleno al SoC.
struct BarraPacks: View {
    let packs: [Manifiesto.Respaldo.Pack]
    let soc: Double
    let color: Color
    var body: some View {
        let tot = max(packs.reduce(0) { $0 + $1.kwh }, 0.1)
        GeometryReader { g in
            HStack(spacing: 3) {
                ForEach(packs, id: \.self) { p in
                    let w = (g.size.width - CGFloat(packs.count - 1) * 3) * CGFloat(p.kwh / tot)
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.opacity(0.16))
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, w * CGFloat(min(1, max(0, soc / 100)))))
                        Text(p.n).font(.caption2.weight(.bold)).foregroundStyle(soc > 30 ? Color.black.opacity(0.75) : .secondary).padding(.leading, 8)
                    }
                    .frame(width: w)
                }
            }
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Batería \(Fmt.num(soc)) por ciento")
    }
}

/// Nodo del flujo (círculo con su ícono y nombre).
private struct NodoFlujo: View {
    let sf: String, color: Color, nombre: String
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: sf).font(.system(size: 17, weight: .semibold)).foregroundStyle(color)
                .frame(width: 44, height: 44).background(color.opacity(0.16), in: Circle())
            Text(nombre).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(width: 76)
    }
}

private struct FlechaFlujo: View {
    let w: Double, color: Color
    var body: some View {
        VStack(spacing: 4) {
            Text(Fmt.watts(w)).font(.caption.weight(.bold)).monospacedDigit()
            Capsule().fill(color.opacity(w > 0 ? 0.85 : 0.2)).frame(height: 3)
        }.frame(maxWidth: .infinity)
    }
}

// MARK: con red

private struct ConRed: View {
    let r: Manifiesto.Respaldo
    let l: LecturaRespaldo
    var body: some View {
        let c = EstadoRespaldo.red.color
        Heroe(etiqueta: "Batería", icono: "mdi:home-battery-outline", color: c, cifra: "\(Fmt.num(l.soc)) %",
              detalle: l.soc >= 99 ? "llena · lista" : "cargando",
              delta: AnyView(Pildora(texto: "Con red", color: c))) {
            BarraPacks(packs: r.packs, soc: l.soc, color: c)
            HStack(spacing: 6) {
                MiniCifra(valor: Fmt.kwh(r.capacidad), etiqueta: "batería")
                MiniCifra(valor: "~\(Fmt.num(l.horas(r, carga: 145))) h", etiqueta: "si se corta", color: c)
                MiniCifra(valor: RespaldoTexto.modo(l.modoCarga), etiqueta: "modo de carga")
            }
        }
        TituloGrupo(titulo: "Si se corta la luz", icono: "mdi:transmission-tower-off", color: EstadoRespaldo.bateria.color)
        let vacia = l.horas(r, carga: 145), alla = l.horas(r, carga: 300)
        FilaDato(icono: "mdi:home-outline", color: c, titulo: "Casa vacía, con plan de cargas", sub: "~145 W",
                 valor: "~\(Fmt.num(vacia)) h", fraccion: 1)
        FilaDato(icono: "mdi:account-outline", color: c, titulo: "Estoy allá, sin horno", sub: "~300 W",
                 valor: "~\(Fmt.num(alla)) h", fraccion: alla / max(vacia, 1))
        FilaDato(icono: "mdi:engine-outline", color: EstadoRespaldo.generador.color, titulo: "Con generador",
                 sub: "inverter \(Fmt.num(r.generador_kva ?? 3)) kVA · fase 2", valor: "sin fin")
    }
}

// MARK: en batería (corte)

private struct EnBateria: View {
    @Environment(Casa.self) private var casa
    let r: Manifiesto.Respaldo
    let l: LecturaRespaldo
    var body: some View {
        let c = EstadoRespaldo.bateria.color
        let horas = l.horas(r, carga: l.salida)
        let fin = Date().addingTimeInterval(horas * 3600)
        let vacia = (casa.e(r.presencia)?.numero ?? 0) == 0 || l.previa
        Heroe(etiqueta: l.desde.map { "Sin luz \(Fmt.hace($0))" } ?? "Sin luz", icono: "mdi:transmission-tower-off", color: c,
              cifra: "\(Fmt.num(l.soc)) %", detalle: "~\(Fmt.num(horas)) h",
              delta: AnyView(Pildora(texto: "En batería", color: c, icono: EstadoRespaldo.bateria.sf, activo: true))) {
            LineaAutonomia(horas: horas, color: c)
            Text("Alcanza hasta el \(RespaldoTexto.diaHora(fin))").font(.caption.weight(.semibold)).foregroundStyle(c)
            HStack(spacing: 6) {
                MiniCifra(valor: Fmt.watts(l.salida), etiqueta: "la casa ahora")
                MiniCifra(valor: l.desde.map { Fmt.kwh(max(0, Date().timeIntervalSince($0) / 3600 * l.salida / 1000)) } ?? "–",
                          etiqueta: "usados")
                MiniCifra(valor: Fmt.kwh(r.util * l.soc / 100), etiqueta: "quedan")
            }
        }
        PlanCargas(r: r, l: l, vacia: vacia)
    }
}

/// «Hasta cuándo alcanza»: 48 h a la vista sobre las franjas de noche (21–07) y día; la parte ámbar = lo que alcanza.
struct LineaAutonomia: View {
    let horas: Double
    let color: Color
    var body: some View {
        let ahora = Date(), cal = Calendar.current
        let franjas: [(Bool, Double)] = (0..<48).map { h in
            let hr = cal.component(.hour, from: ahora.addingTimeInterval(Double(h) * 3600))
            return (hr >= 21 || hr < 7, 1)
        }
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(franjas.indices, id: \.self) { i in
                            Rectangle().fill(franjas[i].0 ? Color.indigo.opacity(0.28) : Color.yellow.opacity(0.16))
                        }
                    }
                    Rectangle().fill(LinearGradient(colors: [color.opacity(0.9), color.opacity(0.55)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: g.size.width * CGFloat(min(1, horas / 48)))
                        .overlay(alignment: .trailing) { Rectangle().fill(color).frame(width: 3) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .frame(height: 28)
            HStack {
                Text("ahora"); Spacer(); Text("+24 h"); Spacer(); Text("+48 h")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("La batería alcanza unas \(Fmt.num(horas)) horas")
    }
}

/// Lo que el plan de cargas tiene cortado, encendido o en pausa (cápsulas). Pausar/retomar el plan con confirmación.
private struct PlanCargas: View {
    @Environment(Casa.self) private var casa
    let r: Manifiesto.Respaldo
    let l: LecturaRespaldo
    let vacia: Bool
    var body: some View {
        let activo = l.previa || casa.e(r.plan)?.estado != "off"
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(vacia ? "Plan de cargas · casa vacía" : "Plan de cargas · estoy allá").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(activo ? "automático" : "en pausa").font(.caption).foregroundStyle(.secondary)
                }
                GrillaFlujo(espacio: 6) {
                    ForEach(r.siempre ?? [], id: \.self) { n in Capsula(texto: n, tipo: .on) }
                    ForEach(r.plan_items, id: \.self) { it in Capsula(texto: it.n, tipo: tipo(it)) }
                }
                Button {
                    guard !l.previa else { return }
                    if activo {
                        Presentador.confirmar("Pausar el plan", "Lo cortado vuelve a encenderse y la batería dura menos.", boton: "Pausar") {
                            casa.servicio("input_boolean", "turn_off", entidad: r.plan)
                        }
                    } else { casa.servicio("input_boolean", "turn_on", entidad: r.plan) }
                } label: {
                    Text(activo ? "Pausar el plan" : "Retomar el plan").font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }.buttonStyle(.tocable)
            }
        }
    }

    private func tipo(_ it: Manifiesto.Respaldo.Item) -> Capsula.Tipo {
        if l.previa {   // ejemplo: lo que cortaría el plan con la casa vacía
            if it.e.hasPrefix("humidifier.") { return .pausa }
            return ["Cámaras", "Dormitorios", "Living"].contains(it.n) ? .on : .off
        }
        guard let e = casa.e(it.e), e.disponible else { return .sinDato }
        if it.e.hasPrefix("humidifier.") { return e.estado == "on" ? .on : .pausa }
        let encendido = it.inv == true ? e.estado == "off" : e.estado == "on"
        return encendido ? .on : .off
    }
}

struct Capsula: View {
    enum Tipo { case on, off, pausa, sinDato }
    let texto: String
    let tipo: Tipo
    var body: some View {
        let (fg, bg): (Color, Color) = switch tipo {
        case .on: (Color(red: 0.2, green: 0.75, blue: 0.4), Color.green.opacity(0.14))
        case .off: (.secondary, Color.secondary.opacity(0.1))
        case .pausa: (.orange, Color.orange.opacity(0.14))
        case .sinDato: (.secondary, Color.secondary.opacity(0.06))
        }
        Text(tipo == .pausa ? "\(texto) · pausa" : texto)
            .font(.caption.weight(.semibold)).strikethrough(tipo == .off).foregroundStyle(fg)
            .padding(.horizontal, 10).padding(.vertical, 6).background(bg, in: Capsule())
    }
}

// MARK: generador

private struct ConGenerador: View {
    let r: Manifiesto.Respaldo
    let l: LecturaRespaldo
    var body: some View {
        let c = EstadoRespaldo.generador.color, verde = EstadoRespaldo.red.color
        let casaW = l.salida, carga = max(0, l.entrada - l.salida), margen = max(0, r.tope_w - l.entrada)
        let falta = r.capacidad * (100 - l.soc) / 100 * 1000
        let lleno = carga > 50 ? Date().addingTimeInterval(falta / (carga * 0.9) * 3600) : nil
        Heroe(etiqueta: l.desde.map { "Generador \(Fmt.hace($0))" } ?? "Generador", icono: "mdi:engine-outline", color: c,
              cifra: "\(Fmt.num(l.soc)) %", detalle: carga > 50 ? "cargando" : "",
              delta: AnyView(Pildora(texto: "Generador", color: c, icono: EstadoRespaldo.generador.sf, activo: true))) {
            HStack {
                Text("El generador entrega").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(Fmt.watts(l.entrada)).font(.subheadline.weight(.bold)).foregroundStyle(c).monospacedDigit()
            }
            BarraPartes(partes: [(.yellow, casaW), (verde, carga), (Color.secondary.opacity(0.35), margen)], alto: 16)
            LeyendaPuntos(items: [("Casa \(Fmt.watts(casaW))", .yellow), ("Batería \(Fmt.watts(carga))", verde),
                                  ("Margen \(Fmt.watts(margen))", .secondary)])
            HStack(spacing: 6) {
                MiniCifra(valor: lleno.map(Fmt.hora24) ?? "–", etiqueta: "llena a las")
                MiniCifra(valor: RespaldoTexto.modo(l.modoCarga), etiqueta: "modo de carga")
                MiniCifra(valor: Fmt.watts(r.tope_w), etiqueta: "tope de entrada")
            }
        }
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                Text("Qué puedo usar ahora").font(.subheadline.weight(.semibold))
                GrillaFlujo(espacio: 6) {
                    Capsula(texto: "Lavadora", tipo: .on); Capsula(texto: "Secadora", tipo: .on)
                    Capsula(texto: "Horno", tipo: .off); Capsula(texto: "Encimera", tipo: .off)
                }
                Text("De a uno. El horno y la encimera vuelven con la red.").font(.caption).foregroundStyle(.secondary)
            }
        }
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                Text("Cuando vuelva la luz").font(.subheadline.weight(.semibold))
                HStack(spacing: 6) {
                    MiniCifra(valor: "1", etiqueta: "el ATS pasa solo")
                    MiniCifra(valor: "2", etiqueta: "conmutador a red")
                    MiniCifra(valor: "3", etiqueta: "apagar generador")
                }
            }
        }
    }
}

// MARK: detalle del Apex (controles)

struct ApexHoja: View {
    @Environment(Casa.self) private var casa
    let r: Manifiesto.Respaldo
    /// vista previa: lectura de ejemplo (sin controles reales)
    let previa: LecturaRespaldo?

    var body: some View {
        let l = previa ?? casa.lecturaRespaldo(r, previa: .red)
        let c = l.estado.color
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "battery.100percent.bolt").font(.title2).foregroundStyle(c)
                        .frame(width: 48, height: 48).background(c.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apex 300 + B500K").font(.title3.bold())
                        Text(l.previa ? "Vista previa · aún no conectado" : "Closet de red · Modbus local").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Heroe(etiqueta: l.estado.titulo, icono: "mdi:home-battery-outline", color: c, cifra: "\(Fmt.num(l.soc)) %",
                      detalle: Fmt.kwh(r.util * l.soc / 100)) {
                    BarraPacks(packs: r.packs, soc: l.soc, color: c)
                    HStack(spacing: 6) {
                        MiniCifra(valor: Fmt.watts(l.entrada), etiqueta: "entra")
                        MiniCifra(valor: Fmt.watts(l.salida), etiqueta: "sale")
                        MiniCifra(valor: Fmt.watts(l.solar), etiqueta: "solar")
                    }
                }
                Tarjeta {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: Binding(get: { l.salidaAC }, set: { on in
                            guard !l.previa else { return }
                            if on { casa.servicio("switch", "turn_on", entidad: r.salida_ac) }
                            else {
                                Presentador.confirmar("Apagar la salida AC", "Se apaga la red del closet y, en un corte, toda la casa.", boton: "Apagar") {
                                    casa.servicio("switch", "turn_off", entidad: r.salida_ac)
                                }
                            }
                        })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Salida AC").font(.subheadline.weight(.semibold))
                                Text("La red del closet y, en un corte, la casa").font(.caption).foregroundStyle(.secondary)
                            }
                        }.tint(c)
                        Text("Modo de carga").font(.subheadline.weight(.semibold))
                        ModoCarga(r: r, actual: l.modoCarga, previa: l.previa)
                        Toggle(isOn: Binding(get: { l.previa || casa.e(r.plan)?.estado != "off" }, set: { on in
                            guard !l.previa else { return }
                            casa.servicio("input_boolean", on ? "turn_on" : "turn_off", entidad: r.plan)
                        })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Plan de cargas automático").font(.subheadline.weight(.semibold))
                                Text("Corta lo que no hace falta en un corte").font(.caption).foregroundStyle(.secondary)
                            }
                        }.tint(c)
                    }
                }
                NotaInfo(texto: "El modo de carga se cambia desde aquí solo con el selector físico del Apex en «Auto». "
                         + "Normal ≈ 1,4 kW, Turbo ≈ 2,3 kW, Silencioso más lento. Consumo propio del Apex ≈ \(Fmt.num(r.propio_w)) W.")
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task { await casa.suscribirExtra(r.entidades) }
    }
}

private struct ModoCarga: View {
    @Environment(Casa.self) private var casa
    let r: Manifiesto.Respaldo
    let actual: String?
    let previa: Bool
    @State private var sel = "Standard"
    var body: some View {
        let ops = (casa.e(r.modo_carga)?.attrs["options"] as? [String]).map { $0.filter { $0 != "Custom" } } ?? ["Silent", "Standard", "Turbo"]
        SelectorVidrio(opciones: ops.map { ($0, RespaldoTexto.modo($0)) }, seleccion: $sel, compacto: true)
            .onAppear { sel = actual ?? "Standard" }
            .onChange(of: sel) { _, v in
                guard !previa, v != actual else { return }
                casa.servicio("select", "select_option", entidad: r.modo_carga, datos: ["option": v])
            }
    }
}

enum RespaldoTexto {
    static func modo(_ m: String?) -> String {
        switch m?.lowercased() {
        case "silent": return "Silencioso"
        case "turbo": return "Turbo"
        case "custom": return "Personalizado"
        case nil: return "–"
        default: return "Normal"
        }
    }
    static func diaHora(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "EEE HH:mm"
        return f.string(from: d)
    }
}

/// Cápsula del Inicio en un corte (Marbella): «Sin luz · 76 % · ~31 h»; tocar = el respaldo completo.
struct RespaldoPildora: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        Group { contenido }
            .task(id: casa.sitio) { if let r = casa.manifiesto?.respaldo { await casa.suscribirExtra(r.entidades) } }
    }

    @ViewBuilder private var contenido: some View {
        if let r = casa.manifiesto?.respaldo, casa.e(r.soc) != nil {
            let l = casa.lecturaRespaldo(r, previa: .red)
            if l.estado != .red {
                Button {
                    Presentador.hoja(casa) { ScrollView { RespaldoVista().padding(16) }.background(Color(uiColor: .systemGroupedBackground)) }
                } label: {
                    Pildora(texto: l.estado == .bateria ? "Sin luz · \(Fmt.num(l.soc)) % · ~\(Fmt.num(l.horas(r, carga: l.salida))) h"
                                                        : "Generador · \(Fmt.num(l.soc)) %",
                            color: l.estado.color, icono: l.estado.sf, activo: true)
                }.buttonStyle(.tocable)
            }
        }
    }
}

/// Energía › Flujo (1.24.5, pedido del dueño: «separa el diagrama de flujo de energía de respaldo, que vivan en tabs separados»):
/// por dónde se alimenta el departamento ahora (red, Apex, generador, auto). Mientras el Apex no esté, en vista previa.
struct FlujoVista: View {
    @Environment(Casa.self) private var casa
    @State private var previa: EstadoRespaldo = {
        switch ProcessInfo.processInfo.environment["HOGAR_RESPALDO"] { case "bateria": .bateria; case "generador": .generador; default: .red }
    }()
    var body: some View {
        if let r = casa.manifiesto?.respaldo {
            let l = casa.lecturaRespaldo(r, previa: previa)
            VStack(alignment: .leading, spacing: 12) {
                if l.previa {
                    VStack(alignment: .leading, spacing: 8) {
                        Pildora(texto: "Vista previa · el Apex aún no está conectado", color: .secondary)
                        SelectorVidrio(opciones: EstadoRespaldo.allCases.map { ($0, $0 == .red ? "Con red" : $0 == .bateria ? "Corte" : "Generador") },
                                       seleccion: $previa, compacto: true)
                    }
                }
                Tarjeta(padding: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Ruta de la energía").font(.subheadline.weight(.semibold))
                            Spacer()
                            Pildora(texto: l.estado == .red ? "Con red" : l.estado == .bateria ? "En batería" : "Generador", color: l.estado.color)
                        }
                        FlujoRespaldo(l: l, autoW: r.auto_p.flatMap { casa.e($0)?.numero } ?? 0)
                    }
                }
            }
        }
    }
}
