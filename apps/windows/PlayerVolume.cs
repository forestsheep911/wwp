namespace WWP;

// Volume belongs to the current app session, never the Windows mixer.
internal sealed record PlayerVolume(int Level = 50, bool Muted = false)
{
    public PlayerVolume Toggle() => this with { Muted = !Muted };
    public PlayerVolume Adjust(int delta)
    {
        var level = Math.Clamp(Level + delta, 0, 100);
        return level == 0 ? this with { Muted = true } : new(level, Muted && delta < 0);
    }
    public string Label => Muted ? "已静音" : $"音量 {Level}%";
}
