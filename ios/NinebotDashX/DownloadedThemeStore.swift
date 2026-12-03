import CryptoKit
import Foundation
import SwiftUI

struct DownloadedThemeEntry: Decodable, Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let platforms: [String]
    let sha256: String
    let schema: Int?
    var catalogVersion = 1

    var objectSchema: Int { schema ?? 1 }

    private enum CodingKeys: String, CodingKey { case id, title, subtitle, platforms, sha256, schema }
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
    let backgroundColor: Int
    let layers: [Layer]
    let vector: DownloadedVectorTheme?
    let attribution: Attribution?

    private enum CodingKeys: String, CodingKey { case schema, id, title, subtitle, background, layers, attribution }

    var hasNavigation: Bool { vector?.navigation ?? layers.contains { $0.kind == .navigation } }
    var isAnimated: Bool { layers.contains { $0.kind == .pulse } }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        schema = try fields.decode(Int.self, forKey: .schema)
        id = try fields.decode(String.self, forKey: .id)
        title = try fields.decode(String.self, forKey: .title)
        subtitle = try fields.decode(String.self, forKey: .subtitle)
        guard Self.validMetadata(id: id, title: title, subtitle: subtitle) else { throw ThemeStoreError.invalid }
        switch schema {
        case 1:
            attribution = try fields.decodeIfPresent(Attribution.self, forKey: .attribution)
            backgroundColor = try Self.color(fields.decode(String.self, forKey: .background))
            var rawLayers = try fields.nestedUnkeyedContainer(forKey: .layers)
            guard let count = rawLayers.count, (1...64).contains(count) else { throw ThemeStoreError.invalid }
            var layers: [Layer] = []
            while !rawLayers.isAtEnd { layers.append(try rawLayers.decode(Layer.self)) }
            guard layers.contains(where: { $0.kind == .value && $0.key == .speed }) else {
                throw ThemeStoreError.invalid
            }
            self.layers = layers
            vector = nil
        case 2, 3:
            attribution = try fields.decode(Attribution.self, forKey: .attribution)
            backgroundColor = 0
            layers = []
            vector = try DownloadedVectorTheme(from: decoder)
        default:
            throw ThemeStoreError.invalid
        }
        guard attribution?.isValid != false else { throw ThemeStoreError.invalid }
    }

    static func decode(_ bytes: Data) throws -> Self {
        try JSONDecoder().decode(Self.self, from: bytes)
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

enum ThemeStoreError: Error {
    case invalid, response, notFound, tooLarge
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

    private static let endpoint = URL(string: "https://raw.githubusercontent.com/huajiaoshu520/NinebotDashX/refs/heads/main/ios/NinebotDashX/NinebotThemes/store/")!
    private nonisolated static let maxIndexBytes = 64 * 1024
    private static let maxVectorBytes = 2 * 1024 * 1024
    private static let digestLength = 64
    private let directory: URL
    private let seed: URL?
    private let vectorSeed: URL?
    private let vectorV3Seed: URL?
    @Published private(set) var entries: [DownloadedThemeEntry] = []
    @Published private(set) var installed: [String: Installed] = [:]
    @Published private(set) var isRefreshing = false
    @Published private(set) var installingID: String?
    @Published private(set) var status: String?

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("DownloadedDashboardThemes", isDirectory: true),
         seed: URL? = Bundle.main.url(forResource: "v1", withExtension: nil),
         vectorSeed: URL? = Bundle.main.url(forResource: "v2", withExtension: nil),
         vectorV3Seed: URL? = Bundle.main.url(forResource: "v3", withExtension: nil)) {
        self.directory = directory
        self.seed = seed
        self.vectorSeed = vectorSeed
        self.vectorV3Seed = vectorV3Seed
        for (version, seedFolder) in [(3, vectorV3Seed), (2, vectorSeed), (1, seed)] {
            let locations = [Optional(Self.cachedIndex(directory, version: version)),
                             seedFolder?.appendingPathComponent("index.json")].compactMap { $0 }
            if let saved = locations.lazy.compactMap({ url -> [DownloadedThemeEntry]? in
                guard let data = try? Self.read(url) else { return nil }
                return try? Self.decodeCatalog(data, version: version)
            }).first {
                entries = saved
                break
            }
        }

        let objects = directory.appendingPathComponent("installed", isDirectory: true)
        let urls = (try? FileManager.default.contentsOfDirectory(at: objects,
                    includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var installed: [String: Installed] = [:]
        for url in urls where url.pathExtension == "json" {
            guard let archive = try? Self.read(url, maximum: Self.maxVectorBytes + Self.digestLength),
                  archive.count > Self.digestLength else { continue }
            let data = Data(archive.dropFirst(Self.digestLength))
            let digest = Self.digest(data)
            guard archive.prefix(Self.digestLength).elementsEqual(digest.utf8),
                  let bundle = try? DownloadedTheme.decode(data), data.count <= Self.maxObjectBytes(bundle.schema),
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
        do {
            try await fetchCatalog(version: 3)
            return
        } catch ThemeStoreError.notFound {
            // A local build can ship a v3 catalog ahead of the public store.
            if entries.contains(where: { $0.catalogVersion == 3 }) { return }
        }
        do {
            try await fetchCatalog(version: 2)
        } catch ThemeStoreError.notFound where !entries.contains(where: { $0.catalogVersion == 2 }) {
            try await fetchCatalog(version: 1)
        }
    }

    private func fetchCatalog(version: Int) async throws {
        // Keep a refresh from reusing the CDN's previous catalog response.
        let url = Self.catalogDirectory(version).appendingPathComponent("index.json")
            .appending(queryItems: [URLQueryItem(name: "refresh", value: UUID().uuidString)])
        let data = try await Self.fetch(url, maximum: Self.maxIndexBytes)
        let updated = try Self.decodeCatalog(data, version: version)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: Self.cachedIndex(directory, version: version), options: .atomic)
        entries = updated
    }

    private static func catalogDirectory(_ version: Int) -> URL {
        endpoint.appendingPathComponent("v\(version)", isDirectory: true)
    }

    private static func cachedIndex(_ directory: URL, version: Int) -> URL {
        directory.appendingPathComponent(version == 1 ? "index.json" : "index-v\(version).json")
    }

    private static func maxObjectBytes(_ schema: Int) -> Int {
        schema >= 2 ? maxVectorBytes : maxIndexBytes
    }

    private func installArchive(_ entry: DownloadedThemeEntry) async throws {
        let path = "objects/\(entry.sha256).json"
        let maximum = Self.maxObjectBytes(entry.objectSchema)
        let seeds = [(3, vectorV3Seed), (2, vectorSeed), (1, seed)]
            .filter { $0.0 >= entry.objectSchema }.compactMap { $0.1 }
        let data: Data
        if let bundled = seeds.lazy.compactMap({ folder -> Data? in
            guard let data = try? Self.read(folder.appendingPathComponent(path), maximum: maximum),
                  Self.digest(data) == entry.sha256 else { return nil }
            return data
        }).first {
            data = bundled
        } else {
            let url = Self.catalogDirectory(entry.catalogVersion).appendingPathComponent(path)
            data = try await Self.fetch(url, maximum: maximum)
        }
        guard Self.digest(data) == entry.sha256 else { throw ThemeStoreError.invalid }
        let bundle = try DownloadedTheme.decode(data)
        guard bundle.schema == entry.objectSchema, bundle.id == entry.id,
              bundle.title == entry.title, bundle.subtitle == entry.subtitle else {
            throw ThemeStoreError.invalid
        }
        let archiveURL = archiveURL(for: bundle.id)
        try FileManager.default.createDirectory(at: archiveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var archive = Data(entry.sha256.utf8)
        archive.append(data)
        try archive.write(to: archiveURL, options: .atomic)
        installed[bundle.id] = Installed(bundle: bundle, sha256: entry.sha256)
    }

    private static func decodeCatalog(_ bytes: Data, version: Int) throws -> [DownloadedThemeEntry] {
        let catalog = try JSONDecoder().decode(Catalog.self, from: bytes)
        var ids = Set<String>()
        guard catalog.schema == version, catalog.themes.count <= 256,
              catalog.themes.allSatisfy({
                  DownloadedTheme.validMetadata(id: $0.id, title: $0.title, subtitle: $0.subtitle)
                      && $0.sha256.utf8.count == 64 && DownloadedTheme.isHex($0.sha256.utf8, caseSensitive: true)
                      && ($0.schema.map { $0 >= 2 && $0 <= version } ?? true)
                      && !$0.platforms.isEmpty && Set($0.platforms).count == $0.platforms.count
                      && $0.platforms.allSatisfy { $0 == "ios" || $0 == "android" }
                      && ids.insert($0.id).inserted
              }) else { throw ThemeStoreError.invalid }
        return catalog.themes.filter { $0.platforms.contains("ios") }.map { entry in
            var entry = entry
            entry.catalogVersion = version
            return entry
        }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func read(_ url: URL, maximum: Int = maxIndexBytes) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: maximum + 1), data.count <= maximum else {
            throw ThemeStoreError.tooLarge
        }
        return data
    }

    private nonisolated static func fetch(_ url: URL, maximum: Int) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == url else { throw ThemeStoreError.response }
        if http.statusCode == 404 { throw ThemeStoreError.notFound }
        guard http.statusCode == 200, http.expectedContentLength <= maximum else { throw ThemeStoreError.response }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximum else { throw ThemeStoreError.tooLarge }
            data.append(byte)
        }
        return data
    }
}
