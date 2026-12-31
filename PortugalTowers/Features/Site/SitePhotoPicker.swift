import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum SitePhotoSource { case camera, gallery, files }

enum SitePhotoStatus {
    case idle, preparing, sending, sent

    var progressTitle: LocalizedStringKey? {
        switch self {
        case .preparing: "A preparar…"
        case .sending: "A enviar…"
        default: nil
        }
    }
}

/// Os dois menus da ficha usam os mesmos seletores, mesmo quando a ficha abre sobre o mapa.
struct SitePhotoPicker: ViewModifier {
    let siteID: Int
    @Binding var source: SitePhotoSource?
    @Binding var status: SitePhotoStatus
    @Environment(\.openURL) private var openURL
    @State private var showCamera = false
    @State private var captured: UIImage?
    @State private var selected: PhotosPickerItem?
    @State private var pending: Selection?
    @State private var draft: Draft?
    @State private var problem: Problem?

    private enum Problem: Identifiable {
        case denied, unavailable, unreadable
        var id: Self { self }
    }

    private struct Selection: Identifiable {
        let id = UUID()
        let input: PhotoInput
    }

    private struct Draft: Identifiable {
        let id = UUID()
        let jpeg: Data
        let image: UIImage
    }

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: presenting(.gallery), selection: $selected, matching: .images)
            .onChange(of: selected) { _, item in
                guard let item else { return }
                selected = nil
                prepare(.library(item))
            }
            .fileImporter(isPresented: presenting(.files), allowedContentTypes: [.image]) { result in
                switch result {
                case .success(let url): prepare(.file(url))
                case .failure(let error):
                    if (error as? CocoaError)?.code != .userCancelled { problem = .unreadable }
                }
            }
            .task(id: source) {
                guard source == .camera else { return }
                await requestCamera()
                if !Task.isCancelled { source = nil }
            }
            .fullScreenCover(isPresented: $showCamera, onDismiss: processCapture) {
                SiteCamera { image in
                    captured = image
                    showCamera = false
                }
                .ignoresSafeArea()
            }
            .task(id: pending?.id) {
                guard let pending else { return }
                let data = await pending.input.jpeg()
                guard !Task.isCancelled else { return }
                self.pending = nil
                status = .idle
                guard let data, let image = UIImage(data: data) else {
                    problem = .unreadable
                    return
                }
                draft = Draft(jpeg: data, image: image)
            }
            .sheet(item: $draft) { photo in
                SitePhotoReview(siteID: siteID, jpeg: photo.jpeg, image: photo.image, status: $status)
            }
            .alert(item: $problem) { cause in
                switch cause {
                case .denied:
                    Alert(title: Text("Acesso à câmara desativado"),
                          message: Text("Permite o acesso à câmara nas Definições ou escolhe uma fotografia da Galeria ou de Ficheiros."),
                          primaryButton: .default(Text("Abrir Definições")) {
                              if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                          }, secondaryButton: .cancel(Text("Cancelar")))
                case .unavailable:
                    Alert(title: Text("Câmara indisponível"),
                          message: Text("Podes escolher uma fotografia da Galeria ou de Ficheiros."))
                case .unreadable:
                    Alert(title: Text("Não foi possível ler a imagem."))
                }
            }
    }

    private func presenting(_ kind: SitePhotoSource) -> Binding<Bool> {
        Binding(get: { source == kind }, set: { presented in
            if !presented && source == kind { source = nil }
        })
    }

    private func prepare(_ input: PhotoInput) {
        guard status.progressTitle == nil else { return }
        status = .preparing
        pending = Selection(input: input)
    }

    private func requestCamera() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            problem = .unavailable
            return
        }
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let granted = permission == .notDetermined
            ? await AVCaptureDevice.requestAccess(for: .video)
            : permission == .authorized
        guard !Task.isCancelled else { return }
        guard granted else {
            problem = permission == .restricted ? .unavailable : .denied
            return
        }
        showCamera = true
    }

    private func processCapture() {
        defer { captured = nil }
        guard let captured else { return }
        guard let image = captured.cgImage else { problem = .unreadable; return }
        prepare(.camera(image, captured.imageOrientation.exifOrientation))
    }
}

/// O acesso a um ficheiro do iCloud ou de outra app só dura até à conversão.
private nonisolated enum PhotoInput: Sendable {
    case camera(CGImage, CGImagePropertyOrientation)
    case library(PhotosPickerItem)
    case file(URL)

    @concurrent func jpeg() async -> Data? {
        switch self {
        case .camera(let image, let orientation):
            return SitePhotoJPEG.make(from: image, orientation: orientation)
        case .library(let item):
            guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
            return SitePhotoJPEG.make(from: data)
        case .file(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            var jpeg: Data?
            var error: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { localURL in
                jpeg = SitePhotoJPEG.make(from: localURL)
            }
            return error == nil ? jpeg : nil
        }
    }
}

private struct SiteCamera: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.mediaTypes = [UTType.image.identifier]
        camera.cameraCaptureMode = .photo
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let finish: (UIImage?) -> Void
        init(finish: @escaping (UIImage?) -> Void) { self.finish = finish }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }
    }
}

private extension UIImage.Orientation {
    var exifOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

private struct SitePhotoReview: View {
    let siteID: Int
    let jpeg: Data
    let image: UIImage
    @Binding var status: SitePhotoStatus
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var uploadError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityLabel("Antena \(siteID)")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 6) {
                    Label("Antena \(siteID)", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.headline)
                    if let uploadError {
                        Text("Não foi possível enviar a fotografia.").foregroundStyle(Palette.warning)
                        Text(uploadError)
                    } else {
                        Text("A fotografia ficará visível para a comunidade depois de aprovada.")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                Button {
                    guard status == .idle else { return }
                    status = .sending
                    uploadError = nil
                    Task {
                        do {
                            try await APIClient.shared.uploadPhoto(siteID: siteID, jpeg: jpeg, nickname: settings.nickname)
                            status = .sent
                            dismiss()
                        } catch {
                            status = .idle
                            uploadError = error.localizedDescription
                        }
                    }
                } label: {
                    HStack {
                        if status == .sending {
                            ProgressView()
                            Text("A enviar…")
                        } else {
                            Label("Enviar fotografia", systemImage: "paperplane.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.accent)
                .controlSize(.large)
                .disabled(status != .idle)
            }
            .padding()
            .navigationTitle("Rever fotografia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }.disabled(status == .sending)
                }
            }
        }
        .interactiveDismissDisabled(status == .sending)
    }
}
