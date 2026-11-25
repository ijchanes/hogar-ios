import SwiftUI

/// Piezas de la sección Auto con el lenguaje del panel de Clima (1.6.0, pedido del dueño: «rediseña la sección completa de
/// auto con la gráfica que acabamos de aprobar»; ver la memoria feedback_diseno_detalle_clima): encabezado con ícono en
/// círculo teñido, fichas del mismo tamaño teñidas por significado, barra de nivel con la marca de la alerta.

/// Encabezado de una tarjeta: ícono en círculo teñido, título, subtítulo opcional y algo a la derecha (píldora o selector)
struct EncabezadoTenido<Derecha: View>: View {
    let icono: String
    let titulo: String
    var subtitulo: String? = nil
    var color: Color
    @ViewBuilder var derecha: Derecha

    var body: some View {
        HStack(spacing: 10) {
            Icono(nombre: icono, tam: 18).foregroundStyle(color)
                .frame(width: 34, height: 34).background(color.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(titulo).font(.headline).lineLimit(1)
                if let subtitulo { Text(subtitulo).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 6)
            derecha
        }
    }
}

extension EncabezadoTenido where Derecha == EmptyView {
    init(icono: String, titulo: String, subtitulo: String? = nil, color: Color) {
        self.init(icono: icono, titulo: titulo, subtitulo: subtitulo, color: color) { EmptyView() }
    }
}

/// Ficha de dato: todas del mismo alto, fondo teñido con el color de su dato, ícono, cifra y nombre en una línea
struct FichaTenida: View {
    let icono: String
    let valor: String
    let etiqueta: String
    let color: Color
    var ancha = false

    var body: some View {
        Group {
            if ancha {
                HStack(spacing: 12) {
                    icon
                    VStack(alignment: .leading, spacing: 1) { cifra; nombre }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    icon
                    Spacer(minLength: 0)
                    cifra
                    nombre
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: ancha ? 64 : 104, maxHeight: ancha ? 64 : 104, alignment: .topLeading)
        .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var icon: some View {
        Icono(nombre: icono, tam: 15).foregroundStyle(color)
            .frame(width: 28, height: 28).background(color.opacity(0.18), in: Circle())
    }
    private var cifra: some View {
        Text(valor).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.primary)
    }
    private var nombre: some View {
        Text(etiqueta).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// Grilla de fichas teñidas: hasta 3 por fila, todas del mismo ancho; una sola ficha va ancha (horizontal)
struct GrillaTenida<C: View>: View {
    let cuantas: Int
    @ViewBuilder let contenido: C
    var body: some View {
        let n = cuantas <= 1 ? 1 : cuantas == 2 || cuantas == 4 ? 2 : 3
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: n), spacing: 8) { contenido }
    }
}

/// Barra del nivel (batería o combustible) con la marca del umbral de la alerta; el tramo lleno va con el color del nivel
struct BarraNivelAuto: View {
    let fraccion: Double
    let color: Color
    var umbral: Double? = nil   // 0…1
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(10, w * min(max(fraccion, 0), 1)))
                if let u = umbral {
                    Rectangle().fill(Color.white.opacity(0.8)).frame(width: 2, height: 14).offset(x: w * u - 1)
                }
            }
        }
        .frame(height: 10)
    }
}
