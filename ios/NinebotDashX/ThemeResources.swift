import CryptoKit
import Foundation

struct ThemeStyle: Decodable {
    struct Slot: Decodable {
        let dx: Int?
        let dy: Int?
        let color: String?
    }
    var slots: [String: Slot]?
    var needleGlow: Int?
    var wallpaperGIF: String?
}

struct ThemeResources: Decodable {
    let schema: Int
    let revision: Int
    let themes: [String: ThemeStyle]
    static let ids = Set(["sport","trackpro","daylight","bmwSport","hyperdrive","firefly","blade","kinetik","virtualCockpit","navHUD","warpTunnel"])
    static let empty = Self(schema: 1, revision: 0, themes: [:])
    static let base = URL(string: "https://raw.githubusercontent.com/huajiaoshu520/NinebotDashX/main/theme-resources/v1/")!

    static func parse(_ data: Data) throws -> Self {
        let pack = try JSONDecoder().decode(Self.self, from: data)
        guard pack.schema == 1, (1...Int(Int32.max)).contains(pack.revision),
              Set(pack.themes.keys).isSubset(of: ids) else { throw URLError(.cannotParseResponse) }
        for style in pack.themes.values {
            guard (0...24).contains(style.needleGlow ?? 8), (style.slots?.count ?? 0) <= 256 else { throw URLError(.cannotParseResponse) }
            if let hash = style.wallpaperGIF, hash.count != 64 || !hash.allSatisfy({ "0123456789abcdef".contains($0) }) {
                throw URLError(.cannotParseResponse)
            }
            for (key, slot) in style.slots ?? [:] {
                let xy = key.split(separator: ",", omittingEmptySubsequences: false)
                guard xy.count == 2, let x = Int(xy[0]), let y = Int(xy[1]), key == "\(x),\(y)",
                      (-848...848).contains(x), (-480...480).contains(y),
                      (-848...848).contains(slot.dx ?? 0), (-480...480).contains(slot.dy ?? 0) else { throw URLError(.cannotParseResponse) }
                if let color = slot.color, color.count != 6 || !color.allSatisfy({ "0123456789abcdefABCDEF".contains($0) }) {
                    throw URLError(.cannotParseResponse)
                }
            }
        }
        return pack
    }
}

/// Publish the index only after every referenced image is on disk and verified.
actor ThemeResourceStore {
    typealias Fetch = (URL, Int) async throws -> Data
    nonisolated let directory: URL
    private let verifyImage: (Data) throws -> Void
    private var active = ThemeResources.empty
    private var restored = false

    init(directory: URL, verifyImage: @escaping (Data) throws -> Void) {
        self.directory = directory
        self.verifyImage = verifyImage
    }
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    private static func load(_ dir: URL, verify: (Data) throws -> Void) throws -> ThemeResources {
        let pack = try ThemeResources.parse(Data(contentsOf: dir.appendingPathComponent("index.json")))
        for hash in Set(pack.themes.values.compactMap(\.wallpaperGIF)) {
            let data = try Data(contentsOf: dir.appendingPathComponent(hash + ".gif"))
            guard digest(data) == hash else { throw URLError(.cannotDecodeContentData) }
            try verify(data)
        }
        return pack
    }
    func installed() -> ThemeResources {
        if !restored {
            active = (try? Self.load(directory, verify: verifyImage)) ?? .empty
            restored = true
        }
        return active
    }
    func update(fetch: Fetch = ThemeResourceStore.download) async throws -> ThemeResources {
        _ = installed()
        let data = try await fetch(ThemeResources.base.appendingPathComponent("index.json"), 128 * 1024)
        let pack = try ThemeResources.parse(data)
        guard pack.revision > active.revision else { return active }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for hash in Set(pack.themes.values.compactMap(\.wallpaperGIF)) {
            let name = hash + ".gif"
            let target = directory.appendingPathComponent(name)
            if let cached = try? Data(contentsOf: target), Self.digest(cached) == hash {
                try verifyImage(cached)
                continue
            }
            let blob = try await fetch(ThemeResources.base.appendingPathComponent(name), 4 * 1024 * 1024)
            guard Self.digest(blob) == hash else { throw URLError(.cannotDecodeContentData) }
            try verifyImage(blob)
            try blob.write(to: target, options: .atomic)
        }
        if pack.revision > active.revision {
            try data.write(to: directory.appendingPathComponent("index.json"), options: .atomic)
            active = pack
        }
        return active
    }
    static func download(_ url: URL, _ limit: Int) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (file, response) = try await URLSession.shared.download(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= limit else {
            throw URLError(.badServerResponse)
        }
        return try Data(contentsOf: file)
    }
}
