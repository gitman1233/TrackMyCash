import PhotosUI
import SwiftUI
import UIKit

/// Подготовка фото к сохранению в базе: уменьшенная копия и миниатюра в JPEG.
enum ImageProcessing {
    static func prepare(_ image: UIImage) -> (image: Data, thumbnail: Data)? {
        guard let full = resized(image, maxSide: 1280).jpegData(compressionQuality: 0.75),
              let thumb = resized(image, maxSide: 240).jpegData(compressionQuality: 0.7) else {
            return nil
        }
        return (full, thumb)
    }

    static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > 0 else { return image }
        let scale = longest > maxSide ? maxSide / longest : 1
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

/// Меню «Сделать фото / Выбрать из галереи / Удалить фото».
struct PhotoPickerMenu<Content: View>: View {
    let hasPhoto: Bool
    let onPick: (UIImage) -> Void
    var onRemove: (() -> Void)? = nil
    @ViewBuilder var content: Content

    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var libraryItem: PhotosPickerItem?

    var body: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    showCamera = true
                } label: {
                    Label("Сделать фото", systemImage: "camera")
                }
            }
            Button {
                showLibrary = true
            } label: {
                Label("Выбрать из галереи", systemImage: "photo.on.rectangle")
            }
            if hasPhoto, let onRemove {
                Button(role: .destructive) {
                    onRemove()
                } label: {
                    Label("Удалить фото", systemImage: "trash")
                }
            }
        } label: {
            content
        }
        .photosPicker(isPresented: $showLibrary, selection: $libraryItem, matching: .images)
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    if let data, let image = UIImage(data: data) {
                        onPick(image)
                    }
                    libraryItem = nil
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let image { onPick(image) }
            }
            .ignoresSafeArea()
        }
    }
}

/// Камера через UIImagePickerController.
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void

        init(onFinish: @escaping (UIImage?) -> Void) {
            self.onFinish = onFinish
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
