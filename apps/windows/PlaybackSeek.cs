namespace WWP;

internal static class PlaybackSeek
{
    // A paused seek to the exact duration can raise MediaEnded.
    public static double Limit(double target, double duration, bool playing) =>
        playing ? target : Math.Min(target, Math.Max(0, duration - .1));

    public static double? ParseTime(string text, double duration)
    {
        if (!double.IsFinite(duration) || duration <= 0) return null;
        var fields = text.Trim().Replace('：', ':').Split(':');
        if (fields.Length > 3) return null;
        double total = 0;
        for (int i = 0; i < fields.Length; i++)
        {
            var field = fields[i];
            if (field.Length == 0 || !field.All(char.IsAsciiDigit) || !long.TryParse(field, out var value)
                || (i > 0 && (field.Length > 2 || value >= 60))) return null;
            total = total * 60 + value;
        }
        return total < duration && total < TimeSpan.MaxValue.TotalSeconds ? total : null;
    }

    public static double? Target(double duration, double position, int? tenth, int delta)
    {
        if (!double.IsFinite(duration) || duration <= 0) return null;
        if (tenth is int digit) return digit is >= 0 and <= 9 ? duration * digit / 10 : null;
        return double.IsFinite(position) ? Math.Clamp(position + delta, 0, duration) : null;
    }
}
