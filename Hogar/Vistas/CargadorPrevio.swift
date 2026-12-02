import SwiftUI

/// Cargador comprado y todavía sin conectar a HA (Marbella: VIARIS UNI Orbis, 2026-12-02, pedido del dueño: «no veo la sección
/// del wallbox Orbis»). Muestra qué va a hacer y el único paso que falta; cuando el VIARIS habla OCPP con HA el manifiesto trae
/// `wallbox` y esta vista se reemplaza sola por el panel completo (el mismo de Terralta).
struct CargadorPrevioVista: View {
    let c: Manifiesto.Ahora.CargadorPrevio

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "ev.charger.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(Idioma.auto)
                    .frame(width: 44, height: 44).background(Idioma.auto.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.modelo).font(.headline)
                    Text("\(Fmt.num(c.kw)) kW · hasta \(Fmt.num(c.max_a)) A").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 4)
                Pildora(texto: "Por conectar", color: .orange)
            }
            VStack(spacing: 0) {
                fila("clock", "Parte solo a las \(c.hora) al enchufar", "Con «Cargar ahora» y «Programar» para ocasiones especiales")
                Divider().padding(.leading, 34)
                fila("gauge.with.dots.needle.33percent", "Se ajusta a la casa", "Baja la corriente para no pasar \(Fmt.num(c.limite_a)) A del empalme ni del C40 de la bodega")
                Divider().padding(.leading, 34)
                fila("dollarsign.circle", "Costo aparte", "Lo que carga el auto en Marbella se cuenta separado del departamento")
                Divider().padding(.leading, 34)
                fila("bolt.slash", "En un corte no carga", "Cuelga de la red de la bodega, antes del respaldo")
            }
            .padding(.horizontal, 12)
            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Label {
                Text("Falta apuntar el cargador a Home Assistant (OCPP \(c.ocpp)) el día de la instalación; la sección se activa sola.")
            } icon: { Image(systemName: "info.circle") }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func fila(_ sf: String, _ t: String, _ d: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: sf).font(.body).foregroundStyle(Idioma.auto).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.subheadline.weight(.semibold))
                Text(d).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }
}
