import SwiftUI

@MainActor final class HomeUpdateNotice: ObservableObject {
    @Published private(set) var available: ReleaseUpdates?
    let version: String, build: Int
    private let prefs: UserDefaults
    private var checking = false
    private var attempted: Date?
    init(prefs: UserDefaults = .standard, bundle: Bundle = .main) {
        self.prefs = prefs
        version = bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        build = Int(bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "") ?? 0
        if let data = prefs.data(forKey:"release.cached"), let cached = try? ReleaseUpdates.parse(data) { display(cached) }
    }
    private func display(_ release: ReleaseUpdates) {
        available = release.shouldNotify(version:version,build:build,dismissed:prefs.string(forKey:"release.dismissed")) ? release : nil
    }
    func accept(_ release: ReleaseUpdates) {
        if let data = try? release.feedData() { prefs.set(data,forKey:"release.cached") }
        prefs.set(Date(),forKey:"release.checked")
        display(release)
    }
    func check() async {
        let now = Date()
        if let date = prefs.object(forKey:"release.checked") as? Date, (0..<21600).contains(now.timeIntervalSince(date)) { return }
        if let attempted, (0..<300).contains(now.timeIntervalSince(attempted)) { return }
        guard !checking else { return }
        checking = true; attempted = now
        defer { checking = false }
        if let latest = try? await ReleaseUpdates.check() { accept(latest) }
    }
    func dismiss() {
        if let available { prefs.set(available.tag,forKey:"release.dismissed") }
        available = nil
    }
}
struct HomeUpdateBanner: View {
    let release: ReleaseUpdates, current: String, build: Int
    let dismiss: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { scheme == .dark ? .cyan : Color(red:0,green:0.34,blue:0.45) }
    var body: some View {
        Group {
            if size.isAccessibilitySize {
                VStack(alignment:.leading,spacing:8) { copy; HStack { download; Spacer(); close } }
            } else {
                HStack(spacing:9) {
                    Image(systemName:"arrow.down.circle.fill").font(.title2).foregroundStyle(accent).accessibilityHidden(true)
                    copy; Spacer(minLength:0); download; close
                }
            }
        }.padding(12)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(RoundedRectangle(cornerRadius:16).fill(accent.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(accent.opacity(0.55),lineWidth:1))
    }
    private var copy: some View {
        let same = release.iosVersion == current
        return VStack(alignment:.leading,spacing:4) {
            Text("发现新版本 v" + release.iosVersion + (same ? " (\(release.iosBuild))" : "")).font(.headline)
            Text("当前 v" + current + (same ? " (\(build))" : "") + " · 前往 GitHub 页面下载更新")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var download: some View {
        Link("前往下载",destination:release.releasePage).font(.subheadline.bold())
            .foregroundStyle(Color.black).padding(.horizontal,12).padding(.vertical,9)
            .background(Capsule().fill(Color(red:0.22,green:0.83,blue:0.98))).fixedSize()
    }
    private var close: some View {
        Button(action:dismiss) { Image(systemName:"xmark").font(.subheadline.bold()).frame(minWidth:32,minHeight:44) }
            .foregroundStyle(.secondary).buttonStyle(.plain).accessibilityLabel("忽略此版本")
    }
}
