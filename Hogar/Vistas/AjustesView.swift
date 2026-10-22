import SwiftUI
import UniformTypeIdentifiers
import CoreLocation

struct AjustesView: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar
    @State private var importando = false
    @State private var p12: Data?
    @State private var claveP12 = ""
    @State private var mensaje: String?
    @State private var hayCert = Llavero.hayCertificado
    @AppStorage("faceid") private var faceID = false
    @AppStorage("geocerca.activa") private var geo = false

    static func permiso(_ a: CLAuthorizationStatus) -> String {
        switch a {
        case .authorizedAlways: return "Siempre ✓"
        case .authorizedWhenInUse: return "Solo al usar la app (cambiar a «Siempre»)"
        case .denied, .restricted: return "Denegado (Ajustes de iOS)"
        default: return "Sin pedir"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Casa") {
                    Picker("Sitio", selection: Binding(get: { casa.sitio }, set: { s in Task { await casa.cambiarSitio(s) } })) {
                        ForEach(Sitio.todos) { Text($0.nombre).tag($0) }
                    }
                    LabeledContent("Conexión", value: casa.fase == .conectada ? (casa.remoto ? "Fuera de casa (Cloudflare)" : "Red local") : "—")
                    if let m = casa.manifiesto {
                        LabeledContent("Piezas · entidades", value: "\(m.piezas.count) · \(m.entidades.count)")
                    }
                }
                Section {
                    LabeledContent("Certificado", value: hayCert ? "Instalado" : "No instalado")
                    Button(hayCert ? "Reemplazar certificado (.p12)" : "Importar certificado (.p12)") { importando = true }
                    if p12 != nil {
                        SecureField("Contraseña del .p12", text: $claveP12)
                        Button("Guardar certificado") {
                            do {
                                try Llavero.importarCertificado(p12!, clave: claveP12)
                                p12 = nil; claveP12 = ""; hayCert = true; mensaje = "Certificado guardado."
                                Task { await casa.recargarCertificado() }
                            } catch { mensaje = error.localizedDescription }
                        }
                    }
                    if hayCert {
                        Button("Quitar certificado", role: .destructive) {
                            Llavero.borrar("mtls.p12"); Llavero.borrar("mtls.clave"); hayCert = false
                            Task { await casa.recargarCertificado() }
                        }
                    }
                    if let mensaje { Text(mensaje).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Fuera de casa")
                } footer: {
                    Text("Cloudflare exige el certificado de cliente del iPhone (appdata/cloudflare-mtls/iphone-ignacio.p12) para entrar a HA desde fuera de casa.")
                }
                Section {
                    Toggle("Avisar llegada y salida", isOn: Binding(get: { geo }, set: { geo = $0; Geocerca.compartida.activar($0) }))
                    if geo {
                        LabeledContent("Permiso", value: Self.permiso(Geocerca.compartida.autorizacion))
                        LabeledContent("Casas vigiladas", value: "\(Geocerca.compartida.regiones)")
                        if let u = Geocerca.compartida.ultimo { Text(u).font(.footnote).foregroundStyle(.secondary) }
                    }
                } header: {
                    Text("Presencia")
                } footer: {
                    Text("Con el permiso de ubicación «Siempre», iOS despierta la app al cruzar el límite de la casa (aunque la hayas cerrado) y la app actualiza device_tracker.hogar_app_<tu nombre> en HA.")
                }
                Section {
                    Toggle("Pedir Face ID al abrir", isOn: $faceID)
                } footer: {
                    Text("Se pide al abrir la app y al volver después de más de un minuto.")
                }
                let escondidos = casa.registro.filter { $0.value.etiquetas.contains(Etiqueta.oculto) }.map(\.key).sorted()
                if !escondidos.isEmpty {
                    Section {
                        ForEach(escondidos, id: \.self) { id in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(casa.e(id)?.nombre ?? casa.registro[id]?.nombre ?? id)
                                    Text(id).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Mostrar") {
                                    Task { await casa.alternar(id, etiqueta: Etiqueta.oculto, nombre: "Oculto en UI", icono: "mdi:eye-off", color: "grey") }
                                }
                            }
                        }
                    } header: {
                        Text("Escondidos")
                    } footer: {
                        Text("Lo que escondiste manteniendo apretada una ficha (etiqueta «Oculto en UI» de HA; el web también lo esconde).")
                    }
                }
                if casa.tieneSesion {
                    Section {
                        Button("Cerrar sesión en \(casa.sitio.nombre)", role: .destructive) { casa.cerrarSesion(); cerrar() }
                    }
                }
                Section {
                    LabeledContent("Versión", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                }
            }
            .navigationTitle("Ajustes")
            .toolbar { Button("Listo") { cerrar() } }
            .fileImporter(isPresented: $importando, allowedContentTypes: [UTType(filenameExtension: "p12") ?? .data]) { r in
                guard case .success(let url) = r else { return }
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                p12 = try? Data(contentsOf: url)
                mensaje = p12 == nil ? "No se pudo leer el archivo." : nil
            }
        }
    }
}
