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
