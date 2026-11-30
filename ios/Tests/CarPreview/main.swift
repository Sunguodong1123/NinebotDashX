import UIKit

@MainActor func checkCarMapSources() {
    let nav = RideNavigation()
    nav.setMode(2)
    let pixels = CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 32,
                           space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    for provider in NavigationProvider.allCases {
        nav.select(provider)
        let cruising = nav.carFrame(liveVideo: false, image: nil)
        precondition(cruising.car && cruising.carNotice == "等待手机定位")
        let pending = nav.carFrame(liveVideo: true, image: nil)
        precondition(pending.carImage == nil && pending.carNotice == "等待地图视频画面")
        let live = nav.carFrame(liveVideo: true, image: pixels)
        precondition(live.carImage?.cgImage === pixels && live.carPin == nil)
    }
    print("PASS Apple Maps cruise fallback and built-in CarPlay map frames for both providers")
}
MainActor.assumeIsolated { checkCarMapSources() }
