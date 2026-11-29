import AVFoundation
import Foundation
import ImageIO
import UIKit

/// Accessed on a single decoder queue. The movie path extracts only the visible frame and never plays audio.
final class MotionWallpaperDecoder {
    private enum Source {
        case gif(CGImageSource, ends: [Double])
        case movie(AVAssetImageGenerator, start: Double, frameStep: Double)
    }
    private let source: Source
    let duration: Double
    private var lastGIFFrame: (index: Int, image: UIImage)?

    init(gif url: URL) throws {
        guard let gif = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(gif) > 1 else { throw WallpaperError.unreadable }
        var ends: [Double] = []
        var total = 0.0
        for i in 0..<CGImageSourceGetCount(gif) {
            let info = CGImageSourceCopyPropertiesAtIndex(gif, i, nil) as? [CFString: Any]
            let properties = info?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = properties?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
                ?? properties?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
            total += delay.isFinite && delay > 0 ? delay : 0.1
            ends.append(total)
        }
        source = .gif(gif, ends: ends)
        duration = total
    }

    init(movie url: URL) throws {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else { throw WallpaperError.unreadable }
        let range = track.timeRange
        let duration = range.duration.seconds
        guard duration.isFinite && duration > 0 && range.start.seconds.isFinite else { throw WallpaperError.unreadable }
        self.duration = duration
        let dimensions = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform).standardized
        let maximum = WallpaperRaster.maximumPixels(width: dimensions.width, height: dimensions.height)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximum, height: maximum)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let step = track.nominalFrameRate > 0 ? 1 / Double(track.nominalFrameRate) : 1 / 30
        source = .movie(generator, start: range.start.seconds, frameStep: step)
    }

    func frame(at elapsed: Double) throws -> UIImage {
        let t = max(0, elapsed).truncatingRemainder(dividingBy: duration)
        switch source {
        case let .gif(gif, ends):
            var low = 0, high = ends.count - 1
            while low < high {
                let mid = (low + high) / 2
                if t < ends[mid] { high = mid } else { low = mid + 1 }
            }
            if let lastGIFFrame, lastGIFFrame.index == low { return lastGIFFrame.image }
            let image = try WallpaperRaster.frame(gif, index: low)
            lastGIFFrame = (low, image)
            return image
        case let .movie(generator, start, step):
            let position = start + min(t, max(0, duration - min(duration, step / 2)))
            let time = CMTime(seconds: position, preferredTimescale: 60_000)
            return try WallpaperRaster.crop(generator.copyCGImage(at: time, actualTime: nil))
        }
    }
}

/// Sample the monotonic clock. Keep one job in flight so slow media never queues up behind the dashboard.
final class MotionWallpaperPlayer {
    private let queue = DispatchQueue(label: "dash.wallpaper.decode", qos: .userInitiated)
    private let url: URL
    private let started: TimeInterval
    private var decoder: MotionWallpaperDecoder? // worker queue only
    private var latest: UIImage                 // main queue only
    private var busy = false
    private var lastSlot = -1
    private var nextRetry: TimeInterval = 0

    init(url: URL, poster: UIImage, started: TimeInterval) {
        self.url = url
        self.latest = poster
        self.started = started
    }

    func image(at now: TimeInterval) -> UIImage {
        let elapsed = max(0, now - started)
        let slot = Int(elapsed * 15)
        guard !busy, slot != lastSlot, now >= nextRetry else { return latest }
        busy = true
        lastSlot = slot
        queue.async { [weak self] in
            guard let self else { return }
            let frame: UIImage? = autoreleasepool {
                do {
                    if self.decoder == nil {
                        self.decoder = try self.url.pathExtension == "gif"
                            ? MotionWallpaperDecoder(gif: self.url) : MotionWallpaperDecoder(movie: self.url)
                    }
                    return try self.decoder?.frame(at: elapsed)
                } catch { return nil }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                if let frame { self.latest = frame }
                else { self.nextRetry = ProcessInfo.processInfo.systemUptime + 0.5 }
            }
        }
        return latest
    }
}
