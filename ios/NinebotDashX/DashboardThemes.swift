import CoreText
import UIKit

enum DashboardTheme: String, CaseIterable, Identifiable {
    case sport, trackpro, daylight, bmwSport, hyperdrive, firefly, blade, kinetik, virtualCockpit, navHUD, warpTunnel
    var id: String { rawValue }
    private var labels: (String, String) {
        switch self {
        case .navHUD: return ("战机导航", "路线地图 · 大箭头")
        case .sport: return ("运动霓虹", "霓虹圆弧")
        case .trackpro: return ("赛道遥测", "赛道转速条")
        case .daylight: return ("极简高亮", "强光白底")
        case .bmwSport: return ("宝马运动", "宝马 TFT 运动")
        case .hyperdrive: return ("超维引擎", "曲速反应堆")
        case .firefly: return ("流萤·萨姆", "Live2D 萨姆")
        case .blade: return ("锋线竞速", "折线功率条")
        case .kinetik: return ("动能竞速", "中置功率环")
        case .virtualCockpit: return ("超跑座舱", "金属红针表盘")
        case .warpTunnel: return ("曲速穿梭", "3D 曲速隧道 · 等离子推进")
        }
    }
    var title: String { labels.0 }
    var subtitle: String { labels.1 }
    var isContinuousDynamic: Bool { self == .warpTunnel }

    var tireReadingsFrame: CGRect {
        switch self {
        case .sport: return CGRect(x: 318, y: 421, width: 196, height: 44)
        case .navHUD: return CGRect(x: 326, y: 421, width: 196, height: 44)
        case .trackpro: return CGRect(x: 412, y: 278, width: 178, height: 43)
        case .daylight: return CGRect(x: 622, y: 412, width: 182, height: 43)
        case .bmwSport: return CGRect(x: 228, y: 244, width: 180, height: 40)
        case .hyperdrive: return CGRect(x: 160, y: 415, width: 196, height: 45)
        case .firefly: return CGRect(x: 20, y: 373, width: 184, height: 39)
        case .blade: return CGRect(x: 628, y: 416, width: 182, height: 44)
        case .kinetik: return CGRect(x: 228, y: 373, width: 190, height: 38)
        case .virtualCockpit: return CGRect(x: 103, y: 430, width: 172, height: 40)
        case .warpTunnel: return CGRect(x: 324, y: 411, width: 200, height: 39)
        }
    }

    func draw(on canvas: DashCanvas, snapshot: TelemetrySnapshot,
              showsNavigation: Bool, reference: NinebotThemeRenderer) {
        let panel = RidePanel(c: canvas, s: snapshot)
        if self == .firefly {
            panel.firefly()
        } else {
            reference.draw(self, on: canvas, snapshot: snapshot)
            if self == .navHUD && showsNavigation {
                panel.drawNavigationMap(canvas.guidance ?? GuidanceFrame())
            }
        }
        if self != .firefly && snapshot.speedEffects.intensity > 0 {
            panel.drawSpeedSweep(for: self, progress: snapshot.speedEffects.sweep,
                                 strength: 0.9 * snapshot.speedEffects.intensity)
        }
        if let progress = snapshot.speedEffects.recordProgress {
            panel.drawSpeedSweep(for: self, progress: progress)
        }
        if snapshot.stockVehicle.tires.hasSamples {
            panel.drawTireReadings(in: tireReadingsFrame, light: self == .daylight)
        }
    }

}

func rgb(_ value: Int) -> UIColor {
    UIColor(red: CGFloat((value >> 16) & 255)/255, green: CGFloat((value >> 8) & 255)/255,
            blue: CGFloat(value & 255)/255, alpha: 1)
}

struct RidePanel {
    let c: DashCanvas
    let s: TelemetrySnapshot
    let meter: MotorPowerGauge
    init(c: DashCanvas, s: TelemetrySnapshot) {
        self.c = c
        self.s = s
        self.meter = MotorPowerGauge(s)
    }
    let muted = rgb(0xa7b4cb), aqua = rgb(0x0bd3f0), green = rgb(0x30e694)
    let orange = rgb(0xffa63d), magenta = rgb(0xf13561), red = rgb(0xff243a)
    let lime = rgb(0x94e531), gold = rgb(0xffbf29)
    var top: Int { SpeedometerScale.maximum(for: s.dialLimit) }
    var fraction: CGFloat { min(1,max(0, s.speedKph / Double(top))) }
    var speed: String { String(format: "%.0f", s.speedKph) }
    var trip: String { String(format: "%.2f", s.displayedTripDistanceKm) }
    var peak: String { String(format: "%.1f", s.maxSpeedKph) }
    var mean: String { String(format: "%.1f", s.avgSpeedKph) }
    var charge: String { s.batteryPercent.map { "\($0)%" } ?? "—" }
    var range: String { StockVehicleReadings.rangeText(s.vehicleRangeKm) }
    var peakPower: String { s.peakPowerWatts > 0 || s.vehiclePowerWatts != nil ? formatPower(s.peakPowerWatts) : "—" }
    var regen: String { s.peakRegenWatts > 0 || s.vehiclePowerWatts != nil ? formatPower(-abs(s.peakRegenWatts)) : "—" }
    var heading: String {
        guard s.hasGPSFix || s.isSimulated else { return "—" }
        let d = (Int(s.headingDegrees.rounded()) % 360 + 360) % 360
        return "\(["N","NE","E","SE","S","SW","W","NW"][((d+22)/45)%8]) \(d)°"
    }
    var source: String { s.isSimulated ? "模拟骑行" : s.speedSource.rawValue }
    var drive: String { meter.level.chineseName }
    var driveInk: UIColor {
        switch meter.level {
        case .unavailable, .idle: return muted
        case .recovery: return green
        case .eco: return rgb(0xb7e897)
        case .sport: return gold
        case .boost: return rgb(0xff7832)
        case .maximum: return rgb(0xff3882)
        }
    }

    func heat(at fraction: CGFloat) -> UIColor {
        let t = min(1,max(0,fraction))*4
        if t < 1 { return mix(aqua,rgb(0xa8eaa4),t) }
        if t < 2 { return mix(rgb(0xa8eaa4),gold,t-1) }
        if t < 3 { return mix(gold,rgb(0xff693a),t-2) }
        return mix(rgb(0xff693a),rgb(0xff337d),t-3)
    }
    var time: String {
        let t = Int(max(0, s.displayedTripDurationSec))
        return t < 3600 ? String(format: "%02d:%02d",t/60,t%60) : String(format: "%d:%02d:%02d",t/3600,t/60%60,t%60)
    }
    var phase: CGFloat { s.timestamp.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) }
    /// A highlight travels through the active redline section of an existing scale.
    func redlineColor(at position: CGFloat, normal: UIColor) -> UIColor {
        let effects = s.speedEffects
        let start = SpeedEffectsFrame.redlineStart
        guard effects.intensity > 0, fraction > start, position >= start, position <= fraction else { return normal }
        let location = (position-start)/(fraction-start)
        let distance = abs(location-effects.sweep)
        let wave = max(0, 1-min(distance,1-distance)*3.0)
        let hot = mix(red, rgb(0xffcf92), wave*wave)
        return mix(normal, hot, effects.intensity*(0.48+0.52*wave))
    }


    // These two themes use their main scale for power. Keep the redline on the speed digits.

    func drawSpeedSweep(for theme: DashboardTheme, progress: CGFloat, strength: CGFloat = 1) {
        let slot: CGRect
        let color: UIColor
        switch theme {
        case .navHUD: slot = CGRect(x:162,y:436,width:75,height:4); color = gold
        case .warpTunnel: slot = CGRect(x:190,y:401,width:58,height:4); color = aqua
        case .bmwSport: slot = CGRect(x:374,y:450,width:151,height:4); color = orange
        case .sport: slot = CGRect(x:630,y:329,width:75,height:4); color = orange
        case .daylight: slot = CGRect(x:716,y:307,width:96,height:4); color = rgb(0xb85207)
        case .trackpro: slot = CGRect(x:202,y:448,width:119,height:4); color = orange
        case .hyperdrive: slot = CGRect(x:721,y:343,width:94,height:4); color = rgb(0xf676bc)
        case .firefly: slot = CGRect(x:315,y:460,width:109,height:4); color = gold
        case .blade: slot = CGRect(x:88,y:334,width:126,height:4); color = rgb(0x74380b)
        case .kinetik: slot = CGRect(x:54,y:169,width:46,height:5); color = magenta
        case .virtualCockpit: slot = CGRect(x:26,y:331,width:84,height:4); color = red
        }
        // A single pass under the record field, without changing its value or geometry.
        let alpha = strength * min(1, max(0, (1-progress)*4))
        let shape = UIBezierPath(roundedRect:slot,cornerRadius:2).cgPath
        c.fillPath(shape,color:color.withAlphaComponent(0.30*alpha))
        let halfWidth = slot.width*0.21
        let x = slot.minX + (slot.width+halfWidth)*progress
        gradient(shape,CGPoint(x:x-halfWidth,y:slot.midY),CGPoint(x:x+halfWidth,y:slot.midY),
                 [.clear,color.withAlphaComponent(alpha),.clear])
    }

    func formatPower(_ p: Double) -> String {
        let text = MotorPowerGauge.display(p)
        return text.number+" "+text.unit
    }

    fileprivate func drawTireReadings(in frame: CGRect, light: Bool) {
        let tires = s.stockVehicle.tires
        let numberInk = light ? rgb(0x101521) : rgb(0xf3f8ff)
        let unitInk = light ? rgb(0x303e55) : rgb(0xc6d4e7)
        let ctx = c.ctx
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: frame)
        if c.wallpaper != nil {
            let shadow = (light ? UIColor.white : .black).withAlphaComponent(0.85)
            ctx.setShadow(offset: .zero, blur: 2, color: shadow.cgColor)
        }
        let wheels = [("F", tires.frontPressureBar, tires.frontTemperatureC),
                      ("R", tires.rearPressureBar, tires.rearTemperatureC)]
        let halfWidth = frame.width / 2
        let groupWidth: CGFloat = 82
        let pressureY = frame.midY - 16
        let temperatureY = frame.midY + 2
        for (index, (label, pressure, temperature)) in wheels.enumerated() {
            let x = frame.minX + CGFloat(index) * halfWidth + (halfWidth - groupWidth) / 2
            let pressureText = pressure.map { String(format: "%.1f", $0) } ?? "—"
            let temperatureText = temperature.map { String(format: "%.0f", $0) } ?? "—"
            type(label, x, frame.midY - 8, 16, 16, numberInk, .center, weight: .black)
            type(pressureText, x + 18, pressureY, 38, 16, numberInk, .right, weight: .black)
            type("bar", x + 59, pressureY + 6, 23, 10, unitInk)
            type(temperatureText, x + 18, temperatureY, 38, 14, numberInk, .right, weight: .heavy)
            type("°C", x + 59, temperatureY + 4, 23, 10, unitInk)
        }
    }

    // Place glyph ink within the design-space rectangle. This keeps the km/h unit
    // independent of digit count and avoids clipping long signed watt readings.
    func type(_ text: String,_ x: CGFloat,_ y: CGFloat,_ width: CGFloat,_ height: CGFloat,
              _ color: UIColor = .white,_ align: NSTextAlignment = .left,
              italic: Bool = false, weight: UIFont.Weight = .heavy, glow: UIColor? = nil, outline: Bool = false) {
        guard width > 0, height > 0, !text.isEmpty else { return }
        let slot = c.themeStyle.slots?["\(Int(floor(x + 0.5))),\(Int(floor(y + 0.5)))"]
        let x = x + CGFloat(slot?.dx ?? 0), y = y + CGFloat(slot?.dy ?? 0)
        let color = slot?.color.flatMap { Int($0, radix: 16) }.map(rgb) ?? color
        if text == "—" {
            let w = min(width, height * 1.05)
            let dx = align == .right ? width-w : align == .center ? (width-w)/2 : 0
            rect(x+dx,y+height*0.47,w,max(1,height*0.08),color)
            return
        }
        let font = UIFont.systemFont(ofSize: height, weight: weight)
        var attrs: [NSAttributedString.Key: Any] = [.font:font,.foregroundColor:color]
        if outline { attrs[.strokeWidth] = 4; attrs[.strokeColor] = color }
        let attributed = NSAttributedString(string:text, attributes:attrs)
        let line = CTLineCreateWithAttributedString(attributed)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard ink.width > 0, ink.height > 0 else { return }
        let shear: CGFloat = italic ? 0.17 : 0
        let bounds = ink.applying(CGAffineTransform(a:1,b:0,c:shear,d:1,tx:0,ty:0))
        let scale = min(height/bounds.height, width/bounds.width)
        let rendered = bounds.width * scale
        let left = x + (align == .center ? (width-rendered)/2 : align == .right ? width-rendered : 0)
        let ctx = c.ctx
        ctx.saveGState()
        if let glow { ctx.setShadow(offset:.zero,blur:9,color:glow.cgColor) }
        ctx.translateBy(x:left-bounds.minX*scale,y:y+(height-ink.height*scale)/2+ink.maxY*scale)
        ctx.scaleBy(x:scale,y:-scale)
        ctx.concatenate(CGAffineTransform(a:1,b:0,c:shear,d:1,tx:0,ty:0))
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line,ctx)
        ctx.restoreGState()
    }
    func rect(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ color: UIColor,_ radius: CGFloat = 0) {
        guard w > 0, h > 0 else { return }
        c.roundedRect(CGRect(x:x,y:y,width:w,height:h),radius:radius,fill:color)
    }
    func card(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ fill: UIColor,_ edge: UIColor,_ r: CGFloat = 14) {
        let frame = CGRect(x:x,y:y,width:w,height:h)
        c.roundedRect(frame,radius:r,fill:fill.withAlphaComponent(c.wallpaper == nil ? 1 : 0.76))
        c.roundedRectStroke(frame,radius:r,color:edge,width:1.3)
    }
    func path(_ points: [(CGFloat,CGFloat)], close: Bool = true) -> CGPath {
        let p = CGMutablePath()
        guard let first = points.first else { return p }
        p.move(to:CGPoint(x:first.0,y:first.1))
        for v in points.dropFirst() { p.addLine(to:CGPoint(x:v.0,y:v.1)) }
        if close { p.closeSubpath() }
        return p
    }
    func poly(_ pts: [(CGFloat,CGFloat)],_ color: UIColor) { c.fillPath(path(pts),color:color) }
    func stroke(_ pts: [(CGFloat,CGFloat)],_ color: UIColor,_ w: CGFloat = 1) { c.strokePath(path(pts,close:false),color:color,width:w) }
    func gradient(_ shape: CGPath,_ start: CGPoint,_ end: CGPoint,_ colors: [UIColor]) {
        let ctx = c.ctx
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),colors:colors.map(\.cgColor) as CFArray,locations:nil) else { return }
        ctx.saveGState(); ctx.addPath(shape); ctx.clip()
        ctx.drawLinearGradient(grad,start:start,end:end,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation]); ctx.restoreGState()
    }
    func pos(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ degrees: CGFloat) -> (CGFloat,CGFloat) {
        let a = (degrees - 90) * .pi / 180
        return (x+r*cos(a),y+r*sin(a))
    }
    func arc(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ a: CGFloat,_ b: CGFloat,_ color: UIColor,_ w: CGFloat) {
        c.arc(center:CGPoint(x:x,y:y),radius:r,startDeg:a,endDeg:b,color:color,width:w)
    }
    func dot(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ color: UIColor) { rect(x-r,y-r,r*2,r*2,color,r) }
    func live(_ x: CGFloat,_ y: CGFloat, heading showHeading: Bool = false, light: Bool = false, pill width: CGFloat = 0) {
        let textInk: UIColor = light ? rgb(0x142031) : .white
        if width > 0 { card(x,y,width,25,light ? rgb(0xf3f5f9) : rgb(0x121b25),light ? rgb(0xd4dbe4) : rgb(0x34464f),13) }
        let px = x + (width > 0 ? 15 : 4)
        dot(px,y+12,4,s.isSimulated ? aqua : s.bleConnected ? lime : muted)
        type(source,px+10,y+6,95,12,textInk)
        if showHeading { type(heading,x+width-100,y+6,86,12,light ? .darkGray : muted,.right) }
    }
    func chart(_ frame: CGRect,_ ink: UIColor) {
        let points = s.speedHistory.suffix(36)
        for i in 0...2 {
            let y = frame.minY+CGFloat(i)*frame.height/2
            c.ctx.saveGState(); c.ctx.setLineDash(phase:0,lengths:[4,5])
            stroke([(frame.minX,y),(frame.maxX,y)],muted.withAlphaComponent(0.22)); c.ctx.restoreGState()
        }
        guard points.count > 1 else { return }
        let p = points.enumerated().map { i,v in
            (frame.maxX-CGFloat(points.count-1-i)*frame.width/35,frame.maxY-min(1,max(0,v/Double(top)))*frame.height)
        }
        if let a = p.first, let b = p.last {
            gradient(path(p+[(b.0,frame.maxY),(a.0,frame.maxY)]),CGPoint(x:0,y:frame.minY),CGPoint(x:0,y:frame.maxY),[ink.withAlphaComponent(0.3),ink.withAlphaComponent(0.02)])
            stroke(p,ink,2.6); dot(b.0,b.1,4,.white)
        }
    }

    func segmentedPowerArc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat,
                           start: CGFloat, zero: CGFloat, end: CGFloat, count: Int, width: CGFloat) {
        let output = meter.output
        let gap: CGFloat = 0.45
        let step = (end-start)/CGFloat(count)
        let tip = zero+output*(end-zero)
        let recoveryTip = zero-meter.recovery*(zero-start)
        // The white dash follows short-term peak output even after the live reading drops.
        for i in 0..<count {
            let a = start+CGFloat(i)*step
            let center = a+step/2
            let positive = center >= zero
            let part = min(1,max(0,(center-zero)/(end-zero)))
            let lit = positive ? output > 0 && a < tip : meter.recovery > 0 && a+step > recoveryTip
            let ink = positive ? heat(at:part) : green
            let ctx = c.ctx
            ctx.saveGState()
            if lit, positive, part > 0.40 {
                let shimmer = meter.level == .maximum ? 0.10*sin(phase*6*CGFloat.pi) : 0
                ctx.setShadow(offset:.zero,blur:3+7*part,color:ink.withAlphaComponent(0.40+0.35*part+shimmer).cgColor)
            }
            arc(x,y,r,a+gap,a+step-gap,lit ? ink : rgb(0x22252c),width)
            ctx.restoreGState()
        }
        if meter.hold > output+0.012 {
            let angle = zero+meter.hold*(end-zero)
            arc(x,y,r,angle-1.7,angle+1.7,.white,width)
        }
        stroke([pos(x,y,r-width*0.9,zero),pos(x,y,r+width*0.65,zero)],muted,1.8)
    }

    /// Keep units on the baseline in a smaller face, as on the five-inch display.
    func inlinePower(_ x: CGFloat,_ y: CGFloat,_ width: CGFloat,_ height: CGFloat,
                     align: NSTextAlignment, color: UIColor) {
        let text = MotorPowerGauge.display(meter.watts)
        guard meter.watts != nil else { type("—",x,y,width,height,muted,align); return }
        let unitHeight = height*0.52
        func glyphWidth(_ string: String,_ size: CGFloat) -> CGFloat {
            let font = UIFont.systemFont(ofSize:size,weight:.heavy)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:string,attributes:[.font:font]))
            let bounds = CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
            return bounds.width*size/max(1,bounds.height)
        }
        let numberWidth = glyphWidth(text.number,height)
        let unitWidth = glyphWidth(text.unit,unitHeight)
        let scale = min(1,width/(numberWidth+unitWidth+4))
        let w = (numberWidth+unitWidth+4)*scale
        let left = x+(align == .right ? width-w : (width-w)/2)
        type(text.number,left,y,numberWidth*scale,height,color,.left)
        type(text.unit,left+(numberWidth+4)*scale,y+height-unitHeight,unitWidth*scale,unitHeight,driveInk)
    }
    func mix(_ a:UIColor,_ b:UIColor,_ t:CGFloat)->UIColor {
        var r:CGFloat=0,g:CGFloat=0,bl:CGFloat=0,r2:CGFloat=0,g2:CGFloat=0,b2:CGFloat=0
        a.getRed(&r,green:&g,blue:&bl,alpha:nil); b.getRed(&r2,green:&g2,blue:&b2,alpha:nil)
        return UIColor(red:r+(r2-r)*t,green:g+(g2-g)*t,blue:bl+(b2-bl)*t,alpha:1)
    }
}

private extension RidePanel {

    func dial(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ start: UIColor,_ end: UIColor, innerPower: Bool = false) {
        let extent: CGFloat = innerPower ? 138 : 122
        let first = -extent, span = extent*2, count = 54, step = span/CGFloat(count)
        arc(x,y,r+12,first,extent,start.withAlphaComponent(0.20),1.4)
        for i in 0..<count {
            let f = CGFloat(i)/CGFloat(count), a = first+CGFloat(i)*step
            let tint = mix(start,end,min(1,f*1.7))
            let active = f < fraction
            let ink = active ? redlineColor(at:f, normal:tint) : (i > 44 && innerPower ? red.withAlphaComponent(0.20) : rgb(0x1f2833))
            arc(x,y,r,a+0.65,a+step-0.65,ink,innerPower ? 18 : 15)
        }
        for m in SpeedometerScale.marks(upTo:top,intervals:8) {
            let f = CGFloat(m)/CGFloat(top), a = first+f*span
            stroke([pos(x,y,r-7,a),pos(x,y,r-19,a)], f <= fraction ? .white : muted.withAlphaComponent(0.4),2)
            let q = pos(x,y,r-39,a)
            type("\(m)",q.0-17,q.1-5,34,11,f <= fraction ? .white : muted.withAlphaComponent(0.61),.center)
        }
        if fraction > 0 {
            let pt = pos(x,y,r,first+fraction*span)
            c.ctx.saveGState();c.ctx.setShadow(offset:.zero,blur:10,color:end.cgColor); dot(pt.0,pt.1,5.5,.white);c.ctx.restoreGState()
        }
        if innerPower {
            segmentedPowerArc(x,y,r*0.565,start:first,zero:first+span*0.14,end:extent,count:38,width:8)
        }
    }


    static let layers: [String: UIImage] = {
        let names=["hair_back","body","head_open","head_half","head_closed","hsr_logo","sam_core","sam_wing_l","sam_wing_r"]
        return Dictionary(uniqueKeysWithValues:names.compactMap { name in
            UIImage(named:"firefly_"+name).map { (name,$0) }
        })
    }()

    func firefly() {
        let mint=rgb(0x78f4dc),edge=rgb(0x347265)
        c.background(rgb(0x081519))
        c.ctx.saveGState()
        c.ctx.clip(to:CGRect(x:270,y:48,width:346,height:365))
        c.ctx.beginTransparencyLayer(auxiliaryInfo:nil)
        let breath=sin(phase*1.8),sway=sin(phase*0.9)
        Self.layers["sam_wing_l"]?.draw(in:CGRect(x:267+sway*2,y:52,width:199,height:222),blendMode:.normal,alpha:0.70)
        Self.layers["sam_wing_r"]?.draw(in:CGRect(x:427-sway*2,y:84,width:206,height:138),blendMode:.normal,alpha:0.65)
        Self.layers["sam_core"]?.draw(in:CGRect(x:330,y:83,width:213,height:120),blendMode:.screen,alpha:0.25)
        let frame=CGRect(x:351+sway*1.3,y:129+breath*1.1,width:249,height:339)
        Self.layers["hair_back"]?.draw(in:frame.offsetBy(dx:sway*1.2,dy:0))
        Self.layers["body"]?.draw(in:frame)
        let blink=phase.truncatingRemainder(dividingBy:4.1)
        let eye=blink<0.08 ? "head_closed" : blink<0.16 || blink>4.03 ? "head_half" : "head_open"
        Self.layers[eye]?.draw(in:frame)
        c.ctx.setBlendMode(.destinationIn)
        let mask = CGPath(rect:CGRect(x:270,y:48,width:346,height:365),transform:nil)
        gradient(mask,CGPoint(x:578,y:0),CGPoint(x:616,y:0),[.white,.clear])
        gradient(mask,CGPoint(x:0,y:334),CGPoint(x:0,y:415),[.white,UIColor.white.withAlphaComponent(0.55)])
        c.ctx.endTransparencyLayer()
        c.ctx.restoreGState()
        Self.layers["hsr_logo"]?.draw(in:CGRect(x:17,y:49,width:145,height:81))
        live(484,54,pill:122)
        dial(184,258,136,mint,rgb(0xd6ef9d),innerPower:true)
        type(speed,88,209,189,81,rgb(0xf5ffea),.center,italic:true,weight:.black,glow:mint.withAlphaComponent(0.8))
        type("K M / H",127,299,113,11,mint,.center)
        inlinePower(115,333,137,21,align:.center,color:meter.level == .recovery ? green : .white);type(drive,131,362,106,11,driveInk,.center)
        let pane=path([(616,286),(628,274),(834,274),(834,390),(822,402),(616,402)])
        c.fillPath(pane,color:rgb(0x0b1b1c).withAlphaComponent(0.83));c.strokePath(pane,color:edge,width:1.6)
        type("车电",630,287,75,11,muted);type("续航",742,287,77,11,muted,.right)
        type(charge,630,307,79,17);type(range,714,307,106,17,mint,.right)
        for i in 0..<10 { rect(630+19.3*CGFloat(i),330,17,8,CGFloat(i)<ceil(CGFloat(s.batteryPercent ?? 0)/10) ? mint : rgb(0x233132)) }
        chart(CGRect(x:630,y:351,width:190,height:36),mint)
        for (left,right) in [(CGFloat(16),CGFloat(607)),(616,834)] {
            let strip=path([(left+10,414),(right,414),(right-10,466),(left,466)])
            c.fillPath(strip,color:rgb(0x0a181b).withAlphaComponent(0.78));c.strokePath(strip,color:edge,width:1.5)
        }
        let values=[("里程",trip,UIColor.white),("计时",time,mint),("极速",peak,rgb(0xf9d06e)),("均速",mean,mint)]
        for (i,v) in values.enumerated() {
            let x=CGFloat([34,175,315,455][i]);type(v.0,x,424,71,10,muted);type(v.1,x,442,128,16,v.2)
        }
        type("峰值输出",633,424,85,10,muted);type(peakPower,633,442,90,15,orange)
        type("最大回收",731,424,85,10,muted,.right);type(regen,729,442,87,15,green,.right)
    }

}
