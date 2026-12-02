import CryptoKit
import Foundation
import SwiftUI

struct DownloadedThemeEntry: Decodable, Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let platforms: [String]
    let sha256: String
}

struct DownloadedTheme: Decodable, Sendable {
    struct Layer: Decodable, Sendable {
        enum Kind: String, Decodable, Sendable {
            case rect, ellipse, arc, pulse, text, value, tires, nos, navigation
        }

        enum Key: String, Decodable, Sendable {
            case speed, speedUnit, power, duration, distance, battery
            case maxSpeed, averageSpeed, range, voltage, heading
        }

        enum Alignment: String, Decodable, Sendable {
            case left, center, right
        }

        private enum CodingKeys: String, CodingKey {
            case kind, rect, color, key, size, opacity, stroke, start, sweep, period, align, text
        }

        let kind: Kind
        let frame: CGRect
        let color: Int
        let key: Key?
        let size: Double
        let opacity: Double
        let stroke: Double
        let start: Double
        let sweep: Double
        let period: Double
        let align: Alignment
        let text: String?

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            kind = try fields.decode(Kind.self, forKey: .kind)
            let rect = try fields.decode([Double].self, forKey: .rect)
            guard rect.count == 4, rect.allSatisfy(\.isFinite),
                  rect[0] >= 0, rect[1] >= 0, rect[2] > 0, rect[3] > 0,
                  rect[0] + rect[2] <= 848, rect[1] + rect[3] <= 480 else {
                throw ThemeStoreError.invalid
            }
            frame = CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3])
            color = try DownloadedTheme.color(fields.decode(String.self, forKey: .color))
            key = try Self.optional(Key.self, .key, fields)
            size = try Self.optional(Double.self, .size, fields) ?? 20
            opacity = try Self.optional(Double.self, .opacity, fields) ?? 1
            stroke = try Self.optional(Double.self, .stroke, fields) ?? 4
            start = try Self.optional(Double.self, .start, fields) ?? 135
            sweep = try Self.optional(Double.self, .sweep, fields) ?? 270
            period = try Self.optional(Double.self, .period, fields) ?? 1.6
            align = try Self.optional(Alignment.self, .align, fields) ?? .center
            text = try Self.optional(String.self, .text, fields)
            guard (8...160).contains(size), (0...1).contains(opacity), (1...32).contains(stroke),
                  (-360...360).contains(start), (1...360).contains(sweep), (0.75...8).contains(period),
                  (text?.unicodeScalars.count ?? 0) <= 80,
                  kind != .text || text != nil,
                  kind != .value || key != nil,
                  kind != .arc || key == nil || key == .speed || key == .battery,
                  kind == .value || kind == .arc || key == nil else {
                throw ThemeStoreError.invalid
            }
        }

        private static func optional<T: Decodable>(_ type: T.Type, _ key: CodingKeys,
                                                     _ fields: KeyedDecodingContainer<CodingKeys>) throws -> T? {
            try fields.contains(key) ? fields.decode(type, forKey: key) : nil
        }
    }

    struct Attribution: Decodable, Sendable {
        let author: String
        let authorUrl: String
        let sourceUrl: String
        let modified: String

        var isValid: Bool {
            guard (1...120).contains(author.unicodeScalars.count),
                  !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  author.rangeOfCharacter(from: .controlCharacters) == nil,
                  modified.utf8.count == 10,
                  modified.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else { return false }
            let parts = modified.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, parts[0] >= 1 else { return false }
            let calendar = Calendar(identifier: .gregorian)
            let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
            guard let date = calendar.date(from: components) else { return false }
            let normalized = calendar.dateComponents([.year, .month, .day], from: date)
            return normalized.year == components.year && normalized.month == components.month
                && normalized.day == components.day
                && [authorUrl, sourceUrl].allSatisfy(Self.isGitHubURL)
        }

        private static func isGitHubURL(_ raw: String) -> Bool {
            let disallowed = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
            guard (1...300).contains(raw.unicodeScalars.count),
                  raw.rangeOfCharacter(from: disallowed) == nil,
                  let parts = URLComponents(string: raw), parts.scheme == "https", parts.host?.lowercased() == "github.com",
                  parts.port == nil, parts.user == nil, parts.password == nil, parts.url != nil else { return false }
            return true
        }
    }

    let schema: Int
    let id: String
    let title: String
    let subtitle: String
    private let background: String
    let layers: [Layer]
    let attribution: Attribution?

    var backgroundColor: Int { Int(background.dropFirst(), radix: 16) ?? 0 }
    var hasNavigation: Bool { layers.contains { $0.kind == .navigation } }
    var isAnimated: Bool { layers.contains { $0.kind == .pulse } }

    static func decode(_ bytes: Data) throws -> Self {
        let bundle = try JSONDecoder().decode(Self.self, from: bytes)
        guard bundle.schema == 1, validMetadata(id: bundle.id, title: bundle.title, subtitle: bundle.subtitle),
              (1...64).contains(bundle.layers.count), bundle.attribution?.isValid != false,
              bundle.layers.contains(where: { $0.kind == .value && $0.key == .speed }) else {
            throw ThemeStoreError.invalid
        }
        _ = try color(bundle.background)
        return bundle
    }

    static func validMetadata(id: String, title: String, subtitle: String) -> Bool {
        let chars = id.utf8
        return (1...48).contains(chars.count) && chars.first.map { (97...122).contains($0) } == true
            && chars.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
            && (1...40).contains(title.unicodeScalars.count) && subtitle.unicodeScalars.count <= 100
    }

    static func isHex(_ bytes: some Collection<UInt8>, caseSensitive: Bool) -> Bool {
        bytes.allSatisfy { (48...57).contains($0) || (97...102).contains($0) || (!caseSensitive && (65...70).contains($0)) }
    }

    private static func color(_ rgb: String) throws -> Int {
        let bytes = rgb.utf8
        guard bytes.count == 7, bytes.first == 35, isHex(bytes.dropFirst(), caseSensitive: false),
              let value = Int(rgb.dropFirst(), radix: 16) else { throw ThemeStoreError.invalid }
        return value
    }
}

private enum ThemeStoreError: Error {
    case invalid, response, tooLarge
}

@MainActor
final class DownloadedThemeStore: ObservableObject {
    struct Installed: Identifiable, Sendable {
        let bundle: DownloadedTheme
        let sha256: String
        var id: String { bundle.id }
    }

    private struct Catalog: Decodable {
        let schema: Int
        let themes: [DownloadedThemeEntry]
    }

    private static let endpoint = URL(string: "https://raw.githubusercontent.com/huajiaoshu520/NinebotDashX/main/ios/NinebotDashX/NinebotThemes/store/v1/index.json")!
    private nonisolated static let maxBytes = 64 * 1024
    private static let digestLength = 64
    private let directory: URL
    private let seed: URL?
    @Published private(set) var entries: [DownloadedThemeEntry] = []
    @Published private(set) var installed: [String: Installed] = [:]
    @Published private(set) var isRefreshing = false
    @Published private(set) var installingID: String?
    @Published private(set) var status: String?

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("DownloadedDashboardThemes", isDirectory: true),
         seed: URL? = Bundle.main.url(forResource: "v1", withExtension: nil)) {
        self.directory = directory
        self.seed = seed
        if let saved = try? Self.read(directory.appendingPathComponent("index.json")),
           let entries = try? Self.decodeCatalog(saved) {
            self.entries = entries
        } else if let seed, let data = try? Self.read(seed.appendingPathComponent("index.json")),
                  let entries = try? Self.decodeCatalog(data) {
            self.entries = entries
        }

        let objects = directory.appendingPathComponent("installed", isDirectory: true)
        let urls = (try? FileManager.default.contentsOfDirectory(at: objects,
                    includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var installed: [String: Installed] = [:]
        for url in urls where url.pathExtension == "json" {
            guard let archive = try? Self.read(url, maximum: Self.maxBytes + Self.digestLength),
                  archive.count > Self.digestLength else { continue }
            let data = Data(archive.dropFirst(Self.digestLength))
            let digest = Self.digest(data)
            guard archive.prefix(Self.digestLength).elementsEqual(digest.utf8),
                  let bundle = try? DownloadedTheme.decode(data),
                  url.deletingPathExtension().lastPathComponent == bundle.id else { continue }
            installed[bundle.id] = Installed(bundle: bundle, sha256: digest)
        }
        self.installed = installed
    }

    func refresh() async {
        guard !isRefreshing, installingID == nil else { return }
        status = nil
        do {
            try await refreshCatalog()
        } catch {
            if !Task.isCancelled { status = "主题目录更新失败，可重试或使用现有主题。" }
        }
    }

    @discardableResult
    func install(_ entry: DownloadedThemeEntry) async -> Bool {
        guard installingID == nil else { return false }
        installingID = entry.id
        status = nil
        defer { installingID = nil }

        do {
            try await installArchive(entry)
            return true
        } catch {
            if !Task.isCancelled { status = "无法下载「\(entry.title)」，请重试。" }
            return false
        }
    }

    func update(_ id: String) async -> Bool {
        guard installingID == nil, !isRefreshing, let current = installed[id] else { return false }
        installingID = id
        status = nil
        defer { installingID = nil }

        do {
            try await refreshCatalog()
            guard let entry = entries.first(where: { $0.id == id }) else {
                status = "「\(current.bundle.title)」已从主题目录下架。"
                return false
            }
            guard current.sha256 != entry.sha256 else {
                status = "「\(current.bundle.title)」已是最新版。"
                return false
            }
            try await installArchive(entry)
            status = "已更新「\(entry.title)」。"
            return true
        } catch {
            if !Task.isCancelled { status = "无法更新「\(current.bundle.title)」，请重试。" }
            return false
        }
    }

    func delete(_ id: String) -> Bool {
        guard installingID == nil, let current = installed[id] else { return false }
        do {
            try FileManager.default.removeItem(at: archiveURL(for: id))
        } catch CocoaError.fileNoSuchFile {
            // The archive is already gone. Clear the in-memory install too.
        } catch {
            status = "无法删除「\(current.bundle.title)」，请重试。"
            return false
        }
        installed.removeValue(forKey: id)
        status = "已删除「\(current.bundle.title)」。"
        return true
    }

    private func archiveURL(for id: String) -> URL {
        directory.appendingPathComponent("installed", isDirectory: true).appendingPathComponent("\(id).json")
    }

    private func refreshCatalog() async throws {
        isRefreshing = true
        defer { isRefreshing = false }
        let data = try await Self.fetch(Self.endpoint)
        let updated = try Self.decodeCatalog(data)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("index.json"), options: .atomic)
        entries = updated
    }

    private func installArchive(_ entry: DownloadedThemeEntry) async throws {
        let path = "objects/\(entry.sha256).json"
        let data: Data
        if let seed, let bundled = try? Self.read(seed.appendingPathComponent(path)),
           Self.digest(bundled) == entry.sha256 {
            data = bundled
        } else {
            data = try await Self.fetch(Self.endpoint.deletingLastPathComponent().appendingPathComponent(path))
        }
        guard Self.digest(data) == entry.sha256 else { throw ThemeStoreError.invalid }
        let bundle = try DownloadedTheme.decode(data)
        guard bundle.id == entry.id, bundle.title == entry.title, bundle.subtitle == entry.subtitle else {
            throw ThemeStoreError.invalid
        }
        let archiveURL = archiveURL(for: bundle.id)
        try FileManager.default.createDirectory(at: archiveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var archive = Data(entry.sha256.utf8)
        archive.append(data)
        try archive.write(to: archiveURL, options: .atomic)
        installed[bundle.id] = Installed(bundle: bundle, sha256: entry.sha256)
    }

    private static func decodeCatalog(_ bytes: Data) throws -> [DownloadedThemeEntry] {
        let catalog = try JSONDecoder().decode(Catalog.self, from: bytes)
        var ids = Set<String>()
        guard catalog.schema == 1, catalog.themes.count <= 256,
              catalog.themes.allSatisfy({
                  DownloadedTheme.validMetadata(id: $0.id, title: $0.title, subtitle: $0.subtitle)
                      && $0.sha256.utf8.count == 64 && DownloadedTheme.isHex($0.sha256.utf8, caseSensitive: true)
                      && !$0.platforms.isEmpty && Set($0.platforms).count == $0.platforms.count
                      && $0.platforms.allSatisfy { $0 == "ios" || $0 == "android" }
                      && ids.insert($0.id).inserted
              }) else { throw ThemeStoreError.invalid }
        return catalog.themes.filter { $0.platforms.contains("ios") }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func read(_ url: URL, maximum: Int = maxBytes) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: maximum + 1), data.count <= maximum else {
            throw ThemeStoreError.tooLarge
        }
        return data
    }

    private nonisolated static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
              http.expectedContentLength <= maxBytes else { throw ThemeStoreError.response }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maxBytes else { throw ThemeStoreError.tooLarge }
            data.append(byte)
        }
        return data
    }
}
