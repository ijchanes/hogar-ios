import SwiftUI

/// Docker del NAS (1.5.0, 2026-11-24, pedido del dueño: «los Docker solo aparecen como una cantidad corriendo, no veo el
/// módulo de gestión»). Reemplaza a la vista web «docker» (sus gráficos siguen a un toque, al final).
///
/// Datos: `sensor.docker_nas` (mqtt-publisher cada 60 s: Glances + Arcane; cada contenedor con estado, CPU, RAM, uptime,
/// stack de compose e imagen). Acciones, solo el administrador: `script.hogar_docker_accion` con respuesta (reiniciar,
/// iniciar, detener, actualizar, logs). El NAS ejecuta con una key de Arcane acotada; los que cortarían la propia app
/// (`no_detener`: Cloudflare, NPM, el publicador…) no se detienen, solo se reinician.
///
/// Punto a la derecha de cada fila (pedido del dueño): verde = imagen al día, ámbar = hay actualización, gris = versión fija
/// (excluido de Watchtower a propósito: la app tampoco lo cuenta como pendiente ni ofrece actualizarlo; 1.5.1).
struct DockerView: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav: Navegador?
    @State private var filtro = Filtro.todos
    @State private var abierto: Contenedor?
    @State private var actualizarTodo = false

    static let sensor = "sensor.docker_nas"
    static let botonActualizar = "button.docker_actualizar_ahora"

    enum Filtro: String, CaseIterable { case todos = "Todos", atencion = "Atención", actualizar = "Con actualización" }

    private var datos: DockerDatos { DockerDatos(casa.e(Self.sensor)?.attrs ?? [:]) }

    var body: some View {
        let d = datos
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if d.contenedores.isEmpty {
                    Tarjeta {
                        Label(casa.e(Self.sensor) == nil ? "Cargando contenedores…" : "Sin datos del NAS (mqtt-publisher)",
                              systemImage: "shippingbox").foregroundStyle(.secondary)
                    }
                } else {
                    heroe(d)
                    Picker("Filtro", selection: $filtro) {
                        ForEach(Filtro.allCases, id: \.self) { f in Text(etiqueta(f, d)).tag(f) }
                    }
                    .pickerStyle(.segmented)
                    let grupos = d.porStack(filtro)
                    if grupos.isEmpty {
                        Tarjeta { Label("Nada que mostrar con este filtro", systemImage: "checkmark.circle").foregroundStyle(.secondary) }
                    }
                    ForEach(grupos, id: \.0) { stack, lista in
                        Seccion(titulo: stack) {
                            Tarjeta(padding: 12) {
                                VStack(spacing: 0) {
                                    ForEach(lista) { c in
                                        Button { abierto = c } label: { FilaContenedor(c: c, arcaneOk: d.arcaneOk) }
                                            .buttonStyle(.tocable)
                                            .accessibilityIdentifier("docker-\(c.id)")
                                        if c.id != lista.last?.id { Divider().padding(.leading, 30) }
                                    }
                                }
                            }
                        }
                    }
                    if !d.web.isEmpty { servicios(d) }
                    if casa.vistas["docker"] != nil, let nav {
                        Button { nav.ruta.append(.nativa("docker-graficos")) } label: {
                            Label("Gráficos de CPU y RAM", systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity)
                        }
                        .botonVidrio()
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Docker")
        .task { await casa.suscribirExtra([Self.sensor, Self.botonActualizar]) }
        .sheet(item: $abierto) { c in
            ContenedorHoja(nombre: c.id).environment(casa)
        }
        .confirmationDialog("¿Actualizar \(d.actualizables.count == 1 ? "el contenedor pendiente" : "los \(d.actualizables.count) contenedores pendientes")?",
                            isPresented: $actualizarTodo, titleVisibility: .visible) {
            Button("Actualizar ahora", role: .destructive) { casa.servicio("button", "press", entidad: Self.botonActualizar) }
        } message: { Text("Watchtower baja las imágenes nuevas y reinicia cada uno (unos minutos).") }
    }

    private func etiqueta(_ f: Filtro, _ d: DockerDatos) -> String {
        switch f {
        case .todos: return "Todos"
        case .atencion: let n = d.contenedores.filter { $0.estado.problema }.count; return n > 0 ? "Atención · \(n)" : "Atención"
        case .actualizar: let n = d.actualizables.count; return n > 0 ? "Actualizar · \(n)" : "Actualizar"
        }
    }

    private func heroe(_ d: DockerDatos) -> some View {
        let problemas = d.contenedores.filter { $0.estado.problema }
        let color: Color = problemas.contains { $0.estado == .malo } ? .hogar("red") : problemas.isEmpty ? .hogar("green") : .hogar("amber")
        // datos atrasados (el publicador manda cada 60 s): avisar recién pasados 3 min
        let atraso = d.ts.flatMap { Date().timeIntervalSince($0) > 180 ? " · datos de " + Fmt.hace($0) : nil } ?? ""
        let boton: AnyView? = casa.esAdmin && !d.actualizables.isEmpty ? AnyView(
            Button { actualizarTodo = true } label: { Label("Actualizar", systemImage: "arrow.down.circle").fixedSize() }
                .botonVidrio(true).controlSize(.small).accessibilityIdentifier("docker-actualizar-todo")) : nil
        return Heroe(etiqueta: "Contenedores del NAS", icono: "mdi:docker", color: color,
                     cifra: "\(d.corriendo)/\(d.contenedores.count)", detalle: "en marcha", delta: boton) {
            VStack(alignment: .leading, spacing: 8) {
                Text("CPU \(Fmt.num(d.cpu, 1)) % · RAM \(DockerDatos.ram(d.ramMB))\(atraso)")
                    .font(.caption).foregroundStyle(atraso.isEmpty ? .secondary : Color.hogar("amber")).monospacedDigit()
                HStack(spacing: 12) {
                    Leyenda(color: .hogar("green"), texto: "imagen al día")
                    Leyenda(color: .hogar("amber"), texto: d.actualizables.isEmpty ? "con actualización" : "\(d.actualizables.count) con actualización")
                    if d.contenedores.contains(where: \.fijo) { Leyenda(color: .hogar("grey"), texto: "versión fija") }
                }
                if !problemas.isEmpty {
                    Text(problemas.prefix(3).map { "\($0.id): \($0.estado.texto.lowercased())" }.joined(separator: " · "))
                        .font(.caption.weight(.semibold)).foregroundStyle(color).lineLimit(2)
                }
            }
        }
    }

    private func servicios(_ d: DockerDatos) -> some View {
        Seccion(titulo: "Servicios web", icono: "mdi:web") {
            Tarjeta(padding: 12) {
                let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
                    ForEach(d.web, id: \.n) { w in
                        HStack(spacing: 6) {
                            Circle().fill(Color.hogar(w.ok ? "green" : "red")).frame(width: 7, height: 7)
                            Text(w.n).font(.caption.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(w.ok ? "\(w.ms) ms" : w.codigo).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
        }
    }
}

// MARK: datos

struct Contenedor: Identifiable, Equatable {
    let id: String          // nombre del contenedor
    let estadoCrudo: String // running | healthy | starting | unhealthy | exited | …
    let cpu: Double
    let ramMB: Double
    let uptime: String
    let stack: String
    let imagen: String
    let actualizable: Bool
    /// fuera de Watchtower a propósito (label enable=false): ni pendiente ni actualizable desde la app
    let fijo: Bool

    /// punto de la imagen: verde al día · ámbar con actualización · gris versión fija
    var colorImagen: Color { .hogar(fijo ? "grey" : actualizable ? "amber" : "green") }
    var textoImagen: String { fijo ? "Versión fija (fuera de Watchtower)" : actualizable ? "Hay una imagen nueva" : "Imagen al día" }

    enum Estado: Equatable {
        case bien, arrancando, malo, detenido
        var problema: Bool { self != .bien }
        var texto: String {
            switch self { case .bien: "En marcha"; case .arrancando: "Arrancando"; case .malo: "Con problemas"; case .detenido: "Detenido" }
        }
        var color: Color {
            switch self { case .bien: .hogar("green"); case .arrancando: .hogar("amber"); case .malo: .hogar("red"); case .detenido: .hogar("grey") }
        }
        var simbolo: String {
            switch self { case .bien: "play.circle.fill"; case .arrancando: "clock.fill"; case .malo: "exclamationmark.circle.fill"; case .detenido: "stop.circle.fill" }
        }
    }

    var estado: Estado {
        switch estadoCrudo {
        case "running", "healthy": .bien
        case "starting", "restarting": .arrancando
        case "unhealthy", "dead": .malo
        default: .detenido
        }
    }
    var corriendo: Bool { estado == .bien || estado == .arrancando || estadoCrudo == "unhealthy" }
    /// «Up 2 weeks» de Glances en castellano corto
    var uptimeTexto: String { DockerDatos.uptime(uptime) }
}

struct DockerDatos {
    let contenedores: [Contenedor]
    let web: [(n: String, ok: Bool, ms: Int, codigo: String)]
    let noDetener: Set<String>
    let gestion: Bool
    let arcaneOk: Bool
    let cpu: Double
    let ramMB: Double
    let ts: Date?

    init(_ a: [String: Any]) {
        let pend = Set((a["con_actualizacion"] as? [String]) ?? [])
        let fijos = Set((a["fijos"] as? [String]) ?? [])
        contenedores = ((a["contenedores"] as? [[String: Any]]) ?? []).compactMap { c in
            guard let n = c["n"] as? String else { return nil }
            return Contenedor(id: n, estadoCrudo: (c["s"] as? String) ?? "", cpu: (c["c"] as? NSNumber)?.doubleValue ?? 0,
                              ramMB: (c["m"] as? NSNumber)?.doubleValue ?? 0, uptime: (c["u"] as? String) ?? "",
                              stack: (c["p"] as? String) ?? "", imagen: (c["i"] as? String) ?? "",
                              actualizable: pend.contains(n) && !fijos.contains(n), fijo: fijos.contains(n))
        }
        web = ((a["web"] as? [[String: Any]]) ?? []).compactMap { w in
            guard let n = w["n"] as? String else { return nil }
            return (n, (w["ok"] as? Bool) ?? false, (w["ms"] as? NSNumber)?.intValue ?? 0, "\(w["c"] ?? "")")
        }
        noDetener = Set((a["no_detener"] as? [String]) ?? [])
        gestion = (a["gestion"] as? Bool) ?? false
        arcaneOk = a["arcane_error"] == nil || a["arcane_error"] is NSNull
        cpu = (a["cpu_total"] as? NSNumber)?.doubleValue ?? 0
        ramMB = (a["ram_total_mb"] as? NSNumber)?.doubleValue ?? 0
        ts = (a["ts"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
    }

    var corriendo: Int { contenedores.filter(\.corriendo).count }
    var actualizables: [Contenedor] { contenedores.filter(\.actualizable) }

    static let otros = "Otros servicios"

    /// Por stack de compose: los stacks de 2 o más contenedores con su sección; los de uno solo (y los sin stack), juntos al
    /// final en «Otros servicios» (una sección por cada uno alargaba la lista). Dentro, primero lo que necesita atención.
    func porStack(_ f: DockerView.Filtro) -> [(String, [Contenedor])] {
        let tam = Dictionary(grouping: contenedores) { $0.stack }.mapValues(\.count)
        let l = contenedores.filter {
            switch f { case .todos: true; case .atencion: $0.estado.problema; case .actualizar: $0.actualizable }
        }
        let g = Dictionary(grouping: l) { $0.stack.isEmpty || (tam[$0.stack] ?? 0) < 2 ? Self.otros : $0.stack }
        return g.map { k, v in
            (k, v.sorted { ($0.estado.problema ? 0 : 1, $0.id) < ($1.estado.problema ? 0 : 1, $1.id) })
        }
        .sorted { ($0.0 == Self.otros ? 1 : 0, $0.0) < ($1.0 == Self.otros ? 1 : 0, $1.0) }
    }

    static func ram(_ mb: Double) -> String { mb >= 1024 ? "\(Fmt.num(mb / 1024, 1)) GB" : "\(Fmt.num(mb)) MB" }

    static func uptime(_ u: String) -> String {
        var t = u.lowercased()
        if t.isEmpty { return "" }
        if t.contains("less than") || t == "just now" || t.contains("second") { return "recién" }
        for (a, b) in [("about ", ""), ("an ", "1 "), ("a ", "1 "), ("weeks", "sem"), ("week", "sem"), ("days", "días"), ("day", "día"),
                       ("hours", "h"), ("hour", "h"), ("hrs", "h"), ("hr", "h"),
                       ("minutes", "min"), ("minute", "min"), ("mins", "min"), ("secs", "s"), ("sec", "s"), ("months", "meses"), ("month", "mes"),
                       ("years", "años"), ("year", "año")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }
}

private struct Leyenda: View {
    let color: Color
    let texto: String
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(texto).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Fila: estado (símbolo de color) · nombre · CPU/RAM/uptime · punto de actualización (verde al día, ámbar pendiente)
private struct FilaContenedor: View {
    let c: Contenedor
    let arcaneOk: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: c.estado.simbolo).font(.system(size: 14)).foregroundStyle(c.estado.color)
                .frame(width: 30, height: 30).background(c.estado.color.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(c.id).font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(.primary)
                Text(c.corriendo ? ["CPU \(Fmt.num(c.cpu, 1)) %", DockerDatos.ram(c.ramMB), c.uptimeTexto].filter { !$0.isEmpty }.joined(separator: " · ")
                                 : c.estado.texto)
                    .font(.caption).foregroundStyle(c.estado == .bien ? .secondary : c.estado.color).lineLimit(1).monospacedDigit()
            }
            Spacer(minLength: 4)
            if arcaneOk {
                Circle().fill(c.colorImagen).frame(width: 8, height: 8)
                    .accessibilityLabel(c.textoImagen)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

// MARK: hoja del contenedor

/// Detalle de un contenedor: datos, acciones (administrador) y las últimas líneas de su log.
struct ContenedorHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    let nombre: String
    @State private var ocupado: String?
    @State private var resultado: (ok: Bool, msg: String)?
    @State private var confirmar: String?
    @State private var lineas: [String]?
    @State private var cargandoLogs = false

    private var d: DockerDatos { DockerDatos(casa.e(DockerView.sensor)?.attrs ?? [:]) }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let c = d.contenedores.first(where: { $0.id == nombre }) {
                    VStack(alignment: .leading, spacing: 16) {
                        cabecera(c)
                        if casa.esAdmin { acciones(c) }
                        logs
                    }
                    .padding()
                } else {
                    Text("El contenedor ya no está en la lista").foregroundStyle(.secondary).padding()
                }
            }
            .navigationTitle(nombre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
            .confirmationDialog(confirmar.map(textoConfirmar) ?? "", isPresented: Binding(get: { confirmar != nil }, set: { if !$0 { confirmar = nil } }),
                                titleVisibility: .visible, presenting: confirmar) { a in
                Button(boton(a), role: .destructive) { Task { await correr(a) } }
            } message: { a in Text(detalleConfirmar(a)) }
        }
        .presentationDetents([.medium, .large]).hojaOpaca()
    }

    private func cabecera(_ c: Contenedor) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: c.estado.simbolo).foregroundStyle(c.estado.color)
                    Text(c.estado.texto).font(.headline)
                    if c.estadoCrudo == "healthy" { Text("· healthcheck OK").font(.subheadline).foregroundStyle(.secondary) }
                    Spacer()
                }
                let cols = [GridItem(.flexible()), GridItem(.flexible())]
                LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                    dato("CPU", c.corriendo ? "\(Fmt.num(c.cpu, 1)) %" : "–")
                    dato("RAM", c.corriendo ? DockerDatos.ram(c.ramMB) : "–")
                    dato("Encendido hace", c.corriendo ? c.uptimeTexto : "–")
                    dato("Stack", c.stack.isEmpty ? "–" : c.stack)
                }
                HStack(spacing: 6) {
                    Circle().fill(c.colorImagen).frame(width: 8, height: 8)
                    Text(c.textoImagen).font(.subheadline.weight(.semibold))
                }
                if c.fijo {
                    HStack(spacing: 4) {
                        Pildora(texto: "Fijo · se actualiza a mano", color: .secondary).fixedSize()
                        InfoBoton(texto: "Watchtower no lo actualiza a propósito y la app tampoco: se actualiza a mano cuando corresponda.")
                    }
                }
                if !c.imagen.isEmpty {
                    Text(c.imagen).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                }
            }
        }
    }

    private func dato(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption).foregroundStyle(.secondary)
            Text(v).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private func acciones(_ c: Contenedor) -> some View {
        Seccion(titulo: "Acciones") {
            if !d.gestion {
                Tarjeta { Label("El NAS no tiene habilitada la gestión (falta la key de Arcane)", systemImage: "lock").font(.subheadline).foregroundStyle(.secondary) }
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        if c.corriendo {
                            accion("restart", "Reiniciar", "arrow.clockwise", .hogar("blue"))
                            if !d.noDetener.contains(c.id) { accion("stop", "Detener", "stop.fill", .hogar("red")) }
                        } else {
                            accion("start", "Iniciar", "play.fill", .hogar("green"))
                        }
                        if c.actualizable { accion("actualizar", "Actualizar", "arrow.down.circle", .hogar("amber")) }
                    }
                    if c.corriendo, d.noDetener.contains(c.id) {
                        NotaInfo(texto: "No se detiene desde la app: cortaría la conexión de la propia app o los avisos. Se puede reiniciar.")
                    }
                    if let r = resultado {
                        Label(r.msg.isEmpty ? (r.ok ? "Listo" : "No se pudo") : r.msg,
                              systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.hogar(r.ok ? "green" : "red"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func accion(_ a: String, _ t: String, _ s: String, _ color: Color) -> some View {
        Button { confirmar = a } label: {
            VStack(spacing: 4) {
                if ocupado == a { ProgressView().frame(height: 20) } else { Image(systemName: s).font(.system(size: 18)).frame(height: 20) }
                Text(t).font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .botonVidrio().tint(color).disabled(ocupado != nil)
        .accessibilityIdentifier("docker-accion-\(a)")
    }

    private var logs: some View {
        Seccion(titulo: "Últimas líneas del log") {
            Tarjeta(padding: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(lineas.map { "\($0.count) líneas" } ?? (casa.esAdmin ? "Se leen del NAS al pedirlas" : "Solo el administrador"))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if casa.esAdmin {
                            Button { Task { await leerLogs() } } label: {
                                if cargandoLogs { ProgressView().controlSize(.small) } else { Label(lineas == nil ? "Ver" : "Recargar", systemImage: "text.alignleft") }
                            }
                            .botonVidrio().controlSize(.small).disabled(cargandoLogs)
                            .accessibilityIdentifier("docker-logs")
                        }
                    }
                    if let l = lineas {
                        ScrollViewReader { sv in
                            ScrollView([.vertical, .horizontal]) {
                                VStack(alignment: .leading, spacing: 1) {
                                    ForEach(l.indices, id: \.self) { i in
                                        Text(l[i]).font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(Self.colorLinea(l[i])).fixedSize().id(i)
                                    }
                                }
                                .textSelection(.enabled)
                                .padding(6)
                            }
                            .frame(height: 320)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                            .onAppear { sv.scrollTo(l.count - 1, anchor: .bottomLeading) }
                        }
                    }
                }
            }
        }
    }

    static func colorLinea(_ t: String) -> Color {
        let u = t.uppercased()
        if u.contains("ERROR") || u.contains("FATAL") || u.contains("TRACEBACK") || u.contains("EXCEPTION") { return .hogar("red") }
        if u.contains("WARN") { return .hogar("amber") }
        return .primary
    }

    private func textoConfirmar(_ a: String) -> String {
        switch a {
        case "restart": "¿Reiniciar \(nombre)?"
        case "stop": "¿Detener \(nombre)?"
        case "start": "¿Iniciar \(nombre)?"
        default: "¿Actualizar \(nombre)?"
        }
    }
    private func detalleConfirmar(_ a: String) -> String {
        switch a {
        case "restart": "El servicio queda caído unos segundos."
        case "stop": "Queda detenido hasta que lo inicies otra vez (o hasta el próximo reinicio del NAS)."
        case "start": "Arranca con su configuración actual."
        default: "Watchtower baja la imagen nueva y lo reinicia (puede tardar unos minutos)."
        }
    }
    private func boton(_ a: String) -> String {
        ["restart": "Reiniciar", "stop": "Detener", "start": "Iniciar"][a] ?? "Actualizar"
    }

    private func llamar(_ accion: String) async -> [String: Any] {
        do {
            let r = try await casa.comando(["type": "call_service", "domain": "script", "service": "hogar_docker_accion",
                                            "service_data": ["contenedor": nombre, "accion": accion], "return_response": true])
            return ((r as? [String: Any])?["response"] as? [String: Any]) ?? ["ok": false, "msg": "Respuesta vacía de Home Assistant"]
        } catch Conexion.Falla.ha(let m) {
            return ["ok": false, "msg": m]
        } catch {
            return ["ok": false, "msg": error.localizedDescription]
        }
    }

    private func correr(_ a: String) async {
        ocupado = a
        resultado = nil
        let r = await llamar(a)
        resultado = ((r["ok"] as? Bool) ?? false, (r["msg"] as? String) ?? "")
        ocupado = nil
    }

    private func leerLogs() async {
        cargandoLogs = true
        let r = await llamar("logs")
        if let l = r["lineas"] as? [String] {
            lineas = l
        } else {
            resultado = (false, (r["msg"] as? String) ?? "No se pudieron leer los logs")
            if lineas == nil { lineas = [] }
        }
        cargandoLogs = false
    }
}
