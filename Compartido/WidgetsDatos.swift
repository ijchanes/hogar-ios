import Foundation

/// Datos de los widgets de 2026-10-31 (Energía por casa, Humedad, Audi Q6 y Casa). Los lee `Lector` con una plantilla
/// por widget; las entidades salen del `resumen` del manifiesto (`hogar_app.py`).

struct EquipoW: Codable, Hashable {
    let nombre: String
    let w: Double
    var color: String? = nil   // color del rubro en Consumos (`consumos.json`), para teñir su ficha (1.12.0)
}

struct EnergiaSitio: Codable {
    let id, nombre: String
    let w, kwh, clp, kwhMes, clpMes, precio: Double?
    /// kW medio de cada media hora de las últimas 24 h (48 valores, el último = la media hora recién cerrada)
    let curva: [Double]
    let top: [EquipoW]
    /// W del Always On (mínimo nocturno real, `sensor.consumo_base_<sitio>_noche`): franja al pie de la curva (1.12.0)
    var base: Double? = nil

    /// Las 49 muestras de kWh acumulados de hoy (`sensor.hogar_curva_24h`, cada 30 min) → kW medio por media hora.
    /// Al pasar la medianoche el contador vuelve a 0: esa media hora se toma como la muestra misma.
    static func mediasHoras(_ kwh: [Double]) -> [Double] {
        guard kwh.count > 1 else { return [] }
        return zip(kwh.dropFirst(), kwh).map { nuevo, viejo in
            let d = nuevo >= viejo ? nuevo - viejo : nuevo
            return max(0, d) * 2
        }
    }
}

struct PiezaValor: Codable, Hashable {
    let nombre: String
    let valor: Double
}

struct HumedadSitio: Codable {
    let id, nombre: String
    let promedio: Double?
    /// de la más húmeda a la más seca (sin baños)
    let piezas: [PiezaValor]
    let deshum: String?        // estado del humidifier (on / off) o nil si el sitio no tiene
    let meta: Double?          // humedad objetivo del deshumidificador
    let deshumW: Double?
    var clpMes: Double? = nil  // gasto del deshumidificador en el mes (kWh del mes × tarifa)
    // programa (1.0.7): la frase y la clave de sensor.deshumificador_motivo, la humedad que controla el equipo (pieza más
    // húmeda o Antonia con el depósito) y el techo del programa (68 con el depósito, dinámico con el desagüe)
    var motivo: String? = nil
    var clave: String? = nil
    var control: Double? = nil
    var piezaControl: String? = nil
    var techo: Double? = nil
    // 1.12.0: ciclos del compresor y litros extraídos hoy (texto de costo/ciclos del widget)
    var ciclos: Double? = nil
    var litros: Double? = nil

    /// compresor funcionando: > 100 W (al partir pasa ~30 s por ~55 W de ventilador)
    var deshumidificando: Bool { clave.map { $0 == "secando" } ?? ((deshumW ?? 0) > 100) }
}

struct AutoEstado: Codable {
    let carga, autonomia: Double?
    let enMarcha: Bool
    let wallboxW: Double?
    let lectura: Date?
    let consumo: Double?

    var cargando: Bool { (wallboxW ?? 0) > 50 }
}

/// Widget de cada A/C de Terralta (2026-11-27, app 1.14.0): `sensor.clima_ac_<k>_estado` (clave, temperatura que decide,
/// consigna, umbral, Smart/Manual) + el climate (consigna del equipo, ventilador, preset) + W y la temperatura de afuera.
struct AireEstado: Codable {
    let id, nombre, climate: String
    let clave: String?       // enfriando · espera · apagado · ventilando · secando · calentando · funcionando · pausa · exterior · senal
    let temp, consigna, umbral: Double?
    let smart: Bool
    let sp: Double?          // a cuánto está el equipo
    let ventilador, preset: String?
    let w, exterior: Double?
    /// hasta cuándo su programa está en pausa por un ajuste a mano (escalonado del Master; 1.16.0)
    var pausaHasta: Date? = nil

    /// el equipo está prendido (en cualquier modo)
    var prendido: Bool { ["enfriando", "espera", "ventilando", "secando", "calentando", "funcionando"].contains(clave ?? "") }
    var windFree: Bool { preset == "wind_free" }
    var enPausa: Bool { smart && (pausaHasta.map { $0 > .now } ?? false) }
}

/// Widget mediano «Aire acondicionado» (1.15.0): los dos A/C + la única unidad exterior (un compresor para los dos)
struct AiresEstado: Codable {
    let equipos: [AireEstado]
    let unidadW: Double?
    let exterior: Double?
    var compresor: Bool { (unidadW ?? 0) > 60 }
}

struct CasaEstado: Codable {
    let id, nombre: String
    let alarma: String?
    let personas, luces, ventanas: Int?
    let puertaAbierta: Bool?
    let temp, hum: Double?
}

/// Última lectura buena de cada widget (si no hay red se muestra marcada como vieja).
enum CacheWidget {
    static func guardar<T: Encodable>(_ v: T, _ clave: String) {
        Lector.compartidos.set(try? JSONEncoder().encode(v), forKey: "w.\(clave)")
        Lector.compartidos.set(Date().timeIntervalSince1970, forKey: "w.\(clave).t")
    }

    static func leer<T: Decodable>(_ tipo: T.Type, _ clave: String) -> (T, Date)? {
        guard let d = Lector.compartidos.data(forKey: "w.\(clave)"), let v = try? JSONDecoder().decode(tipo, from: d)
        else { return nil }
        return (v, Date(timeIntervalSince1970: Lector.compartidos.double(forKey: "w.\(clave).t")))
    }
}
