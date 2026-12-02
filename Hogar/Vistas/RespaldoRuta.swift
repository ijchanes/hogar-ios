import SwiftUI

// MARK: Respaldo 1.22.0 (2026-12-02, pedido del dueño)
// «Los bluetti que compré en imágenes, estilo lo que hicimos con los autos» · «algo animado que diga por qué ruta se está
// alimentando (como la app de Homey)» · tope de carga 80 % por defecto y «carga máxima» · programa de mantención.
// HA: ha_automations/respaldo_marbella.py (tope por la entrada AC del Apex, mantención cada 90 días).

/// Rendimiento: el iPad Pro 12,9" de 2019 (A12X, iPad8,5–8,8) de la pared y el modo de bajo consumo dibujan con menos cuadros
/// y sin desenfoques caros (2026-12-02, pedido del dueño: «versión optimizada pensando que es un iPad viejo»).
enum Rendimiento {
    static let liviano: Bool = {
        var s = utsname(); uname(&s)
        let m = withUnsafeBytes(of: &s.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let viejo = ["iPad8,", "iPad7,", "iPad6,", "iPad5,"].contains { m.hasPrefix($0) }
        return viejo || ProcessInfo.processInfo.isLowPowerModeEnabled
    }()
    /// intervalo mínimo entre cuadros de una animación continua
    static var cuadro: Double { liviano ? 1.0 / 12 : 1.0 / 30 }
    /// las animaciones de ambiente (cielo, lluvia, estrellas) a no más de 10 cuadros por segundo en un equipo liviano
    static func intervalo(_ x: Double) -> Double { liviano ? max(x, 1.0 / 10) : x }
}

// MARK: el equipo (estilo de la tarjeta del auto)

/// Foto del Apex 300 sobre la B500K (recortada, `Recursos/respaldo-recorte.png`) con la carga, los kWh y la marca del tope.
struct EquipoRespaldo: View {
    let r: Manifiesto.Respaldo
    let l: LecturaRespaldo
    let tope: Double
    let maxima: Bool

    @MainActor private static let foto: UIImage? = Bundle.main.url(forResource: "respaldo-recorte", withExtension: "png")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { UIImage(data: $0) }

    var body: some View {
        let c = l.estado.color
        HStack(spacing: 14) {
            Group {
                if let i = Self.foto { Image(uiImage: i).resizable().scaledToFit() }
                else { Image(systemName: "battery.100percent").resizable().scaledToFit().foregroundStyle(.secondary).padding(12) }
            }
            .frame(width: 96, height: 112)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Fmt.num(l.soc))").font(.system(size: 40, weight: .light, design: .rounded)).monospacedDigit()
                    Text("%").font(.title3).foregroundStyle(.secondary)
                    Text(Fmt.kwh(r.capacidad * l.soc / 100)).font(.title3.weight(.light)).foregroundStyle(.secondary).monospacedDigit()
                }
                BarraConTope(soc: l.soc, tope: maxima ? 100 : tope, color: c)
                HStack(spacing: 6) {
                    Pildora(texto: l.estado == .red ? "Con red" : l.estado == .bateria ? "En batería" : "Generador", color: c)
                    Text(maxima ? "carga máxima" : "tope \(Fmt.num(tope)) %").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RadialGradient(colors: [Color(red: 0.165, green: 0.165, blue: 0.2), Color(red: 0.078, green: 0.078, blue: 0.094)],
                                   center: UnitPoint(x: 0.3, y: 0.3), startRadius: 0, endRadius: 380),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Apex 300 y B500K, \(Fmt.num(l.soc)) por ciento, \(l.estado.titulo)")
    }
}

/// Barra de carga con una marca en el tope (80 %): lo que queda sobre la marca va en gris, la «reserva» de la carga máxima.
struct BarraConTope: View {
    let soc: Double, tope: Double, color: Color
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, w * CGFloat(min(1, max(0, soc / 100)))))
                if tope < 100 {
                    Rectangle().fill(Color.primary.opacity(0.7)).frame(width: 2, height: 12)
                        .offset(x: w * CGFloat(tope / 100) - 1)
                }
            }
        }
        .frame(height: 8)
    }
}

// MARK: la ruta (animada)

/// Por dónde se alimenta la casa ahora, como diagrama unifilar (2026-12-02, rehecho por pedido del dueño: «parece sacado de 4.º
/// básico, quiero algo profesional; las líneas cruzan los círculos»). Tres columnas: fuentes (Red, Generador) · equipos (ATS,
/// Apex) · consumos (Auto, Casa). Tramos ortogonales con esquinas redondeadas que nacen y mueren en el borde de cada nodo
/// (nodos opacos), uniones con punto y ninguna línea cruza otra. El tramo activo va en su color con un trazo que corre en el
/// sentido de la energía (más rápido con más W); el resto, una guía gris tenue.
struct RutaEnergia: View {
    let l: LecturaRespaldo
    var autoW: Double = 0
    var compacta = false

    private struct Tramo { let pts: [CGPoint]; let w: Double; let color: Color; let activo: Bool }

    var body: some View {
        let ch: CGFloat = compacta ? 36 : 40           // alto del nodo
        let alto: CGFloat = ch * 3 + (compacta ? 22 : 30) * 2
        GeometryReader { g in
            let W = g.size.width, H = g.size.height
            let cw = min(compacta ? 100 : 116, W * 0.27)  // ancho del nodo
            let c0 = cw / 2, c2 = W - cw / 2, c1 = W * 0.53
            let y0 = ch / 2, y1 = H / 2, y2 = H - ch / 2
            let xj = (c0 + cw / 2 + c1 - cw / 2) / 2       // la unión de la red: entre la Red y el ATS
            let t = tramos(c0: c0, c1: c1, c2: c2, xj: xj, y0: y0, y1: y1, y2: y2, cw: cw, ch: ch)
            let enRed = l.estado == .red
            ZStack {
                TimelineView(.animation(minimumInterval: Rendimiento.cuadro)) { tl in
                    Canvas { ctx, _ in
                        let s = tl.date.timeIntervalSinceReferenceDate
                        for x in t where !x.activo { ctx.stroke(Self.camino(x.pts), with: .color(Color.secondary.opacity(0.22)), lineWidth: 1.5) }
                        for x in t where x.activo {
                            let c = Self.camino(x.pts)
                            ctx.stroke(c, with: .color(x.color.opacity(0.28)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                            // el flujo: guiones que corren (≈ 18–48 pt/s según los W, escala log)
                            let v = 18 + 30 * min(1, log10(max(x.w, 10)) / 4)
                            ctx.stroke(c, with: .color(x.color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round,
                                                                                    dash: [7, 9], dashPhase: -CGFloat(s * v)))
                        }
                        // uniones
                        let jA = enRed, kA = (enRed && l.entrada > 20) || l.estado == .generador
                        for (q, a, col) in [(CGPoint(x: xj, y: y1), jA, Color.yellow),
                                            (CGPoint(x: xj, y: y2), kA, enRed ? Color.yellow : EstadoRespaldo.generador.color)] {
                            ctx.fill(Path(ellipseIn: CGRect(x: q.x - 3.5, y: q.y - 3.5, width: 7, height: 7)),
                                     with: .color(a ? col : Color.secondary.opacity(0.4)))
                        }
                    }
                }
                nodo("bolt.fill", "Red", nil, enRed, .yellow, w: cw, h: ch).position(x: c0, y: y1)
                nodo("fuelpump.fill", "Generador", l.estado == .generador ? l.entrada : nil, l.estado == .generador,
                     EstadoRespaldo.generador.color, w: cw, h: ch).position(x: c0, y: y2)
                nodo("arrow.triangle.branch", "ATS", nil, true, enRed ? .yellow : EstadoRespaldo.red.color, w: cw, h: ch,
                     sub: enRed ? "desde la red" : "desde el Apex").position(x: c1, y: y1)
                nodo("battery.75percent", "Apex", enRed ? (l.entrada > 20 ? l.entrada : nil) : l.salida,
                     !enRed || l.entrada > 20, EstadoRespaldo.red.color, w: cw, h: ch,
                     sub: "\(Fmt.num(l.soc)) %").position(x: c1, y: y2)
                nodo("car.side.fill", "Auto", autoW > 50 ? autoW : nil, autoW > 50, Idioma.auto, w: cw, h: ch).position(x: c2, y: y0)
                nodo("house.fill", "Casa", l.casa ?? l.salida, true, enRed ? .yellow : EstadoRespaldo.red.color, w: cw, h: ch)
                    .position(x: c2, y: y1)
            }
        }
        .frame(height: alto)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(texto)
    }

    private var texto: String {
        switch l.estado {
        case .red: return "La casa se alimenta de la red" + (l.entrada > 20 ? "; el Apex está cargando" : "")
        case .bateria: return "Corte de luz: la casa se alimenta del Apex"
        case .generador: return "El generador carga el Apex y el Apex alimenta la casa"
        }
    }

    /// Topología (sin cruces): Red ─J─ ATS ─ Casa en la fila del medio; J sube a la fila de arriba hacia el Auto (la bodega cuelga
    /// de la red, antes del respaldo) y baja a K en la fila de abajo, donde Generador ─K─ Apex; el Apex sube al ATS.
    private func tramos(c0: CGFloat, c1: CGFloat, c2: CGFloat, xj: CGFloat, y0: CGFloat, y1: CGFloat, y2: CGFloat,
                        cw: CGFloat, ch: CGFloat) -> [Tramo] {
        let red = Color.yellow, bat = EstadoRespaldo.red.color, gen = EstadoRespaldo.generador.color
        let enRed = l.estado == .red, carga = l.entrada > 20
        let casaW = l.casa ?? l.salida
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let izq = c0 + cw / 2, medioIzq = c1 - cw / 2, medioDer = c1 + cw / 2, der = c2 - cw / 2
        return [
            Tramo(pts: [P(izq, y1), P(xj, y1)], w: casaW + (carga ? l.entrada : 0) + autoW, color: red, activo: enRed),
            Tramo(pts: [P(xj, y1), P(medioIzq, y1)], w: casaW, color: red, activo: enRed),
            Tramo(pts: [P(xj, y1), P(xj, y0), P(der, y0)], w: autoW, color: Idioma.auto, activo: enRed && autoW > 50),
            Tramo(pts: [P(xj, y1), P(xj, y2)], w: l.entrada, color: red, activo: enRed && carga),
            Tramo(pts: [P(izq, y2), P(xj, y2)], w: l.entrada, color: gen, activo: l.estado == .generador),
            Tramo(pts: [P(xj, y2), P(medioIzq, y2)], w: l.entrada, color: enRed ? red : gen, activo: (enRed && carga) || l.estado == .generador),
            Tramo(pts: [P(c1, y2 - ch / 2), P(c1, y1 + ch / 2)], w: l.salida, color: bat, activo: !enRed),
            Tramo(pts: [P(medioDer, y1), P(der, y1)], w: casaW, color: enRed ? red : bat, activo: true),
        ]
    }

    /// polilínea con esquinas redondeadas (radio 10)
    private static func camino(_ p: [CGPoint]) -> Path {
        var c = Path()
        guard let f = p.first else { return c }
        c.move(to: f)
        if p.count > 2 { for i in 1..<(p.count - 1) { c.addArc(tangent1End: p[i], tangent2End: p[i + 1], radius: 10) } }
        c.addLine(to: p[p.count - 1])
        return c
    }

    /// nodo opaco (las líneas terminan en su borde): ícono en una pastilla de color, nombre y valor
    private func nodo(_ sf: String, _ nombre: String, _ valor: Double?, _ activo: Bool, _ color: Color,
                      w: CGFloat, h: CGFloat, sub: String? = nil) -> some View {
        HStack(spacing: 7) {
            Image(systemName: sf).font(.system(size: compacta ? 12 : 13, weight: .semibold))
                .foregroundStyle(activo ? Color.black.opacity(0.85) : Color.secondary)
                .frame(width: h - 14, height: h - 14)
                .background(activo ? color : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(nombre).font(.caption2.weight(.semibold)).foregroundStyle(activo ? .primary : .secondary)
                if let valor { Text(Fmt.watts(valor)).font(.caption2.weight(.medium)).monospacedDigit().foregroundStyle(.secondary) }
                else if let sub { Text(sub).font(.caption2).foregroundStyle(.secondary) }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .frame(width: w, height: h)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(activo ? color.opacity(0.55) : Color.secondary.opacity(0.18), lineWidth: 1))
    }
}

// MARK: carga: tope y carga máxima

struct CargaRespaldo: View {
    @Environment(Casa.self) private var casa
    let r: Manifiesto.Respaldo
    let previa: Bool

    var body: some View {
        let tope = r.limite.flatMap { casa.e($0)?.numero } ?? 80
        let maxima = r.carga_max.flatMap { casa.e($0)?.estado } == "on"
        let entrada = r.entrada_ac.flatMap { casa.e($0)?.estado }
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label { Text("Carga máxima (100 %)").font(.subheadline.weight(.semibold)) } icon: { Icono(nombre: "mdi:battery-charging-100", tam: 18) }
                    Spacer()
                    Toggle("", isOn: Binding(get: { maxima }, set: { v in
                        guard let e = r.carga_max else { return }
                        casa.servicio("input_boolean", v ? "turn_on" : "turn_off", entidad: e)
                    })).labelsHidden().disabled(previa || r.carga_max == nil)
                }
                Text(maxima ? "Carga hasta 100 % para estar preparado (temporal: apágalo después para cuidar la batería)."
                            : "Se mantiene al \(Fmt.num(tope)) % para cuidar la batería: se usa pocas veces al año. Con el generador también corta en \(Fmt.num(tope)) %.")
                    .font(.caption).foregroundStyle(.secondary)
                if let lim = r.limite, !maxima, let e = casa.e(lim), let v = e.numero {
                    HStack {
                        Label { Text("Tope de carga") } icon: { Icono(nombre: "mdi:battery-80", tam: 18) }
                        Spacer()
                        Paso(valor: v, paso: 5, unidad: " %", minimo: 50, maximo: 100) { nv in
                            casa.servicio("input_number", "set_value", entidad: lim, datos: ["value": nv])
                        }
                    }
                }
                if let entrada, !previa {
                    Text(entrada == "on" ? "Entrada AC del Apex: cargando o en espera" : "Entrada AC del Apex: pausada (llegó al tope)")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }
}

// MARK: mantención

struct MantencionRespaldo: View {
    @Environment(Casa.self) private var casa
    let r: Manifiesto.Respaldo
    let previa: Bool
    @State private var confirmar = false

    var body: some View {
        let etapa = r.mantencion.flatMap { casa.e($0)?.estado } ?? "Normal"
        let ultimo = r.ultimo_ciclo.flatMap { casa.e($0)?.attrs["timestamp"] as? NSNumber }.map { Date(timeIntervalSince1970: $0.doubleValue) }
            .flatMap { $0.timeIntervalSince1970 > 86400 ? $0 : nil }
        let dias = r.mant_dias ?? 90
        let proximo = ultimo.map { $0.addingTimeInterval(dias * 86400) }
        let enCurso = etapa != "Normal"
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Icono(nombre: "mdi:battery-sync", tam: 18).foregroundStyle(enCurso ? Color.hogar("blue") : .secondary)
                        .frame(width: 34, height: 34).background((enCurso ? Color.hogar("blue") : .secondary).opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(enCurso ? "Mantención · \(etapa)" : "Mantención de la batería").font(.subheadline.weight(.semibold))
                        Text(enCurso ? textoEtapa(etapa) :
                                (ultimo.map { "Último ciclo \(Fmt.hace($0)) · próximo \(proximo.map { $0.formatted(.dateTime.day().month(.abbreviated)) } ?? "–")" }
                                 ?? "Un ciclo completo cada \(Int(dias)) días (manual del Apex): aún no hay ninguno"))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                Button { confirmar = true } label: {
                    Label(enCurso ? "Cancelar la mantención" : "Hacer el ciclo ahora", systemImage: enCurso ? "xmark.circle" : "arrow.triangle.2.circlepath")
                        .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .botonVidrio().tint(enCurso ? .hogar("red") : .hogar("blue")).disabled(previa || r.mantencion == nil)
            }
        }
        .confirmationDialog(enCurso ? "¿Cancelar la mantención?" : "¿Hacer el ciclo de mantención?", isPresented: $confirmar, titleVisibility: .visible) {
            Button(enCurso ? "Cancelar la mantención" : "Empezar") {
                guard let e = r.mantencion else { return }
                casa.servicio("input_select", "select_option", entidad: e, datos: ["option": enCurso ? "Normal" : "Cargando a 100 %"])
            }
            Button("Volver", role: .cancel) {}
        } message: {
            Text(enCurso ? "Vuelve a cargar hasta el tope de siempre."
                         : "Carga a 100 %, después descarga despacio hasta \(Int(r.mant_piso ?? 30)) % (varios días, solo con el switch y el AP de la bodega) y vuelve al tope. Si se corta la luz en medio, se detiene y recarga.")
        }
    }

    private func textoEtapa(_ e: String) -> String {
        switch e {
        case "Cargando a 100 %": return "Cargando hasta 100 %"
        case "Descargando": return "Descargando despacio hasta \(Int(r.mant_piso ?? 30)) % (entrada AC apagada)"
        case "Recargando": return "Recargando hasta el tope"
        default: return e
        }
    }
}
