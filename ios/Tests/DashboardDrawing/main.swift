import UIKit
import CoreVideo

func pixels(_ image: CGImage, width w: Int = 106, height h: Int = 60) -> [UInt8] {
    var rgba = [UInt8](repeating: 0, count: w*h*4)
    rgba.withUnsafeMutableBytes { bytes in
        let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(image, in: CGRect(x: 0,y: 0,width: w,height: h))
    }
    return rgba
}

func changedPixels(_ first: CGImage, _ second: CGImage) -> (bounds: CGRect, count: Int)? {
    let w = first.width, h = first.height
    precondition(second.width == w && second.height == h)
    let a = pixels(first, width: w, height: h)
    let b = pixels(second, width: w, height: h)
    var x0 = w, x1 = -1, y0 = h, y1 = -1
    var count = 0
    for y in 0..<h {
        for x in 0..<w {
            let index = (y*w + x)*4
            if a[index] == b[index] && a[index+1] == b[index+1] && a[index+2] == b[index+2] { continue }
            count += 1
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        }
    }
    guard count > 0 else { return nil }
    return (CGRect(x: x0, y: y0, width: x1-x0+1, height: y1-y0+1), count)
}

func nosPixelLimit(for theme: DashboardTheme) -> Int {
    theme == .virtualCockpit ? 7_500 : 5_000
}

func verifyNOS(_ base: CGImage, _ empty: CGImage, _ full: CGImage, theme: DashboardTheme) {
    guard let first = changedPixels(base, empty), let second = changedPixels(base, full),
          let fill = changedPixels(empty, full) else {
        preconditionFailure("\(theme): missing NOS value or fill")
    }
    for change in [first, second, fill] {
        precondition(change.count < nosPixelLimit(for: theme) && change.bounds.minY >= 48,
                     "\(theme): NOS changed \(change.count) pixels at \(change.bounds)")
    }
}

DispatchQueue.global(qos: .userInitiated).async {
    precondition(!Thread.isMainThread)
    let renderer = DashboardRenderer()
    var snapshot = TelemetrySnapshot()
    snapshot.speedKph = 24.5
    snapshot.vehiclePowerWatts = 538
    snapshot.timestamp = Date(timeIntervalSinceReferenceDate: 10)
    var tireSnapshot = snapshot
    tireSnapshot.stockVehicle.tires.frontPressureBar = 3.10
    tireSnapshot.stockVehicle.tires.rearTemperatureC = 29.7
    let raw = Data(#"{"schema":1,"revision":1,"themes":{"virtualCockpit":{"slots":{"329,218":{"dx":18,"color":"FF2244"}},"needleGlow":20}}}"#.utf8)
    let style = try! ThemeResources.parse(raw).themes["virtualCockpit"]!
    for theme in DashboardTheme.allCases {
        autoreleasepool {
            let active = theme == .virtualCockpit ? style : ThemeStyle()
            let preview = renderer.renderPreviewImage(snapshot:snapshot,theme:theme,style:active)!.cgImage!
            // CI environments can lack the IOSurface service. Exercise the same
            // BGRA byte layout in a heap-backed buffer in that case.
            var heap: CVPixelBuffer?
            CVPixelBufferCreate(nil,848,480,kCVPixelFormatType_32BGRA,nil,&heap)
            let target = renderer.makePixelBuffer() ?? heap!
            precondition(renderer.render(snapshot:snapshot,theme:theme,into:target,style:active))
            let image = renderer.previewFrame(from: target)!.cgImage!
            let ref = pixels(preview), shared = pixels(image)
            let error = zip(ref,shared).reduce(0.0) { $0 + Double(abs(Int($1.0)-Int($1.1))) } / Double(ref.count)
            precondition(error < 8, "\(theme): frame mismatch \(error)")
            let withTires = renderer.renderPreviewImage(snapshot: tireSnapshot, theme: theme, style: active)!.cgImage!
            precondition(withTires.width == preview.width && withTires.height == preview.height)
            var alerted = tireSnapshot
            // Both values print as 3.1 bar. Only the warning changes the glyphs.
            alerted.stockVehicle.tires.frontPressureBar = 3.12
            let warning = renderer.renderPreviewImage(snapshot: alerted, theme: theme, style: active)!.cgImage!
            guard let tireInk = changedPixels(withTires, warning)?.bounds else {
                preconditionFailure("\(theme): missing tire readings or warning")
            }
            let maxAlertHeight = theme == .firefly ? DashboardTheme.fireflyTireReadingsFrame.height : 28
            precondition(tireInk.width < 95 && tireInk.height <= maxAlertHeight && tireInk.minY > 48,
                         "\(theme): tire warning changed layout or drew twice \(tireInk)")
            if theme == .firefly {
                precondition(DashboardTheme.fireflyTireReadingsFrame.contains(tireInk), "\(theme): tire fallback moved")
            } else {
                precondition(!CGRect(x: 324, y: 438, width: 200, height: 39).contains(tireInk),
                             "\(theme): still uses the generic tire strip")
            }
            precondition(renderer.render(snapshot: tireSnapshot, theme: theme, into: target, style: active))
            let tiresProjected = renderer.previewFrame(from: target)!.cgImage!
            precondition(pixels(tiresProjected.cropping(to: tireInk)!) == pixels(withTires.cropping(to: tireInk)!),
                         "\(theme): different tire readings in projection")
            var nos = tireSnapshot
            nos.stockVehicle.nosPercent = 0
            let emptyNOS = renderer.renderPreviewImage(snapshot: nos, theme: theme, style: active)!.cgImage!
            precondition(renderer.render(snapshot: nos, theme: theme, into: target, style: active))
            let emptyProjected = renderer.previewFrame(from: target)!.cgImage!
            nos.stockVehicle.nosPercent = 100
            let fullNOS = renderer.renderPreviewImage(snapshot: nos, theme: theme, style: active)!.cgImage!
            precondition(renderer.render(snapshot: nos, theme: theme, into: target, style: active))
            let fullProjected = renderer.previewFrame(from: target)!.cgImage!
            verifyNOS(withTires, emptyNOS, fullNOS, theme: theme)
            verifyNOS(tiresProjected, emptyProjected, fullProjected, theme: theme)
            if theme == .virtualCockpit {
                let crest = CGRect(x: 424, y: 48, width: 1, height: 24)
                let stroke = changedPixels(withTires.cropping(to: crest)!, fullNOS.cropping(to: crest)!)
                precondition((stroke?.count ?? 0) >= 6, "Virtual Cockpit NOS outer arc is too thin")
            }
            if theme == .hyperdrive {
                // Full NOS should trace the sides and top of the speed dial.
                let rim = [CGRect(x: 70, y: 226, width: 22, height: 58),
                           CGRect(x: 234, y: 78, width: 34, height: 10),
                           CGRect(x: 410, y: 226, width: 22, height: 58)]
                for area in rim {
                    precondition(changedPixels(withTires.cropping(to: area)!, fullNOS.cropping(to: area)!) != nil,
                                 "Hyperdrive NOS does not follow the speed dial at \(area)")
                }
            }
            let tireRegion = pixels(withTires.cropping(to: tireInk)!)
            for frame in [emptyNOS, fullNOS, emptyProjected, fullProjected] {
                precondition(pixels(frame.cropping(to: tireInk)!) == tireRegion,
                             "\(theme): NOS obscured the tire readings")
            }
            let afterTires = renderer.renderPreviewImage(snapshot: snapshot, theme: theme, style: active)!.cgImage!
            precondition(pixels(afterTires) == ref, "\(theme): stale tire layout after samples expire")
            if theme == .virtualCockpit {
                let base = renderer.renderPreviewImage(snapshot:snapshot,theme:theme)!.cgImage!
                precondition(pixels(base) != ref, "Style did not change the rendered dashboard")
            }
            print("\(theme.rawValue): mean pixel difference \(error), tire warning at \(tireInk)")
        }
    }
    print("PASS live tire readings in preview and projection for every dashboard theme")
    print("PASS NOS empty and full levels preserve dashboard geometry and tire readings in all themes")

    var burst = tireSnapshot
    burst.stockVehicle.nosPercent = 89
    burst.stockVehicle.nosReleaseStartedAt = 99.8
    let lowerGlowRows: [(DashboardTheme, Int)] = [(.virtualCockpit, 451), (.warpTunnel, 463), (.firefly, 460)]
    for (theme, y) in lowerGlowRows {
        let quiet = renderer.renderPreviewImage(snapshot: burst, theme: theme)!.cgImage!
        var active = burst
        active.nosGlowIntensity = 1
        let glow = renderer.renderPreviewImage(snapshot: active, theme: theme)!.cgImage!
        for x in [29, 797] {
            let sample = CGRect(x: x, y: y, width: 20, height: 4)
            let before = pixels(quiet.cropping(to: sample)!, width: 20, height: 4)
            let after = pixels(glow.cropping(to: sample)!, width: 20, height: 4)
            let redRise = stride(from: 0, to: after.count, by: 4).reduce(0.0) { sum, i in
                let red = Double(after[i]) - Double(before[i])
                let other = Double(after[i+1]) + Double(after[i+2]) - Double(before[i+1]) - Double(before[i+2])
                return sum + red - other / 2
            } / Double(after.count / 4)
            precondition(redRise > 35, "\(theme): lower cards hid the NOS release glow at x=\(x)")
        }
    }
    print("PASS unobscured NOS release glow around the lower cards")

    var parked = TelemetrySnapshot()
    parked.timestamp = Date(timeIntervalSinceReferenceDate: 240)
    let warpFirst = renderer.renderPreviewImage(snapshot: parked, theme: .warpTunnel)!.cgImage!
    parked.timestamp += 0.24
    let warpSecond = renderer.renderPreviewImage(snapshot: parked, theme: .warpTunnel)!.cgImage!
    precondition(pixels(warpFirst) != pixels(warpSecond), "WarpTunnel should keep moving while parked")
    for region in [CGRect(x: 0, y: 0, width: 848, height: 48),
                   CGRect(x: 616, y: 48, width: 228, height: 220)] {
        let oldPixels = pixels(warpFirst.cropping(to: region)!)
        precondition(oldPixels == pixels(warpSecond.cropping(to: region)!),
                     "Warp motion crossed the native instrument overlay")
    }
    print("PASS parked WarpTunnel animation and instrument keepouts")
    // Both navigation modes must leave the same instrument pixels outside the map.
    let viewport = GuidanceFrame.mapRect
    precondition(viewport == CGRect(x: 12, y: 49, width: 218, height: 216))
    var car = GuidanceFrame()
    car.car = true
    func preview(_ frame: GuidanceFrame, showsNavigation: Bool = true) -> CGImage {
        renderer.renderPreviewImage(snapshot: snapshot, theme: .navHUD,
                                    guidance: frame, showsNavigation: showsNavigation)!.cgImage!
    }
    let ordinary = preview(GuidanceFrame())
    let modes = NavigationMapMode.allCases.map { preview(.preview(mode: $0, elapsed: 10)) }
    for i in 0..<modes.count {
        for j in modes.indices where i < j {
            precondition(pixels(modes[i].cropping(to: viewport)!) != pixels(modes[j].cropping(to: viewport)!),
                         "Map modes must differ inside the navigation panel")
        }
    }
    let outside = [
        CGRect(x: 0, y: 0, width: 848, height: 48),
        CGRect(x: 0, y: 48, width: 4, height: 220),
        CGRect(x: 232, y: 48, width: 616, height: 220),
        CGRect(x: 0, y: 268, width: 848, height: 212)
    ]
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    for area in outside {
        for image in modes.dropFirst() {
            precondition(pixels(image.cropping(to: area)!) == pixels(modes[0].cropping(to: area)!))
        }
    }
    var riding = GuidanceFrame.preview(mode: .flat)
    riding.travelHeading = 90
    for mode in [NavigationMapMode.flat, .perspective] {
        riding.mapMode = mode
        riding.headingUp = false
        let north = preview(riding)
        precondition(riding.mapAngle == 0)
        riding.headingUp = true
        let along = preview(riding)
        precondition(abs(riding.mapAngle - .pi/2) < 0.001)
        precondition(pixels(north.cropping(to: viewport)!) != pixels(along.cropping(to: viewport)!))
        for area in outside {
            precondition(pixels(north.cropping(to: area)!) == pixels(along.cropping(to: area)!))
        }
    }
    let page = UIGraphicsImageRenderer(size: CGSize(width:360,height:356), format:format).image { context in
        UIColor.darkGray.setFill()
        context.fill(CGRect(x:0,y:0,width:360,height:356))
        UIColor.orange.setFill()
        context.fill(CGRect(x:16,y:34,width:98,height:116))
    }
    var web = GuidanceFrame()
    web.car = true; web.carImage = page; web.travelHeading = 90
    let upright = preview(web)
    web.headingUp = false
    precondition(pixels(preview(web)) == pixels(upright))
    for area in outside {
        precondition(pixels(upright.cropping(to: area)!) == pixels(ordinary.cropping(to: area)!))
    }
    print("Passed map orientation, preserved provider page and map panel bounds")
    for size in [viewport.size, CGSize(width: 100, height: 240), CGSize(width: 240, height: 100)] {
        car.carImage = UIGraphicsImageRenderer(size: size, format: format).image {
            UIColor.magenta.setFill()
            $0.fill(CGRect(origin: .zero, size: size))
        }
        car.carPin = size == viewport.size ? CGPoint(x: 0.5, y: 0.5) : nil
        let image = preview(car)
        for area in outside {
            precondition(pixels(ordinary.cropping(to: area)!) == pixels(image.cropping(to: area)!))
        }
        let scale = min(viewport.width / size.width, viewport.height / size.height)
        let width = size.width * scale, height = size.height * scale
        let fit = CGRect(x: viewport.midX-width/2, y: viewport.midY-height/2, width: width, height: height)
        func isMap(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let rgb = pixels(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!)
            return rgb[0] > 230 && rgb[1] < 30 && rgb[2] > 230
        }
        for x in stride(from: viewport.minX+12, to: viewport.maxX-12, by: 9) {
            for y in stride(from: viewport.minY+12, to: viewport.maxY-12, by: 9) {
                let point = CGPoint(x: x, y: y)
                if (abs(x-viewport.midX) < 9 && abs(y-viewport.midY) < 9) ||
                    [abs(x-fit.minX),abs(x-fit.maxX),abs(y-fit.minY),abs(y-fit.maxY)].min()! < 2 { continue }
                precondition(isMap(x,y) == fit.contains(point), "Map aspect or placement changed")
            }
        }
        if car.carPin != nil { precondition(!isMap(viewport.midX, viewport.midY)) }
        else {
            for mode in NavigationMapMode.allCases {
                var shared = car; shared.mapMode = mode
                precondition(pixels(preview(shared)) == pixels(image), "External map must keep its own view")
            }
        }
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil,848,480,kCVPixelFormatType_32BGRA,nil,&buffer) == kCVReturnSuccess)
        precondition(renderer.render(snapshot:snapshot,theme:.navHUD,into:buffer!,guidance:car))
        let projected = renderer.previewFrame(from: buffer!)!.cgImage!
        let reference = pixels(image)
        let difference = zip(reference,pixels(projected)).reduce(0.0) { $0 + Double(abs(Int($1.0)-Int($1.1))) }
        precondition(difference / Double(reference.count) < 8)
    }
    // The five-inch CarWithin decoder delivers BGRA pixel buffers.
    let mapVideo = DashboardMapVideoFrames(size: viewport.size)
    var decoded: CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil, 848, 480, kCVPixelFormatType_32BGRA, nil, &decoded) == kCVReturnSuccess)
    let source = decoded!
    CVPixelBufferLockBaseAddress(source, [])
    for y in 0..<480 {
        let row = CVPixelBufferGetBaseAddress(source)!.advanced(by: y * CVPixelBufferGetBytesPerRow(source))
        for x in 0..<848 {
            row.storeBytes(of: UInt32(y < 240 ? 0xffff0000 : 0xff0000ff), toByteOffset: x * 4, as: UInt32.self)
        }
    }
    CVPixelBufferUnlockBaseAddress(source, [])
    mapVideo.appendDecodedFrame(source)
    var live = GuidanceFrame()
    live.car = true
    live.carPlay = true
    live.carImage = UIImage(cgImage: mapVideo.latestImage()!)
    let phone = preview(live)
    let phoneWithTires = renderer.renderPreviewImage(snapshot: tireSnapshot, theme: .navHUD, guidance: live)!.cgImage!
    precondition(pixels(phoneWithTires.cropping(to: viewport)!) == pixels(phone.cropping(to: viewport)!),
                 "Tire readings changed the map's size or placement")
    var withNOS = snapshot
    withNOS.stockVehicle.nosPercent = 100
    let phoneWithNOS = renderer.renderPreviewImage(snapshot: withNOS, theme: .navHUD, guidance: live)!.cgImage!
    precondition(pixels(phoneWithNOS.cropping(to: viewport)!) == pixels(phone.cropping(to: viewport)!),
                 "NOS obscured the CarPlay map")
    var composed: CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil, 848, 480, kCVPixelFormatType_32BGRA, nil, &composed) == kCVReturnSuccess)
    precondition(renderer.render(snapshot: snapshot, theme: .navHUD, into: composed!, guidance: live))
    let projected = renderer.previewFrame(from: composed!)!.cgImage!
    for output in [phone, projected] {
        let top = pixels(output.cropping(to: CGRect(x: viewport.midX, y: viewport.midY-30, width: 1, height: 1))!)
        let bottom = pixels(output.cropping(to: CGRect(x: viewport.midX, y: viewport.midY+30, width: 1, height: 1))!)
        precondition(top[0] > 240 && top[2] < 10 && bottom[2] > 240 && bottom[0] < 10)
    }
    for area in outside {
        precondition(pixels(phone.cropping(to: area)!) == pixels(ordinary.cropping(to: area)!))
    }
    for frame in [GuidanceFrame(), .preview(mode: .simple), live] {
        let enabledPreview = preview(frame)
        let disabledPreview = preview(frame, showsNavigation: false)
        let hidden = pixels(disabledPreview.cropping(to: viewport)!)
        precondition(pixels(enabledPreview.cropping(to: viewport)!) != hidden)
        let idle = preview(GuidanceFrame(), showsNavigation: false)
        precondition(pixels(disabledPreview) == pixels(idle), "Hidden navigation changed the riding theme")
        precondition(renderer.render(snapshot: snapshot, theme: .navHUD, into: composed!,
                                     guidance: frame, showsNavigation: false))
        let disabledProjection = renderer.previewFrame(from: composed!)!.cgImage!
        precondition(pixels(disabledProjection.cropping(to: viewport)!) == hidden)
    }
    print("PASS turning navigation off clears the map panel in preview and projection")
    var nextLive = live
    nextLive.carImage = page
    var waitingForLocation = GuidanceFrame()
    waitingForLocation.car = true
    waitingForLocation.carNotice = "等待手机定位"
    var appleMap = waitingForLocation
    appleMap.carImage = page
    appleMap.carPin = CGPoint(x: 0.5, y: 0.5)
    var waitingForVideo = waitingForLocation
    waitingForVideo.carPlay = true
    waitingForVideo.carNotice = "等待地图视频画面"
    func navigationArea(for theme: DashboardTheme) -> CGRect {
        theme == .firefly ? DashboardTheme.fireflyNavigationViewport : CGRect(x: 4, y: 48, width: 228, height: 220)
    }
    let stockPanel = CGRect(x: NINEBOT_RIGHT_BOX.x, y: NINEBOT_RIGHT_BOX.y,
                            width: NINEBOT_RIGHT_BOX.width, height: NINEBOT_RIGHT_BOX.height)
    for theme in DashboardTheme.allCases {
        let mapArea = navigationArea(for: theme)
        precondition(!mapArea.intersects(stockPanel), "\(theme): the native cluster panel covers the map")
        func automotivePreview(_ frame: GuidanceFrame, enabled: Bool = true) -> CGImage {
            renderer.renderPreviewImage(snapshot: snapshot, theme: theme,
                                        guidance: frame, showsNavigation: enabled)!.cgImage!
        }
        let idle = renderer.renderPreviewImage(snapshot: snapshot, theme: theme, showsNavigation: false)!.cgImage!
        for (before, after, label) in [(waitingForLocation, appleMap, "Apple Maps"),
                                       (waitingForVideo, live, "CarPlay startup"),
                                       (live, nextLive, "CarPlay frame update"),
                                       (nextLive, appleMap, "Apple Maps after CarPlay")] {
            let first = automotivePreview(before)
            let second = automotivePreview(after)
            guard let change = changedPixels(first, second) else {
                preconditionFailure("\(theme): \(label) did not draw in the navigation viewport")
            }
            precondition(mapArea.contains(change.bounds), "\(theme): \(label) drew outside its viewport")
            precondition(renderer.render(snapshot: snapshot, theme: theme, into: composed!, guidance: after))
            let projected = renderer.previewFrame(from: composed!)!.cgImage!
            precondition(pixels(projected.cropping(to: mapArea)!) == pixels(second.cropping(to: mapArea)!),
                         "\(theme): \(label) disagreed in preview and projection")
        }
        for frame in [waitingForLocation, appleMap, waitingForVideo, live] {
            let active = automotivePreview(frame)
            precondition(changedPixels(active.cropping(to: mapArea)!, idle.cropping(to: mapArea)!) != nil,
                         "\(theme): no visible automotive map or placeholder")
            precondition(changedPixels(automotivePreview(frame, enabled: false), idle) == nil,
                         "\(theme): automotive map remained after navigation was disabled")
            precondition(renderer.render(snapshot: snapshot, theme: theme, into: composed!,
                                         guidance: frame, showsNavigation: false))
            let projected = renderer.previewFrame(from: composed!)!.cgImage!
            precondition(pixels(projected.cropping(to: mapArea)!) == pixels(idle.cropping(to: mapArea)!))
        }
    }
    print("PASS Apple Maps free cruise, CarPlay transitions and navigation toggle in every theme")
    for theme in DashboardTheme.allCases {
        let mapArea = navigationArea(for: theme)
        let flat = GuidanceFrame.preview(mode: .flat, elapsed: 10)
        let simple = GuidanceFrame.preview(mode: .simple, elapsed: 10)
        let phone = renderer.renderPreviewImage(snapshot: snapshot, theme: theme, guidance: flat)!.cgImage!
        let simplified = renderer.renderPreviewImage(snapshot: snapshot, theme: theme, guidance: simple)!.cgImage!
        guard let modeChange = changedPixels(phone, simplified) else {
            preconditionFailure("\(theme): cycling map did not mount")
        }
        precondition(mapArea.contains(modeChange.bounds), "\(theme): cycling map drew outside its own slot")
        precondition(renderer.render(snapshot: snapshot, theme: theme, into: composed!, guidance: simple))
        let video = renderer.previewFrame(from: composed!)!.cgImage!
        precondition(pixels(video.cropping(to: mapArea)!) == pixels(simplified.cropping(to: mapArea)!),
                     "\(theme): cycling map disagreed in preview and projection")
        let navWithNOS = renderer.renderPreviewImage(snapshot: withNOS, theme: theme, guidance: simple)!.cgImage!
        guard let change = changedPixels(simplified, navWithNOS) else {
            preconditionFailure("\(theme): NOS missing when cycling navigation is visible")
        }
        precondition(change.count < nosPixelLimit(for: theme), "\(theme): NOS changed the cycling layout")
        let visibleMap = theme == .firefly ? mapArea : viewport
        precondition(pixels(navWithNOS.cropping(to: visibleMap)!) == pixels(simplified.cropping(to: visibleMap)!),
                     "\(theme): NOS obscured the cycling map")
        if theme == .virtualCockpit {
            precondition(changedPixels(navWithNOS.cropping(to: stockPanel)!,
                                       simplified.cropping(to: stockPanel)!) == nil,
                         "Virtual Cockpit NOS entered the stock display area")
            var release = withNOS
            release.stockVehicle.nosReleaseStartedAt = 99.8
            release.nosGlowIntensity = 1
            let pulsing = renderer.renderPreviewImage(snapshot: release, theme: theme, guidance: simple)!.cgImage!
            for protected in [viewport, stockPanel] {
                precondition(changedPixels(pulsing.cropping(to: protected)!,
                                           simplified.cropping(to: protected)!) == nil,
                             "Virtual Cockpit release glow obscured a protected panel")
            }
        }
        if theme == .hyperdrive {
            let header = CGRect(x: 230, y: 48, width: 385, height: 30)
            precondition(changedPixels(navWithNOS.cropping(to: header)!, simplified.cropping(to: header)!) == nil,
                         "Hyperdrive NOS crossed the ride timer")
        }
    }
    print("PASS cycling map and projection in every theme")
    print("PASS decoded BGRA to dashboard preview and projection with upright map and intact telemetry")
    print("PASS fixed car map, free cruise pin, portrait and landscape sharing, preview and projection")
    print("PASS off-main drawing, shared projection frames and hot style changes")
    exit(0)
}
dispatchMain()

