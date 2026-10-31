import AppIntents
import Foundation

/// «Pregúntale a Hogar» (2026-10-31, pedido del dueño: hablar con Home Assistant desde Siri). Siri pide la pregunta, la
/// app la manda a HA (`/api/conversation/process`) y Siri lee la respuesta; sirve en el teléfono, CarPlay, el reloj y los
/// AirPods. Primero el agente nativo de HA (instantáneo, órdenes y preguntas simples); si no la entiende, el agente
/// Ollama en la GPU del Mac Studio (`conversation.ollama_gpu_mac`, preguntas libres). El control directo de luces ya lo
/// hace Siri por HomeKit Bridge, sin pasar por aquí.
// Ojo (error 90626 de App Store Connect): la descripción de un App Intent no puede decir «iPhone»
struct PreguntarCasa: AppIntent {
    static var title: LocalizedStringResource = "Preguntarle a la casa"
    static var description = IntentDescription("Le hace una pregunta o un pedido a Home Assistant y lee la respuesta.")
    static var openAppWhenRun = false

    @Parameter(title: "Pregunta", requestValueDialog: IntentDialog("¿Qué quieres saber de la casa?"))
    var texto: String

    static var parameterSummary: some ParameterSummary { Summary("Preguntarle a la casa: \(\.$texto)") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await ConversacionHA.preguntar(texto)))
    }
}

enum ConversacionHA {
    static let agentes = ["conversation.home_assistant", "conversation.ollama_gpu_mac"]

    /// La casa: la que se nombra en la pregunta; si no, la elegida en la app.
    static func sitio(para texto: String) -> Sitio {
        let t = texto.lowercased()
        if t.contains("marbella") { return .marbella }
        if t.contains("terralta") || t.contains("depto") || t.contains("departamento") { return .terralta }
        return Sitio.porId(UserDefaults.standard.string(forKey: "sitio"))
    }

    static func preguntar(_ texto: String) async -> String {
        let s = sitio(para: texto)
        guard let refresh = Llavero.texto("refresh.\(s.id)") else {
            return "No hay sesión iniciada en \(s.nombre). Abre la app Hogar."
        }
        let identidad = Llavero.identidadGuardada()
        let (corta, _) = Red.sesion(identidad: identidad, espera: 8)
        let (larga, _) = Red.sesion(identidad: identidad, espera: 90)   // Ollama: la primera pregunta tarda ~30 s
        // en casa (o por el túnel) la IP local; si no responde en 2,5 s, Cloudflare con el certificado
        let base = await Red.responde(s.local, sesion: corta) ? s.local : s.remota
        guard let tok = try? await Auth.refrescar(base: base, refresh: refresh, sesion: corta) else {
            return "No pude conectarme con \(s.nombre)."
        }
        for agente in agentes {
            let sesion = agente == agentes.last ? larga : corta
            guard let (respuesta, entendio) = try? await consultar(base, tok.access, texto, agente, sesion) else { continue }
            if entendio || agente == agentes.last { return respuesta }
        }
        return "\(s.nombre) no respondió."
    }

    /// (texto de la respuesta, ¿la entendió?) — «error» de HA (no_intent_match, no_valid_targets…) = no la entendió.
    private static func consultar(_ base: URL, _ token: String, _ texto: String, _ agente: String,
                                  _ sesion: URLSession) async throws -> (String, Bool) {
        var r = URLRequest(url: base.appendingPathComponent("api/conversation/process"))
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["text": texto, "language": "es", "agent_id": agente])
        let (data, _) = try await sesion.data(for: r)
        let resp = Red.json(data)["response"] as? [String: Any] ?? [:]
        let voz = ((resp["speech"] as? [String: Any])?["plain"] as? [String: Any])?["speech"] as? String ?? ""
        return (voz, (resp["response_type"] as? String) != "error" && !voz.isEmpty)
    }
}
