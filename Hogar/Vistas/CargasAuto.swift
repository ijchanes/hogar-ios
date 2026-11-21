import SwiftUI
import Charts

/// Cargas del Audi (2026-11-16, pedido del dueño: «saber cuántas veces cargué DC en un período, velocidad de carga, costo,
/// integrado con el Wallbox y exportable»). Las sesiones las detecta otto-telemetria con el OBD que lee la app (la batería
/// sube con el auto quieto) → `sensor.audi_q6_cargas` (resumen) y `sensor.audi_q6_cargas_curvas` (curvas de las últimas).
/// Tipo: Wallbox (coincide con una carga del Wallbox), DC (> 11,5 kW), AC (con lecturas durante la carga) o «sin datos»
/// (solo se vio el salto entre dos viajes). Costo: el total de la boleta si se anotó; si no, la referencia editable
/// (Voltex: precio de lista × (1 − descuento) × kWh de la batería × factor de pérdidas); el Wallbox, su costo real por
/// tarifa horaria (`energia:costo_wallbox`).
struct CargaAuto: Identifiable, Hashable {
    let id: String
    let inicio, fin: Date
    let tipo: String
    let kwh, soc0, soc1: Double
    let kwMedia, kwMax, kwhBoleta, total: Double?
    let nota: String?
    let hueco: Bool

    init?(_ d: [String: Any]) {
        let n = { (k: String) in (d[k] as? NSNumber)?.doubleValue }
        guard let id = d["id"] as? String, let i = n("inicio"), let f = n("fin"), let k = n("kwh") else { return nil }
        self.id = id; inicio = Date(timeIntervalSince1970: i); fin = Date(timeIntervalSince1970: f)
        tipo = d["tipo"] as? String ?? "sin_datos"; kwh = k; soc0 = n("soc0") ?? 0; soc1 = n("soc1") ?? 0
        kwMedia = n("kw_media"); kwMax = n("kw_max"); kwhBoleta = n("kwh_boleta"); total = n("total")
        nota = d["nota"] as? String; hueco = d["hueco"] as? Bool ?? false
    }

    static let tipos: [(String, String, String)] = [("dc", "DC", "orange"), ("ac", "AC", "blue"),
                                                    ("wallbox", "Wallbox", "green"), ("sin_datos", "Sin datos", "gray")]
    var nombreTipo: String { Self.tipos.first { $0.0 == tipo }?.1 ?? tipo }
    var color: Color { .hogar(Self.tipos.first { $0.0 == tipo }?.2 ?? "gray") }
    var horas: Double { max(fin.timeIntervalSince(inicio) / 3600, 1 / 60) }
}

struct CargasAuto: View {
    @Environment(Casa.self) private var casa
    let c: Manifiesto.Auto.Cargas
    @State private var periodo = "mes"
    @State private var desplazar = 0
    @State private var wbCosto: [Casa.Punto] = []
    @State private var abierta: CargaAuto?
    @State private var precios = false
    private var auto = AutoQ6.compartido

    init(c: Manifiesto.Auto.Cargas) { self.c = c }

    private var sesiones: [CargaAuto] {
        ((casa.e(c.sesiones)?.attrs["sesiones"] as? [Any]) ?? []).compactMap { ($0 as? [String: Any]).flatMap(CargaAuto.init) }
    }

    private func num(_ e: String, _ def: Double) -> Double { casa.e(e)?.numero ?? def }

    /// Costo y si es estimado. Wallbox: su costo real por hora; el resto, la boleta o la referencia.
    func costo(_ s: CargaAuto) -> (Double?, Bool) {
        if let t = s.total { return (t, false) }
        switch s.tipo {
        case "wallbox":
            let desde = Calendar.current.dateInterval(of: .hour, for: s.inicio)?.start ?? s.inicio
            let v = wbCosto.filter { $0.t >= desde && $0.t < s.fin }.reduce(0) { $0 + max(0, $1.v) }
            return (v > 0 ? v : nil, false)
        case "ac":
            return ((s.kwhBoleta ?? s.kwh * num(c.dc_factor, 1.07)) * num(c.ac_precio, 300), true)
        default:   // DC o sin datos (las cargas fuera de casa del dueño son Voltex DC)
            let ef = num(c.dc_precio, 495) * (1 - num(c.dc_descuento, 15) / 100)
            return ((s.kwhBoleta ?? s.kwh * num(c.dc_factor, 1.07)) * ef, s.kwhBoleta == nil)
        }
    }

    private var rango: DateInterval {
        let cal = Calendar.current
        let comp: Calendar.Component = periodo == "dia" ? .day : periodo == "mes" ? .month : .year
        let base = cal.date(byAdding: comp, value: desplazar, to: Date()) ?? Date()
        return cal.dateInterval(of: comp, for: base) ?? DateInterval(start: base, duration: 86400)
    }

    private var etiquetaRango: String {
        let r = rango
        switch periodo {
        case "dia": return r.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        case "mes": return r.start.formatted(.dateTime.month(.wide).year())
        default: return r.start.formatted(.dateTime.year())
        }
    }

    var body: some View {
        let todas = sesiones
        let r = rango
        let del = todas.filter { r.contains($0.inicio) }.sorted { $0.inicio > $1.inicio }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Cargas").font(.title3.bold())
                Spacer()
                ShareLink(item: Self.csv(todas, costo), preview: SharePreview("Cargas del Audi Q6")) {
                    Image(systemName: "square.and.arrow.up")
                }
                Button { precios = true } label: { Image(systemName: "slider.horizontal.3") }
            }
            .padding(.horizontal, 4)
            activa
            Tarjeta(padding: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Período", selection: $periodo) {
                        Text("Día").tag("dia"); Text("Mes").tag("mes"); Text("Año").tag("anio")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: periodo) { desplazar = 0 }
                    HStack {
                        Button { desplazar -= 1 } label: { Image(systemName: "chevron.left") }
                        Spacer()
                        Text(etiquetaRango.prefix(1).uppercased() + etiquetaRango.dropFirst()).font(.subheadline.weight(.semibold))
                        Spacer()
                        Button { desplazar += 1 } label: { Image(systemName: "chevron.right") }.disabled(desplazar >= 0)
                    }
                    .buttonStyle(.tocable)
                    resumen(del)
                }
            }
            if del.isEmpty {
                HStack {
                    Text(todas.isEmpty ? "Todavía no hay cargas" : "Sin cargas en este período").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    if todas.isEmpty { InfoBoton(texto: "Las cargas se anotan solas desde el 16-nov. Para la curva de una carga DC, abre la app en el auto y toca «Seguir la carga».") }
                }
                .padding(.horizontal, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(del) { s in
                        Button { abierta = s } label: { fila(s) }.buttonStyle(.tocable)
                    }
                }
            }
        }
        .sheet(item: $abierta) { s in CargaHoja(s: s, c: c, costo: costo(s)) }
        .sheet(isPresented: $precios) { PreciosCarga(c: c) }
        .task {   // DEBUG (capturas): HOGAR_HOJA=carga abre la primera sesión (cuando ya llegaron los estados)
            guard ProcessInfo.processInfo.environment["HOGAR_HOJA"] == "carga" else { return }
            try? await Task.sleep(for: .seconds(6))
            abierta = sesiones.first
        }
        .task(id: periodo + "\(desplazar)") {
            let r = rango
            wbCosto = (await casa.estadisticas([c.wb_costo], desde: r.start.addingTimeInterval(-3600), periodo: "hour", tipo: "change"))[c.wb_costo] ?? []
        }
    }

    /// Carga en curso (otto-telemetria la ve con lecturas) y el botón para que la app lea el OBD mientras carga.
    @ViewBuilder private var activa: some View {
        let a = casa.e(c.sesiones)?.attrs["activa"] as? [String: Any]
        let n = { (k: String) in (a?[k] as? NSNumber)?.doubleValue }
        Tarjeta(padding: 12) {
            HStack(spacing: 10) {
                Image(systemName: a != nil ? "bolt.fill" : "ev.plug.dc.ccs2")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(a != nil ? Color.hogar("green") : .secondary)
                    .frame(width: 30, height: 30)
                    .background((a != nil ? Color.hogar("green") : Color.secondary).opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    if a != nil {
                        Text("Cargando · \(Fmt.num(n("kwh") ?? 0, 1)) kWh · \(Int((n("soc") ?? 0).rounded())) %").font(.subheadline.weight(.semibold))
                        Text(n("kw").map { "\(Fmt.num($0, 0)) kW ahora" } ?? "Leyendo…").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Seguir una carga").font(.subheadline.weight(.semibold))
                        Text(auto.conectadoA != nil ? auto.estado : "Cargador DC, con el iPhone en el auto")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 6)
                if a == nil {
                    Button { auto.seguirCarga() } label: {
                        Label("Seguir", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.caption.weight(.semibold)).padding(.horizontal, 11).padding(.vertical, 7)
                            .foregroundStyle(.white).background(Color.hogar("green"), in: Capsule())
                    }
                    .buttonStyle(.tocable)
                }
            }
        }
    }

    private func resumen(_ ss: [CargaAuto]) -> some View {
        let costos = ss.map { costo($0).0 ?? 0 }
        let kwh = ss.reduce(0) { $0 + $1.kwh }
        let total = costos.reduce(0, +)
        let estimado = ss.contains { costo($0).1 }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text((estimado ? "≈ " : "") + pesosCL(total)).font(.title2.bold()).monospacedDigit()
                    Text("\(ss.count) \(ss.count == 1 ? "carga" : "cargas") · \(Fmt.num(kwh, 0)) kWh"
                         + (kwh > 0 ? " · \(pesosCL(total / kwh))/kWh" : "")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            ForEach(CargaAuto.tipos, id: \.0) { t in
                let de = ss.filter { $0.tipo == t.0 }
                if !de.isEmpty {
                    let k = de.reduce(0) { $0 + $1.kwh }
                    let cst = de.reduce(0) { $0 + (costo($1).0 ?? 0) }
                    let maxKw = de.compactMap(\.kwMax).max()
                    HStack(spacing: 8) {
                        Circle().fill(Color.hogar(t.2)).frame(width: 8, height: 8)
                        Text("\(t.1) · \(de.count)").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(Fmt.num(k, 0)) kWh · \(pesosCL(cst))" + (maxKw.map { " · máx \(Fmt.num($0, 0)) kW" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
        }
    }

    private func fila(_ s: CargaAuto) -> some View {
        let (cst, est) = costo(s)
        return Tarjeta(padding: 12) {
            HStack(spacing: 10) {
                Text(s.nombreTipo).font(.caption.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 62).padding(.vertical, 4).background(s.color, in: Capsule())
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.inicio.formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(.subheadline.weight(.semibold))
                    Text("\(Int(s.soc0.rounded()))→\(Int(s.soc1.rounded())) % · \(Fmt.num(s.kwh, 1)) kWh"
                         + (s.kwMax.map { " · máx \(Fmt.num($0, 0)) kW" } ?? s.kwMedia.map { " · \(Fmt.num($0, 1)) kW" } ?? ""))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(cst.map { (est ? "≈ " : "") + pesosCL($0) } ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
    }

    /// CSV de todas las sesiones (las que llegan a HA; el historial completo vive en appdata/otto-telemetria/cargas.csv)
    static func csv(_ ss: [CargaAuto], _ costo: (CargaAuto) -> (Double?, Bool)) -> URL {
        let f = ISO8601DateFormatter()
        var t = "inicio,fin,tipo,kwh_bateria,soc_inicio,soc_fin,kw_media,kw_max,kwh_boleta,costo_clp,costo_estimado,nota\n"
        for s in ss.sorted(by: { $0.inicio < $1.inicio }) {
            let (c, e) = costo(s)
            let campos: [String] = [f.string(from: s.inicio), f.string(from: s.fin), s.tipo, "\(s.kwh)", "\(s.soc0)", "\(s.soc1)",
                                    s.kwMedia.map { "\($0)" } ?? "", s.kwMax.map { "\($0)" } ?? "", s.kwhBoleta.map { "\($0)" } ?? "",
                                    c.map { "\(Int($0.rounded()))" } ?? "", e ? "si" : "no", (s.nota ?? "").replacingOccurrences(of: ",", with: ";")]
            t += campos.joined(separator: ",") + "\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cargas-audi-q6.csv")
        try? t.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

/// Una carga: curva (kW y % en el tiempo), datos y la corrección con la boleta.
struct CargaHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let s: CargaAuto
    let c: Manifiesto.Auto.Cargas
    let costo: (Double?, Bool)
    @State private var kwhBoleta = ""
    @State private var total = ""
    @State private var tipo = ""
    @State private var nota = ""
    @State private var borrar = false

    private var curva: [(Date, Double, Double?)] {
        ((casa.e(c.curvas)?.attrs[s.id] as? [Any]) ?? []).compactMap { x in
            guard let p = x as? [Any], p.count >= 3, let t = (p[0] as? NSNumber)?.doubleValue,
                  let soc = (p[2] as? NSNumber)?.doubleValue else { return nil }
            return (Date(timeIntervalSince1970: t), soc, p.count > 3 ? (p[3] as? NSNumber)?.doubleValue : nil)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Tipo", value: s.nombreTipo)
                    LabeledContent("Inicio", value: s.inicio.formatted(.dateTime.day().month(.wide).hour().minute()))
                    LabeledContent("Duración", value: s.horas < 1 ? "\(Int((s.horas * 60).rounded())) min" : "\(Fmt.num(s.horas, 1)) h")
                    LabeledContent("Carga", value: "\(Int(s.soc0.rounded())) → \(Int(s.soc1.rounded())) %")
                    LabeledContent("Energía a la batería", value: "\(Fmt.num(s.kwh, 1)) kWh")
                    if let m = s.kwMax { LabeledContent("Potencia máxima", value: "\(Fmt.num(m, 0)) kW") }
                    if let m = s.kwMedia { LabeledContent("Potencia media", value: "\(Fmt.num(m, 1)) kW") }
                    LabeledContent("Costo", value: costo.0.map { (costo.1 ? "≈ " : "") + pesosCL($0) } ?? "–")
                } footer: {
                    if s.hueco { NotaInfo(texto: "Solo se vio el salto entre dos lecturas: el inicio y la potencia son aproximados.") }
                }
                let pts = curva.filter { $0.2 != nil }
                if pts.count >= 2 {
                    Section("Curva de carga") {
                        Chart {
                            ForEach(pts, id: \.0) { p in
                                LineMark(x: .value("%", p.1), y: .value("kW", p.2 ?? 0))
                                    .foregroundStyle(s.color).interpolationMethod(.monotone)
                                AreaMark(x: .value("%", p.1), y: .value("kW", p.2 ?? 0))
                                    .foregroundStyle(s.color.opacity(0.15)).interpolationMethod(.monotone)
                            }
                        }
                        .chartXAxisLabel("% de carga").chartYAxisLabel("kW")
                        .frame(height: 180)
                    }
                }
                Section {
                    TextField("kWh de la boleta", text: $kwhBoleta).keyboardType(.decimalPad)
                    TextField("Total pagado ($)", text: $total).keyboardType(.numberPad)
                    Picker("Tipo", selection: $tipo) { ForEach(CargaAuto.tipos, id: \.0) { Text($0.1).tag($0.0) } }
                    TextField("Nota (lugar, cargador…)", text: $nota)
                } header: { Text("Boleta") } footer: {
                    NotaInfo(texto: "Con el total de la boleta el costo deja de ser estimado. Sin él se usa la referencia (Voltex: lista − descuento).")
                }
                Section {
                    Button("Borrar esta carga", role: .destructive) { borrar = true }
                }
            }
            .navigationTitle("Carga \(s.nombreTipo)").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { guardar(); cerrar() } }
            }
            .confirmationDialog("¿Borrar esta carga del registro?", isPresented: $borrar, titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    casa.servicio("script", "turn_on", entidad: c.editar, datos: ["variables": ["id": s.id, "borrar": true]])
                    cerrar()
                }
            }
            .onAppear {
                kwhBoleta = s.kwhBoleta.map { Fmt.num($0, 2) } ?? ""
                total = s.total.map { "\(Int($0))" } ?? ""
                tipo = s.tipo; nota = s.nota ?? ""
            }
        }
    }

    private func guardar() {
        let kb = Double(kwhBoleta.replacingOccurrences(of: ",", with: ".")) ?? 0   // 0 = sin dato (el colector lo quita)
        let tt = Double(total.filter(\.isNumber)) ?? 0
        let v: [String: Any] = ["id": s.id, "tipo": tipo, "nota": nota, "kwh_boleta": kb, "total": tt]
        casa.servicio("script", "turn_on", entidad: c.editar, datos: ["variables": v])
    }
}

/// Precios de referencia (input_number del paquete Hogar).
struct PreciosCarga: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let c: Manifiesto.Auto.Cargas

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    fila("Precio de lista", c.dc_precio, 1, " $/kWh")
                    fila("Descuento", c.dc_descuento, 0.5, " %")
                    fila("Factor boleta / batería", c.dc_factor, 0.01, " x")
                } header: { Text("DC (Voltex)") } footer: {
                    let ef = (casa.e(c.dc_precio)?.numero ?? 495) * (1 - (casa.e(c.dc_descuento)?.numero ?? 15) / 100)
                    NotaInfo(texto: "Precio efectivo ≈ \(pesosCL(ef))/kWh. El factor estima los kWh que cobra el cargador por cada kWh que entra a la batería (pérdidas).")
                }
                Section("AC pública") { fila("Precio", c.ac_precio, 1, " $/kWh") }
            }
            .navigationTitle("Precios de carga").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
    }

    private func fila(_ t: String, _ e: String, _ paso: Double, _ u: String) -> some View {
        HStack {
            Text(t)
            Spacer()
            if let x = casa.e(e), let v = x.numero {
                Paso(valor: v, paso: paso, unidad: u, minimo: x.num("min"), maximo: x.num("max")) { nv in
                    casa.servicio("input_number", "set_value", entidad: e, datos: ["value": nv])
                }
            }
        }
    }
}
