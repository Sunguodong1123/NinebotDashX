import UIKit

enum DashboardThemeThumbnails {
    private static let cache = NSCache<NSString, UIImage>()
    private static let renderQueue = DispatchQueue(label: "app.ninebot.dash.theme-thumbnails", qos: .userInitiated)

    static func image(for theme: DashboardTheme) async -> UIImage? {
        let name = theme.rawValue
        if let thumbnail = cache.object(forKey: name as NSString) { return thumbnail }
        guard !Task.isCancelled else { return nil }

        return await withCheckedContinuation { continuation in
            renderQueue.async {
                let key = name as NSString
                // Recheck on the queue when two cells request the same theme.
                if let thumbnail = cache.object(forKey: key) {
                    continuation.resume(returning: thumbnail)
                    return
                }
                let thumbnail = autoreleasepool { render(theme) }
                if let thumbnail {
                    cache.setObject(thumbnail, forKey: key)
                }
                continuation.resume(returning: thumbnail)
            }
        }
    }

    private static func render(_ theme: DashboardTheme) -> UIImage? {
        // Give each gallery image its own animation state and a fixed sample ride.
        let renderer = DashboardRenderer()
        var route: GuidanceFrame?
        if theme == .navHUD {
            route = GuidanceFrame.preview(mode: .flat)
            route?.eta = nil
        }
        guard let frame = renderer.renderPreviewImage(snapshot: sample, theme: theme,
                                                      guidance: route) else { return nil }
        let size = CGSize(width: CGFloat(DashboardRenderer.width) / 2,
                          height: CGFloat(DashboardRenderer.height) / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            frame.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static let sample: TelemetrySnapshot = {
        var snapshot = TelemetrySnapshot()
        snapshot.isSimulated = true
        snapshot.hasGPSFix = true
        snapshot.timestamp = Date(timeIntervalSinceReferenceDate: 2)
        snapshot.speedKph = 43
        snapshot.maxSpeedKph = 59
        snapshot.avgSpeedKph = 27
        snapshot.tripDistanceKm = 5.6
        snapshot.tripDurationSec = 742
        snapshot.speedHistory = [14, 17, 16, 22, 32, 38, 42, 37, 41, 39, 43]
        snapshot.vehiclePowerWatts = 1850
        snapshot.peakPowerWatts = 3500
        snapshot.peakRegenWatts = 640
        snapshot.batteryPercent = 88
        snapshot.batteryVoltage = 71
        snapshot.vehicleRangeKm = 63.4
        snapshot.altitudeMeters = 43
        snapshot.headingDegrees = 119
        snapshot.longitudinalG = 0.23
        snapshot.stockVehicle.tires = .example
        return snapshot
    }()
}
