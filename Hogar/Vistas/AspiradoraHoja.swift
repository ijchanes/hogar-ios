import SwiftUI

/// Aspiradora (Roomba), 2026-11-14 (pedido del dueño: «que los dispositivos tengan control, no estupideces de información»):
/// controles (limpiar, pausar, a la base, localizar, potencia) y lo que importa —batería, carga, depósito y las limpiezas de la semana
/// con su duración— en vez del registro de estados.
struct AspiradoraHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let entidad: String
    @State private var eventos: [Casa.Evento]?

    private struct Mision { let inicio: Date; let fin: Date? }

    var body: some View {
        let e = casa.e(entidad)
        let x = casa.manifiesto?.aspiradoras?[entidad]
        let f = Int(e?.num("supported_features") ?? 0)
        let estado = e?.estado ?? ""
        let trabajando = ["cleaning", "returning"].contains(estado)
        let color = estado == "error" ? Color.hogar("red") : Color.hogar("blue")
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Tarjeta(padding: 16, encendido: true, tinte: color, suave: !trabajando && estado != "error") {
                        HStack(spacing: 14) {
                            Icono(nombre: "mdi:robot-vacuum", tam: 28).foregroundStyle(color)
                                .frame(width: 54, height: 54).background(color.opacity(0.16), in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(TileNodo.estado(e) ?? "–").font(.title2.bold())
                                if let e { Text("Desde \(Fmt.hace(e.cambio))").font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                        }
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        // solo lo que sirve en el estado actual: en la base, limpiar; limpiando, pausar o volver; en pausa, seguir o volver
                        let enBase = estado == "docked"
                        if f & 8192 != 0, estado != "cleaning" {
                            boton(["paused", "idle"].contains(estado) ? "Seguir" : "Limpiar", "play.fill", .hogar("green")) { casa.servicio("vacuum", "start", entidad: entidad) }
                        }
                        if f & 4 != 0, ["cleaning", "returning"].contains(estado) {
                            boton("Pausar", "pause.fill", .hogar("amber")) { casa.servicio("vacuum", "pause", entidad: entidad) }
                        }
                        if f & 16 != 0, !enBase, estado != "returning" {
                            boton("A la base", "house.fill", .hogar("blue")) { casa.servicio("vacuum", "return_to_base", entidad: entidad) }
                        }
                        if f & 512 != 0 { boton("Localizar", "speaker.wave.2.fill", .hogar("purple")) { casa.servicio("vacuum", "locate", entidad: entidad) } }
                    }
                    if let vel = e?.attrs["fan_speed_list"] as? [String], !vel.isEmpty {
                        Tarjeta(padding: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Potencia").font(.subheadline.weight(.semibold))
                                Picker("Potencia", selection: Binding(get: { e?.texto("fan_speed") ?? "" },
                                                                      set: { casa.servicio("vacuum", "set_fan_speed", entidad: entidad, datos: ["fan_speed": $0]) })) {
                                    ForEach(vel, id: \.self) { Text(Self.potencia($0)).tag($0) }
                                }
                                .pickerStyle(.segmented)
                            }
                        }
                    }
                    Tarjeta(padding: 14) {
                        VStack(spacing: 12) {
                            if let b = x?.bateria.flatMap({ casa.e($0)?.numero }) {
                                fila("Batería", "\(Int(b)) %", b < 20 ? "battery.25percent" : "battery.100percent", alerta: b < 20)
                            }
                            if let c = x?.carga.flatMap({ casa.e($0) }), c.disponible { fila("Carga", c.estado == "on" ? "Cargando" : "Sin cargar", "bolt.fill") }
                            if let bo = x?.bolsa.flatMap({ casa.e($0) }), bo.disponible {
                                fila("Depósito", bo.estado == "on" ? "Lleno · vaciar" : "OK", "trash.fill", alerta: bo.estado == "on")
                            }
                            let ms = misiones()
                            if let u = ms.last {
                                let dur = u.fin.map { " · \(max(1, Int($0.timeIntervalSince(u.inicio) / 60))) min" } ?? " · en curso"
                                fila("Última limpieza", u.inicio.formatted(.dateTime.weekday(.abbreviated).day().hour().minute()) + dur, "clock.fill")
                            }
                            if eventos != nil { fila("Limpiezas en 7 días", "\(ms.count)", "calendar") }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(nombre).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
        .task { eventos = await casa.registro([entidad], horas: 168, limpio: false) }
    }

    /// El nombre de su ficha en la pieza («Roomba»), no el de HA («Terralta»)
    private var nombre: String {
        casa.manifiesto?.piezas.flatMap(\.equipos).first { $0.e == entidad }?.n ?? casa.e(entidad)?.nombre ?? "Aspiradora"
    }

    /// Limpiezas: de un «Limpiando» a la vuelta a la base (las pausas no cortan; se descartan los saltos de menos de 2 min).
    private func misiones() -> [Mision] {
        let ev = (eventos ?? []).sorted { $0.cuando < $1.cuando }
        var out: [Mision] = []
        var inicio: Date?
        for x in ev {
            if x.estado == "cleaning", inicio == nil { inicio = x.cuando }
            if x.estado == "docked", let i = inicio {
                if x.cuando.timeIntervalSince(i) >= 120 { out.append(Mision(inicio: i, fin: x.cuando)) }
                inicio = nil
            }
        }
        if let i = inicio { out.append(Mision(inicio: i, fin: nil)) }
        return out
    }

    private func boton(_ t: String, _ s: String, _ c: Color, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 6) {
                Image(systemName: s).font(.title2)
                Text(t).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 14)
            .foregroundStyle(c)
            .background(c.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.tocable)
    }

    private func fila(_ t: String, _ v: String, _ s: String, alerta: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: s).foregroundStyle(alerta ? Color.hogar("red") : .secondary).frame(width: 24)
            Text(t)
            Spacer()
            Text(v).font(.subheadline.weight(.semibold)).foregroundStyle(alerta ? Color.hogar("red") : .primary)
        }
    }

    static func potencia(_ s: String) -> String { ["Automatic": "Automática", "Eco": "Eco", "Performance": "Máxima"][s] ?? s }
}
