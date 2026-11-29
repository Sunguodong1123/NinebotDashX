import CoreLocation
import CoreImage
import Security
import SwiftUI

@MainActor final class RideNavigation: ObservableObject {
    @Published var message = ""
    @Published var places = [RidePlace]()
    @Published private(set) var recent = [RidePlace]()
    @Published private(set) var destination: RidePlace?
    @Published var simple = UserDefaults.standard.bool(forKey: "nav.simple") {
        didSet { UserDefaults.standard.set(simple, forKey: "nav.simple"); frame.simple = simple; resetMap() }
    }
    @Published var streets = UserDefaults.standard.object(forKey: "nav.streets") as? Bool ?? true {
        didSet { UserDefaults.standard.set(streets, forKey: "nav.streets"); resetMap() }
    }
    var cruiseMapVisible = false
    @Published private(set) var routeSummary = ""
    private let mapContext = CIContext(options: [.useSoftwareRenderer: true])
    @Published var bike = UserDefaults.standard.bool(forKey: "nav.bicycle") {
        didSet { UserDefaults.standard.set(bike,forKey:"nav.bicycle") }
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
    private let keyItem = [kSecClass as String:kSecClassGenericPassword as String,
                           kSecAttrService as String:"NinebotDashX.AMap",kSecAttrAccount as String:"web-service"]
    init() {
        var q: [String:Any] = keyItem; q[kSecReturnData as String] = true
        var data: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary,&data) == errSecSuccess, let d = data as? Data { key = String(decoding:d,as:UTF8.self) }
        if let d = UserDefaults.standard.data(forKey:"nav.recent") { recent = (try? JSONDecoder().decode([RidePlace].self,from:d)) ?? [] }
        frame.simple = simple
    }
    var hasKey: Bool { !key.isEmpty }
    var maskedKey: String { key.count > 8 ? String(key.prefix(4)) + "****" + String(key.suffix(4)) : "••••" }
    func distance(to place: RidePlace) -> String? {
        guard let latest, Date().timeIntervalSince(lastFix) < 30, let point = MapPoint(place.location) else { return nil }
        return String(format: "%.1fkm", latest.meters(to: point) / 1000)
    }
    func clearRecent() {
        recent = []; UserDefaults.standard.removeObject(forKey: "nav.recent")
    }
    func resetSearch() {
        searchTask?.cancel(); places = []; message = ""
    }
    @Published private(set) var verifying = false
    @Published private(set) var keyStatus = ""
    func verifyAndSave(_ value: String) async -> Bool {
        let trimmed = value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty, !verifying else { return false }
        verifying = true; keyStatus = "正在验证 Key…"
        defer { verifying = false }
        do {
            _ = try await json("/v3/assistant/inputtips",["keywords":"地铁站","datatype":"poi"], using:trimmed)
            try Task.checkCancellation()
        } catch { keyStatus = Self.failure(error); return false }
        let data = Data(trimmed.utf8)
        var q: [String:Any] = keyItem
        var result = SecItemUpdate(q as CFDictionary,[kSecValueData:data] as CFDictionary)
        if result == errSecItemNotFound {
            q[kSecValueData as String] = data; q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            result = SecItemAdd(q as CFDictionary,nil)
        }
        guard result == errSecSuccess else { keyStatus = "Key 已验证，但未能保存到钥匙串"; return false }
        key = trimmed; keyStatus = "验证成功"; message = ""; resetMap()
        return true
    }
    func removeKey() {
        let result = SecItemDelete(keyItem as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { keyStatus = "移除 Key 失败"; return }
        key = ""; keyStatus = ""; resetSearch(); stop()
    }
    private func data(_ path: String,_ params: [String:String], using candidate: String? = nil) async throws -> Data {
        let token = candidate ?? key
        guard !token.isEmpty else { throw RideNavigationError("请先填写高德 Web 服务 Key") }
        var url = URLComponents(); url.scheme = "https"; url.host = "restapi.amap.com"; url.path = path
        url.queryItems = (params.merging(["key":token]) { $1 }).map { URLQueryItem(name:$0.key,value:$0.value) }
        guard let target = url.url else { throw RideNavigationError("请求参数无效") }
        let bytes: Data, response: URLResponse
        do { (bytes,response) = try await session.data(from:target) }
        catch {
            try Task.checkCancellation()
            guard let fallback = NavigationCellular(url:target) else { throw error }
            return try await fallback.run()
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw RideNavigationError("高德网络请求失败") }
        return bytes
    }
    private func json(_ path: String,_ params: [String:String], using candidate: String? = nil) async throws -> [String:Any] {
        let bytes = try await data(path,params,using:candidate)
        let obj = try JSONSerialization.jsonObject(with:bytes) as? [String:Any]
        guard obj?["status"] as? String == "1" else { throw RideNavigationError("高德返回 " + (obj?["infocode"] as? String ?? "无有效结果")) }
        return obj ?? [:]
    }
    func search(_ keyword: String) {
        searchTask?.cancel(); places = []
        let text = keyword.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searchTask = Task {
            do {
                try Task.checkCancellation()
                var p = ["keywords":text,"datatype":"poi"]
                if let latest, Date().timeIntervalSince(lastFix)<20 { p["location"] = latest.query }
                let obj = try await json("/v3/assistant/inputtips",p)
                try Task.checkCancellation()
                places = (obj["tips"] as? [[String:Any]] ?? []).compactMap {
                    guard let name = $0["name"] as? String, let loc = $0["location"] as? String, MapPoint(loc) != nil else { return nil }
                    let tip = $0
                    let address = ["district","address"].compactMap { field in (tip[field] as? String)?.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
                    return RidePlace(name:name,address:address.joined(separator:" · "),location:loc)
                }
                message = places.isEmpty ? "没有找到地点，请加上城市或街道名" : ""
            } catch { if !Task.isCancelled { message = Self.failure(error) } }
        }
    }
    private static func failure(_ e: Error) -> String { (e as? RideNavigationError)?.errorDescription ?? "无法连接高德，请检查手机互联网连接" }
    func start(_ place: RidePlace) {
        guard let origin = latest, Date().timeIntervalSince(lastFix)<15 else { message = "正在等待手机的精确定位，请到开阔处重试"; return }
        plan(to:place,from:origin,bicycle:bike,recalculating:false)
    }
    private func plan(to place: RidePlace,from origin: MapPoint,bicycle: Bool,recalculating: Bool) {
        routeTask?.cancel(); message = recalculating ? "正在重新规划路线" : "正在规划路线"
        routeTask = Task {
            do {
                let obj = try await json("/v5/direction/" + (bicycle ? "bicycling" : "electrobike"),
                    ["origin":origin.query,"destination":place.location,"show_fields":"cost,navi,polyline"])
                guard let path = ((obj["route"] as? [String:Any])?["paths"] as? [[String:Any]])?.first else { throw RideNavigationError("没有可用的骑行路线") }
                let parsed = try RideRoute(path:path)
                try Task.checkCancellation()
                route = parsed; progress = 0; previous = nil; misses = 0; routeBike = bicycle
                destination = place; recent.removeAll { $0.id == place.id }; recent.insert(place,at:0)
                recent = Array(recent.prefix(5)); UserDefaults.standard.set(try? JSONEncoder().encode(recent),forKey:"nav.recent")
                frame = GuidanceFrame(); frame.simple = simple; frame.active = true; searchTask?.cancel(); places = []; message = "路线已就绪：" + place.name
                mapTask?.cancel(); mapTask = nil; lastMap = .distantPast
                update(latest ?? origin,accurate:true); onActive?(true)
            } catch { if !Task.isCancelled { message = Self.failure(error) } }
            if !Task.isCancelled { routeTask = nil }
        }
    }
    func stop() {
        routeTask?.cancel(); routeTask = nil; mapTask?.cancel(); mapTask = nil
        routeSummary = ""; route = nil; destination = nil; previous = nil; frame = GuidanceFrame(); frame.simple = simple; message = ""
        onActive?(false)
    }
    func locate(_ fix: CLLocation) {
        guard (0...40).contains(fix.horizontalAccuracy), abs(fix.timestamp.timeIntervalSinceNow)<12, fix.timestamp > lastFix else { return }
        let p = MapPoint.gps(fix.coordinate.longitude,fix.coordinate.latitude)
        latest = p; lastFix = fix.timestamp
        frame.accuracy = fix.horizontalAccuracy; frame.bicycle = bike
        if route == nil {
            frame.center = p
            if fix.course >= 0 { frame.bearing = fix.course * .pi / 180 }
            if cruiseMapVisible { updateMap() }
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
        lastMap = .distantPast; updateMap()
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
        guard hasKey, latest != nil, frame.active || cruiseMapVisible, streets, !simple, !frame.arrived, mapTask == nil, Date().timeIntervalSince(lastMap)>12 else { return }
        let center = frame.center
        if let previous = frame.imageCenter, previous.meters(to:center)<115 { return }
        lastMap = Date()
        mapTask = Task {
            defer { if !Task.isCancelled { mapTask = nil } }
            guard let bytes = try? await data("/v3/staticmap",["location":center.query,"zoom":"17","size":"512*512","scale":"1"]),
                  !Task.isCancelled, streets, !simple, let img = darkTile(bytes) else { return }
            frame.image = img; frame.imageCenter = center
        }
    }
}

struct RideNavigationView: View {
    @ObservedObject var nav: RideNavigation
    @Environment(\.dismiss) private var dismiss
    @ViewState private var key = ""
    @ViewState private var query = ""
    @ViewState private var submitted = false
    @ViewState private var reveal = false
    @ViewState private var expanded = false
    @ViewState private var confirmRemoval = false
    private var clean: String { query.trimmingCharacters(in:.whitespacesAndNewlines) }
    private func search() {
        guard !clean.isEmpty, nav.hasKey else { return }
        submitted = true
        nav.search(clean)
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
                Section("路线与显示偏好") {
                    Picker("骑行路线类型",selection:$nav.bike) {
                        Text("电动车骑行（推荐）").tag(false); Text("自行车骑行").tag(true)
                    }
                    Toggle(isOn:$nav.simple) {
                        VStack(alignment:.leading) {
                            Text("简易导航模式")
                            Text("仅显示超大转向箭头与剩余距离，适合小屏或强光下快速查看").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle(isOn:$nav.streets) {
                        VStack(alignment:.leading) {
                            Text("显示暗黑街道底图")
                            Text("联网时加载街道，断网或信号弱时自动显示路线图").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("高德地图配置") {
                    DisclosureGroup(isExpanded:$expanded) {
                        VStack(alignment:.leading,spacing:10) {
                            HStack {
                                Group {
                                    if reveal { TextField("粘贴您的高德地图 Key",text:$key) }
                                    else { SecureField("粘贴您的高德地图 Key",text:$key) }
                                }.textInputAutocapitalization(.never).autocorrectionDisabled().disabled(nav.verifying)
                                Button { reveal.toggle() } label: { Image(systemName:reveal ? "eye.slash" : "eye") }
                                    .buttonStyle(.plain).accessibilityLabel(reveal ? "隐藏 Key" : "显示 Key")
                            }
                            Button {
                                Task { if await nav.verifyAndSave(key) { key = ""; reveal = false; expanded = false; withAnimation { reader.scrollTo("search",anchor:.top) } } }
                            } label: {
                                Text(nav.verifying ? "正在验证…" : "保存并验证 Key").frame(maxWidth:.infinity)
                            }.buttonStyle(.borderedProminent).clipShape(Capsule())
                                .disabled(nav.verifying || key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                            if !nav.keyStatus.isEmpty { Text(nav.keyStatus).font(.caption).foregroundStyle(.secondary) }
                            Text("如何准备自己的高德地图 Key").font(.subheadline.bold())
                            Text("在高德开放平台创建应用，添加「Web 服务」类型的 Key，再粘贴到上方验证。Key 保存在本机钥匙串，仅用于请求高德服务。").font(.caption).foregroundStyle(.secondary)
                            Link(destination:URL(string:"https://console.amap.com/dev/key/app")!) {
                                Label("打开高德开放平台控制台",systemImage:"arrow.up.right.square")
                            }
                            if nav.hasKey { Button("移除已保存的 Key",role:.destructive) { confirmRemoval = true }.disabled(nav.verifying) }
                        }.font(.subheadline).padding(.vertical,6)
                    } label: {
                        HStack { Label("高德地图 Key",systemImage:"key.fill"); Spacer()
                            Text(nav.hasKey ? "已配置（\(nav.maskedKey)）" : "未配置").font(.caption)
                                .foregroundStyle(nav.hasKey ? Color.green : .orange)
                        }
                    }.id("key")
                }
            }
            .onAppear { if !nav.hasKey { expanded = true; DispatchQueue.main.async { reader.scrollTo("key",anchor:.bottom) } } }
            .confirmationDialog("移除高德地图 Key 并结束当前导航？",isPresented:$confirmRemoval) {
                Button("移除 Key",role:.destructive) { nav.removeKey(); expanded = true; key = "" }
            }
            }
            .navigationTitle("高德骑行导航").navigationBarTitleDisplayMode(.inline)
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
