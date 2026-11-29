import AppIntents

/// «Audi Q6: CarPlay» (2026-10-30): la corre una automatización personal de Atajos «Al conectar CarPlay» (conectado) y
/// otra «Al desconectar CarPlay» (desconectado), sin abrir la app. Avisa a HA al instante (binary_sensor.audi_q6_carplay
/// → «en marcha») y arranca el GPS del viaje y la conexión con el adaptador OBD (AutoQ6).
// Ojo (2026-10-30, error 90626 de App Store Connect): la descripción de un App Intent no puede decir «iPhone»
/// El auto del atajo (2026-11-14: el Ford Edge ST también tiene CarPlay; antes la acción era solo del Audi y avisaba siempre «q6»).
enum AutoCarPlayElegido: String, AppEnum {
    case q6, edge
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Auto"
    static var caseDisplayRepresentations: [AutoCarPlayElegido: DisplayRepresentation] = [.q6: "Audi Q6 e-tron", .edge: "Ford Edge ST"]
}

struct AutoCarPlay: AppIntent {
    static var title: LocalizedStringResource = "Auto: CarPlay"
    static var description = IntentDescription("Avisa a la casa que este teléfono se conectó o se desconectó de CarPlay en un auto (Audi Q6 o Ford Edge ST).")
    static var openAppWhenRun = false

    @Parameter(title: "Conectado", default: true)
    var conectado: Bool

    @Parameter(title: "Auto", default: .q6)
    var auto: AutoCarPlayElegido

    static var parameterSummary: some ParameterSummary { Summary("CarPlay de \(\.$auto) conectado: \(\.$conectado)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        await AutoQ6.compartido.carplay(conectado, auto: auto.rawValue)
        return .result()
    }
}

/// «Voy a casa» (1.20.0, 2026-11-29): avisa a la casa más cercana con la llegada estimada; HA prende el A/C que haga falta.
struct VoyACasa: AppIntent {
    static var title: LocalizedStringResource = "Voy a casa"
    static var description = IntentDescription("Avisa a la casa que vas en camino para que prenda el aire acondicionado a tiempo.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await Geocerca.compartida.voyACasa()))
    }
}

struct AtajosHogar: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: VoyACasa(), phrases: ["Voy a casa en \(.applicationName)", "Voy a la casa con \(.applicationName)"],
                    shortTitle: "Voy a casa", systemImageName: "car.side.arrowtriangle.up")
        AppShortcut(intent: AutoCarPlay(), phrases: ["CarPlay del auto en \(.applicationName)"],
                    shortTitle: "CarPlay del auto", systemImageName: "car.side")
        // «Pregúntale a Hogar» (HA por /api/conversation/process) retirado el 2026-10-31: el dueño se queda con Siri
        // contra Casa (Matter); en git, v0.18.0
    }
}
