import SwiftUI

/// 1.50.0 (dueño: «Wi-Fi y red sobre el plano»): cada access point en su pieza (plano.json → `aps`) con sus clientes y la
/// señal mediana (sensor.wifi_<ap> de mqtt-publisher, leído de la Network app de la UDM cada 5 min).
struct WifiAP {
    let clientes: Int
    let senal: Double?
    let peor: Double?
    let debiles: Int
    let sat: Double?
    let enLinea: Bool
    let canales: [String: Int]
    let lista: [(n: String, s: Double?, b: String)]

    init(_ e: Entidad) {
        clientes = Int(e.numero ?? 0)
        senal = e.num("senal"); peor = e.num("peor"); debiles = Int(e.num("debiles") ?? 0); sat = e.num("sat")
        enLinea = (e.attrs["en_linea"] as? Bool) ?? !["unavailable", "unknown"].contains(e.estado)
        canales = (e.attrs["canales"] as? [String: Any] ?? [:]).compactMapValues { ($0 as? NSNumber)?.intValue }
        lista = (e.attrs["lista"] as? [[String: Any]] ?? []).map { c in
            ((c["n"] as? String) ?? "?", (c["s"] as? NSNumber)?.doubleValue, (c["b"] as? String) ?? "")
        }
    }

    /// verde ≥ −60 dBm · ámbar hasta −70 · rojo bajo −70
    static func color(_ dbm: Double) -> Color { dbm >= -60 ? .hogar("green") : dbm >= -70 ? .hogar("amber") : .hogar("red") }
    static func texto(_ dbm: Double) -> String { dbm >= -60 ? "buena" : dbm >= -70 ? "justa" : "débil" }
}

/// Los access points sobre el plano: un círculo con el ícono y los clientes, con un halo del color de su señal
struct WifiPlano: View {
    @Environment(Casa.self) private var casa
    let plano: Manifiesto.Plano
    let f: (CGPoint) -> CGPoint
    let tocar: (Manifiesto.Plano.AP) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(plano.aps ?? []) { a in
                if let k = a.k, let r = plano.recintos.first(where: { $0.k == k }) {
                    let p = f(r.centro)
                    let d = casa.e(a.e).map(WifiAP.init)
                    let c = d.flatMap(\.senal).map(WifiAP.color) ?? .secondary
                    Button { tocar(a) } label: {
                        ZStack {
                            Circle().fill(c.opacity(0.16)).frame(width: 64, height: 32).scaleEffect(x: 1, y: 1)
                            HStack(spacing: 3) {
                                Image(systemName: d?.enLinea == false ? "wifi.slash" : "wifi").font(.system(size: 10, weight: .bold))
                                Text("\(d?.clientes ?? 0)").font(.system(size: 11, weight: .bold).monospacedDigit())
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(c, in: Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                    .position(x: p.x, y: p.y - 4)
                    .accessibilityLabel("\(a.n): \(d?.clientes ?? 0) conectados")
                }
            }
        }
    }
}

/// Lista de los access points (también los que no están en la planta: bodega, escalera)
struct WifiLista: View {
    @Environment(Casa.self) private var casa
    let tocar: (Manifiesto.Plano.AP) -> Void

    var body: some View {
        let aps = casa.manifiesto?.plano?.aps ?? []
        if !aps.isEmpty {
            Tarjeta(padding: 12) {
                VStack(spacing: 0) {
                    ForEach(aps) { a in
                        let d = casa.e(a.e).map(WifiAP.init)
                        Button { tocar(a) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: d?.enLinea == false ? "wifi.slash" : "wifi")
                                    .foregroundStyle(d.flatMap(\.senal).map(WifiAP.color) ?? .secondary)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(a.n).font(.subheadline)
                                    Text([a.fuera.map { "fuera de la planta · \($0)" },
                                          d.flatMap(\.senal).map { "señal \(WifiAP.texto($0)) (\(Int($0)) dBm)" },
                                          (d?.debiles ?? 0) > 0 ? (d!.debiles == 1 ? "1 débil" : "\(d!.debiles) débiles") : nil].compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(d?.clientes ?? 0)").font(.subheadline.weight(.semibold).monospacedDigit())
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.tocable)
                        if a.id != aps.last?.id { Divider().padding(.leading, 36) }
                    }
                }
            }
        }
    }
}

/// Un access point: sus clientes del más débil al más fuerte, con la banda
struct WifiAPHoja: View {
    @Environment(Casa.self) private var casa
    let ap: Manifiesto.Plano.AP

    var body: some View {
        let d = casa.e(ap.e).map(WifiAP.init)
        NavigationStack {
            List {
                if let d {
                    Section {
                        LabeledContent("Conectados", value: "\(d.clientes)")
                        if let s = d.senal { LabeledContent("Señal mediana", value: "\(Int(s)) dBm · \(WifiAP.texto(s))") }
                        if let s = d.sat { LabeledContent("Satisfacción (UniFi)", value: "\(Int(s)) %") }
                        if !d.canales.isEmpty {
                            LabeledContent("Canales", value: d.canales.sorted { $0.key < $1.key }.map { "\($0.key) GHz: \($0.value)" }.joined(separator: " · "))
                        }
                    }
                    Section(d.lista.isEmpty ? "Sin equipos conectados" : "Equipos (del más débil al más fuerte)") {
                        ForEach(Array(d.lista.enumerated()), id: \.offset) { _, c in
                            HStack {
                                Circle().fill(c.s.map(WifiAP.color) ?? .secondary).frame(width: 8, height: 8)
                                Text(c.n).lineLimit(1)
                                Spacer()
                                Text([c.s.map { "\(Int($0)) dBm" }, c.b.isEmpty ? nil : "\(c.b) GHz"].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    Text("Sin datos de este access point todavía").foregroundStyle(.secondary)
                }
            }
            .navigationTitle(ap.n)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
