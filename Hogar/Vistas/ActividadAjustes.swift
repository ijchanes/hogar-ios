import SwiftUI

/// Qué categorías muestra la Actividad: la misma configuración del Hogar web («Timeline / Actividad» en Configuración de
/// la app), guardada en `input_text.hogar_config_app` como `{"t": [categorías apagadas], …}`: se comparte entre el web y
/// todos los teléfonos. «movimiento» es propio de la app (el feed del inicio); el web lo ignora.
enum CatActividad {
    static let entidad = "input_text.hogar_config_app"
    static let todas: [(id: String, nombre: String, icono: String, color: String)] = [
        ("presencia", "Presencia (llegadas y salidas)", "mdi:home-account", "green"),
        ("seguridad", "Seguridad, alarma, timbre y agua", "mdi:shield-home", "red"),
        ("aperturas", "Puertas y ventanas", "mdi:door-open", "orange"),
        ("movimiento", "Movimiento", "mdi:motion-sensor", "amber"),
        ("energia", "Energía, lavado y electrodomésticos", "mdi:washing-machine", "blue"),
        ("flujos", "Flujos accionados", "mdi:script-text-play", "amber"),
        ("avisos", "Avisos y notificaciones", "mdi:bell-outline", "purple"),
    ]
}

extension Casa {
    private var configApp: [String: Any] {
        guard let s = e(CatActividad.entidad)?.estado, let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [:] }
        return o
    }

    /// Categorías apagadas (vacío = se ve todo).
    var actividadApagada: Set<String> { Set((configApp["t"] as? [String]) ?? []) }

    func muestra(_ cat: String?) -> Bool { cat.map { !actividadApagada.contains($0) } ?? true }

    func alternarActividad(_ cat: String) {
        var o = configApp
        var t = actividadApagada
        if t.contains(cat) { t.remove(cat) } else { t.insert(cat) }
        o["t"] = t.sorted()
        guard let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8), s.count <= 255 else { return }
        servicio("input_text", "set_value", entidad: CatActividad.entidad, datos: ["value": s])
    }
}

struct ActividadAjustes: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(CatActividad.todas, id: \.id) { c in
                        Toggle(isOn: Binding(get: { casa.muestra(c.id) }, set: { _ in casa.alternarActividad(c.id) })) {
                            Label { Text(c.nombre) } icon: { Icono(nombre: c.icono, tam: 18).foregroundStyle(Color.hogar(c.color)) }
                        }
                    }
                } footer: {
                    NotaInfo(texto: "Es la misma configuración del Hogar web (Configuración de la app → Timeline): vale para todos los teléfonos de \(casa.sitio.nombre). Las alertas activas siempre se muestran.")
                }
            }
            .navigationTitle("Qué mostrar en Actividad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
            .task { await casa.suscribirExtra([CatActividad.entidad]) }
        }
        .presentationDetents([.medium, .large]).hojaOpaca()
    }
}


extension Casa {
    /// Luces que una acción masiva («Apagar todas») deja fuera ahora: las de un modo activo (visitas en casa, 2026-11-21)
    var lucesAparte: Set<String> {
        Set((manifiesto?.luces_aparte ?? []).filter { e($0.modo)?.estado == ($0.valor ?? "on") }.flatMap(\.luces))
    }
}
