import SwiftUI
import MapKit
import Charts

/// Audi Q6 (2026-10-29, pedido del dueño): espejo nativo de /audi-q6 del web. Grupo «Auto» en el Inicio y pestaña
/// propia (fila 2 del menú, en lugar de Wallbox: el panel del wallbox va dentro). Datos: stack otto-telemetria (OBD por
/// Car Scanner en la caja Otto), Companion en la caja (ubicación) y la estimación con el wallbox del paquete Hogar
/// (`sensor.audi_q6_carga_estimada`: con el auto apagado cargando en casa sube con lo que entrega el cargador).
/// Solo Terralta y solo para los usuarios del manifiesto (`auto.usuarios`).

extension Casa {
    /// Los autos del sitio que este usuario puede ver (manifiesto `autos`; con uno solo, el `auto` de las apps viejas).
    var autos: [Manifiesto.Auto] {
        let todos = manifiesto?.autos ?? manifiesto?.auto.map { [$0] } ?? []
        guard let u = usuario?.lowercased() else { return todos }   // si el usuario de HA aún no carga, permitir para no vaciar en el arranque
        return todos.filter { a in
            guard let us = a.usuarios, !us.isEmpty else { return true }
            return Pared.activo || us.contains { u.hasPrefix($0.lowercased()) }
        }
    }

    /// El auto que se está viendo (el elegido en la pestaña Auto, o el primero).
    var auto: Manifiesto.Auto? { autos.first { $0.id == autoSel } ?? autos.first }
}

/// Lectura del auto ya calculada (la usan el resumen del Inicio y la pantalla completa).
@MainActor
struct LecturaAuto {
    let carga, km, energia, maxima, watts, sesion: Double?
    let enLinea, enUsb, cargando, estimada: Bool
    let velocidad: Double?
    let lectura: Date?
    let eficiencia: Double
    let kmPorKwh: Double?

    init(_ a: Manifiesto.Auto, _ casa: Casa) {
        let e = { (id: String?) in casa.e(id) }
        carga = e(a.carga)?.numero
        km = e(a.autonomia)?.numero
        energia = e(a.energia)?.numero
        maxima = e(a.maxima)?.numero ?? 96
        watts = e(a.wallbox)?.numero
        sesion = e(a.sesion)?.numero
        enLinea = e(a.en_linea)?.estado == "on"
        enUsb = e(a.usb)?.estado == "on"
        lectura = e(a.lectura).flatMap { ISO8601DateFormatter().date(from: $0.estado) }
        // OBD de hace más de 2 min: la velocidad del GPS del iPhone (device_tracker.audi_q6, 2026-10-30)
        let obdViejo = lectura.map { Date().timeIntervalSince($0) > 120 } ?? true
        velocidad = obdViejo ? (e(a.ubicacion)?.num("velocidad") ?? e(a.velocidad)?.numero) : e(a.velocidad)?.numero
        cargando = (watts ?? 0) > 50
        estimada = (e(a.carga)?.attrs["estimada"] as? Bool) ?? false
        let at = e(a.energia)
        eficiencia = at?.num("eficiencia") ?? 0.9
        if let bk = at?.num("base_km"), let be = at?.num("base_e"), be > 0 { kmPorKwh = bk / be } else { kmPorKwh = nil }
    }

    var estado: (texto: String, color: Color) {
        if cargando { return ("Cargando · \(Fmt.watts(watts))", .green) }
        // los datos OBD salen de la grabación de Car Scanner (minutos de atraso): con el auto encendido, de cuándo son
        let sufijo = lectura.map { Date().timeIntervalSince($0) > 120 ? " · datos \(Fmt.hace($0))" : "" } ?? ""
        if enLinea, let v = velocidad, v > 3 { return ("En movimiento · \(Fmt.num(v)) km/h\(sufijo)", .blue) }
        if enLinea { return ("Encendido\(sufijo)", .blue) }
        if let l = lectura { return ("Estacionado · datos \(Fmt.hace(l))", .gray) }
        return ("Estacionado", .gray)
    }

    var colorCarga: Color { (carga ?? 100) <= 15 ? .red : (carga ?? 100) <= 30 ? .hogar("amber") : .green }

    /// Cuánto falta para `meta` % (mismo ajuste de +3,2 puntos al MMI que el colector)
    func falta(_ meta: Double) -> String? {
        guard let e = energia, let w = watts, w > 300 else { return nil }
        let kwh = (meta - 3.2) / 100 * (maxima ?? 96) - e
        if kwh <= 0 { return "listo" }
        let min = Int((kwh / (w / 1000 * eficiencia) * 60).rounded())
        return min < 60 ? "\(min) min" : "\(min / 60) h \(String(format: "%02d", min % 60)) min"
    }
}

/// Foto del auto. El `q6.webp` del servidor (el de la web) es un rectángulo con fondo oscuro y bordes difuminados: sobre otro
/// fondo —la tarjeta del Inicio, desde la 0.34 con Liquid Glass— se ve como una «sombra» sobre el capot y delante del auto.
/// La app trae el auto **recortado** (`Recursos/q6-recorte.png`, segmentado de ese mismo archivo) y lo usa mientras la foto del
/// manifiesto sea la del Q6; cualquier otra foto se descarga (con reintentos: antes `.task` corría una sola vez, al abrir la
/// app aún sin sesión, y dejaba el ícono diminuto hasta entrar al menú del Auto).
struct FotoAuto: View {
    @Environment(Casa.self) private var casa
    let ruta: String?
    @State private var imagen: UIImage?
    init(ruta: String?) {
        self.ruta = ruta
        _imagen = State(initialValue: FotoAuto.inicial(ruta))   // la foto de ESTE auto desde el primer cuadro (2026-11-13: con dos autos)
    }
    @MainActor static var cache: UIImage?
    @MainActor private static let recortes: [String: UIImage] = {
        var d: [String: UIImage] = [:]
        for (clave, archivo) in [("q6.webp", "q6-recorte"), ("edge.webp", "edge-recorte")] {
            if let i = Bundle.main.url(forResource: archivo, withExtension: "png").flatMap({ try? Data(contentsOf: $0) }).flatMap({ UIImage(data: $0) }) {
                d[clave] = i
            }
        }
        return d
    }()

    @MainActor static func inicial(_ ruta: String?) -> UIImage? {
        // los autos que la app trae recortados (Q6, Edge) no se descargan
        if let ruta, let i = recortes.first(where: { ruta.hasSuffix($0.key) })?.value { return i }
        if ruta != nil { return cache }
        return recortes["q6.webp"] ?? cache
    }

    var body: some View {
        Group {
            if let imagen { Image(uiImage: imagen).resizable().scaledToFit() }
            else { Image(systemName: "car.side").resizable().scaledToFit().foregroundStyle(.secondary).padding(8) }
        }
        .task(id: casa.fase) {
            if imagen == nil { imagen = FotoAuto.inicial(ruta) }
            guard imagen == nil, let ruta else { return }
            for intento in 0..<4 {
                if let d = await casa.datos(ruta), let i = UIImage(data: d) {
                    FotoAuto.cache = i
                    imagen = i
                    return
                }
                try? await Task.sleep(for: .seconds(2 * Double(intento + 1)))
                if Task.isCancelled { return }
            }
        }
    }
}

/// Fondo de la foto: el mismo tono oscuro de la imagen, así sus bordes difuminados no se notan (como en el web).
private let fondoAuto = RadialGradient(colors: [Color(red: 0.165, green: 0.165, blue: 0.2), Color(red: 0.114, green: 0.11, blue: 0.137),
                                                Color(red: 0.078, green: 0.078, blue: 0.094)],
                                       center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: 420)

// MARK: grupo del Inicio

struct AutoResumen: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav: Navegador?   // dentro de una hoja (habitación) puede no haber navegador
    let a: Manifiesto.Auto

    var body: some View {
        let l = LecturaAuto(a, casa)
        VStack(alignment: .leading, spacing: 10) {
            tarjeta(l)
            // cargar desde aquí con el auto enchufado (2026-11-15): fuera del botón de la tarjeta, que navega al Auto
            if a.tipo != "gasolina", a.id == nil || a.id == "q6", let wb = casa.manifiesto?.ahora?.wallbox { ControlCarga(wb: wb) }
        }
    }

    private func tarjeta(_ l: LecturaAuto) -> some View {
        Button { if let id = a.id { casa.autoSel = id }; nav?.ruta.append(.nativa("auto")) } label: {
            // 1.35.0 (opción C elegida por el dueño el 4-dic: «sin foto, queda más limpio», modo claro y oscuro): la carga como anillo
            // (lenguaje del panel de Clima), los km grandes y el estado debajo; la foto queda para el detalle del auto
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    AnilloCarga(carga: l.carga, color: l.colorCarga, cargando: l.cargando).frame(width: 70, height: 70)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            NombreAuto(a: a, fuente: .headline).foregroundStyle(.primary)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(l.km.map { Fmt.num($0) } ?? "–").font(.system(size: 28, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(.primary).contentTransition(.numericText())
                            Text("km").font(.footnote).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 5) {
                            Circle().fill(l.estado.color).frame(width: 7, height: 7)
                            Text(l.estado.texto).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                if l.cargando { FranjaCarga(l: l, compacta: true) }
            }
        }
        .buttonStyle(.tocable)
    }

}

/// Carga del auto como anillo con el % adentro (1.35.0, tarjeta del Inicio y de la pared); gira un brillo mientras carga.
struct AnilloCarga: View {
    let carga: Double?
    let color: Color
    let cargando: Bool
    var body: some View {
        let f = CGFloat(min(1, max(0, (carga ?? 0) / 100)))
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: 6)
            Circle().trim(from: 0, to: f).stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(carga.map { Fmt.num($0) } ?? "–").font(.system(size: 20, weight: .bold)).monospacedDigit().contentTransition(.numericText())
                Text("%").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            if cargando {
                Image(systemName: "bolt.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                    .offset(y: 22)
            }
        }
        .padding(3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Batería \(carga.map { Fmt.num($0) } ?? "sin dato") por ciento\(cargando ? ", cargando" : "")")
    }
}

/// Barra de carga con brillo que corre mientras carga.
struct BarraCarga: View {
    let fraccion: Double
    let color: Color
    var animada = false
    @State private var fase = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width * min(1, max(0.02, fraccion))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(color).frame(width: w)
                    .overlay {
                        if animada {
                            LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: w * 0.5)
                                .offset(x: fase ? w : -w * 0.5)
                                .frame(width: w, alignment: .leading)
                                .clipShape(Capsule())
                        }
                    }
            }
        }
        .onAppear { withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { fase = true } }
    }
}

/// «Cargando»: rayo que late, potencia, kWh de la sesión, km sumados y cuánto falta para 80 % y 100 %.
struct FranjaCarga: View {
    let l: LecturaAuto
    var compacta = false
    @State private var latido = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.green.opacity(0.35)).scaleEffect(latido ? 1.45 : 1).opacity(latido ? 0 : 1)
                    Circle().fill(Color.green)
                    Image(systemName: "bolt.fill").font(.system(size: compacta ? 14 : 18, weight: .bold)).foregroundStyle(.black)
                }
                .frame(width: compacta ? 30 : 40, height: compacta ? 30 : 40)
                .onAppear { withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { latido = true } }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cargando").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    Text(detalle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(Fmt.num((l.watts ?? 0) / 1000, 1)).font(.system(size: compacta ? 24 : 32, weight: .light))
                    Text("kW").font(.footnote).foregroundStyle(.secondary)
                }
            }
            if !compacta {
                BarraCarga(fraccion: (l.carga ?? 0) / 100, color: .green, animada: true).frame(height: 10)
            }
            let f80 = (l.carga ?? 0) < 80 ? l.falta(80) : nil, f100 = l.falta(100)
            if f80 != nil || f100 != nil {
                HStack {
                    if let f80 { Text("80 % en **\(f80)**") }
                    Spacer()
                    if let f100 { Text("100 % en **\(f100)**") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(LinearGradient(colors: [Color.green.opacity(0.18), Color.green.opacity(0.05)], startPoint: .topLeading,
                                   endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.green.opacity(0.3), lineWidth: 1))
    }

    private var detalle: String {
        guard let s = l.sesion else { return "" }
        var t = "+\(Fmt.num(s, 1)) kWh"
        if let k = l.kmPorKwh { t += " · +\(Fmt.num(s * l.eficiencia * k)) km" }
        return t
    }
}

// MARK: pantalla completa

/// Pestaña Auto: con más de un auto en el sitio, un selector arriba (2026-11-13, Ford Edge ST).
struct AutoView: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        VStack(spacing: 0) {
            // 1.0.2: el selector Q6 | Edge va dentro de la vista, bajo el título grande (como las pestañas de Energía)
            if let a = casa.auto { AutoDetalle(a: a).id(a.id ?? a.nombre) }
            else { ContentUnavailableView("Sin auto en este sitio", systemImage: "car.side") }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task {   // DEBUG (capturas): HOGAR_AUTO=<id> elige ese auto
            if let x = ProcessInfo.processInfo.environment["HOGAR_AUTO"], !x.isEmpty { casa.autoSel = x }
        }
    }
}

struct AutoDetalle: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let a: Manifiesto.Auto
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    /// La elección de fichas y bloques es por auto; el Q6 conserva las claves de antes
    init(a: Manifiesto.Auto) {
        self.a = a
        let suf = (a.id == nil || a.id == "q6") ? "" : "." + (a.id ?? "")
        _fichasRaw = AppStorage(wrappedValue: "", "auto.fichas" + suf)
        _bloquesRaw = AppStorage(wrappedValue: "", "auto.bloques" + suf)
        _bateriaElegidas = AppStorage(wrappedValue: "", "auto.bateria" + suf)
    }

    var body: some View {
        ScrollView {
            if let a = Optional(a) {
                let l = LecturaAuto(a, casa)
                VStack(alignment: .leading, spacing: 16) {
                    if casa.autos.count > 1 {
                        SelectorVidrio(opciones: casa.autos.map { ($0.id ?? "", $0.corto ?? $0.nombre) }, seleccion: Binding(get: { casa.auto?.id ?? "" }, set: { casa.autoSel = $0 }))
                    }
                    // DEBUG (capturas): con HOGAR_BLOQUE la tarjeta del auto no se dibuja (para ver el bloque entero)
                    if (ProcessInfo.processInfo.environment["HOGAR_BLOQUE"] ?? "").isEmpty {
                        cabecera(a, l)
                        if l.cargando { FranjaCarga(l: l) }
                    }
                    if let cat = a.bateria, let secs = a.secciones {
                        // 2026-11-06 (v0.21, pedido del dueño: «que parezca una app, no un dashboard»): secciones con filas.
                        // v0.22: las secciones (y Recorridos, el gráfico y el Wallbox) se ordenan y ocultan en Editar
                        let el = elegidas(cat)
                        // DEBUG (capturas): HOGAR_BLOQUE=<id> deja solo ese bloque
                        ForEach(BloqueAuto.visibles(bloques(secs), bloquesRaw).filter { b in
                            ProcessInfo.processInfo.environment["HOGAR_BLOQUE"].map { $0.isEmpty || $0 == b.id } ?? true }) { b in
                            switch b.id {
                            case BloqueAuto.recorridos:
                                MapaRecorridos(entidad: a.ubicacion ?? "device_tracker.otto_q6", anterior: a.ubicacion_otto)
                            case BloqueAuto.grafico:
                                GraficoAuto(series: [(a.carga, a.tipo == "gasolina" ? "Combustible" : "Carga", "%", Color.green), (a.autonomia, "Autonomía", "km", Color.blue)])
                            case BloqueAuto.cargas:
                                if let c = a.cargas { CargasAuto(c: c) }
                            case BloqueAuto.wallbox:
                                VStack(alignment: .leading, spacing: 10) {
                                    if let p = casa.manifiesto?.ahora?.cargador_previo, casa.manifiesto?.ahora?.wallbox == nil {
                                        EncabezadoSeccion(titulo: "Wallbox", icono: "mdi:ev-station")   // 1.48.0: mismo título que Terralta
                                        CargadorPrevioVista(c: p)
                                    } else {
                                        EncabezadoSeccion(titulo: "Wallbox", icono: "mdi:ev-station")
                                        WallboxPanel()
                                    }
                                }
                                .grupo()
                            default:
                                let fs = el.filter { ($0.seccion ?? "hv") == b.id }
                                if !fs.isEmpty { seccionAuto(Manifiesto.SeccionAuto(id: b.id, titulo: b.titulo, icono: b.icono), fs) }
                            }
                        }
                    } else {
                        GrillaFichas { fichas(a) }.grupo()
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Batería").font(.title3.bold())
                                Spacer()
                                if a.bateria != nil {
                                    Button("Editar") { editarBateria = true }.font(.subheadline)
                                }
                            }
                            .padding(.horizontal, 4)
                            if let cat = a.bateria {
                                GrillaFichas { ForEach(elegidas(cat)) { fichaBateria($0) } }.grupo()
                            } else {
                                GrillaFichas { bateria(a) }.grupo()
                            }
                        }
                        MapaRecorridos(entidad: a.ubicacion ?? "device_tracker.otto_q6", anterior: a.ubicacion_otto)
                        GraficoAuto(series: [(a.carga, a.tipo == "gasolina" ? "Combustible" : "Carga", "%", Color.green), (a.autonomia, "Autonomía", "km", Color.blue)])
                        if casa.manifiesto?.ahora?.wallbox != nil {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Wallbox").font(.title3.bold()).padding(.horizontal, 4)
                                WallboxPanel()
                            }
                        }
                    }
                }
                .padding()
            } else {
                ContentUnavailableView("Sin auto en este sitio", systemImage: "car.side")
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable { await casa.recargar() }
        .task {   // DEBUG: HOGAR_HOJA=editar abre el editor (capturas del simulador)
            if ProcessInfo.processInfo.environment["HOGAR_HOJA"] == "editar" {
                try? await Task.sleep(for: .seconds(3)); editarBateria = true
            }
        }
        .navigationTitle("Auto")   // 1.0.2: título grande como toda sección
        .toolbar {
            if a.secciones != nil, a.bateria != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    // el mismo botón «Personalizar» de las demás vistas
                    Button { editarBateria = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Personalizar")
                }
            }
        }
        .sheet(isPresented: $editarBateria) {
            if let cat = a.bateria {
                EditarBateria(catalogo: cat, secciones: a.secciones,
                              elegidasRaw: Binding(get: { rawEfectivo }, set: { fichasRaw = $0 }),
                              bloques: a.secciones.map(bloques) ?? [], bloquesRaw: $bloquesRaw)
            }
        }
    }

    // MARK: secciones (v0.21)

    /// v0.21: la elección pasó a `auto.fichas`; quien ya había elegido en `auto.bateria` conserva su elección y suma
    /// el odómetro y la temperatura exterior (antes eran fichas fijas de arriba)
    @AppStorage("auto.fichas") private var fichasRaw = ""
    /// v0.22: orden de los bloques de la pantalla; un «-» delante = oculto (p. ej. «viaje,-recorridos,hv,…»)
    @AppStorage("auto.bloques") private var bloquesRaw = ""
    private func bloques(_ secs: [Manifiesto.SeccionAuto]) -> [BloqueAuto] {
        BloqueAuto.todos(secs, wallbox: a.tipo != "gasolina" && (casa.manifiesto?.ahora?.wallbox != nil || casa.manifiesto?.ahora?.cargador_previo != nil),
                         cargas: a.cargas != nil)
    }
    private var rawEfectivo: String {
        if !fichasRaw.isEmpty { return fichasRaw }
        return bateriaElegidas.isEmpty ? "" : bateriaElegidas + ",odometro,exterior"
    }

    /// 1.6.0: cada sección en su tarjeta con encabezado teñido y fichas iguales teñidas (hasta 3 por fila; una sola, ancha).
    /// «Viaje» lleva antes la tarjeta de consumo aprobada en la 1.5.5
    @ViewBuilder private func seccionAuto(_ s: Manifiesto.SeccionAuto, _ fs: [Manifiesto.FichaBateria]) -> some View {
        let c = fs.first.map { datos($0).color } ?? .hogar("blue")
        if s.id == "viaje", case let vs = viajesDe(casa, a.viajes), !vs.isEmpty {
            ConsumoViajesChart(viajes: vs)
        }
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                EncabezadoTenido(icono: s.icono, titulo: s.titulo, color: c)
                GrillaTenida(cuantas: fs.count) {
                    ForEach(fs) { f in
                        let d = datos(f)
                        Button { nav.entidad = d.id } label: {
                            FichaTenida(icono: f.icono, valor: d.valor ?? "–", etiqueta: f.fila ?? f.etiqueta, color: d.color, ancha: fs.count == 1)
                        }
                        .buttonStyle(.tocable)
                    }
                }
            }
        }
    }

    /// Fila estilo Ajustes/Salud: ícono en cuadro de color, nombre (+ segunda línea), valor y chevron; tocar = su gráfico
    private func filaAuto(_ f: Manifiesto.FichaBateria) -> some View {
        let d = datos(f)
        let sub = f.sub_fila.flatMap { s in d.v2.map { s.replacingOccurrences(of: "{}", with: Fmt.num($0, f.dec2 ?? 0)) } }
            ?? (f.sub_fila?.contains("{}") == false ? f.sub_fila : nil)
        return Button { nav.entidad = d.id } label: {
            HStack(spacing: 12) {
                Icono(nombre: f.icono, tam: 17).foregroundStyle(d.color)
                    .frame(width: 32, height: 32)
                    .background(d.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.fila ?? f.etiqueta).font(.body).foregroundStyle(.primary).lineLimit(1)
                    if let sub { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                Text(d.valor ?? "–").font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(.primary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.tocable)
    }

    /// Valor, color y entidad de una ficha del catálogo (lo comparten la ficha de antes y la fila)
    private func datos(_ f: Manifiesto.FichaBateria) -> (id: String?, valor: String?, v2: Double?, color: Color) {
        let n = { (id: String?) in casa.e(id)?.numero }
        let dec = f.dec ?? 0, u = f.unidad ?? ""
        let v1 = n(f.ent), v2 = n(f.ent2)
        var valor: String?
        var color = Color.hogar(f.color)
        switch f.tipo {
        case "rango":
            if let lo = v1, let hi = v2 { valor = "\(Fmt.num(lo, dec))–\(Fmt.num(hi, dec))\(u)" }
            else { valor = (v2 ?? v1).map { "\(Fmt.num($0, dec))\(u)" } }
        case "salud":
            valor = v1.map { "\(Fmt.num($0, dec))\(u)" }
            if let s = v1 { color = s >= 90 ? .hogar("green") : s >= 80 ? .hogar("amber") : .hogar("red") }
        default:
            valor = v1.map { "\(Fmt.num($0, dec))\(u)" }
        }
        return (f.tipo == "rango" ? (f.ent2 ?? f.ent) : f.ent, valor, f.tipo == "rango" ? nil : v2, color)
    }

    // MARK: batería a elección (2026-10-30, pedido del dueño): catálogo del manifiesto, elección y orden en el iPhone

    /// claves elegidas, en orden, separadas por coma; vacío = las `defecto` del catálogo
    @AppStorage("auto.bateria") private var bateriaElegidas = ""
    @State private var editarBateria = false

    private func elegidas(_ cat: [Manifiesto.FichaBateria]) -> [Manifiesto.FichaBateria] {
        EditarBateria.elegidas(cat, a.secciones != nil ? rawEfectivo : bateriaElegidas)
    }

    private func fichaBateria(_ f: Manifiesto.FichaBateria) -> some View {
        let n = { (id: String?) in casa.e(id)?.numero }
        let dec = f.dec ?? 0, u = f.unidad ?? ""
        let v1 = n(f.ent), v2 = n(f.ent2)
        var valor: String?
        var color = Color.hogar(f.color)
        switch f.tipo {
        case "rango":
            if let lo = v1, let hi = v2 { valor = "\(Fmt.num(lo, dec))–\(Fmt.num(hi, dec))\(u)" }
            else { valor = (v2 ?? v1).map { "\(Fmt.num($0, dec))\(u)" } }
        case "salud":
            valor = v1.map { "\(Fmt.num($0, dec))\(u)" }
            if let s = v1 { color = s >= 90 ? .hogar("green") : s >= 80 ? .hogar("amber") : .hogar("red") }
        default:
            valor = v1.map { "\(Fmt.num($0, dec))\(u)" }
        }
        let etiqueta = f.sub.flatMap { s in v2.map { s.replacingOccurrences(of: "{}", with: Fmt.num($0, f.dec2 ?? 0)) } } ?? f.etiqueta
        return ficha(f.tipo == "rango" ? (f.ent2 ?? f.ent) : f.ent, f.icono, valor, etiqueta, color)
    }

    /// 1.6.0: lenguaje de Clima sobre la tarjeta oscura del auto — nombre con píldoras de estado y ubicación, la foto, la cifra
    /// grande del nivel con la autonomía en una cápsula teñida y la barra con la marca de la alerta
    private func cabecera(_ a: Manifiesto.Auto, _ l: LecturaAuto) -> some View {
        let gas = a.tipo == "gasolina"
        let tinte = gas ? Color.hogar("orange") : Color.hogar("green")
        let ub = casa.e(a.ubicacion).flatMap { $0.disponible ? $0 : nil }
        return VStack(spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 7) {
                    // 2026-11-01: los anillos sobre el nombre; 2026-11-13: el óvalo de Ford en el Edge, de la misma altura
                    NombreAuto(a: a, fuente: .title2)
                    HStack(spacing: 6) {
                        Pildora(texto: l.estado.texto, color: l.estado.color, icono: "bolt.fill", activo: l.cargando)
                        if let u = ub {
                            Pildora(texto: u.estado == "home" ? "En casa" : u.estado == "not_home" ? "Fuera de casa" : u.estado,
                                    color: .hogar(u.estado == "home" ? "blue" : "purple"))
                        }
                    }
                }
                Spacer()
            }
            FotoAuto(ruta: a.foto).frame(maxWidth: 520).padding(.horizontal, -6)
            HStack(alignment: .bottom) {
                Button { nav.entidad = a.carga } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(gas ? "Combustible" : "Batería").font(.caption).foregroundStyle(.white.opacity(0.6))
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(l.carga.map { Fmt.num($0) } ?? "–").font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                            Text("%").font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
                .buttonStyle(.tocable)
                Spacer()
                Button { nav.entidad = a.autonomia } label: {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Autonomía").font(.caption).foregroundStyle(.white.opacity(0.6))
                        Text(l.km.map { "\(Fmt.num($0)) km" } ?? "–").font(.title3.bold()).monospacedDigit().foregroundStyle(tinte)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(tinte.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(.bottom, 8)
                }
                .buttonStyle(.tocable)
            }
            BarraNivelAuto(fraccion: (l.carga ?? 0) / 100, color: l.colorCarga, umbral: a.alerta.map { $0.bajo / 100 })
            Text(gas ? "% de combustible · autonomía según tu consumo · la marca es la alerta"
                 : l.estimada ? "Estimado con lo que entregó el wallbox desde la última lectura"
                            : "% estimado con la energía, calibrado con el MMI · la marca es la alerta")
                .font(.caption2).foregroundStyle(.white.opacity(0.45)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(fondoAuto, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func grande(_ v: Double?, _ u: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(v.map { Fmt.num($0) } ?? "–").font(.system(size: 52, weight: .light))
            Text(u).font(.title3).foregroundStyle(.white.opacity(0.7))
        }
    }

    /// El auto: lo del viaje (2026-10-30: lo de la batería pasó a su propio grupo)
    @ViewBuilder private func fichas(_ a: Manifiesto.Auto) -> some View {
        let n = { (id: String?) in casa.e(id)?.numero }
        ficha(a.exterior, "mdi:thermometer", n(a.exterior).map { "\(Fmt.num($0))°" }, "Exterior", .hogar("orange"))
        if a.tipo == "gasolina" {   // 2026-11-15: el Edge decía «kWh · cada 100 km» (unidad del Q6); el suyo es km/L del viaje
            ficha(a.velocidad, "mdi:speedometer", n(a.velocidad).map { "\(Fmt.num($0)) km/h" }, "Velocidad", .hogar("blue"))
            ficha(a.consumo, "mdi:gas-station-outline", n(a.consumo).map { "\(Fmt.num($0, 1)) km/L" }, "Consumo del viaje", .hogar("amber"))
        } else {
            ficha(a.consumo, "mdi:lightning-bolt-outline", n(a.consumo).map { "\(Fmt.num($0, 1)) kWh" }, "Cada 100 km", .hogar("amber"))
        }
        ficha(a.odometro, "mdi:counter", n(a.odometro).map { "\(Fmt.num($0)) km" }, "Odómetro", .hogar("blue"))
    }

    /// Batería (2026-10-30, pedido del dueño): salud (energía máx. contra la de entrega), energía, temperatura mín–máx y
    /// celdas menor–mayor del BMS, su diferencia y la de 12 V. Tocar = su gráfico
    @ViewBuilder private func bateria(_ a: Manifiesto.Auto) -> some View {
        let n = { (id: String?) in casa.e(id)?.numero }
        let rango = { (lo: Double?, hi: Double?, dec: Int, u: String) -> String? in
            guard let lo, let hi else { return (hi ?? lo).map { "\(Fmt.num($0, dec))\(u)" } }
            return "\(Fmt.num(lo, dec))–\(Fmt.num(hi, dec))\(u)"
        }
        let salud = n(a.salud)
        ficha(a.salud, "mdi:battery-heart-variant", salud.map { "\(Fmt.num($0, 1)) %" }, "Salud",
              salud.map { $0 >= 90 ? Color.hogar("green") : $0 >= 80 ? Color.hogar("amber") : Color.hogar("red") } ?? Color.hogar("green"))
        ficha(a.energia, "mdi:battery-high", n(a.energia).map { "\(Fmt.num($0, 1)) kWh" },
              n(a.maxima).map { "de \(Fmt.num($0, 1)) kWh" } ?? "Energía", .hogar("teal"))
        ficha(a.temp_bat_max ?? a.temp_bat_min, "mdi:thermometer-lines", rango(n(a.temp_bat_min), n(a.temp_bat_max), 1, "°"),
              "Temperatura", .hogar("orange"))
        ficha(a.celda_max ?? a.celda_min, "mdi:battery-outline", rango(n(a.celda_min), n(a.celda_max), 3, " V"), "Celdas",
              .hogar("blue"))
        ficha(a.celdas, "mdi:battery-sync-outline", n(a.celdas).map { "\(Fmt.num($0)) mV" }, "Diferencia celdas", .hogar("purple"))
        ficha(a.bat12, "mdi:car-battery", n(a.bat12).map { "\(Fmt.num($0)) %" },
              n(a.v12).map { "12 V · \(Fmt.num($0, 1)) V" } ?? "Batería 12 V", .hogar("green"))
    }

    private func ficha(_ id: String?, _ icono: String, _ valor: String?, _ etiqueta: String, _ color: Color) -> some View {
        Button { nav.entidad = id } label: { Ficha(icono: icono, valor: valor ?? "–", etiqueta: etiqueta, color: color) }
            .buttonStyle(.tocable)
    }
}

// MARK: mapa de recorridos

struct MapaRecorridos: View {
    @Environment(Casa.self) private var casa
    let entidad: String
    /// antes del 30-oct los viajes están en el tracker del Otto: se toman solo sus puntos anteriores al primero de `entidad`
    var anterior: String? = nil
    @State private var rango = 0
    @State private var tramos: [[CLLocationCoordinate2D]] = []
    @State private var posicion: MapCameraPosition = .automatic
    private let rangos: [(String, Double)] = [("Hoy", 0), ("Semana", 168), ("Mes", 720)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            EncabezadoTenido(icono: "mdi:map-outline", titulo: "Recorridos", subtitulo: "Por donde anduvo el auto", color: .hogar("blue"))
            SelectorVidrio(opciones: rangos.indices.map { ($0, rangos[$0].0) }, seleccion: $rango)
            Map(position: $posicion) {
                ForEach(tramos.indices, id: \.self) { i in
                    MapPolyline(coordinates: tramos[i]).stroke(.blue.opacity(0.25), lineWidth: 9)
                    MapPolyline(coordinates: tramos[i]).stroke(Color(red: 0.35, green: 0.69, blue: 1), lineWidth: 3)
                    if let p = tramos[i].first {
                        Annotation("", coordinate: p) { Circle().stroke(.blue, lineWidth: 2).fill(.black).frame(width: 9, height: 9) }
                    }
                }
                if let ahora {
                    Annotation("Audi Q6", coordinate: ahora) {
                        Image(systemName: "car.side.fill").font(.system(size: 15)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(.blue, in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 3)).shadow(radius: 4)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .environment(\.colorScheme, .dark)
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            HStack(spacing: 8) {
                FichaTenida(icono: "mdi:road-variant", valor: "\(Fmt.num(km, km < 10 ? 1 : 0)) km", etiqueta: "Recorridos", color: .hogar("purple"), ancha: true)
                FichaTenida(icono: "mdi:map-marker-path", valor: "\(viajes)", etiqueta: viajes == 1 ? "Viaje" : "Viajes", color: .hogar("blue"), ancha: true)
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task(id: rango) { await cargar() }
    }

    private var ahora: CLLocationCoordinate2D? {
        guard let e = casa.e(entidad), let la = e.num("latitude"), let lo = e.num("longitude") else { return nil }
        return CLLocationCoordinate2D(latitude: la, longitude: lo)
    }

    private var largos: [(tramo: [CLLocationCoordinate2D], km: Double)] {
        tramos.map { t in (t, zip(t, t.dropFirst()).reduce(0) { $0 + Self.km($1.0, $1.1) }) }.filter { $0.km >= 0.3 }
    }
    private var km: Double { largos.reduce(0) { $0 + $1.km } }
    private var viajes: Int { largos.count }

    static func km(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)) / 1000
    }

    private func cargar() async {
        var horas = rangos[rango].1
        if horas == 0 { horas = Date().timeIntervalSince(Calendar.current.startOfDay(for: Date())) / 3600 }
        let f = ISO8601DateFormatter()
        let ids = [entidad] + (anterior.map { [$0] } ?? [])
        let r = try? await casa.comando(["type": "history/history_during_period", "entity_ids": ids,
                                         "minimal_response": false, "no_attributes": false, "significant_changes_only": false,
                                         "start_time": f.string(from: Date().addingTimeInterval(-horas * 3600))])
        let tiempo = { (x: [String: Any]) in (x["lu"] as? Double) ?? (x["lc"] as? Double) ?? 0 }
        var filas = ((r as? [String: Any])?[entidad] as? [[String: Any]]) ?? []
        if let ant = anterior, let viejas = (r as? [String: Any])?[ant] as? [[String: Any]] {
            let desde = filas.first.map(tiempo) ?? .infinity
            filas = viejas.filter { tiempo($0) < desde } + filas
        }
        // un corte de > 15 min sin posición separa viajes; se ignoran puntos imprecisos (> 60 m)
        var res: [[CLLocationCoordinate2D]] = [], actual: [CLLocationCoordinate2D] = [], ultimo = 0.0
        var lat: Double?, lon: Double?, prec = 0.0
        for x in filas {
            if let a = x["a"] as? [String: Any] {
                if let v = a["latitude"] as? Double { lat = v }
                if let v = a["longitude"] as? Double { lon = v }
                if let v = a["gps_accuracy"] as? Double { prec = v } else if let v = a["gps_accuracy"] as? Int { prec = Double(v) }
            }
            let t = (x["lu"] as? Double) ?? (x["lc"] as? Double) ?? 0
            guard let la = lat, let lo = lon, prec <= 60 else { continue }
            if !actual.isEmpty, t - ultimo > 900 { res.append(actual); actual = [] }
            actual.append(CLLocationCoordinate2D(latitude: la, longitude: lo)); ultimo = t
        }
        if !actual.isEmpty { res.append(actual) }
        tramos = res
        let todos = res.flatMap { $0 } + (ahora.map { [$0] } ?? [])
        if todos.count > 1 {
            let r = MKPolyline(coordinates: todos, count: todos.count).boundingMapRect
            posicion = .rect(r.insetBy(dx: -r.width * 0.15 - 600, dy: -r.height * 0.15 - 600))
        } else if let p = todos.first {
            posicion = .region(MKCoordinateRegion(center: p, latitudinalMeters: 2500, longitudinalMeters: 2500))
        }
    }
}

// MARK: gráficos de carga y autonomía (historial en escalones: con el auto apagado no hay lecturas)

struct GraficoAuto: View {
    @Environment(Casa.self) private var casa
    let series: [(id: String?, nombre: String, unidad: String, color: Color)]
    @State private var rango = 0
    @State private var datos: [String: [Casa.Punto]] = [:]
    private let rangos: [(String, Double)] = [("Hoy", 24), ("Semana", 168), ("Mes", 720)]

    var body: some View {
        let gas = series.first?.1 == "Combustible"
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 14) {
                EncabezadoTenido(icono: "mdi:chart-line", titulo: gas ? "Combustible" : "Batería", subtitulo: "Nivel y autonomía",
                                 color: gas ? .hogar("orange") : .hogar("green"))
                SelectorVidrio(opciones: rangos.indices.map { ($0, rangos[$0].0) }, seleccion: $rango)
                ForEach(series.indices, id: \.self) { i in
                    let s = series[i]
                    let pts = datos[s.id ?? ""] ?? []
                    let tope = s.unidad == "%" ? 100.0 : max((pts.map(\.v).max() ?? 0) * 1.15, 50)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(s.nombre).font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            Text(Fmt.num(casa.e(s.id)?.numero)).font(.title2.bold()).monospacedDigit()
                            Text(s.unidad).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if pts.count < 2 {
                            Text("Sin datos en este período todavía").font(.caption).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 90)
                        } else {
                            Chart(pts) { p in
                                AreaMark(x: .value("t", p.t), yStart: .value("0", 0), yEnd: .value(s.nombre, p.v))
                                    .interpolationMethod(.stepEnd)
                                    .foregroundStyle(LinearGradient(colors: [s.color.opacity(0.35), s.color.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                                LineMark(x: .value("t", p.t), y: .value(s.nombre, p.v))
                                    .interpolationMethod(.stepEnd).foregroundStyle(s.color)
                                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            }
                            .chartYScale(domain: 0...tope)
                            .chartYAxis {
                                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.secondary.opacity(0.2))
                                    AxisValueLabel().foregroundStyle(Color.secondary)
                                }
                            }
                            .chartXAxis {
                                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                                    AxisValueLabel().foregroundStyle(Color.secondary)
                                }
                            }
                            .frame(height: 110)
                        }
                    }
                }
            }
        }
        .task(id: rango) { await cargar() }
    }

    private func cargar() async {
        let f = ISO8601DateFormatter(), ids = series.compactMap(\.id)
        let r = try? await casa.comando(["type": "history/history_during_period", "entity_ids": ids, "minimal_response": true,
                                         "no_attributes": true, "significant_changes_only": false,
                                         "start_time": f.string(from: Date().addingTimeInterval(-rangos[rango].1 * 3600))])
        var d: [String: [Casa.Punto]] = [:]
        for id in ids {
            var pts = (((r as? [String: Any])?[id] as? [[String: Any]]) ?? []).compactMap { x -> Casa.Punto? in
                guard let v = Double(x["s"] as? String ?? "") else { return nil }
                return Casa.Punto(t: Date(timeIntervalSince1970: (x["lu"] as? Double) ?? (x["lc"] as? Double) ?? 0), v: v)
            }
            if let v = casa.e(id)?.numero { pts.append(Casa.Punto(t: Date(), v: v)) }
            d[id] = Casa.reducir(pts)
        }
        datos = d
    }
}

// MARK: editor del grupo «Batería»: activar/desactivar y ordenar (arrastrar)

struct EditarBateria: View {
    let catalogo: [Manifiesto.FichaBateria]
    var secciones: [Manifiesto.SeccionAuto]? = nil
    @Binding var elegidasRaw: String
    var bloques: [BloqueAuto] = []
    @Binding var bloquesRaw: String
    @State private var ordenBloques: [BloqueAuto] = []
    @State private var ocultos: Set<String> = []
    @Environment(\.dismiss) private var cerrar

    init(catalogo: [Manifiesto.FichaBateria], secciones: [Manifiesto.SeccionAuto]? = nil, elegidasRaw: Binding<String>,
         bloques: [BloqueAuto] = [], bloquesRaw: Binding<String> = .constant("")) {
        self.catalogo = catalogo; self.secciones = secciones; self._elegidasRaw = elegidasRaw
        self.bloques = bloques; self._bloquesRaw = bloquesRaw
    }
    @State private var orden: [Manifiesto.FichaBateria] = []
    @State private var activas: Set<String> = []

    static func elegidas(_ cat: [Manifiesto.FichaBateria], _ raw: String) -> [Manifiesto.FichaBateria] {
        let claves = raw.split(separator: ",").map(String.init)
        if claves.isEmpty { return cat.filter { $0.defecto ?? false } }
        let porClave = Dictionary(cat.map { ($0.clave, $0) }, uniquingKeysWith: { a, _ in a })
        return claves.compactMap { porClave[$0] }
    }

    private func interruptor(_ f: Manifiesto.FichaBateria, _ nombre: String) -> some View {
        Toggle(isOn: Binding(get: { activas.contains(f.clave) },
                             set: { if $0 { activas.insert(f.clave) } else { activas.remove(f.clave) } })) {
            Label { Text(nombre) } icon: { Icono(nombre: f.icono, tam: 18).foregroundStyle(Color.hogar(f.color)) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !ordenBloques.isEmpty {
                    // v0.22 (pedido del dueño): mover u ocultar secciones enteras, incluidos Recorridos y el gráfico
                    Section {
                        ForEach(ordenBloques) { b in
                            Toggle(isOn: Binding(get: { !ocultos.contains(b.id) },
                                                 set: { if $0 { ocultos.remove(b.id) } else { ocultos.insert(b.id) } })) {
                                Label { Text(b.titulo) } icon: { Icono(nombre: b.icono, tam: 18).foregroundStyle(.secondary) }
                            }
                        }
                        .onMove { ordenBloques.move(fromOffsets: $0, toOffset: $1) }
                    } header: { Text("Secciones") }
                }
                if let secciones {
                    // v0.21: una sección por grupo de la pantalla; se ordena dentro de cada una
                    ForEach(secciones) { s in
                        let sub = orden.filter { ($0.seccion ?? "hv") == s.id }
                        if !sub.isEmpty {
                            Section(s.titulo) {
                                ForEach(sub) { f in interruptor(f, f.fila ?? f.etiqueta) }
                                    .onMove { desde, hasta in
                                        var nuevo = sub
                                        nuevo.move(fromOffsets: desde, toOffset: hasta)
                                        var it = nuevo.makeIterator()
                                        orden = orden.map { ($0.seccion ?? "hv") == s.id ? (it.next() ?? $0) : $0 }
                                    }
                            }
                        }
                    }
                    Section { EmptyView() } footer: { NotaInfo(texto: "Arrastra para cambiar el orden dentro de cada sección. Se guarda en este iPhone.") }
                } else {
                    Section {
                        ForEach(orden) { f in interruptor(f, f.etiqueta) }
                            .onMove { orden.move(fromOffsets: $0, toOffset: $1) }
                    } footer: {
                        NotaInfo(texto: "Arrastra para cambiar el orden. Se guarda en este iPhone.")
                    }
                }
                Section {
                    Button("Restablecer") {
                        let def = catalogo.filter { $0.defecto ?? false }
                        orden = def + catalogo.filter { !($0.defecto ?? false) }
                        activas = Set(def.map(\.clave))
                        ordenBloques = bloques
                        ocultos = []
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(secciones == nil ? "Batería" : "Datos del auto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        elegidasRaw = orden.filter { activas.contains($0.clave) }.map(\.clave).joined(separator: ",")
                        if !ordenBloques.isEmpty {
                            bloquesRaw = ordenBloques.map { (ocultos.contains($0.id) ? "-" : "") + $0.id }.joined(separator: ",")
                        }
                        cerrar()
                    }.bold()
                }
            }
        }
        .onAppear {
            let ya = Self.elegidas(catalogo, elegidasRaw)
            orden = ya + catalogo.filter { f in !ya.contains { $0.clave == f.clave } }
            activas = Set(ya.map(\.clave))
            let ef = BloqueAuto.efectivos(bloques, bloquesRaw)
            ordenBloques = ef.map(\.0)
            ocultos = Set(ef.filter { !$0.1 }.map(\.0.id))
        }
    }
}

/// Bloques de la pantalla del Auto (v0.22): las secciones del manifiesto más Recorridos (mapa), el gráfico de carga y
/// el Wallbox. El orden y lo oculto se guardan en este iPhone (`auto.bloques`); lo nuevo aparece visible al final.
struct BloqueAuto: Identifiable, Hashable {
    let id, titulo, icono: String
    static let recorridos = "recorridos", grafico = "grafico", wallbox = "wallbox", cargas = "cargas"

    static func todos(_ secs: [Manifiesto.SeccionAuto], wallbox hayWallbox: Bool, cargas hayCargas: Bool = false) -> [BloqueAuto] {
        var r: [BloqueAuto] = []
        for s in secs {
            r.append(BloqueAuto(id: s.id, titulo: s.titulo, icono: s.icono))
            if s.id == "viaje" { r.append(BloqueAuto(id: recorridos, titulo: "Recorridos", icono: "mdi:map-outline")) }
        }
        if !r.contains(where: { $0.id == recorridos }) { r.insert(BloqueAuto(id: recorridos, titulo: "Recorridos", icono: "mdi:map-outline"), at: 0) }
        r.append(BloqueAuto(id: grafico, titulo: "Carga y autonomía", icono: "mdi:chart-line"))
        if hayWallbox { r.append(BloqueAuto(id: wallbox, titulo: "Wallbox", icono: "mdi:ev-station")) }
        if hayCargas { r.append(BloqueAuto(id: cargas, titulo: "Cargas", icono: "mdi:ev-plug-ccs2")) }
        return r
    }

    static func efectivos(_ todos: [BloqueAuto], _ raw: String) -> [(BloqueAuto, Bool)] {
        let porId = Dictionary(todos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var vistos = Set<String>(), r: [(BloqueAuto, Bool)] = []
        for t in raw.split(separator: ",").map(String.init) {
            let oculto = t.hasPrefix("-"), id = oculto ? String(t.dropFirst()) : t
            if let b = porId[id], vistos.insert(id).inserted { r.append((b, !oculto)) }
        }
        return r + todos.filter { !vistos.contains($0.id) }.map { ($0, true) }
    }

    static func visibles(_ todos: [BloqueAuto], _ raw: String) -> [BloqueAuto] {
        efectivos(todos, raw).filter(\.1).map(\.0)
    }
}


// MARK: alerta de nivel bajo (2026-11-13, pedido del dueño)

/// Mensaje persistente arriba del Inicio: bencina baja (Edge) / batería baja (Q6). Se queda hasta que se toque «Descartar» o
/// hasta que el adaptador lea que el nivel volvió a subir (sobre `rearmar` %: cargó o llenó el tanque). Un aviso descartado
/// vuelve a aparecer solo después de haber subido y vuelto a bajar. Los umbrales vienen del manifiesto (`auto.alerta`).
struct AlertasAuto: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @AppStorage("auto.alertas.descartadas") private var descartadas = ""

    private func nivel(_ a: Manifiesto.Auto) -> Double? { casa.e(a.carga)?.numero }
    /// lo que se compara con el umbral: el % o, si la alerta va por autonomía (Edge, 1.5.4: la reserva del auto), los km
    private func valor(_ a: Manifiesto.Auto) -> Double? { a.alerta?.porKm == true ? casa.e(a.autonomia)?.numero : nivel(a) }
    private var niveles: [Double?] { casa.autos.map(valor) }
    private var ids: Set<String> { Set(descartadas.split(separator: ",").map(String.init)) }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(casa.autos, id: \.nombre) { a in
                if let id = a.id, let al = a.alerta, let x = valor(a), let n = nivel(a), x < al.umbralBajo, !ids.contains(id) { fila(a, id, al, n, x) }
            }
        }
        .onChange(of: niveles) { _, _ in rearmar(); sincronizar() }
        .onAppear { rearmar(); sincronizar() }
    }

    /// La misma alerta en la pantalla de bloqueo (Live Activity «Nivel bajo»)
    private func sincronizar() {
        let l = casa.autos.map { (a: $0, nivel: nivel($0), km: casa.e($0.autonomia)?.numero, descartada: ids.contains($0.id ?? "")) }
        Task { await EnVivo.shared.sincronizarNivel(l) }
    }

    /// El nivel volvió a subir: el próximo descenso avisa de nuevo
    private func rearmar() {
        var d = ids
        for a in casa.autos {
            if let id = a.id, let al = a.alerta, let x = valor(a), x >= al.umbralRearmar { d.remove(id) }
        }
        let nuevo = d.sorted().joined(separator: ",")
        if nuevo != descartadas { descartadas = nuevo }
    }

    private func fila(_ a: Manifiesto.Auto, _ id: String, _ al: Manifiesto.AlertaNivel, _ n: Double, _ x: Double) -> some View {
        let gas = a.tipo == "gasolina"
        let critico = x < al.umbralBajo / 2
        let color: Color = critico ? .red : .orange
        let km = casa.e(a.autonomia)?.numero
        return HStack(spacing: 12) {
            Image(systemName: gas ? "fuelpump.fill" : "battery.25percent")
                .font(.title2).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(al.titulo) · \(a.corto ?? a.nombre)").font(.subheadline.weight(.semibold))
                Text("\(Fmt.num(n)) %" + (km.map { " · ~\(Fmt.num($0)) km" } ?? "") + (gas ? " de combustible" : " de batería"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Descartar") {
                descartadas = (ids.union([id])).sorted().joined(separator: ",")
                Task { await EnVivo.shared.descartarNivel(id) }   // también la quita de la pantalla de bloqueo
            }
                .font(.subheadline.weight(.semibold)).botonVidrio().tint(color)
        }
        .padding(12)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(color.opacity(0.35), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { casa.autoSel = id; nav.ruta.append(.nativa("auto")) }
    }
}


/// Óvalo de Ford (2026-11-13): el logo del Edge, de la misma altura de recuadro que `LogoAudi` para que las tarjetas de los dos
/// autos se alineen, y **monocromo** como los anillos del Audi (toma el color del texto donde se use: gris en el Inicio, blanco
/// en la cabecera). Dibujado (no es el archivo oficial): óvalo con doble filo y «Ford» en cursiva.
struct LogoFord: View {
    var tam: CGFloat = 20

    var body: some View {
        let h = tam * 0.72, w = h * 2.5
        ZStack {
            Ellipse().stroke(lineWidth: max(1, h * 0.07))
            Ellipse().stroke(lineWidth: max(0.5, h * 0.03)).padding(h * 0.1)
            Text("Ford").font(.custom("SnellRoundhand-Bold", size: h * 0.62)).offset(y: -h * 0.03)
        }
        .frame(width: w, height: h)
        .frame(height: tam)
    }
}


/// Nombre del auto en negrita, sin logo (2026-11-14, pedido del dueño): «Q6 e-tron» y «Ford Edge» + «ST» en rojo.
struct NombreAuto: View {
    let a: Manifiesto.Auto
    let fuente: Font
    var body: some View {
        Group {
            if a.tipo == "gasolina" { Text("Ford Edge ") + Text("ST").foregroundColor(.red) }
            else { Text("Q6 e-tron") }
        }
        .font(fuente.bold())
    }
}
