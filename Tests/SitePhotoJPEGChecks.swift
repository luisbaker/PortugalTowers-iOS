// swiftc PortugalTowers/Features/Site/SitePhotoJPEG.swift Tests/SitePhotoJPEGChecks.swift -o /tmp/pt-jpeg && /tmp/pt-jpeg
#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
struct SitePhotoJPEGChecks {
    static func main() throws {
        let photo = quadrants(width: 320, height: 160)
        // De cima para baixo e da esquerda para a direita. Cada canto tem uma cor distinta.
        let expected: [(CGImagePropertyOrientation, [Int])] = [
            (.up, [0, 1, 2, 3]), (.upMirrored, [1, 0, 3, 2]),
            (.down, [3, 2, 1, 0]), (.downMirrored, [2, 3, 0, 1]),
            (.leftMirrored, [0, 2, 1, 3]), (.right, [2, 0, 3, 1]),
            (.rightMirrored, [3, 1, 2, 0]), (.left, [1, 3, 0, 2])
        ]
        for (orientation, corners) in expected {
            let camera = SitePhotoJPEG.make(from: photo, orientation: orientation)!
            let original = fixture(photo, orientation: orientation)!
            let gallery = SitePhotoJPEG.make(from: original)!
            for result in [camera, gallery] {
                let source = CGImageSourceCreateWithData(result as CFData, nil)!
                precondition(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)! as NSDictionary
                precondition(properties[kCGImagePropertyGPSDictionary] == nil)
                let exif = properties[kCGImagePropertyExifDictionary] as? NSDictionary
                precondition(exif?[kCGImagePropertyExifUserComment] == nil)
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
                let turned = orientation.rawValue >= 5
                precondition(image.width == (turned ? 160 : 320) && image.height == (turned ? 320 : 160))
                precondition(colors(in: image) == corners, "Orientação \(orientation.rawValue)")
            }
        }

        // A escrita de HEIC não está disponível em todos os ambientes de teste.
        for type in [UTType.png, .tiff, .heic] {
            guard let input = fixture(photo, orientation: .up, type: type) else {
                precondition(type == .heic)
                print("Aviso — a codificação da imagem de teste HEIC está indisponível neste Mac")
                continue
            }
            let jpeg = SitePhotoJPEG.make(from: input)!
            let source = CGImageSourceCreateWithData(jpeg as CFData, nil)!
            precondition(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
            precondition(colors(in: CGImageSourceCreateImageAtIndex(source, 0, nil)!) == [0, 1, 2, 3])
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jpg")
        try fixture(photo, orientation: .right)!.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = SitePhotoJPEG.make(from: url)!
        let limit = file.count - 1
        let smaller = SitePhotoJPEG.make(from: url, maxBytes: limit)!
        precondition(smaller.count <= limit)
        precondition(SitePhotoJPEG.make(from: url, maxBytes: 1) == nil)
        precondition(SitePhotoJPEG.make(from: Data()) == nil)
        precondition(SitePhotoJPEG.make(from: Data("texto".utf8)) == nil)
        precondition(SitePhotoJPEG.make(from: URL(string: "https://example.invalid/photo.jpg")!) == nil)
        let wide = SitePhotoJPEG.make(from: quadrants(width: 8192, height: 256), orientation: .up)!
        let source = CGImageSourceCreateWithData(wide as CFData, nil)!
        let scaled = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        precondition(scaled.width == 4096 && scaled.height == 128)
        try checkDrafts(jpeg: file, original: url)
        let large = SitePhotoJPEG.make(from: quadrants(width: 3000, height: 3000), orientation: .up)!
        let reduced = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(large as CFData, nil)!, 0, nil)!
        precondition(reduced.width == reduced.height && reduced.width * reduced.height <= 6_000_000)
        print("OK — câmara, galeria e ficheiros, orientações, privacidade, miniaturas, limites e limpeza do lote")
    }

    static func checkDrafts(jpeg: Data, original: URL) throws {
        let preview = SitePhotoJPEG.thumbnail(from: original, maxPixelSize: 96)!
        precondition(preview.width == 48 && preview.height == 96)
        let fromData = SitePhotoJPEG.thumbnail(from: jpeg, maxPixelSize: 96)!
        precondition(colors(in: fromData) == colors(in: preview))
        precondition(SitePhotoJPEG.thumbnail(from: jpeg, maxPixelSize: 0) == nil)
        precondition(SitePhotoJPEG.thumbnail(from: Data("texto".utf8), maxPixelSize: 96) == nil)

        var drafts = try (0..<3).map { _ in try SitePhotoDraft(jpeg: jpeg) }
        let urls = drafts.map(\.url)
        precondition(Set(urls).count == 3)
        for url in urls {
            let bytes = try Data(contentsOf: url)
            precondition(bytes == jpeg)
        }
        // Enviar uma, remover outra, cancelar o resto. O original mantém-se intacto.
        drafts.removeFirst()
        precondition(!FileManager.default.fileExists(atPath: urls[0].path))
        drafts.removeLast()
        precondition(FileManager.default.fileExists(atPath: urls[1].path))
        drafts.removeAll()
        precondition(urls.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        precondition(FileManager.default.fileExists(atPath: original.path))
    }

    static func fixture(_ image: CGImage, orientation: CGImagePropertyOrientation, type: UTType = .jpeg) -> Data? {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil)
        else { return nil }
        let metadata: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation.rawValue,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 30, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "Exemplo"]
        ]
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        if type == .jpeg {
            let source = CGImageSourceCreateWithData(bytes as CFData, nil)!
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)! as NSDictionary
            precondition(properties[kCGImagePropertyGPSDictionary] != nil)
            let exif = properties[kCGImagePropertyExifDictionary] as? NSDictionary
            precondition(exif?[kCGImagePropertyExifUserComment] != nil)
        }
        return bytes as Data
    }

    static func canvas(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    }

    static func quadrants(width: Int, height: Int) -> CGImage {
        let c = canvas(width, height)
        for index in 0..<4 {
            c.setFillColor(red: index == 0 ? 1 : 0, green: index == 1 ? 1 : 0, blue: index == 2 ? 1 : 0, alpha: 1)
            c.fill(CGRect(x: (index % 2) * width / 2, y: (1 - index / 2) * height / 2,
                          width: width / 2, height: height / 2))
        }
        return c.makeImage()!
    }

    static func colors(in image: CGImage) -> [Int] {
        let c = canvas(4, 4)
        c.draw(image, in: CGRect(x: 0, y: 0, width: 4, height: 4))
        let pixels = c.data!.assumingMemoryBound(to: UInt8.self)
        return [0, 3, 12, 15].map { i in
            (0..<3).first(where: { pixels[4 * i + $0] > 128 }) ?? 3
        }
    }
}
#endif
