using System.Collections.Concurrent;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Data;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Panel;

/// <summary>Symbols of programs, and the colour each one is recognised by.</summary>
public static class AppIcons
{
    public sealed record AppIcon(ImageSource? Image, Color Tint);

    private static readonly Color Lavender = Color.FromRgb(0x83, 0x7C, 0xF0);
    private static readonly ConcurrentDictionary<string, AppIcon> Known = new(StringComparer.OrdinalIgnoreCase);

    public static AppIcon Of(string path) => Known.GetOrAdd(path, static path =>
    {
        var image = Load(path);
        return new(image, image is null ? Lavender : TintOf(image));
    });

    private static BitmapSource? Load(string path)
    {
        var type = typeof(Win32.IShellItemImageFactory).GUID;
        if (Win32.SHCreateItemFromParsingName(path, 0, ref type, out var item) != 0 || item is null) return null;
        try
        {
            // Only the symbol, never a preview of the content.
            if (((Win32.IShellItemImageFactory)item).GetImage(new() { Width = 64, Height = 64 }, 4, out var bitmap) != 0) return null;
            try
            {
                var image = Imaging.CreateBitmapSourceFromHBitmap(bitmap, 0, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
                image.Freeze();
                return image;
            }
            finally { Win32.DeleteObject(bitmap); }
        }
        catch (COMException) { return null; }
        finally { Marshal.ReleaseComObject(item); }
    }

    /// <summary>The average of the colourful parts. Grey symbols get the app's own colour.</summary>
    private static Color TintOf(BitmapSource image)
    {
        var plain = new FormatConvertedBitmap(image, PixelFormats.Bgra32, null, 0);
        var pixels = new byte[plain.PixelWidth * plain.PixelHeight * 4];
        plain.CopyPixels(pixels, plain.PixelWidth * 4, 0);
        double red = 0, green = 0, blue = 0, weight = 0;
        for (var i = 0; i < pixels.Length; i += 4)
        {
            double b = pixels[i], g = pixels[i + 1], r = pixels[i + 2];
            var strength = (Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b))) / 255 * pixels[i + 3] / 255;
            if (strength < 0.25) continue;
            strength *= strength;
            (red, green, blue, weight) = (red + r * strength, green + g * strength, blue + b * strength, weight + strength);
        }
        return weight < 20 ? Lavender : Color.FromRgb((byte)(red / weight), (byte)(green / weight), (byte)(blue / weight));
    }
}

/// <summary>From a program's path to its symbol.</summary>
public sealed class AppIconConverter : IValueConverter
{
    public object? Convert(object? value, Type type, object? parameter, CultureInfo culture) => value is string path ? AppIcons.Of(path).Image : null;
    public object ConvertBack(object? value, Type type, object? parameter, CultureInfo culture) => throw new NotSupportedException();
}
