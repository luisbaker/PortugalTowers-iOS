import SwiftUI
import UIKit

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
        if let cached = cachedThumbnail(at: url) { return cached }
        let image = try await decode(url, maxPixelSize: 420)
        cache.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
        return image
    }

    func cachedThumbnail(at url: URL) -> CGImage? {
        cache.object(forKey: url as NSURL)
    }

    /// A versão ampliada pertence só à janela aberta. Não entra na cache da lista.
    func preview(at url: URL) async throws -> CGImage {
        try await decode(url, maxPixelSize: 2560)
    }

    private func decode(_ url: URL, maxPixelSize: Int) async throws -> CGImage {
        try Task.checkCancellation()
        let file = try await APIClient.shared.downloadPhoto(at: url)
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()
        guard let image = SitePhotoJPEG.thumbnail(from: file, maxPixelSize: maxPixelSize) else {
            throw URLError(.cannotDecodeContentData)
        }
        try Task.checkCancellation()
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

extension CommunityPhoto {
    var caption: Text {
        nickname.map { Text("Fotografia de \($0)") } ?? Text("Fotografia anónima")
    }
}

struct CommunityPhotoViewer: View {
    let photo: CommunityPhoto
    let dismiss: () -> Void
    @State private var thumbnail: CGImage?
    @State private var image: CGImage?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image {
                    ZoomablePhoto(image: image)
                        .accessibilityElement(children: .ignore)
                        .accessibilityAddTraits(.isImage)
                        .accessibilityLabel(photo.caption)
                        .accessibilityIdentifier("site.photo.preview")
                } else {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1).resizable().scaledToFit()
                    }
                    if !failed { ProgressView("A carregar…").padding().glassEffect() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if failed {
                    VStack(spacing: 10) {
                        Text("Não foi possível ler a imagem.")
                        Button("Tentar novamente") { retry += 1 }.buttonStyle(.glass)
                    }
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .padding()
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .navigationTitle(photo.caption)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("site.photo.close")
                }
            }
            .task(id: retry) {
                failed = false
                guard let url = photo.url else { failed = true; return }
                thumbnail = await SiteThumbnails.shared.cachedThumbnail(at: url)
                do {
                    let result = try await SiteThumbnails.shared.preview(at: url)
                    guard !Task.isCancelled else { return }
                    image = result
                    thumbnail = nil
                } catch {
                    if !Task.isCancelled { failed = true }
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// O UIScrollView trata da pinça, do arrasto e dos limites da fotografia.
private struct ZoomablePhoto: UIViewRepresentable {
    let image: CGImage

    func makeUIView(context: Context) -> PhotoScrollView { PhotoScrollView(image: image) }
    func updateUIView(_ view: PhotoScrollView, context: Context) {}

    final class PhotoScrollView: UIScrollView, UIScrollViewDelegate {
        private let picture: UIImageView
        private var viewport = CGSize.zero

        init(image: CGImage) {
            picture = UIImageView(image: UIImage(cgImage: image))
            super.init(frame: .zero)
            delegate = self
            contentInsetAdjustmentBehavior = .never
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            addSubview(picture)
            contentSize = picture.bounds.size
            let tap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
            tap.numberOfTapsRequired = 2
            addGestureRecognizer(tap)
        }

        required init?(coder: NSCoder) { return nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != viewport, bounds.width > 0, bounds.height > 0 else { return }
            viewport = bounds.size
            let fit = min(bounds.width / picture.bounds.width, bounds.height / picture.bounds.height)
            minimumZoomScale = fit
            maximumZoomScale = fit * 5
            zoomScale = fit
            centerPhoto()
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { centerPhoto() }

        private func centerPhoto() {
            let x = max(0, (bounds.width - picture.frame.width) / 2)
            let y = max(0, (bounds.height - picture.frame.height) / 2)
            contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        }

        @objc private func toggleZoom(_ tap: UITapGestureRecognizer) {
            if zoomScale > minimumZoomScale + 0.001 {
                setZoomScale(minimumZoomScale, animated: true)
            } else {
                let focus = tap.location(in: picture)
                let scale = minimumZoomScale * 2.5
                let w = bounds.width / scale, h = bounds.height / scale
                zoom(to: CGRect(x: focus.x - w / 2, y: focus.y - h / 2, width: w, height: h), animated: true)
            }
        }
    }
}
