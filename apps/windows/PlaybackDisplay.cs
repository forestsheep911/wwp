using System.Runtime.InteropServices;

namespace WWP;

internal sealed class PlaybackDisplay
{
    private double? previous;
    private long nextPulse;

    internal bool ShouldRefresh(long now, bool playing, double position)
    {
        if (!playing || !double.IsFinite(position))
        {
            previous = null;
            nextPulse = 0;
            return false;
        }

        var last = previous;
        previous = position;
        if (last is null || position <= last || now < nextPulse) return false;
        nextPulse = now + 5000;
        return true;
    }

    public void Update(long now, bool playing, double position)
    {
        // A single pulse resets the display timer without holding a thread-wide power request.
        const uint DisplayRequired = 0x00000002;
        if (ShouldRefresh(now, playing, position) && OperatingSystem.IsWindows())
            SetThreadExecutionState(DisplayRequired);
    }

    [DllImport("kernel32.dll")]
    private static extern uint SetThreadExecutionState(uint flags);
}
