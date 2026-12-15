#if USE_SKIA
using SkiaSharp;

namespace GZCTF.Utils;

internal enum ImageEncoding { Webp, KeepGif }

internal static class SkiaImageEncoder
{
    // Bound the decoded size as well as the uploaded file size checked by BlobRepository.
    private const long MaxPixels = 40_000_000;

    internal static ImageEncoding EncodeWebp(Stream input, Stream output, int width, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        using var data = SKData.Create(input);
        using var codec = SKCodec.Create(data) ?? throw new InvalidDataException();
        var info = codec.Info;
        if (info.Width <= 0 || info.Height <= 0 || (long)info.Width * info.Height > MaxPixels)
            throw new InvalidDataException();

        using var bitmap = SKBitmap.Decode(codec) ?? throw new InvalidDataException();
        if (codec.EncodedFormat == SKEncodedImageFormat.Gif)
        {
            input.Position = 0;
            return ImageEncoding.KeepGif;
        }

        token.ThrowIfCancellationRequested();
        using var image = SKImage.FromBitmap(bitmap);
        if (width <= 0)
            width = info.Width;
        var height = Math.Max(1, (int)Math.Round((double)width * info.Height / info.Width));
        if ((long)width * height > MaxPixels)
            throw new InvalidDataException();

        using var surface = SKSurface.Create(new SKImageInfo(width, height)) ?? throw new InvalidDataException();
        surface.Canvas.Clear(SKColors.Transparent);
        surface.Canvas.DrawImage(image, SKRect.Create(width, height), new SKSamplingOptions(SKFilterMode.Linear));
        using var resized = surface.Snapshot();
        using var encoded = resized.Encode(SKEncodedImageFormat.Webp, 75) ?? throw new InvalidDataException();
        encoded.SaveTo(output);
        return ImageEncoding.Webp;
    }
}
#endif
