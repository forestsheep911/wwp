using System.Globalization;

namespace WWP;

internal sealed class PlaybackSpeed
{
    public static IReadOnlyList<double> Rates { get; } = Array.AsReadOnly<double>([.5, .75, 1, 1.25, 1.5, 1.75, 2]);
    public double Value { get; private set; } = 1;
    public static string Label(double rate) => rate.ToString("0.##", CultureInfo.InvariantCulture) + "×";

    public void Select(double rate)
    {
        if (Rates.Contains(rate)) Value = rate;
    }

    public void Step(int direction)
    {
        if (direction == 0) Value = 1;
        else if (direction < 0) Value = Rates.LastOrDefault(rate => rate < Value, Rates[0]);
        else Value = Rates.FirstOrDefault(rate => rate > Value, Rates[^1]);
    }
}
