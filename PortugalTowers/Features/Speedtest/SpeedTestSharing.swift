import Photos
import SwiftUI
import UIKit

/// A extensão de destino pode pedir a imagem só depois de a folha de partilha abrir.
/// O ficheiro pertence a esta apresentação e fica disponível até a extensão terminar.
final class SpeedTestShareFile: Identifiable {
    let url: URL
    /// Texto que segue com a imagem (mensagens, redes sociais).
    var text: String?

    static func pngData(for image: UIImage) throws -> Data {
        guard let data = image.pngData(), !data.isEmpty, UIImage(data: data)?.cgImage != nil else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    init(image: UIImage) throws {
        let data = try Self.pngData(for: image)
        let url = URL.temporaryDirectory.appending(path: "Portugal-Towers-\(UUID().uuidString).png")
        try data.write(to: url, options: .atomic)
        self.url = url
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

private struct SpeedTestActivitySheet: UIViewControllerRepresentable {
    let file: SpeedTestShareFile
    let finish: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let items: [Any] = [file.url] + (file.text.map { [$0] } ?? [])
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { [file, finish] _, _, _, error in
            let failed = error != nil
            Task { @MainActor in
                withExtendedLifetime(file) { finish(failed) }
            }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct SpeedTestShareButton: View {
    var compact = false
    /// Texto que acompanha a imagem: «↓ 905,8 Mbps · ↑ 80,4 Mbps · ⇄ 34 ms…».
    var text: () -> String? = { nil }
    let image: () -> UIImage?
    @Environment(\.openURL) private var openURL
    @State private var file: SpeedTestShareFile?
    @State private var saving = false
    @State private var notice: Notice?

    private enum Notice {
        case saved, permission, saveError, shareError

        var title: LocalizedStringKey {
            switch self {
            case .saved: "Cartão guardado nas Fotografias"
            case .permission: "Acesso às Fotografias desativado"
            case .saveError: "Não foi possível guardar o cartão"
            case .shareError: "Não foi possível partilhar o cartão"
            }
        }
    }

    var body: some View {
        Group {
            if compact {
                Menu("Partilhar teste", systemImage: "square.and.arrow.up") { options }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(minWidth: 44, minHeight: 44)
            } else {
                Menu("Partilhar", systemImage: "square.and.arrow.up") { options }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.glassProminent)
                    .tint(Palette.accent)
            }
        }
        .disabled(saving)
        .accessibilityHint("Partilhar, guardar nas Fotografias ou copiar a imagem")
        .sheet(item: $file) { item in
            SpeedTestActivitySheet(file: item) { failed in
                file = nil
                if failed { notice = .shareError }
            }
        }
        .alert(notice?.title ?? "", isPresented: Binding(
            get: { notice != nil },
            set: { if !$0 { notice = nil } }
        ), presenting: notice) { result in
            if result == .permission {
                Button("Abrir Definições") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } else if result == .shareError {
                Button("Copiar imagem", action: copyImage)
            }
            Button("Fechar", role: .cancel) {}
        } message: { result in
            switch result {
            case .permission:
                Text("Permite ao Portugal Towers adicionar fotografias nas Definições do iPhone.")
            case .saveError:
                Text("O resultado continua no histórico. Tenta guardar a imagem novamente.")
            case .shareError:
                Text("O teste continua no histórico. Podes copiar a imagem e colá-la na conversa.")
            case .saved:
                EmptyView()
            }
        }
    }

    @ViewBuilder private var options: some View {
        Button("Partilhar…", systemImage: "square.and.arrow.up", action: share)
        Button("Guardar nas Fotografias", systemImage: "photo.badge.plus", action: savePhoto)
        Button("Copiar imagem", systemImage: "doc.on.doc", action: copyImage)
        if text() != nil {
            Button("Copiar texto", systemImage: "text.quote") { UIPasteboard.general.string = text() }
        }
    }

    private func share() {
        guard let image = image() else { notice = .shareError; return }
        do {
            let shared = try SpeedTestShareFile(image: image)
            shared.text = text()
            file = shared
        }
        catch { notice = .shareError }
    }

    private func savePhoto() {
        guard !saving else { return }
        guard let image = image(), let png = try? SpeedTestShareFile.pngData(for: image) else {
            notice = .saveError
            return
        }
        saving = true
        Task {
            defer { saving = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                notice = .permission
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
                }
                notice = .saved
            } catch {
                notice = .saveError
            }
        }
    }

    private func copyImage() {
        guard let image = image() else { notice = .shareError; return }
        UIPasteboard.general.image = image
    }
}
