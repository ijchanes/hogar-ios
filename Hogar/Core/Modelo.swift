import Foundation

/// Estado de una entidad de HA tal como llega por subscribe_entities (formato comprimido: s / a / lc / lu).
struct Entidad {
    let id: String
    var estado: String
    var attrs: [String: Any]
    var cambio: Date

    init(id: String, comprimida c: [String: Any]) {
        self.id = id
        estado = c["s"] as? String ?? ""
        attrs = c["a"] as? [String: Any] ?? [:]
        cambio = Date(timeIntervalSince1970: (c["lc"] as? Double) ?? (c["lu"] as? Double) ?? Date().timeIntervalSince1970)
    }

    /// Aplica un diff `{"+": {...}, "-": {"a": [claves]}}`.
    mutating func aplicar(_ diff: [String: Any]) {
        if let mas = diff["+"] as? [String: Any] {
            if let s = mas["s"] as? String { estado = s }
            if let a = mas["a"] as? [String: Any] { attrs.merge(a) { _, b in b } }
            if let lc = mas["lc"] as? Double { cambio = Date(timeIntervalSince1970: lc) }
            else if mas["s"] != nil, let lu = mas["lu"] as? Double { cambio = Date(timeIntervalSince1970: lu) }
        }
        if let menos = diff["-"] as? [String: Any], let claves = menos["a"] as? [String] {
            claves.forEach { attrs[$0] = nil }
        }
    }

    var dominio: Substring { id.split(separator: ".").first ?? "" }
    var nombre: String { attrs["friendly_name"] as? String ?? id }
    var numero: Double? { Double(estado) }
    var disponible: Bool { estado != "unavailable" && estado != "unknown" && !estado.isEmpty }
    var encendido: Bool { ["on", "open", "playing", "heat", "cool", "heat_cool", "auto", "dry", "fan_only", "armed_away",
                           "armed_home", "armed_night", "triggered"].contains(estado) }
    var esTV: Bool { dominio == "media_player" && texto("device_class") == "tv" }
    /// media_player con turn_on y turn_off (supported_features 128 | 256)
    var seApaga: Bool { dominio == "media_player" && (Int(num("supported_features") ?? 0) & 384) == 384 }
    var unidad: String { attrs["unit_of_measurement"] as? String ?? "" }
    func num(_ k: String) -> Double? {
        if let d = attrs[k] as? Double { return d }
        if let i = attrs[k] as? Int { return Double(i) }
        if let s = attrs[k] as? String { return Double(s) }
        return nil
    }
    func texto(_ k: String) -> String? { attrs[k] as? String }
    /// Desde cuándo está en este estado: el atributo `desde` si lo trae (sensor.presencia_*, 2026-11-04: sobrevive a los
    /// reinicios de HA, que ponen last_changed en la hora del arranque) o last_changed.
    var desde: Date {
        guard let s = texto("desde") else { return cambio }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s) ?? cambio
    }
}

// MARK: manifiesto (ha_dashboards/hogar_app.py → /local/hogar-app/manifest.json)
// Los campos de la versión 2 son opcionales: una app nueva sigue funcionando con un manifiesto viejo y viceversa.

struct Manifiesto: Decodable {
    let version: Int
    let sitio: String
    let nombre: String
    let resumen: Resumen
    let piezas: [Pieza]
    let energia: Energia
    let energia2: Energia2?
    let homelab: [Servidor]
    /// Homelab integrado de Terralta (2026-12-10, app ≥ 1.65.0; hogar_app.homelab_vivo): flujo, pulso, pools, ruta del respaldo,
    /// esta noche y Marbella. Sin él (Marbella, manifiesto viejo) la pestaña sigue con las tarjetas por servidor.
    let homelab_vivo: HomelabVivo?
    struct HomelabVivo: Decodable {
        let detalle_ok: String
        let flujo: Flujo
        let pulso: [Medidor]
        let cpu24: String?
        let pools: [Pool]
        let ruta: [Ficha]
        let noche: [Tarea]
        let marbella: [Ficha]
        struct Flujo: Decodable {
            let red_v, ups_bat, ups_aut, ups_carga, ups_estado, nas_w, nas_temp, ho_w: String
            let nav_ups, nav_nas: String?
            /// consumo real del NAS por su enchufe (1.65.4); < 1 W = el NAS aún no está en él → se muestra la CPU como antes
            let nas_total: String?
            /// Escritorio del Home Office = UPS − NAS (1.66.0): nodo entre el UPS y el ORICO
            let esc_w, nav_esc: String?
            let ramas: [Ficha]
        }
        /// n/i fijos; p/s/c/d = plantillas Jinja (o texto)
        struct Ficha: Decodable, Hashable { let n, i: String; let p, s, c, d, nav: String? }
        struct Medidor: Decodable, Hashable { let n, e, unidad: String; let max: Double; let color: String?; let umbral: [Double]?; let dec: Int?
            /// segunda línea bajo el nombre: estado de esta entidad (GPU → «FileFlows», 1.65.1); «En reposo» no se muestra
            let s: String? }
        struct Pool: Decodable, Hashable { let n, e, d: String; let libre, sano, nav: String? }
        /// días = Calendar.weekday (1 = domingo): solo esos días
        struct Tarea: Decodable, Hashable { let h, n, d, tipo: String; let dias: [Int]? }
    }
    let entidades: [String]
    let ahora: Ahora?
    let seguridad: Seguridad?
    let flujos: [Flujo]?
    let clima: Clima?
    let actividad: Actividad?
    let atencion: String?
    /// equipo → su sensor de potencia (ha_dashboards/potencias.py): «Encendida · 45 W» en fichas y tiles
    let potencias: [String: String]?
    /// entidad de la nube → su par local (Netatmo por HomeKit, 2026-12-11, ≥ 1.69.0): consigna y apagado van al local
    let local_primero: [String: String]?
    /// equipos que calientan (2026-12-06: espejo antiempañante): prendidos se tiñen de rojo como la calefacción
    let calor: [String]?
    /// climate → temperatura de su pieza (2026-12-06, pedido del dueño): el A/C y el termostato del Master muestran el promedio
    /// ajustado (T1 + Netatmo + Qingping, sin el Qingping en windFree), no el sensor del propio equipo
    let temp_clima: [String: String]?
    /// Pestaña «Consumos» de Energía (2026-11-14): categorías y equipos de consumos.json + gas.json (ha_dashboards/consumos.py)
    let consumos: Consumos?
    /// aspiradoras (2026-11-14): sus entidades hermanas (batería, depósito, carga, última misión) para el detalle con controles
    let aspiradoras: [String: Aspiradora]?
    /// luces que «Apagar todas» no toca mientras su modo esté on (2026-11-21: dormitorio de visitas de Marbella, ≥ 1.0.9)
    let luces_aparte: [LucesAparte]?
    /// Casa: Habitada | Cerrada (2026-11-21, ≥ 1.0.17): selector, scripts, vigilante y los pasos que muestra el checklist
    let casa_modo: CasaModo?
    struct CasaModo: Decodable {
        let e, cerrar, abrir, vigilante: String
        let alarma, agua, info: String?
        let pasos_cerrar, pasos_abrir: [String]?
        /// llegada programada (2026-11-24, ≥ 1.3.0): «Abrir para llegar a las…» + anillos de 80/25 km de la geocerca
        let llegada: Llegada?
        struct Llegada: Decodable {
            let e, programada, preparando, camino, anticipo, programar, cancelar: String
            let frio: Bool?
            let desarma_min: Int?
        }
    }
    struct LucesAparte: Decodable { let modo: String; let valor: String?; let luces: [String] }
    /// Respaldo con baterías (2026-11-28, app ≥ 1.18.0, Marbella): Apex 300 + B500K, ATS y plan de cargas
    /// (ha_automations/respaldo_marbella.py). Sus entidades no vienen en `entidades`: la vista las suscribe.
    let respaldo: Respaldo?
    struct Respaldo: Decodable {
        let estado, plan, desde, soc, entrada, salida, solar, a_lleno, salida_ac, modo_carga, estado_apex: String
        let casa, presencia, info: String?
        let packs: [Pack]
        let util, propio_w, tope_w: Double
        let plan_items: [Item]
        let siempre: [String]?
        let panel_w, generador_kva: Double?
        /// 1.22.0: tope de carga (input_number, 80 % por defecto), carga máxima (input_boolean), mantención (input_select +
        /// input_datetime del último ciclo, cada mant_dias, descarga hasta mant_piso), entrada AC del Apex y potencia del auto
        let limite, carga_max, mantencion, ultimo_ciclo, entrada_ac, auto_p: String?
        let mant_dias, mant_piso: Double?
        /// 1.25.0: entidades de Respaldo › Uso (en línea, cortes, carga; respaldo_marbella.py USO)
        let uso: [String: String]?
        struct Pack: Decodable, Hashable { let n: String; let kwh: Double }
        struct Item: Decodable, Hashable { let n, e: String; let inv: Bool?; let i: String? }
        var capacidad: Double { packs.reduce(0) { $0 + $1.kwh } }
        var entidades: [String] { [estado, plan, desde, soc, entrada, salida, solar, a_lleno, salida_ac, modo_carga, estado_apex]
                                  + [casa, presencia, limite, carga_max, mantencion, ultimo_ciclo, entrada_ac, auto_p].compactMap { $0 }
                                  + plan_items.map(\.e) }
    }
    /// proyectos-futuros (2026-11-18): termostato → sensor.termico_* (modelo térmico), persona → sensor.ubicacion_* (AP), sueño
    let termico: [String: String]?
    /// tado X por la nube (Marbella, 2026-11-22, app ≥ 1.0.21): por termostato Matter, los datos de su pieza en tado
    let tado: Tado?
    struct Tado: Decodable {
        let piezas: [String: PiezaTado]
        let caldera_w, gas_w, quemando, precio: String
        let llama_w, kwh_m3: Double?
        let exterior, cuota: String?
        struct PiezaTado: Decodable {
            let nube, valvula, calentando, horas_hoy, ventana, proximo, proxima_temp, manual, manual_fin, bateria, conexion: String
            let gas_w, gas_kwh: String?
            let principal: Bool?
        }
    }
    let ubicacion: [String: String]?
    let sueno: String?
    /// Novedades de la app (README de hogar-ios, `hogar_app.novedades`): Más → Ayuda → Novedades
    let novedades: [Novedad]?
    /// política de avisos editable (2026-11-15): categoría → su interruptor `input_boolean.avisos_push_<id>` (on = push)
    let avisos: [CategoriaAviso]?
    struct CategoriaAviso: Decodable, Hashable, Identifiable { let id, nombre, desc, icono, e: String; let def: Bool }
    struct Novedad: Decodable, Hashable { let v, fecha, titulo, texto: String }
    struct Aspiradora: Decodable, Hashable { let bateria, bolsa, carga, mision: String? }
    /// Audi Q6 (2026-10-29): sección Auto (grupo del Inicio + pestaña). Solo Terralta y solo para `usuarios`.
    let auto: Auto?
    /// 2026-11-13 (app ≥ 0.36): todos los autos del sitio (Audi Q6, Ford Edge ST), cada uno con `id` y `vin`; `auto` queda para las apps viejas
    let autos: [Auto]?
    /// 1.26.0: Consumos › Iluminación por habitación (ha_automations/luces_uso.py): energía (Powercalc) y horas encendida por luz
    let luces_uso: [PiezaLuces]?
    /// 1.28.0: planta de la casa (plano.json) para Ronda y el detalle por pieza; solo Terralta por ahora
    var plano: Plano?   // var (1.49.3): Casa aplica a `puertas` las ediciones del dueño
    /// 1.50.0 (dueño: «tablero en vivo», todos los tableros de cada casa): stacks/ha_dashboards/tablero.json resuelto
    let tablero: Tablero?
    struct Tablero: Decodable, Hashable {
        let tableros: [Panel]
        let circuitos: [String: Circuito]
        /// 1.55.0: el árbol editable (semilla; lo editado vive en HA, `hogar_tableros`)
        let arbol: ArbolT?
        struct Panel: Decodable, Hashable, Identifiable {
            let id, n: String
            let sub: String?
            let total: String?
            let rieles: [Riel]
        }
        struct Riel: Decodable, Hashable { let n: String; let m: [Modulo] }
        /// [texto, ancho en módulos DIN, tipo, circuito?]
        struct Modulo: Decodable, Hashable {
            let texto: String; let ancho: Int; let tipo: String; let c: String?
            init(from d: Decoder) throws {
                var u = try d.unkeyedContainer()
                texto = try u.decode(String.self); ancho = try u.decode(Int.self); tipo = try u.decode(String.self)
                c = u.isAtEnd ? nil : try u.decodeIfPresent(String.self)
            }
        }
        struct Circuito: Decodable, Hashable {
            let n: String
            let w: [String]
            let completo: Bool?
            let plan, nota, corte: String?
            let nunca, vacante: Bool?
        }
    }
    struct PiezaLuces: Decodable, Hashable, Identifiable {
        let id, n: String
        let luces: [Luz]
        struct Luz: Decodable, Hashable { let n, e: String; let luz, h, w: String? }   // w = W en vivo (1.26.5)
    }

    struct Auto: Decodable {
        let nombre: String
        /// id corto («q6», «edge»), VIN (lo lee la app del adaptador OBD para saber de qué auto es), nombre corto y tipo («ev» / «gasolina»)
        let id, vin, corto, tipo: String?
        /// 2026-11-13: alerta de nivel bajo en el Inicio (bencina del Edge, batería del Q6): bajo `bajo` % aparece, sobre `rearmar` % se re-arma
        let alerta: AlertaNivel?
        let foto: String?
        let usuarios: [String]?
        let carga, autonomia, energia, maxima, lectura, velocidad, exterior, bat12, v12, odometro, consumo, celdas: String?
        let en_linea, usb, lte, ubicacion, wallbox, sesion: String?
        /// 2026-10-30: «en marcha» del iPhone/Otto, la caja aparte, el tracker viejo del Otto y los pedidos OBD (AutoQ6)
        let otto, ubicacion_otto: String?
        let obd: AutoQ6.OBD?
        /// cargas del auto (2026-11-16, ≥ 0.63.0): sesiones de otto-telemetria y precios de referencia
        let cargas: Cargas?
        /// viajes guardados (otto-telemetria, 2026-11-16): lista de recorridos y tendencia del consumo
        let viajes: String?
        struct Cargas: Decodable, Hashable {
            let sesiones, curvas, dc_precio, dc_descuento, dc_factor, ac_precio, editar, wb_costo: String
        }
        /// 2026-10-30: salud (energía máx. contra la de entrega) y temperatura y celdas de la batería (BMS)
        let salud, temp_bat_max, temp_bat_min, celda_max, celda_min: String?
        /// 2026-10-30: catálogo del grupo «Batería» (hogar_app.BATERIA_Q6); el usuario elige cuáles ver y su orden
        let bateria: [FichaBateria]?
        /// 2026-11-06 (v0.21): secciones de la pantalla del Auto (Viaje, Batería de alto voltaje, de 12 V, Ambiente); las
        /// fichas del catálogo se agrupan por su `seccion`. Sin esto (manifiesto viejo) = el grupo «Batería» de antes
        let secciones: [SeccionAuto]?
    }

    /// `por`: nil = % (carga) · "autonomia" = km contra `km_bajo`/`km_rearmar` (1.5.4: el Edge avisa con la reserva del auto,
    /// ~80 km). `bajo`/`rearmar` quedan en % para las apps anteriores
    struct AlertaNivel: Decodable {
        let bajo, rearmar: Double; let titulo: String; let por: String?; let km_bajo, km_rearmar: Double?
        var porKm: Bool { por == "autonomia" && km_bajo != nil }
        /// umbrales efectivos (km si va por autonomía; si no, %)
        var umbralBajo: Double { porKm ? km_bajo! : bajo }
        var umbralRearmar: Double { porKm ? (km_rearmar ?? km_bajo! * 1.5) : rearmar }
    }

    struct SeccionAuto: Decodable, Identifiable, Hashable {
        let id, titulo, icono: String
    }

    /// Una ficha posible del grupo «Batería». tipo: valor (ent) · rango (ent–ent2) · salud (valor con color por umbral);
    /// `sub` = subtítulo con «{}» reemplazado por ent2 (con dec2 decimales)
    struct FichaBateria: Decodable, Identifiable, Hashable {
        let clave, etiqueta, icono, color: String
        let ent: String
        let ent2, tipo, unidad, sub, seccion, fila, sub_fila: String?
        let dec, dec2: Int?
        let defecto: Bool?
        var id: String { clave }
    }

    struct Resumen: Decodable {
        let potencia, kwh_hoy, gasto_hoy, precio, temp, hum, ventanas, luces: String?
        let personas, alarma, puerta, agua, clima, wallbox: String?
    }

    struct Par: Decodable, Hashable { let n: String; let e: String }
    /// `siempre` / `salud`: equipos siempre encendidos (hogar_sitios.SIEMPRE): ícono siempre iluminado y `sensor.salud_<id>` para el punto de salud
    struct ConIcono: Decodable, Hashable { let n: String; let e: String; let i: String; let siempre: Bool?; let salud: String? }

    struct Pieza: Decodable, Identifiable, Hashable {
        let id, nombre, titulo, icono: String
        let corto, orden: String?
        let dentro_de: String?
        let exterior: Bool
        /// pieza técnica (closet de networking, 2026-11-15): su temperatura es de equipos, no entra a promedios ni extremos
        var tecnica: Bool?
        /// entra a los cálculos de clima de la casa (promedio, más cálida/fría, humedades)
        var habitacional: Bool { !exterior && tecnica != true }
        let autos: Bool?     // pieza de los autos (Estacionamientos): fichas de los autos del sitio por geocerca
        let luces: [Par]
        let temp, hum, co2: String?
        var pm25: String?   // 2026-11-12: el punto de la ficha toma lo peor entre CO₂, PM2,5 y humedad
        let temp_lenta: Bool?
        let ventanas, puertas: [String]
        let termostatos: [Par]
        let ac, purificador, extractor, presencia: String?
        let interruptores, equipos: [ConIcono]
        let parlante, tv: Par?
        let escenas: [ConIcono]?
        let camaras: [Par]?
        let aperturas: [Apertura]?
        let clima_ext: ClimaExt?
        let tv_arte: String?   // binary_sensor «modo arte» del Samsung The Frame de la pieza (2026-11-11)

        struct Apertura: Decodable, Hashable {
            let n: String; let e: String; let tipo: String
            /// interruptor «bypass» de Ajax del sensor (2026-11-23, app ≥ 1.2.4): encendido = en pausa (no cuenta ni avisa)
            var b: String? = nil
        }

        /// Lo exterior que la ficha muestra como insignia (UV, lluvia, viento). Cada dato: entidad, atributo opcional
        /// (el pronóstico de Terralta trae `uv_index` y `wind_speed` como atributos del `weather`), umbral `min` y,
        /// para la lluvia del pronóstico, los estados que cuentan como lluvia.
        struct ClimaExt: Decodable, Hashable {
            let uv, lluvia, viento: Dato?
            struct Dato: Decodable, Hashable { let e: String; let attr: String?; let min: Double?; let estados: [String]? }
        }

        var nombreCorto: String { corto ?? nombre }
        /// Aperturas con nombre (v2) o, con un manifiesto viejo, las ventanas y puertas sueltas.
        var vanos: [Apertura] {
            aperturas ?? (ventanas.map { Apertura(n: "Ventana", e: $0, tipo: "ventana") }
                          + puertas.map { Apertura(n: "Puerta", e: $0, tipo: "puerta") })
        }
    }

    struct Consumos: Decodable {
        let categorias: [Cat]
        let precio: String
        let gas: Gas?
        let depto: Depto?     // base del «% del depto» (Terralta: canal 1; Marbella: el empalme)
        /// estadística del costo del auto (Terralta `energia:costo_wallbox`): va aparte, fuera de la dona (≥ 1.1.0)
        let wallbox: String?
        /// estadística del costo de la luz del medidor sin el auto (`energia:costo_casa`): el total eléctrico del mes (≥ 1.1.0)
        let luz: String?
        /// historia por boletas (1.11.0): luz / gas / agua → periodos con cantidad y $ (consumos.boletas de hogar_app)
        var boletas: [String: Boletas]? = nil
        struct Boletas: Decodable, Hashable {
            let unidad, proveedor: String
            let b: [B]
            struct B: Decodable, Hashable { let d, h: String; let q, clp: Double }
        }
        struct Depto: Decodable, Hashable { let nombre: String; let e: [String] }
        struct Cat: Decodable, Identifiable, Hashable {
            let id, nombre, icono, color: String
            let equipos: [Eq]
            /// entidades que abren la categoría completa (1.10.0: «Electrodomésticos» de la cocina abre Consumos → Cocina)
            var abre: [String]? = nil
        }
        struct Eq: Decodable, Identifiable, Hashable {
            let id, n, i: String
            let e, p: [String]          // energía (kWh) y potencia (W); vacío = «Sin medir»
            let fuente, costo, volumen, nota: String?
            /// lavadora / secadora / lavavajillas: la entidad de su estado («Lavando», «En ciclo»…), para abrir su ficha desde ahí
            let estado: String?
            let medido: Bool?
            /// cuenta ciclos (lavadora, secadora, plancha, lavavajillas): «N ciclos en 30 días · ≈ $ por ciclo» (2026-11-15)
            let ciclos: Bool?
            /// fuera del medidor del depto (Terralta: la bodega, en el canal 0): suma aparte al total del mes (≥ 1.1.0)
            let fuera: Bool?
            /// reparto de un medidor entre piezas (A/C multi-split: unidad exterior → Master · Living; 2026-12-11, ≥ 1.69.0).
            /// Las partes no suman al total de la categoría (ya está en el medidor); lo que el medidor tiene y ellas no = «Unidad sola»
            let partes: [Eq]?
            var esGas: Bool { fuente == "gas" }
            /// agua potable del agua caliente (duchas, otros usos; 2026-11-21): costo y volumen, sin kWh
            var esAgua: Bool { fuente == "agua" }
            var esLuz: Bool { !esGas && !esAgua }
            /// el tipo del gasto para «cómo se compone»: Agua · Electricidad · Gas
            var tipo: String { esAgua ? "Agua" : esGas ? "Gas" : "Electricidad" }
            var conSensor: Bool { (!e.isEmpty || (esAgua && costo != nil)) && medido != false }
        }
        struct Gas: Decodable, Hashable {
            let proveedor, modelo, precio, ciclo, unidad: String
            let base: Double?
            let kwh_unidad: Double?   // kWh por m³s / m³: el gas se muestra en su unidad (≥ 0.64.5)
        }
    }

    /// Energía nativa (≥ 1.2.0): empalme, ramas, costos exactos, partes de Infraestructura, cuentas (hogar_app.energia_nativa)
    struct Energia2: Decodable {
        let empalme: String
        let corriente: String?
        let capacidad_a: Double?
        let ramas: [Rama]
        let resto: Rama?
        let costo_casa: String
        let costo_wallbox, kwh_wallbox: String?
        let infra: [Parte]
        let standby, luz_mes, kwh_hoy: String
        let cuentas: [String]
        /// hoja «Empalme» (1.54.0, 2026-12-06): tensión, alerta de umbral (empalme_alerta.py) y equipos medidos para «¿quién causó el peak?»
        var voltaje: String? = nil
        var alerta: Alerta? = nil
        var equipos: [Equipo]? = nil
        struct Alerta: Decodable, Hashable { let nivel, alto, critico, peak, desde: String }
        struct Equipo: Decodable, Hashable { let n: String; let p: [String] }
        struct Rama: Decodable, Hashable { let n: String; let p: String?; let i: String; let c: String }
        struct Parte: Decodable, Hashable { let n, c: String; let e, p, costo: [String] }
    }

    struct Energia: Decodable {
        let tarifa, total, total_hoy: String
        let red, red_kwh: String?
        let always: [Item]
        let items: [Item]
        struct Item: Decodable, Hashable {
            let n: String
            let e: [String]      // potencia (W)
            let k: [String]      // energía acumulada (kWh) → cambio del día por estadísticas
            let i: String?
            let c: String?
        }
    }

    struct Servidor: Decodable, Hashable {
        let titulo, icono: String
        let barras: [Barra]
        let fichas: [Ficha]
        struct Barra: Decodable, Hashable { let n, e, color, unidad: String; let dec: Int? }
        /// Ficha-plantilla: p/s/i/c son plantillas Jinja (o texto) que HA renderiza (render_template)
        struct Ficha: Decodable, Hashable { let e: String?; let p, s, i, c: String }
    }

    struct Ahora: Decodable {
        let lavanderia: [Par]
        let cocina: [ConIcono]
        let lavavajillas, aspiradora, plex, parlante_activo, parlantes_activos, depto, red, gasto_mes: String?
        let wallbox: Wallbox?
        /// cargador comprado y aún sin conectar a HA (Marbella: VIARIS, 2026-12-02): la sección sale en vista previa
        let cargador_previo: CargadorPrevio?
        struct CargadorPrevio: Decodable, Hashable { let modelo: String; let kw, max_a, limite_a: Double; let hora, ocpp: String }
        let deshumidificador: String?
        let deshum_secando: String?   // binary_sensor del compresor funcionando (2026-11-14)
        let deshum_bloqueo: String?   // input_boolean del bloqueo por fuga (2026-11-21, botón Rearmar)
        // programa (desagüe / depósito / deshabilitado), depósito lleno y pausa por ventana (2026-11-21, ≥ 1.0.7)
        let deshum_programa, deshum_deposito, deshum_pausa: String?
        // banda de humedad del inicio (2026-11-21, ≥ 1.0.8): motivo (atributo clave), control (atributo pieza), techo
        // (atributo meta = donde apaga) y kWh del mes
        let deshum_motivo, deshum_control, deshum_techo, deshum_kwh_mes: String?
        // CO₂ de la noche (2026-11-21, ≥ 1.0.10): sensor.co2_noche y los flujos que de noche preguntan antes si ventilar
        let co2_noche: String?
        let co2_chequeo: [String]?
        let estacion: [String: String]?   // WeatherFlow: temp, hum, viento, rafaga, lluvia, intensidad, uv, rayos…
        struct Wallbox: Decodable {
            let p: String
            let v, max, sesion_kwh, sesion_km, estado, kwh: String?
            /// control de la carga (2026-11-15, ≥ 0.60.0): auto enchufado (binary_sensor), interruptor de la integración,
            /// scripts cargar / pausar / volver al horario y la tarifa del momento (para confirmar)
            let enchufado, carga, cargar, pausar, horario, tarifa: String?
            /// horario de HA (1.19.0, Wallbox por OCPP): hora de todos los días, carga especial (una vez) y su script
            let hora_prog, especial, programar: String?
            /// 1.48.1: tarifa plana (Marbella): parte al enchufar, sin hora de todos los días ni botón «Horario»
            let al_enchufar: Bool?
            /// 1.21.0 (OCPP): límite según la casa (input_number), corrientes del empalme y del cargador (Pro 3EM) y su tope,
            /// tiempo de la sesión, conexión (estado OCPP), último latido y motivo de término
            let limite, empalme_a, auto_a, tiempo, conexion, latido, fin: String?
            let limite_a: Double?
        }
    }

    struct Seguridad: Decodable {
        let alarma, agua, puerta: String
        let timbre: String?
        let detectores: [Par]
        let camaras: [Par]
        let sismografo: [String: String]?   // n1, n2, pga, dur, mm, onda, eventos (ha_automations/sismo.py)
    }

    struct Flujo: Decodable, Hashable { let n: String; let e: String; let i: String; let prende: Bool }

    struct Clima: Decodable {
        let calefaccion: [Circuito]
        let ajustes_ac: AjustesAC?
        let aire, calefaccion_activa: String?
        let casa: CalefCasa?
        /// Modo de la calefacción de toda la casa (Netatmo: Programa/Ausente/Antiheladas son de la casa; Turbo por pieza)
        struct CalefCasa: Decodable { let modo: String; let programa: String?; let presets_casa: [String]; let presets_pieza: [String] }
        struct Circuito: Decodable, Hashable { let n: String; let e: String; let espacios: [String] }
        struct AjustesAC: Decodable { let auto: String; let numeros: [ConIcono] }
        /// Clima 10/10 (2026-11-24, ≥ 1.4.0): un equipo por A/C y uno por calefacción (la caldera con sus circuitos) → `ClimaDetalle`
        let equipos: [Equipo]?
        struct Equipo: Decodable, Identifiable, Hashable {
            let id, tipo, n, estado, potencia: String
            let e, temp, consigna, energia, costo, precio, exterior, modo, enchufe, enchufe_w, llama, anticipo: String?
            /// bitácora de cambios del A/C (sensor.clima_ac_bitacora, ≥ 1.17.0)
            let bitacora: String?
            /// input_number de Confort y «prende a» del A/C (2026-12-06, ≥ 1.53.6): se ajustan tocando la cápsula del detalle
            let consigna_h, umbral_h: String?
            let on_w: Double
            let llama_w, bomba_w: Double?
            let nube: [String]?
            let circuitos: [Circuito]
            struct Circuito: Decodable, Hashable {
                let n, e: String; let accion, temp, termico: String?
                /// «Radiador Living» → «Living» (como la lista de Clima)
                var nombre: String { n.replacingOccurrences(of: "Radiador ", with: "") }
            }
            var esAC: Bool { tipo == "ac" }
            /// el equipo que se abre al tocar `entidad` (el A/C o uno de los termostatos de la calefacción)
            func abre(_ entidad: String) -> Bool { e == entidad || circuitos.contains { $0.e == entidad || $0.accion == entidad } }
        }
    }

    struct Actividad: Decodable {
        let entidades: [String: Regla]
        let avisos: String?
        /// 2026-11-13: expresiones (sin distinguir mayúsculas) de avisos viejos y verbosos que la pestaña Avisos esconde
        let ocultar: [String]?
        /// 2026-11-21: áreas de HA de la zona social (living, cocina, comedor) y el sensor de personas en casa: con gente en
        /// casa el movimiento de esas áreas no sale y el resto sale como una fila por visita
        let zona_social: [String]?
        let personas: String?
        /// estado → [texto, ícono, color]
        struct Regla: Decodable { let cat: String; let estados: [String: [String]] }
    }

    var principales: [Pieza] { piezas.filter { $0.dentro_de == nil } }
    func hijas(de p: Pieza) -> [Pieza] { piezas.filter { $0.dentro_de == p.id } }
    var camarasTodas: [Par] {
        var vistas = Set<String>()
        return ((seguridad?.camaras ?? []) + piezas.flatMap { $0.camaras ?? [] }).filter { vistas.insert($0.e).inserted }
    }
}
