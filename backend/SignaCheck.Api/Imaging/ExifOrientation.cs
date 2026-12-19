namespace SignaCheck.Api.Imaging;

/// Minimal EXIF orientation reader.
///
/// OpenCV's decoder returns the raw pixel matrix and ignores EXIF, so a
/// phone photo tagged "rotate 90°" would arrive sideways. ImageSharp was
/// considered for this but 4.x refuses to build in Release without a paid
/// license, so the orientation tag is parsed here instead (JPEG APP1 and
/// the PNG `eXIf` chunk, both wrapping the same TIFF structure).
public static class ExifOrientation
{
    /// Returns the EXIF orientation (1..8). 1 = upright, anything the
    /// parser cannot read defaults to 1 so decoding never fails on a
    /// metadata problem.
    public static int Read(ReadOnlySpan<byte> data)
    {
        if (data.Length < 8)
        {
            return 1;
        }

        // JPEG: FFD8 ... markers ... APP1 "Exif\0\0" <tiff>
        if (data[0] == 0xFF && data[1] == 0xD8)
        {
            return ReadJpeg(data);
        }

        // PNG: 8-byte signature then chunks; `eXIf` carries the TIFF block.
        if (data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47)
        {
            return ReadPng(data);
        }

        return 1;
    }

    private static int ReadJpeg(ReadOnlySpan<byte> data)
    {
        int offset = 2;
        while (offset + 4 <= data.Length)
        {
            if (data[offset] != 0xFF)
            {
                offset++;
                continue;
            }

            byte marker = data[offset + 1];

            // Standalone markers carry no payload.
            if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7))
            {
                offset += 2;
                continue;
            }

            if (marker == 0xDA || marker == 0xD9)
            {
                break; // start of scan / end of image: header is over
            }

            int length = (data[offset + 2] << 8) | data[offset + 3];
            if (length < 2 || offset + 2 + length > data.Length)
            {
                break;
            }

            if (marker == 0xE1)
            {
                ReadOnlySpan<byte> payload = data.Slice(offset + 4, length - 2);
                if (payload.Length > 6 &&
                    payload[0] == (byte)'E' && payload[1] == (byte)'x' &&
                    payload[2] == (byte)'i' && payload[3] == (byte)'f' &&
                    payload[4] == 0 && payload[5] == 0)
                {
                    int orientation = ReadTiff(payload.Slice(6));
                    if (orientation >= 1 && orientation <= 8)
                    {
                        return orientation;
                    }
                }
            }

            offset += 2 + length;
        }

        return 1;
    }

    private static int ReadPng(ReadOnlySpan<byte> data)
    {
        int offset = 8;
        while (offset + 8 <= data.Length)
        {
            int length = ReadInt32BigEndian(data.Slice(offset, 4));
            string type = System.Text.Encoding.ASCII.GetString(data.Slice(offset + 4, 4));
            int bodyStart = offset + 8;
            if (length < 0 || bodyStart + length > data.Length)
            {
                break;
            }

            if (type == "eXIf")
            {
                int orientation = ReadTiff(data.Slice(bodyStart, length));
                if (orientation >= 1 && orientation <= 8)
                {
                    return orientation;
                }
            }

            if (type == "IDAT" || type == "IEND")
            {
                break;
            }

            offset = bodyStart + length + 4; // +4 CRC
        }

        return 1;
    }

    /// Reads tag 0x0112 (Orientation) from a TIFF/EXIF block.
    private static int ReadTiff(ReadOnlySpan<byte> tiff)
    {
        if (tiff.Length < 8)
        {
            return 1;
        }

        bool littleEndian;
        if (tiff[0] == (byte)'I' && tiff[1] == (byte)'I')
        {
            littleEndian = true;
        }
        else if (tiff[0] == (byte)'M' && tiff[1] == (byte)'M')
        {
            littleEndian = false;
        }
        else
        {
            return 1;
        }

        ushort magic = ReadUInt16(tiff.Slice(2, 2), littleEndian);
        if (magic != 42)
        {
            return 1;
        }

        int ifdOffset = (int)ReadUInt32(tiff.Slice(4, 4), littleEndian);
        if (ifdOffset < 0 || ifdOffset + 2 > tiff.Length)
        {
            return 1;
        }

        int entryCount = ReadUInt16(tiff.Slice(ifdOffset, 2), littleEndian);
        int entry = ifdOffset + 2;
        for (int i = 0; i < entryCount; i++, entry += 12)
        {
            if (entry + 12 > tiff.Length)
            {
                break;
            }

            ushort tag = ReadUInt16(tiff.Slice(entry, 2), littleEndian);
            if (tag != 0x0112)
            {
                continue;
            }

            // The value fits inline (SHORT, count 1) — upper 2 bytes are
            // padding in little-endian files.
            ushort value = ReadUInt16(tiff.Slice(entry + 8, 2), littleEndian);
            return value is >= 1 and <= 8 ? value : 1;
        }

        return 1;
    }

    private static ushort ReadUInt16(ReadOnlySpan<byte> b, bool littleEndian) =>
        littleEndian
            ? (ushort)(b[0] | (b[1] << 8))
            : (ushort)((b[0] << 8) | b[1]);

    private static uint ReadUInt32(ReadOnlySpan<byte> b, bool littleEndian) =>
        littleEndian
            ? (uint)(b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24))
            : (uint)((b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3]);

    private static int ReadInt32BigEndian(ReadOnlySpan<byte> b) =>
        (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
}
