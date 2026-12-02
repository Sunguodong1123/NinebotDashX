import UniformTypeIdentifiers
import CoreLocation
import CoreImage
import MapKit
import Security
import SwiftUI

@MainActor final class RideNavigation: ObservableObject {
    @Published private(set) var enabled = UserDefaults.standard.object(forKey: "nav.enabled") as? Bool ?? true
    @Published var message = ""
    @Published var places = [RidePlace]()
    @Published private(set) var recent = [RidePlace]()
    @Published private(set) var destination: RidePlace?
    @Published var mapMode = NavigationMapMode.saved() {
        didSet {
            guard oldValue != mapMode else { return }
            UserDefaults.standard.set(mapMode.rawValue, forKey: "nav.mapMode")
            frame.mapMode = mapMode
            resetMap()
            resetCruiseMap()
        }
    }
    @Published var headingUp = UserDefaults.standard.object(forKey: "nav.headingUp") as? Bool ?? true {
        didSet { UserDefaults.standard.set(headingUp, forKey: "nav.headingUp"); if car { resetCruiseMap() } }
    }
    private var compass: Double?
    private var compassAt = Date.distantPast
    private var lastCourse: Double?
    var travelHeading: Double? {
        if let fix = rawFix, abs(fix.timestamp.timeIntervalSinceNow) < 12, fix.speed >= 1.2,
           fix.course >= 0, (0..<45).contains(fix.courseAccuracy) { return fix.course }
        return Date().timeIntervalSince(compassAt) < 12 ? compass ?? lastCourse : lastCourse
    }
    func updateCompass(_ degrees: Double) {
        compass = degrees
        compassAt = Date()
        if headingUp, let fix = rawFix { updateCruise(fix) }
    }
    private var cameraHeading: Double { headingUp ? travelHeading ?? 0 : 0 }
    private var snapshotHeading: Double = 0
    private var tileUnavailable = false
    private var simple: Bool { mapMode == .simple }
    @Published var streets = UserDefaults.standard.object(forKey: "nav.streets") as? Bool ?? true {
        didSet { UserDefaults.standard.set(streets, forKey: "nav.streets"); resetMap() }
    }
    var ridingCruiseMapVisible = false
    var usesCarPlayVideo = false {
        didSet { if oldValue != usesCarPlayVideo { resetCruiseMap() } }
    }
    @Published private(set) var routeSummary = ""
    private let mapContext = CIContext(options: [.useSoftwareRenderer: true])
    @Published var bike = UserDefaults.standard.bool(forKey: "nav.bicycle") {
        didSet { UserDefaults.standard.set(bike,forKey:"nav.bicycle") }
    }
    @Published private(set) var car = UserDefaults.standard.bool(forKey: "nav.car")
    var carDestinationSearchRegion: MKCoordinateRegion? {
        guard let fix = rawFix, abs(fix.timestamp.timeIntervalSinceNow) < 30 else { return nil }
        return MKCoordinateRegion(center: fix.coordinate, latitudinalMeters: 45_000, longitudinalMeters: 45_000)
    }
    var mode: Int { car ? 2 : bike ? 1 : 0 }
    private var rawFix: CLLocation?
    private var cruiser: MKMapSnapshotter?
    private var cruiseSnapshot: MKMapSnapshotter.Snapshot?
    private var cruiseOrigin: CLLocation?
    private var cruiseRequestTime = Date.distantPast
    private(set) var cruiseFailed = false

    func setEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        UserDefaults.standard.set(value, forKey: "nav.enabled")
        if !value {
            ridingCruiseMapVisible = false
            resetSearch()
            stop()
            frame.accuracy = rawFix?.horizontalAccuracy
        }
        resetCruiseMap()
    }

    func setMode(_ value: Int) {
        guard enabled, value != mode else { return }
        resetSearch()
        if destination != nil || routeTask != nil || car { stop() }
        car = value == 2
        UserDefaults.standard.set(car, forKey: "nav.car")
        if !car { bike = value == 1 }
        loadProfile()
        if let latest { frame.center = latest }
        if car { onActive?(true) }
        resetBasemaps()
    }

    private func resetBasemaps() {
        resetMap()
        resetCruiseMap()
    }
    private func resetCruiseMap() {
        cruiser?.cancel(); cruiser = nil; cruiseSnapshot = nil; cruiseOrigin = nil
        cruiseRequestTime = .distantPast; cruiseFailed = false
        if let rawFix { updateCruise(rawFix) }
    }

    private func updateCruise(_ fix: CLLocation) {
        guard enabled, car, !usesCarPlayVideo, abs(fix.timestamp.timeIntervalSinceNow) < 30 else { return }
        guard cruiser == nil,
              Date().timeIntervalSince(cruiseRequestTime) >= (cruiseFailed ? 30 : 4) else { return }
        if let origin = cruiseOrigin, origin.distance(from: fix) < 55 {
            if abs((cameraHeading - snapshotHeading).remainder(dividingBy: 360)) < 12 { return }
        }
        let options = MKMapSnapshotter.Options()
        options.size = GuidanceFrame.mapRect.size
        options.scale = 1
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        options.region = MKCoordinateRegion(center: fix.coordinate,
            latitudinalMeters: 360, longitudinalMeters: 360)
        let degrees = cameraHeading
        options.camera = MKMapCamera(lookingAtCenter: fix.coordinate, fromDistance: 350,
                                     pitch: mapMode == .perspective ? 48 : 0, heading: degrees)
        let request = MKMapSnapshotter(options: options)
        cruiser = request; cruiseRequestTime = Date()
        let requestID = ObjectIdentifier(request)
        request.start(with: .main) { [weak self] snapshot, _ in
            MainActor.assumeIsolated {
                guard let self, let current = self.cruiser, ObjectIdentifier(current) == requestID else { return }
                self.cruiser = nil
                self.cruiseFailed = snapshot == nil
                if let snapshot { self.cruiseSnapshot = snapshot; self.cruiseOrigin = fix; self.snapshotHeading = degrees }
            }
        }
    }

    func carFrame(liveVideo: Bool, image: CGImage?) -> GuidanceFrame {
        var f = frame
        f.car = true
        f.carPlay = liveVideo
        if liveVideo {
            f.carImage = image.map { UIImage(cgImage: $0) }
            f.carPin = nil
            f.carNotice = "等待地图视频画面"
            return f
        }
        let hasFix = rawFix.map { abs($0.timestamp.timeIntervalSinceNow) < 30 } ?? false
        f.carNotice = !hasFix ? "等待手机定位" : cruiseFailed ? "街道地图暂不可用" : "正在加载街道地图"
        if f.carImage == nil, let map = cruiseSnapshot, let fix = rawFix,
           abs(fix.timestamp.timeIntervalSinceNow) < 30 {
            let point = map.point(for: fix.coordinate)
            if CGRect(origin: .zero, size: map.image.size).contains(point) {
                f.mapCameraDegrees = snapshotHeading
                f.carImage = map.image
                f.carPin = CGPoint(x: point.x / map.image.size.width, y: point.y / map.image.size.height)
            }
        }
        return f
    }
    var onActive: ((Bool)->Void)?
    private(set) var frame = GuidanceFrame()
    private var key = "", route: RideRoute?, latest: MapPoint?, lastFix = Date.distantPast
    private var previous: MapPoint?, progress = 0.0, misses = 0
    private var lastReroute = Date.distantPast, lastMap = Date.distantPast
    private var routeTask: Task<Void,Never>?, mapTask: Task<Void,Never>?, searchTask: Task<Void,Never>?
    private var routeBike = false
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.allowsCellularAccess = true; c.timeoutIntervalForRequest = 9; c.timeoutIntervalForResource = 15
        c.urlCache = nil
        return URLSession(configuration:c)
    }()
    @Published private(set) var provider = NavigationProvider(rawValue: UserDefaults.standard.string(forKey:"nav.provider") ?? "") ?? .amap
    private var keyItem: [String:String] {
        [kSecClass as String:kSecClassGenericPassword as String, kSecAttrService as String:provider.service,
         kSecAttrAccount as String:"web-service"]
    }
    init() {
        loadProfile()
        frame.mapMode = mapMode
    }
    private func loadProfile() {
        key = ""; recent = []
        guard !car else { return }
        var q: [String:Any] = keyItem; q[kSecReturnData as String] = true
        var data: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary,&data) == errSecSuccess, let d = data as? Data { key = String(decoding:d,as:UTF8.self) }
        if let d = UserDefaults.standard.data(forKey:provider.history) { recent = (try? JSONDecoder().decode([RidePlace].self,from:d)) ?? [] }
    }
    func select(_ value: NavigationProvider) {
        guard enabled, provider != value, !verifying else { return }
        resetSearch(); if !car { stop() }
        provider = value; UserDefaults.standard.set(value.rawValue,forKey:"nav.provider")
        keyStatus = ""; loadProfile(); lastReroute = .distantPast
        if let latest { frame.center = latest }
        resetBasemaps()
    }
    var hasKey: Bool { !key.isEmpty }
    var maskedKey: String { key.count > 8 ? String(key.prefix(4)) + "****" + String(key.suffix(4)) : "••••" }
    func distance(to place: RidePlace) -> String? {
        guard let latest, Date().timeIntervalSince(lastFix) < 30, let point = MapPoint(place.location) else { return nil }
        return String(format: "%.1fkm", latest.meters(to: point) / 1000)
    }
    func clearRecent() {
        recent = []; UserDefaults.standard.removeObject(forKey: provider.history)
    }
    func resetSearch() {
        searchTask?.cancel(); searchTask = nil; places = []; message = ""
    }
    @Published private(set) var verifying = false
    @Published private(set) var keyStatus = ""
    func verifyAndSave(_ value: String) async -> Bool {
        let trimmed = value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard enabled, !car, !trimmed.isEmpty, !verifying else { return false }
        verifying = true; keyStatus = "正在验证 Key…"
        defer { verifying = false }
        do {
            _ = try await json(provider.search("地铁站", near:nil, city:"北京"), using:trimmed)
            try Task.checkCancellation()
        } catch { keyStatus = Self.failure(error); return false }
        guard enabled else { return false }
        let data = Data(trimmed.utf8)
        var q: [String:Any] = keyItem
        var result = SecItemUpdate(q as CFDictionary,[kSecValueData:data] as CFDictionary)
        if result == errSecItemNotFound {
            q[kSecValueData as String] = data; q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            result = SecItemAdd(q as CFDictionary,nil)
        }
        guard result == errSecSuccess else { keyStatus = "Key 已验证，但未能保存到钥匙串"; return false }
        key = trimmed; keyStatus = "验证成功"; message = ""; resetBasemaps()
        return true
    }
    func removeKey() {
        let result = SecItemDelete(keyItem as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { keyStatus = "移除 Key 失败"; return }
        key = ""; keyStatus = ""; resetSearch(); if !car { stop() }; resetBasemaps()
    }
    private func data(_ request: NavigationProvider.Request, using candidate: String? = nil) async throws -> Data {
        try Task.checkCancellation()
        let token = candidate ?? key
        guard !token.isEmpty else { throw RideNavigationError("请先配置" + provider.name + "地图凭据") }
        var url = URLComponents(); url.scheme = "https"; url.host = provider.host; url.path = request.path
        var params = request.params
        params[provider == .baidu ? "ak" : "key"] = token
        url.queryItems = params.map { URLQueryItem(name:$0.key,value:$0.value) }
        guard let target = url.url else { throw RideNavigationError("请求参数无效") }
        let bytes: Data, response: URLResponse
        do { (bytes,response) = try await session.data(from:target) }
        catch {
            try Task.checkCancellation()
            guard let fallback = NavigationCellular(url:target) else { throw error }
            return try await fallback.run()
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw RideNavigationError("地图服务网络请求失败") }
        return bytes
    }
    private func json(_ request: NavigationProvider.Request, using candidate: String? = nil) async throws -> [String:Any] {
        let source = provider
        let bytes = try await data(request,using:candidate)
        try Task.checkCancellation()
        return try source.json(bytes)
    }
    func search(_ keyword: String, city: String = "") {
        guard enabled else { return }
        searchTask?.cancel(); places = []
        let text = keyword.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searchTask = Task {
            do {
                let near = Date().timeIntervalSince(lastFix) < 20 ? latest : nil
                let obj = try await json(provider.search(text, near:near, city:city.trimmingCharacters(in:.whitespacesAndNewlines)))
                try Task.checkCancellation()
                places = provider.places(obj)
                message = places.isEmpty ? "没有找到地点，请加上城市或街道名" : ""
            } catch { if !Task.isCancelled { message = Self.failure(error) } }
        }
    }
    private static func failure(_ e: Error) -> String { (e as? RideNavigationError)?.errorDescription ?? "无法连接地图服务，请检查手机互联网连接" }
    func start(_ place: RidePlace) {
        guard enabled else { return }
        guard !car, let origin = latest, Date().timeIntervalSince(lastFix)<15 else { message = "正在等待手机的精确定位，请到开阔处重试"; return }
        plan(to:place,from:origin,bicycle:bike,recalculating:false)
    }
    private func plan(to place: RidePlace,from origin: MapPoint,bicycle: Bool,recalculating: Bool) {
        routeTask?.cancel(); message = recalculating ? "正在重新规划路线" : "正在规划路线"
        routeTask = Task {
            do {
                guard let end = MapPoint(place.location) else { throw RideNavigationError("目的地坐标无效") }
                let obj = try await json(provider.directions(from:origin, to:end, bicycle:bicycle))
                let parsed = try provider.route(obj)
                try Task.checkCancellation()
                route = parsed; progress = 0; previous = nil; misses = 0; routeBike = bicycle
                destination = place; recent.removeAll { $0.id == place.id }; recent.insert(place,at:0)
                recent = Array(recent.prefix(5)); UserDefaults.standard.set(try? JSONEncoder().encode(recent),forKey:provider.history)
                frame = GuidanceFrame(); frame.mapMode = mapMode; frame.active = true; searchTask?.cancel(); places = []; message = "路线已就绪：" + place.name
                mapTask?.cancel(); mapTask = nil; lastMap = .distantPast
                update(latest ?? origin,accurate:true); onActive?(true)
            } catch { if !Task.isCancelled { message = Self.failure(error) } }
            if !Task.isCancelled { routeTask = nil }
        }
    }
    func stop() {
        routeTask?.cancel(); routeTask = nil; mapTask?.cancel(); mapTask = nil
        routeSummary = ""; route = nil; destination = nil; previous = nil; frame = GuidanceFrame(); frame.mapMode = mapMode; message = ""
        onActive?(false)
    }
    func locate(_ fix: CLLocation) {
        guard (0...40).contains(fix.horizontalAccuracy), abs(fix.timestamp.timeIntervalSinceNow)<12, fix.timestamp > lastFix else { return }
        let p = MapPoint.gps(fix.coordinate.longitude,fix.coordinate.latitude)
        latest = p; lastFix = fix.timestamp
        rawFix = fix
        if fix.speed >= 1.2 && fix.course >= 0 && (0..<45).contains(fix.courseAccuracy) { lastCourse = fix.course }
        frame.accuracy = fix.horizontalAccuracy
        guard enabled else { return }
        updateCruise(fix)
        frame.bicycle = bike
        if route == nil {
            frame.center = p
            if fix.course >= 0 { frame.bearing = fix.course * .pi / 180 }
            if ridingCruiseMapVisible { updateMap() }
        } else { update(p,accurate:fix.horizontalAccuracy<=30) }
    }
    private func update(_ p: MapPoint,accurate: Bool) {
        guard let route, let destination, !frame.arrived else { return }
        let match = route.match(p,previous:progress,travel:previous?.meters(to:p) ?? 0, from:previous)
        previous = p
        if match.gap > 55 {
            if accurate { misses += 1 }; frame.offRoute = misses >= 3
            if frame.offRoute && routeTask == nil && Date().timeIntervalSince(lastReroute) >= 25 {
                lastReroute = Date(); plan(to:destination,from:p,bicycle:routeBike,recalculating:true)
            }
            return
        }
        misses = 0; frame.offRoute = false; progress = match.along
        let step = route.steps.first { $0.end > progress+2 } ?? route.steps.last!
        frame.arrow = turnGlyph(step.action); frame.road = step.road.isEmpty ? String(step.action.prefix(20)) : step.road
        frame.next = max(0,step.end-progress); frame.remaining = max(0,route.total-progress)
        frame.near = frame.remaining < 100 && step.end == route.total
        frame.arrived = accurate && frame.remaining<22 && p.meters(to:route.points.last!)<25
        frame.center = match.center; frame.bearing = match.bearing
        var line = [match.center]
        for i in match.segment..<route.points.count {
            line.append(route.points[i]); if route.lengths[i]-progress>700 { break }
        }
        frame.line = line
        frame.eta = route.seconds>0 ? Date().addingTimeInterval(route.seconds*frame.remaining/route.total) : nil
        let parts = [String(format:"剩余 %.1f 公里",frame.remaining/1000), frame.minutes.map { "约 \($0) 分钟" }, frame.arrived ? "已到达终点" : "\(Int(frame.next.rounded())) 米后\(frame.turn)"].compactMap { $0 }
        let summary = parts.joined(separator:" · ")
        if summary != routeSummary { routeSummary = summary }
        if frame.arrived { message = "已到达目的地" }
        updateMap()
    }
    private func resetMap() {
        mapTask?.cancel(); mapTask = nil; frame.image = nil; frame.imageCenter = nil
        tileUnavailable = false; lastMap = .distantPast; updateMap()
    }
    private func darkTile(_ bytes: Data) -> UIImage? {
        guard let image = CIImage(data:bytes) else { return nil }
        // Map the light street tiles to blue-black once per download.
        func channel(_ strength: CGFloat) -> CIVector {
            CIVector(x:-0.30*strength,y:-0.59*strength,z:-0.11*strength,w:0)
        }
        let dark = image.applyingFilter("CIColorMatrix",parameters:[
            "inputRVector":channel(0.30), "inputGVector":channel(0.44), "inputBVector":channel(0.60),
            "inputBiasVector":CIVector(x:0.315,y:0.47,z:0.65,w:0)])
        return mapContext.createCGImage(dark,from:image.extent).map { UIImage(cgImage:$0) }
    }
    private func updateMap() {
        guard enabled, !car, hasKey, latest != nil, frame.active || ridingCruiseMapVisible,
              streets && !(simple && frame.active), !frame.arrived, mapTask == nil,
              Date().timeIntervalSince(lastMap) > (tileUnavailable ? 30 : 12) else { return }
        let center = frame.center
        if let previous = frame.imageCenter, previous.meters(to:center)<115 { return }
        lastMap = Date()
        mapTask = Task {
            defer { if !Task.isCancelled { mapTask = nil } }
            let bytes = try? await data(provider.tile(at:center))
            guard !Task.isCancelled else { return }
            guard let bytes, let img = darkTile(bytes) else { tileUnavailable = true; return }
            tileUnavailable = false
            frame.image = img; frame.imageCenter = center; frame.baiduMap = provider == .baidu
        }
    }
}

struct RideNavigationView: View {
    @ObservedObject var nav: RideNavigation
    @EnvironmentObject var controller: DashboardController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ViewState private var key = ""
    @ViewState private var query = ""
    @ViewState private var city = ""
    @ViewState private var submitted = false
    @ViewState private var reveal = false
    @ViewState private var expanded = false
    @ViewState private var confirmRemoval = false
    @AppStorage("nav.localCarPlaySSID") private var carPlaySSID = ""
    @State private var carPlayPassword = ""
    @State private var savedCarPlayNetworks: [String] = []
    @State private var carPlayNetworkToDelete: String?
    @State private var showDeleteCarPlayNetwork = false
    @State private var carPlayWiFiStatus = ""
    @State private var importCarPlayIdentity = false
    @State private var carPlayIdentityStatus = ""
    @State private var carPlayIdentitySaved = false
    @State private var showCarPlaySettings = false

    @ViewBuilder
    private var localCarPlayControls: some View {
        Button {
            if controller.localCarPlayActive {
                controller.stopLocalCarPlay()
            } else {
                reloadCarPlayNetworks()
                carPlayIdentitySaved = (try? AccessoryIdentityStore.load()) != nil
                carPlayIdentityStatus = ""
                showCarPlaySettings = true
            }
        } label: {
            Label(controller.localCarPlayActive ? "停止本机 CarPlay" : "启动本机 CarPlay",
                  systemImage: controller.localCarPlayActive ? "stop.circle" : "car")
        }
        if !nativeCar && !controller.localCarPlayStatus.isEmpty {
            Text(controller.localCarPlayStatus).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var localCarPlayDisplay: some View {
        CarPlayTouchSurface(currentImage: controller.localCarPlayImage,
                            status: controller.localCarPlayStatus.isEmpty ? "正在等待 CarPlay 画面…" : controller.localCarPlayStatus,
                            sendTouches: controller.touchLocalCarPlay)
            .aspectRatio(GuidanceFrame.mapRect.width / GuidanceFrame.mapRect.height, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .frame(maxWidth: 260)
            .frame(maxWidth: .infinity)
    }

    private func loadCarPlayPassword(for ssid: String) {
        carPlayPassword = ""
        carPlayWiFiStatus = ""
        guard savedCarPlayNetworks.contains(ssid) else { return }
        do {
            carPlayPassword = try CarPlayWiFiPasswords.password(for: ssid) ?? ""
        } catch {
            carPlayWiFiStatus = "无法从钥匙串读取 Wi-Fi 密码，请手动输入。"
        }
    }

    private func reloadCarPlayNetworks() {
        do {
            savedCarPlayNetworks = try CarPlayWiFiPasswords.networks()
            loadCarPlayPassword(for: carPlaySSID)
        } catch {
            savedCarPlayNetworks = []
            carPlayPassword = ""
            carPlayWiFiStatus = "无法读取已记住的 Wi-Fi，请手动输入。"
        }
    }

    private func deleteCarPlayNetwork(_ ssid: String) {
        do {
            try CarPlayWiFiPasswords.remove(ssid)
            savedCarPlayNetworks.removeAll { $0 == ssid }
            if carPlaySSID == ssid {
                carPlayPassword = ""
                carPlaySSID = ""
            }
            carPlayWiFiStatus = ""
        } catch {
            carPlayWiFiStatus = "无法删除已保存的 Wi-Fi，请重试。"
        }
    }

    private var localCarPlaySettings: some View {
        NavigationStack {
            Form {
                Section("iPhone 当前 Wi-Fi") {
                    TextField("Wi-Fi 名称", text: $carPlaySSID)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Wi-Fi 密码（开放网络可留空）", text: $carPlayPassword)
                    if !carPlayWiFiStatus.isEmpty {
                        Text(carPlayWiFiStatus).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !savedCarPlayNetworks.isEmpty {
                    Section("已记住的车机 Wi-Fi") {
                        ForEach(savedCarPlayNetworks, id: \.self) { ssid in
                            HStack {
                                Button {
                                    if carPlaySSID == ssid { loadCarPlayPassword(for: ssid) }
                                    else { carPlaySSID = ssid }
                                } label: {
                                    HStack {
                                        Text(ssid).foregroundStyle(.primary)
                                        Spacer()
                                        if carPlaySSID == ssid {
                                            Image(systemName: "checkmark").foregroundStyle(.cyan)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button(role: .destructive) {
                                    carPlayNetworkToDelete = ssid
                                    showDeleteCarPlayNetwork = true
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("删除 \(ssid)")
                            }
                        }
                    }
                }
                Section("配件认证") {
                    Button(carPlayIdentitySaved ? "更换认证文件夹" : "导入认证文件夹") {
                        importCarPlayIdentity = true
                    }
                    Text(carPlayIdentityStatus.isEmpty
                         ? (carPlayIdentitySaved ? "配件认证已保存，下次可直接启动。"
                            : "选取包含自备 certificate.p7b、leaf.cer 和 private.x963 的文件夹。验证后自动保存到 iPhone 钥匙串。")
                         : carPlayIdentityStatus)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("启动本机 CarPlay") {
                    controller.startLocalCarPlay(ssid: carPlaySSID, password: carPlayPassword)
                    if controller.localCarPlayActive { showCarPlaySettings = false }
                }.disabled(carPlaySSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !controller.localCarPlayStatus.isEmpty {
                    Text(controller.localCarPlayStatus).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("本机 CarPlay")
            .onChange(of: carPlaySSID) { loadCarPlayPassword(for: $0) }
            .alert("删除已保存的 Wi-Fi？", isPresented: $showDeleteCarPlayNetwork, presenting: carPlayNetworkToDelete) { ssid in
                Button("删除", role: .destructive) { deleteCarPlayNetwork(ssid) }
                Button("取消", role: .cancel) {}
            } message: { ssid in
                Text("从 DashX 删除“\(ssid)”的密码。iPhone 的系统 Wi-Fi 记录会保留。")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { showCarPlaySettings = false } }
            }
            .fileImporter(isPresented: $importCarPlayIdentity, allowedContentTypes: [.folder]) { result in
                do {
                    let folder = try result.get()
                    let scoped = folder.startAccessingSecurityScopedResource()
                    defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                    _ = try AccessoryIdentityStore.importIdentity(from: folder)
                    carPlayIdentitySaved = true
                    carPlayIdentityStatus = "配件认证已保存，下次可直接启动。"
                } catch {
                    carPlayIdentityStatus = error.localizedDescription
                }
            }
        }
    }

    private var clean: String { query.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var nativeCar: Bool { nav.car && controller.localCarPlayActive }
    private func search() {
        guard !clean.isEmpty, nav.hasKey else { return }
        submitted = true
        nav.search(clean,city:city)
    }
    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
            Form {
                if let dest = nav.destination {
                    Section("当前骑行导航") {
                        VStack(alignment:.leading,spacing:9) {
                            HStack {
                                Image(systemName:"location.north.circle.fill").foregroundStyle(.cyan)
                                VStack(alignment:.leading,spacing:2) {
                                    Text(dest.name).font(.headline)
                                    Text(nav.routeSummary).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Button(role:.destructive) { nav.stop() } label: {
                                Label("结束导航",systemImage:"xmark.circle").font(.subheadline.bold()).frame(maxWidth:.infinity)
                            }.buttonStyle(.bordered).clipShape(Capsule())
                        }.padding(.vertical,6)
                    }
                }
                if nav.car {
                    Section("驾车目的地") {
                        if nativeCar {
                            CarDestinationEntry(nearby: nav.carDestinationSearchRegion,
                                                openRoute: controller.openCarDestination)
                                .id("carPlayDestination")
                            localCarPlayDisplay
                            Button { controller.showLocalCarPlayHome() } label: {
                                Label("CarPlay 主屏幕", systemImage: "house")
                            }
                        } else {
                            Text("启动本机 CarPlay 后，在这里设置驾车目的地。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } else {
                Section("搜索目的地") {
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                        TextField("输入目的地名称，如 望京 SOHO",text:$query)
                            .submitLabel(.search).onSubmit(search)
                            .onChange(of:query) { _ in submitted = false; nav.resetSearch() }
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain).accessibilityLabel("清除搜索词")
                        }
                    }
                    if nav.provider == .baidu {
                        TextField("搜索城市（留空搜附近）",text:$city)
                            .onChange(of:city) { _ in submitted = false; nav.resetSearch() }
                    }
                    Button(action:search) {
                        Label("搜索地点",systemImage:"magnifyingglass.circle.fill").font(.headline).frame(maxWidth:.infinity)
                    }.disabled(clean.isEmpty || !nav.hasKey)
                    if !nav.message.isEmpty {
                        Text(nav.message).font(.footnote)
                            .foregroundStyle(nav.message.hasPrefix("路线已就绪") ? Color.green : .secondary)
                    }
                }
                .id("search")
                if submitted && !nav.places.isEmpty {
                    Section("搜索结果（点击开始导航）") {
                        ForEach(nav.places) { place in row(place,recent:false) }
                    }
                } else if clean.isEmpty && !nav.recent.isEmpty {
                    Section {
                        ForEach(nav.recent) { place in row(place,recent:true) }
                    } header: {
                        HStack { Text("最近目的地"); Spacer(); Button("清空") { nav.clearRecent() } }
                    }
                }
                }
                Section("路线与显示偏好") {
                    Picker("路线类型", selection: Binding(get: { nav.mode }, set: { mode in
                        controller.selectNavigationMode(mode)
                    })) {
                        Text("电动车骑行（推荐）").tag(0)
                        Text("自行车骑行").tag(1)
                        Text("汽车导航（免 Key）").tag(2)
                    }.disabled(nav.verifying)
                    if nav.car { localCarPlayControls }
                    if !nativeCar {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("地图模式")
                            Picker("地图模式", selection: $nav.mapMode) {
                                ForEach(NavigationMapMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                            }.pickerStyle(.segmented)
                        }
                        Picker("地图朝向", selection: $nav.headingUp) {
                            Text("北向上").tag(false)
                            Text("行进方向朝上").tag(true)
                        }
                    }
                    if !nav.car {
                    Toggle(isOn:$nav.streets) {
                        VStack(alignment:.leading) {
                            Text("显示暗黑街道底图")
                            Text("联网时加载街道，断网或信号弱时自动显示路线图").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                }
                if !nav.car {
                    Section("地图服务") {
                        Picker("地图服务",selection:Binding(get:{ nav.provider },set:{ value in
                            nav.select(value); key = ""; query = ""; city = ""; submitted = false
                            reveal = false; expanded = !nav.hasKey
                        })) {
                            ForEach(NavigationProvider.allCases,id:\.self) { source in Text(source.name + "地图").tag(source) }
                        }.pickerStyle(.segmented).disabled(nav.verifying)
                        DisclosureGroup(isExpanded:$expanded) {
                            VStack(alignment:.leading,spacing:10) {
                                HStack {
                                    Group {
                                        if reveal { TextField("粘贴您的\(nav.provider.name)地图 \(nav.provider.credential)",text:$key) }
                                        else { SecureField("粘贴您的\(nav.provider.name)地图 \(nav.provider.credential)",text:$key) }
                                    }.textInputAutocapitalization(.never).autocorrectionDisabled().disabled(nav.verifying)
                                    Button { reveal.toggle() } label: { Image(systemName:reveal ? "eye.slash" : "eye") }
                                        .buttonStyle(.plain).accessibilityLabel(reveal ? "隐藏 Key" : "显示 Key")
                                }
                                Button {
                                    Task {
                                        if await nav.verifyAndSave(key) {
                                            key = ""
                                            reveal = false
                                        }
                                    }
                                } label: {
                                    Text(nav.verifying ? "正在验证…" : "保存并验证 " + nav.provider.credential).frame(maxWidth:.infinity)
                                }.buttonStyle(.borderedProminent).clipShape(Capsule())
                                    .disabled(nav.verifying || key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                                if !nav.keyStatus.isEmpty { Text(nav.keyStatus).font(.caption).foregroundStyle(.secondary) }
                                Text("如何准备自己的\(nav.provider.name)地图 \(nav.provider.credential)").font(.subheadline.bold())
                                Text(nav.provider == .baidu ? "在百度地图开放平台创建「服务端」应用，启用地点检索、骑行路线规划和静态图。填写可从手机直接请求的 AK，保存在本机钥匙串。" : "在高德开放平台创建应用，添加「Web 服务」类型的 Key，再粘贴到上方验证。Key 保存在本机钥匙串。").font(.caption).foregroundStyle(.secondary)
                                Button {
                                    openURL(nav.provider.console)
                                } label: {
                                    Label("打开\(nav.provider.name)开放平台控制台",systemImage:"arrow.up.right.square")
                                }.buttonStyle(.borderless)
                                if nav.hasKey {
                                    Button("移除已保存的 Key", role: .destructive) { confirmRemoval = true }
                                        .buttonStyle(.borderless)
                                        .disabled(nav.verifying)
                                }
                            }.font(.subheadline).padding(.vertical,6)
                        } label: {
                            HStack { Label("\(nav.provider.name)地图 \(nav.provider.credential)",systemImage:"key.fill"); Spacer()
                                Text(nav.hasKey ? "已配置（\(nav.maskedKey)）" : "未配置").font(.caption)
                                    .foregroundStyle(nav.hasKey ? Color.green : .orange)
                            }
                        }.id("key")
                    }
                }
            }
            .onAppear { if !nav.car && !nav.hasKey { expanded = true } }
            .sheet(isPresented: $showCarPlaySettings, onDismiss: {
                carPlayPassword = ""
                if nativeCar { withAnimation { reader.scrollTo("carPlayDestination", anchor: .top) } }
            }) {
                localCarPlaySettings
            }
            .alert("移除已保存的\(nav.provider.credential)？", isPresented: $confirmRemoval) {
                Button("取消", role: .cancel) {}
                Button("移除", role: .destructive) {
                    nav.removeKey()
                    key = ""
                    reveal = false
                }
            } message: {
                Text("将移除此设备上的\(nav.provider.name)地图凭据，并结束当前骑行导航。")
            }
            }
            .navigationTitle(nativeCar ? "CarPlay 汽车导航" : nav.provider.name + (nav.car ? "汽车导航" : "骑行导航")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
    private func row(_ place: RidePlace, recent: Bool) -> some View {
        Button { nav.start(place) } label: {
            HStack(spacing:12) {
                Image(systemName:recent ? "clock.arrow.circlepath" : "mappin.circle.fill").font(.title2).foregroundStyle(.cyan)
                VStack(alignment:.leading,spacing:3) {
                    Text(place.name).font(.headline)
                    if !place.address.isEmpty { Text(place.address).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if recent { Image(systemName:"arrow.triangle.turn.up.right.diamond.fill").foregroundStyle(.cyan) }
                else if let distance = nav.distance(to:place) { Text(distance).font(.caption).foregroundStyle(.cyan) }
            }.padding(.vertical,3)
        }
    }
}
