using OpenCvSharp;
using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// SCRATCH (Phase 6D Step 4): ASCII-art the canvas masks of G03 A vs B
/// (2x) to see WHERE the upscale fragments the signature.
public class Step4ArtProbeTests
{
    [Fact]
    public void Art()
    {
        FixturePair g03 = Fixtures.Single("G03");
        var sb = new System.Text.StringBuilder();

        foreach ((string label, byte[] bytes) in new[] { ("A orig", g03.A), ("B 2x  ", g03.B) })
        {
            using DecodedImage decoded = ImageLoader.Load(bytes);
            using NormalizedSignature n = new SignatureNormalizer().Normalize(decoded);
            sb.AppendLine(
                $"{label}: src comp={n.ComponentCount} " +
                $"canvas comp={Cv2.ConnectedComponents(n.Canvas, new Mat()) - 1}");

            // Downsample canvas (720x360) to 180x45 chars by block max.
            Mat m = n.Canvas;
            for (int by = 0; by < 45; by++)
            {
                for (int bx = 0; bx < 180; bx++)
                {
                    int x0 = bx * 4, y0 = by * 8;
                    bool ink = false;
                    for (int y = y0; y < y0 + 8 && !ink; y++)
                    {
                        for (int x = x0; x < x0 + 4; x++)
                        {
                            if (m.At<byte>(y, x) != 0)
                            {
                                ink = true;
                                break;
                            }
                        }
                    }

                    sb.Append(ink ? '#' : '.');
                }

                sb.AppendLine();
            }

            sb.AppendLine();
        }

        throw new Xunit.Sdk.XunitException(sb.ToString());
    }
}
