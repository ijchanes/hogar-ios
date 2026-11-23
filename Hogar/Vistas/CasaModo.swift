import SwiftUI

/// Casa: Habitada | Cerrada (2026-11-21, pedido del dueño: «un máster switch que genere un vigilante para entender desvíos»;
/// manual, nunca por geocerca). HA: ha_automations/casa_modo.py (input_select.casa_modo, script.casa_cerrar/abrir, vigilante) y
/// sensor.casa_vigilante del paquete. La app: píldora bajo el nombre de la casa → checklist; ficha del vigilante en el Inicio.
struct CasaModoTitulo: View {
    @Environment(Casa.self) private var casa
    @State private var hoja = false

    var body: some View {
        let cfg = casa.manifiesto?.casa_modo
        let cerrada = casa.e(cfg?.e)?.estado == "Cerrada"
        Button { hoja = true } label: {
            VStack(spacing: 1) {
                Text(casa.sitio.nombre).font(.headline)
                HStack(spacing: 3) {
                    Image(systemName: cerrada ? "lock.fill" : "house.fill").font(.system(size: 9, weight: .bold))
                    Text(cerrada ? "Cerrada" : "Habitada").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(cerrada ? Color.hogar("indigo") : Color.hogar("green"))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background((cerrada ? Color.hogar("indigo") : Color.hogar("green")).opacity(0.15), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(casa.sitio.nombre), casa \(cerrada ? "cerrada" : "habitada")")
        .sheet(isPresented: $hoja) { CasaModoHoja().presentationDetents([.medium, .large]).hojaOpaca() }
    }
}

struct CasaModoHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    @State private var avisoAbiertas = false

    var body: some View {
        if let cfg = casa.manifiesto?.casa_modo {
            let cerrada = casa.e(cfg.e)?.estado == "Cerrada"
            // 2026-11-23 (pedido del dueño, salida de Marbella): puertas y ventanas abiertas sin pausa, cada una con su detalle
            let abiertas = casa.abiertas()
            let pausadas = casa.abiertas(conPausa: true).filter { casa.enPausa($0.1) }
            let luces = (casa.manifiesto?.piezas ?? []).flatMap(\.luces).filter { casa.e($0.e)?.estado == "on" }.count
            NavigationStack {
                List {
                    // casa cerrada: lo que ve el vigilante ahora, lo mismo que la ficha del Inicio (2026-11-21: la ficha decía
                    // «2 desvíos» y la hoja no los mostraba)
                    if cerrada {
                        let v = casa.e(cfg.vigilante)
                        let d = (v?.attrs["desvios"] as? [String]) ?? []
                        let cerrando = (v?.attrs["cerrando"] as? Bool) ?? false
                        Section("Ahora") {
                            if cerrando {
                                Label("Cerrando la casa…", systemImage: "hourglass").foregroundStyle(.secondary)
                            } else if d.isEmpty {
                                Label("Todo en orden", systemImage: "checkmark.shield.fill").foregroundStyle(Color.hogar("green"))
                            } else {
                                // cada desvío abre lo suyo (2026-11-23, pedido del dueño: «si hay algo abierto, poder ir a detalle»)
                                ForEach(d.filter { !$0.contains("abierta") || $0.contains("agua") }, id: \.self) { x in desvio(x, cfg) }
                                ForEach(abiertas, id: \.1.e) { p, v in vanoFila(p, v, color: .hogar("amber")) }
                            }
                        }
                    }
                    Section {
                        ForEach(cerrada ? (cfg.pasos_abrir ?? []) : (cfg.pasos_cerrar ?? []), id: \.self) { p in
                            Label(p, systemImage: "checkmark.circle").font(.subheadline)
                        }
                    } header: {
                        Text(cerrada ? "Al abrir la casa" : "Al cerrar la casa")
                    }
                    if !cerrada && (!abiertas.isEmpty || luces > 0) {
                        Section("Antes de salir") {
                            ForEach(abiertas, id: \.1.e) { p, v in vanoFila(p, v, color: .hogar("amber")) }
                            if luces > 0 {
                                Label("\(luces) \(luces == 1 ? "luz encendida" : "luces encendidas") (se apagan)", systemImage: "lightbulb")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if !pausadas.isEmpty {
                        Section {
                            ForEach(pausadas, id: \.1.e) { p, v in vanoFila(p, v, color: .secondary) }
                        } header: {
                            Text("Abiertas en pausa")
                        } footer: {
                            Text("No cuentan para la alarma ni para el vigilante.")
                        }
                    }
                    Section {
                        Button {
                            if !cerrada && !abiertas.isEmpty { avisoAbiertas = true; return }
                            ejecutar(cfg, cerrada)
                        } label: {
                            Label(cerrada ? "Abrir la casa" : "Cerrar la casa", systemImage: cerrada ? "house" : "lock")
                                .font(.headline).frame(maxWidth: .infinity)
                        }
                        .botonVidrio(true)
                        .tint(cerrada ? Color.hogar("green") : Color.hogar("indigo"))
                        .listRowBackground(Color.clear)
                    }
                }
                .confirmationDialog(abiertas.count == 1 ? "\(abiertas[0].0.nombreCorto) · \(abiertas[0].1.n) está abierta"
                                    : "Hay \(abiertas.count) puertas o ventanas abiertas",
                                    isPresented: $avisoAbiertas, titleVisibility: .visible) {
                    Button("Cerrar la casa igual", role: .destructive) { ejecutar(cfg, false) }
                    Button("Revisar", role: .cancel) {}
                } message: {
                    Text(abiertas.map { "\($0.0.nombreCorto) · \($0.1.n)" }.joined(separator: ", ")
                         + ". Ciérrala antes de salir o, si queda así a propósito, ponla en pausa desde su detalle.")
                }
                .navigationTitle(cerrada ? "Casa cerrada" : "Casa habitada")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { if let i = cfg.info { InfoBoton(texto: i, titulo: "Vigilante") } }
                    ToolbarItem(placement: .topBarTrailing) { Button("Listo") { cerrar() } }
                }
            }
        }
    }

    private func ejecutar(_ cfg: Manifiesto.CasaModo, _ cerrada: Bool) {
        casa.servicio("script", "turn_on", entidad: cerrada ? cfg.abrir : cfg.cerrar)
        casa.registrarCambio(cerrada ? "abrió la casa" : "cerró la casa")
        cerrar()
    }

    private func vanoFila(_ p: Manifiesto.Pieza, _ v: Manifiesto.Pieza.Apertura, color: Color) -> some View {
        NavigationLink { AperturaDetalle(entidad: v.e) } label: {
            HStack {
                Label("\(p.nombreCorto) · \(v.n)", systemImage: v.tipo == "ventana" ? "window.vertical.open" : "door.left.hand.open")
                    .foregroundStyle(color)
                Spacer()
                if let e = casa.e(v.e) { Text(Fmt.hace(e.cambio)).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    /// Un desvío del vigilante con su destino: luces, alarma, agua; lo demás (caldera, consumo…) queda como texto.
    @ViewBuilder private func desvio(_ x: String, _ cfg: Manifiesto.CasaModo) -> some View {
        let t = Label(x.prefix(1).uppercased() + x.dropFirst(), systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.hogar("amber"))
        if x.contains("luz") || x.contains("luces") {
            NavigationLink { LucesView() } label: { t }
        } else if x.contains("alarma") {
            NavigationLink { ScrollView { PanelAlarma().padding() }.navigationTitle("Alarma") } label: { t }
        } else if x.contains("agua"), let a = cfg.agua {
            NavigationLink { ScrollView { PanelAgua(entidad: a).padding() }.navigationTitle("Agua") } label: { t }
        } else {
            t
        }
    }
}

/// Con la casa cerrada, arriba del Inicio: «Casa cerrada · todo en orden» o los desvíos de ahora (sensor.casa_vigilante).
struct VigilanteCasa: View {
    @Environment(Casa.self) private var casa
    @State private var hoja = false

    var body: some View {
        if let cfg = casa.manifiesto?.casa_modo, casa.e(cfg.e)?.estado == "Cerrada" {
            let v = casa.e(cfg.vigilante)
            let d = (v?.attrs["desvios"] as? [String]) ?? []
            let cerrando = (v?.attrs["cerrando"] as? Bool) ?? false
            let color: Color = d.isEmpty ? .hogar("indigo") : .hogar("amber")
            Button { hoja = true } label: {
                Tarjeta(padding: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: d.isEmpty ? "lock.shield.fill" : "exclamationmark.shield.fill")
                            .font(.title3).foregroundStyle(color)
                            .frame(width: 36, height: 36).background(color.opacity(0.15), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cerrando ? "Cerrando la casa…" : d.isEmpty ? "Casa cerrada · todo en orden"
                                 : "Casa cerrada · \(d.count) \(d.count == 1 ? "desvío" : "desvíos")")
                                .font(.subheadline.weight(.semibold))
                            if !d.isEmpty {
                                Text(d.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.tocable)
            .sheet(isPresented: $hoja) { CasaModoHoja().presentationDetents([.medium, .large]).hojaOpaca() }
        }
    }
}
