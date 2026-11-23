import SwiftUI
import Charts

/// Plantas (2026-11-15, pedido del dueño): los sensores de suelo ZG-303Z que siguen en el Homey de Terralta, traídos a HA por
/// `ha_dashboards/plantas.py`. Todo sale de los atributos de `sensor.planta_<id>` (serie de 30 días, riegos detectados, ritmo de
/// secado, días para regar, consejo); la app no pide historial. Par web: `/plantas-casa` (`www/hogar-plantas.js`).
struct PlantasView: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        let ps = casa.manifiesto?.plantas ?? []
        ScrollView {
            VStack(spacing: 14) {
                if ps.isEmpty {
                    ContentUnavailableView("Sin plantas", systemImage: "leaf", description: Text("Esta casa no tiene sensores de plantas."))
                }
                ForEach(ps) { p in TarjetaPlanta(p: p) }
                NotaInfo(texto: "Los sensores reportan al Homey cada 30 min; Home Assistant lo lee cada 5.")
                    .font(.caption2).foregroundStyle(.secondary).padding(.top, 4)
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Plantas")
        .refreshable { casa.servicio("script", "plantas_leer") }
    }
}

/// Hoja de una planta (drill-down desde cualquier `sensor.planta_*`: `DetalleInteligente`).
struct PlantaHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String

    static func planta(_ casa: Casa, _ entidad: String) -> Manifiesto.Planta? {
        casa.manifiesto?.plantas?.first { [$0.e, $0.suelo].contains(entidad) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let p = Self.planta(casa, entidad) { TarjetaPlanta(p: p).padding() }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Planta").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
    }
}

// MARK: estado

enum EstadoPlanta: String {
    case bien, pronto, regar, exceso, sin_senal

    var color: Color {
        switch self {
        case .bien: .hogar("green")
        case .pronto: .hogar("amber")
        case .regar: .hogar("#FF6B3D")
        case .exceso: .hogar("blue")
        case .sin_senal: .hogar("red")
        }
    }
    var simbolo: String {
        switch self {
        case .bien: "checkmark.circle.fill"
        case .pronto: "clock.fill"
        case .regar: "drop.triangle.fill"
        case .exceso: "drop.degreesign.slash.fill"
        case .sin_senal: "wifi.slash"
        }
    }
    var texto: String {
        switch self {
        case .bien: "Bien"
        case .pronto: "Pronto"
        case .regar: "Pide agua"
        case .exceso: "Muy húmeda"
        case .sin_senal: "Sin señal"
        }
    }
    /// pide que alguien haga algo (ficha en «Ahora»)
    var atencion: Bool { self == .regar || self == .exceso }
}

/// Lo que la tarjeta lee del sensor principal.
struct DatosPlanta {
    let estado: EstadoPlanta
    let suelo, temp, hum, bateria, ritmo, diasRegar: Double?
    let lectura: Date?
    let riegos: [Date]
    let manuales: [Date]          // los anotados a mano (el resto los detectó el sensor), 2026-11-15
    let serie: [(Date, Double)]
    let consejo, ambiente, temporada: String?

    init(_ e: Entidad?) {
        estado = EstadoPlanta(rawValue: e?.estado ?? "") ?? .sin_senal
        suelo = e?.num("suelo"); temp = e?.num("temperatura"); hum = e?.num("humedad_aire"); bateria = e?.num("bateria")
        ritmo = e?.num("ritmo"); diasRegar = e?.num("dias_para_regar")
        lectura = e?.num("lectura").map { Date(timeIntervalSince1970: $0) }
        let n = { (x: Any) -> Double? in (x as? NSNumber)?.doubleValue ?? (x as? Double) }
        riegos = ((e?.attrs["riegos"] as? [Any]) ?? []).compactMap(n).map { Date(timeIntervalSince1970: $0) }
        manuales = ((e?.attrs["manuales"] as? [Any]) ?? []).compactMap(n).map { Date(timeIntervalSince1970: $0) }
        serie = ((e?.attrs["serie"] as? [Any]) ?? []).compactMap { x in
            guard let par = x as? [Any], par.count == 2, let t = n(par[0]), let v = n(par[1]) else { return nil }
            return (Date(timeIntervalSince1970: t), v)
        }
        consejo = e?.texto("consejo"); temporada = e?.texto("temporada")
        ambiente = e?.texto("ambiente").flatMap { $0.isEmpty ? nil : $0 }
    }

    var ultimoRiego: Date? { riegos.last }
    /// el último anotado a mano, si fue hace menos de 1 h (se puede deshacer)
    var deshacible: Date? { manuales.last.flatMap { Date().timeIntervalSince($0) < 3600 ? $0 : nil } }
    var proximo: String {
        guard estado != .sin_senal else { return "–" }
        guard let d = diasRegar else { return "+2 semanas" }
        if d < 1 { return "Hoy" }
        if d < 1.5 { return "Mañana" }
        if d > 30 { return "+1 mes" }
        return "\(Int(d.rounded())) días"
    }

    static func hace(_ f: Date?) -> String {
        guard let f else { return "–" }
        let s = Date().timeIntervalSince(f), d = s / 86400
        if d < 1 { let h = Int((s / 3600).rounded()); return h <= 1 ? "hace 1 h" : "hace \(h) h" }
        if d < 1.5 { return "ayer" }
        if d >= 60 { return "hace \(Int((d / 30).rounded())) meses" }
        return "hace \(Int(d.rounded())) días"
    }
}

// MARK: tarjeta

struct TarjetaPlanta: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav: Navegador?
    let p: Manifiesto.Planta
    @State private var confirmar = false
    @State private var hojaRiego = false
    @State private var hojaCuidados = false

    var body: some View {
        let d = DatosPlanta(casa.e(p.e))
        let c = d.estado.color
        VStack(alignment: .leading, spacing: 12) {
            cabecera(d, c)
            // riego según el estado (2026-11-15): el botón grande solo cuando la planta pide agua o está por pedirla
            if d.estado == .regar || d.estado == .pronto {
                Button { confirmar = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.esDeposito ? "drop.circle.fill" : "drop.fill").font(.title3)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.accionRiego).font(.subheadline.weight(.semibold))
                            Text(d.estado == .regar ? "Pide agua ahora"
                                 : d.diasRegar.map { $0 < 1.5 ? "Casi seca · pide agua \(d.proximo.lowercased())" : "Casi seca · pide agua en \(d.proximo)" } ?? "Casi seca")
                                .font(.caption).opacity(0.85)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).opacity(0.7)
                    }
                    .padding(12).foregroundStyle(.white)
                    .background(c, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.tocable)
            }
            if let a = d.ambiente {
                Label(a, systemImage: "thermometer.medium").font(.footnote)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.hogar("amber").opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if let k = d.consejo {
                HStack(alignment: .top, spacing: 8) {
                    Icono(nombre: "mdi:sprout-outline", tam: 18).foregroundStyle(c)
                    Text(k).font(.footnote).fixedSize(horizontal: false, vertical: true)
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            GrillaFichasLayout(espacio: FilaMedidas.espacio) {   // 0.80: filas de dato (FilaMedidas)
                dato("drop.fill", "Último riego", DatosPlanta.hace(d.ultimoRiego), nil, .hogar("blue")) { hojaRiego = true }
                dato("calendar.badge.clock", "Próximo", d.proximo, nil, c)
                dato("chart.line.downtrend.xyaxis", "Secado", d.ritmo.map { "\(Fmt.num($0, 1)) %/día" } ?? "–", nil, .secondary)
                dato("thermometer.medium", "Temperatura", d.temp.map { Fmt.grados($0) } ?? "–", p.temp, .hogar("orange"))
                dato("humidity.fill", "Aire", d.hum.map { "\(Int($0.rounded())) %" } ?? "–", p.hum, .hogar("teal"))
                dato("battery.75percent", "Batería", d.bateria.map { "\(Int($0.rounded())) %" } ?? "–", p.bateria, .hogar("green"))
            }
            grafico(d, c)
            VStack(spacing: 0) {
                fila("drop.fill", .hogar("blue"), "Riegos", d.deshacible != nil ? "Anotado recién · se puede deshacer"
                     : "\(p.accionRiego) · historial") { hojaRiego = true }
                Divider().padding(.leading, 44)
                fila("book.pages", c, "Cuidados \(p.articulo) \(p.nombre.lowercased())",
                     CuidadosHoja.alertas(p, d).first ?? "Luz, riego, temperatura, abono…",
                     alerta: !CuidadosHoja.alertas(p, d).isEmpty) { hojaCuidados = true }
            }
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay(alignment: .top) {
                    LinearGradient(colors: [c.opacity(0.14), .clear], startPoint: .top, endPoint: .bottom).frame(height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
        }
        .confirmationDialog(p.preguntaRiego, isPresented: $confirmar, titleVisibility: .visible) {
            Button("Sí, anotar") { HojaRiego.anotar(casa, p) }
        }
        .sheet(isPresented: $hojaRiego) { HojaRiego(p: p).presentationDetents([.medium, .large]).hojaOpaca() }
        .onAppear {   // capturas del simulador: HOGAR_HOJA=riego-<id> | cuidados-<id>
            let h = ProcessInfo.processInfo.environment["HOGAR_HOJA"] ?? ""
            if h == "riego-\(p.id)" { hojaRiego = true }
            if h == "cuidados-\(p.id)" { hojaCuidados = true }
        }
        .sheet(isPresented: $hojaCuidados) { CuidadosHoja(p: p) }
    }

    private func fila(_ sf: String, _ color: Color, _ titulo: String, _ sub: String, alerta: Bool = false,
                      _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Image(systemName: sf).font(.system(size: 15, weight: .semibold)).foregroundStyle(color).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titulo).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(sub).font(.caption).foregroundStyle(alerta ? Color.hogar("orange") : .secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
        }
        .buttonStyle(.tocable)
    }

    private func cabecera(_ d: DatosPlanta, _ c: Color) -> some View {
        HStack(spacing: 12) {
            Group {
                if let f = p.foto {
                    ImagenHA(ruta: f)
                } else {
                    ZStack {
                        RadialGradient(colors: [Color.hogar("green").opacity(0.75), Color(red: 0.11, green: 0.42, blue: 0.23)],
                                       center: .topLeading, startRadius: 4, endRadius: 90)
                        Icono(nombre: p.icono, tam: 40).foregroundStyle(.white)
                    }
                }
            }
            .frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.nombre).font(.title3.bold()).lineLimit(2).minimumScaleFactor(0.8)
                (Text(p.especie != p.nombre ? p.especie + " · " : "") + Text(p.cientifico).italic())
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Label(d.estado.texto, systemImage: d.estado.simbolo)
                    .font(.caption.weight(.semibold)).foregroundStyle(c)
                    .padding(.horizontal, 11).padding(.vertical, 5)
                    .background(c.opacity(0.15), in: Capsule())
                    .symbolEffect(.pulse, isActive: d.estado == .regar)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
            MedidorSuelo(valor: d.suelo, u: p.umbrales).frame(width: 84, height: 80)
        }
    }

    private func dato(_ sf: String, _ titulo: String, _ valor: String, _ ent: String?, _ color: Color,
                      accion: (() -> Void)? = nil) -> some View {
        Button { if let accion { accion() } else if let ent { nav?.entidad = ent } } label: {
            HStack(spacing: FilaMedidas.espacio) {
                Image(systemName: sf).font(.system(size: FilaMedidas.glifo * 0.8, weight: .semibold)).foregroundStyle(color)
                    .frame(width: FilaMedidas.icono, height: FilaMedidas.icono).background(color.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(valor).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.primary)
                    Text(titulo).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: FilaMedidas.contenido)
            .padding(.horizontal, FilaMedidas.margenH).padding(.vertical, FilaMedidas.margenV)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous))
        }
        .buttonStyle(.tocable).disabled(ent == nil && accion == nil)
    }

    private func grafico(_ d: DatosPlanta, _ c: Color) -> some View {
        let desde = Date().addingTimeInterval(-30 * 86400)
        let serie = d.serie.filter { $0.0 >= desde }
        let tope = max((serie.map(\.1).max() ?? 0), p.umbrales.pronto + 4) * 1.18
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Humedad del suelo · 30 días").font(.footnote.weight(.semibold))
                Spacer()
                Text("lectura \(DatosPlanta.hace(d.lectura))").font(.caption2).foregroundStyle(.secondary)
            }
            if serie.count < 2 {
                Text("Sin datos todavía").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Chart {
                    RectangleMark(xStart: .value("t", desde), xEnd: .value("t", Date()),
                                  yStart: .value("v", 0), yEnd: .value("v", p.umbrales.regar))
                        .foregroundStyle(EstadoPlanta.regar.color.opacity(0.10))
                    RuleMark(y: .value("regar", p.umbrales.regar))
                        .foregroundStyle(EstadoPlanta.regar.color.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    ForEach(serie, id: \.0) { t, v in
                        AreaMark(x: .value("t", t), y: .value("%", v))
                            .foregroundStyle(LinearGradient(colors: [c.opacity(0.35), c.opacity(0)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("t", t), y: .value("%", v))
                            .foregroundStyle(c).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.monotone)
                    }
                    ForEach(d.riegos.filter { $0 >= desde }, id: \.self) { r in
                        let cerca = serie.min { abs($0.0.timeIntervalSince(r)) < abs($1.0.timeIntervalSince(r)) }?.1 ?? 0
                        PointMark(x: .value("t", r), y: .value("%", cerca))
                            .symbol { Image(systemName: "drop.fill").font(.system(size: 11)).foregroundStyle(Color.hogar("blue")).offset(y: -12) }
                    }
                }
                .chartYScale(domain: 0...tope)
                .chartXScale(domain: desde...Date())
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text("\(Int(n)) %") } } } }
                .frame(height: 120)
            }
        }
    }

}

/// Arco de 240° con las zonas regar | pronto | bien | muy húmeda y un punto en la humedad actual (el mismo del web).
struct MedidorSuelo: View {
    let valor: Double?
    let u: Manifiesto.Planta.Umbrales

    var body: some View {
        let tope = max(u.exceso * 1.25, 30)
        let f = { (v: Double) in min(max(v, 0), tope) / tope * (240.0 / 360.0) }
        ZStack {
            ForEach(Array(zonas(tope).enumerated()), id: \.offset) { _, z in
                Circle().trim(from: f(z.0), to: f(z.1))
                    .stroke(z.2, style: StrokeStyle(lineWidth: 7, lineCap: .butt))
                    .rotationEffect(.degrees(150))
            }
            .padding(6)
            if let valor {
                GeometryReader { g in
                    let r = min(g.size.width, g.size.height) / 2 - 6
                    let a = (150 + 240 * min(max(valor, 0), tope) / tope) * .pi / 180
                    Circle().fill(Color(uiColor: .systemBackground)).overlay(Circle().stroke(.primary, lineWidth: 2.2))
                        .frame(width: 11, height: 11)
                        .position(x: g.size.width / 2 + r * cos(a), y: g.size.height / 2 + r * sin(a))
                        .animation(.spring(duration: 0.8), value: valor)
                }
            }
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(valor.map { "\(Int($0.rounded()))" } ?? "–").font(.system(size: 21, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                    Text("%").font(.caption2.weight(.medium))
                }
                Text("SUELO").font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary).tracking(0.6)
            }
        }
    }

    private func zonas(_ tope: Double) -> [(Double, Double, Color)] {
        [(0, u.regar, EstadoPlanta.regar.color), (u.regar, u.pronto, EstadoPlanta.pronto.color),
         (u.pronto, u.exceso, EstadoPlanta.bien.color), (u.exceso, tope, EstadoPlanta.exceso.color)]
    }
}
