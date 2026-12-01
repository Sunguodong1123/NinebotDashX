import CoreText
import UIKit

enum DashboardTheme: String, CaseIterable, Identifiable {
    case sport, trackpro, daylight, bmwSport, hyperdrive, firefly, blade, kinetik, virtualCockpit, navHUD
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
        }
    }
    var title: String { labels.0 }
    var subtitle: String { labels.1 }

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
        }
    }

    func draw(on canvas: DashCanvas, snapshot: TelemetrySnapshot, showsNavigation: Bool = true) {
        let p = RidePanel(c: canvas, s: snapshot)
        switch self {
        case .navHUD: p.navigationHUD(canvas.guidance, showsNavigation: showsNavigation)
        case .sport: p.neon()
        case .trackpro: p.track()
        case .daylight: p.daylight()
        case .bmwSport: p.motorsport()
        case .hyperdrive: p.hyperdrive()
        case .firefly: p.firefly()
        case .blade: p.blade()
        case .kinetik: p.kinetik()
        case .virtualCockpit: p.cockpit()
        }
        if let progress = snapshot.speedEffects.recordProgress {
            p.drawRecordSweep(for: self, progress: progress)
        }
        if snapshot.stockVehicle.tires.hasSamples {
            p.drawTireReadings(in: tireReadingsFrame, light: self == .daylight)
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
    var watts: String { meter.watts.map { String(format: "%.0f",$0) } ?? "—" }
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
    var rideTimeLabel: String { s.vehicleRunningTimeSec == nil ? "骑行时长" : "运行时长" }
    var g: CGFloat { min(1,max(-1,s.longitudinalG)) }
    var signedGText: String { g == 0 ? "0.00" : String(format: "%+.2f", g) }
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

    func redlineBand(in shape: CGPath, left: CGFloat, right: CGFloat, base: UIColor) {
        let fx = s.speedEffects
        guard fx.intensity > 0, right > left else { return }
        let band = CGRect(x:left, y:shape.boundingBox.minY, width:right-left, height:shape.boundingBox.height)
        c.ctx.saveGState()
        c.ctx.addPath(shape)
        c.ctx.clip()
        c.ctx.clip(to:band)
        c.fill(band, color:base.withAlphaComponent(0.78*fx.intensity))
        let radius = max(4, band.width*0.29)
        let x = left-radius+(band.width+radius*2)*fx.sweep
        gradient(shape,CGPoint(x:x-radius,y:band.minY),CGPoint(x:x+radius,y:band.minY),
                 [.clear, rgb(0xffddad).withAlphaComponent(0.9*fx.intensity), .clear])
        c.ctx.restoreGState()
    }

    // These two themes use their main scale for power. Keep the redline on the speed digits.
    func speedDigits(_ x: CGFloat,_ y: CGFloat,_ width: CGFloat,_ height: CGFloat,
                     _ align: NSTextAlignment, accent: UIColor, italic: Bool = false) {
        let fx = s.speedEffects
        if fx.intensity <= 0 {
            type(speed,x,y,width,height,.white,align,italic:italic,weight:.black)
            return
        }
        c.ctx.saveGState()
        c.ctx.beginTransparencyLayer(auxiliaryInfo:nil)
        type(speed,x,y,width,height,.white,align,italic:italic,weight:.black)
        c.ctx.setBlendMode(.sourceAtop)
        let ink = CGPath(rect:CGRect(x:x-1,y:y-1,width:width+2,height:height+2),transform:nil)
        let center = x-0.22*width+width*1.44*fx.sweep
        gradient(ink,CGPoint(x:center-0.24*width,y:y),CGPoint(x:center+0.24*width,y:y),
                 [accent.withAlphaComponent(0.12*fx.intensity),accent.withAlphaComponent(0.77*fx.intensity),
                  accent.withAlphaComponent(0.12*fx.intensity)])
        c.ctx.endTransparencyLayer()
        c.ctx.restoreGState()
    }

    func drawRecordSweep(for theme: DashboardTheme, progress: CGFloat) {
        let slot: CGRect
        let color: UIColor
        switch theme {
        case .navHUD: return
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
        let alpha = min(1, max(0, (1-progress)*4))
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
    func battery(_ x: CGFloat,_ y: CGFloat) {
        c.roundedRectStroke(CGRect(x:x,y:y,width:35,height:17),radius:4,color:muted,width:1.5)
        rect(x+36,y+5,3,7,muted,1); rect(x+3,y+3,CGFloat(s.batteryPercent ?? 0)*0.29,11,lime,1)
    }
    func gBar(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ light: Bool = false) {
        let left = x+31, len = w-64, mid = left+len/2, bg = light ? rgb(0xe2e7ef) : rgb(0x222e39)
        type("BRK",x,y+1,25,9,muted,.center); type("ACC",left+len+4,y+1,28,9,muted,.center)
        rect(left,y,len,11,bg,5.5)
        let amount = abs(g)*len/2
        rect(g < 0 ? mid-amount : mid,y,amount,11,g < 0 ? orange : rgb(0x00d99b),5.5)
        rect(mid-0.75,y-3,1.5,17,light ? .darkGray : .white)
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

    func motorsport() {
        c.background(rgb(0x0c1017))
        if c.wallpaper == nil {
            gradient(CGPath(rect:CGRect(x:0,y:0,width:848,height:480),transform:nil),CGPoint(x:0,y:0),CGPoint(x:0,y:480),[rgb(0x10141b),rgb(0x090c12)])
        }
        for (i,color) in [rgb(0x009cda),rgb(0x1645bd),rgb(0xf12b35)].enumerated() {
            let x = 24+CGFloat(i)*9
            poly([(x+6,61),(x+13,61),(x+7,83),(x,83)],color)
        }
        type("动态 PRO",61,64,88,17,aqua,italic:true)
        dot(29,98,4,s.isSimulated ? aqua : lime); type(source,39,91,131,13,s.isSimulated ? muted : lime)
        type("里程",199,68,46,14,muted);type(trip,270,62,102,22,.white,.right,italic:true)
        type("km",378,72,28,11,muted); type("航向 "+heading,199,93,215,13,muted)
        battery(458,64);type(charge,502,64,69,20); type("车电",576,68,34,12,lime)
        let voltage = s.batteryVoltage.map { String(format:"%.1fV  ",$0) } ?? "续航 "
        type(voltage+range,458,93,148,14,s.batteryVoltage == nil ? lime : aqua)
        gradient(path([(20,112),(604,112),(604,119),(20,119)]),CGPoint(x:0,y:112),CGPoint(x:0,y:119),[aqua.withAlphaComponent(0.7),.clear])
        let negative = g < 0, ac = negative ? rgb(0xff821f) : aqua
        type(g == 0 ? "平稳" : negative ? "减速" : "加速",24,127,45,14)
        type(signedGText + "G",78,127,74,14,ac,.right)
        for i in 0..<9 {
            let y = 152+CGFloat(i)*12, x = 29+CGFloat(i)*8
            poly([(x,y),(116,y),(116,y+8),(x-3,y+8)], CGFloat(9-i) <= ceil(abs(g)/0.1) ? ac : rgb(0x292e38))
        }
        for (i,t) in ["0.8","0.4","0"].enumerated() { type(t,124,151+CGFloat(i)*48,37,10,muted) }
        type(speed,166,135,229,109,.white,.right,italic:true,weight:.black,glow:aqua.withAlphaComponent(0.25))
        type("km/h",397,226,47,15,muted,italic:true)
        // D/S are the theme's speed band indicator, independent of the vehicle's gear.
        let sport = fraction >= 0.5, modeInk = sport ? orange : aqua
        let badge = path([(410,126),(452,126),(446,166),(404,166)])
        c.fillPath(badge,color:modeInk.withAlphaComponent(0.13)); c.strokePath(badge,color:modeInk,width:1.4)
        type(sport ? "S" : "D",410,135,33,23,modeInk,.center,italic:true)
        c.ctx.saveGState()
        c.ctx.clip(to: CGRect(x: 451, y: 119, width: 159, height: 121))
        powerDial(532,198,56)
        c.ctx.restoreGState()
        type(regen,465,241,54,10,green,.right);type("峰值 "+peakPower,526,240,79,12,orange)
        bmwScale()
        let boxes: [(CGFloat,CGFloat,String,String,UIColor)] = [(20,269,"计时",time,.black),(290,269,"极速",peak,orange),(560,268,"均速",mean,aqua)]
        for (i,b) in boxes.enumerated() {
            let (x,w,title,value,ink) = b, shape = path([(x+12,414),(x+w,414),(x+w-12,458),(x,458)])
            c.fillPath(shape,color:i == 0 ? rgb(0xedf3f8) : rgb(0x141a23))
            c.strokePath(shape,color:i == 0 ? UIColor.white : muted,width:1.6)
            poly([(x+13,415),(x+75,415),(x+62,457),(x+2,457)],i == 0 ? rgb(0x0a88a8) : rgb(0x222933))
            type(title,x+15,431,43,13,i == 0 ? .white : muted,.center)
            let unit: CGFloat = i == 0 ? 0 : 36
            type(value,x+78,426,w-103-unit,20,ink,.right,italic:true)
            if i > 0 { type("km/h",x+w-58,435,32,10,muted) }
        }
    }
    func bmwScale() {
        func tick(_ f: CGFloat) -> CGFloat { f <= 0.25 ? 56+f*600 : 206+(f-0.25)*800 }
        func ridge(_ x: CGFloat) -> CGFloat { 368-52*min(1,max(0,(x-150)/43)) }
        let bar = path([(52,400),(58,378),(150,378),(194,325),(824,325),(801,400)])
        gradient(bar,CGPoint(x:0,y:320),CGPoint(x:0,y:401),[rgb(0x252c36),rgb(0x161b24)])
        c.ctx.saveGState();c.ctx.addPath(bar);c.ctx.clip()
        for (f,ink) in [(CGFloat(0.75),orange),(0.875,red)] {
            let x = tick(f); poly([(x,322),(835,322),(810,401),(x-24,401)],ink.withAlphaComponent(f > 0.8 ? 0.15 : 0.16))
        }
        let tip = tick(fraction)
        if fraction > 0 {
            let fill = path([(22,315),(tip+4,315),(tip-19,401),(22,401)])
            gradient(fill,CGPoint(x:49,y:399),CGPoint(x:max(65,tip),y:328),[rgb(0x105da0),rgb(0x15adde),rgb(0xc2f5ff)])
            redlineBand(in:fill, left:tick(SpeedEffectsFrame.redlineStart), right:tip+4, base:red)
            stroke([(tip+4,315),(tip-19,401)],.white,4)
        }
        for f in [CGFloat(0.25),0.75,0.875] {
            let x=tick(f);stroke([(x-9,323),(x-33,402)],rgb(0x1c2430),3)
        }
        c.ctx.restoreGState()
        let edge = [(CGFloat(24),CGFloat(368)),(144,368),(150,365),(190,322),(198,316),(827,316)]
        stroke(edge,rgb(0xe9edf2),4.5);stroke([(tick(0.75),316),(827,316)],red,5)
        for i in 1..<16 {
            let x = tick(CGFloat(i)/16), y = ridge(x)
            stroke([(x,y-4),(x-1.2,y+3.5)],rgb(0x11151d),2)
        }
        for m in SpeedometerScale.marks(upTo:top,intervals:8) {
            let f = CGFloat(m)/CGFloat(top), x = tick(f), y = ridge(x)
            stroke([(x,y-4),(x-4,y+9)],muted,1.4)
            type("\(m)",x-22,y-32,48,18,f >= 0.75 ? red : (f > fraction ? muted : .white),.center,italic:true,glow:f >= 0.75 ? red : nil,outline:f >= 0.75)
        }
    }
    func segmentedPowerArc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat,
                           start: CGFloat, zero: CGFloat, end: CGFloat, count: Int, width: CGFloat,
                           dialOutput: CGFloat? = nil) {
        let output = dialOutput ?? meter.output
        let gap: CGFloat = dialOutput == nil ? 0.45 : 0.95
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
            let ink = positive ? (dialOutput == nil ? heat(at:part) : dialHeat(at:part)) : green
            let ctx = c.ctx
            ctx.saveGState()
            if lit, positive, part > 0.40 {
                let shimmer = dialOutput == nil && meter.level == .maximum ? 0.10*sin(phase*6*CGFloat.pi) : 0
                ctx.setShadow(offset:.zero,blur:3+7*part,color:ink.withAlphaComponent(0.40+0.35*part+shimmer).cgColor)
            }
            arc(x,y,r,a+gap,a+step-gap,lit ? ink : rgb(0x22252c),width)
            ctx.restoreGState()
        }
        // The bloom also washes across the dark divisions near the tip. Draw reference marks last.
        if let dialOutput { powerHalo(x, y, r, tip: tip, output: dialOutput) }
        if meter.hold > max(meter.output, output)+0.012 {
            let angle = zero+meter.hold*(end-zero)
            arc(x,y,r,angle-1.7,angle+1.7,.white,width)
        }
        stroke([pos(x,y,r-width*0.9,zero),pos(x,y,r+width*0.65,zero)],muted,1.8)
    }

    private func dialHeat(at part: CGFloat) -> UIColor {
        if part < 0.72 { return heat(at: part) }
        if part < 0.89 { return mix(heat(at: 0.72), red, (part - 0.72) / 0.17) }
        return mix(red, rgb(0xff207a), (part - 0.89) / 0.11)
    }

    // A soft pool under the readout and a brighter spot at the live end of the arc.
    // Both use instantaneous positive power, even while the white peak mark is held.
    private static func haloGradient(_ value: Int) -> CGGradient {
        let ink = rgb(value)
        let colors = [1.0, 0.76, 0.28, 0.055, 0].map { ink.withAlphaComponent($0).cgColor }
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                          locations: [0, 0.25, 0.57, 0.82, 1])!
    }

    private static let warmHalo = haloGradient(0xff3e08)
    private static let redHalo = haloGradient(0xff0c27)
    private static let roseHalo = haloGradient(0xff076c)

    private func powerHalo(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, tip: CGFloat, output: CGFloat) {
        guard output > 0.50 else { return }
        func ramp(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
            let t = min(1, max(0, (output - low) / (high - low)))
            return t * t * (3 - 2 * t)
        }
        let intensity = ramp(0.50, 1.0)
        let rose = output >= 0.89
        let from = rose ? Self.redHalo : Self.warmHalo
        let to = rose ? Self.roseHalo : Self.redHalo
        let blend = rose ? ramp(0.89, 0.98) : ramp(0.73, 0.89)
        let ctx = c.ctx
        func glow(_ center: CGPoint, radius: CGFloat, opacity: CGFloat) {
            if blend < 1 {
                ctx.setAlpha(opacity * (1 - blend))
                ctx.drawRadialGradient(from, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: radius, options: [])
            }
            if blend > 0 {
                ctx.setAlpha(opacity * blend)
                ctx.drawRadialGradient(to, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: radius, options: [])
            }
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        glow(CGPoint(x: x + 0.08*r, y: y + 0.02*r), radius: 0.96*r, opacity: 0.28*intensity)
        let (tipX, tipY) = pos(x, y, r * 0.99, tip)
        ctx.translateBy(x: tipX, y: tipY)
        ctx.scaleBy(x: 0.76, y: 0.93)
        glow(.zero, radius: r * (0.37 + 0.34*intensity),
             opacity: 0.79*intensity)
    }

    func powerDial(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat, showLevel: Bool = true) {
        let zero: CGFloat = -84, end: CGFloat = 109
        let output = s.roundDialOutput ?? meter.output
        segmentedPowerArc(x,y,r,start:-108,zero:zero,end:end,count:27,width:14,dialOutput:output)
        let labelInk = meter.level == .maximum ? dialHeat(at: meter.output) : driveInk
        let value = MotorPowerGauge.display(meter.watts)
        let color: UIColor = meter.level == .recovery ? green : .white
        type(value.number,x-r+4,y-18,r*2-8,25,color,.center,weight:.black,glow:labelInk.withAlphaComponent(0.47))
        let caption = meter.watts == nil ? "功率" : showLevel ? meter.level.name+"  "+value.unit : value.unit
        type(caption,x-r,y+15,2*r,11,labelInk,.center)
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
    func blade() {
        c.background(.black)
        type("里程",445,70,37,13,muted)
        type(String(format:"%.1f",s.displayedTripDistanceKm),483,62,80,23,.white,.right)
        type("km",570,73,31,11,muted)
        stroke([(23,100),(600,100)],orange.withAlphaComponent(0.62),1.5)
        speedDigits(61,115,293,113,.right,accent:orange,italic:true)
        type("km/h",385,123,52,14,muted,italic:true)
        type("功率",446,213,43,13,muted);type(watts,490,202,92,25,meter.level == .recovery ? green : .white,.right,italic:true)
        type("W",589,217,18,11,muted)
        type("峰值",446,251,42,13,muted)
        let peakW = s.vehiclePowerWatts != nil || s.peakPowerWatts > 0 ? String(format:"%.0f",s.peakPowerWatts) : "—"
        type(peakW,495,245,86,19,orange,.right,italic:true);type("W",589,254,18,9,muted)
        type("均速",28,283,44,14,muted);type(mean,89,281,77,18,.white,.right);type("km/h",173,290,38,10,muted)
        let ink = rgb(0xffa717)
        poly([(20,310),(244,310),(260,338),(20,338)],ink)
        type("极速",30,318,45,13,.black);type(peak,89,316,77,18,.black,.right);type("km/h",173,322,38,10,.black)
        let bar = path([(20,352),(300,352),(433,280),(816,280),(828,306),(485,306),(343,404),(39,404)])
        c.fillPath(bar,color:rgb(0x232327))
        let ref = meter.outputScale
        let f = meter.output
        c.ctx.saveGState();c.ctx.addPath(bar);c.ctx.clip()
        poly([(694,278),(828,278),(833,308),(706,308)],red.withAlphaComponent(0.28))
        let x = CGFloat(66+750*f)
        if f > 0 {
            gradient(path([(65,345),(x-20,274),(x+32,330),(x+18,405),(84,405)]),
                     CGPoint(x:0,y:404),CGPoint(x:0,y:280),[ink,rgb(0xffce66)])
        }
        if meter.recovery > 0 {
            let w = 34*meter.recovery
            poly([(54-w,350),(54,350),(72,405),(72-w,405)],green)
        }
        if meter.hold > f+0.012 {
            let heldX=66+750*meter.hold
            stroke([(heldX-12,273),(heldX+28,406)],.white,2)
        }
        for p: [(CGFloat,CGFloat)] in [[(194,350),(213,406)],[(301,341),(350,397)],[(550,273),(573,310)],[(686,273),(701,308)]] { stroke(p,.black,2.5) }
        c.ctx.restoreGState()
        stroke([(270,346),(300,346),(434,274),(694,274)],rgb(0x64656b),2)
        stroke([(700,280),(816,280)],rgb(0xeb352b),4)
        c.ctx.saveGState();c.ctx.setLineDash(phase:0,lengths:[16,8]); stroke([(301,345),(429,277)],.white,5);c.ctx.restoreGState()
        type("回收",42,416,34,11,muted)
        for (i,p) in [(CGFloat(79),CGFloat(415)),(356,404),(566,317),(823,317)].enumerated() {
            let mark = String(format:"%.2g",ref/1000*Double(i)/3)
            type(mark,p.0-5,p.1,25,13,i == 3 ? red : .white,.center,italic:true)
        }
        type("车电",709,346,32,13,muted); card(748,338,66,60,rgb(0x0b0b0e),.white,6)
        type(s.batteryPercent.map(String.init) ?? "—",751,350,60,23,.white,.center)
        type("%",755,381,52,10,muted,.center)
        stroke([(23,439),(600,439)],orange.withAlphaComponent(0.65),1.5)
        dot(34,460,5,aqua); type(source,46,454,160,12,muted)
        type("续航",300,454,44,12,muted);type(range,345,450,99,16)
        type("航向",452,454,42,12,muted);type(heading.components(separatedBy:" ").first ?? "—",527,450,63,16,.white,.center)
    }

    func kinetik() {
        c.background(.black)
        let pink = rgb(0xf23664), inside = rgb(0x0d0b10)
        let outer = path([(14,68),(28,54),(594,54),(608,68),(608,260),(622,274),(824,274),(838,288),(838,456),(824,470),(28,470),(14,456),(14,291),(5,273),(5,242),(14,226)])
        c.fillPath(outer,color:inside.withAlphaComponent(c.wallpaper == nil ? 1 : 0.7))
        c.strokePath(outer,color:rgb(0x413744),width:1.6)
        c.ctx.saveGState();c.ctx.addPath(outer);c.ctx.clip()
        for x in stride(from: 35, through: 838, by: 36) { stroke([(CGFloat(x),54),(CGFloat(x),471)],.white.withAlphaComponent(0.045)) }
        for y in stride(from: 76, through: 470, by: 36) { stroke([(13,CGFloat(y)),(838,CGFloat(y))],.white.withAlphaComponent(0.045)) }
        c.ctx.restoreGState()
        dot(58,74,4,.white);type(source,69,69,120,11,muted)
        type("K I N E T I K",376,69,86,11,muted); dot(468,78,2,pink)
        for (i,pair) in [("极速",s.maxSpeedKph),("均速",s.avgSpeedKph)].enumerated() {
            let x = CGFloat(54+i*102)
            type(pair.0,x,106,70,12,muted);type(String(format:"%.0f",pair.1),x,133,72,27)
            rect(x,170,46,3,i == 0 ? .white : pink)
        }
        for (i,pair) in [("里程",String(format:"%.1f km",s.displayedTripDistanceKm)),("航向",heading)].enumerated() {
            let y = CGFloat(221+i*72)
            type(pair.0,54,y+5,40,12,muted);type(pair.1,98,y,150,18,.white,.right)
            rect(54,y+29,194,3,rgb(0x343038))
            let f = i == 0 ? min(1,max(0,s.displayedTripDistanceKm/20)) : (s.hasGPSFix || s.isSimulated ? s.headingDegrees/360 : 0)
            rect(54,y+28,min(194,max(0,194*f)),5,i == 0 ? pink : .white)
        }
        stroke([(31,233),(15,255),(31,277)],pink,5)
        let x: CGFloat=420,y: CGFloat=237,r: CGFloat=128
        arc(x,y,r,-123,123,rgb(0x302a31),15)
        arc(x,y,r,-123,-90,green.withAlphaComponent(0.16),15)
        arc(x,y,r,62,123,pink.withAlphaComponent(0.2),15)
        let ref = meter.outputScale
        if meter.output > 0 { arc(x,y,r,-90,-90+213*meter.output,.white,15) }
        if meter.recovery > 0 { arc(x,y,r,-90-33*meter.recovery,-90,green,15) }
        if meter.hold > meter.output+0.012 {
            let angle = -90+213*meter.hold
            arc(x,y,r,angle-1,angle+1,pink,15)
        }
        arc(x,y,r+8,-123,123,muted.withAlphaComponent(0.48),2)
        for a: CGFloat in [-90,-37,16,69,123] { stroke([pos(x,y,r+4,a),pos(x,y,r+11,a)],muted,2) }
        stroke([(281,237),(303,237)],.white,2.4)
        speedDigits(318,176,204,92,.center,accent:magenta);type("km/h",361,283,117,12,muted,.center)
        type("回收",284,320,47,11,muted);type(String(format:"%.0f W",ref),505,321,65,11,muted,.right)
        type(watts+(meter.watts == nil ? "" : " W"),334,322,174,24,meter.level == .recovery ? green : .white,.center)
        type("实时功率",357,357,124,12,muted,.center)
        c.ctx.saveGState()
        if meter.level == .maximum {
            c.ctx.setShadow(offset:.zero,blur:7+2*sin(phase*6*CGFloat.pi),color:pink.cgColor)
        }
        arc(582,248,9,0,360,meter.level == .maximum ? pink : pink.withAlphaComponent(0.45),3)
        c.ctx.restoreGState()
        type("满载",557,266,48,11,pink,.center)
        let peakW = s.peakPowerWatts > 0 || s.vehiclePowerWatts != nil ? String(format:"%.0f W",s.peakPowerWatts) : "—"
        type(peakW,627,355,194,21,pink);type("峰值功率",627,385,150,11,pink)
        type("车电",54,391,64,12,muted);type(charge,443,388,143,17,.white,.right)
        rect(54,411,532,3,rgb(0x373038));rect(54,411,532*CGFloat(s.batteryPercent ?? 0)/100,6,.white)
        type("续航",54,431,62,12,pink);type(range,418,428,168,16,pink,.right)
        rect(54,451,532,3,pink.withAlphaComponent(0.22))
        if let range = s.vehicleRangeKm { rect(54,450,532*min(1,max(0,range/80)),6,pink) }
        card(626,409,198,29,rgb(0x100e13),rgb(0x49404b),3)
        let delta = s.speedKph-s.avgSpeedKph
        let fill = min(105,abs(delta)*2.6)
        if fill > 0 { gradient(path([(628,411),(628+fill,411),(628+fill,435),(628,435)]),CGPoint(x:628,y:0),CGPoint(x:628+fill,y:0),[delta < 0 ? pink : .white,.clear]) }
        type(String(format:"%+.1f",delta),707,416,110,13,.white,.right);type("均速差值",627,446,130,11,muted)
    }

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

    func neon() {
        c.background(rgb(0x080d17))
        for y in stride(from: 64, through: 480, by: 32) { stroke([(0,CGFloat(y)),(848,CGFloat(y))],rgb(0x142334).withAlphaComponent(0.55)) }
        stroke([(0,49),(611,49)],aqua.withAlphaComponent(0.26))
        let panel=rgb(0x0e1525),edge=rgb(0x22324b)
        card(18,64,204,194,panel,edge); card(18,274,204,190,panel,edge)
        type("电机功率",34,81,90,12,muted);type(meter.level.name,142,81,64,12,driveInk,.right)
        powerDial(119,174,61,showLevel:false)
        stroke([(31,224),(207,224)],edge)
        type("峰值 "+peakPower,34,235,103,12,orange);type("回收 "+regen,133,236,73,10,green,.right)
        type("本次骑行  TRIP",34,291,102,11,muted); type("车电 "+charge,140,292,68,10,green,.right)
        for (i,v) in [("里程",trip+" km",UIColor.white),("时长",time,rgb(0x00d8a6)),("续航",range,green)].enumerated() {
            let y=CGFloat(328+i*44);type(v.0,34,y+2,46,13,muted);type(v.1,78,y,128,17,v.2,.right)
            if i<2 { stroke([(33,y+30),(207,y+30)],edge) }
        }
        live(276,61,heading:true,pill:280)
        dial(416,278,149,aqua,rgb(0x3597ff))
        type(speed,296,229,240,82,.white,.center,weight:.black,glow:aqua.withAlphaComponent(0.4))
        type("KM / H",348,332,137,13,aqua,.center);gBar(299,375,235)
        card(616,274,216,190,panel,edge)
        type("极速 MAX",630,287,86,10,muted);type("均速 AVG",736,287,81,10,muted)
        type(peak,630,307,88,19,orange);type(mean,736,307,82,19,aqua)
        stroke([(724,287),(724,328)],edge);stroke([(629,338),(818,338)],edge)
        chart(CGRect(x:630,y:350,width:188,height:100),aqua)
    }

    func track() {
        c.background(rgb(0x090a0d))
        let tint=rgb(0x00e894),panel=rgb(0x131419),edge=rgb(0x27282e)
        for i in 0..<26 {
            let f=CGFloat(i)/26, x=CGFloat(22+CGFloat(i)*22.15), y=77-20*f
            let ink = f < 0.42 ? tint : f < 0.72 ? gold : red
            poly([(x+5,y),(x+22,y-0.5),(x+17,102),(x,102)],fraction>f ? redlineColor(at:f, normal:ink) : rgb(0x1e2025))
        }
        for m in SpeedometerScale.marks(upTo:top,intervals:4) {
            let x=21+CGFloat(m)/CGFloat(top)*572;type("\(m)",x-17,110,34,9,muted,.center)
        }
        card(22,130,576,224,panel,edge);live(42,142)
        let v=Int((max(0,s.speedKph)*10).rounded())
        type("\(v/10)",56,174,290,119,.white,.right,weight:.black)
        type(".\(v%10)",359,245,75,43,gold)
        type("KM/H",459,185,110,19,muted,.right);type("车电 "+charge,458,261,111,11,tint,.right)
        gBar(59,322,504)
        card(614,274,214,80,panel,edge);type("实时功率",628,285,77,11,muted)
        type(drive,628,303,72,13,driveInk);inlinePower(708,288,105,22,align:.right,color:meter.level == .recovery ? green : .white)
        miniPower(628,325,186)
        type("回收 "+regen,628,340,95,9,green);type("峰值 "+peakPower,717,340,96,9,orange,.right)
        let values=[("本次里程",trip,UIColor.white),("最高车速",peak,orange),("平均车速",mean,aqua),(rideTimeLabel,time,tint),("剩余续航",range,green)]
        for (i,v) in values.enumerated() {
            let x=22+CGFloat(i)*163;card(x,368,153,96,panel,edge)
            type(v.0,x+6,387,141,10,muted,.center);type(v.1,x+6,422,141,20,v.2,.center)
        }
    }
    func miniPower(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat) {
        rect(x,y+4,19,7,green.withAlphaComponent(0.14))
        rect(x+19*(1-meter.recovery),y+4,19*meter.recovery,7,green)
        rect(x+23,y-3,1,17,muted)
        let step=(w-28)/12
        for i in 0..<12 {
            let left=x+28+step*CGFloat(i), f=CGFloat(i)/12
            let color = meter.output > f ? heat(at:f) : muted.withAlphaComponent(0.19)
            poly([(left+2,y+2-5*f),(left+step-1,y+2-5*f),(left+step-4,y+11),(left-1,y+11)],color)
        }
        if meter.hold > meter.output+0.012 {
            let mx=x+28+(w-28)*meter.hold
            stroke([(mx,y-2),(mx-2,y+10)],muted,2)
        }
    }

    func daylight() {
        let dark=rgb(0x101521),slate=rgb(0x435065),blue=rgb(0x0068ff),edge=rgb(0xd6dde8)
        c.background(rgb(0xf5f6fa),tintOpacity:0.33)
        if c.wallpaper == nil { rect(0,0,848,48,.white) };stroke([(0,49),(611,49)],edge)
        card(20,62,196,157,.white,edge,19);card(20,233,196,157,.white,edge,19)
        card(230,62,368,328,.white,edge,20);card(614,274,214,116,.white,edge,18)
        card(20,404,808,60,.white,edge,13)
        for (i,v) in [("本次里程",trip,"km",blue),(rideTimeLabel,time,"min:sec",rgb(0x16976a))].enumerated() {
            let y=CGFloat(i*171);rect(31,80+y,6,23,v.3,3);type(v.0,46,84+y,157,15,slate)
            type(v.1,32,136+y,172,29,dark,.center);type(v.2,33,192+y,170,11,v.3,.center)
        }
        live(284,76,heading:true,light:true,pill:260)
        type(speed,261,148,303,116,dark,.center,weight:.black);type("KM/H",309,294,209,18,blue,.center)
        rect(255,337,317,20,rgb(0xe6ecf5),10);rect(255,337,317*fraction,20,blue,10)
        if s.speedEffects.intensity > 0 {
            let fill = UIBezierPath(roundedRect:CGRect(x:255,y:337,width:317*fraction,height:20),cornerRadius:10).cgPath
            redlineBand(in:fill,left:255+317*SpeedEffectsFrame.redlineStart,right:255+317*fraction,base:rgb(0xde5318))
        }
        for m in SpeedometerScale.marks(upTo:top,intervals:4) {
            let x=255+317*CGFloat(m)/CGFloat(top);type("\(m)",x-18,366,36,10,slate,.center)
        }
        type("极速",630,290,47,12,slate);type(peak+" km/h",685,289,127,15,rgb(0xdb7420),.right)
        stroke([(630,314),(812,314)],edge)
        type(drive,630,330,58,13,meter.level == .recovery ? rgb(0x107e53) : rgb(0xb85a18));inlinePower(689,326,123,22,align:.right,color:meter.level == .recovery ? rgb(0x107e53) : dark)
        miniPower(630,365,185)
        type("均速 "+mean+" km/h   ·   续航 "+range,40,427,300,15,dark)
        gBar(360,429,243,true)
    }
}

private extension RidePanel {
    func hyperdrive() {
        let purple=rgb(0xc16cff)
        c.background(rgb(0x0d091b))
        c.ctx.saveGState();c.ctx.clip(to:CGRect(x:0,y:48,width:610,height:432))
        for i in 0..<30 {
            let a=CGFloat(i)*2.39996, t=(phase*0.1+CGFloat(i)*0.17).truncatingRemainder(dividingBy:1)
            let r=188+t*280, len=4+fraction*26
            stroke([(300+cos(a)*r,252+sin(a)*r),(300+cos(a)*(r+len),252+sin(a)*(r+len))],purple.withAlphaComponent(0.08+0.08*t),1.6)
        }
        c.ctx.restoreGState()
        type("H Y P E R D R I V E",25,63,142,15,purple,italic:true,glow:purple.withAlphaComponent(0.7))
        type(heading,25,91,108,11,muted);live(470,60,pill:132)
        type("车电",24,129,67,12,muted);type(charge,24,150,74,18)
        for i in 0..<12 {
            let on = CGFloat(i) < ceil(CGFloat(s.batteryPercent ?? 0)*0.12)
            rect(26,365-CGFloat(i)*17,40,13,on ? rgb(0x26f4ab) : rgb(0x272337),3)
        }
        type("续航",24,399,70,12,muted);type(range,24,421,102,16,green)
        dial(300,253,181,aqua,purple,innerPower:true)
        for i in 0..<24 {
            let a = -133+CGFloat(i)*11.5
            arc(300,253,123,a,a+8,gold.withAlphaComponent(i%2 == 0 ? 0.6 : 0.15),3)
        }
        type("H Y P E R",225,181,150,11,purple,.center)
        type(speed,192,209,217,85,rgb(0xf1dfff),.center,italic:true,weight:.black,glow:purple)
        type("K M / H",247,306,106,10,muted,.center)
        inlinePower(240,332,120,22,align:.center,color:meter.level == .recovery ? green : .white);type(meter.level.name,248,365,104,11,driveInk,.center)
        type("加速",548,121,36,11,green);type("制动",548,247,36,11,magenta)
        card(584,118,14,142,rgb(0x181322),rgb(0x3c334c),7)
        let len=abs(g)*68
        rect(586,g<0 ? 189 : 189-len,10,len,g<0 ? magenta : green,5)
        stroke([(578,189),(603,189)],.white,1.5)
        type(signedGText,504,181,71,14,.white,.right);type("G",535,205,40,10,muted,.right)
        let shape=path([(514,300),(530,284),(832,284),(832,447),(816,464),(514,464)])
        c.fillPath(shape,color:rgb(0x171025).withAlphaComponent(c.wallpaper == nil ? 0.85 : 0.6))
        c.strokePath(shape,color:purple.withAlphaComponent(0.65),width:1.7)
        for (i,v) in [("里程",trip,UIColor.white),("计时",time,aqua),("极速",peak,rgb(0xf676bc))].enumerated() {
            let x=CGFloat(533+i*94);type(v.0,x,300,79,11,muted);type(v.1,x,322,86,17,v.2)
        }
        type("速度曲线",532,353,95,11,muted);type("均速 "+mean+" km/h",670,353,145,11,aqua,.right)
        chart(CGRect(x:532,y:379,width:282,height:62),purple)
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

    func cockpit() {
        c.background(.black)
        let x:CGFloat=420,y:CGFloat=247,r:CGFloat=185,ax:CGFloat=118,ay:CGFloat=162,ar:CGFloat=97
        let blend = CGFloat(s.cockpitPowerMix)
        let ref = s.cockpitReferenceWatts.map(Double.init) ?? meter.outputScale
        let recoveryRef = s.cockpitReferenceWatts.map(Double.init) ?? meter.recoveryScale
        let scale = s.cockpitLastWatts < 0 ? recoveryRef : ref
        let signed = blend*min(1,max(-1,s.cockpitLastWatts/scale))+(1-blend)*g
        metalFace(x,y,r,true)
        if s.speedEffects.intensity > 0 {
            let start = SpeedEffectsFrame.redlineStart
            let width = (fraction-start)/24
            for segment in 0..<24 {
                let f = start+(CGFloat(segment)+0.5)*width
                let angle = -130+260*f
                let ink = redlineColor(at:f,normal:rgb(0x791e2c))
                arc(x,y,r-23,angle-width*130,angle+width*130,ink,13)
            }
        }
        metalFace(ax,ay,ar,false)
        for m in SpeedometerScale.marks(upTo:top,intervals:8) {
            let a = -130+260*CGFloat(m)/CGFloat(top), pt=pos(x,y,r-49,a)
            type("\(m)",pt.0-25,pt.1-9,50,18,.white,.center,italic:true)
        }
        ringNeedle(x,y,r,-130+260*fraction,large:true)
        let auxAngle = signed < 0 ? -105+27*signed : -105+228*signed
        ringNeedle(ax,ay,ar,auxAngle,large:false)
        let hub=CGPath(ellipseIn:CGRect(x:x-101,y:y-101,width:202,height:202),transform:nil)
        gradient(hub,CGPoint(x:x,y:y-101),CGPoint(x:x,y:y+101),[rgb(0x141820),rgb(0x07090e),rgb(0x15171b)])
        c.strokePath(hub,color:rgb(0xb4bcc7),width:2)
        poly([(368,176),(383,176),(377,192),(362,192)],red)
        type("N I N E B O T",390,179,81,12,.white,italic:true)
        type("k m / h",379,203,82,10,muted,.center)
        c.ctx.saveGState();c.ctx.beginTransparencyLayer(auxiliaryInfo:nil)
        type(speed,329,218,182,75,.white,.center,weight:.black)
        c.ctx.setBlendMode(.sourceIn)
        gradient(path([(324,211),(519,211),(519,299),(324,299)]),CGPoint(x:0,y:218),CGPoint(x:0,y:293),[.white,rgb(0xf1f4fa),rgb(0xb6c1d3)])
        c.ctx.endTransparencyLayer();c.ctx.restoreGState()
        let state=s.speedKph<1 ? "驻车" : g < -0.06 ? "减速" : g > 0.06 ? "加速" : "九号运动"
        type(state,355,304,130,13,red,.center)
        stroke([(390,325),(451,325)],red.withAlphaComponent(0.7),1.2)
        type("R E A D Y",282,367,73,10,muted,.center)
        func aux(_ a:CGFloat,_ label:String,_ value:String,_ unit:String,_ reference:String) {
            guard a>0 else { return }
            let col=UIColor.white.withAlphaComponent(a),sub=muted.withAlphaComponent(a)
            type(label,51,119,134,11,sub,.center)
            type(value,54,147,128,28,col,.center)
            type(unit,68,188,100,11,sub,.center)
            type(reference,66,209,104,10,sub,.center)
        }
        aux(blend,"实时功率",String(format:"%.0f",s.cockpitLastWatts),"W",String(format:"%.0f W",scale))
        aux(1-blend,"纵向加速度",signedGText,"G","±1.00 G")
        let dim=rgb(0xa9b2c3)
        func side(_ x:CGFloat,_ first:String,_ left:String,_ second:String,_ right:String,_ rows:[(String,String,UIColor)]) {
            type(first,x,282,90,11,dim);type(second,x+97,282,89,11,dim,.right)
            type(left,x,306,100,21);type(right,x+101,307,85,20,.white,.right)
            for (i,v) in rows.enumerated() {
                let y=CGFloat(338+42*i);stroke([(x,y),(x+186,y)],dim.withAlphaComponent(0.45))
                type(v.0,x,y+16,53,12,i == 0 ? dim : v.2)
                type(v.1,x+51,y+13,135,17,v.2,.right)
            }
        }
        side(26,"极速",String(format:"%.0f",s.maxSpeedKph),"均速",String(format:"%.0f",s.avgSpeedKph),[("里程",String(format:"%.1f km",s.displayedTripDistanceKm),.white),("航向",heading,.white)])
        let chargeState=s.batteryPercent.map { $0 >= 70 ? "充足" : $0 <= 20 ? "偏低" : "正常" } ?? "—"
        let peakW=s.peakPowerWatts>0 || s.vehiclePowerWatts != nil ? String(format:"%.0f W",s.peakPowerWatts) : "—"
        side(636,"车电",charge,"状态",chargeState,[("续航",range,magenta),("峰值",peakW,magenta)])
        gradient(path([(0,428),(848,428),(848,480),(0,480)]),CGPoint(x:0,y:428),CGPoint(x:0,y:480),[rgb(0x171b24),rgb(0x06070a)])
        stroke([(8,428),(839,428)],dim,1.5);dot(30,454,4,red);type(source,41,448,106,12,muted)
        arc(286,454,7,0,360,muted,2);stroke([(286,449),(286,454),(290,456)],muted,1.7)
        type(time,302,444,161,19)
        type("海拔",492,449,34,12,muted);type(s.altitudeMeters.map { String(format:"%.0f m",$0) } ?? "—",530,445,117,17)
        type("量程 \(top) km/h",690,449,132,12,muted,.right)
    }
    func metalFace(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ large:Bool) {
        func circle(_ inset:CGFloat)->CGPath { CGPath(ellipseIn:CGRect(x:x-r+inset,y:y-r+inset,width:2*(r-inset),height:2*(r-inset)),transform:nil) }
        gradient(circle(0),CGPoint(x:x-r,y:y-r),CGPoint(x:x+r,y:y+r),[rgb(0x42454e),.white,rgb(0x565b65),rgb(0xa8b0b9),rgb(0x333741)])
        gradient(circle(4),CGPoint(x:x,y:y-r),CGPoint(x:x,y:y+r),[rgb(0x252d39),rgb(0x11151c),rgb(0x1f2630)])
        let ctx=c.ctx
        ctx.saveGState();ctx.addPath(circle(5));ctx.clip()
        if let shade=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[rgb(0x080b10),rgb(0x10141c),rgb(0x202834),rgb(0x11151b),rgb(0x2a303b)].map(\.cgColor) as CFArray,locations:[0,0.52,0.76,0.95,1]) {
            ctx.drawRadialGradient(shade,startCenter:CGPoint(x:x,y:y),startRadius:0,endCenter:CGPoint(x:x,y:y),endRadius:r,options:[])
        }
        for line in stride(from:0,through:Int(2*r),by:3) {
            let yy=y-r+CGFloat(line)
            stroke([(x-r,yy),(x+r,yy)],UIColor.white.withAlphaComponent(line%12 == 0 ? 0.026 : 0.008),0.5)
        }
        ctx.restoreGState()
        c.strokePath(circle(7),color:rgb(0x828998),width:1)
        c.strokePath(circle(large ? 23 : 19),color:rgb(0x566070).withAlphaComponent(0.30),width:1)
        let zone=large ? CGFloat(32) : 13
        for i in 0..<20 {
            let a=large ? CGFloat(80+i*2) : CGFloat(72+i*2)
            arc(x,y,r-(large ? 23 : 15),a,a+2.15,red.withAlphaComponent(0.35+CGFloat(i)*0.023),zone)
        }
        if !large { arc(x,y,r-15,-132,-65,green.withAlphaComponent(0.22),12) }
        let count=large ? 80 : 32
        for i in 0...count {
            let a = -130+260*CGFloat(i)/CGFloat(count), major=i%(large ? 10 : 4)==0
            stroke([pos(x,y,r-9,a),pos(x,y,r-(major ? (large ? 25 : 19) : 14),a)],major ? .white : muted.withAlphaComponent(0.6),major ? 2.3 : 1)
        }
        if !large { c.strokePath(circle(r*0.32),color:rgb(0x87909f),width:1.2) }
    }
    func ringNeedle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ a:CGFloat,large:Bool) {
        if !large {
            if a < -105 { arc(x,y,r-15,a,-105,green,8) }
            else { arc(x,y,r-15,-105,max(-104,a),.white,8) }
        }
        c.ctx.saveGState();c.ctx.setShadow(offset:.zero,blur:CGFloat(c.themeStyle.needleGlow ?? 8),color:UIColor.red.cgColor)
        stroke([pos(x,y,r*(large ? 0.56 : 0.72),a),pos(x,y,r-8,a)],red,4)
        stroke([pos(x,y,r*(large ? 0.56 : 0.72),a),pos(x,y,r-8,a)],.white,1.2)
        c.ctx.restoreGState()
    }
}
