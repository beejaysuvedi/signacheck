using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;
using OpenCvSharp;
using Xunit.Abstractions;

namespace SignaCheck.Tests;

public class SkeletonProbeTests
{
    private readonly ITestOutputHelper _output;

    public SkeletonProbeTests(ITestOutputHelper output) => _output = output;

    [Fact]
    public void Probe_skeleton_and_distance()
    {
        FixturePair pair = Fixtures.Single("D03");
        var normalizer = new SignatureNormalizer();

        using DecodedImage a = ImageLoader.Load(pair.A);
        using NormalizedSignature na = normalizer.Normalize(a);

        _output.WriteLine($"canvas size {na.Canvas.Rows}x{na.Canvas.Cols} type {na.Canvas.Type()}");
        _output.WriteLine($"canvas nonzero {Cv2.CountNonZero(na.Canvas)}");
        _output.WriteLine($"skeleton size {na.Skeleton.Rows}x{na.Skeleton.Cols} type {na.Skeleton.Type()}");
        _output.WriteLine($"skeleton nonzero {Cv2.CountNonZero(na.Skeleton)}");

        na.Skeleton.GetArray(out byte[] sk);
        var histogram = new Dictionary<byte, int>();
        foreach (byte v in sk)
        {
            histogram[v] = histogram.TryGetValue(v, out int c) ? c + 1 : 1;
        }

        _output.WriteLine("skeleton value histogram: " +
            string.Join(", ", histogram.OrderByDescending(kv => kv.Value).Take(6)
                .Select(kv => $"{kv.Key}:{kv.Value}")));

        using Mat dt = new Mat();
        Cv2.DistanceTransform(na.Skeleton, dt, DistanceTypes.L2, DistanceTransformMasks.Mask3);
        dt.GetArray(out float[] distances);
        double max = distances.Max();
        double avg = distances.Average();
        _output.WriteLine($"dt max {max:F3} avg {avg:F3}");

        // Second fixture to compare skeletons against each other.
        using DecodedImage b = ImageLoader.Load(Fixtures.Single("D03").B);
        using NormalizedSignature nb = normalizer.Normalize(b);
        _output.WriteLine($"D03 b skeleton nonzero {Cv2.CountNonZero(nb.Skeleton)}");

        // Manual chamfer at identity.
        using Mat dtB = new Mat();
        Cv2.DistanceTransform(nb.Skeleton, dtB, DistanceTypes.L2, DistanceTransformMasks.Mask3);
        dtB.GetArray(out float[] dtb);
        double sum = 0;
        int count = 0;
        for (int i = 0; i < sk.Length; i++)
        {
            if (sk[i] != 0)
            {
                sum += dtb[i];
                count++;
            }
        }

        _output.WriteLine($"manual chamfer A->B at identity: {sum / Math.Max(1, count):F3} over {count} points");
    }
}
