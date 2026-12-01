// ANT framing and field layout adapted from lswlc33/maibms.
// Copyright (c) 2026 lswlc33. MIT license in LICENSES/maibms-MIT.txt.
package app.ninebot.dash;

/** Read-only ANT frames and passive Xiaoha broadcast parsing. */
final class AuxBatteryProtocol {
    private static final byte[] ANT_REALTIME_REQUEST = {0x7e, (byte)0xa1, 0x01, 0, 0,
        (byte)0xf5, 0x58, 0x62, (byte)0xaa, 0x55};

    private AuxBatteryProtocol() {}

    static byte[] antRealtimeRequest() { return ANT_REALTIME_REQUEST.clone(); }

    static final class XiaohaReading {
        final String identifier;
        final int percent;

        XiaohaReading(String identifier, int percent) {
            this.identifier = identifier;
            this.percent = percent;
        }

        static XiaohaReading parse(String name) {
            if (name == null || !name.startsWith("HBB") || name.length() < 9) return null;
            int position = name.length() - 6;
            if (!name.startsWith("SOC", position)) return null;
            int percentage = 0;
            for (int i = position + 3; i < name.length(); i++) {
                char digit = name.charAt(i);
                if (digit < '0' || digit > '9') return null;
                percentage = percentage * 10 + digit - '0';
            }
            return percentage <= 100 ? new XiaohaReading(name.substring(0, position), percentage) : null;
        }
    }

    static final class AntReading {
        final double voltage, current, capacityAh, remainingAh;
        final int watts, percent;
        final Double maximumTemperature, mosTemperature, cellDelta;

        AntReading(double voltage, double current, int watts, int percent, double capacityAh,
                   double remainingAh, Double maximumTemperature, Double mosTemperature, Double cellDelta) {
            this.voltage = voltage;
            this.current = current;
            this.watts = watts;
            this.percent = percent;
            this.capacityAh = capacityAh;
            this.remainingAh = remainingAh;
            this.maximumTemperature = maximumTemperature;
            this.mosTemperature = mosTemperature;
            this.cellDelta = cellDelta;
        }

        private static AntReading decode(byte[] bytes, int start, int length) {
            if (length < 28) return null;
            int temperatures = bytes[start + 2] & 255;
            int cells = bytes[start + 3] & 255;
            if (cells == 0 || cells > 64 || temperatures > 16) return null;
            int temperaturesStart = start + 28 + 2 * cells;
            int core = temperaturesStart + 2 * temperatures;
            if (start + length < core + 70) return null;

            double voltage = word(bytes, core + 4) / 100.0;
            int percent = word(bytes, core + 8);
            if (voltage <= 0 || voltage > 650 || percent > 100) return null;
            double current = (short)word(bytes, core + 6) / 10.0;
            int watts = dword(bytes, core + 28);
            double capacityAh = Integer.toUnsignedLong(dword(bytes, core + 16)) / 1_000_000.0;
            double remainingAh = Integer.toUnsignedLong(dword(bytes, core + 20)) / 1_000_000.0;

            Double maximumTemperature = null;
            for (int i = 0; i < temperatures; i++) {
                Double value = temperature(bytes, temperaturesStart + 2 * i);
                if (value != null && (maximumTemperature == null || value > maximumTemperature)) {
                    maximumTemperature = value;
                }
            }
            int minimum = Integer.MAX_VALUE, maximum = Integer.MIN_VALUE;
            for (int i = 0; i < cells; i++) {
                int raw = word(bytes, start + 28 + 2 * i);
                int millivolts = raw & 0x1fff;
                if (raw == 0xffff || millivolts < 500 || millivolts > 6000) continue;
                minimum = Math.min(minimum, millivolts);
                maximum = Math.max(maximum, millivolts);
            }
            Double cellDelta = minimum <= maximum ? (maximum - minimum) / 1000.0 : null;
            return new AntReading(voltage, current, watts, percent, capacityAh, remainingAh,
                maximumTemperature, temperature(bytes, core), cellDelta);
        }

        private static Double temperature(byte[] bytes, int offset) {
            int value = (short)word(bytes, offset);
            return value != -40 && value >= -50 && value <= 200 ? (double)value : null;
        }

        private static int dword(byte[] bytes, int offset) {
            return word(bytes, offset) | (word(bytes, offset + 2) << 16);
        }
    }

    /** Handles fragmented and concatenated replies; accepts only the CRC-checked realtime packet. */
    static final class AntParser {
        private static final int BUFFER_LIMIT = 4096;
        private final byte[] buffer = new byte[BUFFER_LIMIT];
        private int size;

        void clear() { size = 0; }

        AntReading append(byte[] notification) {
            if (notification == null || notification.length == 0) return null;
            int incoming = Math.min(notification.length, BUFFER_LIMIT);
            int retained = Math.min(size, BUFFER_LIMIT - incoming);
            if (retained != size) System.arraycopy(buffer, size - retained, buffer, 0, retained);
            System.arraycopy(notification, notification.length - incoming, buffer, retained, incoming);
            size = retained + incoming;

            AntReading latest = null;
            int offset = 0;
            while (size - offset >= 6) {
                int address = buffer[offset + 1] & 255;
                if (buffer[offset] != 0x7e || (address != 0xa1 && address != 0xc1)
                        || buffer[offset + 2] != 0x11 || buffer[offset + 3] != 0 || buffer[offset + 4] != 0) {
                    offset++;
                    continue;
                }
                int length = buffer[offset + 5] & 255;
                int payload = offset + 6;
                int end = payload + length;
                if (size - end < 2) break;
                if (word(buffer, end) != crc16(buffer, offset + 1, end)) {
                    offset++;
                    continue;
                }
                AntReading reading = AntReading.decode(buffer, payload, length);
                if (reading != null) latest = reading;
                offset = end + 2;
            }
            if (offset != 0) System.arraycopy(buffer, offset, buffer, 0, size - offset);
            size -= offset;
            return latest;
        }
    }

    private static int word(byte[] bytes, int offset) {
        return (bytes[offset] & 255) | ((bytes[offset + 1] & 255) << 8);
    }

    static int crc16(byte[] bytes, int start, int end) {
        int crc = 0xffff;
        for (int i = start; i < end; i++) {
            crc ^= bytes[i] & 255;
            for (int bit = 0; bit < 8; bit++) {
                crc = (crc >>> 1) ^ ((crc & 1) == 0 ? 0 : 0xa001);
            }
        }
        return crc;
    }
}
