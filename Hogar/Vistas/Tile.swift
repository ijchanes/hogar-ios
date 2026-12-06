import SwiftUI

/// Tile del web: ícono + nombre + estado; tocar el cuerpo = su acción (detalle o toggle), tocar el ícono = encender/apagar.
/// Las «features» del web (temperatura, modos HVAC, preset, ventilador, alarma, válvula, número) se dibujan debajo.
struct TileNodo: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    @Environment(\.fichaCompacta) private var compacta
    @Environment(\.tileFila) private var fila
    let n: Nodo
    var entidadVar: String?

    var body: some View {
        let id = (n.s("e") == "this.entity_id" ? entidadVar : n.s("e")) ?? ""
        let e = casa.e(id)
        // `val` (tablero eléctrico, 2026-11-14): la medida es lo que se mira → valor en el texto, tarjeta neutra (no es un equipo)
        let medidor = !n.b("val") && e?.dominio == "sensor" && e?.texto("device_class") == "power"
        // lavadora / secadora (input_select con su estado: «Lavando», «Secando»…): en marcha = iluminado, con el color de su función
        let ciclo = e?.dominio == "input_select"
        let on = medidor ? casa.consumoW(id) != nil
            : ciclo ? (e?.disponible == true && !ContenidoPieza.estadosEnReposo.contains(e?.estado ?? ""))
            // clima: iluminado solo si de verdad hace algo (calefacción en `auto` sin calentar = apagada)
            // aspiradora: iluminada mientras limpia, vuelve a la base o está en error
            : e?.dominio == "vacuum" ? ["cleaning", "returning", "error"].contains(e?.estado ?? "")
            : e?.dominio == "climate" ? (Climatizacion.color(e).map { $0 != Color.secondary } ?? false)
            : (e?.encendido ?? false)
        // siempre encendido (2026-11-14, `siempre` del modelo): gris = sin respuesta · reposo = prendido sin trabajar (ícono suave, tarjeta neutra) ·
        // activo = trabajando (color fuerte). El activo sale de `sensor.salud_<id>` (compresor, CPU, carga…) o del estado (reproduciendo, armada)
        let sie = n.b("sie") || e?.dominio == "vacuum"   // la aspiradora en su base también es un siempre encendido
        let salud = sie ? casa.saludDe(id) : nil
        let vivo = e?.disponible == true
        // un auto (su device_tracker): símbolo + texto de dónde está y qué hace; en la casa = casita (2026-11-14, pedido del dueño)
        let autoSie = sie ? casa.autos.first(where: { $0.ubicacion == id }) : nil
        let infoAuto: (simbolo: String, texto: String, activo: Bool, fuera: Bool)? = autoSie.map { a in
            let l = LecturaAuto(a, casa)
            let enZona = e?.estado == "home"
            if l.cargando { return ("bolt.fill", "Cargando · \(Fmt.watts(l.watts))", true, false) }
            if l.enLinea && !enZona { return ("location.fill", "En ruta" + ((l.velocidad ?? 0) > 3 ? " · \(Fmt.num(l.velocidad)) km/h" : ""), true, true) }
            if l.enLinea { return ("car.fill", "Encendido", true, false) }
            if enZona { return ("house.fill", "En casa", false, false) }
            return ("location.slash.fill", "Fuera de casa", false, true)
        }
        let activoSie: Bool = {
            if let i = infoAuto { return i.activo }
            if let a = salud?.attrs["activo"] as? Bool { return a }
            switch e?.dominio {
            case "media_player": return ["playing", "on"].contains(e?.estado ?? "")
            case "alarm_control_panel": return (e?.estado ?? "").hasPrefix("armed") || e?.estado == "triggered"
            default: return on
            }
        }()
        let encendido = sie ? (vivo && activoSie) : on
        // la ducha (2026-11-18) es un evento, no un equipo prendido: sin duchándose la tarjeta va neutra (con «reposo» quedaba
        // teñida y parecía activa todo el día)
        let reposo = sie && vivo && !activoSie && !(infoAuto?.fuera ?? false) && !DuchaHoja.es(id)
        let colorBase = medidor ? Color.hogar("orange")
            : ciclo ? ContenidoPieza.colorEquipo(n.s("n") ?? e?.nombre ?? "", n.s("i") ?? "")
            : e?.dominio == "vacuum" ? (e?.estado == "error" ? Color.hogar("red") : Color.hogar("blue"))
            : Climatizacion.color(e) ?? Color.hogar(Self.color(n.s("c"), dominio: String(id.split(separator: ".").first ?? "")))
        let color: Color = !sie ? colorBase
            : infoAuto != nil ? Color.hogar(infoAuto?.simbolo == "bolt.fill" ? "green" : "blue")
            : e?.dominio == "media_player" && n.s("c") == nil ? Color.hogar("purple")
            : e?.dominio == "alarm_control_panel" ? Color.hogar("green")
            : salud != nil ? ContenidoPieza.colorEquipo(n.s("n") ?? e?.nombre ?? "", n.s("i") ?? "")
            : colorBase
        // el elegido por el dueño en el registro gana al fijo de la tarjeta web
        let icono = casa.registro[id]?.icono ?? n.s("i")
            ?? (e != nil ? FichaEntidad.icono(e) : FichaEntidad.iconoDominio(String(id.split(separator: ".").first ?? ""), on: on))
        let nombre = casa.renombradosAqui[id] ?? n.s("n") ?? e?.nombre ?? id   // el renombrado desde la app se ve al instante
        let estado = n.b("hide") ? nil
            : n.b("val") ? e.flatMap { x in x.numero.map { x.texto("device_class") == "power" ? Fmt.watts($0) : "\(Fmt.num($0, x.unidad == "A" ? 2 : 1)) \(x.unidad)" } }
            : infoAuto != nil ? infoAuto?.texto
            : e?.dominio == "vacuum" ? Optional(textoAspiradora(e, id: id))
            : (sie && salud != nil) ? salud?.texto("resumen")
            : (medidor && !sie) ? (casa.consumoW(id).map { $0 >= 1 ? Fmt.watts($0) : "Apagado" } ?? "Apagado")   // horno, encimera
            : (sie && e?.dominio == "media_player" && vivo && e?.estado != "playing" && e?.estado != "paused") ? "En espera"
            : (e?.dominio == "climate" && casa.lineaTado(id) != nil) ? "Calentando · \(casa.lineaTado(id)!)"   // tado (1.0.21)
            : Self.estado(e, atributo: n.s("sc"), dp: casa.registro[id]?.dp)
        let feats = n.ns("f")
        // anatomía Homey (2026-11-14, aprobada por el dueño): botón ⏻ arriba a la derecha en lo que se enciende (sin abrir la ficha),
        // estado siempre escrito y con símbolo de color: «Apagada», «▶ This & That», «⚠ Sin respuesta»
        let dom = String(id.split(separator: ".").first ?? "")
        let itap = n.n("itap")
        let poder = !n.b("val") && ["light", "switch", "fan", "input_boolean", "humidifier", "media_player"].contains(dom)
            && (itap?["toggle"] != nil || itap?.s("svc") != nil)
        let sonando = dom == "media_player" && e?.estado == "playing"
        let titulo = sonando ? (e?.texto("media_title") ?? e?.texto("media_artist")) : nil
        let w = poder && encendido ? casa.consumoW(id).flatMap { $0 >= 1 ? $0 : nil } : nil
        let estadoFinal: String? = vivo || e == nil ? ([titulo ?? estado, w.map { Fmt.watts($0) }].compactMap { $0 }.joined(separator: " · ")
                                                       .ifEmpty(estado ?? "")) : "Sin respuesta"
        // en fila no hay círculo de consumo: los W van en el texto («En espera · 32 W»)
        let wFila = fila && w == nil && !medidor && salud == nil && !n.b("val") ? casa.consumoW(id).flatMap { $0 >= 1 ? $0 : nil } : nil
        // texto corto en fila: «Encendida · 80 W» → «80 W» (el color ya dice que está prendida)
        let corto = fila ? estadoFinal.map { t in
            ["Encendida · ", "Encendido · "].reduce(t) { $0.hasPrefix($1) ? String($0.dropFirst($1.count)) : $0 }
        } : estadoFinal
        let partesFila = [corto?.isEmpty == true ? nil : corto, wFila.map { Fmt.watts($0) }].compactMap { $0 }
        let estadoVisible: String? = partesFila.isEmpty ? nil : partesFila.joined(separator: " · ")
        let simbolo: String? = !vivo && e != nil ? "exclamationmark.triangle.fill" : sonando ? "waveform" : infoAuto?.simbolo
        let colorEstado: Color = !vivo && e != nil ? .hogar("red")
            : (sonando || (dom == "binary_sensor" && encendido)) ? color : .secondary
        let equipo = sie || medidor || ["light", "switch", "fan", "input_boolean", "input_select", "humidifier", "media_player", "climate", "vacuum"]
            .contains(e?.dominio ?? "")
        Tarjeta(padding: fila ? FilaMedidas.margenH : 10, vertical: fila ? FilaMedidas.margenV : nil, encendido: equipo ? (reposo ? true : encendido) : nil, tinte: color, suave: reposo) {
            VStack(alignment: .leading, spacing: 10) {
                Button { ejecutar(n.n("tap"), entidad: id, casa: casa, nav: nav) } label: {
                    if (n.b("v") || compacta) && !fila {
                        // alto fijo: el mismo para todos los tiles de la grilla (nombre de hasta dos líneas, estado abajo)
                        VStack(alignment: .leading, spacing: 0) {
                            Icono(nombre: icono, tam: 26)
                                .foregroundStyle(encendido ? color : (reposo ? color.opacity(0.85) : .secondary))
                                .frame(width: 30, height: 30, alignment: .leading)
                                .overlay(alignment: .bottomTrailing) {
                                    if let salud {
                                        Circle().fill(NivelSalud(salud.disponible ? salud.estado : nil).color).frame(width: 9, height: 9)
                                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5)).offset(x: 4, y: 3)
                                    }
                                }
                            Spacer(minLength: 8)
                            Text(nombre).font(.subheadline.weight(.semibold))
                                // una palabra larga («Deshumidificador») se achica en una línea en vez de cortarse con guion
                                .lineLimit(nombre.contains(" ") ? 2 : 1).minimumScaleFactor(nombre.contains(" ") ? 0.85 : 0.6)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            lineaEstado(estadoVisible, simbolo, colorEstado)
                        }
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                    } else {
                        HStack(spacing: FilaMedidas.espacio) {
                            botonIcono(icono, on: encendido, reposo: reposo, color: color, id: id)
                                .overlay(alignment: .bottomTrailing) {
                                    if fila, let salud {
                                        Circle().fill(NivelSalud(salud.disponible ? salud.estado : nil).color).frame(width: 9, height: 9)
                                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5)).offset(x: 1, y: 1)
                                    }
                                }
                            VStack(alignment: .leading, spacing: 1) {
                                // en fila (media columna): una línea si cabe; si no, 2 en vez de cortarse («Mueble Dorm…»)
                                ViewThatFits(in: .horizontal) {
                                    Text(nombre).lineLimit(1).fixedSize()
                                    Text(nombre).lineLimit(fila ? 2 : 1).fixedSize(horizontal: false, vertical: fila)
                                }
                                .font(.subheadline.weight(.semibold))
                                if estadoVisible != nil { lineaEstado(estadoVisible, simbolo, colorEstado) }
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: fila ? FilaMedidas.contenido : 0)
                    }
                }
                .buttonStyle(.tocable)
                ForEach(NodoID.lista(feats)) { f in Rasgo(f: f.nodo, id: id) }
            }
        }
        // el margen de la tarjeta (fuera del botón) también abre/ejecuta el tile (2026-11-15, pedido del dueño: tile completo
        // tocable); los controles de adentro (encendido, rasgos) tienen prioridad sobre este toque
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture { ejecutar(n.n("tap"), entidad: id, casa: casa, nav: nav) }
        .overlay(alignment: .topTrailing) {
            if poder && (n.b("v") || compacta) && !fila {
                Button { ejecutar(itap, entidad: id, casa: casa, nav: nav) } label: {
                    Image(systemName: dom == "media_player" ? (sonando ? "pause.fill" : "play.fill") : "power")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(encendido ? color : .secondary)
                        .frame(width: 32, height: 32)
                        .background(encendido ? color.opacity(0.22) : Color.gray.opacity(0.16), in: Circle())
                }
                .buttonStyle(.tocable)
                .sensoryFeedback(.selection, trigger: encendido)
                .padding(8)
            } else if fila {
                EmptyView()
            } else if salud != nil && !(n.b("v") || compacta) {
                Circle().fill(NivelSalud(salud!.disponible ? salud!.estado : nil).color).frame(width: 9, height: 9).padding(10)
            } else if salud == nil {
                CirculoConsumo(entidad: id)
            }
        }
        .opacity(e?.disponible == false ? 0.55 : 1)
        .menuEntidad(id)
        .ocultable(id)
    }

    /// «En la base · 100 %» (estado + batería de la aspiradora)
    private func textoAspiradora(_ e: Entidad?, id: String) -> String {
        var partes: [String] = []
        if let t = Self.estado(e) { partes.append(t) }
        if let b = casa.manifiesto?.aspiradoras?[id]?.bateria, let v = casa.e(b)?.numero { partes.append("\(Int(v)) %") }
        return partes.joined(separator: " · ")
    }

    private func lineaEstado(_ estado: String?, _ simbolo: String?, _ color: Color = .secondary) -> some View {
        HStack(spacing: 4) {
            if let simbolo { Image(systemName: simbolo).font(.caption2) }
            Text(estado ?? " ")
        }
        .font(.caption).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func botonIcono(_ icono: String, on: Bool, reposo: Bool = false, color: Color, id: String) -> some View {
        Button { ejecutar(n.n("itap"), entidad: id, casa: casa, nav: nav) } label: {
            Icono(nombre: icono, tam: FilaMedidas.glifo).foregroundStyle(on ? color : (reposo ? color.opacity(0.85) : .secondary))
                .frame(width: fila ? FilaMedidas.icono : 36, height: fila ? FilaMedidas.icono : 36)
                .background(on ? color.opacity(0.16) : (reposo ? color.opacity(0.14) : Color.gray.opacity(0.08)), in: Circle())
        }
        .buttonStyle(.tocable)
        .sensoryFeedback(.selection, trigger: on)
    }

    static func color(_ c: String?, dominio: String) -> String {
        if let c { return c == "light-blue" ? "teal" : c == "deep-orange" ? "orange" : c == "blue-grey" ? "indigo" : c }
        return dominio == "light" ? "amber" : dominio == "climate" ? "orange" : "blue"
    }

    /// Estado en palabras (o el atributo pedido por «state_content»).
    /// «Apagado» ya no se escribe (2026-10-26, pedido del dueño: el gris ya lo dice); `dp` = precisión del registro de HA.
    static func estado(_ e: Entidad?, atributo: String? = nil, dp: Int? = nil) -> String? {
        guard let e else { return "Sin datos" }
        if !e.disponible { return "Sin respuesta" }
        if let a = atributo, let v = e.attrs[a] {
            if let d = (v as? Double) ?? (v as? Int).map(Double.init) {
                return a.contains("temperature") ? Fmt.grados(d) : Fmt.num(d, 1)
            }
            return Rasgo.traducir("\(v)")   // preset_mode, hvac_action…: nunca el valor crudo
        }
        switch e.dominio {
        case "light":
            // ni «Encendida» ni «Apagada» (2026-10-26, pedido del dueño): el color del tile ya lo dice
            if e.estado == "on", let b = e.num("brightness") { return "\(Int((b / 255 * 100).rounded())) %" }
            return e.estado == "on" ? "Encendida" : "Apagada"
        case "switch", "fan", "input_boolean", "humidifier":
            guard e.estado == "on" else { return "Apagado" }
            let s = [e.texto("preset_mode").map(Rasgo.traducir), e.num("percentage").map { "\(Int($0)) %" }].compactMap { $0 }.joined(separator: " · ")
            return s.isEmpty ? "Encendido" : s
        case "climate":
            // calefacción con presets (Netatmo): «Programa», «Ausente», «Turbo»… dicen más que «Auto»
            let modo = e.texto("preset_mode").flatMap { $0 == "none" ? nil : Rasgo.traducir($0) } ?? AireAcondicionado.modos[e.estado] ?? e.estado
            let ahora = (Thread.isMainThread ? MainActor.assumeIsolated { Casa.actual?.tempAhora(e.id) } : nil) ?? e.num("current_temperature")
            return e.estado == "off" ? Fmt.grados(ahora)
                : "\(modo) · \(Fmt.grados(e.num("temperature"))) (ahora \(Fmt.grados(ahora)))"
        case "media_player":
            return ["playing": "Sonando", "paused": "En pausa", "off": "Apagado", "standby": "En espera", "idle": "En espera", "on": "En espera"][e.estado]
        case "binary_sensor":
            let dc = e.texto("device_class") ?? ""
            if ["door", "window", "opening", "garage_door"].contains(dc) { return e.estado == "on" ? "Abierta" : "Cerrada" }
            if ["motion", "occupancy", "presence"].contains(dc) {
                if e.estado == "on", let f = e.texto("fuente"), !f.isEmpty { return ResumenPieza.fuente(f) }
                return e.estado == "on" ? "Detectado" : "Despejado"
            }
            if ["smoke", "carbon_monoxide", "moisture", "gas", "problem", "safety", "heat", "vibration", "tamper"].contains(dc)
                || e.id.hasSuffix("_alarm_detected") { return e.estado == "on" ? "¡Alerta!" : "OK" }
            if dc == "connectivity" { return e.estado == "on" ? "Conectado" : "Sin conexión" }
            if e.id.hasSuffix("_detected") { return e.estado == "on" ? "Detectado" : "Despejado" }
            return e.estado == "on" ? "Activo" : "Inactivo"
        case "alarm_control_panel": return InicioView.alarma(e.estado)
        case "valve", "cover": return ["open": "Abierta", "closed": "Cerrada", "opening": "Abriendo", "closing": "Cerrando"][e.estado] ?? e.estado
        case "vacuum": return ["cleaning": "Limpiando", "returning": "Vuelve a la base", "docked": "En la base", "idle": "En pausa",
                               "paused": "En pausa", "error": "Error"][e.estado] ?? e.estado
        case "script", "scene", "button": return nil
        case "sensor":
            if e.texto("device_class") == "power" { return nil }   // los W van en el círculo
            if let v = e.numero { return "\(Fmt.num(v, dp.map { min($0, 2) } ?? (v.rounded() == v ? 0 : 1))) \(e.unidad)".trimmingCharacters(in: .whitespaces) }
            return e.estado
        default:
            if let v = e.numero { return "\(Fmt.num(v, 1)) \(e.unidad)" }
            return e.estado
        }
    }
}

/// «feature» de un tile del web.
struct Rasgo: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let f: Nodo
    let id: String

    var body: some View {
        let e = casa.e(id)
        switch f.s("t") ?? "" {
        case "target-temperature":
            if let t = e?.num("temperature"), e?.estado != "off" {
                HStack { Text("Objetivo").font(.caption).foregroundStyle(.secondary); Spacer()
                    Paso(valor: t, paso: e?.num("target_temp_step") ?? 0.5) { v in
                        casa.servicio("climate", "set_temperature", entidad: id, datos: ["temperature": v])
                    }
                }
            }
        case "climate-hvac-modes":
            let disp = (e?.attrs["hvac_modes"] as? [String]) ?? []
            let modos = ((f["hvac_modes"] as? [String]) ?? disp).filter { disp.isEmpty || disp.contains($0) }
            Picker("", selection: Binding(get: { e?.estado ?? "off" }, set: { casa.servicio("climate", "set_hvac_mode", entidad: id, datos: ["hvac_mode": $0]) })) {
                ForEach(modos, id: \.self) { m in Image(systemName: Self.iconoHVAC(m)).tag(m) }
            }
            .pickerStyle(.segmented)
        case "climate-preset-modes":
            menu("Modo", actual: e?.texto("preset_mode"), opciones: (f["preset_modes"] as? [String]) ?? (e?.attrs["preset_modes"] as? [String]) ?? []) {
                casa.servicio("climate", "set_preset_mode", entidad: id, datos: ["preset_mode": $0])
            }
        case "climate-fan-modes":
            menu("Ventilador", actual: e?.texto("fan_mode"), opciones: (f["fan_modes"] as? [String]) ?? (e?.attrs["fan_modes"] as? [String]) ?? []) {
                casa.servicio("climate", "set_fan_mode", entidad: id, datos: ["fan_mode": $0])
            }
        case "select-options":
            menu("Programa", actual: e?.estado, opciones: (f["options"] as? [String]) ?? (e?.attrs["options"] as? [String]) ?? []) {
                casa.servicio(String(id.split(separator: ".").first ?? "select"), "select_option", entidad: id, datos: ["option": $0])
            }
        case "fan-preset-modes":
            menu("Modo", actual: e?.texto("preset_mode"), opciones: (e?.attrs["preset_modes"] as? [String]) ?? []) {
                casa.servicio("fan", "set_preset_mode", entidad: id, datos: ["preset_mode": $0])
            }
        case "alarm-modes":
            HStack(spacing: 6) {
                ForEach((f["modes"] as? [String]) ?? ["armed_home", "armed_away", "armed_night", "disarmed"], id: \.self) { m in
                    Button {
                        casa.servicio("alarm_control_panel", m == "disarmed" ? "alarm_disarm" : "alarm_arm_" + m.replacingOccurrences(of: "armed_", with: ""), entidad: id)
                    } label: { Text(InicioView.alarma(m)).font(.caption).frame(maxWidth: .infinity) }
                    .botonVidrio().controlSize(.small).tint(e?.estado == m ? Color.hogar("green") : .secondary)
                }
            }
        case "valve-open-close":
            HStack {
                Button("Abrir") { nav.confirmar = ("¿Abrir el agua?", { casa.servicio("valve", "open_valve", entidad: id) }) }
                Button("Cerrar", role: .destructive) { nav.confirmar = ("¿Cerrar el agua?", { casa.servicio("valve", "close_valve", entidad: id) }) }
            }
            .botonVidrio()
        case "numeric-input":
            if let v = e?.numero {
                HStack { Spacer()
                    Paso(valor: v, paso: e?.num("step") ?? 1, unidad: e?.unidad.isEmpty == false ? " \(e!.unidad)" : "",
                         minimo: e?.num("min"), maximo: e?.num("max")) { nv in
                        casa.servicio(String(id.split(separator: ".").first ?? "input_number"), "set_value", entidad: id, datos: ["value": nv])
                    }
                }
            }
        default:
            EmptyView()
        }
    }

    private func menu(_ t: String, actual: String?, opciones: [String], _ fijar: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(opciones, id: \.self) { o in Button { fijar(o) } label: { Label(Self.traducir(o), systemImage: o == actual ? "checkmark" : "") } }
        } label: {
            HStack {
                Text(t).foregroundStyle(.secondary); Spacer()
                Text(Self.traducir(actual ?? "–")).foregroundStyle(.primary)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
        .tint(.primary)
    }

    static func traducir(_ s: String) -> String {
        ["schedule": "Programa", "away": "Ausente", "frost_guard": "Antiheladas", "boost": "Turbo", "home": "En casa", "eco": "Eco",
         "comfort": "Confort",
         "none": "Normal", "wind_free": "Wind-Free", "auto": "Auto", "low": "Bajo", "medium": "Medio", "high": "Alto",
         "turbo": "Turbo", "Auto": "Auto", "Sleep": "Noche", "Silent": "Silencioso", "Favorite": "Favorito", "Manual": "Manual"][s] ?? s
    }

    static func iconoHVAC(_ m: String) -> String {
        ["off": "power", "cool": "snowflake", "heat": "flame", "dry": "drop", "fan_only": "fan", "auto": "thermometer.sun",
         "heat_cool": "thermometer.sun"][m] ?? "circle"
    }
}
