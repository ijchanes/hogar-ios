import SwiftUI

/// Cabecera del inicio: saludo según la hora, fecha, clima de ahora y la familia (foto, en casa o fuera y desde cuándo).
/// Personas: las de hogar-cabecera del web (person.* + sensor.presencia_<clave>, sin parpadeos).
struct Cabecera: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    var cfg: Nodo = [:]
    /// 1.18.1: el Inicio dibuja el cielo detrás de todo su encabezado (con la casa cerrada, la ficha del vigilante va arriba)
    var cielo = true

    var body: some View {
        let personas = cfg.ns("personas").isEmpty ? Self.familia : cfg.ns("personas")
        let enCasa = personas.filter { estaEnCasa($0) }.count
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.subheadline).foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(saludo).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.7)
                Text(enCasa == 0 ? "La casa está vacía" : enCasa == personas.count ? "Todos en casa" : "\(enCasa) de \(personas.count) en casa")
                    .font(.subheadline).foregroundStyle(.secondary)
                // 1.18.0: en un corte (o con el generador), la cápsula del respaldo con la batería y lo que queda
                RespaldoPildora().padding(.top, 4)
            }
            // el clima a la derecha de la familia (2026-10-31, pedido del dueño)
            HStack(spacing: 14) {
                ForEach(NodoID.lista(personas)) { p in Persona(p: p.nodo, enCasa: estaEnCasa(p.nodo)) }
                Spacer(minLength: 0)
                if let w = casa.manifiesto?.resumen.clima { TiempoAmbiente(entidad: w) }
            }
        }
        // el cielo de ahora detrás de toda la cabecera (sube bajo la barra de navegación y se desvanece hacia abajo)
        .background(alignment: .top) {
            if cielo, let w = casa.manifiesto?.resumen.clima {
                TiempoAmbiente(entidad: w, capa: .fondo).padding(.horizontal, -16).padding(.top, -110).padding(.bottom, -20)
            }
        }
    }

    private var saludo: String {
        let h = Calendar.current.component(.hour, from: .now)
        let s = h >= 5 && h < 12 ? "Buenos días" : h >= 12 && h < 20 ? "Buenas tardes" : "Buenas noches"
        // el panel de la pared saluda a la casa, no a su usuario de HA («Pared»)
        guard !Pared.activo, let u = casa.usuario?.split(separator: " ").first else { return s }
        return "\(s), \(u)"
    }

    private func estaEnCasa(_ p: Nodo) -> Bool {
        if let k = p.s("clave"), let e = casa.e("sensor.presencia_\(k)") { return e.estado == "En casa" }
        return casa.e(p.s("entidad"))?.estado == "home"
    }

    static let familia: [Nodo] = [["entidad": "person.ignacio", "clave": "ignacio", "inicial": "I", "nombre": "Ignacio"],
                                  ["entidad": "person.antonia", "clave": "antonia", "inicial": "A", "nombre": "Antonia"],
                                  ["entidad": "person.francisca", "clave": "francisca", "inicial": "F", "nombre": "Francisca"]]
}

struct Persona: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let p: Nodo
    let enCasa: Bool
    /// 1.35.0 (cabecera A del iPad, pedido del dueño 4-dic): cápsula en una línea, cara chica + nombre; «hace N h» solo al tocar
    var compacta = false
    /// 2026-11-18 (pedido del dueño): la cara abre su presencia (estado, desde cuándo, llegadas y salidas), no el sensor crudo
    @State private var abierta = false

    @ViewBuilder private var cara: some View {
        if let foto = casa.e(p.s("entidad"))?.texto("entity_picture") {
            ImagenHA(ruta: foto)
        } else {
            Text(p.s("inicial") ?? "?").font(.title3.bold()).foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.hogar("indigo"))
        }
    }

    var body: some View {
        let per = casa.e(p.s("entidad"))
        let pres = p.s("clave").flatMap { casa.e("sensor.presencia_\($0)") }
        Button { if p.s("clave") != nil { abierta = true } else { nav.entidad = p.s("entidad") } } label: {
            if compacta {
                HStack(spacing: 7) {
                    cara.frame(width: 34, height: 34).clipShape(Circle())
                        .overlay(Circle().stroke(enCasa ? Color.hogar("green") : Color.gray.opacity(0.5), lineWidth: 2))
                        .saturation(enCasa ? 1 : 0.2).opacity(enCasa ? 1 : 0.75)
                    Text(p.s("nombre") ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(enCasa ? Color.primary : Color.secondary)
                }
                .padding(.leading, 3).padding(.trailing, 12).padding(.vertical, 3)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
            } else {
            VStack(spacing: 5) {
                ZStack(alignment: .bottomTrailing) {
                    cara
                    .frame(width: 54, height: 54).clipShape(Circle())
                    .overlay(Circle().stroke(enCasa ? Color.hogar("green") : Color.gray.opacity(0.5), lineWidth: 2.5))
                    .saturation(enCasa ? 1 : 0.2).opacity(enCasa ? 1 : 0.75)
                    Image(systemName: enCasa ? "house.fill" : "figure.walk").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 18, height: 18).background(enCasa ? Color.hogar("green") : Color.gray, in: Circle())
                        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                }
                Text(p.s("nombre") ?? "").font(.caption.weight(.semibold))
                Text(Fmt.hace((pres?.desde ?? per?.cambio) ?? .now)).font(.caption2).foregroundStyle(.secondary)
            }
            }
        }
        .buttonStyle(.tocable)
        .onAppear {   // DEBUG (capturas): HOGAR_HOJA=persona-<clave>
            if let k = p.s("clave"), ProcessInfo.processInfo.environment["HOGAR_HOJA"] == "persona-\(k)" { abierta = true }
        }
        .sheet(isPresented: $abierta) {
            NavigationStack {
                PresenciaView(solo: p.s("clave")).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { abierta = false } } }
            }
            .environment(nav).presentationDetents([.medium, .large]).hojaOpaca()
        }
    }
}

/// Clima: ahora + pronóstico de los próximos días (weather.get_forecasts).
struct TiempoNodo: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let entidad: String
    @State private var dias: [[String: Any]] = []
    @State private var abierta = false

    var body: some View {
        let w = casa.e(entidad)
        Button { abierta = true } label: {
            Tarjeta(padding: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Icono(nombre: InicioView.iconoClima(w?.estado ?? ""), tam: 34).foregroundStyle(Color.hogar("teal"))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(Fmt.grados(w?.num("temperature"))) · \(InicioView.clima(w?.estado ?? ""))").font(.headline)
                            HStack(spacing: 5) {   // 1.26.3: en cápsulas (regla «sin texto suelto»)
                                ChipDato(icono: "house.fill", texto: Fmt.grados(casa.e(casa.manifiesto?.resumen.temp)?.numero))
                                ChipDato(icono: "humidity.fill", texto: "\(Fmt.num(w?.num("humidity"))) %")
                                ChipDato(icono: "wind", texto: "\(Fmt.num(w?.num("wind_speed"))) km/h")
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    if !dias.isEmpty {
                        HStack(spacing: 0) {
                            ForEach(dias.indices, id: \.self) { i in
                                let d = dias[i]
                                VStack(spacing: 4) {
                                    Text(Self.dia(d.s("datetime"), i)).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                    Icono(nombre: InicioView.iconoClima(d.s("condition") ?? ""), tam: 20).foregroundStyle(Color.hogar("teal"))
                                    Text("\(Fmt.num(d.d("temperature")))° / \(Fmt.num(d.d("templow")))°").font(.caption2.weight(.medium))
                                    if let pp = d.d("precipitation_probability"), pp > 0 {
                                        Text("\(Int(pp)) %").font(.system(size: 9)).foregroundStyle(Color.hogar("blue"))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(.tocable)
        .sheet(isPresented: $abierta) {
            NavigationStack { ClimaExteriorView(entidad: entidad).toolbar { Button("Listo") { abierta = false } } }
                .environment(nav).presentationDetents([.large]).hojaOpaca()
        }
        .task(id: casa.fase == .conectada) {
            guard casa.fase == .conectada else { return }
            let r = await casa.respuesta("weather", "get_forecasts", entidad: entidad, datos: ["type": "daily"])
            dias = Array(((r?["forecast"] as? [[String: Any]]) ?? []).prefix(5))
        }
    }

    static func dia(_ iso: String?, _ i: Int) -> String {
        if i == 0 { return "Hoy" }
        guard let iso, let d = ISO8601DateFormatter.conFraccion(iso) else { return "" }
        return d.formatted(.dateTime.weekday(.abbreviated)).capitalized
    }
}

/// Fichas de habitaciones (como hogar-piezas del web), en el orden de HA.
struct PiezasMini: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        let fichas = ForEach(casa.piezasOrdenadas) { p in
            NavigationLink(value: Ruta.pieza(p.id)) { FichaPieza(pieza: p) }.buttonStyle(.tocable)
        }
        // 0.80: la misma fila de Habitaciones (0.79.2)
        if TileFila.activa { GrillaFichasLayout(espacio: FilaMedidas.espacio) { fichas }.environment(\.tileFila, true) }
        else { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) { fichas } }
    }
}

/// Resumen de la casa (hogar-resumen): luces, movimiento, audio, clima y pilas, cada uno lleva a su pantalla.
struct ResumenCasa: View {
    @Environment(Casa.self) private var casa
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
    var body: some View {
        let luces = Int(casa.e("sensor.hogar_luces_encendidas")?.numero ?? 0)
        let audio = Int(casa.e("sensor.hogar_parlantes_activos")?.numero ?? 0)
        let mov = ((casa.lista(Dinamica.movimiento) as? [[Any]]) ?? []).filter { ($0[safe: 2] as? String) == "on" }.count
        let pilas = ((casa.lista(Dinamica.baterias) as? [[Any]]) ?? []).filter { (($0[safe: 2] as? Int) ?? 100) <= 20 }.count
        LazyVGrid(columns: cols, spacing: 8) {
            mini("mdi:lightbulb-group", "\(luces)", "Luces", luces > 0 ? "amber" : "grey") { LucesView() }
            mini("mdi:motion-sensor", "\(mov)", "Mov.", mov > 0 ? "orange" : "grey") { MovimientoView() }
            mini("mdi:speaker", "\(audio)", "Audio", audio > 0 ? "purple" : "grey") { MusicaView() }
            mini("mdi:thermometer", Fmt.grados(casa.e("sensor.hogar_temperatura_promedio")?.numero), "Clima", "green") { ClimaView() }
            mini("mdi:battery-alert-variant-outline", "\(pilas)", "Pilas", pilas > 0 ? "red" : "grey") { BateriasView() }
        }
        .task { await casa.suscribirPlantilla(Dinamica.movimiento) }
        .task { await casa.suscribirPlantilla(Dinamica.baterias) }
    }

    private func mini<D: View>(_ i: String, _ v: String, _ n: String, _ c: String, @ViewBuilder _ d: @escaping () -> D) -> some View {
        NavigationLink { d() } label: {
            VStack(spacing: 4) {
                Icono(nombre: i, tam: 18).foregroundStyle(Color.hogar(c))
                Text(v).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(n).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.tocable)
    }
}

/// Red (hogar-red): bajada / subida de la WAN, latencia y uptime; lleva al NOC.
struct RedNodo: View {
    @Environment(Casa.self) private var casa
    @Environment(Navegador.self) private var nav
    let cfg: Nodo
    var body: some View {
        let mbps: (String?) -> Double? = { id in
            guard let e = casa.e(id), let v = e.numero else { return nil }
            let u = e.unidad.lowercased()
            return u == "mb/s" || u == "mib/s" ? v * 8 : u == "kb/s" || u == "kib/s" ? v * 8 / 1000 : u == "kbit/s" ? v / 1000 : v
        }
        Button { if let r = cfg.s("nav") { navegar(r, casa: casa, nav: nav) } } label: {
            GrillaFichas {
                Ficha(icono: "mdi:download", valor: "\(Fmt.num(mbps(cfg.s("bajada")), 1)) Mbps", etiqueta: "Bajada", color: .hogar("blue"))
                Ficha(icono: "mdi:upload", valor: "\(Fmt.num(mbps(cfg.s("subida")), 1)) Mbps", etiqueta: "Subida", color: .hogar("purple"))
                Ficha(icono: "mdi:timer-outline", valor: "\(Fmt.num(casa.e(cfg.s("latencia"))?.numero)) ms", etiqueta: "Latencia", color: .hogar("teal"))
            }
        }
        .buttonStyle(.tocable)
    }
}

/// Presencia de la familia: estado actual (sin parpadeos, sensor.presencia_<clave>) y sus llegadas/salidas de 7 días.
struct PresenciaView: View {
    @Environment(Casa.self) private var casa
    /// una sola persona (al tocar su cara en el inicio); nil = toda la familia (Más → Presencia)
    var solo: String? = nil
    @State private var eventos: [Casa.Evento] = []

    var body: some View {
        let personas = Cabecera.familia.filter { solo == nil || $0.s("clave") == solo }
        List {
            Section {
                ForEach(NodoID.lista(personas)) { p in
                    let k = p.nodo.s("clave") ?? ""
                    let e = casa.e("sensor.presencia_\(k)")
                    let foto = casa.e(p.nodo.s("entidad"))?.texto("entity_picture")
                    HStack(spacing: 12) {
                        Group {
                            if let foto { ImagenHA(ruta: foto) } else {
                                Text(p.nodo.s("inicial") ?? "?").font(.headline).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.hogar("indigo"))
                            }
                        }
                        .frame(width: 40, height: 40).clipShape(Circle())
                        VStack(alignment: .leading) {
                            Text(p.nodo.s("nombre") ?? "").font(.headline)
                            Text("\(e?.estado ?? "–") · \(e.map { Fmt.hace($0.desde) } ?? "")").font(.subheadline).foregroundStyle(.secondary)
                            // dónde está (AP del iPhone; 2026-11-18, presencia por pieza)
                            if e?.estado == "En casa", let u = casa.manifiesto?.ubicacion?[k].flatMap({ casa.e($0)?.estado }),
                               !["En casa", "Fuera", "unknown", "unavailable"].contains(u) {
                                Label(u, systemImage: "location.fill").font(.caption).foregroundStyle(Color.hogar("green"))
                            }
                        }
                        Spacer()
                        Image(systemName: e?.estado == "En casa" ? "house.fill" : "figure.walk")
                            .foregroundStyle(e?.estado == "En casa" ? Color.hogar("green") : .secondary)
                    }
                }
            }
            if solo == nil, let sid = casa.manifiesto?.sueno, let su = casa.e(sid), let h = su.numero, h > 0 {
                Section("Sueño de la casa") { SuenoFila(sensor: su) }
            }
            Section("Últimos 7 días") {
                if eventos.isEmpty { Text("Sin cambios.").foregroundStyle(.secondary) }
                ForEach(eventos.prefix(60)) { ev in
                    let n = Cabecera.familia.first { "sensor.presencia_\($0.s("clave") ?? "")" == ev.entidad }?.s("nombre") ?? ev.nombre
                    HStack {
                        Image(systemName: ev.estado == "En casa" ? "arrow.down.left.circle.fill" : "arrow.up.right.circle.fill")
                            .foregroundStyle(ev.estado == "En casa" ? Color.hogar("green") : .secondary)
                        Text("\(n) \(ev.estado == "En casa" ? "llegó" : "salió")")
                        Spacer()
                        Text(ev.cuando, format: .dateTime.weekday(.abbreviated).day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(solo.flatMap { k in Cabecera.familia.first { $0.s("clave") == k }?.s("nombre") } ?? "Presencia")
        .task(id: casa.fase == .conectada) {   // al abrir antes de conectar (inicio en frío) vuelve a pedirlos al conectar
            guard casa.fase == .conectada else { return }
            await casa.suscribirExtra(Array((casa.manifiesto?.ubicacion ?? [:]).values) + [casa.manifiesto?.sueno].compactMap { $0 })
            eventos = await casa.registro(personas.compactMap { $0.s("clave").map { "sensor.presencia_\($0)" } }, horas: 168)
                .filter { ["En casa", "Fuera"].contains($0.estado) }
        }
    }
}
