import Foundation

struct MapPoint: Codable, Equatable {
    let lon: Double
    let lat: Double
    var query: String { String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), lon, lat) }

    var latitudeFirst: String { String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), lat, lon) }

    init(_ lon: Double, _ lat: Double) { self.lon = lon; self.lat = lat }
    init?(_ pair: String) {
        let xy = pair.split(separator: ",")
        guard xy.count == 2, let x = Double(xy[0]), let y = Double(xy[1]),
              (-180...180).contains(x), (-85...85).contains(y) else { return nil }
        self.init(x, y)
    }
    func offset(from p: Self) -> (east: Double, north: Double) {
        ((lon-p.lon) * 111_320 * cos(p.lat * .pi/180), (lat-p.lat) * 111_320)
    }
    func meters(to p: Self) -> Double { let d = offset(from: p); return hypot(d.east, d.north) }

    // GPS fixes are WGS84; both services return POIs and routes in GCJ02.
    static func gps(_ lon: Double, _ lat: Double) -> Self {
        guard (72.004...137.8347).contains(lon), (0.8293...55.8271).contains(lat) else { return Self(lon,lat) }
        let x = lon-105, y = lat-35, pi = Double.pi
        let wave = (20*sin(6*x*pi)+20*sin(2*x*pi))*2/3
        let a = -100+2*x+3*y+0.2*y*y+0.1*x*y+0.2*sqrt(abs(x))+wave
        let b = 300+x+2*y+0.1*x*x+0.1*x*y+0.1*sqrt(abs(x))+wave
        let dy = a + (20*sin(y*pi)+40*sin(y*pi/3)+160*sin(y*pi/12)+320*sin(y*pi/30))*2/3
        let dx = b + (20*sin(x*pi)+40*sin(x*pi/3)+150*sin(x*pi/12)+300*sin(x*pi/30))*2/3
        let rad = lat*pi/180, m = 1-0.006693421622965943*pow(sin(rad),2)
        return Self(lon+dx*180*sqrt(m)/(6378245*cos(rad)*pi),
                    lat+dy*180*m*sqrt(m)/(6378245*(1-0.006693421622965943)*pi))
    }
}

struct RidePlace: Codable, Hashable, Identifiable {
    let name: String, address: String, location: String
    var id: String { location + name }
}
struct RouteStep {
    let end: Double, action: String, road: String
}
struct RideRoute {
    let points: [MapPoint], lengths: [Double], steps: [RouteStep], seconds: Double
    var total: Double { lengths.last ?? 0 }

    init(path: [String: Any], provider: NavigationProvider = .amap) throws {
        var coords = [MapPoint](), lengths = [Double](), steps = [RouteStep]()
        for step in path["steps"] as? [[String: Any]] ?? [] {
            let start = lengths.last ?? 0
            for pair in (step[provider == .baidu ? "path" : "polyline"] as? String ?? "").split(separator: ";") {
                guard let p = MapPoint(String(pair)), p != coords.last else { continue }
                lengths.append((lengths.last ?? 0) + (coords.last?.meters(to: p) ?? 0))
                coords.append(p)
            }
            guard (lengths.last ?? 0) > start else { continue }
            let navi = step["navi"] as? [String: Any]
            let action = (provider == .baidu ? step["turn_type"] : navi?["action"]) as? String ?? ""
            let hint = (step[provider == .baidu ? "instructions" : "instruction"] as? String ?? "直行")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            steps.append(RouteStep(end: lengths.last!, action: action.isEmpty ? hint : action,
                                   road: step[provider == .baidu ? "name" : "road_name"] as? String ?? ""))
        }
        guard coords.count >= 2, !steps.isEmpty else { throw RideNavigationError("地图服务未返回可导航的路线") }
        self.points = coords; self.lengths = lengths; self.steps = steps
        let duration = provider == .baidu ? path["duration"] : (path["cost"] as? [String: Any])?["duration"]
        seconds = Double("\(duration ?? "")") ?? 0
    }
    struct Match {
        let segment: Int, along: Double, gap: Double, center: MapPoint, bearing: Double
    }
    func match(_ fix: MapPoint, previous: Double, travel: Double, from: MapPoint? = nil) -> Match {
        var best: Match?, bestScore = Double.infinity
        let movement = from.map { fix.offset(from:$0) }
        for i in 1..<points.count {
            let a = points[i-1], b = points[i], v = b.offset(from: a), q = fix.offset(from: a)
            let t = min(1,max(0,(q.east*v.east + q.north*v.north)/max(0.000001,v.east*v.east+v.north*v.north)))
            let along = lengths[i-1] + t*(lengths[i]-lengths[i-1])
            let gap = hypot(q.east-t*v.east, q.north-t*v.north)
            // A crossing or an out-and-back can share exactly the same coordinates.
            let jump = max(0,abs(along-previous)-max(35,travel*2))
            var directionPenalty = 0.0
            if let movement, travel >= 5 {
                let cosine = (movement.east*v.east+movement.north*v.north)/(travel*max(0.001,hypot(v.east,v.north)))
                directionPenalty = max(0,-cosine)*24
            }
            let score = gap + directionPenalty + min(90,jump*0.65) + min(20,max(0,previous-along-12))
            if score < bestScore {
                bestScore = score
                best = Match(segment: i, along: along, gap: gap,
                             center: MapPoint(a.lon+t*(b.lon-a.lon),a.lat+t*(b.lat-a.lat)),
                             bearing: atan2(v.east,v.north))
            }
        }
        return best!
    }
}
struct RideNavigationError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
func turnGlyph(_ text: String) -> String {
    if text.contains("掉头") || text.contains("调头") { return "↶" }
    if text.contains("左") { return text.contains("前") ? "↖" : text.contains("后") ? "↙" : "←" }
    if text.contains("右") { return text.contains("前") ? "↗" : text.contains("后") ? "↘" : "→" }
    return "↑"
}

enum NavigationMapMode: String, CaseIterable {
    case flat = "2D", perspective = "3D", simple = "简易"

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        if let raw = defaults.string(forKey: "nav.mapMode"), let mode = Self(rawValue: raw) { return mode }
        return defaults.bool(forKey: "nav.simple") ? .simple : .flat
    }
}

enum NavigationProvider: String, CaseIterable {
    case amap, baidu
    var name: String { self == .baidu ? "百度" : "高德" }
    var credential: String { self == .baidu ? "AK" : "Key" }
    var service: String { self == .baidu ? "NinebotDashX.Baidu" : "NinebotDashX.AMap" }
    var history: String { self == .baidu ? "nav.recent.baidu" : "nav.recent" }
    var console: URL { URL(string: self == .baidu ? "https://lbsyun.baidu.com/apiconsole/key" : "https://console.amap.com/dev/key/app")! }
    var host: String { self == .baidu ? "api.map.baidu.com" : "restapi.amap.com" }

    func carURL(destination: String, origin: MapPoint? = nil) -> URL {
        let place = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let baidu = self == .baidu
        var uri = URLComponents()
        uri.scheme = baidu ? "baidumap" : "iosamap"
        uri.host = baidu ? "map" : place.isEmpty ? "myLocation" : "path"
        var params = [URLQueryItem(name: baidu ? "src" : "sourceApplication",
                                   value: baidu ? "ios.dash.NinebotDashX" : "NinebotDashX")]
        if !place.isEmpty {
            if baidu {
                uri.path = "/direction"
                params += [URLQueryItem(name: "origin", value: origin?.latitudeFirst ?? "我的位置"),
                           URLQueryItem(name: "coord_type", value: "wgs84"),
                           URLQueryItem(name: "destination", value: place),
                           URLQueryItem(name: "mode", value: "driving")]
            } else {
                params += [URLQueryItem(name: "dname", value: place), URLQueryItem(name: "t", value: "0"),
                           URLQueryItem(name: "m", value: "0")]
            }
        }
        uri.queryItems = params
        uri.percentEncodedQuery = uri.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return uri.url!
    }

    typealias Request = (path: String, params: [String:String])
    func search(_ text: String, near: MapPoint?, city: String = "") throws -> Request {
        if self == .amap {
            var params = ["keywords":text, "datatype":"poi"]
            params["location"] = near?.query
            return ("/v3/assistant/inputtips", params)
        }
        var params = ["query":text, "ret_coordtype":"gcj02ll", "output":"json"]
        if !city.isEmpty {
            params["region"] = city
            return ("/place/v3/region", params)
        }
        guard let near else { throw RideNavigationError("正在等待定位，也可以填写搜索城市") }
        params["location"] = near.latitudeFirst
        params["coord_type"] = "2"
        params["radius"] = "30000"
        return ("/place/v3/around", params)
    }

    func directions(from: MapPoint, to: MapPoint, bicycle: Bool) -> Request {
        if self == .baidu {
            return ("/direction/v2/riding", ["origin":from.latitudeFirst, "destination":to.latitudeFirst,
                    "coord_type":"gcj02", "ret_coordtype":"gcj02", "riding_type":bicycle ? "0":"1", "output":"json"])
        }
        return ("/v5/direction/" + (bicycle ? "bicycling":"electrobike"),
                ["origin":from.query, "destination":to.query, "show_fields":"cost,navi,polyline"])
    }

    func tile(at center: MapPoint) -> Request {
        if self == .baidu {
            return ("/staticimage/v2", ["center":center.query, "coordtype":"gcj02ll", "zoom":"18", "width":"512", "height":"512"])
        }
        return ("/v3/staticmap", ["location":center.query, "zoom":"17", "size":"512*512", "scale":"1"])
    }

    func json(_ bytes: Data) throws -> [String:Any] {
        guard let obj = try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { throw RideNavigationError("地图服务响应格式无效") }
        let status = obj["status"].map { String(describing:$0) } ?? ""
        guard status == (self == .baidu ? "0":"1") else {
            if self == .baidu && status == "2001" { throw RideNavigationError("百度没有找到可用的骑行路线") }
            let code = (self == .amap ? obj["infocode"] as? String : status) ?? status
            throw RideNavigationError(name + "请求失败（" + (code.isEmpty ? "未知状态" : code) + "）")
        }
        return obj
    }

    func places(_ obj: [String:Any]) -> [RidePlace] {
        (obj[self == .baidu ? "results":"tips"] as? [[String:Any]] ?? []).compactMap { tip in
            guard let name = tip["name"] as? String, !name.isEmpty else { return nil }
            let loc: String
            if self == .baidu {
                guard let pair = tip["location"] as? [String:Any], let lon = pair["lng"] as? Double,
                      let lat = pair["lat"] as? Double else { return nil }
                loc = MapPoint(lon,lat).query
            } else { loc = tip["location"] as? String ?? "" }
            guard MapPoint(loc) != nil else { return nil }
            let fields = self == .baidu ? ["city","area","address"] : ["district","address"]
            let address = fields.compactMap { tip[$0] as? String }.filter { !$0.isEmpty }
            return RidePlace(name:name,address:address.joined(separator:" · "),location:loc)
        }
    }

    func route(_ obj: [String:Any]) throws -> RideRoute {
        let result = obj[self == .baidu ? "result":"route"] as? [String:Any]
        guard let path = (result?[self == .baidu ? "routes":"paths"] as? [[String:Any]])?.first else {
            throw RideNavigationError("没有可用的骑行路线")
        }
        return try RideRoute(path:path, provider:self)
    }
}
