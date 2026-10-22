import SwiftUI

struct InicioView: View {
    @Environment(Casa.self) private var casa
    @State private var ajustes = false
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EstadoConexion()
                    if let r = casa.manifiesto?.resumen {
                        Seccion(titulo: "Ahora") {
                            LazyVGrid(columns: cols, spacing: 10) { fichas(r) }
                        }
                    }
                    LucesEncendidas()
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .navigationTitle(casa.sitio.nombre)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { ajustes = true } label: { Image(systemName: "gearshape") }
                }
                if casa.remoto {
                    ToolbarItem(placement: .topBarLeading) {
                        Image(systemName: "globe").foregroundStyle(.secondary).accessibilityLabel("Fuera de casa")
                    }
                }
            }
            .sheet(isPresented: $ajustes) { AjustesView() }
        }
    }

    @ViewBuilder
    private func fichas(_ r: Manifiesto.Resumen) -> some View {
        let pot = casa.e(r.potencia)?.numero
        Ficha(icono: "mdi:home-lightning-bolt-outline", valor: Fmt.watts(pot),
              etiqueta: casa.e(r.precio)?.numero.map { "$\(Fmt.num($0))/kWh" } ?? "Casa", color: .hogar("amber"))
        Ficha(icono: "mdi:calendar-today", valor: Fmt.kwh(casa.e(r.kwh_hoy)?.numero),
              etiqueta: "Hoy " + Fmt.pesos(casa.e(r.gasto_hoy)?.numero), color: .hogar("blue"))
        Ficha(icono: "mdi:home-thermometer-outline", valor: Fmt.grados(casa.e(r.temp)?.numero),
              etiqueta: "Interior · \(Fmt.num(casa.e(r.hum)?.numero)) %", color: .hogar("green"))
        if let a = casa.e(r.alarma) {
            Ficha(icono: a.estado == "disarmed" ? "mdi:shield-off-outline" : "mdi:shield-lock",
                  valor: Self.alarma(a.estado), etiqueta: "Alarma",
                  color: a.estado == "triggered" ? .hogar("red") : a.estado == "disarmed" ? .hogar("grey") : .hogar("green"))
        }
        if let p = casa.e(r.puerta) {
            Ficha(icono: p.encendido ? "mdi:door-open" : "mdi:door-closed", valor: p.encendido ? "Abierta" : "Cerrada",
                  etiqueta: "Puerta", color: p.encendido ? .hogar("orange") : .hogar("green"))
        }
        if let v = casa.e(r.ventanas) {
            let n = Int(v.numero ?? 0)
            Ficha(icono: n > 0 ? "mdi:window-open-variant" : "mdi:window-closed-variant",
                  valor: n == 0 ? "Cerradas" : "\(n) abierta\(n == 1 ? "" : "s")", etiqueta: "Ventanas",
                  color: n > 0 ? .hogar("orange") : .hogar("green"))
        }
        if let pe = casa.e(r.personas) {
            Ficha(icono: "mdi:account-group-outline", valor: pe.estado == "0" ? "Nadie" : pe.estado,
                  etiqueta: "En casa", color: .hogar("indigo"))
        }
        if let w = casa.e(r.clima) {
            Ficha(icono: Self.iconoClima(w.estado), valor: Fmt.grados(w.num("temperature")),
                  etiqueta: Self.clima(w.estado), color: .hogar("teal"))
        }
        if let wb = casa.e(r.wallbox), (wb.numero ?? 0) > 200 {
            Ficha(icono: "mdi:ev-station", valor: Fmt.watts(wb.numero), etiqueta: "Wallbox cargando", color: .hogar("green"))
        }
    }

    static func alarma(_ s: String) -> String {
        ["disarmed": "Desarmada", "armed_away": "Armada", "armed_home": "En casa", "armed_night": "Noche",
         "arming": "Armando", "pending": "Pendiente", "triggered": "¡Disparada!"][s] ?? s
    }

    static func clima(_ s: String) -> String {
        ["sunny": "Despejado", "clear-night": "Despejado", "partlycloudy": "Parcial", "cloudy": "Nublado", "rainy": "Lluvia",
         "pouring": "Lluvia fuerte", "fog": "Niebla", "windy": "Viento", "snowy": "Nieve", "lightning": "Tormenta",
         "lightning-rainy": "Tormenta"][s] ?? s
    }

    static func iconoClima(_ s: String) -> String {
        ["sunny": "mdi:weather-sunny", "clear-night": "mdi:weather-night", "partlycloudy": "mdi:weather-partly-cloudy",
         "cloudy": "mdi:weather-cloudy", "rainy": "mdi:weather-rainy", "pouring": "mdi:weather-pouring",
         "fog": "mdi:weather-fog", "windy": "mdi:weather-windy"][s] ?? "mdi:weather-cloudy"
    }
}

/// Luces prendidas ahora, por pieza, con interruptor y «Apagar todas».
struct LucesEncendidas: View {
    @Environment(Casa.self) private var casa
    private struct Prendida: Identifiable { let id: String; let nombre: String }

    var body: some View {
        let piezas = casa.manifiesto?.piezas ?? []
        let prendidas = piezas.flatMap { p in
            p.luces.filter { casa.e($0.e)?.estado == "on" }.map { Prendida(id: $0.e, nombre: "\(p.nombre) · \($0.n)") }
        }
        if !prendidas.isEmpty {
            Seccion(titulo: "Luces prendidas · \(prendidas.count)", icono: "mdi:lightbulb-group") {
                Tarjeta {
                    VStack(spacing: 0) {
                        ForEach(prendidas) { l in
                            FilaLuz(nombre: l.nombre, entidad: l.id)
                            if l.id != prendidas.last?.id { Divider() }
                        }
                        Button(role: .destructive) {
                            casa.servicio("light", "turn_off", entidad: nil, datos: ["entity_id": prendidas.map(\.id)])
                        } label: {
                            Label("Apagar todas", systemImage: "lightbulb.slash").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered).padding(.top, 10)
                    }
                }
            }
        }
    }
}
