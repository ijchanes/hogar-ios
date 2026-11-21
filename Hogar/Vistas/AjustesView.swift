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
    @AppStorage("liquidGlass") private var liquidGlass = true
    @AppStorage("geocerca.activa") private var geo = false
    @State private var enVivo = EnVivo.shared.encendida
    @State private var errorEnVivo: String?
    @State private var wallbox = EnVivo.shared.wallboxAuto
    @State private var nivelAuto = EnVivo.shared.nivelAuto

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
                if Pared.esIPad {
                    Section("iPad") { NavigationLink("Panel de pared") { AjustesPared() } }
                }
                Section {
                    NavigationLink("Menú de abajo") { EditarCajonView() }
                } header: { Text("Menú") } footer: {
                    NotaInfo(texto: "Qué va en cada fila del menú, en «Más» u oculto. Se guarda en tu usuario de Home Assistant.")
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
                    NotaInfo(texto: "Cloudflare exige el certificado de cliente del iPhone (appdata/cloudflare-mtls/iphone-ignacio.p12) para entrar a HA desde fuera de casa.")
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
                    NotaInfo(texto: "Con el permiso de ubicación «Siempre», iOS despierta la app al cruzar el límite de la casa (aunque la hayas cerrado) y la app actualiza device_tracker.hogar_app_<tu nombre> en HA.")
                }
                if casa.autos.contains(where: { $0.obd != nil }) { SeccionAuto() }
                SeccionCasaApple()
                Section {
                    Toggle("Consumo en vivo", isOn: Binding(get: { enVivo }, set: { v in
                        enVivo = v
                        errorEnVivo = nil
                        Task {
                            if v {
                                do { try await EnVivo.shared.encender() } catch {
                                    enVivo = false
                                    errorEnVivo = EnVivo.shared.permitida ? error.localizedDescription
                                        : "Las Actividades en vivo están desactivadas (Ajustes de iOS → Hogar)."
                                }
                            } else { await EnVivo.shared.apagar() }
                        }
                    }))
                    if let errorEnVivo { Text(errorEnVivo).font(.footnote).foregroundStyle(.orange) }
                    // 2026-10-24: segunda Live Activity, independiente de la de consumo (se puede tener una, otra o las dos)
                    Toggle("Wallbox al cargar", isOn: Binding(get: { wallbox }, set: { v in
                        wallbox = v
                        EnVivo.shared.wallboxAuto = v
                    }))
                    // 2026-11-13: tercera Live Activity: bencina del Edge < 20 %, batería del Q6 < 40 %
                    Toggle("Alerta de nivel del auto", isOn: Binding(get: { nivelAuto }, set: { v in
                        nivelAuto = v
                        EnVivo.shared.nivelAuto = v
                    }))
                } header: {
                    Text("Pantalla bloqueada")
                } footer: {
                    NotaInfo(texto: "«Consumo en vivo» muestra el consumo de los dos departamentos en la pantalla bloqueada y en la Dynamic Island. «Wallbox al cargar» aparece sola cuando el auto empieza a cargar (potencia, kWh, km, costo y tiempo de la carga) y se va 30 min después de terminar. Se pueden tener las dos. El widget «Consumo» (bajo el reloj) se agrega manteniendo apretada la pantalla bloqueada → Personalizar.")
                }
                Section {
                    Toggle("Pedir Face ID al abrir", isOn: $faceID)
                } footer: {
                    Text("Se pide al abrir la app y al volver después de más de un minuto.")
                }
                Section {
                    Toggle("Liquid Glass", isOn: $liquidGlass)
                } header: {
                    Text("Apariencia")
                } footer: {
                    NotaInfo(texto: "Efecto de vidrio líquido translúcido con refracción de luz, relieve y reflejos en los bordes de las tarjetas y la barra de navegación.")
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
                        NotaInfo(texto: "Lo que escondiste manteniendo apretada una ficha (etiqueta «Oculto en UI» de HA; el web también lo esconde).")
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


/// Audi Q6 por Bluetooth (2026-10-30): lectura del OBD y GPS del viaje desde el iPhone (AutoQ6).
private struct SeccionAuto: View {
    @AppStorage("auto.activo") private var activo = false
    private var auto: AutoQ6 { AutoQ6.compartido }
    @State private var explorarAuto = AutoQ6.compartido.explorar
    @Environment(Casa.self) private var casa
    @State private var destino = AutoQ6.compartido.destino

    var body: some View {
        Section {
            Toggle("Leer el auto por Bluetooth", isOn: Binding(get: { activo }, set: { activo = $0; auto.activar($0) }))
            if activo {
                // 2026-11-13: con dos autos en el mismo garage, elegir a cuál adaptador se conecta este iPhone
                if casa.autos.count > 1 {
                    Picker("Conectar a", selection: Binding(get: { destino }, set: { destino = $0; auto.elegirDestino($0) })) {
                        Text("Automático (el primero que aparezca)").tag("auto")
                        ForEach(casa.autos, id: \.nombre) { Text($0.nombre).tag($0.id ?? "q6") }
                    }
                }
                LabeledContent("Estado", value: auto.estado)
                if let n = auto.conectadoA { LabeledContent("Auto conectado", value: n) }
                if let t = auto.ultimoEnvio { LabeledContent("Último envío", value: t.formatted(date: .omitted, time: .standard)) }
                if auto.porEnviar > 0 { LabeledContent("Por enviar (sin señal)", value: "\(auto.porEnviar)") }
                if let e = auto.ultimoError { Text(e).font(.footnote).foregroundStyle(.red) }
                Button("Buscar el adaptador de nuevo") { auto.olvidarAdaptador() }
                Toggle("Explorar el auto (con el auto encendido)", isOn: Binding(get: { explorarAuto }, set: { explorarAuto = $0; auto.explorar = $0 }))
            }
        } header: {
            Text("Autos por Bluetooth")
        } footer: {
            NotaInfo(texto: "Con el auto encendido el iPhone se conecta solo al adaptador OBD (IOS-Vlink) y manda a HA la batería, autonomía, odómetro y el GPS del viaje, aunque la app esté cerrada. Para que «en marcha» llegue al instante: Atajos → Automatización → CarPlay → Al conectar → «Audi Q6: CarPlay» (y otra al desconectar, con Conectado apagado). El adaptador acepta una sola conexión: Car Scanner del Otto queda sin él.")
        }
    }
}


/// «Ordenar Casa de Apple» (2026-10-31): habitaciones y nombres limpios para el espejo Matter de HA (CasaApple).
private struct SeccionCasaApple: View {
    @Environment(Casa.self) private var casa
    private var apple: CasaApple { CasaApple.compartido }

    var body: some View {
        Section {
            Button {
                Task {
                    do { await apple.ordenar(try await casa.bajarCasaApple()) } catch { }
                }
            } label: {
                HStack {
                    Text("Ordenar Casa de Apple (\(casa.sitio.nombre))")
                    if apple.trabajando { Spacer(); ProgressView() }
                }
            }
            .disabled(apple.trabajando)
            if let e = apple.estado { Text(e).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Casa de Apple")
        } footer: {
            NotaInfo(texto: "Mueve cada accesorio que llega desde Home Assistant (puente Matter) a su habitación y le pone un nombre limpio, según las piezas de Hogar. Lo que ya renombraste o moviste a mano no se pisa si el nombre cambió. Se puede repetir.")
        }
    }
}
