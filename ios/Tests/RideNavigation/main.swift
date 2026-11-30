import Foundation

func path(_ groups: [String]) throws -> RideRoute {
    try RideRoute(path:["cost":["duration":"400"],"steps":groups.enumerated().map { i,p in
        ["polyline":p,"navi":["action":i==0 ? "左转" : "直行"],"road_name":"测试路"] as [String:Any]
    }])
}
let route = try path(["116,40;116,40.001;116,40.002","116,40.002;116,40.001;116,40"])
precondition(route.points.count==5 && route.seconds==400)
func match(_ lat: Double, _ previous: Double, _ from: Double) -> RideRoute.Match {
    let p = MapPoint(116,lat), old = MapPoint(116,from)
    return route.match(p,previous:previous,travel:p.meters(to:old),from:old)
}
let outbound = match(40.001,100,40.0009)
let inbound = match(40.001,320,40.0011)
precondition(outbound.segment<=2 && inbound.segment>2 && inbound.along>outbound.along+210)
let cross = try path(["116,39.999;116,40.001;116.001,40.001;116.001,40;115.999,40"])
let crossing = MapPoint(116,40), east = MapPoint(116.0001,40)
let first = cross.match(crossing,previous:100,travel:10,from:MapPoint(116,39.9999))
let second = cross.match(crossing,previous:490,travel:10,from:east)
precondition(first.segment==1 && second.segment==4)
let off = route.match(MapPoint(116.002,40.001),previous:100,travel:10)
precondition(off.gap>150)
precondition(MapPoint.gps(0,0) == MapPoint(0,0))
let beijing = MapPoint.gps(116.404,39.915)
precondition(abs(beijing.lon-116.410244)<0.00001 && abs(beijing.lat-39.916404)<0.00001)
precondition(turnGlyph("向左前方行驶")=="↖" && turnGlyph("向右转")=="→" && turnGlyph("掉头")=="↶")
precondition((try? path([";na,n;"]))==nil)
let crlf = "\r\n"
func http(_ head: String,_ body: String) -> Data {
    Data(("HTTP/1.1 200 OK" + crlf + head + crlf + crlf + body).utf8)
}
let plain = try NavigationCellular.body(http("Content-Length: 2","ok"))
let chunked = try NavigationCellular.body(http("Transfer-Encoding: chunked","2\r\nok\r\n0\r\n\r\n"))
precondition(plain==Data("ok".utf8) && plain==chunked)
precondition((try? NavigationCellular.body(http("Content-Length: 3","ok")))==nil)
precondition((try? NavigationCellular.body(http("Transfer-Encoding: chunked","5\r\nok")))==nil)
print("Passed navigation geometry, crossing, return leg, coordinate conversion, invalid route and cellular response tests")

let baidu = NavigationProvider.baidu, amap = NavigationProvider.amap
let origin = MapPoint(116.4,39.9), end = MapPoint(116.42,39.91)
let local = try baidu.search("车站",near:origin)
precondition(local.path == "/place/v3/around" && local.params["location"] == "39.900000,116.400000" && local.params["coord_type"] == "2")
let city = try baidu.search("车站",near:nil,city:"成都")
precondition(city.path == "/place/v3/region" && city.params["region"] == "成都" && city.params["ret_coordtype"] == "gcj02ll")
precondition((try? baidu.search("车站",near:nil)) == nil)
precondition(amap.service == "NinebotDashX.AMap" && amap.history == "nav.recent" && baidu.service != amap.service && baidu.history != amap.history)
let electric = baidu.directions(from:origin,to:end,bicycle:false)
precondition(electric.params["origin"] == origin.latitudeFirst && electric.params["destination"] == end.latitudeFirst)
precondition(electric.params["riding_type"] == "1" && electric.params["ret_coordtype"] == "gcj02")
precondition(baidu.directions(from:origin,to:end,bicycle:true).params["riding_type"] == "0")
precondition(amap.directions(from:origin,to:end,bicycle:false).params["origin"] == origin.query)
precondition(baidu.tile(at:origin).params["center"] == origin.query && baidu.tile(at:origin).params["coordtype"] == "gcj02ll")
let pois = try baidu.json(Data(#"{"status":0,"results":[{"name":"西门","location":{"lat":39.91,"lng":116.42},"city":"北京"},{"name":"缺坐标"}]}"#.utf8))
let found = baidu.places(pois)
precondition(found.count == 1 && found[0].location == end.query)
let bd = try baidu.json(Data(#"{"status":0,"result":{"routes":[{"duration":181,"steps":[{"name":"测试路","turn_type":"左前方转弯","path":"116.4,39.9;116.405,39.905"},{"instructions":"<b>右转</b>","path":"116.405,39.905;116.42,39.91"}]}]}}"#.utf8))
let parsed = try baidu.route(bd)
precondition(parsed.points.first == origin && parsed.points.last == end && parsed.steps.count == 2 && parsed.seconds == 181)
precondition(turnGlyph(parsed.steps[0].action) == "↖" && parsed.steps[1].action == "右转")
precondition((try? baidu.json(Data(#"{"status":302}"#.utf8))) == nil)
precondition((try? baidu.json(Data(#"{"status":"1"}"#.utf8))) == nil)
precondition((try? baidu.route(["result":["routes":[]]])) == nil)
print("Passed Baidu and AMap request, coordinate, POI, credential namespace, route and error checks")

let destinationText = "朝阳 A+B & C#东门?一号"
for provider in NavigationProvider.allCases {
    let url = provider.carURL(destination: "  "+destinationText+"  ", origin: MapPoint(116.2,39.7))
    let uri = URLComponents(url:url,resolvingAgainstBaseURL:false)!
    let params = Dictionary(uniqueKeysWithValues: uri.queryItems!.map { ($0.name,$0.value!) })
    precondition(params[provider == .amap ? "dname" : "destination"] == destinationText)
    precondition(uri.fragment == nil && !url.absoluteString.contains("+"))
    if provider == .amap { precondition(uri.host == "path" && params["t"] == "0") }
    else { precondition(uri.path == "/direction" && params["origin"] == "39.700000,116.200000" && params["mode"] == "driving") }
    precondition(!provider.carURL(destination:"  ").absoluteString.contains("direction"))
}
let suite = "test.nav.mapMode."+UUID().uuidString
let defaults = UserDefaults(suiteName:suite)!
precondition(NavigationMapMode.saved(in:defaults) == .flat)
defaults.set(true,forKey:"nav.simple")
precondition(NavigationMapMode.saved(in:defaults) == .simple)
for mode in NavigationMapMode.allCases {
    defaults.set(mode.rawValue,forKey:"nav.mapMode")
    precondition(NavigationMapMode.saved(in:defaults) == mode)
}
defaults.removePersistentDomain(forName:suite)
print("Passed car destination escaping, free cruise and map mode migration")

for provider in NavigationProvider.allCases {
    for name in ["", "望京 SOHO"] {
        let parts = URLComponents(url: provider.carURL(destination: name), resolvingAgainstBaseURL: false)!
        precondition(parts.scheme == (provider == .baidu ? "baidumap" : "iosamap"))
        precondition(parts.queryItems?.contains { ["key", "ak"].contains($0.name) } != true)
    }
}
print("Passed native provider launch URL checks for both map apps")
