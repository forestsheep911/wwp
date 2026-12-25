namespace WWP;

internal sealed class PlaybackWait(long now)
{
    private long since = now;
    private double? previous, beforeSeek;
    private bool started, paused, seeking;
    public string TimeoutMessage => seeking ? "定位播放进度超时，请检查网络连接。"
        : started ? "影片缓冲超时，请检查网络连接。" : "影片载入超时，请检查网络连接。";

    public bool TimedOut { get; private set; }
    public double? Position { get; private set; }

    // MediaOpened can precede completion of the initial seek. Keep its target
    // while the decoder reports zero. Explicit user seeks start a new wait.
    public void Seek(double target, long? requestedAt = null)
    {
        beforeSeek = Position;
        Position = previous = target;
        seeking = target > 0 || requestedAt.HasValue;
        if (requestedAt.HasValue) since = requestedAt.Value;
        TimedOut = false;
    }

    // Some sources stop advancing without setting MediaElement.IsBuffering.
    public string? Update(long timestamp, bool playing, double? position, bool buffering)
    {
        TimedOut = false;
        if (position.HasValue)
        {
            // The decoder can still report the pre-seek timestamp, even with
            // IsBuffering false. Keep the requested position until playback advances.
            bool stale = seeking && (buffering || position < Position || position == beforeSeek || !playing);
            if (stale || (buffering && position >= Position) || (position == 0 && Position > 0))
                position = Position ?? position;
            else Position = position;
        }
        bool advanced = position > previous && !buffering;
        bool reset = paused || position < previous;
        paused = !playing;
        previous = position;
        if (!playing || advanced || reset)
        {
            if (playing && advanced)
            {
                started = true;
                seeking = false;
            }
            since = timestamp;
            return null;
        }
        TimedOut = timestamp - since >= 30000;
        return (timestamp - since) switch
        {
            < 1000 => null,
            >= 8000 when seeking => $"正在定位播放进度，已等 {(timestamp - since) / 1000} 秒",
            >= 8000 => $"缓冲较慢，已等 {(timestamp - since) / 1000} 秒",
            _ when seeking => "正在定位播放进度…",
            _ => started ? "正在缓冲…" : "正在载入影片…"
        };
    }
}
