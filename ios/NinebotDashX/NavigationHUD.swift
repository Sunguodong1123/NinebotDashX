import UIKit

struct GuidanceFrame {
    var simple = false, arrived = false, near = false, offRoute = false
    var arrow = "↑", road = "", next = 0.0, remaining = 0.0, eta: Date?
    var center = MapPoint(0,0), bearing = 0.0, line = [MapPoint]()
    var image: UIImage?, imageCenter: MapPoint?
    var active = false
    static func preview(simple: Bool) -> Self {
        var f = Self()
        f.active = true; f.simple = simple; f.arrow = "←"; f.next = 120
        f.road = "左转 · 示例路口"; f.remaining = 3200; f.eta = Date().addingTimeInterval(720)
        f.center = MapPoint(116.4,39.9)
        f.line = [f.center,MapPoint(116.4,39.90108),MapPoint(116.398,39.90108)]
        return f
    }
}


extension DashCanvas {
    func navigationHUD(_ live: GuidanceFrame?, telemetry s: TelemetrySnapshot) {
        let f = live ?? GuidanceFrame(), cyan = UIColor(red:0.18,green:0.87,blue:0.97,alpha:1)
        let dim = UIColor(white:0.73,alpha:1)
        func label(_ t: String,_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ size: CGFloat,_ color: UIColor,_ heavy: Bool = false) {
            let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byTruncatingTail
            (t as NSString).draw(in:CGRect(x:x,y:y,width:w,height:h),withAttributes:[
                .font:UIFont.monospacedDigitSystemFont(ofSize:size,weight:heavy ? .heavy : .medium),
                .foregroundColor:color,.paragraphStyle:p])
        }
        func distance(_ m: Double) -> String { m < 1000 ? "\(Int(m.rounded())) m" : String(format:"%.1f km",m/1000) }
        background(UIColor(red:0.019,green:0.043,blue:0.064,alpha:1),tintOpacity:0.76)
        let viewport = CGRect(x:14,y:63,width:268,height:265)
        ctx.saveGState(); ctx.clip(to:viewport); fill(viewport,color:.black)
        if !f.simple {
            ctx.saveGState(); ctx.translateBy(x:148,y:233); ctx.rotate(by:-f.bearing)
            let mpp = max(0.15,cos(f.center.lat * .pi/180)*1.19432857)
            func xy(_ p: MapPoint) -> CGPoint { let d = p.offset(from:f.center); return CGPoint(x:d.east/mpp,y:-d.north/mpp) }
            if let img = f.image, let center = f.imageCenter, center.meters(to:f.center)<170 {
                let c = xy(center); img.draw(in:CGRect(x:c.x-256,y:c.y-256,width:512,height:512))
                fill(CGRect(x:-420,y:-420,width:840,height:840),color:UIColor.black.withAlphaComponent(0.58))
            } else {
                ctx.setStrokeColor(cyan.withAlphaComponent(0.18).cgColor); ctx.setLineWidth(1)
                for v in stride(from:-400,through:400,by:32) {
                    ctx.move(to:CGPoint(x:v,y:-400));ctx.addLine(to:CGPoint(x:v,y:400))
                    ctx.move(to:CGPoint(x:-400,y:v));ctx.addLine(to:CGPoint(x:400,y:v))
                }
                ctx.strokePath()
            }
            let route = CGMutablePath()
            if let first = f.line.first { route.move(to:xy(first)); for p in f.line.dropFirst() { route.addLine(to:xy(p)) } }
            strokePath(route,color:cyan,width:6,cap:.round)
            ctx.restoreGState()
            let marker = UIBezierPath(); marker.move(to:CGPoint(x:148,y:219)); marker.addLine(to:CGPoint(x:138,y:245));marker.addLine(to:CGPoint(x:148,y:240));marker.addLine(to:CGPoint(x:158,y:245));marker.close()
            fillPath(marker.cgPath,color:.white)
        }
        if f.active {
            if f.arrived || f.near {
                fill(CGRect(x:14,y:66,width:268,height:58),color:UIColor.black.withAlphaComponent(0.82))
                label(f.arrived ? "已到达终点" : "即将到达终点",18,f.simple ? 153 : 74,260,50,31,.white,true)
            } else {
                let arrow = f.offRoute ? "…" : f.arrow
                if f.simple {
                    label(arrow,18,71,260,139,108,cyan,true)
                    label(f.offRoute ? "正在重算" : distance(f.next),18,202,260,64,46,.white,true)
                } else {
                    fill(CGRect(x:14,y:63,width:268,height:85),color:UIColor.black.withAlphaComponent(0.80))
                    label(arrow,18,64,69,67,47,cyan,true)
                    label(f.offRoute ? "偏航重算" : distance(f.next),87,65,190,49,36,.white,true)
                    label(f.road,19,115,259,32,21,.white)
                }
            }
            if !(f.simple && (f.near || f.arrived)) {
                fill(CGRect(x:14,y:292,width:268,height:36),color:UIColor.black.withAlphaComponent(0.84))
                var footer = String(format:"剩余 %.1f km",f.remaining/1000)
                if !f.simple, let eta = f.eta { footer += "  " + eta.formatted(date:.omitted,time:.shortened) }
                label(footer,16,296,264,30,19,.white)
            }
        } else { label("雷达巡航",18,78,260,40,23,cyan,true) }
        ctx.restoreGState()
        label("NAV HUD",325,68,200,41,24,cyan,true)
        label(String(format:"%.0f",s.speedKph),282,108,282,128,100,.white,true)
        label("km/h",322,226,203,38,23,dim)
        let power = s.vehiclePowerWatts.map { String(format:"%.0f W",$0) } ?? String(format:"%+.2f G",s.longitudinalG)
        label(power,289,279,267,55,35,cyan,true)
        let wing = CGMutablePath(); wing.move(to:CGPoint(x:26,y:366));wing.addLine(to:CGPoint(x:352,y:344));wing.addLine(to:CGPoint(x:424,y:361));wing.addLine(to:CGPoint(x:496,y:344));wing.addLine(to:CGPoint(x:822,y:366))
        strokePath(wing,color:cyan,width:3)
        let values = [("里程",String(format:"%.2f km",s.tripDistanceKm)),("极速",String(format:"%.1f km/h",s.maxSpeedKph)),
                      ("车电",s.batteryPercent.map { "\($0)%" } ?? "—"),("续航",StockVehicleReadings.rangeText(s.vehicleRangeKm))]
        for (i,item) in values.enumerated() { let x = CGFloat(i)*207+10
            label(item.0,x,382,202,30,18,dim);label(item.1,x,415,202,50,30,.white,true)
        }
    }
}
