import SwiftUI

/// Bandeja de avisos (2026-11-14, pedido del dueño): cada aviso de la Actividad se abre en un lector con el mensaje
/// completo, y se puede borrar de a uno o todos. Los avisos viven en el registro de HA (logbook de
/// input_boolean.hogar_avisos), que no se puede editar: «borrar» es local del teléfono, por sitio — una lista de
/// avisos borrados y una fecha de «borrar todo» (lo anterior a esa fecha no se muestra), en UserDefaults.
@Observable @MainActor
final class BandejaAvisos {
    static let shared = BandejaAvisos()
    private let d = UserDefaults.standard
    private(set) var borrados: [String: Set<String>] = [:]
    private(set) var limpio: [String: Date] = [:]

    init() {
        for (k, v) in (d.dictionary(forKey: "avisos.borrados") as? [String: [String]]) ?? [:] { borrados[k] = Set(v) }
        for (k, v) in (d.dictionary(forKey: "avisos.limpio") as? [String: Double]) ?? [:] { limpio[k] = Date(timeIntervalSince1970: v) }
    }

    static func clave(_ ev: Casa.Evento) -> String {
        "\(Int(ev.cuando.timeIntervalSince1970))|\((ev.mensaje ?? ev.nombre).prefix(120))"
    }

    func visibles(_ sitio: String, _ evs: [Casa.Evento]) -> [Casa.Evento] {
        let b = borrados[sitio] ?? [], l = limpio[sitio] ?? .distantPast
        return evs.filter { $0.cuando > l && !b.contains(Self.clave($0)) }
    }

    func borrar(_ sitio: String, _ ev: Casa.Evento) {
        borrados[sitio, default: []].insert(Self.clave(ev))
        guardar()
    }

    func borrarTodo(_ sitio: String, hasta: Date = Date()) {
        limpio[sitio] = hasta
        borrados[sitio] = []          // lo anterior ya queda tapado por la fecha
        guardar()
    }

    func restaurar(_ sitio: String) {
        limpio[sitio] = nil; borrados[sitio] = nil
        guardar()
    }

    func hayBorrados(_ sitio: String) -> Bool { limpio[sitio] != nil || !(borrados[sitio] ?? []).isEmpty }

    private func guardar() {
        d.set(borrados.mapValues { Array($0) }, forKey: "avisos.borrados")
        d.set(limpio.mapValues { $0.timeIntervalSince1970 }, forKey: "avisos.limpio")
    }

    /// «🧊 Refrigerador Bar (terraza): anomalía» → (emoji, «Refrigerador Bar (terraza)», «anomalía»).
    static func partes(_ ev: Casa.Evento) -> (simbolo: String?, titulo: String, tipo: String?) {
        var t = ev.nombre.trimmingCharacters(in: .whitespaces)
        var simbolo: String?
        if let c = t.first, c.unicodeScalars.first?.properties.isEmojiPresentation == true || (c.unicodeScalars.count > 1 && c.unicodeScalars.first?.properties.isEmoji == true) {
            simbolo = String(c); t = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        if let r = t.range(of: ": ", options: .backwards) {
            return (simbolo, String(t[..<r.lowerBound]), String(t[r.upperBound...]))
        }
        return (simbolo, t.isEmpty ? "Aviso" : t, nil)
    }
}

/// Lector de un aviso: título, cuándo, mensaje completo (seleccionable), copiar y borrar.
struct LectorAviso: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let evento: Casa.Evento
    var activo = false   // alerta vigente (sensor.hogar_atencion): no se borra, se resuelve sola
    @State private var anotado = false
    @State private var verPlanta: Manifiesto.Planta?

    /// «Ficus pide agua» → la planta (2026-11-15: el aviso trae «La regué»)
    private func planta(_ titulo: String) -> Manifiesto.Planta? {
        guard titulo.contains("pide agua") else { return nil }
        return casa.manifiesto?.plantas?.first { titulo.hasPrefix($0.nombre) }
    }

    var body: some View {
        let p = BandejaAvisos.partes(evento)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 12) {
                        Group {
                            if let s = p.simbolo { Text(s).font(.title2) }
                            else { Icono(nombre: activo ? "mdi:alert-circle-outline" : "mdi:bell-outline", tam: 22)
                                .foregroundStyle(Color.hogar(activo ? "amber" : "blue")) }
                        }
                        .frame(width: 44, height: 44)
                        .background(Color.hogar(activo ? "amber" : "blue").opacity(0.15), in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.titulo).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                            if let t = p.tipo {
                                Text(t.capitalized(with: Locale(identifier: "es")))
                                    .font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color.hogar(t.contains("normal") ? "green" : "orange").opacity(0.18), in: Capsule())
                                    .foregroundStyle(Color.hogar(t.contains("normal") ? "green" : "orange"))
                            }
                        }
                    }
                    Label {
                        if activo { Text("Activa ahora") }
                        else { Text("\(evento.cuando.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())) · \(Fmt.hace(evento.cuando))") }
                    } icon: { Image(systemName: "clock") }
                    .font(.subheadline).foregroundStyle(.secondary)
                    Divider()
                    // con formato (2026-11-16, pedido del dueño: «la vista de HAOS es lo que espero»): negritas, viñetas y párrafos
                    TextoAvisoVista(texto: evento.mensaje ?? evento.nombre)
                    if let pl = planta(p.titulo) {
                        VStack(spacing: 10) {
                            Button {
                                HojaRiego.anotar(casa, pl)
                                withAnimation { anotado = true }
                            } label: {
                                Label(anotado ? "Anotado" : pl.accionRiego, systemImage: anotado ? "checkmark" : "drop.fill")
                                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent).tint(Color.hogar("blue")).disabled(anotado)
                            Button { verPlanta = pl } label: {
                                Label("Ver \(pl.articulo == "del" ? "el" : "la") \(pl.nombre.lowercased())", systemImage: "leaf")
                                    .frame(maxWidth: .infinity).padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(20).padding(.bottom, 60)   // que el botón de borrar no tape el final
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Aviso").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $verPlanta) { pl in PlantaHoja(entidad: pl.e) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { UIPasteboard.general.string = "\(evento.nombre)\n\(evento.mensaje ?? "")" } label: { Image(systemName: "doc.on.doc") }
                        .accessibilityLabel("Copiar")
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Listo") { cerrar() } }
                if !activo {
                    ToolbarItem(placement: .bottomBar) {
                        Button(role: .destructive) {
                            BandejaAvisos.shared.borrar(casa.sitio.id, evento); cerrar()
                        } label: { Label("Borrar aviso", systemImage: "trash").labelStyle(.titleAndIcon) }.tint(.red)
                    }
                }
            }
        }
    }
}

/// Todos los avisos de 72 h: tocar abre el lector, deslizar borra, «Borrar todo» limpia la bandeja.
struct ListaAvisos: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let avisos: [Casa.Evento]
    var activas: [String] = []
    @State private var abierto: Casa.Evento?
    @State private var confirmar = false

    var body: some View {
        let b = BandejaAvisos.shared
        let sitio = casa.sitio.id
        let lista = b.visibles(sitio, avisos)
        NavigationStack {
            List {
                if !activas.isEmpty {
                    Section("Activas ahora") {
                        ForEach(activas, id: \.self) { a in
                            Label(a, systemImage: "exclamationmark.circle").foregroundStyle(Color.hogar("amber"))
                        }
                    }
                }
                Section {
                    if lista.isEmpty { Text("Sin avisos.").foregroundStyle(.secondary) }
                    ForEach(lista) { ev in
                        Button { abierto = ev } label: { FilaAviso(evento: ev) }.buttonStyle(.tocable)
                            .swipeActions { Button(role: .destructive) { withAnimation { b.borrar(sitio, ev) } } label: { Label("Borrar", systemImage: "trash") } }
                    }
                } header: { Text("Últimas 72 horas") }
                  footer: {
                    if b.hayBorrados(sitio) {
                        Button("Mostrar los borrados") { withAnimation { b.restaurar(sitio) } }.font(.footnote)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Avisos")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Borrar todo", role: .destructive) { confirmar = true }.tint(.red).disabled(lista.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Listo") { cerrar() } }
            }
            .confirmationDialog("¿Borrar los \(lista.count) avisos?", isPresented: $confirmar, titleVisibility: .visible) {
                Button("Borrar todo", role: .destructive) { withAnimation { b.borrarTodo(sitio) } }
            } message: { Text("Se ocultan en este teléfono; los nuevos seguirán llegando.") }
            .sheet(item: $abierto) { LectorAviso(evento: $0).presentationDetents([.medium, .large]).hojaOpaca() }
        }
    }
}

/// Fila de aviso: título (dispositivo) en negrita, mensaje en 2 líneas, hora a la derecha.
struct FilaAviso: View {
    let evento: Casa.Evento
    var body: some View {
        let p = BandejaAvisos.partes(evento)
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let s = p.simbolo { Text(s).font(.body) }
                else { Icono(nombre: "mdi:bell-outline", tam: 17).foregroundStyle(Color.hogar("blue")) }
            }
            .frame(width: 32, height: 32).background(Color.hogar("blue").opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(p.titulo).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(TextoAviso.plano(evento.mensaje ?? evento.nombre)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 0) {
                Text(evento.cuando, format: .dateTime.hour().minute()).font(.caption.weight(.medium))
                Text(Fmt.hace(evento.cuando)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}


/// Texto de un aviso (suele venir en Markdown: el resumen del homelab, Watchtower…): en el lector, con formato como la
/// notificación de HA; en las listas, plano (sin asteriscos ni viñetas) para el resumen de dos líneas.
enum TextoAviso {
    static func formateado(_ s: String) -> AttributedString {
        // viñetas Markdown → «•»; títulos «#» → negrita; el resto inline (negrita, cursiva, código, enlaces) conservando saltos
        let lineas = s.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map { l -> String in
            var t = String(l)
            let sangria = t.prefix { $0 == " " }.count
            let r = t.drop { $0 == " " }
            if r.hasPrefix("- ") || r.hasPrefix("* ") || r.hasPrefix("+ ") {
                t = String(repeating: "  ", count: sangria / 2) + "•  " + r.dropFirst(2)
            } else if r.hasPrefix("#") {
                t = "**" + r.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) + "**"
            }
            return t
        }
        let md = lineas.joined(separator: "\n")
        return (try? AttributedString(markdown: md, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }

    static func plano(_ s: String) -> String {
        String(formateado(s).characters).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.hasPrefix("•") ? String($0.dropFirst()).trimmingCharacters(in: .whitespaces) : $0 }
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}


/// Lector del aviso: un bloque por línea; las viñetas con sangría colgante (como la notificación de HA).
struct TextoAvisoVista: View {
    let texto: String
    var body: some View {
        let lineas = texto.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(lineas.enumerated()), id: \.offset) { _, l in
                let r = l.drop { $0 == " " }
                if r.isEmpty { EmptyView() }
                else if r.hasPrefix("- ") || r.hasPrefix("* ") || r.hasPrefix("+ ") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.secondary)
                        Text(TextoAviso.formateado(String(r.dropFirst(2)))).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, l.count - r.count > 0 ? 18 : 4)
                } else {
                    Text(TextoAviso.formateado(String(r))).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, lineas.first == l ? 0 : 4)
                }
            }
        }
        .font(.body).lineSpacing(2).textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
