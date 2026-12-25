using System.Net;
using System.Net.Http;
using System.Text.Json;

namespace WWP;

internal enum WatchMark { WantToWatch, Watching, Watched }

internal static class WatchLabels
{
    public static string Label(this WatchMark mark) => mark switch
    {
        WatchMark.WantToWatch => "想看",
        WatchMark.Watching => "在看",
        WatchMark.Watched => "看过",
        _ => throw new ArgumentOutOfRangeException(nameof(mark))
    };
}

internal sealed record ShelfEntry(string AssetKey, CatalogFilm Result, DateTimeOffset? WantToWatchAt,
    DateTimeOffset? WatchingAt, DateTimeOffset? WatchedAt, DateTimeOffset? FavoriteAt)
{
    public WatchMark Mark => WatchedAt != null ? WatchMark.Watched :
        WatchingAt != null ? WatchMark.Watching : WatchMark.WantToWatch;
    public string Status => Mark.Label();
    public DateTimeOffset? Date => WatchedAt ?? WatchingAt ?? WantToWatchAt ?? FavoriteAt;
}

internal sealed record MemberShelf(string Revision, ShelfEntry[] Entries)
{
    public WatchMark? MarkFor(CatalogFilm film) => Entries.FirstOrDefault(x => x.AssetKey == film.AssetKey)?.Mark;

    public ShelfEntry[] Filter(string search, WatchMark? filter)
    {
        var term = search.Trim();
        return Entries.Where(x => (filter == null || x.Mark == filter) &&
            x.Result.Name.Contains(term, StringComparison.OrdinalIgnoreCase)).OrderByDescending(x => x.Date).ToArray();
    }

    public static bool IsSeries(CatalogFilm film) =>
        (film.Metadata?.Work?.Kind ?? film.Metadata?.Kind) is "series" or "season" or "episode" ||
        (film.Metadata?.Type is string type && new[] { "tv", "series", "season", "电视", "剧集", "影集" }
            .Any(token => type.Contains(token, StringComparison.OrdinalIgnoreCase)));
}

internal sealed partial class CatalogClient
{
    public bool CanUseShelf { get; private set; }
    public MemberShelf? Shelf { get; private set; }

    private async Task ReadShelf(string path, object? body = null)
    {
        if (!CanUseShelf || csrf == null) throw new InvalidOperationException();
        var result = await Request<MemberShelf>(path, body);
        if (string.IsNullOrEmpty(result.Revision) || result.Entries == null ||
            result.Entries.Any(x => x?.Result == null || string.IsNullOrEmpty(x.AssetKey) ||
                x.Result.AssetKey != x.AssetKey || string.IsNullOrEmpty(x.Result.Name))) throw new JsonException();
        foreach (var entry in result.Entries) ObserveArea(entry.Result);
        Shelf = result;
    }

    public async Task<CatalogFilm?> GetShelfDetail(CatalogFilm film)
    {
        try { return await GetDetail(film); }
        catch (HttpRequestException e) when (e.StatusCode == HttpStatusCode.NotFound) { return null; }
    }

    public Task RefreshShelf() => ReadShelf("member/collection");

    public async Task<bool> TryMark(CatalogFilm film, WatchMark mark)
    {
        var previous = Shelf ?? throw new InvalidOperationException();
        var current = previous.MarkFor(film);
        if (mark == WatchMark.Watching && current != mark && !MemberShelf.IsSeries(film))
            throw new ArgumentException(nameof(mark));
        var change = new {
            assetKey = film.AssetKey, mark = JsonNamingPolicy.CamelCase.ConvertName(mark.ToString()),
            active = current != mark, revision = previous.Revision
        };
        // A lost response may still have committed. Require another read before the next write.
        Shelf = null;
        try
        {
            await ReadShelf("member/collection/mark", change);
            return true;
        }
        catch (HttpRequestException e) when (e.StatusCode == HttpStatusCode.Conflict)
        {
            await RefreshShelf();
            return false;
        }
    }
}
