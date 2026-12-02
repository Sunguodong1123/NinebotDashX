import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum ThemeWallpaperSlot: Hashable {
    case normal, nos
}

struct ThemeWallpaperTarget: Identifiable, Hashable {
    enum Theme: Hashable {
        case builtIn(DashboardTheme)
        case downloaded(String)
    }

    let theme: Theme
    let slot: ThemeWallpaperSlot
    var id: Self { self }
    var fileStem: String {
        switch theme {
        case .builtIn(let theme): return theme.rawValue
        case .downloaded(let id): return "downloaded-" + id
        }
    }
}

enum WallpaperError: LocalizedError {
    case unreadable
    var errorDescription: String? { "无法解码所选壁纸，请选择有效的图片或视频。" }
}

/// A staging directory owned by this import, including when it is cancelled or superseded.
final class WallpaperImport {
    let directory: URL
    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("wall-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }
    deinit { try? FileManager.default.removeItem(at: directory) }

    static func prepare(file: URL, movie: Bool) throws -> WallpaperImport {
        let item = try WallpaperImport()
        let poster: UIImage
        if movie {
            let url = item.directory.appendingPathComponent("video.mov")
            try FileManager.default.copyItem(at: file, to: url)
            poster = try MotionWallpaperDecoder(movie: url).frame(at: 0)
        } else {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
                throw WallpaperError.unreadable
            }
            if CGImageSourceGetType(source) as String? == UTType.gif.identifier && CGImageSourceGetCount(source) > 1 {
                try FileManager.default.copyItem(at: file, to: item.directory.appendingPathComponent("animated.gif"))
            }
            poster = try WallpaperRaster.frame(source, index: 0)
        }
        guard let jpeg = poster.jpegData(compressionQuality: 0.92) else { throw WallpaperError.unreadable }
        try jpeg.write(to: item.directory.appendingPathComponent("poster.jpg"))
        return item
    }
}

enum WallpaperRaster {
    static let size = CGSize(width: DashboardRenderer.width, height: DashboardRenderer.height)

    static func maximumPixels(width: CGFloat, height: CGFloat) -> Int {
        guard width > 0, height > 0 else { return 848 }
        let scale = max(size.width / width, size.height / height)
        return Int(min(4096, ceil(max(width, height) * min(1, scale))))
    }
    static func frame(_ source: CGImageSource, index: Int) throws -> UIImage {
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else {
            throw WallpaperError.unreadable
        }
        let rotated = (5...8).contains(info[kCGImagePropertyOrientation] as? Int ?? 1)
        let maximum = maximumPixels(width: CGFloat(rotated ? height : width), height: CGFloat(rotated ? width : height))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maximum
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            throw WallpaperError.unreadable
        }
        return crop(thumb)
    }
    static func crop(_ cg: CGImage) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        fmt.preferredRange = .standard
        let image = UIImage(cgImage: cg)
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let w = image.size.width * scale, h = image.size.height * scale
        return UIGraphicsImageRenderer(size: size, format: fmt).image { frame in
            frame.cgContext.setFillColor(UIColor.black.cgColor)
            frame.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }
}

/// Main-actor owned in the dashboard. Keep the normal player's timeline while NOS temporarily replaces it.
final class ThemeWallpaperStore {
    private struct Entry {
        let poster: UIImage
        let motion: URL?
    }
    private struct Playback {
        let target: ThemeWallpaperTarget
        let onset: TimeInterval?
        let player: MotionWallpaperPlayer
    }
    private let directory: URL
    private var entries: [ThemeWallpaperTarget: Entry] = [:]
    private var loaded: Set<ThemeWallpaperTarget> = []
    private var playback: [ThemeWallpaperSlot: Playback] = [:]

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ThemeWallpapers", isDirectory: true)) { self.directory = directory }

    private func folder(for slot: ThemeWallpaperSlot) -> URL {
        slot == .nos ? directory.appendingPathComponent("NOS", isDirectory: true) : directory
    }
    private func package(_ target: ThemeWallpaperTarget) -> URL {
        folder(for: target.slot).appendingPathComponent(target.fileStem + ".wall", isDirectory: true)
    }
    private func legacy(_ target: ThemeWallpaperTarget) -> URL {
        folder(for: target.slot).appendingPathComponent(target.fileStem + ".jpg")
    }
    private func entry(for target: ThemeWallpaperTarget) -> Entry? {
        if loaded.insert(target).inserted {
            let folder = package(target)
            let packaged = FileManager.default.fileExists(atPath: folder.path)
            let url = packaged ? folder.appendingPathComponent("poster.jpg") : legacy(target)
            if let image = UIImage(contentsOfFile: url.path) {
                let motion = ["animated.gif", "video.mov"].map { folder.appendingPathComponent($0) }
                    .first { FileManager.default.fileExists(atPath: $0.path) }
                entries[target] = Entry(poster: image.preparingForDisplay() ?? image, motion: motion)
            }
        }
        return entries[target]
    }
    func image(for target: ThemeWallpaperTarget) -> UIImage? { entry(for: target)?.poster }
    func isAnimated(_ target: ThemeWallpaperTarget) -> Bool { entry(for: target)?.motion != nil }

    func frame(for theme: ThemeWallpaperTarget.Theme, at uptime: TimeInterval,
               nosReleaseStartedAt: TimeInterval? = nil) -> UIImage? {
        if let onset = nosReleaseStartedAt, onset <= uptime,
           let image = frame(for: ThemeWallpaperTarget(theme: theme, slot: .nos), at: uptime, onset: onset) {
            return image
        }
        playback[.nos] = nil
        return frame(for: ThemeWallpaperTarget(theme: theme, slot: .normal), at: uptime, onset: nil)
    }

    private func frame(for target: ThemeWallpaperTarget, at uptime: TimeInterval,
                       onset: TimeInterval?) -> UIImage? {
        let entry = entry(for: target)
        guard let entry, let url = entry.motion else {
            playback[target.slot] = nil
            return entry?.poster
        }
        if let active = playback[target.slot], active.target == target, active.onset == onset {
            return active.player.image(at: uptime)
        }
        let player = MotionWallpaperPlayer(url: url, poster: entry.poster, started: onset ?? uptime)
        playback[target.slot] = Playback(target: target, onset: onset, player: player)
        return player.image(at: uptime)
    }

    func save(_ item: WallpaperImport, for target: ThemeWallpaperTarget) throws {
        let fs = FileManager.default
        let destination = package(target)
        try fs.createDirectory(at: folder(for: target.slot), withIntermediateDirectories: true)
        if fs.fileExists(atPath: destination.path) {
            _ = try fs.replaceItemAt(destination, withItemAt: item.directory)
        } else {
            try fs.moveItem(at: item.directory, to: destination)
        }
        invalidate(target)
        try? fs.removeItem(at: legacy(target))
    }
    func reset(_ target: ThemeWallpaperTarget) throws {
        for url in [legacy(target), package(target)] {
            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile { }
        }
        invalidate(target)
    }
    private func invalidate(_ target: ThemeWallpaperTarget) {
        entries.removeValue(forKey: target)
        loaded.remove(target)
        if playback[target.slot]?.target == target { playback[target.slot] = nil }
    }
}

/// Only the visible resource wallpaper owns a decoder. Personal wallpaper takes priority.
final class DownloadedWallpaper {
    private var url: URL?
    private var player: MotionWallpaperPlayer?
    static func verify(_ data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.gif.identifier,
              (2...120).contains(CGImageSourceGetCount(source)),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              (1...1600).contains(w), (1...1200).contains(h),
              w * h * CGImageSourceGetCount(source) <= 48_000_000 else { throw WallpaperError.unreadable }
        _ = try WallpaperRaster.frame(source, index: 0)
    }
    func frame(_ next: URL?, at uptime: TimeInterval) -> UIImage? {
        if next != url {
            url = next
            player = nil
            if let next, let source = CGImageSourceCreateWithURL(next as CFURL, nil),
               let poster = try? WallpaperRaster.frame(source, index: 0) {
                player = MotionWallpaperPlayer(url: next, poster: poster, started: uptime)
            }
        }
        return player?.image(at: uptime)
    }
}
