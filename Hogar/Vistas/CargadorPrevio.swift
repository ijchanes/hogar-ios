import SwiftUI

/// Cargador comprado y todavía sin conectar a HA (Marbella: VIARIS UNI Orbis, 2026-12-02, pedido del dueño: «no veo la sección
/// del wallbox Orbis»). Cuando el VIARIS habla OCPP con HA Marbella el manifiesto trae `wallbox` y esta vista se reemplaza sola
/// por `WallboxPanel`.
/// 1.48.0 (2026-12-05, pedido del dueño: «una fila amarilla y nada más; la idea es replicar la estructura de Terralta»): la
/// misma estructura y en el mismo orden que `WallboxPanel` (estado/control, fichas, filas de la integración local, máximo del
/// cargador, potencia 6 h y kWh por día), con lo que el cargador todavía no informa en «—» y los gráficos vacíos.
struct CargadorPrevioVista: View {
    let c: Manifiesto.Ahora.CargadorPrevio

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            estado
            GrillaFichas {
                Ficha(icono: "mdi:ev-station", valor: "— W", etiqueta: "Sin cargar", color: .hogar("green"), activa: false)
                Ficha(icono: "mdi:current-ac", valor: "—/\(Int(c.max_a)) A", etiqueta: "Corriente", color: .hogar("blue"))
                Ficha(icono: "mdi:battery-charging", valor: "— kWh", etiqueta: "Sesión", color: .hogar("teal"))
            }
            // las filas de WallboxLocal: límite por balanceo, horario de HA y conexión OCPP
            VStack(spacing: 8) {
                fila("mdi:scale-balance", "≤ \(Int(c.limite_a)) A", "Límite · empalme y C40 de la bodega", .hogar("green"))
                fila("mdi:clock-outline", parte, plana ? "Tarifa plana · sin esperar horario" : "Horario de HA · Cargar ahora y Programar", .hogar("blue"))
                fila("mdi:lan-disconnect", "Por conectar", "Cargador local (OCPP)", .hogar("amber"))
            }
            Tarjeta(padding: 12) {
                HStack {
                    Label { Text("Máximo del cargador") } icon: { Icono(nombre: "mdi:speedometer", tam: 18) }
                    Spacer()
                    Text("\(Int(c.max_a)) A").font(.headline).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            vacio(icono: "mdi:flash", titulo: "Potencia 6 h", subtitulo: nil)
            vacio(icono: "mdi:chart-bar", titulo: "kWh por día", subtitulo: "Últimos 14 días")
        }
    }

    /// 2026-12-05 (dueño: «Marbella tiene tarifa plana, la carga no espera las 22:00»): `hora` = «al enchufar»
    private var plana: Bool { !c.hora.contains(":") }
    private var parte: String { plana ? "Parte \(c.hora)" : "Parte a las \(c.hora)" }
    /// 7,4 (Fmt.num redondeaba a 7)
    private var kw: String { String(format: "%.1f", c.kw).replacingOccurrences(of: ".", with: ",") }

    /// como ControlCarga: el estado del cargador arriba, a todo el ancho; la explicación en la ⓘ
    private var estado: some View {
        HStack(spacing: 10) {
            Image(systemName: "ev.charger").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.hogar("amber"))
                .frame(width: 30, height: 30).background(Color.hogar("amber").opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                // como «Enchufado / Esperando al auto» de Terralta: el estado arriba, el equipo abajo (la cápsula se cortaba)
                Text("Por conectar a Home Assistant").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text("\(c.modelo) · \(kw) kW").font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            InfoBoton(texto: (plana ? "Tarifa plana: parte apenas se enchufa, sin esperar horario; «Programar» queda para ocasiones especiales. " : "Parte solo a las \(c.hora) al enchufar, con «Cargar ahora» y «Programar» para ocasiones especiales. ") + "Baja la corriente para no pasar \(Fmt.num(c.limite_a)) A del empalme ni del C40 de la bodega. Lo que carga el auto en Marbella se cuenta aparte del departamento. En un corte no carga: cuelga de la red de la bodega, antes del respaldo. Falta apuntar el cargador a Home Assistant (OCPP \(c.ocpp)) el día de la instalación; los datos aparecen solos.", titulo: c.modelo)
        }
        .padding(10)
        .background(Color.hogar("amber").opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func fila(_ icono: String, _ valor: String, _ etiqueta: String, _ color: Color) -> some View {
        Tarjeta(padding: 12) {
            HStack(spacing: 12) {
                Icono(nombre: icono, tam: 18).foregroundStyle(color).frame(width: 34, height: 34)
                    .background(color.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(valor).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(etiqueta).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// el gráfico de Terralta sin datos: mismo encabezado, cápsula «Sin datos» y la grilla tenue
    private func vacio(icono: String, titulo: String, subtitulo: String?) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                EncabezadoTenido(icono: icono, titulo: titulo, subtitulo: subtitulo, color: Idioma.auto) {
                    Text("Sin datos").font(.subheadline.bold()).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { i in
                        if i > 0 { Spacer(minLength: 0) }
                        Rectangle().fill(Color.secondary.opacity(0.2)).frame(height: 0.5)
                    }
                }
                .frame(height: 120)
            }
        }
    }
}
