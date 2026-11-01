import SwiftUI

/// Los cuatro anillos de Audi (2026-11-01, pedido del dueño): ícono del auto en el cajón, el Inicio, la tarjeta del auto
/// y el widget. Forma vectorial (toma el color del texto); en `Icono` se pide con el nombre `AnillosAudi.nombre`.
struct AnillosAudi: Shape {
    static let nombre = "hogar:anillos-audi"
    /// ancho / alto del logo (4 anillos con centros a 0,72 diámetros)
    static let proporcion: CGFloat = 1 + 3 * 0.72

    func path(in r: CGRect) -> Path {
        let d = min(r.height, r.width / Self.proporcion)
        let grosor = d * 0.13
        let x0 = r.midX - d * Self.proporcion / 2, y = r.midY - d / 2
        var p = Path()
        for i in 0..<4 {
            p.addEllipse(in: CGRect(x: x0 + CGFloat(i) * d * 0.72, y: y, width: d, height: d).insetBy(dx: grosor / 2, dy: grosor / 2))
        }
        return p.strokedPath(StrokeStyle(lineWidth: grosor))
    }
}

/// Los anillos al tamaño de un ícono de `tam` puntos (más anchos que altos, como el logo)
struct LogoAudi: View {
    var tam: CGFloat = 20

    var body: some View {
        AnillosAudi().frame(width: tam * 1.4, height: tam * 1.4 / AnillosAudi.proporcion)
            .frame(height: tam)
    }
}
