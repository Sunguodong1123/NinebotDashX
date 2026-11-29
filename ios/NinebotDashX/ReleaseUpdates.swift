import Foundation

struct ReleaseUpdates: Codable {
    let iosVersion: String
    let iosBuild: Int
    let tag: String
    static let repository = URL(string: "https://github.com/huajiaoshu520/NinebotDashX")!
    static let source = repository.appendingPathComponent("releases/latest/download/NinebotDashX-source.json")

    private struct Feed: Codable { let dashRelease: ReleaseUpdates }

    static func parse(_ data: Data) throws -> ReleaseUpdates {
        let release = try JSONDecoder().decode(Feed.self, from: data).dashRelease
        let components = release.iosVersion.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(components.count), components.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "0123456789".contains($0) } }),
              release.iosBuild > 0, release.tag == "v\(release.iosVersion)-build\(release.iosBuild)" else {
            throw URLError(.cannotParseResponse)
        }
        return release
    }

    static func check() async throws -> ReleaseUpdates {
        let request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parse(data)
    }

    func newer(than version: String, build: Int) -> Bool {
        let order = iosVersion.compare(version, options: .numeric)
        return order == .orderedDescending || (order == .orderedSame && iosBuild > build)
    }

    func shouldNotify(version: String, build: Int, dismissed: String?) -> Bool {
        tag != dismissed && newer(than:version,build:build)
    }
    func feedData() throws -> Data { try JSONEncoder().encode(Feed(dashRelease:self)) }

    var releasePage: URL { Self.repository.appendingPathComponent("releases/tag/" + tag) }
}
