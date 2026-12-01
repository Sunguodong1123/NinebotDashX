package app.ninebot.dash;

import android.content.res.AssetFileDescriptor;
import android.system.ErrnoException;
import android.system.Os;
import android.util.Xml;

import org.xmlpull.v1.XmlPullParser;
import org.xmlpull.v1.XmlPullParserException;

import java.io.FileDescriptor;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/** Locates the original video inside a seekable Motion Photo without copying either asset. */
final class MotionPhotoVideo {
    private static final int JPEG_HEADER_LIMIT = 256 * 1024;
    private static final long MAX_VIDEO_BYTES = 32L * 1024 * 1024;
    private static final String ITEM = "http://ns.google.com/photos/1.0/container/item/";
    private static final String CAMERA = "http://ns.google.com/photos/1.0/camera/";
    private static final byte[] XMP = "http://ns.adobe.com/xap/1.0/\0".getBytes(StandardCharsets.US_ASCII);

    final long offset;
    final long length;

    private MotionPhotoVideo(long offset, long length) {
        this.offset = offset;
        this.length = length;
    }

    static MotionPhotoVideo find(AssetFileDescriptor asset, String mime) throws IOException {
        long start = asset.getStartOffset(), length = asset.getLength();
        if (start < 0 || length < 24 || length > Long.MAX_VALUE - start) return null;
        FileDescriptor fd = asset.getFileDescriptor();
        try {
            if ("image/jpeg".equals(mime)) {
                long videoLength = jpegVideoLength(fd, start, length);
                if (videoLength < 8 || videoLength > MAX_VIDEO_BYTES || videoLength >= length) return null;
                long position = start + length - videoLength;
                return validVideoBox(fd, position, videoLength)
                    ? new MotionPhotoVideo(position, videoLength) : null;
            }
            if ("image/heic".equals(mime) || "image/heif".equals(mime) || "image/avif".equals(mime)) {
                return embeddedBox(fd, start, length);
            }
            return null;
        } catch (ErrnoException e) {
            throw new IOException("无法读取动态照片", e);
        }
    }

    private static long jpegVideoLength(FileDescriptor fd, long offset, long size) throws IOException, ErrnoException {
        byte[] prefix = new byte[(int)Math.min(JPEG_HEADER_LIMIT, size)];
        if (!read(fd, offset, prefix) || u16(prefix, 0) != 0xffd8) return -1;
        for (int pos = 2; pos + 4 <= prefix.length; ) {
            if ((prefix[pos++] & 255) != 255) break;
            while (pos < prefix.length && (prefix[pos] & 255) == 255) pos++;
            if (pos + 3 > prefix.length) break;
            int marker = prefix[pos++] & 255;
            if (marker == 0xda || marker == 0xd9) break; // Scan data and end of image.
            int segmentSize = u16(prefix, pos);
            if (segmentSize < 2 || segmentSize > prefix.length - pos) break;
            if (marker == 0xe1 && segmentSize > 2 + XMP.length && startsWith(prefix, pos + 2, XMP)) {
                int xml = pos + 2 + XMP.length;
                long length = videoLengthInXmp(new String(prefix, xml, pos + segmentSize - xml,
                    StandardCharsets.UTF_8));
                if (length >= 8 && length <= size - (pos + segmentSize)) return length;
            }
            pos += segmentSize;
        }
        return -1;
    }

    private static long videoLengthInXmp(String xmp) {
        try {
            XmlPullParser parser = Xml.newPullParser();
            parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, true);
            parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false);
            parser.setInput(new java.io.StringReader(xmp));
            long directoryLength = -1, legacyLength = -1;
            boolean disabled = false;
            int directoryDepth = -1;
            for (int token = parser.next(); token != XmlPullParser.END_DOCUMENT; token = parser.next()) {
                if (token == XmlPullParser.END_TAG && parser.getDepth() == directoryDepth) directoryDepth = -1;
                if (token != XmlPullParser.START_TAG) continue;
                if ("Directory".equals(parser.getName())
                    && "http://ns.google.com/photos/1.0/container/".equals(parser.getNamespace())) {
                    directoryDepth = parser.getDepth();
                }
                if ("0".equals(parser.getAttributeValue(CAMERA, "MotionPhoto"))) disabled = true;
                if ("1".equals(parser.getAttributeValue(CAMERA, "MicroVideo"))) {
                    legacyLength = positive(parser.getAttributeValue(CAMERA, "MicroVideoOffset"));
                }
                if (directoryDepth > 0 && "MotionPhoto".equals(parser.getAttributeValue(ITEM, "Semantic"))) {
                    String mime = parser.getAttributeValue(ITEM, "Mime");
                    if ("video/mp4".equals(mime) || "video/quicktime".equals(mime)) {
                        directoryLength = positive(parser.getAttributeValue(ITEM, "Length"));
                    }
                }
            }
            return disabled ? -1 : directoryLength > 0 ? directoryLength : legacyLength;
        } catch (IOException | XmlPullParserException e) {
            return -1;
        }
    }

    private static long positive(String text) {
        if (text == null) return -1;
        try {
            long value = Long.parseLong(text);
            return value > 0 ? value : -1;
        } catch (NumberFormatException e) {
            return -1;
        }
    }

    private static MotionPhotoVideo embeddedBox(FileDescriptor fd, long start, long length)
        throws IOException, ErrnoException {
        byte[] header = new byte[8];
        byte[] extended = new byte[8];
        long end = start + length;
        long position = start;
        for (int box = 0; box < 1024 && end - position >= 8; box++) {
            if (!read(fd, position, header)) return null;
            long boxLength = u32(header, 0), headerSize = 8;
            String type = new String(header, 4, 4, StandardCharsets.US_ASCII);
            if (position == start && !"ftyp".equals(type)) return null;
            if (boxLength == 1) {
                if (end - position < 16 || !read(fd, position + 8, extended)) return null;
                long upper = u32(extended, 0);
                if (upper > Integer.MAX_VALUE) return null;
                boxLength = (upper << 32) | u32(extended, 4);
                headerSize = 16;
            }
            if (boxLength < headerSize || boxLength > end - position) return null;
            if ("mpvd".equals(type) && boxLength == end - position) {
                long videoOffset = position + headerSize, videoLength = boxLength - headerSize;
                return videoLength >= 8 && videoLength <= MAX_VIDEO_BYTES && validVideoBox(fd, videoOffset, videoLength)
                    ? new MotionPhotoVideo(videoOffset, videoLength) : null;
            }
            position += boxLength;
        }
        return null;
    }

    private static boolean validVideoBox(FileDescriptor fd, long offset, long length) throws IOException, ErrnoException {
        byte[] header = new byte[8];
        if (!read(fd, offset, header)) return false;
        long firstSize = u32(header, 0);
        if (firstSize < 8 || firstSize > length) return false;
        String type = new String(header, 4, 4, StandardCharsets.US_ASCII);
        return "ftyp".equals(type) || "moov".equals(type) || "wide".equals(type) || "free".equals(type);
    }

    private static boolean read(FileDescriptor fd, long offset, byte[] output) throws IOException, ErrnoException {
        for (int total = 0; total < output.length; ) {
            int count = Os.pread(fd, output, total, output.length - total, offset + total);
            if (count <= 0) return false;
            total += count;
        }
        return true;
    }

    private static boolean startsWith(byte[] bytes, int offset, byte[] expected) {
        for (int i = 0; i < expected.length; i++) if (bytes[offset + i] != expected[i]) return false;
        return true;
    }

    private static int u16(byte[] bytes, int offset) {
        return (bytes[offset] & 255) << 8 | bytes[offset + 1] & 255;
    }

    private static long u32(byte[] bytes, int offset) {
        return (long)u16(bytes, offset) << 16 | u16(bytes, offset + 2);
    }
}
