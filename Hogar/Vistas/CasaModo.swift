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
        // llegada programada (1.3.0): la píldora dice «Llega 16:30» en naranjo
        let llega = cfg?.llegada.flatMap { l in casa.e(l.programada)?.estado == "on" ? Llegada.fecha(casa, l) : nil }
        let color: Color = llega != nil ? .hogar("orange") : cerrada ? .hogar("indigo") : .hogar("green")
        Button { hoja = true } label: {
            VStack(spacing: 1) {
                Text(casa.sitio.nombre).font(.headline)
                HStack(spacing: 3) {
                    Image(systemName: llega != nil ? "car.fill" : cerrada ? "lock.fill" : "house.fill").font(.system(size: 9, weight: .bold))
                    Text(llega.map { "Llega \(Llegada.hora($0))" } ?? (cerrada ? "Cerrada" : "Habitada")).font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.white)   // 1.18.1: sólida, legible sobre el cielo (índigo al 15 % no se leía en oscuro)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(color.opacity(0.9), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(casa.sitio.nombre), casa \(cerrada ? "cerrada" : "habitada")")
        .task {   // DEBUG (capturas): HOGAR_HOJA=casa abre la hoja
            guard ProcessInfo.processInfo.environment["HOGAR_HOJA"] == "casa" else { return }
            try? await Task.sleep(for: .seconds(3)); hoja = true
        }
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
                    // llegada programada (2026-11-24): solo con la casa cerrada y para el administrador (decisión del dueño)
                    if cerrada, casa.esAdmin, let l = cfg.llegada { Llegada(cfg: l) }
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

/// Llegada programada (2026-11-24, pedido del dueño: «abre Marbella para llegar a las 16:30»). HA: casa_modo.py → llegada():
/// calefacción con el anticipo aprendido (termico.py), A/C 30 min antes (Terralta), alarma 5 min antes si vienes en camino
/// (anillos de 80/25 km de la geocerca), vuelve a cerrarse si en 2 h no llega nadie.
struct Llegada: View {
    @Environment(Casa.self) private var casa
    let cfg: Manifiesto.CasaModo.Llegada
    @State private var hora = Llegada.sugerida()

    static func fecha(_ casa: Casa, _ l: Manifiesto.CasaModo.Llegada) -> Date? {
        (casa.e(l.e)?.attrs["timestamp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
    }
    static func hora(_ d: Date) -> String {
        let cal = Calendar.current
        return (cal.isDateInToday(d) ? "" : cal.isDateInTomorrow(d) ? "mañana " : d.formatted(.dateTime.day().month()) + " ") + Fmt.hora24(d)
    }
    /// en 2 h, redondeado a los 15 min
    static func sugerida() -> Date {
        let t = Date().addingTimeInterval(2 * 3600).timeIntervalSince1970
        return Date(timeIntervalSince1970: (t / 900).rounded(.up) * 900)
    }
    /// la hora elegida: si ya pasó hoy, es mañana
    private var destino: Date {
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute], from: hora)
        var d = cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: Date()) ?? hora
        if d < Date() { d = cal.date(byAdding: .day, value: 1, to: d) ?? d }
        return d
    }

    var body: some View {
        let prog = casa.e(cfg.programada)?.estado == "on"
        let ant = casa.e(cfg.anticipo)
        let calentar = (ant?.attrs["calentar"] as? Bool) ?? false
        let medido = (ant?.attrs["medido"] as? Bool) ?? true
        let minutos = max(30, ant?.numero ?? 0)
        Section {
            if prog, let f = Llegada.fecha(casa, cfg) {
                let prep = casa.e(cfg.preparando)?.estado == "on"
                let camino = casa.e(cfg.camino)?.estado == "on"
                Label("Llegada \(Llegada.hora(f))", systemImage: "car.fill").font(.headline).foregroundStyle(Color.hogar("orange"))
                if prep { Label("Preparando la casa", systemImage: "hourglass").foregroundStyle(.secondary) }
                Label(camino ? "Vienes en camino" : "Todavía no te veo en camino",
                      systemImage: camino ? "location.fill" : "location.slash").foregroundStyle(camino ? Color.hogar("green") : .secondary)
                plan(f, calentar: calentar, minutos: minutos, medido: medido)
                Button(role: .destructive) {
                    casa.servicio("script", "turn_on", entidad: cfg.cancelar)
                    casa.registrarCambio("canceló la llegada")
                } label: { Label("Cancelar llegada", systemImage: "xmark.circle") }
            } else {
                DatePicker("Llegar a las", selection: $hora, displayedComponents: .hourAndMinute)
                plan(destino, calentar: calentar, minutos: minutos, medido: medido)
                Button {
                    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:00"
                    casa.servicio("script", "casa_programar", datos: ["llegada": f.string(from: destino)])
                    casa.registrarCambio("programó la llegada para las \(Llegada.hora(destino))")
                } label: {
                    Label("Abrir para llegar a las \(Llegada.hora(destino))", systemImage: "car.fill").font(.headline).frame(maxWidth: .infinity)
                }
                .botonVidrio(true).tint(Color.hogar("orange")).listRowBackground(Color.clear)
            }
        } header: {
            Text("Llegada")
        } footer: {
            NotaInfo(texto: "La calefacción parte con lo que tarda la casa en calentar (aprendido de cada encendido). La alarma se "
                     + "desarma unos minutos antes solo si la app te ve en camino (cruzaste los 80 o 25 km); si no, sigue armada y te "
                     + "pregunta. Si en 2 h no llega nadie, la casa vuelve a cerrarse.")
        }
    }

    @ViewBuilder private func plan(_ f: Date, calentar: Bool, minutos: Double, medido: Bool) -> some View {
        if calentar {
            Label("Calefacción desde las \(Fmt.hora24(f.addingTimeInterval(-minutos * 60))) · \(TermicoTarjeta.duracion(minutos))"
                  + (medido ? "" : " (estimado: aún sin calentamientos medidos)"), systemImage: "flame")
                .font(.subheadline).foregroundStyle(.secondary)
        } else {
            Label("Calefacción: la casa ya está a temperatura", systemImage: "flame").font(.subheadline).foregroundStyle(.secondary)
        }
        if cfg.frio == true {
            Label("A/C desde las \(Fmt.hora24(f.addingTimeInterval(-30 * 60))) si hace calor", systemImage: "snowflake")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        Label("Alarma: se desarma \(cfg.desarma_min ?? 5) min antes si vienes en camino", systemImage: "lock.open")
            .font(.subheadline).foregroundStyle(.secondary)
    }
}

/// Calefacción (Clima): cuánto tarda la casa en llegar a la consigna y con cuántos calentamientos medidos (termico.py).
struct CalentarCasaFila: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        if let l = casa.manifiesto?.casa_modo?.llegada, let a = casa.e(l.anticipo) {
            let n = (casa.manifiesto?.termico ?? [:]).values.reduce(into: Set<String>()) { $0.insert($1) }
                .compactMap { casa.e($0)?.num("calentamientos") }.reduce(0, +)
            let calentar = (a.attrs["calentar"] as? Bool) ?? false
            HStack(spacing: 12) {
                Image(systemName: "timer").font(.title3).foregroundStyle(Color.hogar("orange"))
                    .frame(width: 36, height: 36).background(Color.hogar("orange").opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(calentar ? "Calentar la casa: \(TermicoTarjeta.duracion(a.numero ?? 0))" : "La casa está a temperatura")
                        .font(.subheadline.weight(.semibold))
                    Text(n > 0 ? "\(Int(n)) \(n == 1 ? "calentamiento medido" : "calentamientos medidos")" : "Aún sin calentamientos medidos")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                InfoBoton(texto: "Cada vez que la calefacción pide calor se guarda cuánto subió cada pieza, en cuánto tiempo y con qué "
                          + "temperatura afuera, sin olvidarlo al cambiar de temporada. Con eso la llegada programada sabe a qué hora "
                          + "prender. Sin mediciones se supone 2 h.", titulo: "Tiempo para calentar")
            }
            .task { await casa.suscribirExtra([l.anticipo] + Array(Set((casa.manifiesto?.termico ?? [:]).values))) }
        }
    }
}
