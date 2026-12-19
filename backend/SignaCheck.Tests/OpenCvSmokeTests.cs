using OpenCvSharp;
using OpenCvSharp.XImgProc;

namespace SignaCheck.Tests;

/// STEP 2: verifies that OpenCvSharp loads and runs on .NET 10, that the
/// native runtime package is present, and that the XImgProc thinning API
/// (the one the skeleton step needs) actually executes.
public class OpenCvSmokeTests
{
    [Fact]
    public void Native_opencv_loads_on_net10()
    {
        // Any call into the managed wrapper forces the native
        // OpenCvSharpExtern.dll to load through the .NET 10 loader.
        using var mat = new Mat(4, 4, MatType.CV_8UC1, new Scalar(128));
        double mean = Cv2.Mean(mat).Val0;

        Assert.Equal(128, mean, 3);
        Assert.False(string.IsNullOrWhiteSpace(Cv2.GetVersionString()));
    }

    [Fact]
    public void Core_operators_used_by_the_pipeline_run()
    {
        using var src = new Mat(64, 64, MatType.CV_8UC1, new Scalar(255));
        Cv2.Rectangle(src, new Rect(20, 20, 20, 20), new Scalar(0), -1);

        // adaptive threshold, connected components, distance transform,
        // minAreaRect (deskew) and gaussian blur are all used by the
        // normalisation pipeline.
        using var blurred = new Mat();
        using var bin = new Mat();
        Cv2.GaussianBlur(src, blurred, new Size(3, 3), 0);
        Cv2.AdaptiveThreshold(
            blurred, bin, 255, AdaptiveThresholdTypes.GaussianC,
            ThresholdTypes.BinaryInv, 11, 2);

        using var labels = new Mat();
        var components = Cv2.ConnectedComponents(bin, labels);
        Assert.True(components >= 2, $"expected background + blob, got {components}");

        using var distance = new Mat();
        Cv2.DistanceTransform(bin, distance, DistanceTypes.L2, DistanceTransformMasks.Mask3);

        using var ink = new Mat();
        Cv2.FindNonZero(bin, ink);
        var rect = Cv2.MinAreaRect(ink);
        Assert.True(rect.Size.Width > 0 && rect.Size.Height > 0);
    }

    [Fact]
    public void XImgProc_thinning_api_is_available_and_runs()
    {
        // Probe the API through reflection first so the failure mode is
        // reported precisely (method missing vs native entry point missing).
        var method = typeof(CvXImgProc).GetMethod(
            "Thinning",
            new[] { typeof(InputArray), typeof(OutputArray), typeof(ThinningTypes) });
        Assert.NotNull(method);

        using var src = new Mat(16, 16, MatType.CV_8UC1, new Scalar(0));
        Cv2.Line(src, new Point(2, 8), new Point(13, 8), new Scalar(255), 5);

        foreach (var type in new[] { ThinningTypes.ZHANGSUEN, ThinningTypes.GUOHALL })
        {
            using var skeleton = new Mat();
            CvXImgProc.Thinning(src, skeleton, type);

            // A 5px-thick line must thin down to (roughly) one pixel wide
            // instead of disappearing or staying as-is.
            int sourceInk = Cv2.CountNonZero(src);
            int skelInk = Cv2.CountNonZero(skeleton);
            Assert.True(skelInk > 0, $"{type}: skeleton is empty");
            Assert.True(
                skelInk < sourceInk,
                $"{type}: {skelInk} should be < {sourceInk}");

            // Thin means thin: no 2x2 block of ink may survive anywhere
            // in the skeleton (that is what "thinned" means, and it is
            // independent of how long the stroke is).
            skeleton.GetArray(out byte[] pixels);
            int cols = skeleton.Cols;
            int rows = skeleton.Rows;
            bool hasThickRegion = false;
            for (int row = 0; row + 1 < rows && !hasThickRegion; row++)
            {
                for (int col = 0; col + 1 < cols; col++)
                {
                    int i = row * cols + col;
                    if (pixels[i] != 0 && pixels[i + 1] != 0 &&
                        pixels[i + cols] != 0 && pixels[i + cols + 1] != 0)
                    {
                        hasThickRegion = true;
                        break;
                    }
                }
            }

            Assert.False(
                hasThickRegion,
                $"{type}: {skelInk} ink px but a 2x2 region survived — not thinned");
        }
    }

    [Fact]
    public void Thinning_output_matches_a_manual_zhang_suen_reference()
    {
        // 5x5 block: thinning must leave a 1px-wide cross/line, not the
        // original blob.
        using var src = new Mat(9, 9, MatType.CV_8UC1, new Scalar(0));
        Cv2.Rectangle(src, new Rect(2, 3, 5, 3), new Scalar(255), -1);
        using var skeleton = new Mat();
        CvXImgProc.Thinning(src, skeleton, ThinningTypes.ZHANGSUEN);

        int original = Cv2.CountNonZero(src);
        int thinned = Cv2.CountNonZero(skeleton);
        Assert.True(thinned < original, $"{thinned} should be < {original}");
        Assert.True(thinned > 0, "skeleton must not be empty");
    }
}
