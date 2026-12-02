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

/// Por dónde se alimenta la casa ahora: Red · Generador · Apex · ATS · Casa · Auto. El camino activo va en color con puntos
/// que corren en el sentido de la energía (más rápido con más W); el resto, tenue y punteado. Como el flujo de Energía de Homey.
struct RutaEnergia: View {
    let l: LecturaRespaldo
    var autoW: Double = 0
    var compacta = false

    private struct Tramo { let de: CGPoint; let a: CGPoint; let w: Double; let color: Color; let activo: Bool }
    private enum N: CaseIterable { case red, gen, apex, ats, casa, auto }

    var body: some View {
        let alto: CGFloat = compacta ? 150 : 200
        GeometryReader { g in
            let W = g.size.width, H = g.size.height
            let p: (N) -> CGPoint = { n in
                switch n {
                case .red: return CGPoint(x: W * 0.12, y: H * 0.24)
                case .gen: return CGPoint(x: W * 0.12, y: H * 0.78)
                case .apex: return CGPoint(x: W * 0.46, y: H * 0.78)
                case .ats: return CGPoint(x: W * 0.46, y: H * 0.24)
                case .casa: return CGPoint(x: W * 0.86, y: H * 0.24)
                case .auto: return CGPoint(x: W * 0.86, y: H * 0.78)
                }
            }
            let t = tramos(p)
            ZStack {
                TimelineView(.animation(minimumInterval: Rendimiento.cuadro)) { tl in
                    Canvas { ctx, _ in
                        let s = tl.date.timeIntervalSinceReferenceDate
                        for x in t {
                            var path = Path(); path.move(to: x.de); path.addLine(to: x.a)
                            ctx.stroke(path, with: .color(x.activo ? x.color.opacity(0.55) : Color.secondary.opacity(0.18)),
                                       style: StrokeStyle(lineWidth: x.activo ? 3 : 2, lineCap: .round, dash: x.activo ? [] : [4, 5]))
                            guard x.activo else { continue }
                            // puntos: 3 por tramo, velocidad según los W (log), siempre en el sentido de la energía
                            let v = 0.25 + min(0.9, log10(max(x.w, 10)) / 4)
                            for k in 0..<3 {
                                let f = (s * v + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                                let q = CGPoint(x: x.de.x + (x.a.x - x.de.x) * f, y: x.de.y + (x.a.y - x.de.y) * f)
                                ctx.fill(Path(ellipseIn: CGRect(x: q.x - 3.5, y: q.y - 3.5, width: 7, height: 7)), with: .color(x.color))
                            }
                        }
                    }
                }
                nodo(.red, "bolt.fill", "Red", l.estado == .red, .yellow, valor: nil).position(p(.red))
                nodo(.gen, "fuelpump.fill", "Generador", l.estado == .generador, EstadoRespaldo.generador.color,
                     valor: l.estado == .generador ? l.entrada : nil).position(p(.gen))
                nodo(.apex, "battery.100percent", "Apex \(Fmt.num(l.soc)) %", l.estado != .red || l.entrada > 20,
                     EstadoRespaldo.red.color, valor: l.estado == .red ? (l.entrada > 20 ? l.entrada : nil) : l.salida).position(p(.apex))
                nodo(.ats, "arrow.triangle.branch", l.estado == .red ? "ATS · red" : "ATS · Apex", true, .secondary, valor: nil).position(p(.ats))
                nodo(.casa, "house.fill", "Casa", true, l.estado.color, valor: l.casa ?? l.salida).position(p(.casa))
                nodo(.auto, "car.side.fill", "Auto", autoW > 50, Idioma.auto, valor: autoW > 50 ? autoW : nil).position(p(.auto))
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

    private func tramos(_ p: (N) -> CGPoint) -> [Tramo] {
        let red = Color.yellow, bat = EstadoRespaldo.red.color, gen = EstadoRespaldo.generador.color
        let enRed = l.estado == .red
        let casaW = l.casa ?? l.salida
        return [
            Tramo(de: p(.red), a: p(.ats), w: casaW, color: red, activo: enRed),
            Tramo(de: p(.ats), a: p(.casa), w: casaW, color: enRed ? red : bat, activo: true),
            Tramo(de: p(.red), a: p(.apex), w: l.entrada, color: red, activo: enRed && l.entrada > 20),
            Tramo(de: p(.gen), a: p(.apex), w: l.entrada, color: gen, activo: l.estado == .generador),
            Tramo(de: p(.apex), a: p(.ats), w: l.salida, color: bat, activo: !enRed),
            // el auto cuelga de la red de la bodega (C40): en un corte no carga
            Tramo(de: p(.red), a: p(.auto), w: autoW, color: Idioma.auto, activo: enRed && autoW > 50),
        ]
    }

    private func nodo(_ n: N, _ sf: String, _ nombre: String, _ activo: Bool, _ color: Color, valor: Double?) -> some View {
        VStack(spacing: 3) {
            Image(systemName: sf).font(.system(size: compacta ? 14 : 16, weight: .semibold))
                .foregroundStyle(activo ? color : Color.secondary.opacity(0.6))
                .frame(width: compacta ? 34 : 40, height: compacta ? 34 : 40)
                .background((activo ? color : Color.secondary).opacity(activo ? 0.18 : 0.08), in: Circle())
                .overlay(Circle().stroke(activo ? color.opacity(0.6) : .clear, lineWidth: 1.5))
            Text(nombre).font(.caption2.weight(activo ? .semibold : .regular)).foregroundStyle(activo ? .primary : .secondary)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let valor { Text(Fmt.watts(valor)).font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(color) }
        }
        .frame(width: 84)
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
