import ImageIO
import SwiftUI
import UIKit

@MainActor
enum ArtworkLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 8
        return URLSession(configuration: configuration)
    }()

    static func image(for original: URL, pixels: Int) async -> UIImage? {
        let key = "\(pixels)|\(original.absoluteString)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        var urls = ArtworkRenditions.candidates(original, pixels: pixels)
        if urls.count > 1, original.host == "i.ytimg.com", pixels >= 900 {
            let medium = ArtworkRenditions.candidates(original, pixels: 544)[0]
            if !urls.contains(medium) { urls.insert(medium, at: 1) }
        }
        for url in urls where !Task.isCancelled {
            guard let (data, response) = try? await session.data(from: url),
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  http.mimeType?.hasPrefix("image/") == true, data.count <= 16 * 1024 * 1024 else { continue }
            let decoded = await Task.detached(priority: .utility) {
                guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil as CGImage? }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: pixels,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            guard !Task.isCancelled else { return nil }
            guard let decoded else { continue }
            // YouTube occasionally answers a missing large thumbnail with a tiny placeholder.
            if url != original, url.host == "i.ytimg.com", decoded.width <= 120 { continue }
            let image = UIImage(cgImage: decoded)
            cache.setObject(image, forKey: key, cost: decoded.bytesPerRow * decoded.height)
            return image
        }
        return nil
    }
}

struct RemoteArtwork<Placeholder: View>: View {
    let url: URL?
    var pixels: Int
    @ViewBuilder let placeholder: () -> Placeholder
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: UIImage?
    @State private var loadedURL: URL?

    var body: some View {
        ZStack {
            if let loaded, loadedURL == url {
                Image(uiImage: loaded).resizable().interpolation(.high).scaledToFill()
                    .transition(.opacity)
            } else { placeholder().transition(.opacity) }
        }
        .task(id: "\(pixels)|\(url?.absoluteString ?? "")") {
            guard let url, let image = await ArtworkLoader.image(for: url, pixels: pixels), !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                loadedURL = url
                loaded = image
            }
        }
    }
}
