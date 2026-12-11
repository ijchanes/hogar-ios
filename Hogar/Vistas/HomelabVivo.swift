import SwiftUI
import Charts

// MARK: Homelab integrado 1.65.0 (2026-12-10, propuesta aprobada por el dueño: lienzo «Homelab · propuesta»)
// «una propuesta visual del homelab más moderna e integrada»: en vez de una tarjeta por servidor, una sola historia —
// Red → UPS → ORICO → HA · Docker · Discos (flujo animado), pulso del ORICO, pools, ruta del respaldo de anoche, lo que corre
// esta noche y Marbella. Datos: manifiesto `homelab_vivo` (hogar_app.homelab_vivo, solo Terralta); p/s/c/d son plantillas.
// iPhone: una columna. Pared: tres columnas (flujo + pulso · pools + ruta · noche + Marbella).

struct HomelabVivo: View {
    @Environment(Casa.self) private var casa
    let hv: Manifiesto.HomelabVivo

    var body: some View {
        Group {
            if Pared.activo {
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 20) { FlujoHomelab(f: hv.flujo); PulsoHomelab(hv: hv) }.frame(maxWidth: .infinity)
                    VStack(spacing: 20) { PoolsHomelab(pools: hv.pools); RutaRespaldo(pasos: hv.ruta) }.frame(maxWidth: .infinity)
                    VStack(spacing: 20) { NocheHomelab(tareas: hv.noche); MarbellaHomelab(filas: hv.marbella) }.frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 20) {
                    FlujoHomelab(f: hv.flujo)
                    PulsoHomelab(hv: hv)
                    PoolsHomelab(pools: hv.pools)
                    RutaRespaldo(pasos: hv.ruta)
                    NocheHomelab(tareas: hv.noche)
                    MarbellaHomelab(filas: hv.marbella)
                }
            }
        }
        .task {
            let f = hv.flujo
            await casa.suscribirExtra([f.red_v, f.ups_bat, f.ups_aut, f.ups_carga, f.ups_estado, f.nas_w, f.nas_temp, f.ho_w] + [f.nas_total].compactMap { $0 }
                                      + hv.pulso.map(\.e) + hv.pulso.compactMap(\.s) + hv.pools.flatMap { [$0.e, $0.libre, $0.sano].compactMap { $0 } })
            let fichas = f.ramas + hv.ruta + hv.marbella
            for t in fichas.flatMap({ [$0.p, $0.s, $0.c, $0.d].compactMap { $0 } }) + [hv.detalle_ok] { await casa.suscribirPlantilla(t) }
        }
    }
}

// MARK: piezas comunes

/// Recuadro de sección del Homelab (el mismo `.grupo()` del Inicio) con su encabezado.
private struct BloqueHomelab<Derecha: View, C: View>: View {
    let titulo: String
    let icono: String
    @ViewBuilder var derecha: Derecha
    @ViewBuilder var contenido: C
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            EncabezadoSeccion(titulo: titulo, icono: icono) { derecha }
            contenido
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .grupo()
    }
}

private extension Casa {
    func tpl(_ t: String?) -> String? { t.flatMap { plantilla($0) }.flatMap { $0.isEmpty ? nil : $0 } }
}

// MARK: flujo

/// Tramo del riel (1.66.0, «A con la animación de la B»): línea fina del color del tramo y un punto que corre de un nodo
/// al siguiente; quieta y gris si no hay flujo.
struct LineaRiel: View {
    var color: Color
    var activa = true
    var retraso: Double = 0

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(activa ? color.opacity(0.4) : Color.gray.opacity(0.3)).frame(height: 2)
                if activa {
                    // 12 cuadros por segundo en el iPad viejo de la pared (Rendimiento.cuadro)
                    TimelineView(.animation(minimumInterval: Rendimiento.cuadro)) { t in
                        let p = (t.date.timeIntervalSinceReferenceDate + retraso).truncatingRemainder(dividingBy: 1.6) / 1.6
                        Circle().fill(color).frame(width: 6, height: 6)
                            .offset(x: p * max(g.size.width - 6, 0))
                            .opacity(p < 0.2 ? p / 0.2 : (p > 0.8 ? (1 - p) / 0.2 : 1))
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

/// Flujo del homelab (1.66.0, propuesta A «Riel» elegida por el dueño el 10-dic): Red → UPS → Escritorio y ORICO como
/// íconos sobre un riel, cifra grande con su unidad chica y una línea de detalle; las ramas del ORICO en una franja con
/// divisores finos, sin cajas.
struct FlujoHomelab: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let f: Manifiesto.HomelabVivo.Flujo

    private struct NodoRiel: Identifiable {
        let id, n, i: String
        let c: Color
        let cifra, unidad: String
        let sub: String?
        let ruta: String?
        var borde = false
    }

    var body: some View {
        let esc: CGFloat = Pared.activo ? 1.25 : 1
        let volt = casa.e(f.red_v)?.numero
        let estado = casa.e(f.ups_estado)?.estado ?? ""
        let enBateria = estado.contains("OB") || estado.contains("LB")
        let colorUps: Color = enBateria ? .hogar("red") : (estado.contains("OL") ? .hogar("green") : .hogar("amber"))
        let bat = casa.e(f.ups_bat)?.numero
        let aut = casa.e(f.ups_aut)?.numero
        let w = casa.e(f.nas_w)?.numero
        let temp = casa.e(f.nas_temp)?.numero
        let ho = casa.e(f.ho_w)?.numero
        let total = f.nas_total.flatMap { casa.e($0)?.numero }.flatMap { $0 >= 1 ? $0 : nil }   // enchufe del NAS
        let escW = f.esc_w.flatMap { casa.e($0)?.numero }
        let num: (Double?) -> String = { $0.map { Fmt.num($0) } ?? "–" }
        var nodos = [
            // dueño (10-dic): en Red primero los W (lo que toma el UPS de la pared) y abajo el voltaje
            NodoRiel(id: "red", n: "Red", i: "mdi:flash", c: .hogar("yellow"), cifra: num(ho), unidad: "W",
                     sub: enBateria ? "Sin red" : volt.map { "\(Fmt.num($0)) V" }, ruta: f.nav_ups),
            NodoRiel(id: "ups", n: "UPS", i: "mdi:battery-high", c: colorUps, cifra: num(bat), unidad: "%",
                     sub: aut.map { "\(Fmt.num($0 / 60)) min" }, ruta: f.nav_ups)]
        if f.esc_w != nil {
            nodos.append(NodoRiel(id: "escritorio", n: "Escritorio", i: "mdi:desktop-tower-monitor", c: .hogar("teal"),
                                  cifra: num(escW), unidad: "W", sub: nil, ruta: f.nav_esc ?? f.nav_ups))
        }
        nodos.append(total != nil
            ? NodoRiel(id: "orico", n: "ORICO", i: "mdi:nas", c: .hogar("purple"), cifra: num(total), unidad: "W",
                       sub: w.map { "CPU \(Fmt.num($0)) W" }, ruta: f.nav_nas, borde: true)
            : NodoRiel(id: "orico", n: "ORICO", i: "mdi:nas", c: .hogar("purple"), cifra: num(w), unidad: "W",
                       sub: temp.map { "CPU \(Fmt.num($0)) °C" }, ruta: f.nav_nas, borde: true))
        let r = 17 * esc
        return BloqueHomelab(titulo: "Flujo", icono: "mdi:transit-connection-variant") { EmptyView() } contenido: {
            VStack(spacing: 14) {
                HStack(spacing: 0) {
                    ForEach(nodos) { nodo($0, esc) }
                }
                .background(alignment: .topLeading) {
                    // tramos entre íconos: el primero trae la red; los demás, lo que entrega el UPS
                    GeometryReader { g in
                        let col = g.size.width / CGFloat(nodos.count)
                        ForEach(0..<(nodos.count - 1), id: \.self) { k in
                            let x0 = col * (CGFloat(k) + 0.5) + r + 6, x1 = col * (CGFloat(k) + 1.5) - r - 6
                            LineaRiel(color: k == 0 ? .hogar("yellow") : colorUps, activa: k == 0 ? !enBateria : true,
                                      retraso: Double(k) * 0.53)
                                .frame(width: max(x1 - x0, 0), height: 6)
                                .position(x: (x0 + x1) / 2, y: r)
                        }
                    }
                }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(f.ramas.enumerated()), id: \.offset) { k, rama in
                        if k > 0 { Rectangle().fill(Color(uiColor: .separator)).frame(width: 1).padding(.vertical, 2) }
                        RamaFicha(r: rama)
                            .padding(.leading, k == 0 ? 0 : 10)
                            .padding(.trailing, k == f.ramas.count - 1 ? 0 : 10)
                    }
                }
                .padding(.top, 12)
                .overlay(alignment: .top) { Rectangle().fill(Color(uiColor: .separator)).frame(height: 1) }
            }
        }
    }

    private func nodo(_ x: NodoRiel, _ esc: CGFloat) -> some View {
        Button { if let ruta = x.ruta { navegar(ruta, casa: casa, nav: nav) } } label: {
            VStack(spacing: 6) {
                Circle().fill(x.c.opacity(0.16)).frame(width: 34 * esc, height: 34 * esc)
                    .overlay(Icono(nombre: x.i, tam: 17 * esc).foregroundStyle(x.c))
                    .overlay(Circle().strokeBorder(x.c.opacity(x.borde ? 0.55 : 0), lineWidth: 1.5).padding(-4))
                Text(x.n.uppercased()).font(.caption2.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(x.cifra).font(.system(size: 22 * esc, weight: .semibold)).monospacedDigit()
                    Text(x.unidad).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                Text(x.sub ?? " ").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.tocable)
        .accessibilityLabel("\(x.n): \(x.cifra) \(x.unidad)\(x.sub.map { ", \($0)" } ?? "")")
        .accessibilityIdentifier("homelab-flujo-\(x.id)")
    }
}

/// Rama del flujo (HA, Contenedores, Discos): cifra, punto de estado con el nombre y el estado en su color; lleva a su
/// detalle. Sin caja (1.66.0): las separa un divisor fino.
private struct RamaFicha: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let r: Manifiesto.HomelabVivo.Ficha
    var body: some View {
        let c = Color.hogar(casa.tpl(r.c) ?? "grey")
        Button { if let n = r.nav { navegar(n, casa: casa, nav: nav) } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(casa.tpl(r.p) ?? "–").font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                HStack(spacing: 5) {
                    Circle().fill(c).frame(width: 6, height: 6)
                    Text(r.n).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
                Text(casa.tpl(r.s) ?? " ").font(.caption2.weight(.medium)).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.tocable)
        .accessibilityIdentifier("homelab-rama-\(r.n)")
    }
}

// MARK: pulso

struct PulsoHomelab: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let hv: Manifiesto.HomelabVivo
    @State private var cpu: [Casa.Punto] = []

    var body: some View {
        let lado: CGFloat = Pared.activo ? 76 : 60
        Button { navegar(hv.flujo.nav_nas ?? "homelab-nas", casa: casa, nav: nav) } label: {
            BloqueHomelab(titulo: "Pulso del ORICO", icono: "mdi:heart-pulse") { EmptyView() } contenido: {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(hv.pulso, id: \.self) { m in
                        let v = casa.e(m.e)?.numero
                        let c = color(m, v)
                        VStack(spacing: 6) {
                            Anillo(fraccion: (v ?? 0) / m.max, color: c) {
                                Text(v.map { Fmt.num($0, m.dec ?? 0) + (m.unidad == "%" ? " %" : m.unidad) } ?? "–")
                                    .font(.system(size: lado * 0.22, weight: .semibold, design: .rounded)).monospacedDigit()
                                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 8)
                            }
                            .frame(width: lado, height: lado)
                            Text(m.n).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
                            if let s = m.s.flatMap({ casa.e($0)?.estado }), !["En reposo", "unknown", "unavailable", ""].contains(s) {
                                Text(s).font(.caption2.weight(.medium)).foregroundStyle(Color.hogar(m.color ?? "blue"))
                                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                                    .accessibilityIdentifier("homelab-pulso-\(m.n)-quien")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                if cpu.count > 3 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("CPU · Hoy").font(.caption).foregroundStyle(.secondary)
                        Chart(cpu) { p in
                            AreaMark(x: .value("Hora", p.t), y: .value("CPU", p.v))
                                .foregroundStyle(Color.hogar("blue").opacity(0.18)).interpolationMethod(.monotone)
                            LineMark(x: .value("Hora", p.t), y: .value("CPU", p.v))
                                .foregroundStyle(Color.hogar("blue")).interpolationMethod(.monotone)
                        }
                        .chartXAxis(.hidden).chartYAxis(.hidden)
                        .frame(height: Pared.activo ? 70 : 48)
                    }
                }
            }
        }
        .buttonStyle(.tocable)
        .task {
            guard let e = hv.cpu24 else { return }
            cpu = (await casa.estadisticas([e], desde: Date().addingTimeInterval(-86400), periodo: "5minute", tipo: "mean", crudo: true))[e] ?? []
        }
    }

    private func color(_ m: Manifiesto.HomelabVivo.Medidor, _ v: Double?) -> Color {
        if let u = m.umbral, u.count == 2, let v {
            return v >= u[1] ? .hogar("red") : (v >= u[0] ? .hogar("amber") : .hogar(m.color ?? "green"))
        }
        return .hogar(m.color ?? "blue")
    }
}

// MARK: almacenamiento

struct PoolsHomelab: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let pools: [Manifiesto.HomelabVivo.Pool]

    var body: some View {
        BloqueHomelab(titulo: "Almacenamiento", icono: "mdi:database") { EmptyView() } contenido: {
            VStack(spacing: 16) {
                ForEach(pools, id: \.self) { p in
                    let v = casa.e(p.e)?.numero ?? 0
                    let enfermo = p.sano.flatMap { casa.e($0)?.estado } == "off"
                    let c: Color = enfermo || v >= 90 ? .hogar("red") : (v >= 80 ? .hogar("amber") : .hogar("green"))
                    Button { if let n = p.nav { navegar(n, casa: casa, nav: nav) } } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(p.n).font(.subheadline.weight(.semibold))
                                if enfermo { Pildora(texto: "Con problemas", color: .hogar("red")) }
                                Spacer()
                                Text("\(Fmt.num(v)) %").font(.subheadline.weight(.semibold)).foregroundStyle(c).monospacedDigit()
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color(uiColor: .tertiarySystemFill))
                                    Capsule().fill(c).frame(width: max(6, g.size.width * min(1, v / 100)))
                                }
                            }
                            .frame(height: 8)
                            HStack {
                                Text(p.d).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 6)
                                if let l = libre(p) { Text(l).font(.caption).foregroundStyle(.secondary).monospacedDigit().fixedSize() }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.tocable)
                }
            }
        }
    }

    /// «4,1 TiB libres» (exos llega en TiB, el resto en GiB)
    private func libre(_ p: Manifiesto.HomelabVivo.Pool) -> String? {
        guard let e = casa.e(p.libre), let v = e.numero else { return nil }
        let u = e.attrs["unit_of_measurement"] as? String ?? "GiB"
        return v >= 1000 && u == "GiB" ? "\(Fmt.num(v / 1024, 1)) TiB libres" : "\(Fmt.num(v, v < 10 ? 1 : 0)) \(u) libres"
    }
}

// MARK: ruta del respaldo

struct RutaRespaldo: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let pasos: [Manifiesto.HomelabVivo.Ficha]

    var body: some View {
        let colores = pasos.map { casa.tpl($0.c) ?? "" }
        let mal = colores.contains("red")
        let listos = !colores.contains("")
        BloqueHomelab(titulo: "Ruta del respaldo", icono: "mdi:shield-check") {
            if listos {
                Text(mal ? "Revisar" : "Anoche completa").font(.caption.weight(.semibold))
                    .foregroundStyle(mal ? Color.hogar("red") : Color.hogar("green"))
            }
        } contenido: {
            if Pared.activo {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(pasos.enumerated()), id: \.offset) { k, p in
                        Button { ir(p) } label: {
                            HStack(spacing: 14) {
                                VStack(spacing: 0) {
                                    Rectangle().fill(k == 0 ? .clear : linea(colores, k)).frame(width: 2, height: 12)
                                    circulo(colores[k], 44)
                                    Rectangle().fill(k == pasos.count - 1 ? .clear : linea(colores, k + 1)).frame(width: 2, height: 12)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.n).font(.subheadline.weight(.semibold))
                                    Text(casa.tpl(p.d) ?? " ").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.tocable)
                    }
                }
            } else {
                ZStack(alignment: .top) {
                    GeometryReader { g in
                        let col = g.size.width / CGFloat(max(1, pasos.count))
                        Rectangle().fill(Color.hogar(mal ? "red" : "green").opacity(0.45))
                            .frame(width: max(0, g.size.width - col), height: 2)
                            .offset(x: col / 2, y: 19)
                    }
                    .frame(height: 40)
                    HStack(alignment: .top, spacing: 4) {
                        ForEach(Array(pasos.enumerated()), id: \.offset) { k, p in
                            Button { ir(p) } label: {
                                VStack(spacing: 6) {
                                    circulo(colores[k], 40)
                                    Text(p.n).font(.caption.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2)
                                    Text(casa.tpl(p.d) ?? " ").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                        .lineLimit(2).monospacedDigit()
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.tocable)
                        }
                    }
                }
            }
        }
    }

    private func ir(_ p: Manifiesto.HomelabVivo.Ficha) { if let n = p.nav { navegar(n, casa: casa, nav: nav) } }
    private func linea(_ cs: [String], _ k: Int) -> Color { Color.hogar(cs[k] == "red" ? "red" : "green").opacity(0.45) }

    private func circulo(_ c: String, _ lado: CGFloat) -> some View {
        let col = Color.hogar(c.isEmpty ? "grey" : c)
        let simbolo = c == "red" ? "xmark" : (c == "blue" ? "arrow.triangle.2.circlepath" : "checkmark")
        return Image(systemName: simbolo).font(.system(size: lado * 0.4, weight: .bold)).foregroundStyle(col)
            .frame(width: lado, height: lado)
            .background(col.opacity(0.16), in: Circle())
            .overlay(Circle().strokeBorder(col, lineWidth: 2))
    }
}

// MARK: esta noche

struct NocheHomelab: View {
    let tareas: [Manifiesto.HomelabVivo.Tarea]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { t in
            let ahora = t.date
            let cal = Calendar.current
            let h = cal.component(.hour, from: ahora) * 60 + cal.component(.minute, from: ahora)
            let enCurso = h < 6 * 60
            // la noche que viene: hoy si es madrugada, si no mañana (para las tareas de un día de la semana)
            let dia = cal.component(.weekday, from: enCurso ? ahora : ahora.addingTimeInterval(86400))
            let lista = tareas.filter { $0.dias == nil || $0.dias!.contains(dia) }
            let actual = enCurso ? lista.lastIndex { minutos($0.h) <= h } : nil
            BloqueHomelab(titulo: "Esta noche", icono: "mdi:weather-night") {
                Text(enCurso ? "En curso" : falta(h)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            } contenido: {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lista.enumerated()), id: \.offset) { k, x in
                        let pasada = enCurso && (actual.map { k < $0 } ?? false)
                        HStack(spacing: 10) {
                            Text(x.h).font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize().frame(minWidth: Pared.activo ? 62 : 50, alignment: .leading)
                            Circle().fill(color(x.tipo)).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(x.n).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                                Text(x.d).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if k == actual { Pildora(texto: "Ahora", color: color(x.tipo)) }
                        }
                        .frame(minHeight: Pared.activo ? 50 : 40)
                        .opacity(pasada ? 0.45 : 1)
                    }
                }
            }
        }
    }

    private func minutos(_ hhmm: String) -> Int {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : 0
    }
    private func falta(_ h: Int) -> String {
        let m = 24 * 60 - h
        return "parte en " + (m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min")
    }
    private func color(_ tipo: String) -> Color {
        switch tipo {
        case "respaldo": .hogar("blue")
        case "tar": .hogar("purple")
        case "nube": .hogar("teal")
        case "ha": .hogar("green")
        case "discos": .hogar("amber")
        default: .secondary
        }
    }
}

// MARK: Marbella

struct MarbellaHomelab: View {
    @Environment(Casa.self) private var casa
    let filas: [Manifiesto.HomelabVivo.Ficha]
    @State private var late = false

    var body: some View {
        BloqueHomelab(titulo: "Marbella", icono: "mdi:beach") { EmptyView() } contenido: {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(filas, id: \.self) { f in
                    let c = casa.tpl(f.c) ?? "grey"
                    HStack(spacing: 12) {
                        Icono(nombre: f.i, tam: 18).foregroundStyle(Color.hogar(c))
                            .frame(width: 34, height: 34).background(Color.hogar(c).opacity(0.14), in: Circle())
                            .opacity(c == "grey" && late ? 0.5 : 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.n).font(.subheadline)
                            Text(casa.tpl(f.s) ?? " ").font(.caption).foregroundStyle(c == "red" ? Color.hogar("red") : .secondary).monospacedDigit()
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever()) { late = true } }
    }
}
