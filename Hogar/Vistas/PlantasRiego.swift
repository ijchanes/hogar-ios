import SwiftUI

/// Riego y cuidados de una planta (2026-11-15, pedido del dueño: «los botones de rellené y cuidados parecen sin una
/// integración muy cuidada»). El riego se anota desde el botón grande (solo cuando la planta pide agua o está por pedirla),
/// desde «Último riego» / «Riegos» (hoja con el historial) o desde el aviso de la Actividad. Los riegos anotados a mano se
/// distinguen de los que detectó el sensor (`manuales` de `sensor.planta_<id>`) y el último se puede deshacer durante 1 h.
/// Fuente en HA: `ha_dashboards/plantas.py` (script.planta_regada / script.planta_deshacer).

extension Manifiesto.Planta {
    var esDeposito: Bool { riego == "Rellenar el depósito" }
    var accionRiego: String { esDeposito ? "Rellené el depósito" : "La regué" }
    var preguntaRiego: String { esDeposito ? "¿Anotar que rellenaste el depósito recién?" : "¿Anotar que la regaste recién?" }
    /// «del ficus» / «de la lengua de suegra»
    var articulo: String { ["ficus"].contains(id) ? "del" : "de la" }
}

struct HojaRiego: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let p: Manifiesto.Planta
    @State private var confirmar = false

    static func anotar(_ casa: Casa, _ p: Manifiesto.Planta) {
        casa.servicio("script", "planta_regada", datos: ["planta": p.id])
    }

    var body: some View {
        let d = DatosPlanta(casa.e(p.e))
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 0) {
                        resumen("Último riego", DatosPlanta.hace(d.ultimoRiego))
                        Divider()
                        resumen("Próximo", d.proximo)
                        Divider()
                        resumen("Suelo", d.suelo.map { "\(Int($0.rounded())) %" } ?? "–")
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
                    Button { confirmar = true } label: {
                        Label(p.accionRiego, systemImage: p.esDeposito ? "drop.circle.fill" : "drop.fill")
                            .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(Color.hogar("blue"))
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    if let u = d.deshacible {
                        Button(role: .destructive) { casa.servicio("script", "planta_deshacer", datos: ["planta": p.id]) } label: {
                            Label("Deshacer el riego de las \(u.formatted(date: .omitted, time: .shortened))", systemImage: "arrow.uturn.backward")
                        }
                    }
                } footer: {
                    NotaInfo(texto: p.esDeposito ? "Anótalo cuando rellenes el depósito: así el sensor no lo confunde y el próximo se calcula desde ahí."
                                                 : "Anótalo cuando la riegues: así el próximo riego se calcula desde ahí.")
                }
                Section("Historial") {
                    if d.riegos.isEmpty {
                        Text("Sin riegos registrados todavía").foregroundStyle(.secondary)
                    }
                    ForEach(d.riegos.reversed(), id: \.self) { r in
                        let manual = d.manuales.contains(r)
                        HStack(spacing: 12) {
                            Image(systemName: manual ? "hand.tap.fill" : "sensor.fill")
                                .foregroundStyle(manual ? Color.hogar("blue") : Color.hogar("teal")).frame(width: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))
                                    .font(.subheadline)
                                Text(manual ? "Anotado a mano" : "Detectado por el sensor").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(DatosPlanta.hace(r)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Riegos · \(p.nombre)").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
            .confirmationDialog(p.preguntaRiego, isPresented: $confirmar, titleVisibility: .visible) {
                Button("Sí, anotar") { Self.anotar(casa, p) }
            }
        }
    }

    private func resumen(_ t: String, _ v: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Ficha de cuidados: cada cuidado con el dato de hoy al lado del rango ideal, y lo que pide atención resaltado.
struct CuidadosHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let p: Manifiesto.Planta

    /// Lo que hoy pide atención (también sale como subtítulo de la fila «Cuidados» de la tarjeta)
    static func alertas(_ p: Manifiesto.Planta, _ d: DatosPlanta) -> [String] {
        var out: [String] = []
        if d.estado == .regar { out.append(p.esDeposito ? "Rellenar el depósito" : "Necesita riego") }
        if d.estado == .exceso { out.append("Demasiada agua") }
        if let r = p.rangos, let t = d.temp {
            if t < r.tmin { out.append("Hace frío (\(Fmt.grados(t)))") }
            if t > r.tmax { out.append("Hace calor (\(Fmt.grados(t)))") }
        }
        if let h = d.hum, let m = p.rangos?.hmin, h < m { out.append("Aire seco (\(Int(h.rounded())) %)") }
        return out
    }

    var body: some View {
        let d = DatosPlanta(casa.e(p.e))
        let c = d.estado.color
        NavigationStack {
            List {
                Section {
                    Label(p.maceta, systemImage: "leaf.circle")
                    if let t = d.temporada {
                        Label(t, systemImage: t.hasPrefix("Crecimiento") ? "sun.max" : "moon.zzz")
                    }
                }
                ForEach(p.cuidados, id: \.t) { k in
                    let x = hoy(k.t, d)
                    Section {
                        HStack(alignment: .top, spacing: 12) {
                            Icono(nombre: k.i, tam: 20).foregroundStyle(x?.alerta == true ? Color.hogar("orange") : c).frame(width: 24)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(k.t).font(.headline)
                                if let x {
                                    Label(x.texto, systemImage: x.alerta ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(x.alerta ? Color.hogar("orange") : Color.hogar("green"))
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background((x.alerta ? Color.hogar("orange") : Color.hogar("green")).opacity(0.13), in: Capsule())
                                }
                                Text(k.x).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                Section("Humedad del suelo") {
                    VStack(alignment: .leading, spacing: 6) {
                        umbral("Regar", "≤ \(Int(p.umbrales.regar)) %", EstadoPlanta.regar.color)
                        umbral("Pronto", "≤ \(Int(p.umbrales.pronto)) %", EstadoPlanta.pronto.color)
                        umbral("Muy húmeda", "≥ \(Int(p.umbrales.exceso)) % por una semana", EstadoPlanta.exceso.color)
                    }
                }
            }
            .navigationTitle("Cuidados · \(p.nombre)").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
    }

    /// El dato de hoy para cada cuidado (por su título en plantas.py)
    private func hoy(_ titulo: String, _ d: DatosPlanta) -> (texto: String, alerta: Bool)? {
        switch titulo {
        case "Riego":
            guard let s = d.suelo else { return nil }
            let alerta = d.estado == .regar || d.estado == .exceso
            return ("Suelo \(Int(s.rounded())) % · \(d.estado.texto.lowercased()) · último riego \(DatosPlanta.hace(d.ultimoRiego))", alerta)
        case "Temperatura":
            guard let t = d.temp, let r = p.rangos else { return nil }
            let alerta = t < r.tmin || t > r.tmax
            return ("Ahora \(Fmt.grados(t)) · aguanta entre \(Int(r.tmin)) y \(Int(r.tmax)) °C", alerta)
        case "Humedad":
            guard let h = d.hum else { return nil }
            let m = p.rangos?.hmin
            return ("Aire \(Int(h.rounded())) %" + (m.map { " · le gusta sobre \(Int($0)) %" } ?? ""), m.map { h < $0 } ?? false)
        case "Abono":
            guard let t = d.temporada else { return nil }
            return (t.hasPrefix("Crecimiento") ? "Temporada de abono" : "Ahora no se abona", false)
        default:
            return nil
        }
    }

    private func umbral(_ n: String, _ v: String, _ c: Color) -> some View {
        HStack(spacing: 8) { Circle().fill(c).frame(width: 9, height: 9); Text(n).font(.subheadline); Spacer(); Text(v).font(.subheadline).foregroundStyle(.secondary) }
    }
}
