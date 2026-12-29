#if os(macOS)
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import SimDeckCore
import UniformTypeIdentifiers

/// Turns a saved screen recording into an animated GIF next to it.
enum RecordingGIFExporter {
    /// About 10 frames a second, at most 600 points wide, looping forever.
    static let framesPerSecond: Double = 10
    static let maxWidth: CGFloat = 600
    /// Long clips get fewer frames a second so the GIF stays a reasonable size.
    static let maxFrames = 900

    /// Writes `<video name>.gif` beside the video and returns its location.
    /// Not tied to the main actor, so the work happens off the main thread.
    static func makeGIF(from videoURL: URL) async throws -> URL {
        let gifURL = videoURL.deletingPathExtension().appendingPathExtension("gif")
        let asset = AVURLAsset(url: videoURL)
        let duration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else {
            throw CommandError.invalidInput("The recording is empty, so there's nothing to turn into a GIF.")
        }

        let interval = max(1 / framesPerSecond, seconds / Double(maxFrames))
        let frameCount = max(1, Int(seconds / interval))

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        // Fits inside this box with the aspect ratio kept, so the width ends up at most 600.
        generator.maximumSize = CGSize(width: maxWidth, height: 100_000)
        let tolerance = CMTime(seconds: interval / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        guard let destination = CGImageDestinationCreateWithURL(
            gifURL as CFURL, UTType.gif.identifier as CFString, frameCount, nil)
        else {
            throw CommandError.invalidInput("Couldn't create the GIF file in \(gifURL.deletingLastPathComponent().path).")
        }
        let fileProperties: [String: Any] = [
            kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0],
        ]
        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)
        let frameProperties: [String: Any] = [
            kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: interval],
        ]

        // The file must get exactly `frameCount` frames, so a frame that can't be read
        // (such as right at the end) repeats the one before it.
        var previous: CGImage?
        var missingAtStart = 0
        for index in 0..<frameCount {
            try Task.checkCancellation()
            let time = CMTime(seconds: Double(index) * interval, preferredTimescale: 600)
            let image: CGImage
            if let frame = try? await generator.image(at: time) {
                image = frame.image
            } else if let previous {
                image = previous
            } else {
                missingAtStart += 1
                continue
            }
            if previous == nil {
                for _ in 0..<missingAtStart {
                    CGImageDestinationAddImage(destination, image, frameProperties as CFDictionary)
                }
            }
            CGImageDestinationAddImage(destination, image, frameProperties as CFDictionary)
            previous = image
        }
        guard previous != nil else {
            throw CommandError.invalidOutput("Couldn't read any frames from the recording.")
        }
        guard CGImageDestinationFinalize(destination) else {
            throw CommandError.invalidOutput("Couldn't finish writing the GIF.")
        }
        return gifURL
    }
}
#endif
