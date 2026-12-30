namespace PersonalOS.Companion.Core;

/// <summary>Physical pixels on the virtual desktop. Left of the main monitor X is negative.</summary>
public readonly record struct PixelRect(int X, int Y, int Width, int Height)
{
    public int Right => X + Width;
    public int Bottom => Y + Height;
    public int CenterX => X + Width / 2;
    public int CenterY => Y + Height / 2;
    public bool IsEmpty => Width <= 0 || Height <= 0;

    public static PixelRect FromEdges(int left, int top, int right, int bottom) => new(left, top, right - left, bottom - top);

    public long Overlap(PixelRect other)
    {
        long width = Math.Min(Right, other.Right) - Math.Max(X, other.X);
        long height = Math.Min(Bottom, other.Bottom) - Math.Max(Y, other.Y);
        return width > 0 && height > 0 ? width * height : 0;
    }

    /// <summary>The largest difference of any edge.</summary>
    public int Distance(PixelRect other) => Math.Max(
        Math.Max(Math.Abs(X - other.X), Math.Abs(Y - other.Y)),
        Math.Max(Math.Abs(Right - other.Right), Math.Abs(Bottom - other.Bottom)));

    /// <summary>Moved, and only if it has to be made smaller, so that nothing stands outside.</summary>
    public PixelRect Inside(PixelRect area)
    {
        var width = Math.Min(Width, area.Width);
        var height = Math.Min(Height, area.Height);
        return new(Math.Clamp(X, area.X, area.Right - width), Math.Clamp(Y, area.Y, area.Bottom - height), width, height);
    }
}

/// <summary>Position and size as fractions of a monitor's work area.</summary>
public readonly record struct RelativeRect(double X, double Y, double Width, double Height)
{
    public static readonly RelativeRect Full = new(0, 0, 1, 1);

    public static RelativeRect Of(PixelRect rect, PixelRect area)
    {
        if (area.IsEmpty) return Full;
        var inside = rect.Inside(area);
        return new(
            (double)(inside.X - area.X) / area.Width, (double)(inside.Y - area.Y) / area.Height,
            (double)inside.Width / area.Width, (double)inside.Height / area.Height);
    }

    /// <summary>Edges are rounded, not sizes. Windows that touched still touch.</summary>
    public PixelRect In(PixelRect area) => PixelRect.FromEdges(
        area.X + (int)Math.Round(X * area.Width), area.Y + (int)Math.Round(Y * area.Height),
        area.X + (int)Math.Round((X + Width) * area.Width), area.Y + (int)Math.Round((Y + Height) * area.Height)).Inside(area);
}
