import SwiftUI

/// Los 3 servidores (HA, NAS, MS-01) + la fila del UPS, desde el manifiesto: barras = entidades en vivo, fichas =
/// plantillas Jinja que HA renderiza (las mismas del resumen del dashboard Homelab).
struct HomelabView: View {
    var body: some View { NavigationStack { HomelabContenido() } }
}

struct HomelabContenido: View {
    @Environment(Casa.self) private var casa

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EstadoConexion()
                    ForEach(casa.manifiesto?.homelab ?? [], id: \.self) { s in
                        if s.titulo.isEmpty {
                            ForEach(s.fichas, id: \.self) { FichaPlantilla(ficha: $0, ancha: true) }
                        } else {
                            ServidorView(servidor: s)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Homelab")
        }
    }
}

struct ServidorView: View {
    @Environment(Casa.self) private var casa
    let servidor: Manifiesto.Servidor
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        Seccion(titulo: servidor.titulo, icono: servidor.icono) {
            Tarjeta {
                VStack(spacing: 12) {
                    ForEach(servidor.barras, id: \.self) { b in
                        let v = casa.e(b.e)?.numero
                        BarraValor(nombre: b.n, texto: v.map { "\(Fmt.num($0)) \(b.unidad)" } ?? "–",
                                   fraccion: (v ?? 0) / 100, color: .hogar(b.color))
                    }
                }
            }
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(servidor.fichas, id: \.self) { FichaPlantilla(ficha: $0) }
            }
        }
    }
}

struct FichaPlantilla: View {
    @Environment(Casa.self) private var casa
    let ficha: Manifiesto.Servidor.Ficha
    var ancha = false

    var body: some View {
        let color = Color.hogar(casa.plantilla(ficha.c))
        Tarjeta(padding: 12) {
            HStack(spacing: 12) {
                Icono(nombre: casa.plantilla(ficha.i) ?? "mdi:circle-outline", tam: 20)
                    .foregroundStyle(color).frame(width: 36, height: 36)
                    .background(color.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(casa.plantilla(ficha.p) ?? " ").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(casa.plantilla(ficha.s) ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(ancha ? 2 : 1)
                }
                Spacer(minLength: 0)
            }
        }
        .task {
            for t in [ficha.p, ficha.s, ficha.i, ficha.c] { await casa.suscribirPlantilla(t) }
        }
    }
}

/// Pestaña Homelab: la vista «homelab» del Hogar web (resumen de los 3 servidores, cada uno lleva a su detalle).
struct HomelabTab: View {
    @Environment(Casa.self) private var casa
    var body: some View {
        if casa.vistas["homelab"] != nil { VistaGenerica(clave: "homelab") } else { HomelabContenido() }
    }
}
