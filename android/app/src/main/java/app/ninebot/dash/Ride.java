package app.ninebot.dash;

import java.util.*;
import java.text.SimpleDateFormat;

final class Ride {
    static final int GEN2_TRIP_DISTANCE = 0xb9;
    static final int GEN2_RUNNING_TIME = 0xba;
    static final int GEN2_READ_LENGTH = 2;
    static final int NOS_REGISTER = 0x5e;
    static final int WHEEL_SPEED_REGISTER = 0x26;
    static final long NOS_GLOW_PERIOD_MILLIS = 1020;
    private static final long NOS_LIFETIME = 2500;
    private static final long NOS_DECREASE_WINDOW = 1600;
    private static final long NOS_POWER_WINDOW = 1250;
    private static final long NOS_POWER_CONFIRMATION_WINDOW = 400;
    private static final long NOS_RELEASE_HOLD = 1250;
    static final long GPS_SPEED_LIFETIME = 2500;
    private static final long WHEEL_SPEED_LIFETIME = 1500;
    private static final double WHEEL_DISPLAY_MIN_KPH = 0.5;
    private static final long BRAKE_CONFIRM_MILLIS = 80;
    private static final long BRAKE_RELEASE_MILLIS = 150;
    private static final long BRAKE_SAMPLE_GAP_MILLIS = 100;
    private static final long BRAKE_PRIORITY_MILLIS = 1500;
    private static final double HARD_BRAKE_G = -0.30;
    private static final double BRAKE_RELEASE_G = -0.12;
    private static final double BRAKE_MAX_ROTATION = 1.0;
    private static final double BRAKE_MIN_SPEED = 8.0;
    private static final double BRAKE_GPS_SPEED_GAP = 4.0;
    private static final double BRAKE_WHEEL_SPEED_LIMIT = 23.0;
    private static final long GEN2_TRIP_LIFETIME = 9_000;
    private static final long ANT_BATTERY_LIFETIME = 5_000;
    private static final long XIAOHA_BATTERY_LIFETIME = 30_000;
    enum BatterySource { NONE, VEHICLE, ANT, XIAOHA }

    double speed, peak, km, heading, altitude, g, peakPower, peakRegen;
    double power=Double.NaN, battery=Double.NaN, range=Double.NaN;
    double batteryVoltage = Double.NaN;
    BatterySource batterySource = BatterySource.NONE;
    private AuxBatteryProtocol.AntReading antBattery;
    private long antBatteryAt = -1, xiaohaBatteryAt = -1;
    private int xiaohaBatteryPercent;
    long gpsTime=-1, lastBeat=-1, segment=-1, elapsed, powerAt=-1, batteryAt=-1, rangeAt=-1;
    TireReadings tires;
    private long tiresAt=-1;
    private double gen2DistanceKm;
    private long gen2RunningMillis;
    private long gen2DistanceAt = -1, gen2RunningAt = -1;
    private int nosRemaining;
    private long nosAt = -1, nosReleaseStartedAt = -1, nosReleaseUntil = -1;
    private long pendingNosDropAt = -1;
    boolean moving, demo, authenticated;
    private boolean hybrid = true, high;
    private long wheelAt = -1, lastFix = -1, aboveSince = -1, belowSince = -1;
    private long wheelRequestAt = -1;
    private boolean brakeAssistAvailable, brakeArmed = true, brakeRefreshPending, brakeWheelSelected;
    private long brakeCandidateAt = -1, brakeReleaseAt = -1, lastBrakeSampleAt = -1, brakeStartedAt = -1;
    private long lastSpeedEvent = -1, previousExpiry = -1, historyAt = -1;
    private double phoneSpeed, wheelSpeed, previousSpeed;
    private long phoneSpeedPredictionAt = -1, phoneSpeedPredictionFixAt = -1;
    private double phoneSpeedPrediction;
    private Source source = Source.WAITING;

    private final AccelerationDisplayFilter accelerationDisplay = new AccelerationDisplayFilter();

    static final class AccelerationDisplayFilter {
        private long lastSample = -1;
        private double smoothed, displayed;

        double update(double raw, long now) {
            if (!Double.isFinite(raw)) {
                lastSample = -1;
                smoothed = displayed = 0;
                return 0;
            }
            if (lastSample >= 0 && now <= lastSample) return displayed;
            long dt = lastSample < 0 ? 0 : now - lastSample;
            lastSample = now;
            if (dt >= 2500) {
                smoothed = displayed = 0;
                return 0;
            }
            double input = Math.max(-1, Math.min(1, raw));
            smoothed += (input - smoothed) * -Math.expm1(-dt / 250.0);
            if (Math.abs(input - smoothed) < .0001) smoothed = input;
            double magnitude = Math.abs(smoothed);
            boolean entering = displayed == 0 || Math.signum(displayed) != Math.signum(smoothed);
            if (magnitude <= .04 || (entering && magnitude < .08)) {
                displayed = 0;
            } else if (entering || Math.abs(smoothed - displayed) >= .035) {
                displayed = Math.copySign(Math.round(magnitude * 20) / 20.0, smoothed);
            }
            return displayed;
        }
    }

    enum Source {
        WAITING("等待车速"), BLE("蓝牙车速"), MIXED("混合车速"), GPS("GPS 车速");
        final String label;
        Source(String label) { this.label = label; }
    }
    synchronized void setHybrid(boolean enabled) {
        if (hybrid == enabled) return;
        hybrid = enabled;
        clearWheel();
        clearBrakeAssist();
    }
    synchronized boolean usesWheel() { return hybrid; }
    private void resetBand() {
        high = false;
        lastFix = aboveSince = belowSince = -1;
    }
    private void clearWheel() {
        wheelAt = wheelRequestAt = lastSpeedEvent = -1;
        resetBand();
    }

    synchronized void setBrakeAssistAvailable(boolean available) {
        if (available == brakeAssistAvailable) return;
        brakeAssistAvailable = available;
        wheelRequestAt = -1;
        clearBrakeAssist();
    }

    synchronized void clearBrakeAssist() {
        brakeCandidateAt = brakeReleaseAt = lastBrakeSampleAt = brakeStartedAt = -1;
        brakeArmed = true;
        brakeRefreshPending = brakeWheelSelected = false;
    }

    synchronized void observeBraking(double forwardG, double gyroRate, long stamp) {
        if (!hybrid || !authenticated || !brakeAssistAvailable || stamp <= lastBrakeSampleAt) return;
        if (lastBrakeSampleAt >= 0 && stamp - lastBrakeSampleAt > BRAKE_SAMPLE_GAP_MILLIS) {
            brakeCandidateAt = brakeReleaseAt = -1;
        }
        lastBrakeSampleAt = stamp;
        if (!Double.isFinite(forwardG) || !Double.isFinite(gyroRate) || gyroRate < 0 || gyroRate > BRAKE_MAX_ROTATION) {
            brakeCandidateAt = brakeReleaseAt = -1;
            return;
        }
        if (!brakeArmed) {
            if (forwardG < BRAKE_RELEASE_G) brakeReleaseAt = -1;
            else {
                if (brakeReleaseAt < 0) brakeReleaseAt = stamp;
                if (stamp - brakeReleaseAt >= BRAKE_RELEASE_MILLIS) brakeArmed = true;
            }
            return;
        }
        if (forwardG > HARD_BRAKE_G) {
            brakeCandidateAt = -1;
            return;
        }
        if (brakeCandidateAt < 0) {
            if (wheelRequestAt < 0 || !fresh(stamp, wheelAt, WHEEL_SPEED_LIFETIME) || wheelSpeed < BRAKE_MIN_SPEED) return;
            brakeCandidateAt = stamp;
        }
        if (stamp - brakeCandidateAt < BRAKE_CONFIRM_MILLIS || brakeWheelSelected || brakePriorityActive(stamp)) return;

        brakeStartedAt = stamp;
        brakeCandidateAt = brakeReleaseAt = -1;
        brakeArmed = false;
        brakeRefreshPending = true;
    }

    synchronized boolean takeBrakeWheelRefresh(long now) {
        if (!brakeRefreshPending || !brakePriorityActive(now)) return false;
        brakeRefreshPending = false;
        return true;
    }

    private boolean brakePriorityActive(long now) {
        return hybrid && authenticated && brakeAssistAvailable && fresh(now, brakeStartedAt, BRAKE_PRIORITY_MILLIS);
    }

    private void updateBrakeWheelSelection(long now, boolean wheel, boolean gps) {
        // Above this range some wheel-speed registers clip, so keep the normal GPS handoff.
        boolean confirmedWheel = wheel && wheelSpeed < BRAKE_WHEEL_SPEED_LIMIT
                && authenticated && brakeAssistAvailable && brakeStartedAt >= 0
                && wheelRequestAt >= brakeStartedAt && wheelRequestAt <= wheelAt;
        boolean minimumHold = brakePriorityActive(now);
        if (brakeWheelSelected) {
            boolean waitingForGPS = gps && phoneSpeed > wheelSpeed + BRAKE_GPS_SPEED_GAP;
            brakeWheelSelected = confirmedWheel && (minimumHold || waitingForGPS);
            if (!brakeWheelSelected) {
                brakeStartedAt = -1;
                brakeRefreshPending = false;
            }
        } else if (confirmedWheel && minimumHold) {
            brakeWheelSelected = true;
        } else {
            return;
        }

        // A GPS fix observed during braking must not restore the previous high-speed latch.
        resetBand();
        lastFix = gpsTime;
    }

    static double decodeWheel(byte[] data) {
        if (data.length != 2) return Double.NaN;
        int raw = (data[0] & 255) | ((data[1] & 255) << 8);
        return raw <= 3000 ? raw / 10.0 : Double.NaN;
    }
    static final class TireReadings {
        static final int LENGTH=10;
        static final long LIFETIME=75_000;
        private static final TireReadings EXAMPLE=new TireReadings(2.4,2.6,25,30);
        static final TireReadings EMPTY=new TireReadings(Double.NaN,Double.NaN,Double.NaN,Double.NaN);
        final double frontPressure, rearPressure, frontTemperature, rearTemperature;
        final String frontPressureText, rearPressureText, frontTemperatureText, rearTemperatureText;

        private TireReadings(double frontPressure,double rearPressure,double frontTemperature,double rearTemperature) {
            this.frontPressure=frontPressure;
            this.rearPressure=rearPressure;
            this.frontTemperature=frontTemperature;
            this.rearTemperature=rearTemperature;
            frontPressureText=pressureText(frontPressure);
            rearPressureText=pressureText(rearPressure);
            frontTemperatureText=temperatureText(frontTemperature);
            rearTemperatureText=temperatureText(rearTemperature);
        }

        static TireReadings decode(byte[] data) {
            if(data==null||data.length<LENGTH)return null;
            return new TireReadings(pressure(data[3]),pressure(data[2]),temperature(data[5]),temperature(data[4]));
        }

        // NinebotDash v1.6.0 TPMS display thresholds.
        static int alertLevel(double pressureBar, double temperatureC) {
            if ((Double.isFinite(pressureBar) && (pressureBar < 1.55 || pressureBar > 3.35))
                    || (Double.isFinite(temperatureC) && temperatureC >= 62)) {
                return 2;
            }
            if ((Double.isFinite(pressureBar) && (pressureBar < 1.85 || pressureBar > 3.10))
                    || (Double.isFinite(temperatureC) && temperatureC >= 52)) {
                return 1;
            }
            return 0;
        }

        private static double pressure(byte value) {
            int raw=value&255;
            return raw==0?Double.NaN:raw/50.0;
        }

        private static double temperature(byte value) {
            int raw=value&255;
            return raw==0?Double.NaN:raw-40;
        }

        private static String pressureText(double pressure) {
            return Double.isFinite(pressure)?fmt("%.1f",pressure):"—";
        }

        private static String temperatureText(double temperature) {
            return Double.isFinite(temperature)?fmt("%.0f",temperature):"—";
        }

        boolean hasSample() {
            return Double.isFinite(frontPressure)||Double.isFinite(rearPressure)
                ||Double.isFinite(frontTemperature)||Double.isFinite(rearTemperature);
        }
    }
    private static boolean fresh(long now, long stamp, long lifetime) {
        return stamp >= 0 && now >= stamp && now - stamp < lifetime;
    }
    private void selectSpeed(long now) {
        boolean gps = fresh(now, gpsTime, GPS_SPEED_LIFETIME);
        boolean wheel = hybrid && fresh(now, wheelAt, WHEEL_SPEED_LIFETIME);
        updateBrakeWheelSelection(now, wheel, gps);
        if (!wheel || !gps) {
            resetBand();
            source = wheel ? Source.BLE : gps ? Source.GPS : Source.WAITING;
            speed = wheel ? wheelSpeed : gps ? phoneSpeed : 0;
            return;
        }
        if (lastFix != gpsTime) {
            if (lastFix >= 0 && gpsTime - lastFix >= GPS_SPEED_LIFETIME) resetBand();
            lastFix = gpsTime;
            aboveSince = phoneSpeed >= 25 ? (aboveSince < 0 ? gpsTime : aboveSince) : -1;
            belowSince = phoneSpeed < 23 ? (belowSince < 0 ? gpsTime : belowSince) : -1;
            if (aboveSince >= 0 && gpsTime - aboveSince >= 400) high = true;
            if (belowSince >= 0 && gpsTime - belowSince >= 2000) high = false;
        }
        if (high) {
            speed = phoneSpeed;
            source = Source.GPS;
        } else if (phoneSpeed > 24 && phoneSpeed < 25) {
            speed = wheelSpeed + (phoneSpeed - wheelSpeed) * (phoneSpeed - 24);
            source = Source.MIXED;
        } else {
            speed = wheelSpeed;
            source = Source.BLE;
        }
    }
    synchronized void predictPhoneSpeed(double kph, long stamp, long referenceFix) {
        if (referenceFix == gpsTime && Double.isFinite(kph) && kph >= 0 && kph <= 300
                && stamp > phoneSpeedPredictionAt && fresh(stamp, referenceFix, GPS_SPEED_LIFETIME)) {
            phoneSpeedPrediction = kph;
            phoneSpeedPredictionAt = stamp;
            phoneSpeedPredictionFixAt = referenceFix;
        }
    }
    synchronized void clearPhoneSpeedPrediction() {
        phoneSpeedPredictionAt = -1;
        phoneSpeedPredictionFixAt = -1;
    }
    private double displayedSpeed(long now) {
        if (phoneSpeedPredictionFixAt != gpsTime || !fresh(now, phoneSpeedPredictionAt, 250)) return speed;
        if (source == Source.MIXED) {
            return wheelSpeed + (phoneSpeedPrediction - wheelSpeed) * (phoneSpeed - 24);
        }
        return source == Source.GPS ? phoneSpeedPrediction : speed;
    }
    private void recordSpeed(long now) {
        selectSpeed(now);
        if (segment >= 0 && now >= segment && now - lastBeat <= 3500 && source != Source.WAITING) {
            peak = Math.max(peak, speed);
            if (lastSpeedEvent >= 0 && now <= previousExpiry) {
                long dt = now - Math.max(lastSpeedEvent, segment);
                if (dt > 0) km += (previousSpeed + speed) * .5 * dt / 3600000.0;
            }
        }
        lastSpeedEvent = now;
        previousSpeed = speed;
        previousExpiry = source == Source.GPS ? gpsTime + GPS_SPEED_LIFETIME : wheelAt + WHEEL_SPEED_LIFETIME;
        if (source != Source.WAITING && (historyAt < 0 || now - historyAt >= 500)) {
            if (history.size() == 36) history.removeFirst();
            history.add(speed);
            historyAt = now;
        }
    }
    int limit=80;
    private final ArrayDeque<Double> history=new ArrayDeque<>();

    synchronized boolean dashboardOnline(long now) { return fresh(now, lastBeat, 3500); }

    synchronized void heartbeat(long now) {
        expire(now);
        if(segment<0) segment=now;
        lastBeat=now;
    }
    synchronized void pause(long now) {
        if(segment>=0) elapsed+=Math.max(0,Math.min(now,lastBeat+3500)-segment);
        segment=-1;lastBeat=-1;lastSpeedEvent=-1;
    }
    synchronized void expire(long now) {
        if(lastBeat>=0 && now-lastBeat>3500) pause(now);
    }
    synchronized void gps(long sample, double kph, double course, double meters) {
        gps(sample, kph, course, meters, sample);
    }
    synchronized boolean gps(long sample, double kph, double course, double meters, long now) {
        if (!Double.isFinite(kph) || kph < 0 || kph > 300 || sample <= gpsTime
                || !fresh(now, sample, GPS_SPEED_LIFETIME)) return false;
        double gap = gpsTime < 0 ? 0 : (sample - gpsTime) / 1000.0;
        double previous = phoneSpeed;
        moving = moving && gap < 2.5 ? kph > 1.5 : kph >= 2.2;
        phoneSpeed = moving ? kph : 0;
        double rawG = gap > 0 && gap < 2.5 ? (phoneSpeed - previous) / 3.6 / gap / 9.80665 : 0;
        g = accelerationDisplay.update(rawG, sample);
        gpsTime = sample;
        heading = course;
        altitude = meters;
        recordSpeed(now);
        return true;
    }
    synchronized void wheelReading(double value, long now, long requestAt) {
        if (!hybrid) return;
        if (!Double.isFinite(value) || value < 0 || value > 300) {
            clearWheel();
            return;
        }
        // Vehicle wheel telemetry stays authoritative at walking speed.
        wheelSpeed = value < WHEEL_DISPLAY_MIN_KPH ? 0 : value;
        wheelAt = now;
        wheelRequestAt = requestAt;
        if (brakeStartedAt >= 0 && requestAt >= brakeStartedAt) brakeRefreshPending = false;
        recordSpeed(now);
    }

    synchronized void reading(int field,double value,long now) {
        switch(field){
            case WHEEL_SPEED_REGISTER:wheelReading(value, now, now);break;
            case 0xb5:battery=value;batteryAt=now;break;
            case 0xbd:
                if (value <= 0 || !Double.isFinite(value)) clearNosRelease();
                else if (!hasPositiveNosPower(now)) nosReleaseStartedAt = nosReleaseUntil = -1;
                if (!Double.isFinite(value)) {
                    powerAt = -1;
                    break;
                }
                power = value;
                powerAt = now;
                if (value > 0 && pendingNosDropAt >= 0) {
                    if (fresh(now, pendingNosDropAt, NOS_POWER_CONFIRMATION_WINDOW)) startNosRelease(now);
                    pendingNosDropAt = -1;
                }
                peakPower = Math.max(peakPower, value);
                peakRegen = Math.max(peakRegen, -value);
                break;
            case 0x25:case 0xaf:range=value;rangeAt=now;break;
        }
    }
    synchronized void tireReading(TireReadings update,long now) {
        tires=update.hasSample()?update:null;
        tiresAt=now;
    }
    synchronized void clearTires(){tires=null;tiresAt=-1;}

    synchronized void recordAntBattery(AuxBatteryProtocol.AntReading reading, long now) {
        antBattery = reading;
        antBatteryAt = now;
    }

    synchronized AuxBatteryProtocol.AntReading freshAntBattery(long now) {
        return fresh(now, antBatteryAt, ANT_BATTERY_LIFETIME) ? antBattery : null;
    }

    synchronized void clearAntBattery() {
        antBattery = null;
        antBatteryAt = -1;
    }

    synchronized void recordXiaohaBattery(int percent, long now) {
        if (now < xiaohaBatteryAt || percent < 0 || percent > 100) return;
        xiaohaBatteryPercent = percent;
        xiaohaBatteryAt = now;
    }

    synchronized Integer freshXiaohaBattery(long now) {
        return fresh(now, xiaohaBatteryAt, XIAOHA_BATTERY_LIFETIME) ? xiaohaBatteryPercent : null;
    }

    synchronized void clearXiaohaBattery() { xiaohaBatteryAt = -1; }

    static boolean isGen2TripRegister(int register) {
        return register == GEN2_TRIP_DISTANCE || register == GEN2_RUNNING_TIME;
    }
    synchronized boolean readGen2Trip(int register, byte[] data, long now) {
        if (!authenticated || !isGen2TripRegister(register) || data == null || data.length != GEN2_READ_LENGTH) return false;
        int value = (data[0] & 255) | ((data[1] & 255) << 8);
        boolean valid = value != 0xffff;
        if (register == GEN2_TRIP_DISTANCE) {
            gen2DistanceKm = value / 10.0;
            gen2DistanceAt = valid ? now : -1;
        } else {
            gen2RunningMillis = value * 1000L;
            gen2RunningAt = valid ? now : -1;
        }
        return valid;
    }
    synchronized void clearGen2Trip() {
        gen2DistanceAt = gen2RunningAt = -1;
    }
    private boolean hasPositiveNosPower(long now) {
        return power > 0 && fresh(now, powerAt, NOS_POWER_WINDOW);
    }
    synchronized boolean readNos(byte[] data, long now) {
        if (!authenticated) return false;
        int word = data != null && data.length == 2 ? (data[0] & 255) | ((data[1] & 255) << 8) : -1;
        if (word < 256 || word > 356) {
            clearNos();
            return false;
        }
        int remaining = word - 256;
        // The register reports remaining charge. A recent drop under drive power indicates release.
        if (now <= nosAt || !fresh(now, nosAt, NOS_DECREASE_WINDOW) || remaining > nosRemaining) {
            clearNosRelease();
        } else if (remaining < nosRemaining) {
            if (hasPositiveNosPower(now)) {
                startNosRelease(now);
            } else {
                clearNosRelease();
                // The stock power response can follow a decrease at the start of acceleration.
                if (!(power < 0 && fresh(now, powerAt, NOS_POWER_WINDOW))) pendingNosDropAt = now;
            }
        } else if (!hasPositiveNosPower(now) && !fresh(now, pendingNosDropAt, NOS_POWER_CONFIRMATION_WINDOW)) {
            clearNosRelease();
        }
        nosRemaining = remaining;
        nosAt = now;
        return true;
    }
    private void startNosRelease(long now) {
        if (now >= nosReleaseUntil) nosReleaseStartedAt = now;
        nosReleaseUntil = now + NOS_RELEASE_HOLD;
        pendingNosDropAt = -1;
    }
    synchronized void clearNosRelease() {
        nosReleaseStartedAt = nosReleaseUntil = pendingNosDropAt = -1;
    }
    synchronized void clearNos() {
        nosAt = -1;
        clearNosRelease();
    }
    private Integer simulatedNosPercent;
    private long simulatedNosOnset = -1;
    private boolean factoryNosSample;
    boolean hasFactoryNosSample() { return factoryNosSample; }
    void setSimulatedNos(int percent, long onset) {
        simulatedNosPercent = percent;
        simulatedNosOnset = onset;
    }

    synchronized Integer nosPercent(long now) {
        if (simulatedNosPercent != null) return simulatedNosPercent;
        return (authenticated || demo) && fresh(now, nosAt, NOS_LIFETIME) ? nosRemaining : null;
    }
    synchronized boolean nosReleasing(long now) {
        if (simulatedNosPercent != null) return simulatedNosOnset >= 0;
        return nosPercent(now) != null && nosReleaseStartedAt >= 0 && now >= nosReleaseStartedAt
            && now < nosReleaseUntil && (demo || hasPositiveNosPower(now));
    }
    synchronized long nosReleaseStart(long now) {
        return nosReleasing(now) ? (simulatedNosPercent != null ? simulatedNosOnset : nosReleaseStartedAt) : -1;
    }
    synchronized double nosGlowIntensity(long now) {
        if (!nosReleasing(now)) return 0;
        double phase = ((now - nosReleaseStart(now)) % NOS_GLOW_PERIOD_MILLIS) / 1000.0;
        return smooth(phase / .17) * (1 - smooth((phase - .21) / .49));
    }
    private static double smooth(double fraction) {
        double x = Math.max(0, Math.min(1, fraction));
        return x * x * (3 - 2 * x);
    }
    synchronized void clearVehicle(){setBrakeAssistAvailable(false);clearWheel();clearTires();clearGen2Trip();clearNos();authenticated=false;batteryAt=rangeAt=powerAt=-1;}
    synchronized String speedSourceAt(long now) {
        selectSpeed(now);
        return (brakeWheelSelected ? Source.BLE : source).label;
    }
    synchronized Ride snapshot(long now,int maximum){
        expire(now);
        selectSpeed(now);
        Ride r=new Ride();
        r.limit=maximum;r.km=km;r.peak=peak;r.elapsed=elapsed+(segment<0?0:Math.max(0,now-segment));
        r.gpsTime=fresh(now,gpsTime,GPS_SPEED_LIFETIME)?gpsTime:-1;
        r.speed=brakeWheelSelected?wheelSpeed:displayedSpeed(now);
        r.source=brakeWheelSelected?Source.BLE:source;r.g=r.gpsTime<0?0:g;
        r.heading=heading;r.altitude=altitude;r.authenticated=authenticated;
        if (fresh(now, powerAt, 2500)) {
            r.power = power;
            r.powerAt = powerAt;
        }
        AuxBatteryProtocol.AntReading ant = freshAntBattery(now);
        if (ant != null) {
            r.batteryVoltage = ant.voltage;
            if (!Double.isFinite(r.power)) {
                r.power = ant.watts;
                peakPower = Math.max(peakPower, r.power);
                peakRegen = Math.max(peakRegen, -r.power);
            }
        }
        Integer xiaoha = freshXiaohaBattery(now);
        if (fresh(now, batteryAt, 9000)) {
            r.battery = battery;
            r.batterySource = BatterySource.VEHICLE;
        } else if (ant != null) {
            r.battery = ant.percent;
            r.batterySource = BatterySource.ANT;
        } else if (xiaoha != null) {
            r.battery = xiaoha;
            r.batterySource = BatterySource.XIAOHA;
        }
        r.range=rangeAt>=0&&now-rangeAt<9000?range:Double.NaN;
        r.tires=authenticated&&fresh(now,tiresAt,TireReadings.LIFETIME)?tires:null;
        if (authenticated && fresh(now, gen2DistanceAt, GEN2_TRIP_LIFETIME)) {
            r.gen2DistanceKm = gen2DistanceKm;
            r.gen2DistanceAt = gen2DistanceAt;
        }
        if (authenticated && fresh(now, gen2RunningAt, GEN2_TRIP_LIFETIME)) {
            r.gen2RunningMillis = gen2RunningMillis;
            r.gen2RunningAt = gen2RunningAt;
        }
        r.factoryNosSample = authenticated && nosAt >= 0;
        if (authenticated && fresh(now, nosAt, NOS_LIFETIME)) {
            r.nosRemaining = nosRemaining;
            r.nosAt = nosAt;
            r.nosReleaseStartedAt = nosReleaseStartedAt;
            r.nosReleaseUntil = nosReleaseUntil;
        }
        r.peakPower=peakPower;r.peakRegen=peakRegen;r.history.addAll(history);return r;
    }
    Ride previewSnapshot(long now,int maximum,boolean allowTireExample){
        Ride frame=snapshot(now,maximum);
        if(allowTireExample&&frame.tires==null)frame.tires=TireReadings.EXAMPLE;
        return frame;
    }
    boolean showsTireExample(){return !demo&&tires==TireReadings.EXAMPLE;}
    static Ride demo(long now,int max,AccelerationDisplayFilter display,long elapsedMillis){
        Ride r=new Ride();r.demo=true;r.limit=max;r.gpsTime=now;
        double t=now/1000.0;
        long cycleMillis = Math.max(0, elapsedMillis) % 56_000;
        r.speed=Math.max(0,(.48+.48*Math.sin(t*.32))*max);r.peak=max*.96;
        r.elapsed=(long)((480+t%120)*1000);r.km=r.elapsed/3600000.0*max*.41;
        r.g=display.update(.33*Math.cos(t*.32),now);r.heading=(t*1.8)%360;r.altitude=32;
        r.power=1100+2000*Math.sin(cycleMillis*.00049);r.peakPower=3100;r.peakRegen=900;r.battery=86;r.range=62.5;
        r.tires=TireReadings.EXAMPLE;
        long sinceRelease = cycleMillis - 2_000;
        r.nosAt = now;
        if (sinceRelease >= 0 && sinceRelease < 2_800) {
            r.nosRemaining = 100 - (int)Math.round(58.0 * sinceRelease / 2_800);
            r.nosReleaseStartedAt = now - sinceRelease;
            r.nosReleaseUntil = r.nosReleaseStartedAt + 2_800;
        } else {
            r.nosRemaining = sinceRelease < 0 ? 100
                : Math.min(100, 42 + (int)((sinceRelease - 2_800) * .0012));
        }
        for(int i=35;i>=0;i--)r.history.add((.48+.48*Math.sin((t-i)*.32))*max);
        return r;
    }
    double[] history(){double[] values=new double[history.size()];int i=0;for(double v:history)values[i++]=v;return values;}
    double tripDistanceKm(){return gen2DistanceAt>=0?gen2DistanceKm:km;}
    boolean usesVehicleTripDistance(){return gen2DistanceAt>=0;}
    double tripDurationSeconds(){return (gen2RunningAt>=0?gen2RunningMillis:elapsed)/1000.0;}
    double avg(){return elapsed>0?km*3600000/elapsed:0;}
    double ref(){return Math.max(2000,Math.ceil(peakPower/500)*500);}
    double output(){return Double.isNaN(power)?0:Math.min(1,Math.max(0,power/ref()));}
    double recovery(){return Double.isNaN(power)?0:Math.min(1,Math.max(0,-power/Math.max(600,Math.ceil(peakRegen/200)*200)));}
    static String fmt(String pattern,Object...args){return String.format(Locale.US,pattern,args);}
    static String watts(double n) {return Double.isNaN(n)?"—":Math.abs(n)>=1000?fmt("%.1f kW",n/1000):fmt("%.0f W",n);}
    private String signedGText() { return g == 0 ? "0.00" : fmt("%+.2f",g); }
    String field(String key){
        boolean hasPower=Double.isFinite(power), hasBattery=Double.isFinite(battery),fix=gpsTime>=0;
        String level=!hasPower?"功率":power< -15?"回收":power<=15?"待命":output()<.30?"ECO":output()<.60?"SPORT":output()<.85?"BOOST":"MAX";
        String unit=hasPower&&Math.abs(power)>=1000?"kW":"W";
        int d=((int)Math.round(heading)%360+360)%360;String compass=fix&&Double.isFinite(heading)?new String[]{"N","NE","E","SE","S","SW","W","NW"}[((d+22)/45)%8]:"—";
        switch(key){
            case "range":return Double.isFinite(range)?fmt("%.1f km",range):"—";
            case "heading":return compass.equals("—")?compass:compass+" "+d+"°";
            case "compass":return compass;
            case "timeLabel":return gen2RunningAt>=0?"运行时长":"骑行时长";
            case "time":long t=(long)tripDurationSeconds();
                return t<3600?fmt("%02d:%02d",t/60,t%60):fmt("%d:%02d:%02d",t/3600,t/60%60,t%60);
            case "trip2":return fmt("%.2f",tripDistanceKm());
            case "trip1":return fmt("%.1f",tripDistanceKm());
            case "peak":return fmt("%.1f",peak);case "mean":return fmt("%.1f",avg());
            case "regen":return hasPower||peakRegen>0?watts(-peakRegen):"—";case "peakPower":return hasPower||peakPower>0?watts(peakPower):"—";
            case "reference":return fmt("%.0f W",ref());
            case "peakWattsUnit":case "peakWatts":return hasPower||peakPower>0?fmt("%.0f",peakPower)+(key.endsWith("Unit")?" W":""):"—";
            case "wattsUnit":case "watts":return hasPower?fmt("%.0f",power)+(key.endsWith("Unit")?" W":""):"—";
            case "battery":case "batteryPct":return hasBattery?fmt("%.0f",battery)+(key.endsWith("Pct")?"%":""):"—";
            case "altitude":return fix&&Double.isFinite(altitude)?fmt("%.0f m",altitude):"—";
            case "g":return signedGText();case "delta":return fmt("%+.1f",speed-avg());
            case "source":return demo?"模拟骑行":source.label;
            case "chargeState":return !hasBattery?"—":battery>=70?"充足":battery<=20?"偏低":"正常";
            case "powerCaption":return hasPower?level+"  "+unit:"功率";
            case "level":return level;case "levelCN":return level.equals("ECO")?"经济":level.equals("SPORT")?"运动":level.equals("BOOST")?"推背":level.equals("MAX")?"全力":level;
            case "powerNumber":return !hasPower?"—":unit.equals("W")?fmt("%.0f",power):fmt("%.1f",power/1000);
            case "powerUnit":return hasPower?unit:"";case "power":return watts(power);
            case "speedInt":return String.valueOf(Math.round(speed*10)/10);case "speedDec":return "."+Math.round(speed*10)%10;
            case "speed":return fmt("%.0f",speed);case "peakInt":return fmt("%.0f",peak);case "meanInt":return fmt("%.0f",avg());
            case "band":return speed>=limit*.5?"S":"D";case "direction":return g==0?"平稳":g<0?"减速":"加速";case "state":return speed<1?"驻车":g<-.06?"减速":g>.06?"加速":"九号运动";
            case "auxTitle":return hasPower?"实时功率":"纵向加速度";case "aux":return hasPower?fmt("%.0f",power):signedGText();
            case "auxUnit":return hasPower?"W":"G";case "auxRef":return hasPower?fmt("%.0f W",ref()):"±1.00 G";
            default:if(key.startsWith("mark"))return new java.text.DecimalFormat("0.##",new java.text.DecimalFormatSymbols(Locale.US)).format(ref()/1000*Integer.parseInt(key.substring(4))/3);throw new IllegalArgumentException(key);
        }
    }
}
