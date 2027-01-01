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
    @State private var batch: PhotoBatch?

    func body(content: Content) -> some View {
        content
            .modifier(PhotoChooser(source: $source) { inputs in
                guard !inputs.isEmpty, batch == nil else { return }
                batch = PhotoBatch(siteID: siteID, inputs: inputs)
                status = .preparing
            })
            .sheet(item: $batch, onDismiss: {
                if status != .sent { status = .idle }
            }) { batch in
                SitePhotoReview(batch: batch, status: $status)
            }
    }
}

/// A antena é a da seleção inicial, mesmo que o mapa se mova durante a revisão.
private final class PhotoBatch: Identifiable {
    let siteID: Int
    var inputs: [PhotoInput]

    init(siteID: Int, inputs: [PhotoInput]) {
        self.siteID = siteID
        self.inputs = inputs
    }
}

private struct PhotoChooser: ViewModifier {
    @Binding var source: SitePhotoSource?
    let choose: ([PhotoInput]) -> Void
    @Environment(\.openURL) private var openURL
    @State private var showCamera = false
    @State private var captured: UIImage?
    @State private var selected: [PhotoInput] = []
    @State private var problem: Problem?

    private enum Problem: Identifiable {
        case denied, unavailable, unreadable
        var id: Self { self }
    }

    func body(content: Content) -> some View {
        content
            // A revisão só pode abrir quando o seletor já tiver saído do ecrã.
            .sheet(isPresented: presenting(.gallery), onDismiss: processSelection) {
                SitePhotoSelection(gallery: true, finish: finishSelection)
            }
            .sheet(isPresented: presenting(.files), onDismiss: processSelection) {
                SitePhotoSelection(gallery: false, finish: finishSelection)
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

    private func finishSelection(_ inputs: [PhotoInput]) {
        selected = inputs
        source = nil
    }

    private func processSelection() {
        defer { selected = [] }
        if !selected.isEmpty { choose(selected) }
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
        choose([.camera(image, captured.imageOrientation.exifOrientation)])
    }
}

/// O acesso a um ficheiro do iCloud ou de outra app só dura até à conversão.
private enum PhotoInput {
    case camera(CGImage, CGImagePropertyOrientation)
    case library(NSItemProvider)
    case file(URL)

    func prepare() async throws -> SitePhotoDraft {
        try Task.checkCancellation()
        switch self {
        case .camera(let image, let orientation):
            return try await Self.cameraDraft(image, orientation)
        case .library(let item):
            let progress = Progress(totalUnitCount: 1)
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    let load = item.loadTransferable(type: SitePhotoDraft.self) { result in
                        continuation.resume(with: result)
                    }
                    progress.addChild(load, withPendingUnitCount: 1)
                }
            } onCancel: { progress.cancel() }
        case .file(let url):
            return try await Self.fileDraft(url)
        }
    }

    @concurrent private static func cameraDraft(_ image: CGImage, _ orientation: CGImagePropertyOrientation) async throws -> SitePhotoDraft {
        try autoreleasepool {
            guard let jpeg = SitePhotoJPEG.make(from: image, orientation: orientation)
            else { throw CocoaError(.fileReadCorruptFile) }
            return try SitePhotoDraft(jpeg: jpeg)
        }
    }

    @concurrent private static func fileDraft(_ url: URL) async throws -> SitePhotoDraft {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var result: Result<SitePhotoDraft, Error>?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { localURL in
            result = Result { try SitePhotoDraft(importing: localURL) }
        }
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}

extension SitePhotoDraft: Transferable {
    // O ficheiro da Galeria só é válido dentro do bloco de importação.
    nonisolated static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            try SitePhotoDraft(importing: file.file)
        }
    }

    nonisolated fileprivate convenience init(importing url: URL) throws {
        let jpeg = autoreleasepool { SitePhotoJPEG.make(from: url) }
        guard let jpeg else { throw CocoaError(.fileReadCorruptFile) }
        try self.init(jpeg: jpeg)
    }

    @concurrent fileprivate func upload(siteID: Int, nickname: String?) async throws {
        try Task.checkCancellation()
        let jpeg = try Data(contentsOf: url)
        try Task.checkCancellation()
        try await APIClient.shared.uploadPhoto(siteID: siteID, jpeg: jpeg, nickname: nickname)
    }
}

private struct SitePhotoSelection: UIViewControllerRepresentable {
    let gallery: Bool
    let finish: ([PhotoInput]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIViewController {
        if gallery {
            var options = PHPickerConfiguration()
            options.filter = .images
            options.selectionLimit = 0
            options.selection = .ordered
            options.preferredAssetRepresentationMode = .current
            let picker = PHPickerViewController(configuration: options)
            picker.delegate = context.coordinator
            return picker
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image])
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
        let finish: ([PhotoInput]) -> Void
        init(finish: @escaping ([PhotoInput]) -> Void) { self.finish = finish }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            finish(results.map { .library($0.itemProvider) })
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finish(urls.map(PhotoInput.file))
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish([]) }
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
    let batch: PhotoBatch
    @Binding var status: SitePhotoStatus
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var source: SitePhotoSource?
    @State private var drafts: [SitePhotoDraft] = []
    @State private var page = 0
    @State private var step = 0
    @State private var total = 0
    @State private var stopRequested = false
    @State private var warning: LocalizedStringKey?
    @State private var uploadError: String?

    private var busy: Bool { status.progressTitle != nil }

    var body: some View {
        NavigationStack {
            GeometryReader { area in
                ScrollView {
                    VStack(spacing: 16) {
                        preview
                            .frame(height: max(160, area.size.height * 0.55))
                        Label("Antena \(batch.siteID)", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.headline)
                        message
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        if !busy {
                            controls
                        }
                    }
                    .padding()
                    .frame(minHeight: area.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .navigationTitle(drafts.count == 1 ? Text("Rever fotografia") : Text("Rever fotografias"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if status == .sending {
                        Button("Parar") { stopRequested = true }
                            .disabled(stopRequested)
                    } else {
                        Button("Cancelar") { dismiss() }
                    }
                }
                if !busy && !drafts.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Remover fotografia", systemImage: "trash", role: .destructive) {
                            guard drafts.indices.contains(page) else { return }
                            drafts.remove(at: page)
                            page = min(page, max(0, drafts.count - 1))
                            warning = nil
                            uploadError = nil
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(status == .sending)
        .modifier(PhotoChooser(source: $source) { inputs in
            guard !busy else { return }
            batch.inputs = inputs
            status = .preparing
        })
        .task(id: status) {
            switch status {
            case .preparing: await prepare()
            case .sending: await send()
            default: break
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let title = status.progressTitle {
            VStack(spacing: 12) {
                ProgressView(title)
                if total > 1 { Text("\(step) de \(total)").monospacedDigit() }
            }
            .frame(maxWidth: .infinity)
        } else if drafts.isEmpty {
            Image(systemName: "photo.on.rectangle")
                .font(.largeTitle).foregroundStyle(.secondary)
        } else {
            VStack(spacing: 8) {
                TabView(selection: $page) {
                    ForEach(Array(drafts.enumerated()), id: \.element.id) { index, draft in
                        SitePhotoPreview(draft: draft, visible: abs(index - page) <= 1)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                if drafts.count > 1 {
                    Text("\(page + 1) de \(drafts.count)").font(.subheadline.monospacedDigit())
                }
            }
        }
    }

    @ViewBuilder private var message: some View {
        if let warning {
            Text(warning).foregroundStyle(Palette.warning)
            if let uploadError { Text(uploadError) }
        } else if !busy && !drafts.isEmpty {
            if drafts.count == 1 {
                Text("A fotografia ficará visível para a comunidade depois de aprovada.")
            } else {
                Text("As fotografias ficam visíveis para a comunidade depois de aprovadas.")
            }
        }
    }

    @ViewBuilder private var controls: some View {
        Menu {
            Button("Fotografia via app", systemImage: "camera.fill") { source = .camera }
            Button("Galeria", systemImage: "photo.on.rectangle") { source = .gallery }
            Button("Ficheiros", systemImage: "folder") { source = .files }
        } label: {
            Label("Adicionar fotografia", systemImage: "plus")
        }
        .menuOrder(.fixed)
        if !drafts.isEmpty {
            Button {
                guard !busy, source == nil else { return }
                stopRequested = false
                status = .sending
            } label: {
                Group {
                    if drafts.count == 1 {
                        Label("Enviar fotografia", systemImage: "paperplane.fill")
                    } else {
                        Label("Enviar fotografias", systemImage: "paperplane.fill")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.accent)
            .controlSize(.large)
        }
    }

    private func prepare() async {
        warning = nil
        uploadError = nil
        total = batch.inputs.count
        let first = drafts.count
        defer { batch.inputs.removeAll() }
        for (index, input) in batch.inputs.enumerated() {
            guard !Task.isCancelled else { return }
            step = index + 1
            do {
                let draft = try await input.prepare()
                guard !Task.isCancelled else { return }
                drafts.append(draft)
            } catch {
                guard !Task.isCancelled else { return }
                warning = total == 1 ? "Não foi possível ler a imagem."
                    : "Não foi possível preparar todas as fotografias. Confirma a seleção antes de enviar."
            }
        }
        if drafts.count > first { page = first }
        status = .idle
    }

    /// Depois de cada confirmação do servidor, retirar a fotografia da fila.
    /// Parar deixa concluir o pedido em curso para evitar duplicados ao retomar.
    private func send() async {
        warning = nil
        uploadError = nil
        page = 0
        total = drafts.count
        let nickname = settings.nickname
        while let draft = drafts.first {
            guard !Task.isCancelled else { return }
            if stopRequested { break }
            step = total - drafts.count + 1
            do {
                try await draft.upload(siteID: batch.siteID, nickname: nickname)
                drafts.removeFirst()
            } catch {
                guard !Task.isCancelled else { return }
                uploadError = error.localizedDescription
                break
            }
        }
        guard !Task.isCancelled else { return }
        if drafts.isEmpty {
            status = .sent
            dismiss()
        } else {
            warning = total == 1 ? "Não foi possível enviar a fotografia."
                : "O envio parou. Só ficam na lista as fotografias por enviar."
            status = .idle
        }
    }
}

private struct SitePhotoPreview: View {
    let draft: SitePhotoDraft
    let visible: Bool
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if failed {
                Text("Não foi possível ler a imagem.")
            } else {
                ProgressView()
            }
        }
        .task(id: visible) {
            guard visible else { image = nil; return }
            let preview = await draft.preview()
            guard !Task.isCancelled else { return }
            image = preview
            failed = preview == nil
        }
    }
}
