import Foundation

struct MapPoint: Codable, Equatable {
    let lon: Double
    let lat: Double
    var query: String { String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), lon, lat) }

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

    // GPS fixes are WGS84; AMap POIs, routes and static maps use GCJ02.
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

    init(path: [String: Any]) throws {
        var coords = [MapPoint](), lengths = [Double](), steps = [RouteStep]()
        for step in path["steps"] as? [[String: Any]] ?? [] {
            let start = lengths.last ?? 0
            for pair in (step["polyline"] as? String ?? "").split(separator: ";") {
                guard let p = MapPoint(String(pair)), p != coords.last else { continue }
                lengths.append((lengths.last ?? 0) + (coords.last?.meters(to: p) ?? 0))
                coords.append(p)
            }
            guard (lengths.last ?? 0) > start else { continue }
            let navi = step["navi"] as? [String: Any]
            let action = navi?["action"] as? String ?? ""
            steps.append(RouteStep(end: lengths.last!, action: action.isEmpty ? (step["instruction"] as? String ?? "直行") : action,
                                   road: step["road_name"] as? String ?? ""))
        }
        guard coords.count >= 2, !steps.isEmpty else { throw RideNavigationError("高德未返回可导航的路线") }
        self.points = coords; self.lengths = lengths; self.steps = steps
        let duration = (path["cost"] as? [String: Any])?["duration"]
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
