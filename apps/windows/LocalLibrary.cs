using System.Diagnostics;
using System.Globalization;
using System.IO;

namespace WWP;

public sealed record Film(string Name, string File, string Cover, bool Sample)
{
    public string Key => Sample ? "sample:" + Name : File;
    public string FolderName => Sample ? "" : Path.GetFileName(Path.GetDirectoryName(File)) ?? "";
    public bool Matches(string[] terms)
    {
        if (terms.Length == 0) return true;
        var parent = Sample ? null : Path.GetDirectoryName(File);
        var series = parent == null ? "" : Path.GetFileName(Path.GetDirectoryName(parent));
        var text = Sample ? Name : $"{series} {FolderName} {Name} {Path.GetExtension(File)}";
        return terms.All(term => text.Contains(term, StringComparison.CurrentCultureIgnoreCase));
    }
}

public sealed record LibraryState
{
    public List<string> Files { get; set; } = [];
    public HashSet<string> Stars { get; set; } = [];
    public Dictionary<string, double> Positions { get; set; } = [];
    public Dictionary<string, long> LastPlayed { get; set; } = [];

    public Dictionary<string, CaptionPreference> Subtitles { get; set; } = [];
    public Dictionary<string, SortedSet<int>> Bookmarks { get; set; } = [];

    internal static LibraryState Read(string json)
    {
        var state = System.Text.Json.JsonSerializer.Deserialize<LibraryState>(json);
        if (state?.Files == null || state.Stars == null || state.Positions == null || state.LastPlayed == null
            || state.Subtitles == null || state.Bookmarks == null || state.Bookmarks.Values.Any(times => times == null || times.Min < 0))
            throw new System.Text.Json.JsonException();
        return state;
    }

    internal IReadOnlyCollection<int> Marks(Film film) =>
        Bookmarks.TryGetValue(film.Key, out var times) ? times : Array.Empty<int>();

    internal List<Film> Visible(IEnumerable<Film> films, string filter, string[] terms) =>
        films.Where(f => filter switch
        {
            "resume" => Positions.GetValueOrDefault(f.Key) > 0,
            "stars" => Stars.Contains(f.Key),
            "bookmarks" => Marks(f).Count > 0,
            _ => true
        }).Where(f => f.Matches(terms))
          .OrderByDescending(f => LastPlayed.GetValueOrDefault(f.Key)).ToList();

    internal static int? BookmarkSecond(double position, double duration) =>
        double.IsFinite(duration) && duration > 0 && position >= 0 && position < duration && position <= int.MaxValue
            ? (int)position : null;

    // Copy only the changed set so a failed disk write leaves the active library intact.
    internal LibraryState? EditBookmark(Film film, int second, bool add)
    {
        if (second < 0) return null;
        var times = new SortedSet<int>(Marks(film));
        if (!(add ? times.Add(second) : times.Remove(second))) return null;
        var updated = this with { Bookmarks = new(Bookmarks) };
        if (times.Count == 0) updated.Bookmarks.Remove(film.Key);
        else updated.Bookmarks[film.Key] = times;
        return updated;
    }

    internal int? AdjacentBookmark(Film film, double position, double duration, bool forward)
    {
        if (BookmarkSecond(position, duration) is not int second) return null;
        var times = Marks(film);
        foreach (int mark in forward ? times : times.Reverse())
            if (mark < duration && (forward ? mark > second : mark < second)) return mark;
        return null;
    }

    internal LibraryState? WithoutProgress(Film film)
    {
        if (Positions.GetValueOrDefault(film.Key) <= 0) return null;
        var updated = Copy();
        updated.Positions.Remove(film.Key);
        updated.LastPlayed.Remove(film.Key);
        return updated;
    }

    internal LibraryState? WithoutFilm(Film film)
    {
        if (film.Sample || !Files.Contains(film.File)) return null;
        var updated = Copy();
        updated.Files.Remove(film.File);
        updated.Stars.Remove(film.Key);
        updated.Positions.Remove(film.Key);
        updated.LastPlayed.Remove(film.Key);
        updated.Bookmarks.Remove(film.Key);
        updated.Subtitles.Remove(film.Key);
        return updated;
    }

    private LibraryState Copy() => new()
    {
        Files = [.. Files], Stars = [.. Stars], Positions = new(Positions), LastPlayed = new(LastPlayed),
        Bookmarks = new(Bookmarks), Subtitles = new(Subtitles)
    };

    internal LibraryState? Relink(string oldPath, string newPath, double duration)
    {
        int index = Files.IndexOf(oldPath);
        if (index < 0 || !double.IsFinite(duration) || duration <= 0) return null;
        if (Files.Where((_, i) => i != index).Contains(newPath, StringComparer.OrdinalIgnoreCase)) return null;
        var position = Positions.GetValueOrDefault(oldPath);
        if (position > 0 && position >= duration - .5) return null;
        if (Bookmarks.TryGetValue(oldPath, out var marks) && marks.Count > 0 && marks.Max >= duration) return null;
        var updated = Copy();
        if (updated.Bookmarks.Remove(oldPath, out var times)) updated.Bookmarks[newPath] = times;
        if (updated.Subtitles.Remove(oldPath, out var preference)) updated.Subtitles[newPath] = preference;
        updated.Files[index] = newPath;
        if (updated.Stars.Remove(oldPath)) updated.Stars.Add(newPath);
        if (updated.Positions.Remove(oldPath, out var seconds)) updated.Positions[newPath] = seconds;
        if (updated.LastPlayed.Remove(oldPath, out var stamp)) updated.LastPlayed[newPath] = stamp;
        return updated;
    }

    // Keep the original path spelling since favorites and resume points use exact keys.
    internal int Merge(IEnumerable<string> paths)
    {
        var known = new HashSet<string>(Files, StringComparer.OrdinalIgnoreCase);
        var batch = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var ordered = new List<string>();
        int added = 0;
        foreach (var path in paths)
        {
            if (!batch.Add(path)) continue;
            if (known.TryGetValue(path, out var saved)) ordered.Add(saved);
            else { ordered.Add(path); added++; }
        }
        if (added == 0) return 0;
        // Reimporting a season with new episodes keeps the full season in scan order.
        ordered.AddRange(Files.Where(path => !batch.Contains(path)));
        Files = ordered;
        return added;
    }
}

internal sealed class LocalScan
{
    private static readonly HashSet<string> Formats = new(StringComparer.OrdinalIgnoreCase)
        { ".mp4", ".m4v", ".mov", ".wmv", ".mkv", ".avi" };
    public List<string> Files { get; } = [];
    public int Failed { get; private set; }
    public List<string> Examples { get; } = [];

    public static LocalScan Read(IEnumerable<string> roots, CancellationToken token, IProgress<int>? progress = null)
    {
        var result = new LocalScan();
        var visited = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var pending = new Stack<string>(roots.Reverse());
        var order = CultureInfo.CurrentCulture.CompareInfo;
        var timer = Stopwatch.StartNew();
        while (pending.TryPop(out var input))
        {
            token.ThrowIfCancellationRequested();
            if (timer.ElapsedMilliseconds >= 200)
            {
                progress?.Report(result.Files.Count);
                timer.Restart();
            }
            try
            {
                var path = Path.TrimEndingDirectorySeparator(Path.GetFullPath(input));
                if (!visited.Add(path)) continue;
                var attributes = File.GetAttributes(path);
                if ((attributes & (FileAttributes.Hidden | FileAttributes.System | FileAttributes.ReparsePoint)) != 0
                    || Path.GetFileName(path).StartsWith('.')) continue;
                if (!attributes.HasFlag(FileAttributes.Directory))
                {
                    if (Formats.Contains(Path.GetExtension(path)))
                    {
                        result.Files.Add(path);
                        if (result.Files.Count == 1) progress?.Report(1);
                    }
                    continue;
                }
                var entries = new List<string>();
                foreach (var entry in Directory.EnumerateFileSystemEntries(path))
                {
                    token.ThrowIfCancellationRequested();
                    entries.Add(entry);
                }
                // Push in reverse natural order so episode 2 is visited before episode 10.
                entries.Sort((a, b) => order.Compare(b, a, CompareOptions.NumericOrdering | CompareOptions.IgnoreCase));
                foreach (var entry in entries) pending.Push(entry);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
            {
                result.Failed++;
                if (result.Examples.Count < 5) result.Examples.Add(Path.GetFileName(input));
            }
        }
        token.ThrowIfCancellationRequested();
        return result;
    }
}
