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

DispatchQueue.global(qos: .userInitiated).async {
    precondition(!Thread.isMainThread)
    let renderer = DashboardRenderer()
    var snapshot = TelemetrySnapshot()
    snapshot.speedKph = 24.5
    snapshot.vehiclePowerWatts = 538
    snapshot.timestamp = Date(timeIntervalSinceReferenceDate: 10)
    var tireSnapshot = snapshot
    tireSnapshot.stockVehicle.tires.frontPressureBar = 2.44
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
            let frame = theme.tireReadingsFrame
            let dashboard = CGRect(x: 0, y: 0, width: preview.width, height: preview.height)
            precondition(dashboard.contains(frame))
            let tirePixels = pixels(withTires.cropping(to: frame)!)
            precondition(tirePixels != pixels(preview.cropping(to: frame)!), "\(theme): missing tire readings")
            let unpaintedTireAreas = [
                CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: 2),
                CGRect(x: frame.midX - 1, y: frame.minY, width: 2, height: frame.height)
            ]
            let outsideTires = [
                CGRect(x: 0, y: 0, width: dashboard.width, height: frame.minY),
                CGRect(x: 0, y: frame.minY, width: frame.minX, height: frame.height),
                CGRect(x: frame.maxX, y: frame.minY, width: dashboard.maxX - frame.maxX, height: frame.height),
                CGRect(x: 0, y: frame.maxY, width: dashboard.width, height: dashboard.maxY - frame.maxY)
            ]
            for area in outsideTires + unpaintedTireAreas {
                let oldArea = preview.cropping(to: area)!
                let newArea = withTires.cropping(to: area)!
                precondition(pixels(newArea, width: newArea.width, height: newArea.height) ==
                             pixels(oldArea, width: oldArea.width, height: oldArea.height),
                             "\(theme): tire readings changed existing instrument pixels")
            }
            precondition(renderer.render(snapshot: tireSnapshot, theme: theme, into: target, style: active))
            let tiresProjected = renderer.previewFrame(from: target)!.cgImage!
            precondition(pixels(tiresProjected.cropping(to: frame)!) == tirePixels,
                         "\(theme): different tire readings in projection")
            if theme == .virtualCockpit {
                let base = renderer.renderPreviewImage(snapshot:snapshot,theme:theme)!.cgImage!
                precondition(pixels(base) != ref, "Style did not change the rendered dashboard")
            }
            print("\(theme.rawValue): mean pixel difference \(error)")
        }
    }
    print("PASS live tire readings in preview and projection for every dashboard theme")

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
        CGRect(x: 0, y: 0, width: 848, height: 49),
        CGRect(x: 0, y: 49, width: 12, height: 216),
        CGRect(x: 230, y: 49, width: 618, height: 216),
        CGRect(x: 0, y: 265, width: 848, height: 215)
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
    live.carImage = UIImage(cgImage: mapVideo.latestImage()!)
    let phone = preview(live)
    let phoneWithTires = renderer.renderPreviewImage(snapshot: tireSnapshot, theme: .navHUD, guidance: live)!.cgImage!
    precondition(pixels(phoneWithTires.cropping(to: viewport)!) == pixels(phone.cropping(to: viewport)!),
                 "Tire readings changed the map's size or placement")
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
        precondition(stride(from: 0, to: hidden.count, by: 4).allSatisfy { index in
            hidden[index..<(index + 3)].allSatisfy { $0 == 0 }
        })
        precondition(renderer.render(snapshot: snapshot, theme: .navHUD, into: composed!,
                                     guidance: frame, showsNavigation: false))
        let disabledProjection = renderer.previewFrame(from: composed!)!.cgImage!
        precondition(pixels(disabledProjection.cropping(to: viewport)!) == hidden)
        for area in outside {
            precondition(pixels(disabledPreview.cropping(to: area)!) == pixels(enabledPreview.cropping(to: area)!))
        }
    }
    print("PASS turning navigation off clears the map panel in preview and projection")
    for theme in DashboardTheme.allCases where theme != .navHUD {
        let baseline = renderer.renderPreviewImage(snapshot: snapshot, theme: theme)!.cgImage!
        let withCarPlay = renderer.renderPreviewImage(snapshot: snapshot, theme: theme, guidance: live)!.cgImage!
        let baselineMapArea = baseline.cropping(to: viewport)!
        precondition(pixels(withCarPlay.cropping(to: viewport)!) == pixels(baselineMapArea))
        precondition(renderer.render(snapshot: snapshot, theme: theme, into: composed!, guidance: live))
        let projectedWithCarPlay = renderer.previewFrame(from: composed!)!.cgImage!
        precondition(renderer.render(snapshot: snapshot, theme: theme, into: composed!))
        let projectedBaseline = renderer.previewFrame(from: composed!)!.cgImage!
        precondition(pixels(projectedWithCarPlay.cropping(to: viewport)!) ==
                     pixels(projectedBaseline.cropping(to: viewport)!))
    }
    print("PASS CarPlay picture is exclusive to the navigation dashboard")
    print("PASS decoded BGRA to dashboard preview and projection with upright map and intact telemetry")
    print("PASS fixed car map, free cruise pin, portrait and landscape sharing, preview and projection")
    print("PASS off-main drawing, shared projection frames and hot style changes")
    exit(0)
}
dispatchMain()

