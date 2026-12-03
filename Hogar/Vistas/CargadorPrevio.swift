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
            // 1.26.3 (regla «sin texto suelto»): lo que hará, en cápsulas; la explicación en la ⓘ
            HStack(alignment: .top, spacing: 6) {
                Flujo(espacio: 6) {
                    Pildora(texto: "Parte \(c.hora)", color: Idioma.auto).fixedSize()
                    Pildora(texto: "≤ \(Fmt.num(c.limite_a)) A", color: Idioma.auto).fixedSize()
                    Pildora(texto: "Costo aparte", color: Idioma.auto).fixedSize()
                }
                InfoBoton(texto: "Parte solo a las \(c.hora) al enchufar, con «Cargar ahora» y «Programar» para ocasiones especiales. Baja la corriente para no pasar \(Fmt.num(c.limite_a)) A del empalme ni del C40 de la bodega. Lo que carga el auto en Marbella se cuenta aparte del departamento. En un corte no carga: cuelga de la red de la bodega, antes del respaldo. Falta apuntar el cargador a Home Assistant (OCPP \(c.ocpp)) el día de la instalación; la sección se activa sola.", titulo: c.modelo)
            }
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
