using OpenCvSharp;

namespace SignaCheck.Api.Pipeline;

/// Red/blue/steel overlay showing where the two aligned signatures
/// overlap and where they differ — same palette and size as the Flutter
/// engine's `differencePng`, so the UI legend cannot drift.
public static class OverlayBuilder
{
    public const int Width = 256;
    public const int Height = 128;

    // ComparisonResult.overlayAOnlyColor / overlayBOnlyColor /
    // overlayBothColor / overlayBackground, as RGB.
    private static readonly Scalar ColorAOnly = new(0x53, 0x53, 0xE6);   // BGR of E65353
    private static readonly Scalar ColorBOnly = new(0xE0, 0x69, 0x17);   // BGR of 1769E0
    private static readonly Scalar ColorBoth = new(0xD1, 0xBB, 0xAE);    // BGR of AEBBD1
    private static readonly Scalar ColorBackground = new(255, 255, 255);

    public static byte[] Build(Mat canvasA, Mat canvasB, double degrees, double dx, double dy)
    {
        using Mat alignedB = Warp(canvasB, degrees, dx, dy);
        using Mat smallA = Downscale(canvasA);
        using Mat smallB = Downscale(alignedB);

        smallA.GetArray(out byte[] a);
        smallB.GetArray(out byte[] b);

        var output = new Mat(Height, Width, MatType.CV_8UC3, ColorBackground);
        output.GetArray(out Vec3b[] pixels);

        for (int i = 0; i < pixels.Length; i++)
        {
            bool inA = a[i] != 0;
            bool inB = b[i] != 0;
            if (inA && inB)
            {
                pixels[i] = new Vec3b(
                    (byte)ColorBoth.Val0, (byte)ColorBoth.Val1, (byte)ColorBoth.Val2);
            }
            else if (inA)
            {
                pixels[i] = new Vec3b(
                    (byte)ColorAOnly.Val0, (byte)ColorAOnly.Val1, (byte)ColorAOnly.Val2);
            }
            else if (inB)
            {
                pixels[i] = new Vec3b(
                    (byte)ColorBOnly.Val0, (byte)ColorBOnly.Val1, (byte)ColorBOnly.Val2);
            }
        }

        output.SetArray(pixels);

        Cv2.ImEncode(".png", output, out byte[] png);
        output.Dispose();
        return png;
    }

    private static Mat Downscale(Mat canvas)
    {
        var output = new Mat();
        Cv2.Resize(
            canvas, output, new Size(Width, Height),
            0, 0, InterpolationFlags.Area);
        return output;
    }

    private static Mat Warp(Mat mask, double degrees, double dx, double dy)
    {
        double radians = degrees * Math.PI / 180.0;
        double alpha = Math.Cos(radians);
        double beta = Math.Sin(radians);
        double cx = mask.Cols / 2.0;
        double cy = mask.Rows / 2.0;

        var matrix = new Mat(2, 3, MatType.CV_64FC1);
        matrix.SetArray(new[]
        {
            alpha, beta, (1 - alpha) * cx - beta * cy + dx,
            -beta, alpha, beta * cx + (1 - alpha) * cy + dy,
        });

        var output = new Mat();
        Cv2.WarpAffine(
            mask, output, matrix, mask.Size(),
            InterpolationFlags.Nearest, BorderTypes.Constant, Scalar.All(0));
        matrix.Dispose();
        return output;
    }
}
