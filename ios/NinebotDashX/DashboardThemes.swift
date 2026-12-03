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

    static let fireflyTireReadingsFrame = CGRect(x: 20, y: 373, width: 184, height: 39)
    static let fireflyNavigationViewport = CGRect(x: 346, y: 49, width: 214, height: 212)

    func draw(on canvas: DashCanvas, snapshot: TelemetrySnapshot,
              showsNavigation: Bool, reference: NinebotThemeRenderer, storeDrawing: StoreThemeDrawing? = nil) {
        let reservesStatusRow: Bool
        if case .vector(_, _, let theme)? = storeDrawing {
            reservesStatusRow = theme.schema == 3
        } else {
            reservesStatusRow = false
        }
        if reservesStatusRow {
            let inset = CGFloat(DashScreenProfile.fiveInch.topInset)
            canvas.ctx.saveGState()
            canvas.fill(CGRect(x: 0, y: 0, width: canvas.size.width, height: inset), color: .black)
            canvas.ctx.clip(to: CGRect(x: 0, y: inset, width: canvas.size.width, height: canvas.size.height - inset))
        }
        defer { if reservesStatusRow { canvas.ctx.restoreGState() } }
        let panel = RidePanel(c: canvas, s: snapshot)
        let guidance = canvas.guidance ?? GuidanceFrame()
        let allowsNavigation = storeDrawing?.hasNavigation ?? (self == .navHUD || guidance.car || guidance.active)
        let mountsNavigation = showsNavigation && allowsNavigation
        defer {
            if !reservesStatusRow, let phase = snapshot.centerNOSPhase {
                canvas.drawNOSCenterWaveUnderVehicleOverlays(screen: .fiveInch, phase: phase,
                                                             strength: snapshot.nosEffectStrength,
                                                             light: storeDrawing == nil && self == .daylight)
            }
        }
        if storeDrawing == nil && self == .firefly {
            panel.firefly(showsNavigation: mountsNavigation)
            if mountsNavigation {
                panel.drawNavigationMap(guidance, in: Self.fireflyNavigationViewport)
            }
            if snapshot.stockVehicle.tires.hasSamples {
                panel.drawTireReadings(in: Self.fireflyTireReadingsFrame, light: false)
            }
            return
        }

        reference.draw(self, on: canvas, snapshot: snapshot, showsNavigation: mountsNavigation,
                       storeDrawing: storeDrawing) { viewport in
            guard mountsNavigation else { return }
            let useFighterCarViewport = storeDrawing == nil && self == .navHUD && guidance.car
            panel.drawNavigationMap(guidance, in: useFighterCarViewport ? GuidanceFrame.mapRect : viewport)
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
    func formatPower(_ p: Double) -> String {
        let text = MotorPowerGauge.display(p)
        return text.number+" "+text.unit
    }

    func drawTireReadings(in frame: CGRect, light: Bool) {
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
        let scale = min(frame.width / 184, frame.height / 39)
        let halfWidth = 92 * scale
        let groupWidth = 82 * scale
        let pressureY = frame.midY - 16 * scale
        let temperatureY = frame.midY + 2 * scale
        for (index, (label, pressure, temperature)) in wheels.enumerated() {
            let x = frame.midX + CGFloat(index - 1) * halfWidth + (halfWidth - groupWidth) / 2
            let pressureText = pressure.map { String(format: "%.1f", $0) } ?? "—"
            let temperatureText = temperature.map { String(format: "%.0f", $0) } ?? "—"
            let level = StockTires.alertLevel(pressureBar: pressure, temperatureC: temperature)
            let temperatureLevel = StockTires.alertLevel(pressureBar: nil, temperatureC: temperature)
            let alertInk = tireAlertInk(level, normal: numberInk, light: light)
            let temperatureInk = tireAlertInk(temperatureLevel, normal: numberInk, light: light)
            type(label, x, frame.midY - 8 * scale, 16 * scale, 16 * scale, numberInk, .center, weight: .black)
            if level > 0 { dot(x + 8 * scale, frame.midY + 13 * scale, 2.5 * scale, alertInk) }
            type(pressureText, x + 18 * scale, pressureY, 38 * scale, 16 * scale,
                 pressure == nil ? numberInk : alertInk, .right, weight: .black)
            type("bar", x + 59 * scale, pressureY + 6 * scale, 23 * scale, 10 * scale, unitInk)
            type(temperatureText, x + 18 * scale, temperatureY, 38 * scale, 14 * scale,
                 temperatureInk, .right, weight: .heavy)
            type("°C", x + 59 * scale, temperatureY + 4 * scale, 23 * scale, 10 * scale, unitInk)
        }
    }

    private func tireAlertInk(_ level: Int, normal: UIColor, light: Bool) -> UIColor {
        switch level {
        case 2: return rgb(light ? 0xb31729 : 0xff6576)
        case 1: return rgb(light ? 0xa94b00 : 0xffbc58)
        default: return normal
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
        if outline {
            attrs[.strokeWidth] = 4
            attrs[.strokeColor] = color
        }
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
        let textTop = y + (height - ink.height * scale) / 2
        let rasterSize = height * scale
        var adaptive: WallpaperTextContrast.Style?
        if let wallpaperText = c.wallpaperText, !outline {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            if color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
                let fill = rgba(red * 255, green * 255, blue * 255, alpha)
                adaptive = wallpaperText.style(for: fill, size: rasterSize,
                                               in: CGRect(x: left, y: textTop, width: rendered, height: ink.height * scale))
            }
        }
        let fillLine: CTLine
        if let fill = adaptive?.fill {
            attrs[.foregroundColor] = UIColor(red: fill.r / 255, green: fill.g / 255, blue: fill.b / 255, alpha: fill.a)
            fillLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        } else {
            fillLine = line
        }
        ctx.saveGState()
        ctx.translateBy(x: left - bounds.minX * scale, y: textTop + ink.maxY * scale)
        ctx.scaleBy(x:scale,y:-scale)
        ctx.concatenate(CGAffineTransform(a:1,b:0,c:shear,d:1,tx:0,ty:0))
        ctx.textMatrix = .identity
        if let adaptive {
            let edge = adaptive.edge
            attrs[.strokeWidth] = adaptive.width / rasterSize * 100
            attrs[.strokeColor] = UIColor(red: edge.r / 255, green: edge.g / 255, blue: edge.b / 255, alpha: edge.a)
            ctx.textPosition = .zero
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs)), ctx)
        }
        if let glow { ctx.setShadow(offset:.zero,blur:9,color:glow.cgColor) }
        ctx.textPosition = .zero
        CTLineDraw(fillLine,ctx)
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
        guard let watts = meter.watts else { type("—",x,y,width,height,muted,align); return }
        let parts = splitPowerValue(watts, percentage: s.powerPercentDisplay, compact: false)
        let text = (number: parts.value, unit: parts.unit)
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

    func drawFireflyNOS(center: CGPoint, dialRadius: CGFloat) {
        guard let value = s.stockVehicle.nosPercent else { return }
        let percent = min(100, max(0, value))
        let accent = rgb(s.stockVehicle.nosReleaseStartedAt == nil ? 0xcca5ff : 0xff6a89)
        let radius = dialRadius + 19
        // The upper-left segment passes under the theme's logo.
        drawNOSProgress(start: -133, end: 133, gap: -37 ... -6, percent: percent) { from, to, filled in
            arc(center.x, center.y, radius, from, to, filled ? accent : accent.withAlphaComponent(0.28), 3.2)
        }
        type("NOS \(percent)%", center.x + 46, center.y + 119, 78, 11, accent, .center)
    }

    func drawFireflyNOSInside(_ panel: CGPath) {
        guard s.centerNOSPhase == nil, s.nosGlowIntensity > 0 else { return }
        c.ctx.saveGState()
        defer { c.ctx.restoreGState() }
        c.ctx.addPath(panel)
        c.ctx.clip()
        DashCanvas.drawNOSAmbient(in: c.ctx, screen: .fiveInch, intensity: s.nosGlowIntensity,
                                   strength: s.nosEffectStrength)
    }

    func dial(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ start: UIColor,_ end: UIColor, innerPower: Bool = false) {
        let extent: CGFloat = innerPower ? 138 : 122
        let first = -extent, span = extent*2, count = 54, step = span/CGFloat(count)
        arc(x,y,r+12,first,extent,start.withAlphaComponent(0.20),1.4)
        for i in 0..<count {
            let f = CGFloat(i)/CGFloat(count), a = first+CGFloat(i)*step
            let tint = mix(start,end,min(1,f*1.7))
            let active = f < fraction
            let ink = active ? tint : (i > 44 && innerPower ? red.withAlphaComponent(0.20) : rgb(0x1f2833))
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

    func drawFireflyArtwork(compact: Bool) {
        c.ctx.saveGState()
        if compact {
            // Move the character below the map, clear of the vehicle's upper-right overlay.
            let artworkTop = DashboardTheme.fireflyNavigationViewport.maxY + 2
            c.ctx.clip(to: CGRect(x: 320, y: artworkTop, width: 296, height: 413 - artworkTop))
            c.ctx.translateBy(x: 141, y: 139)
            c.ctx.scaleBy(x: 0.74, y: 0.74)
        }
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
        if compact {
            gradient(mask, CGPoint(x: 0, y: 168), CGPoint(x: 0, y: 195), [.clear, .white])
        }
        c.ctx.endTransparencyLayer()
        c.ctx.restoreGState()
    }

    func firefly(showsNavigation: Bool) {
        let mint=rgb(0x78f4dc),edge=rgb(0x347265)
        c.background(rgb(0x081519))
        DashCanvas.drawNOSBackground(in: c.ctx, screen: .fiveInch, phase: s.centerNOSPhase,
                                     intensity: s.nosGlowIntensity, strength: s.nosEffectStrength)
        drawFireflyArtwork(compact: showsNavigation)
        Self.layers["hsr_logo"]?.draw(in:CGRect(x:17,y:49,width:145,height:81))
        live(showsNavigation ? 200 : 484,54,pill:122)
        let dialCenter = CGPoint(x:184,y:258)
        let dialRadius: CGFloat = 136
        dial(dialCenter.x,dialCenter.y,dialRadius,mint,rgb(0xd6ef9d),innerPower:true)
        drawFireflyNOS(center: dialCenter, dialRadius: dialRadius)
        type(speed,88,209,189,81,rgb(0xf5ffea),.center,italic:true,weight:.black,glow:mint.withAlphaComponent(0.8))
        type("K M / H",127,299,113,11,mint,.center)
        if meter.watts != nil {
            inlinePower(115,333,137,21,align:.center,color:meter.level == .recovery ? green : .white)
            type(drive,131,362,106,11,driveInk,.center)
        } else {
            type(String(format: "%+.2f G", s.longitudinalG),115,333,137,21,.white,.center)
            type("纵向加速度",131,362,106,11,muted,.center)
        }
        let pane=path([(616,286),(628,274),(834,274),(834,390),(822,402),(616,402)])
        c.fillPath(pane,color:rgb(0x0b1b1c).withAlphaComponent(0.83))
        drawFireflyNOSInside(pane)
        c.strokePath(pane,color:edge,width:1.6)
        type("电量",630,287,75,11,muted);type("续航",742,287,77,11,muted,.right)
        type(charge,630,307,79,17);type(range,714,307,106,17,mint,.right)
        for i in 0..<10 { rect(630+19.3*CGFloat(i),330,17,8,CGFloat(i)<ceil(CGFloat(s.batteryPercent ?? 0)/10) ? mint : rgb(0x233132)) }
        chart(CGRect(x:630,y:351,width:190,height:36),mint)
        for (left,right) in [(CGFloat(16),CGFloat(607)),(616,834)] {
            let strip=path([(left+10,414),(right,414),(right-10,466),(left,466)])
            c.fillPath(strip,color:rgb(0x0a181b).withAlphaComponent(0.78))
            drawFireflyNOSInside(strip)
            c.strokePath(strip,color:edge,width:1.5)
        }
        let values=[("里程",trip,UIColor.white),("计时",time,mint),("极速",peak,rgb(0xf9d06e)),("均速",mean,mint)]
        for (i,v) in values.enumerated() {
            let x=CGFloat([34,175,315,455][i]);type(v.0,x,424,71,10,muted);type(v.1,x,442,128,16,v.2)
        }
        type("峰值输出",633,424,85,10,muted);type(peakPower,633,442,90,15,orange)
        type("最大回收",731,424,85,10,muted,.right);type(regen,729,442,87,15,green,.right)
    }

}
