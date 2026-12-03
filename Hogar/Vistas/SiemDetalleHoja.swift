import SwiftUI

/// Detalle interactivo y depurado de Seguridad de Red y SIEM (Fase 2, regla drill-down 2026-11-14).
/// Muestra estado general, controles (avisos push con toggle y botón de prueba), desglose por sitio/tipo
/// y registro navegable de eventos e incidentes capturados por el receptor syslog CEF de las dos UDM.
struct SiemDetalleHoja: View {
    @Environment(Casa.self) private var casa
    @Environment(\.dismiss) private var cerrar

    @State private var filtroSitio = "todos"   // "todos", "terralta", "marbella"
    @State private var probandoAviso = false
    @State private var avisoExitoso = false

    private let idAvisos = "input_boolean.avisos_push_red"

    var body: some View {
        let e = casa.e("sensor.siem_red")
        let estado = e?.estado ?? "ok"
        let attrs = e?.attrs ?? [:]
        let seguro = estado == "ok"

        let eventosHoy = Int(attrs["eventos_hoy"] as? Double ?? Double(attrs["eventos_hoy"] as? Int ?? 0))
        let amenazasHoy = Int(attrs["amenazas_hoy"] as? Double ?? Double(attrs["amenazas_hoy"] as? Int ?? 0))
        let buclesHoy = Int(attrs["bucles_stp"] as? Double ?? Double(attrs["bucles_stp"] as? Int ?? 0))
        let offlineHoy = Int(attrs["dispositivos_offline"] as? Double ?? Double(attrs["dispositivos_offline"] as? Int ?? 0))
        let nuevosWifi = Int(attrs["nuevos_wifi"] as? Double ?? Double(attrs["nuevos_wifi"] as? Int ?? 0))
        let bloqueosFw = Int(attrs["bloqueos_firewall"] as? Double ?? Double(attrs["bloqueos_firewall"] as? Int ?? 0))
        let sitioTerralta = Int(attrs["sitio_terralta"] as? Double ?? Double(attrs["sitio_terralta"] as? Int ?? 0))
        let sitioMarbella = Int(attrs["sitio_marbella"] as? Double ?? Double(attrs["sitio_marbella"] as? Int ?? 0))
        let ultimos = (attrs["ultimos_eventos"] as? [[String: Any]]) ?? []

        let avisosActivos = casa.e(idAvisos)?.estado == "on"

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Tarjeta Heroe: Estado general de seguridad
                Tarjeta(padding: 16) {
                    HStack(spacing: 14) {
                        Icono(nombre: seguro ? "mdi:shield-check" : "mdi:shield-alert", tam: 32)
                            .foregroundStyle(seguro ? Color.hogar("green") : Color.hogar("red"))
                            .frame(width: 52, height: 52)
                            .background((seguro ? Color.hogar("green") : Color.hogar("red")).opacity(0.15), in: Circle())

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(seguro ? "Red protegida" : "Atención de seguridad")
                                    .font(.headline.weight(.bold))
                                Spacer()
                                Text(seguro ? "Normal" : "Alerta")
                                    .font(.caption2.bold())
                                    .foregroundStyle(seguro ? Color.hogar("green") : Color.hogar("red"))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background((seguro ? Color.hogar("green") : Color.hogar("red")).opacity(0.12), in: Capsule())
                            }
                            NotaInfo(texto: "Monitoreo continuo de tráfico, bucles STP, intrusiones y dispositivos en Terralta y Marbella.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                // 2. Controles de acción: Avisos push y prueba de alerta
                Tarjeta(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Icono(nombre: "mdi:bell-badge", tam: 16)
                                .foregroundStyle(avisosActivos ? Color.hogar("blue") : Color.secondary)
                            Text("Notificaciones push").font(.subheadline.weight(.semibold))
                            Spacer()
                        }

                        Toggle(isOn: Binding(
                            get: { avisosActivos },
                            set: { nuevo in
                                casa.servicio("input_boolean", nuevo ? "turn_on" : "turn_off", entidad: idAvisos)
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Avisos push de seguridad").font(.subheadline)
                                InfoBoton(texto: "Alertas críticas ante amenazas IPS, bucles STP o caídas de equipos.")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .tint(Color.hogar("blue"))

                        Divider().opacity(0.5)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Canal de alertas").font(.subheadline)
                                Text(avisoExitoso ? "Aviso enviado a script.hogar_aviso ✓" : "Verifica la entrega push en tu iPhone")
                                    .font(.caption2).foregroundStyle(avisoExitoso ? Color.hogar("green") : Color.secondary)
                            }
                            Spacer()
                            Button {
                                probarAviso()
                            } label: {
                                HStack(spacing: 5) {
                                    if probandoAviso {
                                        ProgressView().scaleEffect(0.8)
                                    } else {
                                        Image(systemName: avisoExitoso ? "checkmark.circle.fill" : "paperplane.fill")
                                            .font(.caption.bold())
                                        Text(avisoExitoso ? "Enviado" : "Probar aviso")
                                            .font(.caption.weight(.semibold))
                                    }
                                }
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Color.hogar("blue").opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.hogar("blue"))
                            }
                            .buttonStyle(.plain)
                            .disabled(probandoAviso)
                        }
                    }
                }

                // 3. Métricas y KPIs de hoy
                VStack(alignment: .leading, spacing: 8) {
                    Text("Métricas de hoy").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        kpiFicha(icono: "mdi:shield-alert", titulo: "Amenazas IPS", valor: "\(amenazasHoy)",
                                 alerta: amenazasHoy > 0, color: .hogar("red"))
                        kpiFicha(icono: "mdi:lan-disconnect", titulo: "Bucles STP", valor: "\(buclesHoy)",
                                 alerta: buclesHoy > 0, color: .hogar("amber"))
                        kpiFicha(icono: "mdi:router-network", titulo: "Equipos caídos", valor: "\(offlineHoy)",
                                 alerta: offlineHoy > 0, color: .hogar("red"))
                        kpiFicha(icono: "mdi:wifi-plus", titulo: "Nuevos Wi-Fi", valor: "\(nuevosWifi)",
                                 alerta: false, color: .hogar("blue"))
                        kpiFicha(icono: "mdi:firewall", titulo: "Bloqueos firewall", valor: "\(bloqueosFw)",
                                 alerta: false, color: .hogar("indigo"))
                        kpiFicha(icono: "mdi:format-list-numbered", titulo: "Total eventos", valor: "\(eventosHoy)",
                                 alerta: false, color: .hogar("teal"))
                    }
                }

                // 4. Distribución por sitio
                Tarjeta(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tráfico registrado por sitio").font(.subheadline.weight(.semibold))
                        HStack(spacing: 12) {
                            sitioFila(nombre: "Terralta", ip: "10.10.21.1", conteo: sitioTerralta, total: max(1, eventosHoy))
                            sitioFila(nombre: "Marbella", ip: "10.10.25.1", conteo: sitioMarbella, total: max(1, eventosHoy))
                        }
                    }
                }

                // 5. Incidentes y registro de eventos
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Incidentes recientes")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        if !ultimos.isEmpty {
                            SelectorVidrio(opciones: [("todos", "Todos"), ("terralta", "Terralta"), ("marbella", "Marbella")],
                                           seleccion: $filtroSitio, compacto: true)
                                .frame(width: 210)
                        }
                    }
                    .padding(.horizontal, 4)

                    let filtrados = ultimos.filter { ev in
                        if filtroSitio == "todos" { return true }
                        return (ev["sitio"] as? String) == filtroSitio
                    }

                    if filtrados.isEmpty {
                        Tarjeta(padding: 20) {
                            VStack(spacing: 8) {
                                Image(systemName: "checkmark.shield.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(Color.hogar("green"))
                                Text("Sin alertas registradas hoy")
                                    .font(.subheadline.weight(.semibold))
                                NotaInfo(texto: "El motor SIEM está filtrando tráfico syslog de las dos UDM. Si ocurre un bucle STP, caída de equipo o amenaza IPS, se listará aquí y recibirás un aviso push.")
                                    .font(.caption2).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 8) {
                            ForEach(filtrados.indices.reversed(), id: \.self) { idx in
                                let ev = filtrados[idx]
                                eventoFila(ev)
                            }
                        }
                    }
                }

                // 6. Ficha técnica de infraestructura
                Tarjeta(padding: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Icono(nombre: "mdi:server-network", tam: 14).foregroundStyle(.secondary)
                            Text("Receptor Syslog SIEM").font(.caption.bold())
                            Spacer()
                            Text("Puerto 5514 / UDP · CEF").font(.caption2).foregroundStyle(.secondary)
                        }
                        NotaInfo(texto: "Contenedor siem en TrueNAS (ORICO CF56-Pro) · Almacenamiento JSONL 30 días en /data/eventos.")
                            .font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                }
            }
            .padding()
        }
        .defaultScrollAnchor(ProcessInfo.processInfo.environment["HOGAR_ABAJO"] == "1" ? .bottom : nil)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Seguridad y SIEM")
        .navigationBarTitleDisplayMode(.inline)
        .hojaOpaca()
    }

    private func kpiFicha(icono: String, titulo: String, valor: String, alerta: Bool, color: Color) -> some View {
        Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Icono(nombre: icono, tam: 16)
                        .foregroundStyle(alerta ? Color.hogar("red") : color)
                    Spacer()
                    if alerta {
                        Circle().fill(Color.hogar("red")).frame(width: 7, height: 7)
                    }
                }
                Text(valor)
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(alerta ? Color.hogar("red") : Color.primary)
                Text(titulo)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func sitioFila(nombre: String, ip: String, conteo: Int, total: Int) -> some View {
        let pct = Double(conteo) / Double(total)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(nombre).font(.caption.weight(.semibold))
                Spacer()
                Text("\(conteo)").font(.caption.bold().monospacedDigit())
            }
            Text(ip).font(.system(size: 10)).foregroundStyle(.tertiary)
            ProgressView(value: min(1, pct))
                .tint(nombre == "Terralta" ? Color.hogar("blue") : Color.hogar("purple"))
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func eventoFila(_ ev: [String: Any]) -> some View {
        let titulo = ev["titulo"] as? String ?? "Evento de seguridad"
        let msg = ev["mensaje"] as? String ?? ""
        let sitio = ev["sitio"] as? String ?? "terralta"
        let t = ev["t"] as? String ?? ""
        let hora = t.split(separator: "T").last?.prefix(5) ?? ""
        let tipo = ev["tipo"] as? String ?? ""

        let col: Color = tipo == "amenaza" ? .hogar("red")
            : tipo == "bucle" ? .hogar("amber")
            : tipo == "offline" ? .hogar("red")
            : .hogar("blue")

        return Tarjeta(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(titulo).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(hora).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
                if !msg.isEmpty {
                    Text(msg).font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    Text(sitio.capitalized)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(col)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(col.opacity(0.12), in: Capsule())
                    Spacer()
                }
            }
        }
    }

    private func probarAviso() {
        probandoAviso = true
        let s = casa.sitio.id
        casa.servicio("script", "hogar_aviso", datos: [
            "categoria": "red",
            "title": "🛡️ SIEM: Prueba de conectividad",
            "message": "Canal de avisos de seguridad verificado correctamente desde la app Hogar.",
            "sitio": s
        ])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            probandoAviso = false
            avisoExitoso = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                avisoExitoso = false
            }
        }
    }
}
