import Foundation
import CryptoKit

let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: dir) }
let image = Data("fixture".utf8)
let hash = SHA256.hash(data: image).map { String(format: "%02x", $0) }.joined()
let store = ThemeResourceStore(directory: dir) { data in
    guard data == image else { throw URLError(.cannotDecodeContentData) }
}
func index(_ revision: Int, _ resource: String) -> Data {
    Data(#"{"schema":1,"revision":\#(revision),"themes":{"sport":{"slots":{"51,147":{"dx":4,"dy":-1,"color":"FFFFFF"}},"wallpaperGIF":"\#(resource)"}}}"#.utf8)
}
let baseline = try ThemeResources.parse(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
precondition(baseline.themes.count == 9)
let initial = try await store.update { url, _ in url.lastPathComponent == "index.json" ? index(1, hash) : image }
precondition(initial.themes["sport"]?.slots?["51,147"]?.dx == 4)
let next = try await store.update { url, _ in
    precondition(url.lastPathComponent == "index.json", "An unchanged GIF was downloaded again")
    return index(2, hash)
}
precondition(next.revision == 2)
do {
    _ = try await store.update { url, _ in url.lastPathComponent == "index.json" ? index(3, String(repeating:"0",count:64)) : image }
    fatalError("Accepted wrong image hash")
} catch {}
let restored = await ThemeResourceStore(directory: dir, verifyImage: { _ in }).installed()
let active = await store.installed()
precondition(restored.revision == 2 && active.revision == 2)
let stale = try await store.update { _,_ in index(1,hash) }
precondition(stale.revision == 2)
precondition((try? ThemeResources.parse(index(3,"../bad"))) == nil)
print("PASS nine themes, apply, media reuse, atomic rollback, offline restore and downgrade rejection")

