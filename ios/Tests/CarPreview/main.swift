import CoreLocation
import UIKit

@MainActor func checkCarMapSources() {
    let nav = RideNavigation()
    nav.setEnabled(true)
    nav.setMode(2)
    let pixels = CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 32,
                           space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    for provider in NavigationProvider.allCases {
        nav.select(provider)
        let cruising = nav.carFrame(liveVideo: false, image: nil)
        precondition(cruising.car && !cruising.carPlay && cruising.carNotice == "等待手机定位")
        let pending = nav.carFrame(liveVideo: true, image: nil)
        precondition(pending.car && pending.carPlay && pending.carImage == nil && pending.carNotice == "等待地图视频画面")
        let live = nav.carFrame(liveVideo: true, image: pixels)
        precondition(live.car && live.carPlay && live.carImage?.cgImage === pixels && live.carPin == nil)
    }
    // Collect a phone fix while the CarPlay source owns the map. Holding that
    // source suppresses real Apple tile requests during this test.
    nav.usesCarPlayVideo = true
    nav.locate(CLLocation(coordinate: CLLocationCoordinate2D(latitude: 39.91, longitude: 116.4),
                          altitude: 50, horizontalAccuracy: 8, verticalAccuracy: 10, timestamp: Date()))
    let fallback = nav.carFrame(liveVideo: false, image: nil)
    precondition(fallback.car && !fallback.carPlay && fallback.carImage == nil)
    precondition(fallback.carNotice == "正在加载街道地图")
    let pendingAfterFix = nav.carFrame(liveVideo: true, image: nil)
    precondition(pendingAfterFix.carPlay && pendingAfterFix.carNotice == "等待地图视频画面")
    print("PASS Apple Maps cruise fallback and built-in CarPlay map frames for both providers")
}
MainActor.assumeIsolated { checkCarMapSources() }
