import Foundation

var filter = AccelerationDisplayFilter()
var tick = 0
func sample(_ g: Double) -> Double {
    tick += 1
    return filter.update(g, at: Double(tick) / 50)
}

for _ in 0..<200 {
    precondition(sample(-0.01) == 0 && sample(0.01) == 0)
}
for _ in 0..<100 { precondition(sample(0) == 0) }
precondition(sample(1) == 0, "one 20 ms bump at rest")
for _ in 0..<100 { precondition(sample(0.06) == 0) }
for _ in 0..<15 { _ = sample(0.20) }
precondition(sample(0.20) > 0)
for _ in 0..<100 { _ = sample(0.20) }
for _ in 0..<120 {
    precondition(sample(0.22) == 0.20 && sample(0.23) == 0.20, "step boundary noise")
}
for _ in 0..<100 { _ = sample(-0.25) }
precondition(sample(-0.25) == -0.25, "braking")
for _ in 0..<100 { _ = sample(-0.055) }
precondition(sample(-0.055) == -0.05, "held above the release threshold")
for _ in 0..<100 { _ = sample(-0.035) }
precondition(sample(-0.035) == 0)
precondition(filter.update(0.8, at: Double(tick) / 50) == 0, "duplicate timestamp")
for _ in 0..<100 { _ = sample(0.2) }
tick += 200
precondition(sample(0.2) == 0, "stale samples")
precondition(sample(.nan) == 0)
print("PASS acceleration display: noise, isolated bump, step hysteresis, both signs, release and sample loss")
