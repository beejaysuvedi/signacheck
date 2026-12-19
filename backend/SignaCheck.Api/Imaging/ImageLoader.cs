using OpenCvSharp;

namespace SignaCheck.Api.Imaging;

/// Why an image could not be loaded. Codes mirror the Flutter engine's
/// `ComparisonException` codes so both sides report the same failure.
public enum ImageLoadError
{
    Empty,
    Unreadable,
    UnsupportedFormat,
    Oversized,
    Blank,
}

public sealed class ImageLoadException : Exception
{
    public ImageLoadException(ImageLoadError error, string message)
        : base(message)
    {
        Error = error;
    }

    public ImageLoadError Error { get; }

    public string Code => Error switch
    {
        ImageLoadError.Empty => "empty",
        ImageLoadError.Unreadable => "unreadable",
        ImageLoadError.UnsupportedFormat => "unsupported_format",
        ImageLoadError.Blank => "blank",
        _ => "oversized",
    };
}

/// A decoded, EXIF-corrected, alpha-flattened grayscale image.
public sealed class DecodedImage : IDisposable
{
    public DecodedImage(Mat gray, string format, int exifOrientation)
    {
        Gray = gray;
        Format = format;
        ExifOrientation = exifOrientation;
    }

    /// CV_8UC1, upright, composited over white.
    public Mat Gray { get; }

    public string Format { get; }

    public int ExifOrientation { get; }

    public int Width => Gray.Width;

    public int Height => Gray.Height;

    public void Dispose() => Gray.Dispose();
}

/// Decode entry point shared by every comparison.
///
/// Guards run *before* pixels are decoded where the header allows it, so a
/// malformed "40000x40000 PNG" cannot make the API allocate first and ask
/// questions later.
public static class ImageLoader
{
    /// Hard limits: 40 MP of decoded pixels and a 16k longest side.
    public const long MaxPixels = 40_000_000;
    public const int MaxSide = 16_384;

    public static DecodedImage Load(byte[] bytes)
    {
        if (bytes is null || bytes.Length == 0)
        {
            throw new ImageLoadException(ImageLoadError.Empty, "Image is empty.");
        }

        string format = SniffFormat(bytes)
            ?? throw new ImageLoadException(
                ImageLoadError.UnsupportedFormat,
                "Only PNG, JPEG and BMP images are supported.");

        if (TryReadHeaderSize(bytes, format, out int headerW, out int headerH))
        {
            CheckSize(headerW, headerH);
        }

        Mat decoded;
        try
        {
            decoded = Cv2.ImDecode(bytes, ImreadModes.Unchanged);
        }
        catch (Exception ex)
        {
            throw new ImageLoadException(
                ImageLoadError.Unreadable, $"Image could not be decoded: {ex.Message}");
        }

        if (decoded.Empty() || decoded.Width <= 0 || decoded.Height <= 0)
        {
            decoded.Dispose();
            throw new ImageLoadException(
                ImageLoadError.Unreadable, "Image could not be decoded.");
        }

        CheckSize(decoded.Width, decoded.Height);

        int orientation = ExifOrientation.Read(bytes);
        try
        {
            Mat gray = ToUprightGray(decoded, orientation);
            decoded.Dispose();
            return new DecodedImage(gray, format, orientation);
        }
        catch
        {
            decoded.Dispose();
            throw;
        }
    }

    private static void CheckSize(int width, int height)
    {
        if (width > MaxSide || height > MaxSide || (long)width * height > MaxPixels)
        {
            throw new ImageLoadException(
                ImageLoadError.Oversized,
                $"Image is too large ({width}x{height}); the limit is {MaxSide} px per side.");
        }
    }

    /// PNG/JPEG/BMP magic + header dimensions (no decode).
    public static string? SniffFormat(ReadOnlySpan<byte> b)
    {
        if (b.Length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47)
        {
            return "png";
        }

        if (b.Length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF)
        {
            return "jpg";
        }

        if (b.Length >= 2 && b[0] == 0x42 && b[1] == 0x4D)
        {
            return "bmp";
        }

        return null;
    }

    /// Reads width/height from the container header when possible.
    public static bool TryReadHeaderSize(
        ReadOnlySpan<byte> b, string format, out int width, out int height)
    {
        width = 0;
        height = 0;

        if (format == "png")
        {
            // signature(8) + length(4) + "IHDR"(4) then width, height
            if (b.Length < 24)
            {
                return false;
            }

            width = (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19];
            height = (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23];
            return width > 0 && height > 0;
        }

        if (format == "bmp" && b.Length >= 26)
        {
            width = b[18] | (b[19] << 8) | (b[20] << 16) | (b[21] << 24);
            height = Math.Abs(b[22] | (b[23] << 8) | (b[24] << 16) | (b[25] << 24));
            return width > 0 && height > 0;
        }

        if (format == "jpg")
        {
            int offset = 2;
            while (offset + 9 <= b.Length)
            {
                if (b[offset] != 0xFF)
                {
                    offset++;
                    continue;
                }

                byte marker = b[offset + 1];
                if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7))
                {
                    offset += 2;
                    continue;
                }

                if (marker == 0xDA || marker == 0xD9)
                {
                    break;
                }

                int length = (b[offset + 2] << 8) | b[offset + 3];
                if (length < 2 || offset + 2 + length > b.Length)
                {
                    break;
                }

                // SOF0/1/2 (and the other non-differential SOF markers).
                if (marker is 0xC0 or 0xC1 or 0xC2 or 0xC3 or 0xC5 or 0xC6 or 0xC7
                    or 0xC9 or 0xCA or 0xCB or 0xCD or 0xCE or 0xCF)
                {
                    height = (b[offset + 5] << 8) | b[offset + 6];
                    width = (b[offset + 7] << 8) | b[offset + 8];
                    return width > 0 && height > 0;
                }

                offset += 2 + length;
            }
        }

        return false;
    }

    /// Gray, upright, alpha composited over white.
    private static Mat ToUprightGray(Mat source, int orientation)
    {
        using Mat oriented = ApplyOrientation(source, orientation);
        Mat gray = ToGray(oriented);

        if (oriented.Channels() == 4 || oriented.Channels() == 2)
        {
            CompositeOverWhite(oriented, gray);
        }

        return gray;
    }

    private static Mat ToGray(Mat source) => source.Channels() switch
    {
        1 => source.Clone(),
        4 => BgrToGray(source, 3),
        3 => BgrToGray(source, 3),
        2 => BgrToGray(source, 1),
        _ => throw new ImageLoadException(
            ImageLoadError.Unreadable, "Unsupported channel layout."),
    };

    private static Mat BgrToGray(Mat source, int colorChannels)
    {
        var gray = new Mat();
        if (colorChannels == 3)
        {
            Cv2.CvtColor(source, gray, ColorConversionCodes.BGR2GRAY);
        }
        else
        {
            // gray + alpha: keep the gray channel, alpha handled later
            Mat[] channels = Cv2.Split(source);
            try
            {
                channels[0].CopyTo(gray);
            }
            finally
            {
                foreach (Mat channel in channels)
                {
                    channel.Dispose();
                }
            }
        }

        return gray;
    }

    /// `gray = gray * a + 255 * (1 - a)` — linearity lets us composite
    /// after the color→gray conversion instead of before.
    private static void CompositeOverWhite(Mat source, Mat gray)
    {
        Mat[] channels = Cv2.Split(source);
        try
        {
            Mat alpha = channels.Length == 4 ? channels[3] : channels[1];

            using var alphaF = new Mat();
            using var grayF = new Mat();
            using var outF = new Mat();
            using var constant = new Mat(gray.Rows, gray.Cols, MatType.CV_32FC1, new Scalar(255.0));
            using var diff = new Mat();
            using var scaled = new Mat();

            alpha.ConvertTo(alphaF, MatType.CV_32FC1, 1.0 / 255.0);
            gray.ConvertTo(grayF, MatType.CV_32FC1);

            // outF = 255 + alphaF * (grayF - 255)
            Cv2.Subtract(grayF, constant, diff);
            Cv2.Multiply(diff, alphaF, scaled);
            Cv2.Add(scaled, constant, outF);
            outF.ConvertTo(gray, MatType.CV_8UC1);
        }
        finally
        {
            foreach (Mat channel in channels)
            {
                channel.Dispose();
            }
        }
    }

    /// EXIF orientation → pixel transform (1..8).
    public static Mat ApplyOrientation(Mat source, int orientation)
    {
        var dst = new Mat();
        switch (orientation)
        {
            case 2:
                Cv2.Flip(source, dst, FlipMode.X);
                break;
            case 3:
                Cv2.Flip(source, dst, FlipMode.X);
                Cv2.Flip(dst, dst, FlipMode.Y);
                break;
            case 4:
                Cv2.Flip(source, dst, FlipMode.Y);
                break;
            case 5:
                Cv2.Transpose(source, dst);
                break;
            case 6:
                Cv2.Rotate(source, dst, RotateFlags.Rotate90Clockwise);
                break;
            case 7:
                Cv2.Transpose(source, dst);
                Cv2.Flip(dst, dst, FlipMode.X);
                Cv2.Flip(dst, dst, FlipMode.Y);
                break;
            case 8:
                Cv2.Rotate(source, dst, RotateFlags.Rotate90Counterclockwise);
                break;
            default:
                source.CopyTo(dst);
                break;
        }

        return dst;
    }
}
