package app.ninebot.dash;

import java.util.*;
import java.nio.charset.StandardCharsets;

public final class Regression {
    static void check(boolean pass,String message){if(!pass)throw new AssertionError(message);}
    static byte[] hex(String s){byte[] b=new byte[s.length()/2];for(int i=0;i<b.length;i++)b[i]=(byte)Integer.parseInt(s.substring(i*2,i*2+2),16);return b;}
    static byte[] ascii(String s){return s.getBytes(StandardCharsets.UTF_8);}
    static void same(byte[] actual,String expected){check(Arrays.equals(actual,hex(expected)),"wire vector");}

    private static Ride movingBrakeFixture(boolean authenticated, boolean projection) {
        Ride ride = new Ride();
        ride.authenticated = authenticated;
        ride.setBrakeAssistAvailable(projection);
        ride.heartbeat(1000);
        ride.gps(1000, 36, 0, 0);
        ride.wheelReading(30, 1000, 970);
        ride.gps(1500, 36, 0, 0);
        return ride;
    }

    private static void sampleBrake(Ride ride, long from, long to, double forwardG, double rotation) {
        for (long t = from; t <= to; t += 20) ride.observeBraking(forwardG, rotation, t);
    }

    private static void verifyHardBrakePriority() {
        Ride ride = movingBrakeFixture(true, true);
        sampleBrake(ride, 1600, 1660, -.45, .2);
        check(!ride.takeBrakeWheelRefresh(1660), "an early sensor sample cannot rush a wheel read");
        ride.observeBraking(-.45, .2, 1680);
        check(ride.takeBrakeWheelRefresh(1680) && !ride.takeBrakeWheelRefresh(1681),
              "one priority wheel read per confirmed braking episode");
        check(ride.snapshot(1680,80).speed==36, "old vehicle speed cannot override GPS");
        ride.wheelReading(19,1690,1675);
        check(ride.snapshot(1690,80).speed==36, "pre-trigger request cannot override GPS");
        ride.wheelReading(24,1720,1700);
        check(ride.snapshot(1720,80).speed==36, "high-range wheel data cannot override GPS");
        ride.wheelReading(12,1740,1721);
        Ride showingBrake = ride.snapshot(1740,80);
        check(showingBrake.speed==12 && showingBrake.field("source").equals("蓝牙车速")
              && ride.speedSourceAt(1740).equals("蓝牙车速") && ride.peak==36,
              "only fresh post-trigger wheel speed and its display label override the ordinary estimator");
        ride.wheelReading(0,1850,1800);
        check(ride.snapshot(1850,80).speed==0, "valid stopped wheel remains authoritative during hold");
        sampleBrake(ride, 1860, 2480, -.45, .2);
        ride.gps(2500,36,0,0);
        sampleBrake(ride, 2500, 3180, -.45, .2);
        check(ride.snapshot(3179,80).speed==0 && ride.snapshot(3180,80).speed==0
              && !ride.takeBrakeWheelRefresh(3180), "stale high GPS cannot cause a rebound or queue another read");
        ride.gps(3200,2.5,0,0);
        sampleBrake(ride, 3200, 3360, -.05, .2);
        ride.gps(3370,36,0,0);
        ride.wheelReading(18,3380,3370);
        check(ride.snapshot(3380,80).speed==18, "GPS latch needs a new sustained high-speed series after convergence");
        sampleBrake(ride, 3400, 3480, -.45, .2);
        check(ride.takeBrakeWheelRefresh(3480), "brake release rearms the next episode");
        ride.setBrakeAssistAvailable(false);
        ride.setBrakeAssistAvailable(true);
        sampleBrake(ride, 3500, 3580, -.45, .2);
        check(!ride.takeBrakeWheelRefresh(3580), "standby clears pending requests and previous motion evidence");

        Ride rotated = movingBrakeFixture(true, true);
        sampleBrake(rotated, 1600, 1740, -.55, 1.1);
        check(!rotated.takeBrakeWheelRefresh(1740), "phone rotation cannot trigger priority");
        rotated.observeBraking(-.55, .2, 1760);
        rotated.observeBraking(-.55, .2, 1880);
        check(!rotated.takeBrakeWheelRefresh(1880), "a missing stream of motion samples breaks debounce");
        sampleBrake(rotated, 1900, 2000, -.22, .2);
        check(!rotated.takeBrakeWheelRefresh(2000), "ordinary deceleration stays on normal speed arbitration");

        Ride offline = movingBrakeFixture(false, true);
        sampleBrake(offline, 1600, 1720, -.55, .2);
        check(!offline.takeBrakeWheelRefresh(1720), "unauthenticated link cannot trigger priority");
        Ride standby = movingBrakeFixture(true, false);
        sampleBrake(standby, 1600, 1720, -.55, .2);
        check(!standby.takeBrakeWheelRefresh(1720), "authenticated standby cannot trigger priority");
        Ride motionDisabled = movingBrakeFixture(true, true);
        sampleBrake(motionDisabled, 1600, 1680, -.45, .2);
        motionDisabled.clearBrakeAssist();
        check(!motionDisabled.takeBrakeWheelRefresh(1690), "disabling motion clears a pending request");
        Ride gpsOnly = movingBrakeFixture(true, true);
        gpsOnly.setHybrid(false);
        sampleBrake(gpsOnly, 1600, 1720, -.55, .2);
        check(!gpsOnly.takeBrakeWheelRefresh(1720), "GPS-only mode cannot trigger priority");
        Ride staleWheel = movingBrakeFixture(true, true);
        sampleBrake(staleWheel, 2500, 2640, -.55, .2);
        check(!staleWheel.takeBrakeWheelRefresh(2640), "stale wheel cannot establish prior movement");
        staleWheel.wheelReading(6,2660,2650);
        sampleBrake(staleWheel, 2680, 2820, -.55, .2);
        check(!staleWheel.takeBrakeWheelRefresh(2820), "low wheel speed cannot establish prior movement");

        Ride late = movingBrakeFixture(true, true);
        sampleBrake(late, 1600, 1680, -.45, .2);
        late.wheelReading(24,3080,3040);
        late.gps(3140,36,0,0);
        check(!late.takeBrakeWheelRefresh(3180), "unserviced priority request expires after the minimum hold");
        late.wheelReading(10,3181,3180);
        check(late.snapshot(3181,80).speed==36, "late wheel response cannot start a new priority hold");

        Ride expiredWheel = movingBrakeFixture(true, true);
        sampleBrake(expiredWheel, 1600, 1680, -.45, .2);
        expiredWheel.wheelReading(10,1740,1691);
        expiredWheel.gps(3150,36,0,0);
        check(expiredWheel.snapshot(3239,80).speed==10 && expiredWheel.snapshot(3240,80).speed==36,
              "normal GPS fallback resumes when wheel speed expires");

        Ride risingWheel = movingBrakeFixture(true, true);
        sampleBrake(risingWheel, 1600, 1680, -.45, .2);
        risingWheel.wheelReading(12,1740,1691);
        check(risingWheel.snapshot(1740,80).speed==12, "fresh reliable low-range wheel takes priority");
        risingWheel.wheelReading(23,1800,1770);
        risingWheel.gps(2000,36,0,0);
        risingWheel.gps(2500,36,0,0);
        check(risingWheel.snapshot(2500,80).speed==36, "a high-range speed releases priority and GPS may requalify");
    }

    private static void verifyNos() {
        Ride ride = new Ride();
        check(!ride.readNos(hex("6401"), 1000) && ride.nosPercent(1000) == null, "NOS requires authentication");
        ride.authenticated = true;
        ride.reading(0xbd, 800, 1000);
        check(ride.readNos(hex("6401"), 1000) && ride.nosPercent(1000) == 100
              && ride.nosReleaseStart(1000) == -1, "first NOS value cannot select the release wallpaper");
        check(ride.readNos(hex("5001"), 1500) && ride.nosReleasing(1500)
              && ride.nosGlowIntensity(1500) == 0, "recent charge drop with fresh drive power starts release");
        Ride snapshot = ride.snapshot(1670, 80);
        check(snapshot.nosPercent(1670) == 80 && snapshot.nosReleasing(1670)
              && snapshot.nosReleaseStart(1670) == 1500
              && snapshot.nosGlowIntensity(1670) > .99, "snapshot carries the release onset for wallpaper and glow");
        check(ride.readNos(hex("5001"), 1800) && ride.nosReleasing(1800), "unchanged charge preserves active release");
        ride.reading(0xbd, 900, 2050);
        check(ride.readNos(hex("4001"), 2100) && ride.nosReleaseStart(2720) == 1500
              && ride.nosGlowIntensity(2720) > .99, "another drop extends release without restarting its animation");
        check(ride.nosReleaseStart(3300) == -1 && ride.nosGlowIntensity(3300) == 0
              && ride.nosPercent(4599) == 64 && ride.nosPercent(4600) == null, "power and NOS expire independently");
        ride.reading(0xbd, 300, 3650);
        check(ride.readNos(hex("3001"), 3700) && !ride.nosReleasing(3700), "drop over a long gap");
        ride.reading(0xbd, 300, 3750);
        check(ride.readNos(hex("2801"), 3800) && ride.nosReleasing(3800), "new charge drop after reconnecting samples");
        check(ride.readNos(hex("2901"), 3900) && !ride.nosReleasing(3900), "refill clears release");
        check(ride.readNos(hex("2801"), 4000) && ride.nosReleasing(4000), "second release");
        ride.reading(0xbd, 0, 4010);
        check(!ride.nosReleasing(4010) && ride.nosPercent(4010) == 40, "zero power clears only release");
        check(ride.readNos(hex("0001"), 4100) && ride.nosPercent(4100) == 0
              && !ride.nosReleasing(4100), "valid zero charge under zero power");
        check(!ride.readNos(hex("ff00"), 4200) && ride.nosPercent(4200) == null
              && !ride.readNos(hex("6501"), 4250) && !ride.readNos(hex("010100"), 4300),
              "reject values outside the OEM range and malformed lengths");
        ride.readNos(hex("6401"), 4500);
        ride.clearVehicle();
        check(ride.snapshot(4500, 80).nosPercent(4500) == null, "disconnect clears NOS");

        Ride acceleration = new Ride();
        acceleration.authenticated = true;
        acceleration.reading(0xbd, 0, 5000);
        acceleration.readNos(hex("6401"), 5000);
        check(acceleration.readNos(hex("6301"), 5250) && !acceleration.nosReleasing(5250),
              "a 1% NOS drop waits for drive power when the prior reading is zero");
        acceleration.readNos(hex("6301"), 5500);
        acceleration.reading(0xbd, 500, 5600);
        check(acceleration.nosReleasing(5600) && acceleration.nosGlowIntensity(5600) == 0
                && acceleration.snapshot(5770, 80).nosGlowIntensity(5770) > .99,
              "later power confirms the drop and starts the full pulse at confirmation");
        acceleration.reading(0xbd, -300, 5800);
        acceleration.readNos(hex("6201"), 5900);
        acceleration.reading(0xbd, 500, 6000);
        check(!acceleration.nosReleasing(6000), "recent regeneration rejects the drop");
        acceleration.reading(0xbd, 0, 6100);
        acceleration.readNos(hex("6101"), 6200);
        acceleration.reading(0xbd, 500, 6600);
        check(!acceleration.nosReleasing(6600), "late power cannot confirm an expired NOS drop");
        acceleration.reading(0xbd, 0, 6700);
        acceleration.readNos(hex("6001"), 6800);
        acceleration.readNos(hex("6101"), 6900);
        acceleration.reading(0xbd, 500, 6950);
        check(!acceleration.nosReleasing(6950), "refill cancels a pending drop");
        acceleration.reading(0xbd, 0, 7000);
        acceleration.readNos(hex("6001"), 7100);
        acceleration.reading(0xbd, 0, 7125);
        acceleration.reading(0xbd, 500, 7150);
        check(!acceleration.nosReleasing(7150), "a new zero-power reply cancels a pending drop");
        acceleration.reading(0xbd, 0, 7200);
        acceleration.readNos(hex("5f01"), 7300);
        acceleration.clearNosRelease();
        acceleration.reading(0xbd, 500, 7400);
        check(acceleration.nosPercent(7400) == 95 && !acceleration.nosReleasing(7400),
              "a read timeout clears pending release while retaining a recent charge baseline");
        acceleration.reading(0xbd, 500, 8000);
        acceleration.readNos(hex("6401"), 8750);
        acceleration.readNos(hex("6301"), 9000);
        check(acceleration.nosReleasing(9000) && !acceleration.nosReleasing(9250),
              "an active release is hidden when its power evidence expires");
        acceleration.reading(0xbd, 600, 9300);
        check(!acceleration.nosReleasing(9300), "new power does not revive the hidden pulse");

        Ride.AccelerationDisplayFilter display = new Ride.AccelerationDisplayFilter();
        check(Ride.demo(80000, 80, display, 0).nosPercent(80000) == 100, "demo starts full");
        Ride releasing = Ride.demo(83000, 80, display, 3000);
        check(releasing.nosPercent(83000) == 79 && releasing.nosReleaseStart(83000) == 82000 && releasing.power > 0,
              "demo release consumes charge under drive power");
        Ride refill = Ride.demo(84800, 80, display, 4800);
        check(refill.nosPercent(84800) == 42 && refill.nosReleaseStart(84800) == -1,
              "demo restores ordinary wallpaper before refill");
    }
    public static void main(String[] args)throws Exception{
        verifyHardBrakePriority();
        Ride.AccelerationDisplayFilter gauge = new Ride.AccelerationDisplayFilter();
        long sample = 0;
        for (int i = 0; i < 60; i++) {
            check(gauge.update(i % 2 == 0 ? .01 : -.01, sample += 500) == 0, "GPS G noise");
        }
        for (int i = 0; i < 10; i++) gauge.update(.20, sample += 500);
        for (int i = 0; i < 12; i++) {
            check(gauge.update(i % 2 == 0 ? .22 : .23, sample += 500) == .20, "G step hysteresis");
        }
        for (int i = 0; i < 10; i++) gauge.update(-.25, sample += 500);
        check(gauge.update(-.25, sample += 500) == -.25, "braking");
        for (int i = 0; i < 10; i++) gauge.update(-.055, sample += 500);
        check(gauge.update(-.055, sample += 500) == -.05, "hold above exit threshold");
        check(gauge.update(-.01, sample += 500) == 0, "return to neutral");
        check(gauge.update(.23, sample += 3000) == 0, "stale G");
        Ride coast = new Ride();
        for (int i = 0; i < 20; i++) coast.gps(1000 + 500*i, 20 + (i % 2)*.18, 0, 0);
        Ride dashboard = coast.snapshot(10500, 80);
        check(dashboard.g == 0 && dashboard.field("g").equals("0.00") &&
              dashboard.field("aux").equals("0.00") && dashboard.field("direction").equals("平稳"), "neutral dashboard");
        Ride r=new Ride();r.gps(1000,1,0,20);r.gps(2000,0.9,0,20);
        check(r.snapshot(2500,80).speed==0&&r.snapshot(2500,80).elapsed==0,"stationary before projection");
        r.heartbeat(3000);r.gps(3100,12,20,30);r.heartbeat(4000);
        check(r.snapshot(4500,80).elapsed==1500&&r.peak==12,"confirmed ride");
        r.pause(4600);check(r.snapshot(9000,80).elapsed==1600,"standby timer");
        r.heartbeat(10000);check(r.snapshot(10500,80).elapsed==2100,"resume timer");
        r.reading(0x25,82.5,10500);r.reading(0xb5,88,10500);r.reading(0xbd,-475,10500);
        Ride fresh=r.snapshot(11000,80);check(fresh.field("range").equals("82.5 km")&&fresh.field("watts").equals("-475"),"vehicle readings");
        check(r.snapshot(20000,80).field("range").equals("—"),"stale range");
        check(r.snapshot(11000,80).field("source").equals("等待车速"),"demo isolated");
        Ride gen2 = new Ride();
        gen2.heartbeat(1000);
        gen2.gps(1100, 36, 0, 20);
        gen2.gps(2000, 36, 0, 20);
        gen2.pause(2100);
        Ride localTrip = gen2.snapshot(2200, 80);
        check(!gen2.readGen2Trip(Ride.GEN2_TRIP_DISTANCE, hex("d204"), 2200), "Gen2 trip requires authentication");
        gen2.authenticated = true;
        check(gen2.readGen2Trip(Ride.GEN2_TRIP_DISTANCE, hex("d204"), 2400)
            && gen2.readGen2Trip(Ride.GEN2_RUNNING_TIME, hex("4d0e"), 3400), "Gen2 exact little-endian trip fields");
        check(!gen2.readGen2Trip(Ride.GEN2_RUNNING_TIME, hex("00"), 3400)
            && !gen2.readGen2Trip(Ride.GEN2_TRIP_DISTANCE, hex("d20400"), 3400)
            && !gen2.readGen2Trip(0xbb, hex("0100"), 3400), "reject malformed and unapproved Gen2 fields");
        Ride vehicleTrip = gen2.snapshot(3400, 80);
        check(vehicleTrip.field("trip1").equals("123.4") && vehicleTrip.field("time").equals("1:01:01")
            && vehicleTrip.field("timeLabel").equals("运行时长") && vehicleTrip.avg() == localTrip.avg(), "OEM distance and time with local average");
        Ride onlyRunning = gen2.snapshot(11400, 80);
        check(onlyRunning.field("trip2").equals(localTrip.field("trip2")) && onlyRunning.field("time").equals("1:01:01"),
            "Gen2 distance and time expire independently");
        check(gen2.snapshot(12400, 80).field("time").equals(localTrip.field("time")), "expired Gen2 time falls back to local");
        check(gen2.readGen2Trip(Ride.GEN2_TRIP_DISTANCE, hex("0000"), 12500)
            && gen2.readGen2Trip(Ride.GEN2_RUNNING_TIME, hex("0000"), 12500), "zero is a valid Gen2 value");
        check(gen2.snapshot(12500, 80).field("trip2").equals("0.00")
            && gen2.snapshot(12500, 80).field("time").equals("00:00"), "display vehicle zero over nonzero local history");
        check(!gen2.readGen2Trip(Ride.GEN2_RUNNING_TIME, hex("ffff"), 12501)
            && gen2.snapshot(12501, 80).field("timeLabel").equals("骑行时长")
            && gen2.snapshot(12501, 80).field("trip2").equals("0.00"), "unavailable runtime clears only that field");
        gen2.clearVehicle();
        check(gen2.snapshot(12501, 80).field("trip2").equals(localTrip.field("trip2")), "disconnect clears Gen2 distance");
        // Official BLE frame layout observed on M5 P, with synthetic sensor values.
        Ride.TireReadings tires=Ride.TireReadings.decode(hex("00008278464100000000"));
        check(tires!=null&&Math.abs(tires.frontPressure-2.4)<.0001&&Math.abs(tires.rearPressure-2.6)<.0001
            &&tires.frontTemperature==25&&tires.rearTemperature==30,"tire payload wheel order and units");
        check(tires.frontPressureText.equals("2.4")&&tires.rearPressureText.equals("2.6")
            &&tires.frontTemperatureText.equals("25")&&tires.rearTemperatureText.equals("30"),"two wheel groups and display precision");
        Ride.TireReadings front=Ride.TireReadings.decode(hex("00000078002800000000"));
        check(front!=null&&front.frontTemperature==0&&Double.isNaN(front.rearPressure)
            &&Double.isNaN(front.rearTemperature)&&front.frontTemperatureText.equals("0")
            &&front.rearPressureText.equals("—")&&front.rearTemperatureText.equals("—"),"missing tire field keeps its placeholder");
        Ride.TireReadings missing=Ride.TireReadings.EMPTY;
        check(missing.frontPressureText.equals("—")&&missing.rearPressureText.equals("—")
            &&missing.frontTemperatureText.equals("—")&&missing.rearTemperatureText.equals("—"),"stable empty tire groups");
        check(Ride.TireReadings.decode(null)==null&&Ride.TireReadings.decode(new byte[6])==null,
            "minimum ten-byte tire payload");
        Ride.TireReadings extended=Ride.TireReadings.decode(hex("00008278464100000000ffff"));
        check(extended!=null&&extended.frontPressure==tires.frontPressure&&extended.rearPressure==tires.rearPressure
            &&extended.frontTemperature==tires.frontTemperature&&extended.rearTemperature==tires.rearTemperature,
            "trailing bytes do not replace tire samples");
        double na=Double.NaN;
        check(Ride.TireReadings.alertLevel(na,na)==0&&Ride.TireReadings.alertLevel(1.85,51)==0
            &&Ride.TireReadings.alertLevel(3.10,na)==0,"tire alerts ignore missing samples and include safe bounds");
        check(Ride.TireReadings.alertLevel(1.84,na)==1&&Ride.TireReadings.alertLevel(1.55,na)==1
            &&Ride.TireReadings.alertLevel(3.35,na)==1&&Ride.TireReadings.alertLevel(na,52)==1,"amber tire alerts");
        check(Ride.TireReadings.alertLevel(1.54,na)==2&&Ride.TireReadings.alertLevel(3.36,na)==2
            &&Ride.TireReadings.alertLevel(na,62)==2&&Ride.TireReadings.alertLevel(3.20,62)==2,"red tire alerts");
        Ride tireRide=new Ride();
        tireRide.authenticated=true;
        tireRide.tireReading(tires,1000);
        check(tireRide.snapshot(75999,80).tires==tires&&tireRide.snapshot(76000,80).tires==null,"tire expiry");
        tireRide.tireReading(front,78000);
        check(tireRide.snapshot(78000,80).tires==front,"partial update replaces stale wheel");
        Ride livePreview=tireRide.previewSnapshot(78000,80,true);
        check(livePreview.tires==front&&!livePreview.showsTireExample(),"preview never fills missing live fields with examples");
        tireRide.tireReading(Ride.TireReadings.decode(new byte[10]),79000);
        check(tireRide.snapshot(79000,80).tires==null,"empty reply clears displayed data");
        tireRide.tireReading(tires,80000);
        tireRide.clearVehicle();
        check(tireRide.snapshot(80000,80).tires==null,"tire data cleared on disconnect");
        Ride demo=Ride.demo(80000,80,new Ride.AccelerationDisplayFilter(),0);
        check(demo.demo&&!demo.authenticated&&demo.tires.frontPressureText.equals(tires.frontPressureText)
            &&demo.tires.rearPressureText.equals(tires.rearPressureText)
            &&demo.tires.frontTemperatureText.equals(tires.frontTemperatureText)
            &&demo.tires.rearTemperatureText.equals(tires.rearTemperatureText),"simulated front and rear tire readings");
        check(tireRide.snapshot(80001,80).tires==null&&new Ride().snapshot(80001,80).tires==null,"demo tires isolated from live snapshots");
        Ride phonePreview=tireRide.previewSnapshot(80001,80,true);
        check(phonePreview.showsTireExample()&&!phonePreview.demo&&!phonePreview.authenticated&&phonePreview.tires==demo.tires
            &&phonePreview.speed==tireRide.snapshot(80001,80).speed,"ordinary preview shows tire examples without simulating the ride");
        check(tireRide.previewSnapshot(80001,80,false).tires==null&&tireRide.snapshot(80001,80).tires==null,
            "preview examples isolated from connected preview and cast");
        verifyNos();
        check(DashboardStatusTheme.luminance(0xff000000)==0&&DashboardStatusTheme.luminance(0xffffffff)==255
            &&DashboardStatusTheme.luminance(0xffff0000)==53&&DashboardStatusTheme.luminance(0xff00ff00)==182
            &&DashboardStatusTheme.luminance(0xff0000ff)==18,"integer frame luminance");
        DashboardStatusTheme color=new DashboardStatusTheme();
        DashboardStatusTheme.Mode day=DashboardStatusTheme.Mode.DAY, night=DashboardStatusTheme.Mode.NIGHT;
        check(DashboardStatusTheme.BOARD==0x23&&DashboardStatusTheme.COMMAND==6&&DashboardStatusTheme.REGISTER==0xf7,"native color command");
        same(night.payload(),"01000100");same(day.payload(),"01000000");
        check(color.pending(0)==null,"no initial color before a frame");
        color.observe(131,1000);
        check(color.pending(1000)==night,"initial night below center threshold");
        color.sent(night);
        color.observe(152,2000);color.observe(151,3000);
        check(color.pending(3000)==null,"bright spike does not change native palette");
        color.observe(152,4000);color.observe(153,5000);
        check(color.pending(6000)==null,"only new frames can complete debounce");
        color.observe(160,6000);
        check(color.pending(6000)==day&&color.pending(8001)==null,"stable light and stale candidate");
        color.sent(day);
        color.observe(113,7000);color.observe(112,8000);color.observe(110,11000);
        check(color.pending(11000)==null,"a frame gap breaks dark debounce");
        color.observe(112,12000);color.observe(105,13000);
        check(color.pending(13000)==night,"stable dark has own threshold");
        color.reset();
        check(color.pending(13000)==null,"standby cancels outstanding color decision");
        color.observe(132,14000);
        check(color.pending(14000)==day,"new session chooses initial day at threshold");
        Ride hybrid=new Ride();
        check(Ride.decodeWheel(hex("f500"))==24.5 && Double.isNaN(Ride.decodeWheel(hex("ffff"))) && Double.isNaN(Ride.decodeWheel(hex("01"))),"wheel decoding");
        hybrid.heartbeat(1000);
        hybrid.gps(1000,1,0,0); hybrid.reading(0x26,0,1000);
        double[] wheelReadings = {0, .4, 1, 2, 1, .4, 0};
        int[] expectedWheelSpeeds = {0, 0, 1, 2, 1, 0, 0};
        for (int i = 0; i < wheelReadings.length; i++) {
            long at = 1500 + i * 60;
            hybrid.reading(Ride.WHEEL_SPEED_REGISTER, wheelReadings[i], at);
            Ride sampleRide = hybrid.snapshot(at, 80);
            check(sampleRide.speed == expectedWheelSpeeds[i]
                    && sampleRide.field("speed").equals(Integer.toString(expectedWheelSpeeds[i]))
                    && sampleRide.field("source").equals("蓝牙车速"),
                  "regression in low wheel speed display");
        }
        Ride fallback = new Ride();
        fallback.reading(Ride.WHEEL_SPEED_REGISTER, 2, 1000);
        fallback.gps(1500, 2.1, 0, 0);
        check(fallback.snapshot(2499, 80).speed == 2
                && fallback.snapshot(2500, 80).speed == 0
                && fallback.snapshot(2500, 80).field("source").equals("GPS 车速"),
              "stale wheel reverts to stationary GPS filtering");
        hybrid.gps(2000,24.5,0,0); hybrid.reading(0x26,24,2000);
        check(hybrid.snapshot(2100,80).speed==24.25,"fractional blend");
        hybrid.predictPhoneSpeed(26, 2100, 2000);
        check(hybrid.snapshot(2100,80).speed==25 && hybrid.peak==24.25,
              "prediction smooths only the GPS share of displayed speed");
        check(hybrid.snapshot(2350,80).speed==24.25,
              "mixed display returns to the measured blend when prediction expires");
        hybrid.gps(2500,28,0,0);
        check(hybrid.snapshot(2800,80).speed==24,"repeated frame cannot confirm GPS");
        hybrid.reading(0x26,24,2950); hybrid.gps(3000,29,0,0);
        check(hybrid.snapshot(3100,80).speed==29,"GPS passes clipped wheel");
        hybrid.heartbeat(4000);
        for(int t=4000;t<=6000;t+=500){
            hybrid.reading(0x26,21,t); hybrid.gps(t,22,0,0);
            check(hybrid.snapshot(t,80).speed==(t<6000?22:21),"low GPS hysteresis");
        }
        check(hybrid.km>0 && hybrid.peak==29,"mixed trip");
        hybrid.setHybrid(false);
        hybrid.reading(0x26,5,6100);
        check(hybrid.snapshot(6100,80).speed==22 && !hybrid.usesWheel(),"live switch GPS only");
        check(hybrid.snapshot(8500,80).speed==0,"stale GPS");
        hybrid.setHybrid(true); hybrid.reading(0x26,12,8600); hybrid.heartbeat(8700);
        hybrid.reading(0x26,14,8900);
        check(hybrid.snapshot(9000,80).speed==14,"wheel without GPS");
        check(hybrid.snapshot(10400,80).field("source").equals("等待车速"),"wheel expiry");
        hybrid.gps(10400,18,0,0); hybrid.reading(0x26,10,10400); hybrid.clearVehicle();
        check(hybrid.snapshot(10500,80).speed==18,"GPS after disconnect");
        // Fixtures generated independently by iOS build 30, entirely synthetic.
        OwnerSession crypto=new OwnerSession(ascii("DASH-TEST"));
        same(crypto.send(4,0x5b,0),"5aa50011438f60000062ff0000");
        byte[] nonce=new byte[16],key=new byte[32];for(int i=0;i<nonce.length;i++)nonce[i]=(byte)i;for(int i=0;i<key.length;i++)key[i]=(byte)(i+50);
        crypto.begin(nonce);crypto.setKey(key,nonce);
        same(crypto.send(4,0x5d,0,ascii("DEMO0000000001")),"5aa50e41ce4ae7f34d2c1cb2d366ba57557a7bc153f68c8fc40002");
        byte[] response=hex("5aa5004e9fa5779ca311340003"),bad=response.clone();bad[7]^=1;
        try{crypto.receive(bad);throw new AssertionError("bad auth accepted");}catch(java.security.GeneralSecurityException expected){}
        same(crypto.receive(response),"043e5d01");
        try{crypto.receive(response);throw new AssertionError("duplicate accepted");}catch(java.security.GeneralSecurityException expected){}
        byte[] beat=NinebotProtocol.heartbeat(321);
        check(NinebotProtocol.heartbeatReply(beat)<0,"request is not a reply");beat[7]=1;
        check(NinebotProtocol.heartbeatReply(beat)==321,"matched heartbeat");
        byte[] avc=Avc.annexB(hex("0000000265aa"));same(avc,"0000000165aa");check(Avc.hasNal(avc,5),"keyframe");
        byte[] large=new byte[2801];new Random(5).nextBytes(large);ArrayList<byte[]> packets=new ArrayList<>();
        new NinebotProtocol().sendFrame(large,334,true,false,packets::add);
        check(packets.size()==3&&(packets.get(0)[17]&16)!=0&&(packets.get(2)[17]&8)!=0,"video boundaries");
        java.io.ByteArrayOutputStream copy=new java.io.ByteArrayOutputStream();
        for(byte[] p:packets)copy.write(p,20,p.length-20);check(Arrays.equals(copy.toByteArray(),large),"packet payloads");
        System.out.println("PASS · ride timing, sample freshness, Gen2 trip, OEM tires and NOS, status colors, iOS crypto fixtures, heartbeat, AVC and UDP.");
    }
}
