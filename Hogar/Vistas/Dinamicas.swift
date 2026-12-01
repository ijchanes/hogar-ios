import SwiftUI
import AVKit

/// Listas que cambian solas (HA las calcula con render_template y avisa cada vez que cambian): mismas reglas que los
/// pop-ups del Hogar web (hogar_popups.popup_baterias / popup_movimiento, favoritos por etiqueta, consumo por pieza).
enum Dinamica {
    static let baterias = """
    {% set ns = namespace(l=[]) %}{% for s in states.sensor | selectattr('attributes.device_class', 'defined') \
    | selectattr('attributes.device_class', 'eq', 'battery') | rejectattr('state', 'in', ['unknown', 'unavailable']) \
    | rejectattr('entity_id', 'search', 'audi_q6|wallbox|charger|ups|pared') %}\
    {% set ns.l = ns.l + [[s.entity_id, s.name | replace(' Battery', '') | replace(' Batería', ''), s.state | int(0), \
    area_name(s.entity_id) | default('', true)]] %}\
    {% endfor %}{{ ns.l | sort(attribute=2) | tojson }}
    """

    static let movimiento = """
    {% set ns = namespace(l=[]) %}{% for s in states.binary_sensor | selectattr('attributes.device_class', 'defined') \
    | selectattr('attributes.device_class', 'in', ['motion', 'occupancy', 'presence']) \
    | rejectattr('state', 'eq', 'unavailable') | rejectattr('entity_id', 'search', 'iphone') \
    | rejectattr('entity_id', 'search', 'presencia_pieza_|alguien_en_casa|doorbell|_presence') %}\
    {% set ns.l = ns.l + [[s.entity_id, s.name | replace(' Occupancy', '') | replace(' Motion', ''), s.state, \
    as_timestamp(s.last_changed), area_id(s.entity_id) or '', area_name(s.entity_id) or '']] %}{% endfor %}\
    {{ ns.l | sort(attribute=3, reverse=true) | tojson }}
    """


    static let porPieza = """
    {% set ns = namespace(l=[]) %}{% for s in states.sensor | selectattr('entity_id', 'match', 'sensor.hogar_potencia_') \
    | rejectattr('state', 'in', ['unknown', 'unavailable']) %}{% set ns.l = ns.l + [[s.entity_id, \
    s.attributes.pieza | default(s.name), s.state | float(0), s.attributes.icon | default('mdi:flash')]] %}{% endfor %}\
    {{ ns.l | sort(attribute=2, reverse=true) | tojson }}
    """

    /// 1.0 (2026-11-19): una línea por aviso, sin `tojson` (con emojis como 🪫 HA respondía «Invalid JSON in response» y la
    /// app se quedaba sin avisos en todas partes); los del homelab descartados (`input_boolean.nas_ups_dismiss`, «Limpiar»)
    /// no se muestran hasta que aparezca uno nuevo o se resuelvan (lo rearma `hogar_rearme_alertas`). Leer con `casa.lineas`.
    static let atencion = "{% set it = state_attr('sensor.hogar_atencion', 'items') or [] %}{% if is_state('input_boolean.nas_ups_dismiss', 'on') %}{% set it = it | reject('search', '\(descartables)') | list %}{% endif %}{{ it | join('\\n') }}"
    /// = hogar_paquete.DESCARTABLES_RE: lo del homelab que se puede limpiar
    static let descartables = "UPS|NAS|servicios web|contenedores|[Cc]loset"
}

/// Imagen de HA con autenticación (camera_proxy, media_player_proxy); se refresca cada `cada` segundos si se indica.
struct ImagenHA: View {
    @Environment(Casa.self) private var casa
    @Environment(\.pestanaId) private var pestana
    let ruta: String
    var cada: Double?
    var relleno: ContentMode = .fill
    @State private var imagen: UIImage?

    var body: some View {
        ZStack {
            if let imagen {
                Image(uiImage: imagen).resizable().aspectRatio(contentMode: relleno)
            } else {
                Rectangle().fill(.quaternary).overlay { ProgressView() }
            }
        }
        .task(id: ruta) {
            repeat {
                if imagen == nil || Actividad.shared.activa(pestana),
                   let d = await casa.datos(ruta), let i = UIImage(data: d) { imagen = i }
                guard let cada else { break }
                try? await Task.sleep(nanoseconds: UInt64(cada * 1e9))
            } while !Task.isCancelled
        }
    }
}

struct Camara: View {
    @Environment(Casa.self) private var casa
    let nombre: String
    let entidad: String
    @State private var completa = false

    var body: some View {
        Button { completa = true } label: {
            // 1.0.1: todas del mismo tamaño (16:9, recortadas); con .fit cada cámara salía de su alto
            Color.black.opacity(0.3)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { ImagenHA(ruta: "/api/camera_proxy/\(entidad)", cada: 10).scaledToFill() }
                .clipShape(RoundedRectangle(cornerRadius: FilaMedidas.radio, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Text(nombre).font(.caption.weight(.semibold)).padding(.horizontal, 11).padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule()).padding(8)
                }
                // siempre encendida (2026-11-14): punto de salud (verde grabando · ámbar conectada sin grabar · rojo sin respuesta)
                .overlay(alignment: .topTrailing) {
                    let est = casa.e(entidad)?.estado
                    let c: Color = est == "recording" ? .hogar("green") : (est == nil || est == "unavailable" || est == "unknown") ? .hogar("red") : .hogar("amber")
                    Circle().fill(c).frame(width: 10, height: 10).overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1)).padding(10)
                }
        }
        .buttonStyle(.tocable)
        .fullScreenCover(isPresented: $completa) { CamaraEnVivo(nombre: nombre, entidad: entidad) }
    }
}

/// Pantalla completa: video HLS en casa; fuera de casa, imagen cada segundo (AVPlayer no sabe presentar el certificado mTLS).
struct CamaraEnVivo: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let nombre: String
    let entidad: String
    @State private var player: AVPlayer?
    @State private var sinVideo = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    VideoPlayer(player: player).onAppear { player.play() }
                } else if sinVideo {
                    ImagenHA(ruta: "/api/camera_proxy/\(entidad)", cada: 1, relleno: .fit)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .navigationTitle(nombre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { Button("Cerrar") { player?.pause(); cerrar() } }
            .task {
                if let u = await casa.hls(entidad) { player = AVPlayer(url: u) } else { sinVideo = true }
            }
            // al cerrar, soltar el stream: un AVPlayer vivo con el video en pausa o detenido puede seguir impidiendo
            // que la pantalla se apague (preventsDisplaySleepDuringVideoPlayback)
            .onDisappear { player?.pause(); player = nil }
        }
    }
}
