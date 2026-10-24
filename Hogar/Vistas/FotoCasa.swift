import SwiftUI
import PhotosUI

/// Foto de cada casa para el botón de cambio de sitio (como las fotos de la familia): se elige con el selector de fotos
/// de iOS, se encuadra en un lente redondo (zoom y mover) y se guarda solo en el teléfono (Application Support), a 512 px.
@MainActor @Observable
final class FotosCasa {
    static let shared = FotosCasa()
    private(set) var fotos: [String: UIImage] = [:]

    private func url(_ sitio: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("fotos")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("casa-\(sitio).jpg")
    }

    init() {   // se leen al partir: cargarlas al dibujar modificaría estado observado durante el dibujo
        for s in Sitio.todos {
            if let d = try? Data(contentsOf: url(s.id)), let i = UIImage(data: d) { fotos[s.id] = i }
        }
    }

    func foto(_ sitio: String) -> UIImage? { fotos[sitio] }

    /// La foto ya recortada en el lente (512 × 512).
    func guardar(recorte i: UIImage, sitio: String) {
        try? i.jpegData(compressionQuality: 0.88)?.write(to: url(sitio), options: .atomic)
        fotos[sitio] = i
    }

    func guardar(_ data: Data, sitio: String) {
        guard let i = UIImage(data: data) else { return }
        let lado: CGFloat = 512
        let escala = lado / min(i.size.width, i.size.height)
        let tam = CGSize(width: i.size.width * escala, height: i.size.height * escala)
        let r = UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado)).image { _ in
            i.draw(in: CGRect(x: (lado - tam.width) / 2, y: (lado - tam.height) / 2, width: tam.width, height: tam.height))
        }
        try? r.jpegData(compressionQuality: 0.85)?.write(to: url(sitio), options: .atomic)
        fotos[sitio] = r
    }

    func quitar(_ sitio: String) {
        try? FileManager.default.removeItem(at: url(sitio))
        fotos[sitio] = nil
    }
}

/// Botón de la casa (arriba a la izquierda): foto en círculo con borde, o el ícono si no hay foto; menú para cambiar de
/// casa y para poner o quitar la foto.
struct BotonCasa: View {
    @Environment(Casa.self) private var casa
    @State private var elegir = false
    @State private var item: PhotosPickerItem?
    @State private var recortar: ImagenElegida?

    var body: some View {
        let fotos = FotosCasa.shared
        Menu {
            ForEach(Sitio.todos) { s in
                Button { Task { await casa.cambiarSitio(s) } } label: {
                    Label(s.nombre, systemImage: s == casa.sitio ? "checkmark" : "house")
                }
            }
            Section("Foto de \(casa.sitio.nombre)") {
                Button { elegir = true } label: { Label(fotos.foto(casa.sitio.id) == nil ? "Agregar foto" : "Cambiar foto", systemImage: "photo") }
                if fotos.foto(casa.sitio.id) != nil {
                    Button(role: .destructive) { fotos.quitar(casa.sitio.id) } label: { Label("Quitar foto", systemImage: "trash") }
                }
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                if let f = fotos.foto(casa.sitio.id) {
                    // 42 pt, sin la cápsula de vidrio del toolbar (sinFondoDeVidrio): antes quedaba un círculo chico con
                    // una sombra negra alrededor (2026-10-23)
                    Image(uiImage: f).resizable().scaledToFill()
                        .frame(width: 42, height: 42).clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.hogar("green"), lineWidth: 2))
                } else {
                    Image(systemName: "house.and.flag").frame(width: 42, height: 42)
                }
                if casa.remoto {
                    Image(systemName: "globe").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 15, height: 15).background(Color.hogar("blue"), in: Circle())
                }
            }
            .accessibilityLabel("Cambiar de casa")
        }
        .photosPicker(isPresented: $elegir, selection: $item, matching: .images)
        .onChange(of: item) { _, nuevo in
            guard let nuevo else { return }
            Task {
                if let d = try? await nuevo.loadTransferable(type: Data.self), let i = UIImage(data: d) {
                    recortar = ImagenElegida(imagen: i, sitio: casa.sitio.id)
                }
                item = nil
            }
        }
        .fullScreenCover(item: $recortar) { x in
            RecorteCircular(imagen: x.imagen) { fotos.guardar(recorte: $0, sitio: x.sitio) }
        }
    }
}

struct ImagenElegida: Identifiable {
    let id = UUID()
    let imagen: UIImage
    let sitio: String
}

/// Lente redondo para encuadrar la foto de la casa (2026-10-23, pedido del dueño): pellizcar = zoom, arrastrar = mover;
/// la foto siempre cubre el círculo. «Usar» guarda lo que se ve dentro del lente a 512 × 512.
struct RecorteCircular: View {
    let imagen: UIImage
    let listo: (UIImage) -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var escala: CGFloat = 1
    @State private var escalaBase: CGFloat = 1
    @State private var despl: CGSize = .zero
    @State private var desplBase: CGSize = .zero
    private let d: CGFloat = 300   // diámetro del lente

    /// Tamaño de la foto con zoom 1: llena justo el círculo por su lado corto.
    private var base: CGSize {
        let k = d / min(imagen.size.width, imagen.size.height)
        return CGSize(width: imagen.size.width * k, height: imagen.size.height * k)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                Image(uiImage: imagen).resizable()
                    .frame(width: base.width * escala, height: base.height * escala)
                    .offset(despl)
                // fuera del lente, oscurecido
                Rectangle().fill(.black.opacity(0.6)).ignoresSafeArea()
                    .reverseMask { Circle().frame(width: d, height: d) }
                    .allowsHitTesting(false)
                Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5).frame(width: d, height: d).allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                SimultaneousGesture(
                    MagnifyGesture()
                        .onChanged { g in escala = min(6, max(1, escalaBase * g.magnification)); limitar() }
                        .onEnded { _ in escalaBase = escala; desplBase = despl },
                    DragGesture()
                        .onChanged { g in
                            despl = CGSize(width: desplBase.width + g.translation.width, height: desplBase.height + g.translation.height)
                            limitar()
                        }
                        .onEnded { _ in desplBase = despl }
                )
            )
            .overlay(alignment: .bottom) {
                Text("Pellizca para acercar y arrastra para encuadrar").font(.footnote).foregroundStyle(.white.opacity(0.75))
                    .padding(.bottom, 24)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Usar") { listo(recorte()); cerrar() }.bold() }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .preferredColorScheme(.dark)
        }
    }

    /// El círculo siempre queda cubierto por la foto.
    private func limitar() {
        let mx = max(0, (base.width * escala - d) / 2), my = max(0, (base.height * escala - d) / 2)
        despl = CGSize(width: min(mx, max(-mx, despl.width)), height: min(my, max(-my, despl.height)))
    }

    private func recorte() -> UIImage {
        let k = base.width * escala / imagen.size.width   // puntos de pantalla por punto de la foto
        let lado = d / k
        let cx = imagen.size.width / 2 - despl.width / k, cy = imagen.size.height / 2 - despl.height / k
        let salida: CGFloat = 512, s = salida / lado
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: salida, height: salida), format: f).image { _ in
            imagen.draw(in: CGRect(x: -(cx - lado / 2) * s, y: -(cy - lado / 2) * s,
                                   width: imagen.size.width * s, height: imagen.size.height * s))
        }
    }
}

extension View {
    /// Máscara invertida: deja ver todo menos la forma.
    func reverseMask<M: View>(@ViewBuilder _ forma: () -> M) -> some View {
        mask { Rectangle().ignoresSafeArea().overlay { forma().blendMode(.destinationOut) }.compositingGroup() }
    }
}

extension ToolbarContent {
    /// iOS 26+: sin la cápsula de vidrio compartida de la barra (la foto de la casa se veía chica y con sombra).
    @ToolbarContentBuilder func sinFondoDeVidrio() -> some ToolbarContent {
        if #available(iOS 26.0, *) { sharedBackgroundVisibility(.hidden) } else { self }
    }
}
