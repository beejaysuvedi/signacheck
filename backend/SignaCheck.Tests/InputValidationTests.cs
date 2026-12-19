using SignaCheck.Api.Imaging;
using SignaCheck.Api.Pipeline;

namespace SignaCheck.Tests;

/// Step 7 — input validation: the API must answer with the same error
/// codes the Flutter engine uses (`empty`, `unreadable`,
/// `unsupported_format`, `oversized`, `blank`) instead of a stack trace.
/// </summary>
public class InputValidationTests
{
    private static byte[] WhitePng(int width = 400, int height = 200)
    {
        using var mat = new OpenCvSharp.Mat(
            height, width, OpenCvSharp.MatType.CV_8UC1,
            OpenCvSharp.Scalar.White);
        OpenCvSharp.Cv2.ImEncode(".png", mat, out byte[] bytes);
        return bytes;
    }

    private static ImageLoadException Catch(Action action)
    {
        try
        {
            action();
        }
        catch (ImageLoadException ex)
        {
            return ex;
        }

        throw new Xunit.Sdk.XunitException("Expected an ImageLoadException.");
    }

    [Fact]
    public void Empty_input_is_rejected()
    {
        ImageLoadException ex = Catch(() => ImageLoader.Load([]));
        Assert.Equal("empty", ex.Code);
    }

    [Fact]
    public void Non_image_bytes_are_rejected()
    {
        byte[] text = "definitely not an image, just some text"u8.ToArray();
        ImageLoadException ex = Catch(() => ImageLoader.Load(text));
        Assert.Equal("unsupported_format", ex.Code);
    }

    [Fact]
    public void Corrupt_png_is_rejected()
    {
        // Correct magic bytes, broken payload: the header guard passes
        // but the decoder must refuse it.
        byte[] png = WhitePng();
        for (int i = 30; i < png.Length; i++)
        {
            png[i] ^= 0xA5;
        }

        ImageLoadException ex = Catch(() => ImageLoader.Load(png));
        Assert.Equal("unreadable", ex.Code);
    }

    [Fact]
    public void Oversized_header_is_rejected_before_decoding()
    {
        // A hand-built PNG header claiming 20000x20000 — far beyond the
        // 16384 px limit. The guard must fire on the header alone, so no
        // pixel data is needed (and none is provided).
        byte[] header =
        [
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // signature
            0x00, 0x00, 0x00, 0x0D,                         // chunk length
            0x49, 0x48, 0x44, 0x52,                         // "IHDR"
            0x00, 0x00, 0x4E, 0x20,                         // width  20000
            0x00, 0x00, 0x4E, 0x20,                         // height 20000
            0x08, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00,                               // CRC (unchecked)
        ];

        ImageLoadException ex = Catch(() => ImageLoader.Load(header));
        Assert.Equal("oversized", ex.Code);
    }

    [Fact]
    public void Blank_page_is_rejected_by_the_normaliser()
    {
        byte[] white = WhitePng();
        using DecodedImage decoded = ImageLoader.Load(white);
        var normalizer = new SignatureNormalizer();
        ImageLoadException ex = Catch(() => normalizer.Normalize(decoded));
        Assert.Equal("blank", ex.Code);
    }

    [Fact]
    public void Real_still_passes()
    {
        FixturePair genuine = Fixtures.All.First(p => p.Genuine);
        using DecodedImage decoded = ImageLoader.Load(genuine.A);
        var normalizer = new SignatureNormalizer();
        using NormalizedSignature signature = normalizer.Normalize(decoded);
        Assert.True(signature.Quality.InkHeight > 0);
    }
}
