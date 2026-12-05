import SwiftUI
import Charts

// MARK: Energía en un idioma (1.2.0, 2026-11-22, pedido del dueño: «propaga desde Consumos al resto de la sección»)
// Las cinco pestañas hablan igual: abren con la cifra grande (`Heroe`) y una barra de partes en los colores de los rubros
// (consumos.json), tres cifras chicas (`MiniCifra`) y debajo filas de dato (`FilaDato`: círculo de color, nombre, cifra,
// % y barra). Los datos son los mismos `ConsumosDatos` de Consumos (una sola carga para toda la pestaña).

enum Idioma {
    /// Uso del empalme (A ÷ capacidad), la misma escala en los dos sitios (1.26.1, pedido del dueño: «verde, amarillo, naranjo;
    /// usa la misma nomenclatura en ambos sitios»): < 50 % verde · < 80 % amarillo · ≥ 80 % naranjo
    static func colorEmpalme(_ u: Double) -> Color {
        u >= 0.8 ? Color(red: 1, green: 0.54, blue: 0.24) : u >= 0.5 ? Color(red: 1, green: 0.84, blue: 0.04) : Color(red: 0.19, green: 0.82, blue: 0.35)
    }
    static let luz = Color(red: 1, green: 0.84, blue: 0.04)
    static let gas = Color(red: 1, green: 0.48, blue: 0.27)
    static let agua = Color(red: 0.31, green: 0.76, blue: 0.97)
    /// 1.27.0 (propuesta 1 elegida por el dueño: «el morado magenta de toda la sección Wallbox es terrible»): lima eléctrica
    /// #C6E443 (oscuro) · #8FB31A (claro). Antes violeta #947FFA (1.7.2), lavanda #A39BD1 y rosado #FF2D92.
    static let auto = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(red: 0.776, green: 0.894, blue: 0.263, alpha: 1) : UIColor(red: 0.561, green: 0.702, blue: 0.102, alpha: 1)
    })
    static let infra = Color.hogar("#30D158")
    /// 1.27.0 (pedido del dueño: «deja las líneas de energía en verde, se ve más natural»): las líneas y nodos alimentados por la red
    static let energia = Color(red: 0.19, green: 0.82, blue: 0.35)
    /// batería del auto (borde del nodo del Wallbox) y el nodo mismo: verde, «todos del mismo color» (dueño, 4-dic)
    static let bateriaAuto = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let autoNodo = energia
    static let sinMedir = Color(red: 0.42, green: 0.42, blue: 0.44)
    static func pct(_ v: Double, _ tot: Double) -> String {
        guard tot > 0 else { return "0 %" }
        let p = v / tot * 100
        return "\(Fmt.num(p, p < 1 && p > 0 ? 1 : 0)) %"
    }
}

/// Cifra chica en su cajita (Hoy · Fin de mes · …), la misma de Consumos.
struct MiniCifra: View {
    let valor: String
    let etiqueta: String
    var color: Color = .primary
    /// 1.2.2 (pedido del dueño: «todo debe terminar en una vista de detalle útil»): con acción, la cifra abre su detalle
    var accion: (() -> Void)? = nil
    var body: some View {
        if let accion {
            Button(action: accion) { caja.overlay(alignment: .topTrailing) {
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(.tertiary).padding(6)
            } }.buttonStyle(.tocable)
        } else { caja }
    }
    private var caja: some View {
        VStack(spacing: 3) {
            Text(valor).font(.subheadline.bold()).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            Text(etiqueta).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Barra apilada de partes (W ahora o $), cada una en su color.
struct BarraPartes: View {
    let partes: [(Color, Double)]
    var alto: CGFloat = 10
    /// fracción del ancho que ocupan las partes (1.2.2, Total: el uso del empalme contra su capacidad); el resto, riel vacío
    var lleno: Double? = nil
    var body: some View {
        let ps = partes.filter { $0.1 > 0 }
        let tot = max(ps.reduce(0) { $0 + $1.1 }, 0.0001)
        GeometryReader { g in
            let ancho = g.size.width * CGFloat(min(1, max(0.02, lleno ?? 1)))
            ZStack(alignment: .leading) {
                if lleno != nil { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.secondary.opacity(0.18)) }
                HStack(spacing: 2) {
                    ForEach(ps.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(ps[i].0.gradient)
                            .frame(width: max(3, (ancho - CGFloat(max(0, ps.count - 1)) * 2) * CGFloat(ps[i].1 / tot)))
                    }
                }
            }
        }
        .frame(height: alto)
    }
}

/// Fila de dato (la fila de rubro de Consumos, para todo): círculo de color, nombre y detalle, cifra y nota, barra y serie.
struct FilaDato: View {
    let icono: String          // «mdi:…» o un SF Symbol
    let color: Color
    let titulo: String
    var sub: String? = nil
    let valor: String
    var nota: String? = nil
    var fraccion: Double? = nil
    var serie: [Double]? = nil
    /// 1.7.2: perfil de una carga, una columna por hora contra `perfilMax` (kWh por hora del cargador): duración y potencia a la vista
    var perfil: [Double]? = nil
    var perfilMax: Double = 7.4
    var flecha = false
    var body: some View {
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Group {
                        if icono.hasPrefix("mdi:") { Icono(nombre: icono, tam: 18) }
                        else { Image(systemName: icono).font(.system(size: 15, weight: .semibold)) }
                    }
                    .foregroundStyle(color).frame(width: 34, height: 34).background(color.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(titulo).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if let sub { Text(sub).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1) }
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(valor).font(.headline.bold()).monospacedDigit().lineLimit(1)
                        if let nota { Text(nota).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1) }
                    }
                    if flecha { Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary) }
                }
                if let fraccion {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(color.opacity(0.15))
                            Capsule().fill(LinearGradient(colors: [color.opacity(0.6), color], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(4, g.size.width * CGFloat(min(1, max(0, fraccion)))))
                        }
                    }.frame(height: 6)
                }
                if let serie { SerieDias(valores: serie, color: color) }
                if let perfil, !perfil.isEmpty {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(perfil.indices, id: \.self) { i in
                            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                                .fill(LinearGradient(colors: [color.opacity(0.45), color], startPoint: .bottom, endPoint: .top))
                                .frame(width: 14, height: max(3, 30 * CGFloat(min(1, perfil[i] / max(perfilMax, 0.1)))))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: 30, alignment: .bottom)
                    .padding(.horizontal, 2)
                    .background(alignment: .bottom) { Rectangle().fill(color.opacity(0.18)).frame(height: 1) }
                }
            }
        }
    }
}

/// Título de grupo de filas (fuera de las tarjetas, como el encabezado de sección de la app).
struct TituloGrupo: View {
    let titulo: String
    var icono: String? = nil
    /// 1.7.2: con color, el ícono va en su círculo teñido (lenguaje aprobado)
    var color: Color? = nil
    var body: some View {
        HStack(spacing: 8) {
            if let icono {
                let c = color ?? Color.deIcono(icono)
                Icono(nombre: icono, tam: 14).foregroundStyle(c).frame(width: 28, height: 28).background(c.opacity(0.16), in: Circle())
            }
            Text(titulo).font(.title3.weight(.semibold))
            Spacer()
        }
        .padding(.horizontal, 4).padding(.top, 6)
    }
}

/// Leyenda en cápsulas (nombre con su punto de color), en filas que se acomodan.
struct LeyendaPuntos: View {
    let items: [(String, Color)]
    var body: some View {
        GrillaFlujo(espacio: 10) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    Circle().fill(items[i].1).frame(width: 7, height: 7)
                    Text(items[i].0).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

/// Distribuye a lo ancho y salta de línea (leyendas).
struct GrillaFlujo: Layout {
    var espacio: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, fila: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x + t.width > ancho, x > 0 { x = 0; y += fila + 4; fila = 0 }
            x += t.width + espacio; fila = max(fila, t.height)
        }
        return CGSize(width: ancho, height: y + fila)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, fila: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x + t.width > b.maxX, x > b.minX { x = b.minX; y += fila + 4; fila = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += t.width + espacio; fila = max(fila, t.height)
        }
    }
}

/// Chevron del encabezado de una cifra grande que se toca (va en `delta` de `Heroe`).
let chevronHeroe = AnyView(Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary))

extension View {
    /// Toca la tarjeta entera; los botones de adentro (MiniCifra) mantienen su propio toque.
    func alTocar(_ f: @escaping () -> Void) -> some View { contentShape(Rectangle()).onTapGesture(perform: f) }
}

func pesosK(_ v: Double) -> String { v >= 1000 ? "$\(Fmt.num(v / 1000, v >= 10000 ? 0 : 1))k" : pesosCL(v) }

// MARK: Depto — ¿cuánto ahora?

struct DeptoVista: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let datos: ConsumosDatos
    @State private var detalle: Manifiesto.Consumos.Cat?
    @State private var sinMedir = false
    @AppStorage("energia.vista") private var vista = "energia"
    @AppStorage("energia.lapso") private var lapsoRaw = "mes"
    @AppStorage("energia.desfase") private var desfase = 0

    var body: some View {
        if let c = casa.manifiesto?.consumos, let en = casa.manifiesto?.energia, let e2 = casa.manifiesto?.energia2 {
            let lapso = Lapso(rawValue: lapsoRaw) ?? .mes
            let total = max(0, casa.e(en.total)?.numero ?? 0)
            let cats = c.categorias.map { cat in
                (cat, cat.equipos.filter { $0.fuera != true && $0.esLuz }.flatMap(\.p).reduce(0) { $0 + max(0, casa.e($1)?.numero ?? 0) })
            }.filter { $0.1 >= 1 }.sorted { $0.1 > $1.1 }
            let ident = cats.reduce(0) { $0 + $1.1 }
            let sin = max(0, total - ident)
            let tope = max(total, ident, 1)
            let ahora = Date()
            // 1.8.0: la electricidad del depto en el periodo (luz del medidor sin el auto, menos lo de fuera del depto: la bodega)
            let todos = c.categorias.flatMap(\.equipos)
            let luzA = datos.luzDe(todos), medA = datos.clpDe(todos.filter { $0.esLuz && $0.conSensor })
            let fueraA = datos.clpDe(todos.filter { $0.fuera == true && $0.esLuz && $0.conSensor })
            let kwhA = datos.acumulado("deptoKwh") { datos.deptoKwh }
            let f: (Date, Date) -> Double = { a, b in max(0, max(luzA.suma(a, b), medA.suma(a, b)) - fueraA.suma(a, b)) }
            let ini = lapso.inicio(ahora, desfase: desfase), finL = lapso.fin(ahora, desfase: desfase)
            let listo = lapso.listo(datos, desfase: desfase, ahora: ahora)
            let cifra = f(ini, finL), kwh = kwhA.suma(ini, finL)
            let (a0, a1) = lapso.rangoAnterior(ahora, desfase: desfase)
            let proy = listo && desfase == 0 ? lapso.proyectar(f, ahora: ahora) : nil
            VStack(alignment: .leading, spacing: 12) {
                Heroe(etiqueta: "Depto · \(lapso.titulo(desfase, ahora: ahora))", icono: "mdi:home-lightning-bolt-outline", color: Idioma.luz,
                      cifra: listo ? pesosCL(cifra) : "–", detalle: "\(Fmt.watts(total)) ahora", delta: chevronHeroe) {
                    VStack(alignment: .leading, spacing: 12) {
                        if listo {
                            CompararLapso(lapso: lapso, actual: cifra, antes: lapso.comparable(luzA.primera, ahora: ahora, desfase: desfase) ? f(a0, a1) : nil,
                                          antesAnio: lapso.mismoMesAnioAnterior(luzA.primera, f, ahora: ahora, desfase: desfase), desfase: desfase)
                            ColumnasLapso(lapso: lapso, color: Idioma.luz, f: f, desfase: desfase)
                        } else if datos.cargado { ProgressView().frame(maxWidth: .infinity, minHeight: 90) }
                        HStack(spacing: 8) {
                            MiniCifra(valor: kwh > 0 ? "\(Fmt.num(kwh, kwh < 100 ? 1 : 0)) kWh" : "–", etiqueta: "Energía") { nav.entidad = e2.kwh_hoy }
                            MiniCifra(valor: Fmt.watts(casa.e(e2.standby)?.numero), etiqueta: "Standby") { nav.entidad = e2.standby }
                            if desfase == 0 {
                                MiniCifra(valor: proy.map { pesosCL($0.valor) } ?? "–", etiqueta: proy.map { etiquetaProyeccion(lapso, $0) } ?? lapso.proyeccion)
                            } else {
                                MiniCifra(valor: listo ? pesosCL(cifra / lapso.transcurridas(ahora, desde: luzA.primera, desfase: desfase)) : "–", etiqueta: lapso.porColumna)
                            }
                        }
                    }
                }
                .alTocar { vista = "consumos" }
                Tarifa(entidad: en.tarifa)
                TituloGrupo(titulo: "En qué se va ahora", icono: "mdi:chart-donut")
                Button { nav.entidad = en.total } label: {
                    Tarjeta(padding: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(Fmt.watts(total)).font(.title3.bold()).monospacedDigit()
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
                            }
                            BarraPartes(partes: cats.map { (Color.hogar($0.0.color), $0.1) } + [(Idioma.sinMedir, sin)])
                            HStack(spacing: 6) {
                                Pildora(texto: "\(Idioma.pct(min(ident, total), max(total, 1))) identificado", color: Color.hogar("green")).fixedSize()
                                Pildora(texto: "\(Fmt.watts(sin)) sin medir", color: Idioma.sinMedir).fixedSize()
                            }
                        }
                    }
                }.buttonStyle(.tocable)
                ForEach(cats, id: \.0.id) { cat, w in
                    Button { detalle = cat } label: {
                        FilaDato(icono: cat.icono, color: .hogar(cat.color), titulo: cat.nombre, sub: "\(Idioma.pct(w, tope)) de ahora",
                                 valor: Fmt.watts(w),
                                 nota: listo ? "\(pesosCL(datos.clpDe(cat.equipos.filter { $0.esLuz && $0.fuera != true }).suma(ini, finL))) \(lapso.titulo(desfase, ahora: ahora))" : nil,
                                 fraccion: w / tope, flecha: true)
                    }.buttonStyle(.tocable)
                }
                if sin >= 1 {
                    Button { sinMedir = true } label: {
                        FilaDato(icono: "questionmark", color: Idioma.sinMedir, titulo: "Sin medir", sub: "Electricidad sin equipo identificado",
                                 valor: Fmt.watts(sin), fraccion: sin / tope, flecha: true)
                    }.buttonStyle(.tocable)
                }
                // 1.13.4 (pedido del dueño): «En qué se fue» también en Depto, sin el auto ni lo de fuera (la bodega)
                if datos.cargado { EnQueSeFue(c: c, datos: datos, soloDepto: true) }
                GraficoPotencia(entidad: en.total, titulo: "Potencia del depto")
            }
            .sheet(item: $detalle) { cat in
                NavigationStack { ConsumoDetalle(cat: cat, datos: datos).toolbar { Button("Listo") { detalle = nil } } }
                    .environment(casa).hojaOpaca()
            }
            .sheet(isPresented: $sinMedir) {
                NavigationStack { SinMedirHoja(datos: datos).toolbar { Button("Listo") { sinMedir = false } } }
                    .environment(casa).environment(nav).hojaOpaca()
            }
            .task { await casa.suscribirExtra([e2.luz_mes, e2.standby, e2.kwh_hoy] + c.categorias.flatMap(\.equipos).flatMap(\.p)) }
        }
    }
}

// MARK: Total — ¿qué pasa en el empalme?

struct TotalVista: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let datos: ConsumosDatos
    @AppStorage("energia.lapso") private var lapsoRaw = "mes"
    @AppStorage("energia.desfase") private var desfase = 0
    @AppStorage("energia.vista") private var vista = "energia"


    var body: some View {
        if let c = casa.manifiesto?.consumos, let e2 = casa.manifiesto?.energia2 {
            let red = max(0, casa.e(e2.empalme)?.numero ?? 0)
            var ramas = e2.ramas.map { r in (r, max(0, r.p.flatMap { casa.e($0)?.numero } ?? 0)) }
            let _ = e2.resto.map { r in ramas.insert((r, max(0, red - ramas.reduce(0) { $0 + $1.1 })), at: 0) }
            let suma = max(red, ramas.reduce(0) { $0 + $1.1 }, 1)
            let lapso = Lapso(rawValue: lapsoRaw) ?? .mes
            let ahora = Date()
            let ini = lapso.inicio(ahora, desfase: desfase), fin = lapso.fin(ahora, desfase: desfase)
            let todos = c.categorias.flatMap(\.equipos)
            let listo = lapso.listo(datos, desfase: desfase, ahora: ahora)
            // 1.8.0: el periodo elegido (Día · Mes · Año); luz del medidor (sin el auto) + el auto
            let luzA = datos.luzDe(todos), medA = datos.clpDe(todos.filter { $0.esLuz && $0.conSensor }), autoA = datos.autoClp
            let f: (Date, Date) -> Double = { a, b in max(luzA.suma(a, b), medA.suma(a, b)) + autoA.suma(a, b) }
            let luzMes = max(luzA.suma(ini, fin), medA.suma(ini, fin))
            let autoMes = autoA.suma(ini, fin)
            let amp = e2.corriente.flatMap { casa.e($0)?.numero }
            let mesTot = luzMes + autoMes
            let (a0, a1) = lapso.rangoAnterior(ahora, desfase: desfase)
            let proy = listo && desfase == 0 ? lapso.proyectar(f, ahora: ahora) : nil
            // Departamento + Bodega + Auto = Total (1.2.3, pedido del dueño). Bodega = sus equipos fuera del medidor del depto
            let bodegaMes = datos.clpDe(todos.filter { $0.fuera == true && $0.esLuz && $0.conSensor }).suma(ini, fin)
            let ramaBodega = e2.ramas.first { $0.n == "Bodega" }
            VStack(alignment: .leading, spacing: 12) {
                // 1.2.3 (pedido del dueño: «en Total hay que adivinar que es Este mes»): la cifra del periodo, explícita y arriba
                Heroe(etiqueta: "Total · \(lapso.titulo(desfase, ahora: ahora)) · empalme", icono: "mdi:cash-multiple", color: .hogar("amber"),
                      cifra: listo ? pesosCL(mesTot) : "–", detalle: "electricidad", delta: chevronHeroe) {
                    VStack(alignment: .leading, spacing: 12) {
                        if listo {
                            // 1.13.2 (pedido del dueño: «¿no habíamos cargado los datos de Enel?»): sin historia de HA del periodo
                            // anterior, la luz por boletas (Enel = el empalme entero: depto + bodega + auto), como Consumos › Año
                            if lapso.comparable(luzA.primera, ahora: ahora, desfase: desfase) {
                                CompararLapso(lapso: lapso, actual: mesTot, antes: f(a0, a1),
                                              antesAnio: lapso.mismoMesAnioAnterior(luzA.primera, f, ahora: ahora, desfase: desfase), desfase: desfase)
                            } else if desfase == 0, let luzB = HistoriaBoletas.armar(c, datos).first(where: { $0.id == "luz" }), luzB.completo(desde: a0) {
                                let manana = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: ahora))!
                                let finAnt = Calendar.current.date(byAdding: .year, value: -1, to: manana)!
                                CompararLapso(lapso: lapso, actual: mesTot, antes: luzB.suma(a0, finAnt).clp, fuente: "boletas",
                                              actualFuente: luzB.suma(ini, manana).clp, desfase: desfase)
                            } else {
                                CompararLapso(lapso: lapso, actual: mesTot, antes: nil, desfase: desfase)
                            }
                            ColumnasLapso(lapso: lapso, color: .hogar("amber"), f: f, desfase: desfase)
                        } else if datos.cargado { ProgressView().frame(maxWidth: .infinity, minHeight: 90) }
                        if listo {
                            let colBodega = ramaBodega.map { Color.hogar($0.c) } ?? Idioma.infra
                            BarraPartes(partes: [(Idioma.luz, luzMes - bodegaMes), (colBodega, bodegaMes), (Idioma.auto, autoMes)])
                            VStack(spacing: 6) {
                                lineaMes("Departamento", Idioma.luz, luzMes - bodegaMes, mesTot) { vista = "energia" }
                                if bodegaMes > 0.5 {
                                    lineaMes("Bodega", colBodega, bodegaMes, mesTot) { nav.entidad = ramaBodega?.p ?? e2.empalme }
                                }
                                if e2.costo_wallbox != nil { lineaMes("Auto", Idioma.auto, autoMes, mesTot) { vista = "energia-plus-wallbox" } }
                                Divider()
                                HStack {
                                    Text("Total").font(.subheadline.weight(.bold))
                                    Spacer()
                                    Text(pesosCL(mesTot)).font(.subheadline.weight(.bold)).monospacedDigit()
                                    Text("100 %").font(.caption).foregroundStyle(.secondary).monospacedDigit().frame(minWidth: 36, alignment: .trailing)
                                    Image(systemName: "chevron.right").font(.caption2.bold()).hidden()
                                }
                            }
                        }
                        HStack(spacing: 8) {
                            MiniCifra(valor: listo ? pesosCL(mesTot / lapso.transcurridas(ahora, desde: luzA.primera, desfase: desfase)) : "–", etiqueta: lapso.porColumna)
                            if desfase == 0 {
                                MiniCifra(valor: proy.map { pesosCL($0.valor) } ?? "–", etiqueta: proy.map { etiquetaProyeccion(lapso, $0) } ?? lapso.proyeccion)
                            } else {
                                let kwhTot = datos.acumulado("deptoKwh") { datos.deptoKwh }.suma(ini, fin) + datos.autoKwh.suma(ini, fin)
                                MiniCifra(valor: kwhTot > 0 ? "\(Fmt.num(kwhTot, kwhTot < 100 ? 1 : 0)) kWh" : "–", etiqueta: "Energía")
                            }
                        }
                    }
                }
                .alTocar { vista = "consumos" }
                Heroe(etiqueta: "Empalme · ahora", icono: "mdi:transmission-tower", color: Idioma.luz, cifra: Fmt.watts(red),
                      detalle: amp.map { "\(Fmt.num($0, 1)) A" }, delta: chevronHeroe) {
                    VStack(alignment: .leading, spacing: 12) {
                        // 1.2.2 (pedido del dueño): la barra de ramas ocupa el % de uso del empalme (A ÷ capacidad), no el ancho entero
                        let u = e2.capacidad_a.flatMap { cap in amp.map { $0 / cap } }
                        BarraPartes(partes: ramas.map { (Color.hogar($0.0.c), $0.1) }, lleno: u)
                        if let cap = e2.capacidad_a, let amp, let u {
                            HStack {
                                Text("Uso del empalme").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Idioma.pct(amp, cap)) de \(Fmt.num(cap)) A").font(.caption.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(Idioma.colorEmpalme(u))
                            }
                        }
                    }
                }
                .alTocar { nav.entidad = e2.empalme }
                TituloGrupo(titulo: "Ramas", icono: "mdi:source-branch")
                ForEach(ramas, id: \.0) { r, w in
                    // cada rama abre su medidor (el auto → el panel del Wallbox, por DetalleInteligente); el resto, el empalme
                    Button { nav.entidad = r.p ?? e2.empalme } label: {
                        FilaDato(icono: r.i, color: .hogar(r.c), titulo: r.n, sub: "\(Idioma.pct(w, suma)) del uso", valor: Fmt.watts(w),
                                 fraccion: w / suma, flecha: true)
                    }.buttonStyle(.tocable)
                }
                if datos.cargado { EnQueSeFue(c: c, datos: datos) }
            }
            .task { await casa.suscribirExtra([e2.empalme] + [e2.corriente].compactMap { $0 } + e2.ramas.compactMap(\.p)) }
        }
    }

    /// Línea del reparto del mes: punto, nombre, $ y %; toca → su detalle.
    private func lineaMes(_ n: String, _ color: Color, _ v: Double, _ tot: Double, abrir: @escaping () -> Void) -> some View {
        Button(action: abrir) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 9, height: 9)
                Text(n).font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Text(pesosCL(v)).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(Idioma.pct(v, max(tot, 1))).font(.caption).foregroundStyle(.secondary).monospacedDigit().frame(minWidth: 36, alignment: .trailing)
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.tocable)
    }

}

/// «En qué se fue»: $ por hora de hoy, día del mes o mes del año, apilado por rubro + Sin medir (+ Auto en Total).
/// En Depto (`soloDepto`) sin el auto ni los equipos de fuera (la bodega).
struct EnQueSeFue: View {
    let c: Manifiesto.Consumos
    let datos: ConsumosDatos
    var soloDepto = false
    @AppStorage("energia.lapso") private var lapsoRaw = "mes"
    @AppStorage("energia.desfase") private var desfase = 0
    struct Punto: Identifiable { let id = UUID(); let t: Date; let serie: String; let v: Double }

    var body: some View {
        let cal = Calendar.current, ahora = Date()
        // 1.8.0: sigue al Día · Mes · Año de arriba (columnas = horas · días · meses); 1.24.0: respeta desfase
        let lapso = Lapso(rawValue: lapsoRaw) ?? .mes
        let desde = lapso.inicio(ahora, desfase: desfase)
        let finPeriodo = cal.date(byAdding: lapso.abarca, value: 1, to: desde)!
        let hasta = desfase == 0 ? lapso.fin(ahora, desfase: 0) : finPeriodo
        let clave: (Date) -> Date = { cal.dateInterval(of: lapso.columna, for: $0)!.start }
        let cuenta: (Manifiesto.Consumos.Eq) -> Bool = { $0.esLuz && $0.conSensor && (!soloDepto || $0.fuera != true) }
        let cats = c.categorias.filter { cat in cat.equipos.contains(where: cuenta) }
        let puntos: [Punto] = {
            var porCat: [String: [Date: Double]] = [:], medido: [Date: Double] = [:]
            for cat in c.categorias { for q in cat.equipos where q.esLuz && q.conSensor {
                for (t, v) in datos.porEquipo[q.id]?.clp ?? [:] where t >= desde && t < hasta {
                    // lo de fuera (la bodega) en Depto no se dibuja, pero sí se descuenta del sin medir
                    if cuenta(q) { porCat[cat.nombre, default: [:]][clave(t), default: 0] += v }
                    medido[clave(t), default: 0] += v
                } } }
            var luz: [Date: Double] = [:], auto: [Date: Double] = [:]
            for (t, v) in datos.luzClp where t >= desde && t < hasta { luz[clave(t), default: 0] += v }
            for (t, v) in datos.wallboxClp where t >= desde && t < hasta && !soloDepto { auto[clave(t), default: 0] += v }
            var out: [Punto] = []
            for cat in cats { for (t, v) in porCat[cat.nombre] ?? [:] { out.append(Punto(t: t, serie: cat.nombre, v: v)) } }
            for (t, v) in luz { out.append(Punto(t: t, serie: "Sin medir", v: max(0, v - (medido[t] ?? 0)))) }
            for (t, v) in auto where v > 0 { out.append(Punto(t: t, serie: "Auto", v: v)) }
            return out
        }()
        let nombres = cats.map(\.nombre) + ["Sin medir"] + (datos.wallboxClp.isEmpty || soloDepto ? [] : ["Auto"])
        let colores = cats.map { Color.hogar($0.color) } + [Idioma.sinMedir] + (datos.wallboxClp.isEmpty || soloDepto ? [] : [Idioma.auto])
        let total = puntos.reduce(0) { $0 + $1.v }
        let tinte = soloDepto ? Idioma.luz : Color.hogar("amber")
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                EncabezadoTenido(icono: "mdi:chart-bar", titulo: "En qué se fue", subtitulo: "$ \(lapso.porColumna.lowercased()) por rubro", color: tinte) {
                    Text(pesosCL(total)).font(.subheadline.bold()).monospacedDigit().foregroundStyle(tinte)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(tinte.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                Chart(puntos) { p in
                    BarMark(x: .value("t", p.t, unit: lapso.columna), y: .value("$", p.v))
                        .foregroundStyle(by: .value("Rubro", p.serie))
                }
                .chartForegroundStyleScale(domain: nombres, range: colores)
                .chartLegend(.hidden)
                .chartYAxis { AxisMarks(position: .trailing) { v in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2)); AxisValueLabel { Text(pesosK(v.as(Double.self) ?? 0)) } } }
                .chartXScale(domain: desde...finPeriodo)
                .chartXAxis {
                    switch lapso {
                    case .dia: AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisValueLabel(format: .dateTime.hour()) }
                    case .mes: AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
                    case .anio: AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow)) }
                    }
                }
                .frame(height: 190)
                LeyendaPuntos(items: Array(zip(nombres, colores)))
            }
        }
    }
}

// MARK: Wallbox — el auto

struct WallboxVista: View {
    @Environment(Casa.self) private var casa
    let datos: ConsumosDatos
    @State private var sesion: Sesion?
    @State private var todas = false
    @AppStorage("energia.lapso") private var lapsoRaw = "mes"
    @AppStorage("energia.desfase") private var desfase = 0

    struct Sesion: Identifiable, Hashable { let id: Date; var fin: Date; var kwh = 0.0; var clp = 0.0 }
    static let fecha: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "EEE d MMM · HH:mm"; return f
    }()

    /// Cargas: horas seguidas con > 0,3 kWh, unidas si la pausa es ≤ 3 h (igual que energia.wallbox_sesiones del web).
    private var sesiones: [Sesion] {
        var out: [Sesion] = []
        // 1.8.0: solo la ventana por hora (antes de ella las claves son días y no se pueden cortar en cargas)
        for t in datos.wallboxKwh.keys.sorted() where t >= datos.inicioCarga && (datos.wallboxKwh[t] ?? 0) > 0.3 {
            let k = datos.wallboxKwh[t] ?? 0, c = datos.wallboxClp[t] ?? 0
            if let u = out.last, t.timeIntervalSince(u.fin) <= 3 * 3600 {
                out[out.count - 1].fin = t.addingTimeInterval(3600); out[out.count - 1].kwh += k; out[out.count - 1].clp += c
            } else { out.append(Sesion(id: t, fin: t.addingTimeInterval(3600), kwh: k, clp: c)) }
        }
        return out.reversed()
    }

    var body: some View {
        let lapso = Lapso(rawValue: lapsoRaw) ?? .mes
        let ahora = Date()
        let ini = lapso.inicio(ahora, desfase: desfase), fin = lapso.fin(ahora, desfase: desfase)
        let acc = datos.autoClp, acK = datos.autoKwh
        let f: (Date, Date) -> Double = { acc.suma($0, $1) }
        let clp = f(ini, fin), kwh = acK.suma(ini, fin)
        let (a0, a1) = lapso.rangoAnterior(ahora, desfase: desfase)
        let listo = lapso.listo(datos, desfase: desfase, ahora: ahora)
        let proy = listo && desfase == 0 ? lapso.proyectar(f, ahora: ahora) : nil
        let ses = sesiones
        let delLapso = ses.filter { $0.id >= ini && $0.id < fin }
        let sinDetalleHorario = ini < datos.inicioCarga
        VStack(alignment: .leading, spacing: 12) {
            Heroe(etiqueta: "Auto · \(lapso.titulo(desfase, ahora: ahora))", icono: "mdi:car-electric", color: Idioma.auto, cifra: listo ? pesosCL(clp) : "–",
                  delta: ses.isEmpty ? nil : chevronHeroe) {
                VStack(alignment: .leading, spacing: 12) {
                    if listo {
                        CompararLapso(lapso: lapso, actual: clp, antes: lapso.comparable(acc.primera, ahora: ahora, desfase: desfase) ? f(a0, a1) : nil,
                                      antesAnio: lapso.mismoMesAnioAnterior(acc.primera, f, ahora: ahora, desfase: desfase), desfase: desfase)
                        ColumnasLapso(lapso: lapso, color: Idioma.auto, f: f, desfase: desfase)
                    } else { ProgressView().frame(maxWidth: .infinity, minHeight: 90) }
                    HStack(spacing: 8) {
                        MiniCifra(valor: "\(Fmt.num(kwh, 0)) kWh", etiqueta: "Energía")
                        MiniCifra(valor: kwh > 0 ? "$\(Fmt.num(clp / kwh, 0))" : "–", etiqueta: "$ por kWh")
                        if desfase == 0 {
                            MiniCifra(valor: proy.map { pesosCL($0.valor) } ?? "–", etiqueta: proy.map { etiquetaProyeccion(lapso, $0) } ?? lapso.proyeccion)
                        } else {
                            MiniCifra(valor: listo ? pesosCL(clp / lapso.transcurridas(ahora, desde: acc.primera, desfase: desfase)) : "–", etiqueta: lapso.porColumna)
                        }
                    }
                }
            }
            .alTocar { if !ses.isEmpty { todas = true } }
            if let wb = casa.manifiesto?.ahora?.wallbox { ControlCarga(wb: wb) }
            if lapso == .anio {
                // el año: un renglón por mes con su gasto día a día (las cargas sueltas viven en «Todas las cargas»)
                if casa.manifiesto?.ahora?.wallbox == nil, casa.manifiesto?.ahora?.cargador_previo != nil {
                    // 1.48.0: Marbella con el VIARIS por conectar: sin 12 meses en 0 kWh
                    FilaDato(icono: "mdi:ev-station", color: Idioma.auto, titulo: "Sin cargas todavía", sub: "Empieza a contar al conectar el cargador", valor: "")
                } else if listo { mesesDelAnio(ini, fin, ahora) }
            } else {
                TituloGrupo(titulo: desfase == 0 ? (lapso == .dia ? "Cargas de hoy" : "Cargas del mes") : "Cargas · \(lapso.titulo(desfase, ahora: ahora))",
                            icono: "mdi:ev-station", color: Idioma.auto)
                if delLapso.isEmpty {
                    if sinDetalleHorario && clp > 0.5 {
                        FilaDato(icono: "mdi:ev-station", color: Idioma.auto, titulo: "Detalle por sesión no disponible",
                                 sub: "Las sesiones horarias se guardan desde el mes anterior; arriba el gasto diario", valor: pesosCL(clp))
                    } else {
                        FilaDato(icono: "mdi:ev-station", color: Idioma.auto,
                                 titulo: desfase == 0 ? (lapso == .dia ? "Sin cargas hoy" : "Sin cargas este mes") : "Sin cargas en \(lapso.titulo(desfase, ahora: ahora))",
                                 sub: ses.first.map { "La última: \(Self.fecha.string(from: $0.id))" }, valor: "")
                    }
                }
                let mx = delLapso.map(\.clp).max() ?? 1
                ForEach(delLapso) { s in
                    Button { sesion = s } label: { Self.fila(s, mx, datos) }.buttonStyle(.tocable)
                }
            }
            if !ses.isEmpty {
                if ses.count > delLapso.count || lapso == .anio {
                    Button { todas = true } label: {
                        FilaDato(icono: "list.bullet", color: Idioma.auto, titulo: "Todas las cargas", sub: "\(ses.count) desde \(Self.fecha.string(from: ses.last!.id))",
                                 valor: "", flecha: true)
                    }.buttonStyle(.tocable)
                }
            }
            TituloGrupo(titulo: "Cargador en vivo", icono: "mdi:flash", color: .hogar("amber"))
            if casa.manifiesto?.ahora?.wallbox == nil, let p = casa.manifiesto?.ahora?.cargador_previo {
                CargadorPrevioVista(c: p)   // 1.48.0: Marbella hasta que el VIARIS hable OCPP con HA
            } else { WallboxPanel() }
        }
        .sheet(item: $sesion) { s in
            NavigationStack { SesionCargaHoja(s: s, datos: datos).toolbar { Button("Listo") { sesion = nil } } }
                .environment(casa).hojaOpaca()
        }
        .sheet(isPresented: $todas) {
            NavigationStack { TodasCargasHoja(sesiones: ses, datos: datos).toolbar { Button("Listo") { todas = false } } }
                .environment(casa).hojaOpaca()
        }
    }

    /// Año: un renglón por mes (el más reciente arriba) con kWh, cargas (si caen en la ventana por hora) y su gasto día a día.
    @ViewBuilder private func mesesDelAnio(_ ini: Date, _ fin: Date, _ ahora: Date) -> some View {
        let cal = Calendar.current, acc = datos.autoClp, acK = datos.autoKwh
        let meses: [Date] = Lapso.anio.columnas(ahora, desfase: desfase).filter { $0 <= ahora }.reversed()
        let mx = meses.map { acc.suma($0, cal.date(byAdding: .month, value: 1, to: $0)!) }.max() ?? 1
        let mf: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "LLLL"; return f }()
        TituloGrupo(titulo: "Mes a mes", icono: "mdi:calendar-month", color: Idioma.auto)
        ForEach(meses, id: \.self) { m in
            let m1 = cal.date(byAdding: .month, value: 1, to: m)!
            let c = acc.suma(m, m1), k = acK.suma(m, m1)
            let n = sesiones.filter { $0.id >= m && $0.id < m1 }.count
            let dias = (0..<(cal.range(of: .day, in: .month, for: m)?.count ?? 30)).map { i -> Double in
                let d0 = cal.date(byAdding: .day, value: i, to: m)!; return d0 > ahora ? 0 : acc.suma(d0, cal.date(byAdding: .day, value: 1, to: d0)!) }
            FilaDato(icono: "mdi:calendar-month", color: Idioma.auto, titulo: mf.string(from: m).capitalized,
                     sub: "\(Fmt.num(k, 0)) kWh" + (n > 0 && m >= datos.inicioCarga ? " · \(n) \(n == 1 ? "carga" : "cargas")" : ""),
                     valor: c > 0.5 ? pesosCL(c) : "–", nota: mx > 0 && c > 0.5 ? Idioma.pct(c, max(acc.suma(ini, fin), 1)) + " del año" : nil,
                     serie: c > 0.5 ? dias : nil)
        }
    }

    static func fila(_ s: Sesion, _ mx: Double, _ datos: ConsumosDatos) -> some View {
        let horas = stride(from: s.id, to: s.fin, by: 3600).map { datos.wallboxKwh[$0] ?? 0 }
        return FilaDato(icono: "mdi:ev-station", color: Idioma.auto, titulo: fecha.string(from: s.id),
                        sub: "\(Fmt.num(s.kwh, 1)) kWh · \(Fmt.num(s.fin.timeIntervalSince(s.id) / 3600, 0)) h",
                        valor: pesosCL(s.clp), nota: s.kwh > 0 ? "$\(Fmt.num(s.clp / s.kwh, 0))/kWh" : nil,
                        perfil: horas, perfilMax: max(7.4, horas.max() ?? 0), flecha: true)
    }
}

/// Todas las cargas de los datos cargados (desde el inicio del mes anterior); cada una abre su detalle.
struct TodasCargasHoja: View {
    let sesiones: [WallboxVista.Sesion]
    let datos: ConsumosDatos
    @State private var sesion: WallboxVista.Sesion?
    var body: some View {
        let mx = sesiones.map(\.clp).max() ?? 1
        let kwh = sesiones.reduce(0) { $0 + $1.kwh }, clp = sesiones.reduce(0) { $0 + $1.clp }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Heroe(etiqueta: "Cargas del auto", icono: "mdi:car-electric", color: Idioma.auto, cifra: pesosCL(clp),
                      detalle: "\(sesiones.count) cargas") {
                    HStack(spacing: 8) {
                        MiniCifra(valor: "\(Fmt.num(kwh, 0)) kWh", etiqueta: "Energía")
                        MiniCifra(valor: kwh > 0 ? "$\(Fmt.num(clp / kwh, 0))" : "–", etiqueta: "$ por kWh")
                        MiniCifra(valor: sesiones.isEmpty ? "–" : pesosCL(clp / Double(sesiones.count)), etiqueta: "Por carga")
                    }
                }
                ForEach(sesiones) { s in
                    Button { sesion = s } label: { WallboxVista.fila(s, mx, datos) }.buttonStyle(.tocable)
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Cargas").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $sesion) { s in SesionCargaHoja(s: s, datos: datos) }
    }
}

/// Una carga: kWh y $ por hora (barras en el color del tramo de la tarifa), duración, $/kWh y en qué tramo cayó.
struct SesionCargaHoja: View {
    let s: WallboxVista.Sesion
    let datos: ConsumosDatos
    struct Hora: Identifiable { let id: Date; let kwh, clp: Double; var precio: Double { kwh > 0 ? clp / kwh : 0 } }
    var body: some View {
        let horas: [Hora] = datos.wallboxKwh.keys.filter { $0 >= s.id && $0 < s.fin }.sorted()
            .map { Hora(id: $0, kwh: datos.wallboxKwh[$0] ?? 0, clp: datos.wallboxClp[$0] ?? 0) }
        let dur = s.fin.timeIntervalSince(s.id) / 3600
        let hf: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
        let precios = horas.filter { $0.kwh > 0.05 }.map(\.precio)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Heroe(etiqueta: WallboxVista.fecha.string(from: s.id), icono: "mdi:ev-station", color: Idioma.auto, cifra: pesosCL(s.clp),
                      detalle: "\(hf.string(from: s.id))–\(hf.string(from: s.fin))") {
                    HStack(spacing: 8) {
                        MiniCifra(valor: "\(Fmt.num(s.kwh, 1)) kWh", etiqueta: "Energía")
                        MiniCifra(valor: "\(Fmt.num(dur, 0)) h", etiqueta: "Duración")
                        MiniCifra(valor: s.kwh > 0 ? "$\(Fmt.num(s.clp / s.kwh, 0))" : "–", etiqueta: "$ por kWh")
                    }
                }
                Tarjeta(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        EncabezadoTenido(icono: "mdi:chart-bar", titulo: "Por hora", color: Idioma.auto)
                        Chart(horas) { h in
                            BarMark(x: .value("Hora", h.id, unit: .hour), y: .value("kWh", h.kwh))
                                .foregroundStyle(Idioma.auto.gradient).cornerRadius(4)
                        }
                        .chartXAxis { AxisMarks(values: .stride(by: .hour, count: max(1, horas.count / 6))) { _ in AxisValueLabel(format: .dateTime.hour()) } }
                        .chartYAxis { AxisMarks(position: .trailing) { v in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2)); AxisValueLabel { Text("\(Fmt.num(v.as(Double.self) ?? 0, 0)) kWh") } } }
                        .frame(height: 170)
                    }
                }
                if let mn = precios.min(), let mx = precios.max() {
                    FilaDato(icono: "mdi:cash-clock", color: Idioma.luz, titulo: "Precio de la energía",
                             sub: mn == mx ? "Toda la carga al mismo precio" : "Entre $\(Fmt.num(mn, 0)) y $\(Fmt.num(mx, 0)) por kWh",
                             valor: s.kwh > 0 ? "$\(Fmt.num(s.clp / s.kwh, 0))/kWh" : "–", nota: "promedio")
                }
                ForEach(horas.filter { $0.kwh > 0.05 }) { h in
                    FilaDato(icono: "clock", color: Idioma.auto, titulo: hf.string(from: h.id),
                             sub: "\(Fmt.num(h.kwh, 1)) kWh · $\(Fmt.num(h.precio, 0))/kWh", valor: pesosCL(h.clp),
                             fraccion: h.kwh / max(horas.map(\.kwh).max() ?? 1, 0.01))
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Carga").navigationBarTitleDisplayMode(.inline)
    }
}

/// «Sin medir» (1.2.2): la electricidad del medidor que ningún equipo explica — W ahora, $ del mes, día a día de 30 días y
/// los equipos que aún no tienen medidor (por rubro).
struct SinMedirHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let datos: ConsumosDatos
    @AppStorage("energia.lapso") private var lapsoRaw = "mes"
    @AppStorage("energia.desfase") private var desfase = 0
    var body: some View {
        if let c = casa.manifiesto?.consumos {
            let todos = c.categorias.flatMap(\.equipos)
            let cal = Calendar.current, ahora = Date()
            let lapso = Lapso(rawValue: lapsoRaw) ?? .mes
            let ini = lapso.inicio(ahora, desfase: desfase), fin = lapso.fin(ahora, desfase: desfase)
            let rep = datos.reparto(todos, ini, fin)
            let hoy = datos.reparto(todos, cal.startOfDay(for: ahora), ahora.addingTimeInterval(3600)).sinMedir
            let dias: [Double] = lapso.columnas(ahora, desfase: desfase).map { t in
                let t1 = cal.date(byAdding: lapso.columna, value: 1, to: t)!
                return (desfase == 0 && t > ahora) ? 0 : datos.reparto(todos, t, t1).sinMedir
            }
            let trans = lapso.transcurridas(ahora, desfase: desfase)
            let totalW = (casa.manifiesto?.energia).flatMap { casa.e($0.total)?.numero } ?? 0
            let identW = todos.filter { $0.fuera != true && $0.esLuz }.flatMap(\.p).reduce(0) { $0 + max(0, casa.e($1)?.numero ?? 0) }
            let sinW = max(0, totalW - identW)
            let pendientes = c.categorias.compactMap { cat -> (Manifiesto.Consumos.Cat, [Manifiesto.Consumos.Eq])? in
                let q = cat.equipos.filter { $0.esLuz && !$0.conSensor }
                return q.isEmpty ? nil : (cat, q)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Heroe(etiqueta: "Sin medir · \(lapso.titulo(desfase, ahora: ahora))", icono: "mdi:help-circle-outline", color: Idioma.sinMedir,
                          cifra: pesosCL(rep.sinMedir), detalle: "\(Idioma.pct(rep.sinMedir, max(rep.total, 1))) del periodo") {
                        VStack(alignment: .leading, spacing: 12) {
                            SerieDias(valores: dias, color: Idioma.sinMedir)
                            HStack(spacing: 8) {
                                MiniCifra(valor: Fmt.watts(sinW), etiqueta: "Ahora") { if let t = casa.manifiesto?.energia.total { nav.entidad = t } }
                                MiniCifra(valor: pesosCL(hoy), etiqueta: "Hoy")
                                MiniCifra(valor: pesosCL(rep.sinMedir / trans), etiqueta: lapso.porColumna)
                            }
                            NotaInfo(texto: "La electricidad que el medidor del depto registra y ningún equipo con medidor explica: enchufes sin medir, standby, cargadores… Baja a medida que se suman medidores.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    // 1.9.0: qué hay adentro (piso, ráfagas, pistas, la base validada, qué medir primero)
                    SinMedirDentro()
                    if !pendientes.isEmpty {
                        TituloGrupo(titulo: "Equipos sin medidor", icono: "mdi:power-plug-off-outline")
                        ForEach(pendientes, id: \.0.id) { cat, qs in
                            ForEach(qs) { q in
                                FilaDato(icono: q.i, color: .hogar(cat.color), titulo: q.n, sub: q.nota ?? cat.nombre, valor: "")
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Sin medir").navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: Infra — el consumo fijo

struct InfraVista: View {
    @Environment(Casa.self) private var casa
    let datos: ConsumosDatos
    @Environment(Navegador.self) private var nav
    @State private var meses: [String: [Date: Double]] = [:]
    @State private var detalle: Manifiesto.Consumos.Cat?
    @AppStorage("energia.lapso") private var lapsoRaw = "mes"
    @AppStorage("energia.desfase") private var desfase = 0

    struct Punto: Identifiable { let id = UUID(); let t: Date; let serie: String; let v: Double }

    var body: some View {
        if let e2 = casa.manifiesto?.energia2, let c = casa.manifiesto?.consumos {
            let lapso = Lapso(rawValue: lapsoRaw) ?? .mes
            let cat = c.categorias.first { $0.id == "infraestructura" }
            let cal = Calendar.current, ahora = Date()
            let ini = lapso.inicio(ahora, desfase: desfase), finL = lapso.fin(ahora, desfase: desfase)
            let partes = e2.infra.map { p in (p, p.p.reduce(0) { $0 + max(0, casa.e($1)?.numero ?? 0) }) }
            let w = partes.reduce(0) { $0 + $1.1 }
            let mesParte: (Manifiesto.Energia2.Parte) -> Double = { p in meses[p.n]?[ini] ?? 0 }
            let porMes: [Date: Double] = meses.values.reduce(into: [:]) { a, m in for (t, v) in m { a[t, default: 0] += v } }
            let mesInfra = partes.reduce(0) { $0 + mesParte($1.0) }
            // 1.8.0: Día · Mes · Año; 1.24.0: desfase para meses/días/años anteriores
            let acc = cat.map { datos.clpDe($0.equipos) }
            let f: (Date, Date) -> Double = { a, b in acc?.suma(a, b) ?? 0 }
            let listo = acc != nil && lapso.listo(datos, desfase: desfase, ahora: ahora)
            let cifra = acc == nil ? mesInfra : f(ini, finL)
            let (a0, a1) = lapso.rangoAnterior(ahora, desfase: desfase)
            let totalL = listo ? datos.totalCasa(c.categorias.flatMap(\.equipos), conAuto: false)(ini, finL) : 0
            let proy = listo && desfase == 0 ? lapso.proyectar(f, ahora: ahora) : nil
            let kwhInfra = (cat.map { datos.kwhDe($0.equipos).suma(ini, finL) }) ?? 0
            VStack(alignment: .leading, spacing: 12) {
                Heroe(etiqueta: "Infraestructura · \(lapso.titulo(desfase, ahora: ahora))", icono: "mdi:server-network", color: Idioma.infra,
                      cifra: listo ? pesosCL(cifra) : "–", detalle: "\(Fmt.watts(w)) ahora", delta: cat == nil ? nil : chevronHeroe) {
                    VStack(alignment: .leading, spacing: 12) {
                        BarraPartes(partes: partes.map { (Color.hogar($0.0.c), $0.1) })
                        if listo {
                            CompararLapso(lapso: lapso, actual: cifra, antes: lapso.comparable(acc?.primera, ahora: ahora, desfase: desfase) ? f(a0, a1) : nil,
                                          antesAnio: lapso.mismoMesAnioAnterior(acc?.primera, f, ahora: ahora, desfase: desfase), desfase: desfase)
                            ColumnasLapso(lapso: lapso, color: Idioma.infra, f: f, desfase: desfase)
                        } else if datos.cargado { ProgressView().frame(maxWidth: .infinity, minHeight: 90) }
                        HStack(spacing: 8) {
                            MiniCifra(valor: totalL > 0 ? Idioma.pct(cifra, totalL) : "–", etiqueta: "de la casa")
                            MiniCifra(valor: listo ? pesosCL(cifra / lapso.transcurridas(ahora, desde: acc?.primera, desfase: desfase)) : "–", etiqueta: lapso.porColumna)
                            if desfase == 0 {
                                MiniCifra(valor: proy.map { pesosCL($0.valor) } ?? "–", etiqueta: proy.map { etiquetaProyeccion(lapso, $0) } ?? lapso.proyeccion)
                            } else {
                                MiniCifra(valor: kwhInfra > 0 ? "\(Fmt.num(kwhInfra, kwhInfra < 100 ? 1 : 0)) kWh" : "–", etiqueta: "Energía")
                            }
                        }
                    }
                }
                .alTocar { if let cat { detalle = cat } }
                TituloGrupo(titulo: "Partes", icono: "mdi:server")
                ForEach(partes, id: \.0) { p, pw in
                    // su medidor: DetalleInteligente lo abre como equipo de Consumos (potencia, kWh y $, salud) si está registrado
                    Button { if let id = p.p.first ?? p.e.first { nav.entidad = id } } label: {
                        FilaDato(icono: cat?.icono ?? "mdi:server-network", color: .hogar(p.c), titulo: p.n, sub: "\(Fmt.watts(pw)) ahora",
                                 valor: pesosCL(valorParte(p, lapso, cat, mesParte, ini: ini, fin: finL)), nota: Idioma.pct(pw, max(w, 1)) + " de ahora", fraccion: pw / max(w, 1),
                                 flecha: !(p.p.isEmpty && p.e.isEmpty))
                    }.buttonStyle(.tocable).disabled(p.p.isEmpty && p.e.isEmpty)
                }
                if !porMes.isEmpty { grafico(e2) }
                if let cat {
                    Button { detalle = cat } label: {
                        FilaDato(icono: "chart.bar.xaxis", color: Idioma.infra, titulo: "Detalle por hora, día y mes", valor: "", flecha: true)
                    }.buttonStyle(.tocable)
                }
            }
            .sheet(item: $detalle) { cat in
                NavigationStack { ConsumoDetalle(cat: cat, datos: datos).toolbar { Button("Listo") { detalle = nil } } }
                    .environment(casa).hojaOpaca()
            }
            .task {
                await casa.suscribirExtra(e2.infra.flatMap(\.p))
                let anio = cal.component(.year, from: Date())
                let desde = cal.date(from: DateComponents(year: anio - 1, month: 1, day: 1)) ?? cal.date(byAdding: .month, value: -18, to: Date())!
                let r = await casa.estadisticas(e2.infra.flatMap(\.costo), desde: desde, periodo: "month", tipo: "change", crudo: true)
                var m: [String: [Date: Double]] = [:]
                // una parte con dos series (Networking: la de antes y la de ahora siguen escribiendo): el mayor de cada mes, no la suma
                for p in e2.infra { for id in p.costo { for pt in r[id] ?? [] {
                    let k = cal.dateInterval(of: .month, for: pt.t)!.start
                    m[p.n, default: [:]][k] = max(m[p.n]?[k] ?? 0, max(0, pt.v)) } } }
                meses = m
            }
        }
    }

    /// $ de una parte en el periodo: mes y año de sus estadísticas mensuales (una parte con dos series toma la mayor de cada mes);
    /// el día, de los equipos de Consumos que miden lo mismo (misma energía)
    private func valorParte(_ p: Manifiesto.Energia2.Parte, _ l: Lapso, _ cat: Manifiesto.Consumos.Cat?,
                            _ mesParte: (Manifiesto.Energia2.Parte) -> Double, ini: Date, fin: Date) -> Double {
        switch l {
        case .mes: return mesParte(p)
        case .anio: return (meses[p.n] ?? [:]).filter { $0.key >= ini && $0.key < fin }.values.reduce(0, +)
        case .dia:
            let eqs = (cat?.equipos ?? []).filter { !Set($0.e).isDisjoint(with: p.e) }
            return datos.clpDe(eqs).suma(ini, fin)
        }
    }

    private func grafico(_ e2: Manifiesto.Energia2) -> some View {
        let puntos = e2.infra.flatMap { p in (meses[p.n] ?? [:]).map { Punto(t: $0.key, serie: p.n, v: $0.value) } }
        return Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                EncabezadoTenido(icono: "mdi:chart-bar", titulo: "Costo por mes", color: .hogar("green"))
                Chart(puntos) { p in
                    BarMark(x: .value("Mes", p.t, unit: .month), y: .value("$", p.v)).foregroundStyle(by: .value("Parte", p.serie))
                }
                .chartForegroundStyleScale(domain: e2.infra.map(\.n), range: e2.infra.map { Color.hogar($0.c) })
                .chartLegend(.hidden)
                .chartYAxis { AxisMarks(position: .trailing) { v in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.2)); AxisValueLabel { Text(pesosK(v.as(Double.self) ?? 0)) } } }
                .chartXAxis { AxisMarks(values: .stride(by: .month, count: 2)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
                .frame(height: 180)
                LeyendaPuntos(items: e2.infra.map { ($0.n, Color.hogar($0.c)) })
            }
        }
    }
}

/// Una boleta proyectada del ciclo (luz, gas o agua; sensores de cuentas.py). 1.9.1 (pedido del dueño): vive en Consumos,
/// no en el Depto — trae gas y agua, y la de luz es la del empalme completo.
struct FilaCuenta: View {
    @Environment(Casa.self) private var casa
    let id: String
    var body: some View {
        let e = casa.e(id)
        let svc = String(id.split(separator: "_").last ?? "")
        let (n, i, col): (String, String, Color) = svc == "luz" ? ("Electricidad", "bolt.fill", Idioma.luz)
            : svc == "gas" ? ("Gas", "flame.fill", Idioma.gas) : ("Agua", "drop.fill", Idioma.agua)
        let sobre = e?.num("sobre_anterior")
        let hasta = e?.texto("ciclo_hasta").flatMap { s -> String? in
            let p = s.split(separator: "-"); return p.count == 3 ? "\(Int(p[2]) ?? 0)/\(Int(p[1]) ?? 0)" : nil }
        // título corto (el grupo ya dice «Cuentas del ciclo · proyectadas»); con < 1 % de diferencia, «≈ anterior»
        FilaDato(icono: i, color: col, titulo: n,
                 sub: "Van \(pesosCL(e?.num("a_la_fecha") ?? 0))" + (hasta.map { " · cierra \($0)" } ?? ""),
                 valor: pesosCL(e?.numero ?? 0),
                 nota: sobre.map { abs($0) < 1 ? "≈ anterior" : "\($0 > 0 ? "▲" : "▼") \(Int(abs($0).rounded())) % vs anterior" }, flecha: true)
    }
}
