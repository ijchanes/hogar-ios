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
                    Pildora(texto: maxima ? "Carga máxima" : "Tope \(Fmt.num(tope)) %", color: .secondary).fixedSize()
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

// MARK: flujo de la energía → Vistas/FlujoDiagrama.swift (1.26.0)

/// íconos de línea propios (24 × 24): polilíneas
struct IconoLinea: Shape {
    let trazos: [[CGPoint]]
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 24
        var p = Path()
        for t in trazos { guard let f = t.first else { continue }
            p.move(to: CGPoint(x: r.minX + f.x * k, y: r.minY + f.y * k))
            for q in t.dropFirst() { p.addLine(to: CGPoint(x: r.minX + q.x * k, y: r.minY + q.y * k)) } }
        return p
    }
    private static func L(_ xs: CGFloat...) -> [CGPoint] { stride(from: 0, to: xs.count - 1, by: 2).map { CGPoint(x: xs[$0], y: xs[$0 + 1]) } }
    /// torre de alta tensión (la red)
    /// 1.27.0 (propuestas «Íconos del flujo», A): celosía con dos crucetas y aisladores colgando
    static let torre = [L(12, 2, 6, 22), L(12, 2, 18, 22), L(3.5, 6, 20.5, 6), L(5, 10.5, 19, 10.5), L(3.5, 6, 3.5, 8), L(20.5, 6, 20.5, 8),
                        L(5, 10.5, 5, 12.5), L(19, 10.5, 19, 12.5), L(10.8, 6, 14.55, 10.5), L(13.2, 6, 9.45, 10.5),
                        L(9.45, 10.5, 16.2, 16), L(14.55, 10.5, 7.8, 16), L(7.8, 16, 16.2, 16)]
    static let generador = [L(4, 8, 20, 8, 20, 18, 4, 18, 4, 8), L(7, 18, 7, 20), L(17, 18, 17, 20), L(8, 8, 8, 5, 12, 5, 12, 8),
                            L(13.5, 10.5, 11, 13.5, 14, 13.5, 11.5, 16.5)]
    static let bateria = [L(7, 5, 17, 5, 17, 21, 7, 21, 7, 5), L(10, 3, 14, 3), L(12.8, 8.5, 10.5, 13, 13.5, 13, 11.2, 17.5)]
    /// 1.27.0 (A): edificio de departamentos (ventanas en pares y puerta)
    static let edificio = [L(6, 21, 6, 3, 18, 3, 18, 21), L(4, 21, 20, 21), L(9, 6.5, 10.5, 6.5), L(13.5, 6.5, 15, 6.5), L(9, 10, 10.5, 10),
                           L(13.5, 10, 15, 10), L(9, 13.5, 10.5, 13.5), L(13.5, 13.5, 15, 13.5), L(10.5, 21, 10.5, 17, 13.5, 17, 13.5, 21)]
    /// 1.27.0 (A): bodega como cuarto de guardar (estantería con cajas)
    static let bodega = [L(4, 3, 4, 21), L(20, 3, 20, 21), L(4, 9, 20, 9), L(4, 15, 20, 15), L(3, 21, 21, 21), L(6, 9, 6, 5.5, 10, 5.5, 10, 9),
                         L(12, 15, 12, 11, 17.5, 11, 17.5, 15), L(6.5, 21, 6.5, 17.5, 11, 17.5, 11, 21), L(13, 21, 13, 18.5, 16.5, 18.5, 16.5, 21)]
    /// 1.27.0 (B, elegida): el cargador (caja con rayo y el cable que baja hacia el auto)
    static let wallbox = [L(5, 3, 15, 3, 15, 16, 5, 16, 5, 3), L(10.8, 6, 8.6, 9.8, 11.4, 9.8, 9.2, 13.4), L(8, 16, 8, 18.5, 12, 18.5, 12, 16),
                          L(10, 18.5, 10, 20.5, 15, 20.5, 18.5, 17, 20.5, 17)]
    static let casa = [L(3.5, 11, 12, 4, 20.5, 11), L(5.5, 9.5, 5.5, 20, 18.5, 20, 18.5, 9.5), L(10, 20, 10, 15, 14, 15, 14, 20)]
    private static func aro(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> [CGPoint] {
        (0...16).map { i in let t = CGFloat(i) / 16 * 2 * .pi; return CGPoint(x: cx + r * cos(t), y: cy + r * sin(t)) }
    }
    /// auto de perfil (1.26.5, pedido del dueño: la foto del Q6 «queda muy chica» en los nodos de «Ahora»): mismo trazo que los demás
    static let auto = [L(5, 16, 2.5, 16, 2.5, 12.8, 6, 11.6, 9.2, 8, 15.6, 8, 19, 11.6, 21.5, 12.6, 21.5, 16, 19, 16),
                       L(9.2, 16, 14.8, 16), L(6, 11.6, 19, 11.6), L(12.2, 8, 12.2, 11.6), aro(7, 16, 2), aro(17, 16, 2)]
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
                    InfoBoton(texto: maxima ? "Carga hasta 100 % para estar preparado (temporal: apágalo después para cuidar la batería)."
                                            : "Se mantiene al \(Fmt.num(tope)) % para cuidar la batería: se usa pocas veces al año. Con el generador también corta en \(Fmt.num(tope)) %.")
                    Spacer()
                    Toggle("", isOn: Binding(get: { maxima }, set: { v in
                        guard let e = r.carga_max else { return }
                        casa.servicio("input_boolean", v ? "turn_on" : "turn_off", entidad: e)
                    })).labelsHidden().disabled(previa || r.carga_max == nil)
                }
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
                    Pildora(texto: entrada == "on" ? "Entrada AC · activa" : "Entrada AC · en pausa (tope)", color: entrada == "on" ? EstadoRespaldo.red.color : .secondary).fixedSize()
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
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 2) {
                            Text(enCurso ? "Mantención · \(etapa)" : "Mantención de la batería").font(.subheadline.weight(.semibold))
                            InfoBoton(texto: "Un ciclo completo cada \(Int(dias)) días (manual del Apex): carga a 100 %, descarga hasta \(Int(r.mant_piso ?? 30)) % y vuelve al tope.")
                        }
                        if enCurso {
                            Pildora(texto: textoEtapa(etapa), color: Color.hogar("blue")).fixedSize()
                        } else {
                            HStack(spacing: 6) {
                                Pildora(texto: ultimo.map { "Último \(Fmt.hace($0))" } ?? "Sin ciclos", color: .secondary).fixedSize()
                                if let p = proximo { Pildora(texto: "Próximo \(p.formatted(.dateTime.day().month(.abbreviated)))", color: Color.hogar("blue")).fixedSize() }
                            }
                        }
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
