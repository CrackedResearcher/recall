import AppKit
import ImageIO
import Vision

enum Images {
    static func load(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }

    static func jpeg(_ image: CGImage, quality: Double = 0.85) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    struct Reading { let text: String, headlines: [String] }

    /// Reads the text with macOS's own reader. Nil means the file could not be opened.
    static func read(_ url: URL) -> Reading? {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image).perform([r])
        let found = (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { ($0.string, o.boundingBox.height) } }
        return Reading(text: found.map(\.0).joined(separator: "\n"), headlines: found.sorted { $0.1 > $1.1 }.map(\.0))
    }
}

/// Small previews, kept on disk so the shelf never decodes full-size files while scrolling.
final class Thumbs: @unchecked Sendable {
    static let shared = Thumbs()
    private let cache = NSCache<NSString, CGImage>()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 3
        q.qualityOfService = .userInitiated
        return q
    }()

    init() { cache.totalCostLimit = 120 << 20 }

    func cached(_ id: String) -> CGImage? { cache.object(forKey: id as NSString) }

    func get(_ id: String, _ url: URL) async -> CGImage? {
        if let c = cached(id) { return c }
        return await withCheckedContinuation { done in
            queue.addOperation { [self] in
                let file = Env.thumbs.appending(path: id + ".jpg")
                var image = Images.load(file, maxPixels: 720)
                if image == nil {
                    image = Images.load(url, maxPixels: 720)
                    if let image, let d = Images.jpeg(image) { try? d.write(to: file, options: .atomic) }
                }
                if let image { cache.setObject(image, forKey: id as NSString, cost: image.bytesPerRow * image.height) }
                done.resume(returning: image)
            }
        }
    }

    func forget(_ id: String) {
        cache.removeObject(forKey: id as NSString)
        try? FileManager.default.removeItem(at: Env.thumbs.appending(path: id + ".jpg"))
    }
}
