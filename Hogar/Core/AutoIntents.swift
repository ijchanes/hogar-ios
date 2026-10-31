import AppIntents

/// «Audi Q6: CarPlay» (2026-10-30): la corre una automatización personal de Atajos «Al conectar CarPlay» (conectado) y
/// otra «Al desconectar CarPlay» (desconectado), sin abrir la app. Avisa a HA al instante (binary_sensor.audi_q6_carplay
/// → «en marcha») y arranca el GPS del viaje y la conexión con el adaptador OBD (AutoQ6).
// Ojo (2026-10-30, error 90626 de App Store Connect): la descripción de un App Intent no puede decir «iPhone»
struct AutoCarPlay: AppIntent {
    static var title: LocalizedStringResource = "Audi Q6: CarPlay"
    static var description = IntentDescription("Avisa a la casa que este teléfono se conectó o se desconectó de CarPlay en el Audi.")
    static var openAppWhenRun = false

    @Parameter(title: "Conectado", default: true)
    var conectado: Bool

    static var parameterSummary: some ParameterSummary { Summary("CarPlay del Audi conectado: \(\.$conectado)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        await AutoQ6.compartido.carplay(conectado)
        return .result()
    }
}

struct AtajosHogar: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AutoCarPlay(), phrases: ["CarPlay del Audi en \(.applicationName)"],
                    shortTitle: "CarPlay del Audi", systemImageName: "car.side")
        // «Oye Siri, pregúntale a Hogar» → Siri pide la pregunta (PreguntaIntent.swift, 2026-10-31)
        AppShortcut(intent: PreguntarCasa(), phrases: ["Pregúntale a \(.applicationName)", "Pregunta a \(.applicationName)",
                                                       "Consulta a \(.applicationName)"],
                    shortTitle: "Preguntarle a la casa", systemImageName: "house.and.flag")
    }
}
