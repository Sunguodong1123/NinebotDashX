package app.ninebot.dash;

import java.nio.charset.StandardCharsets;
import java.util.Arrays;

public final class AuxBatteryProtocolRegression {
    private static void check(boolean passed, String description) {
        if (!passed) throw new AssertionError(description);
    }

    public static void main(String[] args) {
        byte[] reference = "123456789".getBytes(StandardCharsets.US_ASCII);
        check(AuxBatteryProtocol.crc16(reference, 0, reference.length) == 0x4b37, "known CRC-16/MODBUS vector");
        check(Arrays.equals(AuxBatteryProtocol.antRealtimeRequest(),
            new byte[]{0x7e, (byte)0xa1, 0x01, 0, 0, (byte)0xf5, 0x58, 0x62, (byte)0xaa, 0x55}),
            "the only command is the documented ANT realtime read");

        AuxBatteryProtocol.AntReading ant = decodeFragmentedAnt();
        verifyXiaohaName();
        verifyRidePriority(ant);
        System.out.println("PASS · ANT CRC and fragmented frames, Xiaoha names, battery priority and freshness.");
    }

    private static AuxBatteryProtocol.AntReading decodeFragmentedAnt() {
        byte[] frame = antFrame();
        byte[] bad = frame.clone();
        bad[28] ^= 0x40;
        AuxBatteryProtocol.AntParser parser = new AuxBatteryProtocol.AntParser();
        check(parser.append(new byte[]{(byte)0xaa, 0x55, 0x7e, 0x00}) == null, "ignore garbled prefix");
        check(parser.append(bad) == null, "bad CRC is never accepted");
        check(parser.append(Arrays.copyOfRange(frame, 0, 5)) == null, "wait for a complete header");
        check(parser.append(Arrays.copyOfRange(frame, 5, frame.length - 1)) == null, "wait for both CRC bytes");
        AuxBatteryProtocol.AntReading reading = parser.append(new byte[]{frame[frame.length - 1], (byte)0xaa, 0x55});
        check(reading != null, "recognize the fragmented frame following garbage and a corrupt frame");
        check(reading.voltage == 72.45 && reading.current == -25.2 && reading.watts == -1428 && reading.percent == 71,
            "decode units and signed values");
        check(reading.capacityAh == 21.0 && reading.remainingAh == 12.345678,
            "decode little-endian capacities");
        check(reading.maximumTemperature == 38.0 && reading.mosTemperature == null
            && Math.abs(reading.cellDelta - .123) < 1e-9, "ignore sentinel temperatures and decode cell delta");
        return reading;
    }

    private static byte[] antFrame() {
        int cellCount = 2, temperatureCount = 2;
        int core = 28 + 2 * cellCount + 2 * temperatureCount;
        int payloadLength = core + 70;
        byte[] packet = new byte[6 + payloadLength + 2];
        packet[0] = 0x7e;
        packet[1] = (byte)0xc1;
        packet[2] = 0x11;
        packet[5] = (byte)payloadLength;
        int payload = 6;
        packet[payload + 2] = (byte)temperatureCount;
        packet[payload + 3] = (byte)cellCount;
        putWord(packet, payload + 28, 3900);
        putWord(packet, payload + 30, 4023);
        putWord(packet, payload + 32, -40);
        putWord(packet, payload + 34, 38);

        int fields = payload + core;
        putWord(packet, fields, -40);
        putWord(packet, fields + 4, 7245);
        putWord(packet, fields + 6, -252);
        putWord(packet, fields + 8, 71);
        putInt(packet, fields + 16, 21_000_000);
        putInt(packet, fields + 20, 12_345_678);
        putInt(packet, fields + 28, -1428);
        int crcOffset = packet.length - 2;
        putWord(packet, crcOffset, AuxBatteryProtocol.crc16(packet, 1, crcOffset));
        return packet;
    }

    private static void verifyXiaohaName() {
        AuxBatteryProtocol.XiaohaReading normal = AuxBatteryProtocol.XiaohaReading.parse("HBB8909096065SOC046");
        check(normal != null && normal.identifier.equals("HBB8909096065") && normal.percent == 46,
            "retain the device identity apart from the changing percentage");
        check(AuxBatteryProtocol.XiaohaReading.parse("HBB8909096065SOC000").percent == 0
            && AuxBatteryProtocol.XiaohaReading.parse("HBB8909096065SOC100").percent == 100,
            "accept the full percentage range");
        for (String invalid : new String[]{null, "ordinary", "HBB123SOC101", "HBB123SOC46", "HBB123SOC04x", "HBB123SOC046-extra"}) {
            check(AuxBatteryProtocol.XiaohaReading.parse(invalid) == null, "reject invalid Xiaoha name: " + invalid);
        }
    }

    private static void verifyRidePriority(AuxBatteryProtocol.AntReading ant) {
        Ride ride = new Ride();
        ride.recordXiaohaBattery(46, 1000);
        checkBattery(ride.snapshot(1200, 80), Ride.BatterySource.XIAOHA, 46, Double.NaN, Double.NaN);

        ride.recordAntBattery(ant, 2000);
        checkBattery(ride.snapshot(2100, 80), Ride.BatterySource.ANT, 71, 72.45, -1428);

        ride.authenticated = true;
        ride.reading(0xb5, 87, 3500);
        ride.reading(0xbd, 624, 3500);
        checkBattery(ride.snapshot(3999, 80), Ride.BatterySource.VEHICLE, 87, 72.45, 624);

        checkBattery(ride.snapshot(6000, 80), Ride.BatterySource.VEHICLE, 87, 72.45, -1428);
        checkBattery(ride.snapshot(7000, 80), Ride.BatterySource.VEHICLE, 87, Double.NaN, Double.NaN);
        checkBattery(ride.snapshot(12500, 80), Ride.BatterySource.XIAOHA, 46, Double.NaN, Double.NaN);
        checkBattery(ride.snapshot(30999, 80), Ride.BatterySource.XIAOHA, 46, Double.NaN, Double.NaN);
        checkBattery(ride.snapshot(31000, 80), Ride.BatterySource.NONE, Double.NaN, Double.NaN, Double.NaN);

        ride.recordAntBattery(ant, 32000);
        ride.recordXiaohaBattery(23, 32000);
        ride.clearVehicle();
        checkBattery(ride.snapshot(32001, 80), Ride.BatterySource.ANT, 71, 72.45, -1428);
        ride.clearAntBattery();
        checkBattery(ride.snapshot(32002, 80), Ride.BatterySource.XIAOHA, 23, Double.NaN, Double.NaN);
        ride.clearXiaohaBattery();
        checkBattery(ride.snapshot(32003, 80), Ride.BatterySource.NONE, Double.NaN, Double.NaN, Double.NaN);
    }

    private static void checkBattery(Ride frame, Ride.BatterySource source,
                                     double percent, double voltage, double watts) {
        check(frame.batterySource == source && Double.compare(frame.battery, percent) == 0
            && Double.compare(frame.batteryVoltage, voltage) == 0 && Double.compare(frame.power, watts) == 0,
            "expected " + source + " " + percent + "% " + voltage + " V " + watts + " W; got "
                + frame.batterySource + " " + frame.battery + "% " + frame.batteryVoltage + " V " + frame.power + " W");
    }

    private static void putWord(byte[] bytes, int offset, int value) {
        bytes[offset] = (byte)value;
        bytes[offset + 1] = (byte)(value >>> 8);
    }

    private static void putInt(byte[] bytes, int offset, int value) {
        putWord(bytes, offset, value);
        putWord(bytes, offset + 2, value >>> 16);
    }
}
