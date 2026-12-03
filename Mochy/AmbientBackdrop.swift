import SwiftUI
import UIKit

struct AmbientBackdrop: View {
    let track: Track?
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var library: Library
    @State private var colors: [Float] = []

    var body: some View {
        ZStack {
            Color(hex: 0x252034)
            if !colors.isEmpty {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || phase != .active)) { frame in
                    let time = reduceMotion ? 0 : (frame.date.timeIntervalSinceReferenceDate * motion.rate).truncatingRemainder(dividingBy: 100)
                    Rectangle().fill(Shader(function: .init(library: .default, name: "mochyAmbient"),
                                            arguments: [.boundingRect, .float(time), .floatArray(colors)]))
                }
                .transition(.opacity)
            }
            LinearGradient(colors: [.black.opacity(0.16), .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
        }
        .task(id: track?.artwork?.absoluteString ?? track?.id) {
            guard let track else { return }
            let image: UIImage?
            if let file = track.filename.flatMap({ library.fileURL($0 + ".cover") }) {
                image = UIImage(contentsOfFile: file.path)
            } else if let url = track.artwork {
                image = await ArtworkLoader.image(for: url, pixels: 240)
            } else { image = nil }
            guard !Task.isCancelled else { return }
            withAnimation(motion.animate(.easeInOut(duration: 1.4))) {
                colors = image?.cgImage.map(Self.sample) ?? []
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private static func sample(_ image: CGImage) -> [Float] {
        var pixels = [UInt8](repeating: 0, count: 64)
        pixels.withUnsafeMutableBytes { data in
            guard let context = CGContext(data: data.baseAddress, width: 4, height: 4,
                                          bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        return stride(from: 0, to: pixels.count, by: 4).flatMap { index -> [Float] in
            let rgb = (0..<3).map { Float(pixels[index + $0]) / 255 }
            let luma = rgb[0] * 0.2126 + rgb[1] * 0.7152 + rgb[2] * 0.0722
            let gain: Float = min(1, 0.43 / max(0.1, luma))
            return rgb.map { max(0.06, $0 * gain) }
        }
    }
}
