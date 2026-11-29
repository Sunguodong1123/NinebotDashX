import Foundation

let feed = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let latest = try ReleaseUpdates.parse(feed)
precondition(latest.newer(than: latest.iosVersion, build: latest.iosBuild - 1))
precondition(!latest.newer(than: latest.iosVersion, build: latest.iosBuild))
precondition(!latest.newer(than: latest.iosVersion, build: latest.iosBuild + 1))
let sample = ReleaseUpdates(iosVersion: "2.10.0", iosBuild: 1, tag: "v2.10.0-build1")
precondition(sample.newer(than: "2.9.0", build: 100))
precondition(latest.releasePage.absoluteString == "https://github.com/huajiaoshu520/NinebotDashX/releases/tag/" + latest.tag)
let malformed = Data(#"{"dashRelease":{"iosVersion":"2.6.12","iosBuild":31,"tag":"other/release"}}"#.utf8)
precondition((try? ReleaseUpdates.parse(malformed)) == nil)
print("PASS packaged update manifest, build-only and numeric version comparisons, latest Release URL and invalid release")

precondition(!latest.shouldNotify(version:latest.iosVersion,build:latest.iosBuild-1,dismissed:latest.tag))
precondition(latest.shouldNotify(version:latest.iosVersion,build:latest.iosBuild-1,dismissed:"older-release"))
precondition(!latest.shouldNotify(version:latest.iosVersion,build:latest.iosBuild,dismissed:nil))
let restored = try ReleaseUpdates.parse(latest.feedData())
precondition(restored.tag == latest.tag)
