import CoreLocation
import Security
import SwiftUI

@MainActor final class RideNavigation: ObservableObject {
    @Published var message = ""
    @Published var places = [RidePlace]()
    @Published private(set) var recent = [RidePlace]()
    @Published private(set) var destination: RidePlace?
    @Published var simple = UserDefaults.standard.bool(forKey: "nav.simple") {
        didSet {
            UserDefaults.standard.set(simple,forKey:"nav.simple")
            frame.simple = simple
            if simple { mapTask?.cancel(); mapTask = nil; frame.image = nil; frame.imageCenter = nil }
            else { lastMap = .distantPast; updateMap() }
        }
    }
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
    func save(_ value: String) {
        let trimmed = value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { message = "请输入高德 Web 服务 Key"; return }
        let data = Data(trimmed.utf8)
        var q: [String:Any] = keyItem
        var result = SecItemUpdate(q as CFDictionary,[kSecValueData:data] as CFDictionary)
        if result == errSecItemNotFound {
            q[kSecValueData as String] = data; q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            result = SecItemAdd(q as CFDictionary,nil)
        }
        guard result == errSecSuccess else { message = "Key 保存失败"; return }
        key = trimmed; message = "Key 已保存，可搜索目的地"
    }
    private func data(_ path: String,_ params: [String:String]) async throws -> Data {
        guard hasKey else { throw RideNavigationError("请先填写高德 Web 服务 Key") }
        var url = URLComponents(); url.scheme = "https"; url.host = "restapi.amap.com"; url.path = path
        url.queryItems = (params.merging(["key":key]) { $1 }).map { URLQueryItem(name:$0.key,value:$0.value) }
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
    private func json(_ path: String,_ params: [String:String]) async throws -> [String:Any] {
        let bytes = try await data(path,params)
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
                try await Task.sleep(nanoseconds:350_000_000)
                var p = ["keywords":text,"datatype":"poi"]
                if let latest, Date().timeIntervalSince(lastFix)<20 { p["location"] = latest.query }
                let obj = try await json("/v3/assistant/inputtips",p)
                try Task.checkCancellation()
                places = (obj["tips"] as? [[String:Any]] ?? []).compactMap {
                    guard let name = $0["name"] as? String, let loc = $0["location"] as? String, MapPoint(loc) != nil else { return nil }
                    return RidePlace(name:name,address:$0["district"] as? String ?? "",location:loc)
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
                frame = GuidanceFrame(); frame.simple = simple; frame.active = true; message = ""
                mapTask?.cancel(); mapTask = nil; lastMap = .distantPast
                update(latest ?? origin,accurate:true); onActive?(true)
            } catch { if !Task.isCancelled { message = Self.failure(error) } }
            if !Task.isCancelled { routeTask = nil }
        }
    }
    func stop() {
        routeTask?.cancel(); routeTask = nil; mapTask?.cancel(); mapTask = nil
        route = nil; destination = nil; previous = nil; frame = GuidanceFrame(); frame.simple = simple; message = ""
        onActive?(false)
    }
    func locate(_ fix: CLLocation) {
        guard (0...40).contains(fix.horizontalAccuracy), abs(fix.timestamp.timeIntervalSinceNow)<12, fix.timestamp > lastFix else { return }
        let p = MapPoint.gps(fix.coordinate.longitude,fix.coordinate.latitude)
        latest = p; lastFix = fix.timestamp; update(p,accurate:fix.horizontalAccuracy<=30)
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
        if frame.arrived { message = "已到达目的地" }
        updateMap()
    }
    private func updateMap() {
        guard frame.active, !simple, !frame.arrived, mapTask == nil, Date().timeIntervalSince(lastMap)>12 else { return }
        let center = frame.center
        if let previous = frame.imageCenter, previous.meters(to:center)<115 { return }
        lastMap = Date()
        mapTask = Task {
            defer { if !Task.isCancelled { mapTask = nil } }
            guard let bytes = try? await data("/v3/staticmap",["location":center.query,"zoom":"17","size":"512*512","scale":"1"]),
                  !Task.isCancelled, !simple, let img = UIImage(data:bytes) else { return }
            frame.image = img; frame.imageCenter = center
        }
    }
}

struct RideNavigationView: View {
    @ObservedObject var nav: RideNavigation
    @Environment(\.dismiss) var dismiss
    @ViewState private var key = ""
    @ViewState private var query = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("高德 Web 服务") {
                    SecureField(nav.hasKey ? "已保存 · 输入新 Key 可替换" : "Web 服务 Key",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("保存 Key") { nav.save(key); key = ""; if !query.isEmpty { nav.search(query) } }.disabled(key.isEmpty)
                }
                Section("路线与显示") {
                    Picker("骑行路线",selection:$nav.bike) { Text("电动车").tag(false); Text("自行车").tag(true) }.pickerStyle(.segmented)
                    Toggle("简易导航 · 大箭头",isOn:$nav.simple)
                }
                Section("目的地") {
                    TextField("搜索地点或街道",text:$query).onChange(of:query) { nav.search($0) }
                    ForEach(query.isEmpty ? nav.recent : nav.places) { place in
                        Button { nav.start(place) } label: {
                            VStack(alignment:.leading) { Text(place.name); Text(place.address).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                if !nav.message.isEmpty { Text(nav.message) }
                if let dest = nav.destination { Section(dest.name) { Button("结束导航",role:.destructive) { nav.stop() } } }
            }.navigationTitle("高德骑行导航").toolbar { Button("完成") { dismiss() } }
        }
    }
}
