import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// As três origens produzem a mesma fotografia para a pré-visualização e o envio.
nonisolated enum SitePhotoJPEG {
    private static let longestSide = 4096
    // Durante a conversão coexistem a imagem descodificada e o novo bitmap sRGB.
    private static let maxPixels = 6_000_000.0
    private static var sourceOptions: CFDictionary { [kCGImageSourceShouldCache: false] as CFDictionary }

    static func make(from data: Data, maxBytes: Int = 7_500_000) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        return make(from: source, maxBytes: maxBytes)
    }

    /// O chamador mantém o acesso ao ficheiro enquanto o ImageIO lê a imagem.
    static func make(from url: URL, maxBytes: Int = 7_500_000) -> Data? {
        guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        return make(from: source, maxBytes: maxBytes)
    }

    private static func make(from source: CGImageSource, maxBytes: Int) -> Data? {
        guard !Task.isCancelled, maxBytes > 0, CGImageSourceGetCount(source) > 0,
              let info = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil)
                as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = info[kCGImagePropertyPixelHeight] as? Int, height > 0,
              let image = thumbnail(from: source, maxPixelSize: sideLimit(width, height)) else { return nil }
        return make(from: image, orientation: .up, maxBytes: maxBytes)
    }

    private static func sideLimit(_ width: Int, _ height: Int) -> Int {
        let scale = min(1, sqrt(maxPixels / (Double(width) * Double(height))))
        return max(1, Int(min(Double(longestSide), Double(max(width, height)) * scale)))
    }

    static func thumbnail(from data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    static func thumbnail(from url: URL, maxPixelSize: Int) -> CGImage? {
        guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    private static func thumbnail(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        guard !Task.isCancelled, maxPixelSize > 0, CGImageSourceGetCount(source) > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
              !Task.isCancelled, CGImageSourceGetStatusAtIndex(source, index) == .statusComplete else { return nil }
        return thumbnail
    }

    static func make(from image: CGImage, orientation: CGImagePropertyOrientation,
                     maxBytes: Int = 7_500_000) -> Data? {
        guard maxBytes > 0 else { return nil }
        let transform = transform(for: orientation)
        let originalSide = max(image.width, image.height)
        var side = sideLimit(image.width, image.height)
        while side > 0 && !Task.isCancelled {
            let result: Data? = autoreleasepool {
                let scale = Double(side) / Double(originalSide)
                let turns = transform.a == 0
                let width = max(1, Int((Double(turns ? image.height : image.width) * scale).rounded()))
                let height = max(1, Int((Double(turns ? image.width : image.height) * scale).rounded()))
                guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
                      let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                else { return nil }

                // Só passam os píxeis. A imagem nova não herda GPS, EXIF ou outros dados pessoais.
                context.scaleBy(x: CGFloat(width), y: CGFloat(height))
                context.concatenate(transform)
                let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
                context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                context.fill(unit)
                context.interpolationQuality = .high
                context.draw(image, in: unit)
                guard let rendered = context.makeImage() else { return nil }

                for quality in [0.86, 0.70, 0.55] {
                    if Task.isCancelled { return nil }
                    let data = NSMutableData()
                    guard let encoder = CGImageDestinationCreateWithData(
                        data, UTType.jpeg.identifier as CFString, 1, nil
                    ) else { return nil }
                    CGImageDestinationAddImage(encoder, rendered, [
                        kCGImageDestinationLossyCompressionQuality: quality
                    ] as CFDictionary)
                    guard CGImageDestinationFinalize(encoder) else { return nil }
                    if data.length <= maxBytes { return data as Data }
                }
                return nil
            }
            if let result { return result }
            side /= 2
        }
        return nil
    }

    /// Rotações e reflexões da câmara no quadrado unitário, com origem em baixo à esquerda.
    private static func transform(for orientation: CGImagePropertyOrientation) -> CGAffineTransform {
        switch orientation {
        case .up:            .identity
        case .upMirrored:    .init(a: -1, b:  0, c:  0, d:  1, tx: 1, ty: 0)
        case .down:          .init(a: -1, b:  0, c:  0, d: -1, tx: 1, ty: 1)
        case .downMirrored:  .init(a:  1, b:  0, c:  0, d: -1, tx: 0, ty: 1)
        case .leftMirrored:  .init(a:  0, b: -1, c: -1, d:  0, tx: 1, ty: 1)
        case .right:         .init(a:  0, b: -1, c:  1, d:  0, tx: 0, ty: 1)
        case .rightMirrored: .init(a:  0, b:  1, c:  1, d:  0, tx: 0, ty: 0)
        case .left:          .init(a:  0, b:  1, c: -1, d:  0, tx: 1, ty: 0)
        @unknown default:    .identity
        }
    }
}

/// O lote mantém apenas referências locais a JPEG já sem metadados. O último
/// utilizador liberta o ficheiro, incluindo em caso de cancelamento ou erro.
nonisolated final class SitePhotoDraft: Identifiable, Sendable {
    let id = UUID()
    let url: URL

    init(jpeg: Data) throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString).appendingPathExtension("jpg")
        try jpeg.write(to: url, options: [.atomic, .completeFileProtection])
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    @concurrent func preview() async -> CGImage? {
        autoreleasepool { SitePhotoJPEG.thumbnail(from: url, maxPixelSize: 1280) }
    }
}
