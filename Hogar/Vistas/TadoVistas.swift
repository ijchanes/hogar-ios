import SwiftUI
import Charts

// tado X por la nube (Marbella, 2026-11-22, app ≥ 1.0.21, pedido del dueño: «aprovechar al máximo los datos de la integración»).
// La integración tado_x (HACS) da por pieza la apertura de la válvula, si está calentando, el tiempo calentando hoy, el próximo
// cambio del programa y el control manual; el paquete reparte el gas de la caldera por pieza según la apertura de cada válvula.

extension Casa {
    /// Datos de tado de la pieza de este termostato (Matter o el de la nube).
    func tado(_ id: String?) -> Manifiesto.Tado.PiezaTado? {
        guard let id, let t = manifiesto?.tado else { return nil }
        return t.piezas[id] ?? t.piezas.values.first { $0.nube == id }
    }

    /// Calentando de verdad: con tado, lo que dice la nube (válvula abierta o `hvac_action`); si no, la regla de siempre.
    func calentando(_ id: String?) -> Bool {
        if let t = tado(id) {
            if e(t.calentando)?.estado == "on" { return true }
            if let a = e(t.nube)?.texto("hvac_action") { return a == "heating" }
        }
        return Climatizacion.pideCalor(e(id))
    }

    /// Gas que se está quemando para esta pieza ahora (W de combustible), nil si no hay reparto o es 0.
    func gasPieza(_ id: String?) -> Double? {
        guard let g = tado(id)?.gas_w, let w = e(g)?.numero, w >= 1 else { return nil }
        return w
    }

    /// Texto corto del estado tado: «Válvula 45 % · gas 9,7 kW».
    func lineaTado(_ id: String?) -> String? {
        guard let t = tado(id), calentando(id) else { return nil }
        var p: [String] = []
        if t.principal != true, let v = e(t.valvula)?.numero { p.append("válvula \(Int(v)) %") }
        if let w = gasPieza(id) { p.append("gas \(Fmt.watts(w))") }
        return p.isEmpty ? nil : p.joined(separator: " · ")
    }
}

/// «Calefacción de la pieza» en el detalle de un termostato de Marbella: qué hace la válvula, el gas que se quema para esta pieza,
/// cuánto lleva hoy, el gráfico del día o de la semana, el próximo cambio del programa y el control manual (con «Volver al programa»).
struct TadoPiezaTarjeta: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    @State private var rango = "hoy"
    @State private var valvula: [Casa.Punto]?
    @State private var gas: [Casa.Punto]?
    @State private var semana: [Casa.Punto]?
    @State private var gasHoy: Double?
    @State private var llamaHoy: Double?

    var body: some View {
        if let t = casa.tado(entidad), let tc = casa.manifiesto?.tado {
            let principal = t.principal == true
            let cal = casa.calentando(entidad)
            let ap = casa.e(t.valvula)?.numero
            let w = principal ? casa.e(tc.gas_w)?.numero : casa.e(t.gas_w)?.numero
            Tarjeta(padding: 14, encendido: cal ? true : nil, tinte: Climatizacion.calor) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(principal ? "Caldera" : "Calefacción de la pieza").font(.subheadline.bold())
                        Spacer()
                        InfoBoton(texto: principal
                                  ? "Este termostato manda a la caldera: cuando alguna pieza pide calor, la enciende. El gas es estimado: potencia "
                                    + "de la caldera mientras tiene la llama encendida (Shelly sobre \(Int(tc.llama_w ?? 100)) W). Los datos de tado llegan "
                                    + "por la nube cada ~45 s."
                                  : "Datos de tado por la nube (cada ~45 s): cuánto abre la válvula del radiador y si la pieza pide calor. El gas de "
                                    + "la pieza es estimado: el de la caldera con la llama encendida, repartido entre las piezas según cuánto abre "
                                    + "cada válvula. El radiador del hall (manual) no se mide.",
                                  titulo: principal ? "Caldera" : "Calefacción de la pieza")
                    }
                    // cifra de apertura: la válvula (o la caldera) y el gas de ahora
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if principal {
                            Text(textoCaldera(tc)).font(.title2.bold()).foregroundStyle(cal ? Climatizacion.calor : .primary)
                        } else {
                            Text(ap.map { "\(Int($0)) %" } ?? "–").font(.largeTitle.bold().monospacedDigit())
                                .foregroundStyle(cal ? Climatizacion.calor : .primary)
                            Text(cal ? "válvula abierta" : "válvula cerrada").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let w, w >= 1 {
                            HStack(spacing: 4) {
                                Image(systemName: "flame.fill").foregroundStyle(Climatizacion.calor)
                                Text(Fmt.watts(w)).font(.headline.monospacedDigit())
                            }
                        }
                    }
                    if !principal, let ap {
                        BarraValvula(valor: ap, activa: cal)
                    }
                    HStack(spacing: 8) {
                        if principal {
                            dato("Llama hoy", llamaHoy.map { Self.horas($0) } ?? "–")   // tado no mide calefacción en la pieza sin válvula
                        } else {
                            dato("Calentando hoy", casa.e(t.horas_hoy)?.numero.map { Self.horas($0) } ?? "–")
                        }
                        dato("Gas hoy", gasHoy.map { "\(Fmt.num($0, 1)) kWh" } ?? "–")
                        dato("Costo hoy", costo(gasHoy, tc).map { Fmt.pesos($0) } ?? "–")
                    }
                    grafico(t, tc, principal: principal)
                    pie(t)
                }
            }
            .task(id: entidad) { await cargar(t, tc, principal: principal) }
        }
    }

    private func textoCaldera(_ tc: Manifiesto.Tado) -> String {
        let w = casa.e(tc.caldera_w)?.numero ?? 0
        return w > (tc.llama_w ?? 100) ? "Quemando" : w > 40 ? "Bomba sin llama" : "En reposo"
    }

    private func costo(_ kwh: Double?, _ tc: Manifiesto.Tado) -> Double? {
        guard let kwh, let k = tc.kwh_m3, k > 0, let p = casa.e(tc.precio)?.numero else { return nil }
        return kwh / k * p
    }

    @ViewBuilder
    private func grafico(_ t: Manifiesto.Tado.PiezaTado, _ tc: Manifiesto.Tado, principal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(rango == "hoy" ? (principal ? "Gas de la caldera" : "Válvula y gas") : "Gas por día").font(.footnote.weight(.semibold))
                Spacer()
                SelectorVidrio(opciones: [("hoy", "Hoy"), ("semana", "Semana")], seleccion: $rango, compacto: true).frame(width: 150)
            }
            if rango == "hoy" {
                if let gas {
                    Chart {
                        if !principal, let valvula {
                            ForEach(valvula) { p in
                                AreaMark(x: .value("Hora", p.t), y: .value("Válvula", p.v), series: .value("s", "v"))
                                    .interpolationMethod(.stepEnd)
                                    .foregroundStyle(Climatizacion.calor.opacity(0.18))
                            }
                        }
                        ForEach(gas) { p in
                            LineMark(x: .value("Hora", p.t), y: .value("Gas", escala(p.v, principal: principal)), series: .value("s", "g"))
                                .interpolationMethod(.stepEnd)
                                .foregroundStyle(Climatizacion.calor)
                        }
                    }
                    .chartXScale(domain: Calendar.current.startOfDay(for: Date())...Date())
                    .chartYAxis {
                        AxisMarks(position: .leading) { v in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2))
                            AxisValueLabel { if let d = v.as(Double.self) { Text(principal ? "\(Int(d)) kW" : "\(Int(d)) %") } }
                        }
                    }
                    .frame(height: 140)
                    Text(principal ? "Línea: kW de gas de la caldera." : "Sombra: apertura de la válvula (%). Línea: gas de la pieza, en % del máximo de la caldera.")
                        .font(.caption2).foregroundStyle(.secondary)
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 140) }
            } else {
                if let semana {
                    Chart(semana) { p in
                        BarMark(x: .value("Día", p.t, unit: .day), y: .value("kWh", p.v))
                            .foregroundStyle(Climatizacion.calor.gradient).cornerRadius(5)
                    }
                    .chartYAxis { AxisMarks(position: .leading) }
                    .frame(height: 140)
                    let tot = semana.reduce(0) { $0 + $1.v }
                    HStack(spacing: 5) {
                        Pildora(texto: "7 d · \(Fmt.num(tot, 1)) kWh", color: .secondary).fixedSize()
                        Pildora(texto: costo(tot, tc).map { Fmt.pesos($0) } ?? "–", color: Color.hogar("amber")).fixedSize()
                    }
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 140) }
            }
        }
    }

    /// gas de la pieza en % del máximo de la caldera (para dibujarlo sobre la apertura de la válvula); la caldera, en kW
    private func escala(_ w: Double, principal: Bool) -> Double {
        if principal { return w / 1000 }
        return min(100, w / (gasMax ?? 1) * 100)
    }
    private var gasMax: Double? { (gas ?? []).map(\.v).max().flatMap { $0 > 0 ? Swift.max($0, 1) : nil } }

    @ViewBuilder
    private func pie(_ t: Manifiesto.Tado.PiezaTado) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if casa.e(t.ventana)?.estado == "on" {
                Label("tado detectó una ventana abierta", systemImage: "window.casement").font(.footnote).foregroundStyle(Color.hogar("blue"))
            }
            if casa.e(t.bateria)?.estado == "on" {
                Label("Pila baja en el cabezal", systemImage: "battery.25percent").font(.footnote).foregroundStyle(Color.hogar("amber"))
            }
            if casa.e(t.conexion)?.estado == "off" {
                Label("El cabezal no responde a tado", systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Color.hogar("red"))
            }
            if casa.e(t.manual)?.estado == "on" {
                HStack {
                    Image(systemName: "hand.raised.fill").foregroundStyle(Color.hogar("amber"))
                    Text(textoManual(t)).font(.footnote)
                    Spacer()
                    Button("Volver al programa") { casa.servicio("climate", "set_hvac_mode", entidad: t.nube, datos: ["hvac_mode": "auto"]) }
                        .font(.footnote.weight(.semibold)).buttonStyle(.tocable).foregroundStyle(Color.hogar("blue"))
                }
            } else if let px = proximo(t) {
                Label(px, systemImage: "clock").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func textoManual(_ t: Manifiesto.Tado.PiezaTado) -> String {
        if let s = casa.e(t.manual_fin)?.estado, let d = ISO8601DateFormatter().date(from: s) { return "Ajuste manual hasta las \(Fmt.hora24(d))" }
        return "Ajuste manual, sin fin"
    }

    private func proximo(_ t: Manifiesto.Tado.PiezaTado) -> String? {
        guard let s = casa.e(t.proximo)?.estado, let d = ISO8601DateFormatter().date(from: s) else { return nil }
        let temp = casa.e(t.proxima_temp)?.numero.map { " → \(Fmt.grados($0))" } ?? ""
        let dia = Calendar.current.isDateInToday(d) ? "" : Calendar.current.isDateInTomorrow(d) ? "mañana " : ""
        return "Programa: \(dia)a las \(Fmt.hora24(d))\(temp)"
    }

    private func dato(_ titulo: String, _ valor: String) -> some View {
        VStack(spacing: 2) {
            Text(valor).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(titulo).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Climatizacion.calor.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    static func horas(_ h: Double) -> String { h < 1 ? "\(Int((h * 60).rounded())) min" : "\(Fmt.num(h, 1)) h" }

    private func cargar(_ t: Manifiesto.Tado.PiezaTado, _ tc: Manifiesto.Tado, principal: Bool) async {
        let gid = principal ? tc.gas_w : (t.gas_w ?? tc.gas_w)
        let horas = Date().timeIntervalSince(Calendar.current.startOfDay(for: Date())) / 3600
        gas = await casa.historial(gid, horas: horas).puntos
        valvula = principal ? [] : await casa.historial(t.valvula, horas: horas).puntos
        if principal, let g = gas {   // horas con la llama encendida (gas > 0), sumando los tramos del historial
            var h = 0.0
            for (i, p) in g.enumerated() where p.v > 0 { h += (i + 1 < g.count ? g[i + 1].t : Date()).timeIntervalSince(p.t) / 3600 }
            llamaHoy = h
        }
        if let k = principal ? nil : t.gas_kwh {
            gasHoy = await casa.cambioDeHoy([k])[k]
            let desde = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: Date()))!
            semana = await casa.estadisticas([k], desde: desde, periodo: "day", tipo: "change")[k] ?? []
        } else {
            // la caldera: su energía de calefacción (sensor del modelo de gas)
            let k = tc.gas_w.replacingOccurrences(of: "_potencia", with: "_energia")
            gasHoy = await casa.cambioDeHoy([k])[k]
            let desde = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: Date()))!
            semana = await casa.estadisticas([k], desde: desde, periodo: "day", tipo: "change")[k] ?? []
        }
    }
}

/// Barra horizontal de la apertura de la válvula.
struct BarraValvula: View {
    let valor: Double
    let activa: Bool
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.gray.opacity(0.15))
                Capsule().fill(activa ? Climatizacion.calor : Color.gray.opacity(0.5))
                    .frame(width: max(6, g.size.width * min(1, valor / 100)))
            }
        }
        .frame(height: 8)
        .animation(.easeOut, value: valor)
    }
}

/// «Gas de la calefacción» en Clima › Equipos (Marbella): la caldera y cada pieza con su válvula y el gas de ahora; tocar = detalle.
struct GasCalefaccionResumen: View {
    @Environment(Casa.self) private var casa
    @State private var hoy: [String: Double] = [:]
    /// 1.4.1: la fila abre el panel de la pieza (antes `nav?.entidad`, que en Clima no tenía navegador: tocar no hacía nada)
    @State private var abierta: String?

    var body: some View {
        if let tc = casa.manifiesto?.tado {
            let w = casa.e(tc.caldera_w)?.numero ?? 0
            let llama = w > (tc.llama_w ?? 100)
            let piezas = tc.piezas.filter { $0.value.principal != true }.sorted { (casa.e($0.value.gas_w ?? "")?.numero ?? 0) > (casa.e($1.value.gas_w ?? "")?.numero ?? 0) }
            Tarjeta(padding: 14, encendido: llama ? true : nil, tinte: Climatizacion.calor) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: llama ? "flame.fill" : "flame").foregroundStyle(llama ? Climatizacion.calor : .secondary)
                        Text(llama ? "Caldera quemando" : w > 40 ? "Caldera: bomba sin llama" : "Caldera en reposo").font(.headline)
                        Spacer()
                        if llama, let g = casa.e(tc.gas_w)?.numero { Text(Fmt.watts(g)).font(.headline.monospacedDigit()).foregroundStyle(Climatizacion.calor) }
                    }
                    ForEach(piezas, id: \.key) { id, t in
                        let cal = casa.calentando(id)
                        Button { abierta = id } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "heater.vertical.fill").foregroundStyle(cal ? Climatizacion.calor : .secondary).frame(width: 22)
                                Text(nombre(t)).lineLimit(1)
                                Spacer()
                                BarraValvula(valor: casa.e(t.valvula)?.numero ?? 0, activa: cal).frame(width: 60)
                                Text(casa.e(t.valvula)?.numero.map { "\(Int($0)) %" } ?? "–").font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                                Text(hoy[t.gas_kwh ?? ""].map { "\(Fmt.num($0, 1)) kWh" } ?? "–").font(.caption.monospacedDigit())
                                    .frame(width: 62, alignment: .trailing)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.tocable)
                    }
                    HStack {
                        Text("Válvula ahora · gas de hoy").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        InfoBoton(texto: "Apertura de cada válvula según tado (nube, cada ~45 s) y el gas de hoy de cada pieza: el de la caldera "
                                         + "con la llama encendida, repartido según cuánto abre cada válvula. Es estimado; se ajusta con la boleta.",
                                  titulo: "Gas de la calefacción")
                    }
                }
            }
            .task { hoy = await casa.cambioDeHoy(piezas.compactMap { $0.value.gas_kwh }) }
            .sheet(item: Binding(get: { abierta.map(IdTexto.init) }, set: { abierta = $0?.id })) { x in
                DetalleInteligente(entidad: x.id).environment(casa)
            }
        }
    }

    private func nombre(_ t: Manifiesto.Tado.PiezaTado) -> String {
        let r = t.nube.replacingOccurrences(of: "climate.", with: "")
        return ["dormitorio": "Master", "antonia": "Antonia", "comedor": "Comedor", "living": "Living", "visitas": "Visitas"][r] ?? r.capitalized
    }
}
