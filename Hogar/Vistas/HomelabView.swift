import SwiftUI

/// Los 3 servidores (HA, NAS, MS-01) + la fila del UPS, desde el manifiesto: barras = entidades en vivo, fichas =
/// plantillas Jinja que HA renderiza (las mismas del resumen del dashboard Homelab).
struct HomelabView: View {
    var body: some View { NavigationStack { HomelabContenido() } }
}

struct HomelabContenido: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EstadoConexion()
                    ForEach(casa.manifiesto?.homelab ?? [], id: \.self) { s in
                        if s.titulo.isEmpty {
                            ForEach(s.fichas, id: \.self) { FichaPlantilla(ficha: $0, ancha: true) }
                        } else {
                            ServidorView(servidor: s)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Homelab")
        }
    }
}

struct ServidorView: View {
    @Environment(Casa.self) private var casa
    let servidor: Manifiesto.Servidor
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        Seccion(titulo: servidor.titulo, icono: servidor.icono) {
            Tarjeta {
                VStack(spacing: 12) {
                    ForEach(servidor.barras, id: \.self) { b in
                        let v = casa.e(b.e)?.numero
                        BarraValor(nombre: b.n, texto: v.map { "\(Fmt.num($0, b.dec ?? 0)) \(b.unidad)" } ?? "–",
                                   fraccion: (v ?? 0) / 100, color: .hogar(b.color))
                    }
                }
            }
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(servidor.fichas, id: \.self) { FichaPlantilla(ficha: $0) }
            }
        }
    }
}

struct FichaPlantilla: View {
    @Environment(Casa.self) private var casa
    let ficha: Manifiesto.Servidor.Ficha
    var ancha = false

    var body: some View {
        let color = Color.hogar(casa.plantilla(ficha.c))
        Tarjeta(padding: 12) {
            HStack(spacing: 12) {
                Icono(nombre: casa.plantilla(ficha.i) ?? "mdi:circle-outline", tam: 20)
                    .foregroundStyle(color).frame(width: 36, height: 36)
                    .background(color.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(casa.plantilla(ficha.p) ?? " ").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(casa.plantilla(ficha.s) ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(ancha ? 2 : 1)
                }
                Spacer(minLength: 0)
            }
        }
        .task {
            for t in [ficha.p, ficha.s, ficha.i, ficha.c] { await casa.suscribirPlantilla(t) }
        }
    }
}

/// Pestaña Homelab: la vista «homelab» del Hogar web (resumen de los servidores, cada uno lleva a su detalle).
/// Cada sitio muestra solo su propio HA: Terralta, la VM 100 (ya viene en el resumen del web); Marbella, su HA
/// (equipo físico) con la misma tarjeta, al comienzo (2026-10-22, corrección del dueño: nada de la otra casa).
struct HomelabTab: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        if casa.vistas["homelab"] != nil {
            VistaGenerica(clave: "homelab", cabeza: casa.sitio == .marbella ? AnyView(ServidorHA()) : nil)
        } else {
            HomelabContenido()
        }
    }
}

/// Tarjeta del Home Assistant del sitio con la misma forma que la de la VM 100 de Terralta: CPU · RAM · Disco · Salud y
/// Estado · Respaldo · Uptime · Add-ons. Los datos los calcula el HA (una plantilla en vivo por la conexión abierta).
struct ServidorHA: View {
    @Environment(Casa.self) private var casa

    static let plantilla = """
    {% set c = 'sensor.hogar_dispositivos_caidos' %}{% set r = states.binary_sensor | selectattr('entity_id', 'search', '_running$') | list %}\
    {{ {"cpu": states('sensor.system_monitor_processor_use') | float(-1), "ram": states('sensor.system_monitor_memory_usage') | float(-1), \
    "disco": states('sensor.system_monitor_disk_usage') | float(-1), "salud": states('sensor.system_ha_global_health_score') | float(-1), \
    "caidos": states(c) | int(0), "total": state_attr(c, 'total') | int(0), "detalle": state_attr(c, 'detalle') or [], \
    "respaldo": as_timestamp(states('sensor.backup_last_successful_automatic_backup'), 0), \
    "arranque": as_timestamp(states('sensor.system_monitor_last_boot'), 0), \
    "addons_on": r | selectattr('state', 'eq', 'on') | list | count, "addons": r | count, \
    "version": state_attr('update.home_assistant_core_update', 'installed_version')} | tojson }}
    """

    var body: some View {
        let d = casa.plantilla(Self.plantilla).flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Icono(nombre: "mdi:home-assistant", tam: 19).foregroundStyle(.secondary)
                Text("Home Assistant · \(casa.sitio.nombre)").font(.title3.weight(.semibold))
                if let v = d?["version"] as? String { Text(v).font(.caption).foregroundStyle(.secondary) }
                Spacer()
            }
            .padding(.horizontal, 4)
            if let d {
                Tarjeta {
                    VStack(spacing: 12) {
                        barra("CPU", d["cpu"], "#3b82f6")
                        barra("RAM", d["ram"], "#8b5cf6")
                        barra("Disco", d["disco"], "#06b6d4")
                        barra("Salud", d["salud"], "#10b981")
                    }
                }
                let caidos = (d["caidos"] as? Int) ?? 0
                let resp = (d["respaldo"] as? Double).map { Date(timeIntervalSince1970: $0) }
                let respOK = resp.map { Date().timeIntervalSince($0) < 36 * 3600 } ?? false
                let arranque = (d["arranque"] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
                let on = (d["addons_on"] as? Int) ?? 0, tot = (d["addons"] as? Int) ?? 0
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ficha("mdi:devices", "\(caidos) caídos de \((d["total"] as? Int) ?? 0)", "Estado · dispositivos", caidos == 0 ? "green" : "red")
                    ficha("mdi:shield-check", resp.map { "OK · \(Self.fecha.string(from: $0))" } ?? "—",
                          "Respaldo", respOK ? "green" : "red")
                    ficha("mdi:clock-check-outline", arranque.map { Self.uptime($0) } ?? "—", "Uptime", "blue")
                    ficha("mdi:puzzle", "\(on)/\(tot)", "Add-ons", on == tot ? "green" : "red")
                }
                // cuáles y de qué integración (2026-10-24, pedido del dueño: «veo cuántos, no cuál»)
                if let caidas = d["detalle"] as? [[String: Any]], !caidas.isEmpty {
                    Tarjeta(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(caidas.indices, id: \.self) { i in Self.filaCaido(caidas[i]) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                Tarjeta(padding: 12) {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .task { await casa.suscribirPlantilla(Self.plantilla) }
    }

    private func barra(_ n: String, _ v: Any?, _ color: String) -> some View {
        let x = (v as? Double).flatMap { $0 >= 0 ? $0 : nil }
        return BarraValor(nombre: n, texto: x.map { "\(Fmt.num($0, n == "CPU" ? 2 : 0)) %" } ?? "–", fraccion: (x ?? 0) / 100, color: .hogar(color))
    }

    private func ficha(_ i: String, _ p: String, _ s: String, _ c: String) -> some View {
        Tarjeta(padding: 10) {
            HStack(spacing: 10) {
                Icono(nombre: i, tam: 19).foregroundStyle(Color.hogar(c)).frame(width: 36, height: 36)
                    .background(Color.hogar(c).opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(p).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 40)
        }
    }

    /// «⛔ Bodega · Ajax · Bodega · hace 2 h»
    static func filaCaido(_ d: [String: Any]) -> some View {
        let desde = (d["desde"] as? String).flatMap { ISO8601DateFormatter.conFraccion($0) }
        let area = (d["area"] as? String) ?? ""
        let resto = [(d["integracion"] as? String) ?? "", area, desde.map { "hace " + Self.hace($0) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Icono(nombre: "mdi:lan-disconnect", tam: 15).foregroundStyle(Color.hogar("red"))
            VStack(alignment: .leading, spacing: 1) {
                Text((d["nombre"] as? String) ?? "–").font(.subheadline.weight(.semibold))
                Text(resto).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    static func hace(_ d: Date) -> String {
        let m = max(0, Int(Date().timeIntervalSince(d)) / 60)
        return m < 60 ? "\(m) min" : (m < 1440 ? "\(m / 60) h" : "\(m / 1440) d")
    }

    static let fecha: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd/MM HH:mm"; return f }()

    static func uptime(_ d: Date) -> String {
        let s = Int(Date().timeIntervalSince(d))
        let dias = s / 86400, h = (s % 86400) / 3600
        return dias > 0 ? "\(dias) d \(h) h" : "\(h) h"
    }
}
