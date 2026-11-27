import SwiftUI
import WidgetKit

/// Galería de depuración de los widgets (1.12.0): `WIDGETS=1 APARIENCIA=dark ./mac.sh simulador` dibuja los widgets con
/// datos de ejemplo al tamaño real de un iPhone Pro (mediano 338 × 158, chico 158 × 158) para revisar el diseño con una
/// captura, sin ponerlos en la pantalla de inicio.
struct WidgetsGaleria: View {
    var soloAutos = false
    var soloAires = false   // HOGAR_WIDGETS=aire

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !soloAutos && !soloAires { medianos }
                if !soloAires { autos }
                aires
            }
            .padding(.vertical, 60)
            .frame(maxWidth: .infinity)
        }
        .environment(\.locale, Locale(identifier: "es_CL"))
        .background(LinearGradient(colors: [Color(red: 0.10, green: 0.14, blue: 0.21), Color(red: 0.03, green: 0.05, blue: 0.08)],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    @ViewBuilder private var medianos: some View {
                mediano(TonoWidget.ambar) { VistaEnergia(e: EntradaDe(date: .now, dato: .ejemplo, vieja: false)) }
                mediano(TonoWidget.ambar) { VistaEnergia(e: EntradaDe(date: .now, dato: .ejemploMarbella, vieja: false)) }
                mediano(TonoWidget.celeste) {
                    VistaHumedad(e: EntradaDe(date: .now, dato: .ejemplo, vieja: false), familiaForzada: .systemMedium)
                }
                mediano(TonoWidget.celeste) {
                    VistaHumedad(e: EntradaDe(date: .now, dato: .ejemploSecando, vieja: false), familiaForzada: .systemMedium)
                }
    }

    @ViewBuilder private var autos: some View {
                HStack(spacing: 22) {
                    chico(TonoWidget.verde) { VistaAuto(e: EntradaDe(date: .now, dato: .ejemplo, vieja: false), familiaForzada: .systemSmall) }
                    chico(TonoWidget.naranjo) {
                        VistaAuto(e: EntradaDe(date: .now, dato: .ejemploEdge, vieja: false), edge: true, familiaForzada: .systemSmall)
                    }
                }
                HStack(spacing: 22) {
                    chico(TonoWidget.verde) {
                        VistaAuto(e: EntradaDe(date: .now, dato: .ejemploCargando, vieja: false), familiaForzada: .systemSmall)
                    }
                    chico(TonoWidget.naranjo) {
                        VistaAuto(e: EntradaDe(date: .now, dato: .ejemploEdgeBajo, vieja: true), edge: true, familiaForzada: .systemSmall)
                    }
                }
    }

    /// A/C (1.14.0): los dos en el lugar de los autos + los estados
    @ViewBuilder private var aires: some View {
        mediano(TonoWidget.celeste) { VistaAires(e: EntradaDe(date: .now, dato: .ejemplo, vieja: false)) }
        mediano(TonoWidget.base) { VistaAires(e: EntradaDe(date: .now, dato: .ejemploReposo, vieja: false)) }
        let ej: [AireEstado] = [.ejemploLiving, .ejemploPausaManual, .ejemploEspera, .ejemploApagado, .ejemploPausa, .ejemploManual,
                                .ejemploExterior]
        ForEach(0..<4, id: \.self) { fila in
            HStack(spacing: 22) {
                ForEach(Array(ej.enumerated()).filter { $0.offset / 2 == fila }, id: \.offset) { i, d in
                    chico(VistaAire.aspecto(d).color) {
                        VistaAire(e: EntradaDe(date: .now, dato: d, vieja: false), familiaForzada: .systemSmall)
                    }
                }
            }
        }
    }

    private func mediano<V: View>(_ tinte: Color, @ViewBuilder _ v: () -> V) -> some View {
        marco(338, 158, tinte, v)
    }

    private func chico<V: View>(_ tinte: Color, @ViewBuilder _ v: () -> V) -> some View {
        marco(158, 158, tinte, v)
    }

    /// el sistema da ~16 pt de margen al contenido de un widget y lo recorta con esquinas de 22 pt
    private func marco<V: View>(_ w: CGFloat, _ h: CGFloat, _ tinte: Color, _ v: () -> V) -> some View {
        v().padding(16).frame(width: w, height: h, alignment: .topLeading)
            .background(FondoWidgetLiquidGlass(tinte: tinte))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
