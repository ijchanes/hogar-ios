import SwiftUI
import PhotosUI

/// Foto de cada casa para el botón de cambio de sitio (como las fotos de la familia): se elige con el selector de fotos
/// de iOS y se guarda solo en el teléfono (Application Support), recortada a 512 px.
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
                    Image(uiImage: f).resizable().scaledToFill()
                        .frame(width: 34, height: 34).clipShape(Circle())
                        .overlay(Circle().stroke(Color.hogar("green"), lineWidth: 2))
                } else {
                    Image(systemName: "house.and.flag").frame(width: 34, height: 34)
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
            let sitio = casa.sitio.id
            Task {
                if let d = try? await nuevo.loadTransferable(type: Data.self) { fotos.guardar(d, sitio: sitio) }
                item = nil
            }
        }
    }
}
