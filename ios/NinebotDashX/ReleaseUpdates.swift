import Foundation

struct ReleaseUpdates: Decodable {
    let iosVersion: String
    let iosBuild: Int
    let tag: String
    static let repository = URL(string: "https://github.com/huajiaoshu520/NinebotDashX")!
    static let source = repository.appendingPathComponent("releases/latest/download/NinebotDashX-source.json")

    private struct Feed: Decodable { let dashRelease: ReleaseUpdates }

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

    var package: URL {
        Self.repository.appendingPathComponent("releases/download/\(tag)/NinebotDashX-\(iosVersion)-build\(iosBuild)-unsigned.ipa")
    }
    static func sideStore(_ action: String, url: URL) -> URL {
        var parts = URLComponents()
        parts.scheme = "sidestore"
        parts.host = action
        parts.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        return parts.url!
    }
}
