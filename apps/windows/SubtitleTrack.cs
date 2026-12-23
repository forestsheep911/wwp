using System.IO;
using System.Text;
using System.Text.RegularExpressions;

namespace WWP;

internal enum CaptionSource { Off, Embedded, External }

internal readonly record struct CaptionStep(CaptionSource Source, int Index = -1)
{
    public static CaptionStep Next(IReadOnlyList<Mp4Captions.Track> tracks, Mp4Captions.Track? selected,
        bool visible, bool external)
    {
        if (visible && selected == null) return new(CaptionSource.Off);
        int next = 0;
        if (visible)
        {
            while (next < tracks.Count && tracks[next] != selected) next++;
            next++;
        }
        if (next < tracks.Count) return new(CaptionSource.Embedded, next);
        return new(external ? CaptionSource.External : CaptionSource.Off);
    }

    public static int Shift(int offset, int steps) =>
        (int)Math.Clamp(offset + 500L * steps, -3600000L, 3600000L);
}

internal sealed class SubtitleTrack
{
    private sealed record Cue(long Start, long End, string Text)
    {
        public long LatestEnd { get; set; }
    }
    private readonly List<Cue> cues = [];
    private static readonly Regex Stamp = new(@"^(?:(\d+):)?([0-5]\d):([0-5]\d)[.,](\d{3})$", RegexOptions.NonBacktracking);
    private static readonly Regex Tags = new("<[^>\\n]+>", RegexOptions.NonBacktracking);

    public static string? Adjacent(string movie) =>
        new[] { ".srt", ".vtt" }.Select(extension => Path.ChangeExtension(movie, extension)).FirstOrDefault(File.Exists);

    private static long? Time(string raw)
    {
        var match = Stamp.Match(raw);
        if (!match.Success) return null;
        var hours = 0;
        if (match.Groups[1].Success && !int.TryParse(match.Groups[1].Value, out hours)) return null;
        return ((hours * 60L + int.Parse(match.Groups[2].Value)) * 60 + int.Parse(match.Groups[3].Value)) * 1000
            + int.Parse(match.Groups[4].Value);
    }

    public static SubtitleTrack Load(string path)
    {
        using var input = File.OpenRead(path);
        if (input.Length > 8 * 1024 * 1024) throw new InvalidDataException("字幕文件超过 8 MB。");
        using var reader = new StreamReader(input, new UTF8Encoding(false, true), detectEncodingFromByteOrderMarks: true);
        var track = new SubtitleTrack();
        var block = new List<string>();
        while (reader.ReadLine() is string line)
        {
            if (!string.IsNullOrWhiteSpace(line)) { block.Add(line.Trim()); continue; }
            track.AddBlock(block);
            block.Clear();
        }
        track.AddBlock(block);
        if (track.cues.Count == 0) throw new InvalidDataException("没有可用的字幕时间轴。");
        var ordered = track.cues.OrderBy(cue => cue.Start).ToList();
        track.cues.Clear();
        long end = 0;
        foreach (var cue in ordered)
        {
            cue.LatestEnd = end = Math.Max(end, cue.End);
            track.cues.Add(cue);
        }
        return track;
    }

    private void AddBlock(List<string> block)
    {
        if (block.Count < 2 || block[0] == "NOTE" || block[0].StartsWith("NOTE ")) return;
        var index = block[0].Contains("-->") ? 0 : 1;
        var parts = block[index].Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 3 || parts[1] != "-->" || Time(parts[0]) is not long start ||
            Time(parts[2]) is not long end || start >= end) return;
        var text = Tags.Replace(string.Join("\n", block.Skip(index + 1)), "")
            .Replace("&lt;", "<").Replace("&gt;", ">").Replace("&amp;", "&");
        if (!string.IsNullOrWhiteSpace(text)) cues.Add(new Cue(start, end, text));
    }

    public string TextAt(TimeSpan position, int delayMs)
    {
        long time = position.Ticks / TimeSpan.TicksPerMillisecond - delayMs;
        int low = 0, high = cues.Count;
        while (low < high)
        {
            int mid = low + (high - low) / 2;
            if (cues[mid].Start <= time) low = mid + 1; else high = mid;
        }
        var lines = new Stack<string>();
        while (low > 0 && cues[low - 1].LatestEnd > time)
        {
            var cue = cues[--low];
            if (cue.End > time) lines.Push(cue.Text);
        }
        return string.Join("\n", lines);
    }
}

public sealed record CaptionPreference(string? Language, int Ordinal, int Count)
{
    internal static CaptionPreference Off => new(null, 0, 0);

    internal static CaptionPreference For(Mp4Captions movie, Mp4Captions.Track track)
    {
        var group = movie.Tracks.Where(t => t.Language == track.Language).ToList();
        return new(track.Language, group.IndexOf(track), group.Count);
    }

    internal Mp4Captions.Track? Match(Mp4Captions movie)
    {
        var group = movie.Tracks.Where(t => t.Language == Language).ToList();
        return group.Count == Count && Ordinal >= 0 && Ordinal < Count ? group[Ordinal] : null;
    }
}
