import SwiftUI

/// Mantém apenas miniaturas em memória. Os originais ficam em ficheiros
/// temporários e o ator limita a descodificação a uma imagem de cada vez.
private actor SiteThumbnails {
    static let shared = SiteThumbnails()
    private let cache = NSCache<NSURL, CGImage>()

    init() {
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.countLimit = 32
    }

    func image(at url: URL) async throws -> CGImage {
        try Task.checkCancellation()
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let file = try await APIClient.shared.downloadPhoto(at: url)
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()
        guard let image = SitePhotoJPEG.thumbnail(from: file, maxPixelSize: 420) else {
            throw URLError(.cannotDecodeContentData)
        }
        try Task.checkCancellation()
        cache.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
        return image
    }
}

struct SitePhotoThumbnail: View {
    let url: URL?
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else if failed || url == nil {
                    Image(systemName: "exclamationmark.triangle")
                } else {
                    ProgressView()
                }
            }
            .task(id: url) {
                image = nil
                failed = false
                guard let url else { return }
                do {
                    let result = try await SiteThumbnails.shared.image(at: url)
                    guard !Task.isCancelled else { return }
                    image = result
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
            .onDisappear { image = nil }
    }
}
