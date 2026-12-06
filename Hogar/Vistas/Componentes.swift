import SwiftUI

// MARK: íconos Material Design (los mismos de HA: mdi:nombre → glifo de la fuente)

enum MDI {
    private static let mapa: [String: String] = {
        guard let url = Bundle.main.url(forResource: "mdi", withExtension: "json"),
              let d = try? Data(contentsOf: url),
              let m = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return [:] }
        return m
    }()

    static func glifo(_ nombre: String) -> String? {
        let n = nombre.hasPrefix("mdi:") ? String(nombre.dropFirst(4)) : nombre
        guard let hex = mapa[n], let v = UInt32(hex, radix: 16), let u = Unicode.Scalar(v) else { return nil }
        return String(Character(u))
    }
}

struct Icono: View {
    let nombre: String
    var tam: CGFloat = 20
    /// íconos MDI que se dibujan con un SF Symbol
    static let sf = ["mdi:air-conditioner": "air.conditioner.horizontal"]

    var body: some View {
        if nombre == AnillosAudi.nombre {
            LogoAudi(tam: tam)
        } else if let sf = Self.sf[nombre] {
            // 2026-11-07 (pedido del dueño): el A/C es un split de muro, no el ventilador «A/C» de MDI
            Image(systemName: sf).font(.system(size: tam * 0.82, weight: .medium)).frame(width: tam * 1.15, height: tam)
        } else if let g = MDI.glifo(nombre) {
            Text(g).font(.custom("Material Design Icons", size: tam))
        } else {
            Image(systemName: "circle.dashed").font(.system(size: tam * 0.8))
        }
    }
}

// MARK: colores (nombres de mushroom/Hogar o #hex)

extension Color {
    static func hogar(_ nombre: String?) -> Color {
        guard let n = nombre?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return .secondary }
        if n.hasPrefix("#"), n.count == 7, let v = UInt32(n.dropFirst(), radix: 16) {
            return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
        }
        switch n {
        case "green": return Color(red: 0.19, green: 0.82, blue: 0.35)
        case "red": return Color(red: 1, green: 0.27, blue: 0.23)
        case "amber", "yellow": return Color(red: 1, green: 0.70, blue: 0)
        case "orange": return Color(red: 1, green: 0.62, blue: 0.04)
        case "blue": return Color(red: 0.04, green: 0.52, blue: 1)
        case "purple": return Color(red: 0.75, green: 0.35, blue: 0.95)
        case "teal", "cyan": return Color(red: 0.19, green: 0.69, blue: 0.78)
        case "indigo": return Color(red: 0.37, green: 0.36, blue: 0.90)
        case "pink": return Color(red: 1, green: 0.22, blue: 0.37)
        case "grey", "gray", "disabled": return .gray
        case "ventilacion": return Climatizacion.ventilacion
        case "frio": return Climatizacion.frio
        case "calor": return Climatizacion.calor
        default: return .secondary
        }
    }
}

extension Color {
    /// Color de un ícono de encabezado (1.7.0, un solo lenguaje en toda la app): el tema del ícono decide el tinte, siempre el
    /// mismo para el mismo tema (energía ámbar, temperatura naranjo, agua turquesa, salud verde, seguridad rojo…)
    static func deIcono(_ icono: String?) -> Color {
        guard let i = icono?.lowercased(), !i.isEmpty else { return .hogar("blue") }
        let reglas: [(String, String)] = [
            ("alarm|shield-alert|lock|smoke|fire-alert|alert|bell|cctv|camera|security", "red"),
            ("lightning|bolt|flash|power|plug|ev-|wallbox|meter|currency|cash|transmission|solar", "amber"),
            ("thermo|fire|radiator|heat|weather|sun|snowflake|air-condition|hvac", "orange"),
            ("water|humid|drop|wave|pipe|shower|faucet", "teal"),
            ("battery|heart|leaf|check|shield-check|sprout|recycle|eco", "green"),
            ("lightbulb|lamp|light|ceiling|led|chandelier", "yellow"),
            ("music|speaker|sonos|television|tv|play|cast|radio", "purple"),
            ("server|docker|nas|harddisk|memory|cpu|chip|network|router|wifi|lan|ethernet|cloud|database|chart|gauge", "indigo"),
        ]
        for (patron, c) in reglas where i.range(of: patron, options: .regularExpression) != nil { return .hogar(c) }
        return .hogar("blue")
    }
}

/// Paleta semántica de climatización (2026-10-28, pedido del dueño, en toda la app): ventilación (extractores y
/// purificadores) verde, refrigeración azul, calefacción roja; apagado o en reposo, el gris neutro.
enum Climatizacion {
    static let ventilacion = Color(red: 0.204, green: 0.780, blue: 0.349)   // #34C759
    static let frio = Color(red: 0, green: 0.478, blue: 1)                  // #007AFF
    static let calor = Color(red: 1, green: 0.231, blue: 0.188)             // #FF3B30
    /// equipos que calientan (manifiesto `calor`, 2026-12-06: espejo antiempañante del baño): rojos al estar prendidos
    nonisolated(unsafe) static var calefactores: Set<String> = []

    /// Un termostato pide calor: hvac_action heating/preheating o, si no lo informa (Tado X por Matter en Marbella), modo heat
    /// con la pieza bajo la consigna (2026-11-21: antes bastaba el modo heat y todo el invierno salía «calentando»).
    static func pideCalor(_ e: Entidad?) -> Bool {
        guard let e else { return false }
        let act = e.texto("hvac_action") ?? ""
        if !act.isEmpty { return act == "heating" || act == "preheating" }
        guard e.estado == "heat", let t = e.num("current_temperature"), let c = e.num("temperature") else { return false }
        return t < c
    }

    /// Color de un equipo de clima o ventilación según lo que hace ahora; nil si la entidad no es de clima.
    static func color(_ e: Entidad?) -> Color? {
        guard let e else { return nil }
        if calefactores.contains(e.id) { return e.encendido ? calor : .secondary }
        switch e.dominio {
        case "fan": return e.encendido ? ventilacion : .secondary
        case "climate":
            switch e.texto("hvac_action") ?? "" {
            case "cooling", "drying": return frio
            case "heating", "preheating": return calor
            case "fan": return ventilacion
            case "idle", "off": return .secondary
            default: break
            }
            switch e.estado {
            case "cool", "dry": return frio
            case "heat": return pideCalor(e) ? calor : .secondary
            case "fan_only": return ventilacion
            case "off", "unavailable", "unknown": return .secondary
            default: return frio   // auto / heat_cool sin hvac_action: el A/C de la casa enfría casi siempre
            }
        default: return nil
        }
    }
}

// MARK: formato es-CL

enum Fmt {
    /// «16:29» siempre en 24 h (el formato del sistema puede ser de 12 h: el reloj del panel decía «04:29»)
    static func hora24(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
    private static func f(_ d: Int) -> NumberFormatter {
        let n = NumberFormatter()
        n.locale = Locale(identifier: "es_CL")
        n.numberStyle = .decimal
        n.minimumFractionDigits = d
        n.maximumFractionDigits = d
        return n
    }
    private static let f0 = f(0), f1 = f(1), f2 = f(2)

    static func num(_ v: Double?, _ dec: Int = 0) -> String {
        guard let v else { return "–" }
        return (dec == 0 ? f0 : dec == 1 ? f1 : f2).string(from: NSNumber(value: v)) ?? "–"
    }
    static func watts(_ w: Double?) -> String {
        guard let w else { return "–" }
        return w >= 1000 ? "\(num(w / 1000, 1)) kW" : "\(num(w)) W"
    }
    static func kwh(_ v: Double?) -> String {
        guard let v else { return "–" }
        return "\(num(v, v < 10 ? 2 : 1)) kWh"
    }
    static func pesos(_ v: Double?) -> String { v.map { "$\(num($0))" } ?? "–" }
    static func grados(_ v: Double?) -> String { v.map { "\(num($0, 1))°" } ?? "–" }

    /// «hace 5 min», «hace 2 h», «hace 3 d»
    static func hace(_ d: Date) -> String {
        let s = Int(Date().timeIntervalSince(d))
        if s < 60 { return "recién" }
        if s < 3600 { return "hace \(s / 60) min" }
        if s < 86400 { return "hace \(s / 3600) h" }
        return "hace \(s / 86400) d"
    }
}

// MARK: piezas visuales

/// 0.80 (2026-11-19, aprobado por el dueño: «toda la app con un look and feel consistente»): las medidas de la FILA, la
/// pieza base de toda la app. Si algo no es un chip ni una tarjeta de contenido (gráfico, cámara, lista, controles), es una fila:
/// tarjeta de radio 18 con margen 12 × 10, círculo de ícono de 34 (glifo de 20) a la izquierda y dos líneas al lado —
/// equipo: nombre / estado (el ícono es el ⏻) · dato: cifra / nombre—; 2 por fila en el iPhone, la impar a todo el ancho.
/// La pared usa la misma anatomía ×1,3. Cambiar aquí cambia toda la app.
enum FilaMedidas {
    /// 1.0.5 (QA del dueño en el iPad: «las vistas tienden a no usar toda la pantalla»): en la pared todo el lenguaje ×1,2
    /// (junto con la letra un paso más grande, `.dynamicTypeSize` en RaizPared); en el iPhone, ×1
    static let k: CGFloat = Pared.activo ? 1.2 : 1
    static let radio: CGFloat = 18 * k
    static let margenH: CGFloat = 12 * k
    static let margenV: CGFloat = 10 * k
    static let icono: CGFloat = 34 * k
    static let glifo: CGFloat = 20 * k
    /// alto mínimo del contenido (con el margen: 56)
    static let contenido: CGFloat = 36 * k
    static let espacio: CGFloat = 10 * k
    /// Casa de la pared: las piezas ×1,3 sobre la fila del iPhone (ya incluye `k`)
    static let pared: CGFloat = 1.3 / k
}

/// Círculo del ícono de la fila (34, fondo con el color al 15 %)
struct CirculoFila: View {
    let icono: String
    var color: Color
    var activo = true
    var escala: CGFloat = 1
    var body: some View {
        Icono(nombre: icono, tam: FilaMedidas.glifo * escala)
            .foregroundStyle(activo ? color : .secondary)
            .frame(width: FilaMedidas.icono * escala, height: FilaMedidas.icono * escala)
            .background((activo ? color : .gray).opacity(activo ? 0.15 : 0.10), in: Circle())
    }
}

struct Tarjeta<C: View>: View {
    var padding: CGFloat = 14
    /// margen vertical distinto del horizontal (la fila: 12 × 10)
    var vertical: CGFloat? = nil
    /// equipos (luz, interruptor, medidor…): nil = tarjeta normal; true = encendido (fondo teñido con su color);
    /// false = apagado (gris más claro y un borde fino). 2026-10-26, pedido del dueño: más contraste encendido/apagado
    var encendido: Bool? = nil
    var tinte: Color = .hogar("amber")
    /// siempre encendido en reposo (2026-11-14, pedido del dueño): la tarjeta lleva su color, tenue; activo = el mismo color, fuerte
    var suave = false
    /// 1.7.0: ficha de dato (no equipo) teñida con el color de su dato, como las fichas aprobadas de Clima/Auto
    var dato = false
    @ViewBuilder let contenido: C
    @Environment(\.agrupada) private var agrupada
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("liquidGlass") private var liquidGlass = true

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous)

        if liquidGlass {
            let strokeGradient = LinearGradient(
                stops: [
                    .init(color: .white.opacity(colorScheme == .dark ? 0.30 : 0.65), location: 0),
                    .init(color: .white.opacity(colorScheme == .dark ? 0.08 : 0.20), location: 0.35),
                    .init(color: .clear, location: 0.65),
                    .init(color: (encendido == true ? tinte : .white).opacity(colorScheme == .dark ? 0.22 : 0.35), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Vidrio barato (2026-11-11): relleno translúcido plano + borde de luz. Sin `.ultraThinMaterial` (re-desenfoca el
            // fondo en cada cuadro del scroll, uno por tile) ni `.shadow` con blur.
            let oscuro = colorScheme == .dark
            // tenue (siempre encendido en reposo) vs fuerte (trabajando): la diferencia tiene que verse a simple vista (2026-11-14)
            let base: Color = dato ? tinte.opacity(oscuro ? 0.14 : 0.10)
                : encendido == true ? tinte.opacity(suave ? (oscuro ? 0.11 : 0.07) : (oscuro ? 0.30 : 0.20))
                : encendido == false ? Color.fondoApagado.opacity(oscuro ? 0.6 : 0.8)
                : (oscuro ? Color.white.opacity(0.07) : Color.white.opacity(0.72))
            contenido
                .padding(.horizontal, padding).padding(.vertical, vertical ?? padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(base, in: forma)
                .overlay { forma.stroke(strokeGradient, lineWidth: 0.75) }
        } else {
            // dentro de un grupo del Inicio (fondo secondarySystemGrouped) las tarjetas van un tono más arriba para distinguirse
            let neutro = agrupada ? AnyShapeStyle(Color(uiColor: .tertiarySystemGroupedBackground)) : AnyShapeStyle(.background.secondary)
            contenido
                .padding(.horizontal, padding).padding(.vertical, vertical ?? padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(dato ? AnyShapeStyle(tinte.opacity(0.12)) : encendido == true ? AnyShapeStyle(tinte.opacity(suave ? 0.08 : 0.24))
                            : encendido == false ? (agrupada ? neutro : AnyShapeStyle(Color.fondoApagado)) : neutro, in: forma)
                .overlay { if encendido == false { forma.stroke(Color.primary.opacity(0.06), lineWidth: 0.5) } }
        }
    }
}

extension Color {
    /// fondo de un equipo apagado: gris más claro que el de las tarjetas (`secondarySystemBackground`)
    static let fondoApagado = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.10, alpha: 1)
                                                                             : UIColor(white: 0.985, alpha: 1) })
}

/// Ficha baja (2026-11-11, sección Wallbox: «achica los tiles»): ícono a la izquierda y, al lado, valor y etiqueta.
struct FichaCompacta: View {
    let icono: String
    let valor: String
    let etiqueta: String
    var color: Color = .accentColor

    var body: some View {
        Tarjeta(padding: 8, tinte: color, dato: true) {
            HStack(spacing: 8) {
                Icono(nombre: icono, tam: 15)
                    .foregroundStyle(color)
                    .frame(width: 28, height: 28)
                    .background(color.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(valor).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Text(etiqueta).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .leading)
        }
    }
}

/// Ficha estilo Homey: ícono en círculo de color, valor y etiqueta.
struct Ficha: View {
    @Environment(\.fichaFila) private var fila
    let icono: String
    let valor: String
    let etiqueta: String
    var color: Color = .accentColor
    var activa = true
    /// tocar el ícono = esta acción (encender/apagar, play/pausa); el resto de la ficha sigue con el botón que la envuelve
    var alIcono: (() -> Void)?
    /// equipos: fondo de encendido / apagado (ver Tarjeta)
    var equipo = false
    var insignia: (icono: String, color: Color)? = nil
    /// siempre encendido y sin hacer nada ahora (compresor apagado, Sonos en espera…): ícono con su color suave y tarjeta neutra; activo = tarjeta teñida
    var reposo = false

    var body: some View {
        if fila { horizontal } else { cuadrada }
    }

    /// 0.78 (FichaFila): ícono a la izquierda, la cifra grande y el nombre chico; la insignia a la derecha
    private var horizontal: some View {
        Tarjeta(padding: FilaMedidas.margenH, vertical: FilaMedidas.margenV, encendido: equipo ? (reposo ? true : activa) : nil,
                tinte: equipo || activa ? color : .gray, suave: reposo, dato: !equipo) {
            HStack(spacing: FilaMedidas.espacio) {
                if let alIcono { Button(action: alIcono) { circulo }.buttonStyle(.tocable) } else { circulo }
                VStack(alignment: .leading, spacing: 1) {
                    if valor.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(etiqueta).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    } else {
                        Text(valor).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        Text(etiqueta).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.78)
                    }
                }
                Spacer(minLength: 0)
                if let ins = insignia {
                    Icono(nombre: ins.icono, tam: 13).foregroundStyle(ins.color)
                        .padding(2).background(ins.color.opacity(0.16), in: Circle())
                }
            }
            .frame(maxWidth: .infinity, minHeight: FilaMedidas.contenido, alignment: .leading)
        }
    }

    private var cuadrada: some View {
        Tarjeta(padding: 12, encendido: equipo ? (reposo ? true : activa) : nil, tinte: equipo || activa ? color : .gray, suave: reposo, dato: !equipo) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    if let alIcono {
                        Button(action: alIcono) { circulo }.buttonStyle(.tocable)
                    } else {
                        circulo
                    }
                    if let ins = insignia {
                        Spacer()
                        Icono(nombre: ins.icono, tam: 13)
                            .foregroundStyle(ins.color)
                            .padding(2)
                            .background(ins.color.opacity(0.16), in: Circle())
                    }
                }
                if valor.trimmingCharacters(in: .whitespaces).isEmpty {
                    // sin «Encendido/Apagado» (2026-10-26): solo el nombre, con el peso del valor
                    Text(etiqueta).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                } else {
                    Text(valor).font(.headline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    // 2026-11-12: «Ventana abie…» / «1 reproducie…» cortados: la etiqueta se reduce un poco antes de truncar
                    Text(etiqueta).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.78).truncationMode(.tail)
                }
            }
            // alto fijo (2026-10-28, pedido del dueño): toda ficha mide lo mismo, con o sin subtítulo → grilla simétrica
            .frame(maxWidth: .infinity, minHeight: Self.alto, maxHeight: Self.alto, alignment: .topLeading)
        }
    }

    static let alto: CGFloat = 90

    private var circulo: some View {
        Icono(nombre: icono, tam: FilaMedidas.glifo)
            .foregroundStyle(activa ? color : (reposo ? color.opacity(0.85) : .secondary))
            .frame(width: fila ? FilaMedidas.icono : 36, height: fila ? FilaMedidas.icono : 36)
            .background(activa ? color.opacity(0.16) : (reposo ? color.opacity(0.14) : Color.gray.opacity(0.08)), in: Circle())
    }
}

/// Consumo de un equipo funcionando en un círculo chico (2026-10-26, pedido del dueño: fuera del texto, simétrico al
/// botón de encendido del web): «8W», «120W», «1,2k». Nada si está apagado o sin medidor.
struct CirculoConsumo: View {
    @Environment(Casa.self) private var casa
    let entidad: String

    var body: some View {
        if let w = casa.consumoW(entidad) {
            Text(w >= 1000 ? "\(Fmt.num(w / 1000, 1))k" : "\(Int(w.rounded()))W")
                .font(.system(size: 7, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(Color(red: 0.78, green: 0.42, blue: 0))
                .frame(width: 21, height: 21)
                .background(Color.hogar("orange").opacity(0.18), in: Circle())
                .padding(6)
                .allowsHitTesting(false)
        }
    }
}

struct Seccion<C: View>: View {
    let titulo: String
    var icono: String?
    @ViewBuilder let contenido: C
    @Environment(\.seccionEnGrupo) private var enGrupo
    var body: some View {
        let v = VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let icono {
                    let c = Color.deIcono(icono)
                    Icono(nombre: icono, tam: 16).foregroundStyle(c).frame(width: 32, height: 32).background(c.opacity(0.16), in: Circle())
                }
                Text(titulo).font(enGrupo ? .title3.bold() : .title3.weight(.semibold))
            }
            .padding(.horizontal, 4)
            contenido
        }
        if enGrupo { v.grupo() } else { v }
    }
}

/// Bloques del Inicio como grupos (2026-10-28, pedido del dueño: «un continuo plano de tiles»): cada sección en una
/// tarjeta contenedora `secondarySystemGroupedBackground` sobre el fondo `systemGroupedBackground`, esquinas de 16.
/// `agrupada`: lo de adentro está en un grupo (tono de las tarjetas). `seccionEnGrupo`: la próxima `Seccion` se dibuja
/// como grupo (Favoritos, Flujos); la de adentro de un grupo ya no (sin contenedores anidados).
struct AgrupadaKey: EnvironmentKey { static let defaultValue = false }
struct SeccionEnGrupoKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var agrupada: Bool {
        get { self[AgrupadaKey.self] }
        set { self[AgrupadaKey.self] = newValue }
    }
    var seccionEnGrupo: Bool {
        get { self[SeccionEnGrupoKey.self] }
        set { self[SeccionEnGrupoKey.self] = newValue }
    }
}

struct Agrupado: ViewModifier {
    var activo = true
    /// grupo en falla (2026-12-02: humedad con el deshumidificador sin conexión): fondo teñido y borde rojos
    var alerta = false
    func body(content: Content) -> some View {
        if activo {
            content
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .background(alerta ? Color.red.opacity(0.16) : .clear)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(alerta ? Color.red.opacity(0.7) : .clear, lineWidth: 1.5))
        } else {
            content
        }
    }
}

extension View {
    /// Grupo del Inicio: el contenedor y, para lo de adentro, las tarjetas en el tono del grupo.
    func grupo(alerta: Bool = false) -> some View {
        environment(\.agrupada, true).environment(\.seccionEnGrupo, false).modifier(Agrupado(alerta: alerta))
    }
}

/// Barra horizontal 0–tope con etiqueta y valor (Homelab, distribución).
struct BarraValor: View {
    let nombre: String
    let texto: String
    let fraccion: Double
    var color: Color = .accentColor
    var icono: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                if let icono { Icono(nombre: icono, tam: 16).foregroundStyle(color).frame(width: 20) }
                Text(nombre).font(.subheadline).lineLimit(1)
                Spacer()
                Text(texto).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.16))
                    Capsule().fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, g.size.width * min(1, max(0, fraccion))))
                }
            }
            .frame(height: 8)
            .animation(.easeOut(duration: 0.4), value: fraccion)
        }
    }
}

struct EstadoConexion: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        switch casa.fase {
        case .conectada:
            EmptyView()
        case .error(let m):
            Label(m, systemImage: "wifi.exclamationmark").font(.footnote).foregroundStyle(.orange)
                .frame(maxWidth: .infinity).padding(8).background(.orange.opacity(0.12), in: Capsule())
        default:
            ProgressView().frame(maxWidth: .infinity).padding(8)
        }
    }
}


// MARK: botones tocables en toda su superficie

/// Botón «plano» que responde en toda su superficie (2026-11-15, pedido del dueño: «el tile completo clickeable en toda la
/// aplicación; hoy solo responde sobre el texto»). `.plain` solo recibe toques donde hay algo dibujado (texto, ícono): los
/// huecos de un `Spacer` y los márgenes no respondían. Se usa en lugar de `.plain` en toda la app.
struct Tocable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Cuerpo(configuration: configuration)
    }

    private struct Cuerpo: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var habilitado

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .opacity(!habilitado ? 0.45 : configuration.isPressed ? 0.7 : 1)
        }
    }
}

extension ButtonStyle where Self == Tocable {
    static var tocable: Tocable { Tocable() }
}


extension View {
    /// Hoja con fondo sólido (2026-11-16, pedido del dueño: «con fondo gris no se ve un carajo»): en iOS 26 la hoja a media
    /// altura es de vidrio y `presentationBackground` no lo reemplaza; un fondo opaco detrás del contenido sí lo tapa
    func hojaOpaca() -> some View {
        self.background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .presentationBackground(Color(uiColor: .systemGroupedBackground))
    }
}

// MARK: línea de diseño de las secciones principales (0.82, 2026-11-19, QA con el dueño)

/// Encabezado de sección de toda la app (1.0.2): ícono gris 17 + título; a la derecha, opcional, un selector chico o un
/// resumen. Lo usan las secciones nativas (Auto…); las del modelo usan `Encabezado` con las mismas medidas.
struct EncabezadoSeccion<Derecha: View>: View {
    let titulo: String
    var icono: String?
    @ViewBuilder var derecha: Derecha
    var body: some View {
        HStack(spacing: 10) {
            if let icono {
                let c = Color.deIcono(icono)
                Icono(nombre: icono, tam: 16).foregroundStyle(c).frame(width: 32, height: 32).background(c.opacity(0.16), in: Circle())
            }
            Text(titulo).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            derecha
        }
        .padding(.horizontal, 4)
    }
}
extension EncabezadoSeccion where Derecha == EmptyView {
    init(titulo: String, icono: String? = nil) { self.init(titulo: titulo, icono: icono) { EmptyView() } }
}

/// La cifra de apertura de cada pestaña («héroe», como «Este mes $79.556» de Consumos): etiqueta con su ícono, la cifra
/// grande redondeada, un detalle corto al lado y, opcional, un delta a la derecha y contenido debajo.
struct Heroe<Extra: View>: View {
    var etiqueta: String?
    var icono: String?
    var color: Color = .accentColor
    let cifra: String
    var detalle: String?
    var delta: AnyView? = nil
    @ViewBuilder var extra: Extra

    var body: some View {
        Tarjeta(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if etiqueta != nil || icono != nil {
                    HStack(spacing: 6) {
                        if let icono {   // 1.7.0: ícono en círculo teñido, como el encabezado aprobado
                            Icono(nombre: icono, tam: 16).foregroundStyle(color).frame(width: 32, height: 32).background(color.opacity(0.16), in: Circle())
                        }
                        if let etiqueta { Text(etiqueta).font(.subheadline.weight(.semibold)) }
                        Spacer(minLength: 0)
                        if let delta { delta }
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(cifra).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if let detalle, !detalle.isEmpty {
                        Text("· " + detalle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                    if etiqueta == nil && icono == nil, let delta { delta }
                }
                extra
            }
        }
    }
}

extension Heroe where Extra == EmptyView {
    init(etiqueta: String? = nil, icono: String? = nil, color: Color = .accentColor, cifra: String, detalle: String? = nil, delta: AnyView? = nil) {
        self.init(etiqueta: etiqueta, icono: icono, color: color, cifra: cifra, detalle: detalle, delta: delta) { EmptyView() }
    }
}

/// Un solo vocabulario de rangos en toda la app (0.82, pedido del dueño): Hoy · Semana · Mes · Año. Las ventanas móviles del
/// web («24 h», «7 d», «30 días», «12 meses») se nombran igual; las de horas cortas quedan en horas.
enum NombreRango {
    /// «Potencia 6 h (W)» → («Potencia (W)», «6 horas»); «Costo últimos 12 meses» → («Costo», «Año»); «Por día (30 d)» →
    /// («Por día», «Mes»). 1.0 (pedido del dueño): el rango nunca va en el título; si el gráfico no tiene selector, va al
    /// lado, chico y con el vocabulario de la app.
    static func separar(_ t: String) -> (String, String?) {
        let patron = #"\s*(?:·\s*)?(?:últim[oa]s\s+)?\(?(\d+)\s*(h|d|días|meses|m)\)?(?=\s*\(|\s*$)"#
        guard let r = t.range(of: patron, options: .regularExpression) else { return (t, nil) }
        let frag = String(t[r]).replacingOccurrences(of: #"[()·]|últim[oa]s"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        var limpio = t.replacingCharacters(in: r, with: "")
        limpio = limpio.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
        let nom = nombre(frag)
        return (limpio.isEmpty ? t : limpio, nom == frag && frag.hasSuffix(" h") ? frag.replacingOccurrences(of: " h", with: " horas") : nom)
    }

    static func nombre(_ s: String) -> String {
        let k = s.trimmingCharacters(in: .whitespaces).lowercased()
        switch k {
        case "24 h", "24h", "1 d", "1 día", "día", "hoy": return "Hoy"
        case "7 d", "7d", "7 días", "semana": return "Semana"
        case "30 d", "30d", "30 días", "mes": return "Mes"
        case "12 m", "12 meses", "año", "1 año", "365 d": return "Año"
        case "1 h", "60 min": return "Hora"
        case "6 h": return "6 horas"
        case "90 d", "90 días": return "Trimestre"
        default: return s
        }
    }
}

/// Selector de pestañas de las secciones (2026-11-22, pedido del dueño: «usa más el efecto glass, los botones están feos»):
/// cápsulas en una franja de vidrio; la elegida, vidrio interactivo teñido que se desliza. iOS < 26: material.
struct SelectorVidrio<T: Hashable>: View {
    let opciones: [(T, String)]   // (tag, texto)
    @Binding var seleccion: T
    /// secundario (Día · Mes · Año bajo las pestañas): letra y alto menores
    var compacto = false
    @Namespace private var ns

    var body: some View {
        let fila = HStack(spacing: opciones.count >= 4 ? 1 : 2) {
            ForEach(opciones, id: \.0) { op in
                let on = op.0 == seleccion
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { seleccion = op.0 }
                } label: {
                    Text(op.1)
                        .font((compacto ? Font.caption2 : opciones.count >= 4 ? Font.caption : Font.footnote).weight(.semibold))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.vertical, compacto ? 4 : 6)
                        .padding(.horizontal, compacto ? 3 : (opciones.count >= 4 ? 4 : 8))
                        .frame(maxWidth: .infinity)
                        .background {
                            if on { Self.pastilla.matchedGeometryEffect(id: "sel", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: on)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(compacto ? 2.5 : 3.5)
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer { fila.glassEffect(.regular, in: Capsule()) }
            } else {
                fila.background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            }
        }
    }

    @ViewBuilder static var pastilla: some View {
        if #available(iOS 26.0, *) {
            Capsule().fill(Color.accentColor.opacity(0.22))
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.35)).interactive(), in: Capsule())
        } else {
            Capsule().fill(Color.accentColor.opacity(0.25))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
        }
    }
}


/// Botones con efecto vidrio en toda la app (1.2.0): `.botonVidrio()` = vidrio, `.botonVidrio(true)` = vidrio teñido
/// (la acción principal). 1.2.2 (2026-11-22, pedido del dueño: «dale más margen a los textos en sus botones, se ven
/// apretados»): estilo propio con más aire que .glass/.glassProminent del sistema (17×10 pt en tamaño normal; respeta
/// `.controlSize`), cápsula, vidrio interactivo en iOS 26 y material antes. Rol destructivo = rojo.
struct EstiloVidrio: ButtonStyle {
    var prominente = false
    @Environment(\.controlSize) private var tam
    @Environment(\.isEnabled) private var activo

    func makeBody(configuration: Configuration) -> some View {
        let (h, v): (CGFloat, CGFloat) = switch tam {
        case .mini: (10, 5)
        case .small: (14, 7)
        case .large, .extraLarge: (22, 13)
        default: (18, 10)
        }
        let rojo = configuration.role == .destructive
        let texto: AnyShapeStyle = prominente ? AnyShapeStyle(Color.white) : rojo ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tint)
        let base = configuration.label
            .fontWeight(prominente ? .semibold : .medium)
            .foregroundStyle(texto)
            .padding(.horizontal, h).padding(.vertical, v)
            .contentShape(Capsule())
        return Group {
            if #available(iOS 26.0, *) {
                if prominente {
                    base.background(Capsule().fill(rojo ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tint)))
                        .glassEffect(.regular.interactive(), in: Capsule())
                } else {
                    base.glassEffect(.regular.interactive(), in: Capsule())
                }
            } else {
                if prominente {
                    base.background(Capsule().fill(rojo ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tint)))
                } else {
                    base.background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                }
            }
        }
        .opacity(activo ? (configuration.isPressed ? 0.75 : 1) : 0.4)
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct BotonVidrio: ViewModifier {
    var prominente = false
    func body(content: Content) -> some View { content.buttonStyle(EstiloVidrio(prominente: prominente)) }
}

extension View {
    func botonVidrio(_ prominente: Bool = false) -> some View { modifier(BotonVidrio(prominente: prominente)) }
}


/// Dato en cápsula con ícono (1.26.3, regla «sin texto suelto»: las cifras sueltas «Interior 22° · humedad 60 % · viento 9 km/h»
/// pasan a cápsulas)
struct ChipDato: View {
    let icono: String
    let texto: String
    var color: Color = .secondary
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icono).font(.caption2.weight(.semibold))
            Text(texto).font(.caption.weight(.medium)).monospacedDigit()
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.primary.opacity(0.07), in: Capsule())
        .fixedSize()
    }
}
