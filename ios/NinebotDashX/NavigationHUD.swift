import UIKit
import CoreText


struct GuidanceFrame {
    var mapMode = NavigationMapMode.flat
    var simple: Bool { mapMode == .simple }
    var arrived = false, near = false, offRoute = false
    var arrow = "↑", road = "", next = 0.0, remaining = 0.0, eta: Date?
    var center = MapPoint(0,0), bearing = 0.0, line = [MapPoint]()
    var headingUp = true
    var travelHeading: Double?
    var mapCameraDegrees = 0.0
    var travelAngle: CGFloat { travelHeading.map { $0 * .pi / 180 } ?? bearing }
    var mapAngle: CGFloat { headingUp ? travelAngle : 0 }
    var car = false
    var carImage: UIImage?, carPin: CGPoint?
    var carNotice = ""
    var carImageCaption: String?
    static let mapRect = CGRect(x: 12, y: 49, width: 218, height: 216)
    var baiduMap = false
    var image: UIImage?, imageCenter: MapPoint?, accuracy: Double?
    var active = false, bicycle = false
    var minutes: Int? { eta.map { max(0,Int(ceil($0.timeIntervalSinceNow/60))) } }
    var turn: String {
        ["←":"左转","→":"右转","↖":"向左前方","↗":"向右前方","↙":"向左后方","↘":"向右后方","↶":"掉头"][arrow] ?? "直行"
    }
    static func preview(mode: NavigationMapMode, elapsed:Double = 0) -> Self {
        var f = Self()
        f.active = true; f.mapMode = mode; f.arrow = "←"; f.next = 150
        f.road = "望京街"; f.remaining = 2900; f.eta = Date().addingTimeInterval(480)
        f.center = MapPoint(116.4,39.9)
        f.line = [f.center,MapPoint(116.4,39.90135),MapPoint(116.398,39.90135)]
        if elapsed > 0 {
            let phase = elapsed.truncatingRemainder(dividingBy:90)
            f.next = 10 * max(1,ceil((360-phase*3.9)/10))
            f.remaining = 2900 + f.next
            f.eta = Date().addingTimeInterval(ceil(f.remaining/360)*60)
            f.line[1] = MapPoint(f.center.lon, f.center.lat+f.next/111_320)
            f.line[2] = MapPoint(f.center.lon-0.002,f.line[1].lat)
        }
        return f
    }
}

extension RidePanel {
    func navigationHUD(_ guidance: GuidanceFrame?, showsNavigation: Bool) {
        let f = guidance ?? GuidanceFrame()
        c.background(.black,tintOpacity:0.78)
        if showsNavigation {
            if f.car { drawCarMap(f) }
            else { navMap(f) }
        }
        for (x,sign): (CGFloat,CGFloat) in [(257,1),(591,-1)] {
            let y = 236 - 150*fraction
            stroke([(x,84),(x,236)],rgb(0x26303c),3)
            stroke([(x,84),(x,115)],rgb(0x733247),3)
            for i in 0...8 {
                let tick = 236-CGFloat(i)*18.75
                stroke([(x,tick),(x+sign*(i%2 == 0 ? 15:10),tick)],tick >= y ? aqua : rgb(0x505866),2)
            }
            stroke([(x,y),(x,236)],aqua,3)
            let tip = x+sign*20
            poly([(tip,y),(tip-sign*8,y-5),(tip-sign*8,y+5)],.white)
        }
        type(speed,278,102,292,117,.white,.center,italic:true,weight:.black,glow:aqua.withAlphaComponent(0.53))
        type("K M / H",360,240,128,12,muted,.center,italic:true)
        navWing()
        let motor = meter.watts
        let value = motor.map { String(format:"%.0f",$0) } ?? String(format:"%.2f",s.longitudinalG)
        navNumber(value,unit:motor == nil ? "G":"W",x:270,y:337,w:308,h:motor == nil ? 42:47,align:.center,color:(motor ?? 0) < 0 ? green:.white)
        type(motor == nil ? "纵向加速度" : (motor ?? 0)<0 ? "动能回收" : String(format:"实时功率 · 峰值 %.0fW",s.peakPowerWatts),264,407,320,12,muted,.center)
        type("里程",24,380,98,12,muted)
        navNumber(String(format:"%.1f",s.displayedTripDistanceKm),unit:"km",x:24,y:408,w:121,h:23,align:.left)
        type("极速",161,380,85,12,muted); type(peak,161,408,97,23,gold,italic:true)
        let pct = s.batteryPercent ?? s.phonePercent
        type(s.batteryPercent == nil ? "手机电量":"车电",576,380,111,12,muted,.right)
        type(pct.map { "\($0)%" } ?? "—",570,408,117,23,green,.right,italic:true)
        rect(593,436,94,3,rgb(0x1c2530),1.5)
        if let pct { rect(593,436,94*CGFloat(min(100,max(0,pct)))/100,3,green,1.5) }
        type(s.vehicleRangeKm == nil ? "均速":"续航",729,380,94,12,muted,.right)
        navNumber(s.vehicleRangeKm.map { String(format:"%.1f",$0) } ?? mean,unit:s.vehicleRangeKm == nil ? "km/h":"km",x:703,y:408,w:120,h:23,align:.right,color:s.vehicleRangeKm == nil ? aqua:.white)
        dot(29,455,3.5,s.isSimulated ? rgb(0xa579ff) : s.hasGPSFix ? green : muted)
        let accuracy = f.accuracy.map { " · ±\(Int($0.rounded()))m" } ?? ""
        type(s.isSimulated ? "模拟 · 均速 " + mean : s.hasGPSFix ? "定位" + accuracy : "等待定位",41,449,185,11,muted)
        let details = [s.batteryVoltage.map { String(format:"%.1fV",$0) },heading == "—" ? nil:heading].compactMap { $0 }
        type(details.joined(separator:" · "),609,449,214,11,muted,.right)
    }

    private func drawCarMap(_ f: GuidanceFrame) {
        let box = GuidanceFrame.mapRect
        let ctx = c.ctx
        ctx.saveGState()
        ctx.addPath(UIBezierPath(roundedRect: box, cornerRadius: 8).cgPath); ctx.clip()
        ctx.setFillColor(rgb(0x0c151d).cgColor); ctx.fill(box)
        if let image = f.carImage {
            let scale = min(box.width / image.size.width, box.height / image.size.height)
            let w = image.size.width * scale, h = image.size.height * scale
            let fit = CGRect(x: box.midX - w/2, y: box.midY - h/2, width: w, height: h)
            image.draw(in: fit)
            if let caption = f.carImageCaption {
                rect(box.minX, box.maxY - 20, box.width, 20, UIColor.black.withAlphaComponent(0.8))
                type(caption, box.minX + 5, box.maxY - 18, box.width - 10, 13, .white, .center)
            }
            if let pin = f.carPin {
                let x = fit.minX + pin.x * fit.width, y = fit.minY + pin.y * fit.height
                positionMarker(at:CGPoint(x:x,y:y), angle:f.travelHeading.map { ($0-f.mapCameraDegrees) * .pi/180 })
                if f.simple {
                    rect(box.minX,box.minY,box.width,40,UIColor.black.withAlphaComponent(0.78))
                    type("自由巡航",box.minX+8,box.minY+7,110,23,.white)
                    type(heading,box.midX+5,box.minY+12,90,16,aqua,.right)
                }
            }
        } else {
            type(f.carNotice, box.minX + 5, box.midY - 9, box.width - 10, 16, muted, .center)
        }
        ctx.restoreGState()
    }

    private func positionMarker(at point: CGPoint, angle: CGFloat?) {
        guard let angle else { dot(point.x,point.y,6.5,.white); dot(point.x,point.y,4.5,aqua); return }
        let ctx = c.ctx
        ctx.saveGState(); ctx.translateBy(x:point.x,y:point.y); ctx.rotate(by:angle)
        poly([(0,-10),(-9,10),(0,6),(9,10)],aqua)
        poly([(0,-5),(-5,6),(0,3),(5,6)],.white)
        ctx.restoreGState()
    }

    private func navNumber(_ number: String,unit: String,x:CGFloat,y:CGFloat,w:CGFloat,h:CGFloat,align:NSTextAlignment,color:UIColor = .white) {
        func width(_ text:String,_ height:CGFloat) -> CGFloat {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.font:UIFont.systemFont(ofSize:height,weight:.black)]))
            let bounds = CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
            return ceil(height*(bounds.width/max(bounds.height,1)+0.17))
        }
        let uw = width(unit,h*0.43), nw = width(number,h), gap:CGFloat = h*0.16
        let scale = min(1,w/(nw+uw+gap)), group = (nw+uw+gap)*scale
        let left = x+(align == .right ? w-group : align == .center ? (w-group)/2:0)
        type(number,left,y,nw*scale,h,color,.center,italic:true,weight:.black,glow:h>32 ? aqua.withAlphaComponent(0.5):nil)
        type(unit,left+(nw+gap)*scale,y+h*0.55,uw*scale,h*0.43,muted,.left,italic:true)
    }
    private func navWing() {
        func ridge(_ dx:CGFloat)->CGFloat { 275+83*pow(abs(dx)/407,1.32) }
        func thickness(_ dx:CGFloat)->CGFloat { 22-16*abs(dx)/407 }
        func band(_ a:CGFloat,_ b:CGFloat)->CGPath {
            let top = (0...20).map { i -> (CGFloat,CGFloat) in
                let dx = a+(b-a)*CGFloat(i)/20; return (424+dx,ridge(dx))
            }
            return path(top+top.reversed().map { ($0.0,$0.1+thickness($0.0-424)) })
        }
        c.fillPath(band(-407,407),color:rgb(0x18202e))
        for (a,b) in [(-407.0,-318.0),(318.0,407.0)] { c.fillPath(band(a,b),color:rgb(0x63283c)) }
        let top = (-20...20).map { i -> (CGFloat,CGFloat) in let dx = CGFloat(i)*407/20; return (424+dx,ridge(dx)) }
        stroke(top,rgb(0x298393),1.5)
        let level = meter.watts == nil ? min(1,abs(s.longitudinalG)) : max(meter.output,meter.recovery)
        let dx = 407*level
        guard dx>1 else { return }
        let color = meter.recovery>0 ? green : mix(aqua,red,CGFloat(max(0,(level-0.68)/0.32)))
        let shape = band(-dx,dx)
        c.ctx.saveGState(); c.ctx.setShadow(offset:.init(width:0,height:6),blur:12,color:color.withAlphaComponent(0.32).cgColor)
        c.fillPath(shape,color:color); c.ctx.restoreGState()
        gradient(shape,.init(x:424-dx,y:0),.init(x:424+dx,y:0),[color,mix(color,.white,0.77),color])
        for d in [-dx,dx] { rect(423+d,ridge(d)-1,2,thickness(d)+2,.white) }
    }
    private func turnArrow(_ glyph:String,x:CGFloat,y:CGFloat,scale:CGFloat,large:Bool) {
        if glyph != "←" && glyph != "→" {
            type(glyph,x,y,32*scale,38*scale,aqua,.center,glow:large ? aqua.withAlphaComponent(0.6):nil)
            return
        }
        let ctx = c.ctx
        ctx.saveGState(); ctx.translateBy(x:x,y:y); ctx.scaleBy(x:scale,y:scale)
        if glyph == "→" { ctx.translateBy(x:32,y:0); ctx.scaleBy(x:-1,y:1) }
        let turn = path([(27,36),(27,14),(3,14),(14,3)],close:false)
        let head = path([(3,14),(14,25)],close:false)
        ctx.setLineJoin(.round)
        if large { ctx.setShadow(offset:.zero,blur:5,color:aqua.cgColor) }
        for shape in [turn,head] {
            if large { c.strokePath(shape,color:rgb(0x10515a),width:8,cap:.round) }
            c.strokePath(shape,color:aqua,width:4.5,cap:.round)
        }
        ctx.restoreGState()
    }
    // Approximate a pitched ground plane in horizontal strips on the CPU.
    // Tile geometry and the route use the same transform; labels stay upright.
    private func drawGround(pitched: Bool, anchor: CGPoint, bearing: CGFloat, draw: () -> Void) {
        let ctx = c.ctx
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: anchor.x, y: anchor.y)
        guard pitched else { ctx.rotate(by: -bearing); draw(); return }
        let box = GuidanceFrame.mapRect.offsetBy(dx: -anchor.x, dy: -anchor.y)
        let bands = 16
        for i in 0..<bands {
            let top = box.minY + box.height * CGFloat(i) / CGFloat(bands)
            let bottom = box.minY + box.height * CGFloat(i+1) / CGFloat(bands)
            let a = top / (0.72 + top/440), b = bottom / (0.72 + bottom/440)
            let sy = (bottom-top)/(b-a), sx = 1/(1-(a+b)/880)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: box.minX, y: top, width: box.width, height: bottom-top))
            ctx.translateBy(x: 0, y: top-a*sy)
            ctx.scaleBy(x: sx, y: sy)
            ctx.rotate(by: -bearing)
            draw()
            ctx.restoreGState()
        }
    }

    private func navMap(_ f:GuidanceFrame) {
        let ctx = c.ctx, viewport = GuidanceFrame.mapRect
        ctx.saveGState(); ctx.clip(to:viewport); defer { ctx.restoreGState() }
        let center = CGPoint(x:117,y:205)
        if !f.simple || !f.active {
            let angle = f.mapAngle
            let scale = max(0.15,cos(f.center.lat * .pi/180)*(f.baiduMap ? 1 : 1.19432857))
            func xy(_ p:MapPoint)->CGPoint { let d = p.offset(from:f.center); return .init(x:d.east/scale,y:-d.north/scale) }
            let route = CGMutablePath()
            if let first = f.line.first { route.move(to:xy(first)); for point in f.line.dropFirst() { route.addLine(to:xy(point)) } }
            drawGround(pitched: f.mapMode == .perspective, anchor: center, bearing: angle) {
                if let image = f.image, let origin = f.imageCenter, origin.meters(to:f.center)<170 {
                    let p = xy(origin); image.draw(in:.init(x:p.x-256,y:p.y-256,width:512,height:512))
                } else {
                    for r:CGFloat in [44,85] { arc(0,0,r,298,422,rgb(0x103945),1.5) }
                    stroke([(-100,0),(100,0)],rgb(0x103945)); stroke([(0,-150),(0,90)],rgb(0x103945))
                }
                c.strokePath(route,color:aqua.withAlphaComponent(0.40),width:8,cap:.round)
                c.strokePath(route,color:aqua,width:4,cap:.round)
                c.strokePath(route,color:.white,width:1,cap:.round)
            }
            if f.baiduMap, f.image != nil, let origin = f.imageCenter, origin.meters(to:f.center)<170 {
                type("© 百度地图",16,222,100,10,muted)
            }
            positionMarker(at:center, angle:f.travelAngle-angle)
            let north = angle
            type("N",111-70*sin(north),199-70*cos(north),13,10,rgb(0xff6576),.center)
        }
        let shade = UIColor.black.withAlphaComponent(0.93)
        gradient(CGPath(rect:.init(x:12,y:49,width:218,height:92),transform:nil),.init(x:0,y:53),.init(x:0,y:140),[shade,.clear])
        gradient(CGPath(rect:.init(x:12,y:227,width:218,height:38),transform:nil),.init(x:0,y:227),.init(x:0,y:262),[.clear,shade])
        rect(17,49,29,2,aqua.withAlphaComponent(0.65)); rect(189,49,29,2,aqua.withAlphaComponent(0.65))
        let distance = f.next < 1000 ? "\(Int(f.next.rounded()))米" : String(format:"%.1f公里",f.next/1000)
        let title = !f.active ? "自由巡航" : f.arrived ? "已到达终点" : f.near ? "即将到达" : f.offRoute ? "偏航重算" : distance
        let road = f.road.contains(f.turn) ? f.road : [f.turn,f.road].filter { !$0.isEmpty }.joined(separator:" ")
        let arrow = f.active ? f.arrow : "↑"
        if f.simple && f.active {
            turnArrow(f.offRoute ? "…" : arrow,x:77,y:68,scale:2.1,large:true)
            type(title,18,164,194,36,.white,.center)
            rect(71,213,89,1,rgb(0x24515b))
            type(String(format:"余 %.1fkm",f.remaining/1000),17,231,196,21,aqua,.center)
            return
        } else {
            turnArrow(arrow,x:14,y:67,scale:1,large:false)
            type(title,59,60,156,27,.white)
            let shortRoad = road.count > 9 ? String(road.prefix(8))+"…" : road
            type(f.active ? shortRoad : "航向 "+heading,59,97,149,16,.white)
        }
        type(f.active ? String(format:"余 %.1fkm",f.remaining/1000) : f.bicycle ? "自行车模式":"电动车模式",16,248,108,12,muted)
        let eta = f.minutes.map { $0<60 ? "约\($0)分":"约\($0/60)时\($0%60)分" } ?? ""
        type(f.active ? eta : "待设导航",129,248,89,12,f.active ? aqua:muted,.right)
    }
}
