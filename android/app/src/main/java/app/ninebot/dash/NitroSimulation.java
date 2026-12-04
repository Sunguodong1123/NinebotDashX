package app.ninebot.dash;

// Standard simulation thresholds adapted from NinebotDash v1.6.4 (GPL-3.0-only).
final class NitroSimulation {
    private double tank = 100, acceleration, peakPower, fastPower, triggerHold, dropGrace;
    private double previousSpeed = Double.NaN;
    private boolean hasPowerHistory;
    private long lastUpdate = -1, onset = -1;

    void apply(Ride ride, long now) {
        double dt = lastUpdate < 0 ? .001 : Math.max(.001, Math.min(.25, (now - lastUpdate) / 1000.0));
        lastUpdate = now;
        double speed = Math.max(0, ride.speed);
        if (Double.isFinite(previousSpeed)) {
            double raw = Math.max(-45, Math.min(45, (speed - previousSpeed) / dt));
            acceleration += (raw - acceleration) * (1 - Math.exp(-dt / .14));
        }
        previousSpeed = speed;
        double watts = ride.power, g = ride.g;
        boolean hasPower = Double.isFinite(watts);
        double voltage = ride.batteryVoltage;
        double floor = voltage < 20 || !Double.isFinite(voltage) ? 800 : voltage <= 57.5 ? 650 : voltage <= 69.5 ? 1200 : 1800;
        double powerRise = 0;
        if (hasPower) {
            if (hasPowerHistory) {
                double previous = fastPower;
                fastPower += (watts - fastPower) * (1 - Math.exp(-dt / .10));
                powerRise = (fastPower - previous) / dt;
            } else {
                fastPower = watts;
            }
            double base = Math.max(peakPower, floor);
            peakPower = fastPower > base
                ? base + (fastPower - base) * (1 - Math.exp(-dt / .22))
                : Math.max(floor, base * (1 - .0012 * dt));
        }
        hasPowerHistory = hasPower;
        double reference = Math.max(floor, peakPower);
        double ratio = watts / reference;
        boolean braking = speed < 5 || watts < -25 || acceleration < -3 || g < -.08;
        boolean trigger = !braking && (hasPower
            ? watts > 80 && ((speed >= 8 && ratio >= .74 && (acceleration >= .8 || ratio >= .86))
                || (speed >= 6 && ratio >= .60 && powerRise >= .42 * reference && acceleration >= 3.6))
            : speed >= 10 && (g >= .16 || acceleration >= 5));
        boolean hold = !braking && (hasPower ? watts > 50 && ratio >= .52
            : speed >= 6.5 && (g >= .16 * .42 || acceleration >= 1.5));
        if (onset >= 0) {
            tank = Math.max(0, tank - 20 * dt);
            dropGrace = hold ? 0 : dropGrace + dt;
            if (tank <= .01 || braking || dropGrace >= .22) {
                onset = -1;
                triggerHold = 0;
                dropGrace = 0;
            }
        } else {
            tank = Math.min(100, tank + (watts < -40 || g < -.10 ? 14 : 6.5) * dt);
            triggerHold = trigger && tank >= 35 ? triggerHold + dt : Math.max(0, triggerHold - dt * 2);
            if (triggerHold >= .20) onset = now;
        }
        ride.setSimulatedNos((int) Math.round(tank), onset);
    }
}
