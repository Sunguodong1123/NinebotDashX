import Foundation

/// Stabilizes the G gauge at both motion-sensor and GPS sample rates.
struct AccelerationDisplayFilter {
    private var lastTime: TimeInterval?
    private var smoothed = 0.0
    private var displayed = 0.0

    mutating func update(_ raw: Double, at time: TimeInterval) -> Double {
        guard raw.isFinite, time.isFinite else {
            self = Self()
            return 0
        }
        if let lastTime, time <= lastTime { return displayed }
        let dt = time - (lastTime ?? time)
        lastTime = time
        guard dt < 2.5 else {
            smoothed = 0
            displayed = 0
            return 0
        }
        let input = min(1, max(-1, raw))
        smoothed += (input - smoothed) * -expm1(-dt / 0.25)
        if abs(input - smoothed) < 0.0001 { smoothed = input }
        let magnitude = abs(smoothed)
        let entering = displayed == 0 || displayed.sign != smoothed.sign
        if magnitude <= 0.04 || (entering && magnitude < 0.08) {
            displayed = 0
        } else if entering || abs(smoothed - displayed) >= 0.035 {
            // Keep the current 0.05 G step near its midpoint with the adjacent step.
            displayed = (smoothed * 20).rounded() / 20
        }
        return displayed
    }
}
