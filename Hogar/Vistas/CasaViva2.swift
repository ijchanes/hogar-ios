import SwiftUI
import UIKit

// 1.60.0 (2026-12-07, fases 3 y 4 de PLAN-IPAD-VIVO, también en el iPhone): el otro sitio en miniatura (3), gestos de dos
// dedos sobre el plano (9), «pregúntale a la casa» (11) y la tarjeta del mes (12).

// MARK: - El otro sitio en miniatura (idea 3)

/// Lee el plano y el estado del otro sitio (Terralta ↔ Marbella) con la conexión de los widgets: manifiesto una vez al día,
/// estados (puertas y ventanas del plano, alarma, personas, luces) cada 2 min mientras se ve.
@MainActor @Observable
final class OtroSitio {
    static let shared = OtroSitio()
    private(set) var sitio: Sitio?
    private(set) var plano: Manifiesto.Plano?
    private(set) var resumen: Manifiesto.Resumen?
    private(set) var estados: [String: String] = [:]
    @ObservationIgnored private var cargadoEl: [String: Date] = [:]

    func vigilar(desde actual: Sitio) async {
        guard let otro = Sitio.todos.first(where: { $0.id != actual.id }) else { return }
        if sitio?.id != otro.id { sitio = otro; plano = nil; resumen = nil; estados = [:] }
        while !Task.isCancelled {
            if plano == nil || (cargadoEl[otro.id] ?? .distantPast) < .now.addingTimeInterval(-86400),
               let d = await Lector.manifiestoCrudo(otro), let m = try? JSONDecoder().decode(Manifiesto.self, from: d) {
                plano = m.plano; resumen = m.resumen; cargadoEl[otro.id] = .now
            }
            if let pl = plano {
                let vanos = (pl.ventanas ?? []).compactMap(\.e).filter { !$0.isEmpty }
                let ids = vanos + [resumen?.alarma, resumen?.personas, resumen?.luces, resumen?.temp].compactMap { $0 }
                if let e = await Lector.estadosDe(otro, ids) { estados = e }
            }
            try? await Task.sleep(for: .seconds(120))
        }
    }
}

/// Franja del otro sitio, bajo el plano (1.60.1, dueño: «las imágenes de los dos planos se superponen»): su plano chico a la
/// izquierda (puertas y ventanas en vivo) y al lado nombre, alarma, personas y luces. Tocarla cambia de sitio.
struct OtroSitioMini: View {
    @Environment(Casa.self) private var casa
    private let otro = OtroSitio.shared
    var alto: CGFloat = 64

    var body: some View {
        Group {
            if let s = otro.sitio, let pl = otro.plano {
                Button { Task { await casa.cambiarSitio(s) } } label: {
                    HStack(spacing: 12) {
                        PlanoIso(plano: pl, ventanas: pl.ventanas, abierta: { otro.estados[$0] == "on" }, maxAncho: alto * 1.9, nombres: false)
                            .frame(width: alto * 1.9, height: alto)
                            .allowsHitTesting(false)
                            .environment(\.colorScheme, .dark)
                            .padding(4)
                            .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.nombre).font(.headline)
                            HStack(spacing: 10) {
                                if let a = otro.resumen?.alarma, let est = otro.estados[a] {
                                    Label(est.hasPrefix("armed") ? "Armada" : "Sin armar",
                                          systemImage: est.hasPrefix("armed") ? "lock.shield.fill" : "shield.slash")
                                        .foregroundStyle(est.hasPrefix("armed") ? Color.hogar("green") : .secondary)
                                }
                                if let p = otro.resumen?.personas, let n = otro.estados[p].flatMap(Double.init) {
                                    Label("\(Int(n))", systemImage: "person.fill")
                                }
                                if let l = otro.resumen?.luces, let n = otro.estados[l].flatMap(Double.init) {
                                    Label("\(Int(n))", systemImage: n > 0 ? "lightbulb.fill" : "lightbulb")
                                        .foregroundStyle(n > 0 ? Color.hogar("amber") : .secondary)
                                }
                            }
                            .font(.subheadline.weight(.medium))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
                .accessibilityLabel("Ver \(s.nombre)")
            } else {
                Color.clear.frame(height: 0)   // con algo que dibujar, para que corra el .task
            }
        }
        .task(id: casa.sitio.id) { await otro.vigilar(desde: casa.sitio) }
    }
}

// MARK: - Gestos de dos dedos sobre el plano (idea 9)

/// Instala en la ventana dos deslizamientos de dos dedos (arriba / abajo) que solo cuentan si empiezan dentro de esta vista;
/// no bloquea los toques de un dedo (tocar una pieza sigue igual).
struct DosDedos: UIViewRepresentable {
    let alDeslizar: (CGPoint, Bool) -> Void   // punto en la vista, true = hacia arriba

    final class Vista: UIView, UIGestureRecognizerDelegate {
        var alDeslizar: ((CGPoint, Bool) -> Void)?
        private var propios: [UISwipeGestureRecognizer] = []
        override func didMoveToWindow() {
            super.didMoveToWindow()
            propios.forEach { $0.view?.removeGestureRecognizer($0) }
            propios = []
            guard let w = window else { return }
            for dir in [UISwipeGestureRecognizer.Direction.up, .down] {
                let g = UISwipeGestureRecognizer(target: self, action: #selector(deslizo(_:)))
                g.direction = dir; g.numberOfTouchesRequired = 2; g.cancelsTouchesInView = false; g.delegate = self
                w.addGestureRecognizer(g); propios.append(g)
            }
        }
        @objc func deslizo(_ g: UISwipeGestureRecognizer) {
            let p = g.location(in: self)
            guard bounds.contains(p) else { return }
            alDeslizar?(p, g.direction == .up)
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otro: UIGestureRecognizer) -> Bool { true }
    }

    func makeUIView(context: Context) -> Vista { let v = Vista(); v.isUserInteractionEnabled = false; v.alDeslizar = alDeslizar; return v }
    func updateUIView(_ v: Vista, context: Context) { v.alDeslizar = alDeslizar }
}

extension Casa {
    /// Dos dedos hacia abajo sobre una pieza: apaga sus luces. Hacia arriba: «leer» (80 % y luz cálida donde se puede).
    func gestoPieza(_ id: String, arriba: Bool) {
        guard let p = manifiesto?.piezas.first(where: { $0.id == id }), !p.luces.isEmpty else { return }
        for l in p.luces {
            if arriba { servicio("light", "turn_on", entidad: l.e, datos: ["brightness_pct": 80, "color_temp_kelvin": 3000]) }
            else { servicio("homeassistant", "turn_off", entidad: l.e) }
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Pregúntale a la casa (idea 11)

/// Una pregunta en lenguaje natural al agente «Casa (GPU Mac)» de HA (Ollama en el Mac Studio, con los datos de la casa en
/// su prompt y acceso de lectura a las entidades expuestas). Sin el agente (Marbella) contesta el Assist de HA.
/// El micrófono es el dictado del teclado: no hace falta pedir permisos nuevos.
struct PreguntaCasa: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    @State private var texto = ""
    @State private var conversacion: [Consulta] = []
    /// 1.60.1 (dueño: «con historial; si no, cuando lo vuelvo a revisar el dato sale mal»): las consultas quedan guardadas por
    /// sitio (las últimas 40) con la hora de la respuesta: al volver se ve de cuándo es cada dato
    struct Consulta: Codable, Hashable { var pregunta: String; var respuesta: String?; var hora: Date; var error = false }
    private var clave: String { "pregunta.historial.\(casa.sitio.id)" }
    @State private var idConversacion: String?
    @FocusState private var foco: Bool
    static let sugerencias = ["¿Cuánto llevamos gastado este mes?", "¿Quién está en casa?", "¿Hay ventanas abiertas?", "¿Cómo está el clima adentro?"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if conversacion.isEmpty {
                        Text("Pregunta lo que quieras saber de la casa.").font(.title3).foregroundStyle(.secondary)
                        FlowSugerencias(textos: Self.sugerencias) { preguntar($0) }
                    }
                    ForEach(Array(conversacion.enumerated()), id: \.offset) { _, c in
                        Text(c.hora, format: .dateTime.weekday(.abbreviated).day().hour().minute())
                            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        Text(c.pregunta).font(.headline)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Group {
                            if let r = c.respuesta { Text(r).font(.body).foregroundStyle(c.error ? Color.hogar("red") : .primary) }
                            else { HStack(spacing: 8) { ProgressView(); Text("Pensando…").foregroundStyle(.secondary) } }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    TextField("Pregúntale a la casa", text: $texto, axis: .vertical)
                        .lineLimit(1...3).focused($foco).submitLabel(.send).onSubmit { preguntar(texto) }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                    Button { preguntar(texto) } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)) }
                        .disabled(texto.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding()
                .background(.bar)
            }
            .navigationTitle("Pregúntale a la casa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !conversacion.isEmpty { Button("Borrar", role: .destructive) { conversacion = []; guardar() } }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Listo") { cerrar() } }
            }
            .defaultScrollAnchor(.bottom)
            .onAppear {
                if let d = UserDefaults.standard.data(forKey: clave), let h = try? JSONDecoder().decode([Consulta].self, from: d) { conversacion = h }
                foco = true
            }
        }
    }

    private func preguntar(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        texto = ""
        conversacion.append(Consulta(pregunta: q, respuesta: nil, hora: .now))
        let i = conversacion.count - 1
        Task {
            // 1.60.2: Claude Haiku (agente_casa.py, 1–3 s) y, si falla (sin internet), Qwen en el Mac (solo Terralta) y el Assist de HA
            let agentes = ["conversation.casa_claude"] + (casa.sitio.id == "terralta" ? ["conversation.casa_gpu_mac"] : []) + ["conversation.home_assistant"]
            var ultimoError: Error?
            conversacion[i].respuesta = nil
            for agente in agentes {
                var msg: [String: Any] = ["type": "conversation/process", "text": q, "agent_id": agente, "language": "es"]
                if let idConversacion, agente == "conversation.casa_claude" { msg["conversation_id"] = idConversacion }
                do {
                    let r = try await casa.comando(msg) as? [String: Any]
                    let resp = r?["response"] as? [String: Any]
                    let habla = (resp?["speech"] as? [String: Any])?["plain"] as? [String: Any]
                    // un agente caído responde con response_type «error» (p. ej. Claude sin internet): se prueba el siguiente
                    guard let texto = habla?["speech"] as? String, resp?["response_type"] as? String != "error" else { continue }
                    if agente == "conversation.casa_claude" { idConversacion = r?["conversation_id"] as? String }
                    conversacion[i].respuesta = texto
                    conversacion[i].error = false
                    break
                } catch { ultimoError = error }
            }
            if conversacion[i].respuesta == nil {
                // 1.60.1 (error en el iPad sin detalle): se muestra lo que dijo HA o la conexión
                conversacion[i].respuesta = "No pude preguntarle a la casa: \(ultimoError?.localizedDescription ?? "ningún agente respondió")."
                conversacion[i].error = true
            }
            conversacion[i].hora = .now
            guardar()
        }
    }

    private func guardar() {
        UserDefaults.standard.set(try? JSONEncoder().encode(Array(conversacion.suffix(40))), forKey: clave)
    }
}

/// Sugerencias en cápsulas que saltan de línea.
struct FlowSugerencias: View {
    let textos: [String]
    let tocar: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(textos, id: \.self) { t in
                Button { tocar(t) } label: {
                    Text(t).font(.subheadline).padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Color.accentColor.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.tocable)
            }
        }
    }
}

// MARK: - Tarjeta del mes (idea 12)

/// Del 1 al 7 de cada mes: el mes que terminó contra el mismo mes del año anterior. Luz: kWh del medidor (estadística) y, sin
/// historia en HA, lo de las boletas prorrateado por días; gas y agua: boletas prorrateadas. Se puede compartir como imagen.
struct TarjetaMes: View {
    @Environment(Casa.self) private var casa
    @State private var filas: [Fila] = []
    @State private var imagen: UIImage?
    /// 1.60.3: vive en Resumen (siempre visible); en el Inicio contaminaba (dueño, 7-dic)
    var forzar = true

    struct Fila: Hashable { let icono, nombre, unidad: String; let ahora: Double; let antes: Double?; let color: String }

    private static var mes: DateInterval? {
        let cal = Calendar.current
        guard let inicioEste = cal.dateInterval(of: .month, for: .now)?.start,
              let pasado = cal.dateInterval(of: .month, for: inicioEste.addingTimeInterval(-3600)) else { return nil }
        return pasado
    }
    static var nombreMes: String {
        guard let m = mes else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "es_CL"); f.dateFormat = "LLLL yyyy"
        return f.string(from: m.start).capitalized
    }

    var body: some View {
        Group {
            if !filas.isEmpty {
                VStack(alignment: .trailing, spacing: 8) {
                    contenido
                    compartir   // 1.60.3: con nombre (el ícono solo no se entendía): manda la tarjeta como imagen
                }
            } else { Color.clear.frame(height: 0) }
        }
        .task(id: casa.sitio.id) { await cargar() }
    }

    private var contenido: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Icono(nombre: "mdi:calendar-check", tam: 22).foregroundStyle(Color.hogar("indigo"))
                Text(Self.nombreMes).font(.title3.bold())
                Spacer()
            }
            GrillaFichas {
                ForEach(filas, id: \.self) { f in
                    Ficha(icono: f.icono, valor: "\(Fmt.num(f.ahora, f.ahora < 100 ? 1 : 0)) \(f.unidad)",
                          etiqueta: f.antes.map { a in
                              let d = a > 0 ? (f.ahora - a) / a * 100 : 0
                              return "\(f.nombre) · \(d >= 0 ? "+" : "")\(Int(d.rounded())) % vs. \(Calendar.current.component(.year, from: .now) - 1 - (Calendar.current.component(.month, from: .now) == 1 ? 1 : 0))"
                          } ?? f.nombre,
                          color: .hogar(f.color))
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder private var compartir: some View {
        if let imagen {
            ShareLink(item: Image(uiImage: imagen), preview: SharePreview("\(casa.sitio.nombre) · \(Self.nombreMes)", image: Image(uiImage: imagen))) {
                Label("Compartir el mes como imagen", systemImage: "square.and.arrow.up").font(.subheadline)
            }
        }
    }

    private func cargar() async {
        let dia = Calendar.current.component(.day, from: .now)
        guard forzar || dia <= 7, let mes = Self.mes, let m = casa.manifiesto else { filas = []; return }
        let anioAntes = Calendar.current.date(byAdding: .year, value: -1, to: mes.start).flatMap { Calendar.current.dateInterval(of: .month, for: $0) }
        var out: [Fila] = []
        let bol = m.consumos?.boletas ?? [:]
        // luz: la estadística del medidor (kWh por mes) y, si no alcanza el año anterior, las boletas
        if let id = m.energia.red_kwh {
            let pts = (await casa.estadisticas([id], desde: (anioAntes?.start ?? mes.start).addingTimeInterval(-86400), periodo: "month", tipo: "change", crudo: true))[id] ?? []
            let enMes: (DateInterval?) -> Double? = { iv in iv.flatMap { iv in pts.first { abs($0.t.timeIntervalSince(iv.start)) < 86400 * 2 }?.v } }
            if let ahora = enMes(mes) {
                out.append(Fila(icono: "mdi:flash", nombre: "luz", unidad: "kWh", ahora: ahora,
                                antes: enMes(anioAntes) ?? anioAntes.flatMap { Self.prorrateo(bol["luz"], $0) }, color: "amber"))
            }
        }
        for (k, icono, color) in [("gas", "mdi:fire", "orange"), ("agua", "mdi:water", "blue")] {
            if let b = bol[k], let ahora = Self.prorrateo(b, mes) {
                out.append(Fila(icono: icono, nombre: k, unidad: b.unidad, ahora: ahora, antes: anioAntes.flatMap { Self.prorrateo(b, $0) }, color: color))
            }
        }
        filas = out
        imagen = ImageRenderer(content: contenido.frame(width: 420).environment(casa).padding(10).background(Color(uiColor: .systemGroupedBackground))).uiImage
    }

    /// Lo de un mes según las boletas: cada boleta aporta lo suyo por día de traslape; nil si las boletas no cubren el mes.
    static func prorrateo(_ b: Manifiesto.Consumos.Boletas?, _ mes: DateInterval) -> Double? {
        guard let b else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = .current
        var total = 0.0, cubierto = 0.0
        for x in b.b {
            guard let d = f.date(from: x.d), let h = f.date(from: x.h), h > d else { continue }
            let ini = max(d, mes.start), fin = min(h, mes.end)
            guard fin > ini else { continue }
            let frac = fin.timeIntervalSince(ini) / h.timeIntervalSince(d)
            total += x.q * frac; cubierto += fin.timeIntervalSince(ini)
        }
        return cubierto >= mes.duration * 0.8 ? total : nil
    }
}

// MARK: - Resumen (1.60.3, dueño: «ese insight debiera estar en un tab de insights; contamina mucho el landing»)

/// Los datos para mirar con calma, fuera del Inicio: el mes que terminó contra el año anterior y las últimas 24 h de consumo
/// (el anillo abre Energía). Se llega desde el menú (Más / menú lateral de la pared).
struct ResumenView: View {
    @State private var energia = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TarjetaMes()
                Button { energia = true } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Últimas 24 horas").font(.title3.bold())
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        HStack { Spacer(); RelojEnergia(tam: 200); Spacer() }
                    }
                    .padding(14)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tocable)
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Insights")
        .navigationDestination(isPresented: $energia) { Pestanas.pantalla("energia") }
    }
}
