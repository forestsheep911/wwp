using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Json;
using System.Text.Json;
using System.Globalization;
using System.Text.RegularExpressions;

namespace WWP;

internal sealed class RecentSearches
{
    private readonly List<string> terms = [];
    public IReadOnlyList<string> Terms => terms;
    public void Clear() => terms.Clear();
    public void Remember(string query)
    {
        var term = query.Trim();
        if (term.Length is 0 or > 120) return;
        terms.RemoveAll(t => string.Equals(t, term, StringComparison.OrdinalIgnoreCase));
        terms.Insert(0, term);
        if (terms.Count > 8) terms.RemoveAt(8);
    }
}

internal sealed record CatalogFilm(string AssetKey, string Title, string? PublicId = null,
    string? DurationLabel = null, string? Summary = null, FilmMetadata? Metadata = null, Episode[]? Variants = null)
{
    public string Name => Metadata?.Display?.Title ?? Metadata?.Work?.Display?.Title ?? Title;
    public string Info => string.Join("  ·  ", new[] { Metadata?.AccessGroups?.Contains("bl") == true ? "BL 短剧" : null, Metadata?.Display?.Year ?? Metadata?.Work?.Display?.Year ?? Metadata?.Year,
        DurationLabel, string.Join(" / ", Metadata?.Work?.Genres ?? Metadata?.Genres ?? []) }.Where(x => !string.IsNullOrWhiteSpace(x)));
    public string Description => Metadata?.Description ?? Summary ?? "";
    public int? Score => RatingSummary.Calculate(Metadata).Score;
    public string ScoreLabel => Score is int score ? $"综合 {score} / 100" : "";
    public string Credits
    {
        get
        {
            var profile = Metadata?.Work;
            var lines = new List<string>();
            var summary = RatingSummary.Calculate(Metadata);
            if (summary.Score is int score) lines.Add($"综合 {score} / 100");
            var ratings = summary.Sources;
            if (ratings is { Length: > 0 })
                lines.Add("★  " + string.Join("  ·  ", ratings.Take(4).Select(r => $"{r.Label} {r.Value}")));
            if (profile?.Countries is { Length: > 0 } countries) lines.Add("地区  " + string.Join(" / ", countries));
            var director = profile?.Display?.DirectorLine ?? Metadata?.Display?.DirectorLine ?? string.Join("、", Metadata?.Directors ?? []);
            var cast = profile?.Display?.CastLine ?? Metadata?.Display?.CastLine ?? string.Join("、", Metadata?.People ?? []);
            if (!string.IsNullOrWhiteSpace(director)) lines.Add("导演  " + director);
            if (!string.IsNullOrWhiteSpace(cast)) lines.Add("主演  " + cast);
            return string.Join(Environment.NewLine, lines);
        }
    }
    public string? Poster => (Metadata?.Posters ?? Metadata?.Work?.Media?.Posters) is { } items
        ? items.FirstOrDefault()?.Url : Metadata?.PosterUrl;
}
internal readonly record struct EpisodeCode(int? Season, int? Number, int Length)
{
    const string Digits = "零一二三四五六七八九";
    const string N = @"(?:[0-9]+|[零〇一二两兩三四五六七八九十百千]+)";
    static readonly Regex Prefix = new(
        $@"^(?:S\s*(?<s>[0-9]+)\s*(?:E\s*(?<e>[0-9]+))?|(?<s>[0-9]+)\s*x\s*(?<e>[0-9]+)|E(?:p(?:isode)?)?\.?\s*(?<e>[0-9]+)|(?:第\s*(?<s>{N})\s*季\s*)?(?:第\s*(?<e>{N})\s*[集话話])?)",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    static int? Read(string raw)
    {
        if (int.TryParse(raw, out var number)) return number;
        var text = raw.Replace('两','二').Replace('兩','二').Replace('〇','零');
        if (text == "零") return 0;
        int digit = 0, value = 0;
        foreach (char c in text)
        {
            int unit = c switch { '千' => 1000, '百' => 100, '十' => 10, _ => 0 };
            if (unit == 0) { digit = Digits.IndexOf(c); if (digit < 0) return null; continue; }
            value += Math.Max(1, digit) * unit;
            if (value > 9999) return null;
            digit = 0;
        }
        value += digit;
        if (value is < 1 or > 9999) return null;
        var canonical = "";
        bool zero = false;
        for (int power = 1000; power > 0; power /= 10)
        {
            int n = value / power % 10;
            if (n == 0) { zero = canonical.Length > 0; continue; }
            if (zero) canonical += "零";
            zero = false;
            if (power != 10 || n != 1 || canonical.Length > 0) canonical += Digits[n];
            canonical += power switch { 1000 => "千", 100 => "百", 10 => "十", _ => "" };
        }
        return canonical == text ? value : null;
    }

    public static EpisodeCode Parse(string text, bool query = false)
    {
        var match = Prefix.Match(text);
        if (match.Length == 0 || (!query && match.Length != text.Length)) return default;
        var s = match.Groups["s"];
        var e = match.Groups["e"];
        var season = Read(s.Value);
        var number = Read(e.Value);
        if ((s.Success && season == null) || ((!query || e.Success) && number is not > 0)) return default;
        return new(season, number, match.Length);
    }
}
internal sealed record Episode(string AssetKey, string Label, VersionMetadata? Metadata = null)
{
    public EpisodeCode Code => EpisodeCode.Parse(Label.Normalize(System.Text.NormalizationForm.FormKC).Trim());
    public int? First => Metadata?.EpisodeNumber is > 0 ? Metadata.EpisodeNumber : Code.Number;
    public int? Last => Metadata?.EpisodeEndNumber > First ? Metadata.EpisodeEndNumber : First;
    public string Quality => (Metadata?.Resolution ?? "").Trim().Normalize(System.Text.NormalizationForm.FormKC).ToUpperInvariant() switch
    {
        "4K" or "2160" => "2160P", var value => value
    };
    public string Heading => Metadata?.Heading is { Length: > 0 } title
        ? Code.Season is int season ? Metadata.EpisodeNumber > 0 ? $"第{season}季 · {title}" : $"{Label} · {title}" : title
        : Label;
    public MediaChapter[] StartOptions(double playedDuration)
    {
        var duration = playedDuration > 0 ? playedDuration : Metadata?.DurationSeconds ?? 0;
        return duration < 1e10 ? MediaChapter.Read(Metadata?.Chapters ?? default, duration) : [];
    }
    public string? ShortLabel(double position, MediaChapter[]? chapters = null)
    {
        var parts = chapters ?? MediaChapter.Read(Metadata?.Chapters ?? default,
            Metadata?.DurationSeconds is > 0 and < 1e10 ? Metadata.DurationSeconds.Value : 1e10);
        var current = MediaChapter.At(parts, position);
        return current?.EpisodeLabel ?? (Metadata?.EpisodeNumber is > 0 ? $"第 {Metadata.EpisodeNumber} 集" : null);
    }

    public string Specs => Metadata?.Specs ?? "";
    public string Details => string.Join(Environment.NewLine, new[] {Heading, Specs, Label}
        .Where(x => !string.IsNullOrWhiteSpace(x)).Distinct());
}
internal sealed record EpisodePick(Episode Video, ShortEpisode? Part = null)
{
    public static EpisodePick? Following(CatalogFilm? film, Episode current, ShortEpisode[] rows)
    {
        if (film?.Variants is not { } videos) return null;
        if (film.Metadata?.CatalogSection != "extras")
            return PlaybackProgress.NextEpisode(film, current) is { } next ? new(next) : null;

        // Advance beyond all parts of this file in episode order, even if files were reordered.
        int last = Array.FindLastIndex(rows, row => videos[row.VideoIndex].AssetKey == current.AssetKey);
        if (last < 0) return null;
        return rows.Skip(last + 1)
            .FirstOrDefault(row => rows[last].Number == null || row.Number != rows[last].Number)?.Pick(videos);
    }

    public bool SameVideo(Episode? current) => current?.AssetKey == Video.AssetKey;
}

internal sealed record ShortEpisode(int VideoIndex, int? Number, string Label, double Start)
{
    public EpisodePick Pick(Episode[] videos) => new(videos[VideoIndex], this);

    public static ShortEpisode? Current(ShortEpisode[] rows, Episode[] videos, Episode video, double position) =>
        rows.Where(row => videos[row.VideoIndex].AssetKey == video.AssetKey && row.Start <= position)
            .MaxBy(row => row.Start) ??
        rows.Where(row => videos[row.VideoIndex].AssetKey == video.AssetKey).MinBy(row => row.Start);

    public static EpisodePick? Adjacent(ShortEpisode[] rows, Episode[] videos, Episode video, double position, bool forward)
    {
        var current = Current(rows, videos, video, position);
        if (current == null) return null;
        int step = forward ? 1 : -1;
        for (int i = Array.IndexOf(rows, current) + step; i >= 0 && i < rows.Length; i += step)
        {
            var row = rows[i];
            if (current.Number != null && row.Number == current.Number) continue;
            if (videos[row.VideoIndex].AssetKey != video.AssetKey || (forward ? row.Start > position : row.Start < current.Start))
                return row.Pick(videos);
        }
        return null;
    }

    public static ShortEpisode[] Expand(CatalogFilm? film)
    {
        if (film?.Metadata?.CatalogSection != "extras" || film.Variants == null) return [];
        var rows = new List<ShortEpisode>();
        for (int index = 0; index < film.Variants.Length; index++)
        {
            var video = film.Variants[index];
            if (string.IsNullOrWhiteSpace(video.AssetKey)) continue;
            var meta = video.Metadata;
            var duration = meta?.DurationSeconds is > 0 and < 1e10 ? meta.DurationSeconds.Value : 1e10;
            var parts = MediaChapter.Read(meta?.Chapters ?? default, duration);
            if (parts.Length == 0)
            {
                int? number = meta?.EpisodeNumber is > 0 ? meta.EpisodeNumber : null;
                rows.Add(new(index, number, number == null ? video.Label : $"第 {number} 集", 0));
            }
            foreach (var part in parts)
            {
                rows.Add(new(index, part.Number, part.EpisodeLabel, part.Start));
            }
        }
        return rows.OrderBy(row => row.Number ?? int.MaxValue).ToArray();
    }

    public static VersionMatch[] Search(ShortEpisode[] rows, string query)
    {
        var term = query.Trim();
        var numeric = int.TryParse(term, out var number);
        return rows.Select((row, i) => new VersionMatch(i, row.Label, false))
            .Where(hit => numeric ? rows[hit.Index].Number == number :
                hit.Details.Contains(term, StringComparison.OrdinalIgnoreCase)).ToArray();
    }
}

internal sealed record VersionMatch(int Index, string Details, bool ShowIndex = true)
{
    public string Display => ShowIndex ? $"#{Index + 1}  {Details}" : Details;

    public static VersionMatch[] Search(Episode[] episodes, string query)
    {
        static string Fold(string text) => text.Normalize(System.Text.NormalizationForm.FormKC);
        static bool IsUhd(string value) => value.ToUpperInvariant() is "4K" or "2160P" or "2160";
        var text = Fold(query).Trim();
        var prefix = EpisodeCode.Parse(text, query: true);
        text = text[prefix.Length..];
        var terms = text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        return episodes.Select((episode, index) => new VersionMatch(index, episode.Details))
            .Where(row =>
            {
                var episode = episodes[row.Index];
                var meta = episode.Metadata;
                if (prefix.Season != null && prefix.Season != episode.Code.Season) return false;
                if (prefix.Number is int n)
                {
                    if (episode.First is int first)
                    {
                        if (n < first || n > episode.Last) return false;
                    }
                    else if (!Regex.IsMatch(Fold(episode.Label), $@"第\s*0*{n}\s*集")) return false;
                }
                var details = Fold(row.Details);
                return terms.All(term => term.StartsWith('#')
                    ? term == $"#{row.Index + 1}"
                    : (IsUhd(term) && IsUhd(Fold(meta?.Resolution?.Trim() ?? "")))
                      || details.Contains(term, StringComparison.OrdinalIgnoreCase));
            }).ToArray();
    }
}

internal sealed record MediaChapter(string Title, double Start, int Number = 0)
{
    public string EpisodeLabel => Title == $"第 {Number} 集" ? Title : $"第 {Number} 集 · {Title}";
    public string Display => $"{(int)(Start / 3600):00}:{(int)(Start / 60 % 60):00}:{(int)(Start % 60):00}    {Title}";

    public static MediaChapter? At(MediaChapter[] chapters, double position) =>
        Array.FindLast(chapters, chapter => chapter.Start <= position) ?? chapters.FirstOrDefault();

    public static MediaChapter[] Read(JsonElement rows, double duration)
    {
        if (rows.ValueKind != JsonValueKind.Array || !double.IsFinite(duration) || duration <= 0) return [];
        var seen = new HashSet<int>();
        var result = new List<MediaChapter>();
        foreach (var row in rows.EnumerateArray())
        {
            if (row.ValueKind != JsonValueKind.Object ||
                !row.TryGetProperty("episodeNumber", out var number) || number.ValueKind != JsonValueKind.Number ||
                !number.TryGetInt32(out var id) || id <= 0 ||
                !row.TryGetProperty("startSeconds", out var start) || start.ValueKind != JsonValueKind.Number ||
                !start.TryGetDouble(out var seconds) || !double.IsFinite(seconds) || seconds < 0 ||
                !seen.Add(id) || seconds >= duration) continue;
            var name = row.TryGetProperty("title", out var title) && title.ValueKind == JsonValueKind.String
                ? title.GetString()?.Trim() : null;
            result.Add(new(string.IsNullOrEmpty(name) ? $"第 {id} 集" : name, seconds, id));
        }
        return result.OrderBy(chapter => chapter.Start).ToArray();
    }
}

internal sealed record VersionMetadata(string? Edition, int? EpisodeNumber, int? EpisodeEndNumber, string? Resolution,
    string? VideoCodec, string? VideoDynamicRange, string[]? AudioLanguages, string[]? SubtitleLanguages,
    bool? NoSubtitles, double? ApproximateSizeGb, double? ExactByteSize, JsonElement Chapters = default, double? DurationSeconds = null)
{
    private static string Language(string value) => value switch
    {
        "zh-Hans" => "简中", "zh-Hant" => "繁中", "zh-Mandarin" => "普通话", "zh-Cantonese" => "粤语",
        "zh-Taiwan" => "台配", "en" => "英语", "ja" => "日语", "ko" => "韩语", "es" => "西班牙语",
        "hr" => "克罗地亚语", "commentary" => "评论音轨", "none" => "无", _ => value
    };
    private static string Languages(string[]? codes) =>
        string.Join("、", (codes ?? []).Where(x => !string.IsNullOrWhiteSpace(x)).Select(Language));
    public string Heading
    {
        get
        {
            var number = EpisodeNumber > 0 ? (EpisodeEndNumber > EpisodeNumber
                ? $"第{EpisodeNumber}–{EpisodeEndNumber}集" : $"第{EpisodeNumber}集") : null;
            return string.Join(" · ", new[] {number, Edition}.Where(x => !string.IsNullOrWhiteSpace(x)));
        }
    }
    public string Specs
    {
        get
        {
            var parts = new List<string?> { Resolution, VideoDynamicRange, VideoCodec };
            if (Languages(AudioLanguages) is { Length: > 0 } audio) parts.Add("音轨 " + audio);
            var subtitles = NoSubtitles == true ? "无" : Languages(SubtitleLanguages);
            if (subtitles.Length > 0) parts.Add("字幕 " + subtitles);
            if (ApproximateSizeGb > 0) parts.Add(FormattableString.Invariant($"约 {ApproximateSizeGb:F2} GB"));
            else if (ExactByteSize > 0) parts.Add(FormattableString.Invariant($"{ExactByteSize / 1e9:F2} GB"));
            return string.Join(" · ", parts.Where(x => !string.IsNullOrWhiteSpace(x)));
        }
    }
}
internal sealed record FilmMetadata(DisplayInfo? Display, Profile? Work, string? Year, string? Description, string? PosterUrl, Poster[]? Posters,
    string? Kind = null, string? Type = null, string[]? Directors = null, string[]? People = null,
    Rating[]? Ratings = null, string[]? Genres = null, ExternalData? External = null, string[]? AccessGroups = null, string? CatalogSection = null);
internal sealed record ExternalData(OmdbData? Omdb);
internal sealed record OmdbData(Rating[]? Ratings, string? ImdbRating, string? Metascore);
internal sealed record Rating(string Label, string Value);
// Match web/src/cinema/composite-rating.ts. Repeated sources count only once.
internal sealed record RatingSummary(int? Score, Rating[] Sources)
{
    private static readonly (string Pattern, int Weight, bool TenPoint)[] Rules = [
        ("douban|豆瓣", 13, true), ("imdb", 27, true),
        ("^rt$|rotten|tomato|tomatometer|烂番茄|爛番茄", 25, false),
        (@"^meta$|metacritic|meta\s*critic|metascore|metamatrix|metamatrices", 35, false)
    ];

    public static RatingSummary Calculate(FilmMetadata? metadata)
    {
        var omdb = metadata?.External?.Omdb;
        var candidates = new List<Rating>(metadata?.Ratings ?? []);
        candidates.AddRange(omdb?.Ratings ?? []);
        if (omdb?.ImdbRating is string imdb) candidates.Add(new("IMDb", imdb));
        if (omdb?.Metascore is string meta) candidates.Add(new("Metacritic", meta));
        static bool Valid(Rating? item) => !string.IsNullOrEmpty(item?.Label)
            && !string.IsNullOrEmpty(item.Value) && item.Value != "N/A";
        candidates.RemoveAll(item => !Valid(item));
        var chosen = new List<Rating>();
        double total = 0;
        int weights = 0;
        foreach (var (pattern, weight, tenPoint) in Rules)
        {
            var item = candidates.Find(r => Regex.IsMatch(r.Label, pattern, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant));
            if (item == null) continue;
            chosen.Add(item);
            var digits = Regex.Match(item.Value, @"[0-9]+(?:\.[0-9]+)?").Value;
            if (!double.TryParse(digits, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var n)
                || !double.IsFinite(n) || n <= 0) continue;
            total += Math.Min(100, tenPoint && n <= 10 ? n * 10 : n) * weight;
            weights += weight;
        }
        if (chosen.Count == 0) chosen.AddRange(candidates.Count > 0 ? candidates : (metadata?.Work?.Ratings ?? []).Where(Valid));
        return new(weights == 0 ? null : (int)Math.Round(total / weights, MidpointRounding.AwayFromZero), chosen.ToArray());
    }
}

internal sealed record DisplayInfo(string? Title, string? Year, string? DirectorLine, string? CastLine = null);
internal sealed record Profile(DisplayInfo? Display, PosterMedia? Media, string? Kind = null,
    string[]? Countries = null, Rating[]? Ratings = null, string[]? Genres = null);
internal sealed record PosterMedia(Poster[]? Posters);
internal sealed record Poster(string Url);
internal sealed record CatalogPage(CatalogFilm[] Results, bool? HasMore, int? NextOffset, string? CatalogRevision, bool? Reset)
{
    public static CatalogPage Snapshot(IEnumerable<CatalogFilm> films, string? revision, int? next) =>
        new(films.ToArray(), next != null, next, revision, false);

    public int? Next(int offset) => HasMore == true && NextOffset > (Reset == true ? 0 : offset) ? NextOffset : null;
}
internal sealed class SessionExpired : Exception
{
    public string? Notice { get; }
    public SessionExpired(HttpResponseMessage? response = null)
    {
        if (response != null && response.Headers.TryGetValues("x-wwpdw-session-end", out var values))
            Notice = values.FirstOrDefault() switch {
                "device_replaced" => "新设备登录时替换了本设备，请重新登录。",
                "device_logout" => "本设备已在其他设备上被移除，请重新登录。",
                "admin_revoked" => "管理员已移除本设备，请重新登录。",
                _ => null
            };
    }
}

internal sealed partial class CatalogClient : IDisposable
{
    public const string Home = "https://www888eee.synology.me:38443";
    public const string Cloud = "https://gentle-rock-049daed00.7.azurestaticapps.net";
    private readonly CookieContainer cookies = new();
    private static readonly Lazy<string> DeviceHeader = new(() =>
    {
        var id = Guid.NewGuid();
        try
        {
            var root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "WWP");
            Directory.CreateDirectory(root);
            var file = Path.Combine(root, "installation.txt");
            using var stream = new FileStream(file, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
            using var reader = new StreamReader(stream, leaveOpen: true);
            if (Guid.TryParse(reader.ReadLine(), out var saved)) id = saved;
            else
            {
                stream.SetLength(0);
                stream.Position = 0;
                using var writer = new StreamWriter(stream, leaveOpen: true);
                writer.WriteLine(id);
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { /* Process-local fallback. */ }
        return "windows:" + id;
    });
    private static readonly Lazy<string?> Model = new(() =>
    {
        if (!OperatingSystem.IsWindows()) return null;
        try {
            var model = (Microsoft.Win32.Registry.GetValue(@"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\BIOS",
                "SystemProductName", null) as string)?.Trim();
            return model != null && System.Text.RegularExpressions.Regex.IsMatch(model, @"^[A-Za-z0-9][A-Za-z0-9 .,()+_-]{0,47}\z") ? model : null;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.Security.SecurityException) { return null; }
    });
    public bool Administrator { get; private set; }
    private readonly HttpClient http;
    private string? csrf;
    public bool CanBrowseExtras { get; private set; }
    public bool StartsWithExtras { get; private set; }
    private sealed record Member(string Name, string? Id, bool? CanPlay, string[]? ContentScopes, string[]? VipTypes, bool? EmailAccount);
    private string? memberId;
    public bool CanPlay { get; private set; }
    private sealed record Viewer(string Role, Member? Member, string CsrfToken);
    private sealed record Detail(CatalogFilm Result);
    private sealed record IssuedLogin(string? CsrfToken);
    internal sealed record DeviceLogin(DateTimeOffset CreatedAt, string Status, string? Provider);
    internal sealed record LoginDevice(string Id, string Device, bool Current, int ActiveCount,
        DateTimeOffset LastSeenAt, DeviceLogin[] Logins)
    {
        public bool Removable => !Current && ActiveCount > 0;
        public string Title => Device + " #" + Id[..6];
    }
    private sealed record DeviceList(LoginDevice[] Devices);
    private sealed record Revoked(bool Self);
    public async Task<LoginDevice[]> Devices() => (await Request<DeviceList>("auth/devices")).Devices;
    public async Task RevokeDevice(LoginDevice device)
    {
        if (!device.Removable || !Regex.IsMatch(device.Id, @"\A[a-f0-9]{64}\z")) throw new JsonException();
        var result = await Request<Revoked>("auth/devices/" + device.Id, delete: true);
        if (result.Self) { ClearSession(); throw new SessionExpired(); }
    }

    private sealed record LogoutResult(bool Ok);

    public CatalogClient(string origin)
    {
        if (origin is not (Home or Cloud)
#if CATALOG_CHECKS
            && origin != "http://127.0.0.1:18567"
            && !(ushort.TryParse(Environment.GetEnvironmentVariable("WWP_FIXTURE_PORT"), out var port)
                && origin == $"http://127.0.0.1:{port}")
#endif
        ) throw new ArgumentException(nameof(origin));
        http = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, CookieContainer = cookies })
        {
            BaseAddress = new Uri(origin), Timeout = TimeSpan.FromSeconds(90), MaxResponseContentBufferSize = 8 * 1024 * 1024
        };
    }

#if CATALOG_CHECKS
    internal CatalogClient(HttpMessageHandler handler)
    {
        http = new HttpClient(handler) { BaseAddress = new Uri(Home) };
    }
#endif

    internal sealed class LoginWait(HttpStatusCode code, TimeSpan delay)
        : HttpRequestException("Login retry deferred", null, code)
    {
        private readonly long until = Environment.TickCount64 + (long)Math.Ceiling(delay.TotalMilliseconds);
        internal long SecondsLeft => Math.Max(0, until - Environment.TickCount64 + 999) / 1000;
    }

    private sealed class LoginNotConfirmed : Exception { }
    private sealed class TemporaryGatewayFailure : Exception { }

    private async Task<Viewer> ConfirmLogin(CancellationToken cancel)
    {
        var started = System.Diagnostics.Stopwatch.StartNew();
        try
        {
            return await Request<Viewer>("auth/check", cancel: cancel, allowRetry: true);
        }
        catch (Exception error) when (started.Elapsed < TimeSpan.FromSeconds(10) &&
            (error is TemporaryGatewayFailure ||
             error is HttpRequestException { HttpRequestError: HttpRequestError.ResponseEnded or HttpRequestError.ConnectionError }))
        {
            await Task.Delay(1000, cancel);
            return await Request<Viewer>("auth/check", cancel: cancel);
        }
    }

    private async Task<T> Request<T>(string path, object? body = null, bool delete = false, CancellationToken cancel = default, bool allowRetry = false, string? logoutToken = null)
    {
        using var req = new HttpRequestMessage(delete ? HttpMethod.Delete : body == null ? HttpMethod.Get : HttpMethod.Post, "/api/" + path);
        if (path is "auth/email-login" or "auth/check")
        {
            req.Headers.Add("x-wwpdw-device", DeviceHeader.Value);
            if (Model.Value is string model) req.Headers.Add("x-wwpdw-model", model);
        }
        if (body != null || delete)
        {
            if (body != null)
            {
                req.Content = JsonContent.Create(body);
                // Some reverse proxies reject chunked credential submissions with HTTP 411.
                if (path is "auth/email-login")
                    await req.Content.LoadIntoBufferAsync(cancel);
            }
            req.Headers.Add("Origin", http.BaseAddress!.GetLeftPart(UriPartial.Authority));
            if ((logoutToken ?? csrf) is { } token) req.Headers.Add("x-wwpdw-csrf-token", token);
        }
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(cancel);
        if (path is not ("auth/email-login" or "auth/check" or "direct-download"))
            deadline.CancelAfter(TimeSpan.FromSeconds(18));
        using var response = await http.SendAsync(req, deadline.Token);
        if (path == "auth/email-login" && response.StatusCode == HttpStatusCode.Conflict)
        {
            var limit = await response.Content.ReadFromJsonAsync<DeviceLimit>(deadline.Token);
            if (limit is { Code: "DEVICE_LIMIT", Devices.Length: > 0 }) throw new LimitReached(limit);
        }
        if (response.StatusCode == HttpStatusCode.Unauthorized) { ClearSession(); throw new SessionExpired(response); }
        if (path == "direct-download") HoldPlayback(response);
        var transient = response.StatusCode is HttpStatusCode.RequestTimeout or HttpStatusCode.BadGateway
            or HttpStatusCode.ServiceUnavailable or HttpStatusCode.GatewayTimeout;
        if (path is "auth/email-login" or "auth/check" &&
            (transient || response.StatusCode == HttpStatusCode.TooManyRequests) &&
            response.Headers.RetryAfter is { } header)
        {
            var delay = header.Delta ?? (header.Date - (response.Headers.Date ?? DateTimeOffset.UtcNow));
            if (delay is { } wait && wait > TimeSpan.Zero) throw new LoginWait(response.StatusCode, wait);
        }
        if (allowRetry && transient && !response.Headers.Contains("Retry-After"))
            throw new TemporaryGatewayFailure();
        response.EnsureSuccessStatusCode();
        return await response.Content.ReadFromJsonAsync<T>() ?? throw new JsonException();
    }

    public async Task<bool> RefreshAccess()
    {
        if (CanPlay) return true;
        var previous = memberId;
        var viewer = await Request<Viewer>("auth/check");
        if (string.IsNullOrWhiteSpace(previous) || memberId != previous ||
            viewer.Role != "member" || viewer.Member?.Id != previous)
        {
            ClearSession();
            throw new SessionExpired();
        }
        if (viewer.Member?.CanPlay is not bool allowed || string.IsNullOrWhiteSpace(viewer.CsrfToken))
            throw new JsonException();
        csrf = viewer.CsrfToken;
        CanPlay = allowed;
        return allowed;
    }

    internal static string LoginFailure(Exception error) => error switch
    {
        LoginNotConfirmed => "影库未能确认登录状态，请重新登录。",
        SessionExpired => "邮箱或密码不正确，请检查后重试。",
        HttpRequestException { StatusCode: HttpStatusCode.TooManyRequests } => "登录请求过于频繁，请稍后再试。",
        HttpRequestException { StatusCode: HttpStatusCode.GatewayTimeout or HttpStatusCode.RequestTimeout }
            or OperationCanceledException => "影库响应超时，请稍后重试。",
        HttpRequestException { StatusCode: HttpStatusCode.BadRequest } => "登录信息格式不正确，请检查输入。",
        HttpRequestException { StatusCode: HttpStatusCode.Forbidden } => "登录请求被拒绝（403），请检查账号权限。",
        HttpRequestException { StatusCode: { } code } => $"登录服务返回 HTTP {(int)code}，请稍后重试。",
        HttpRequestException { HttpRequestError: HttpRequestError.SecureConnectionError } =>
            "无法建立安全连接，请检查系统时间和网络。",
        HttpRequestException => "无法连接影库，请检查网络后重试。",
        JsonException => "登录响应格式异常，请稍后重试。",
        _ => "登录失败，请稍后重试。"
    };

    public static string? LoginAddress(string email) =>
        string.IsNullOrWhiteSpace(email) ? null : email.Trim();

    internal sealed record Choice(string Device, string Suffix, DateTimeOffset LastSeenAt, string ReplaceDevice);
    internal sealed record DeviceLimit(string Code, int Remaining, Choice[] Devices);
    internal sealed class LimitReached(DeviceLimit limit) : Exception { public DeviceLimit Limit => limit; }

    public async Task<string> Login(string email, string password, CancellationToken cancel = default, string? replaceDevice = null)
    {
        email = LoginAddress(email) ?? throw new ArgumentException(nameof(email));
        ArgumentException.ThrowIfNullOrEmpty(password);
        object credentials = replaceDevice == null ? new { email, password } : new { email, password, replaceDevice };
        var issued = await Request<IssuedLogin>("auth/email-login", credentials, cancel: cancel);
        try { return await CheckAccount(cancel); }
        catch (SessionExpired) { throw new LoginNotConfirmed(); }
        catch
        {
            // Only retire a newly issued login. A failed restore must remain retryable.
            ClearSession();
            if (!string.IsNullOrWhiteSpace(issued.CsrfToken))
            {
                using var cleanup = new CancellationTokenSource(TimeSpan.FromSeconds(2));
                try
                {
                    await Request<LogoutResult>("auth/logout", new {}, cancel: cleanup.Token, logoutToken: issued.CsrfToken);
                }
                catch (Exception) { /* Preserve the original confirmation failure or cancellation. */ }
            }
            throw;
        }
    }

    internal sealed record StoredLogin(string Origin, string Value, DateTime ExpiresUtc,
        // Read the legacy marker only to prevent restoring retired sessions.
        [property: System.Text.Json.Serialization.JsonIgnore(Condition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingDefault)]
        bool Passcode = false, string? MemberId = null);

    internal StoredLogin? ExportLogin()
    {
        if (csrf == null || http.BaseAddress == null || string.IsNullOrWhiteSpace(memberId)) return null;
        var cookie = cookies.GetCookies(new Uri(http.BaseAddress, "/api/auth/check"))["wwpdw_session"];
        if (cookie is not { HttpOnly: true, Expired: false } || cookie.Expires == DateTime.MinValue) return null;
        return new(http.BaseAddress.GetLeftPart(UriPartial.Authority), cookie.Value, cookie.Expires.ToUniversalTime(), MemberId: memberId);
    }

    internal Task<string> RestoreLogin(StoredLogin saved, CancellationToken cancel)
    {
        if (saved.Passcode || http.BaseAddress == null || saved.Origin != http.BaseAddress.GetLeftPart(UriPartial.Authority)
            || saved.ExpiresUtc <= DateTime.UtcNow || string.IsNullOrEmpty(saved.Value)) throw new SessionExpired();
        cookies.Add(http.BaseAddress, new Cookie("wwpdw_session", saved.Value, "/") {
            Expires = saved.ExpiresUtc, HttpOnly = true, Secure = http.BaseAddress.Scheme == "https"
        });
        return CheckAccount(cancel, saved);
    }

    internal string? AccountKey { get; private set; }
    internal string[] Areas { get; private set; } = [];
    internal static string Area(IEnumerable<string>? groups)
    {
        var tags = new HashSet<string>();
        foreach (var group in groups ?? [])
        {
            if (group == null) return "unknown";
            tags.Add(Regex.Replace(group.Normalize(System.Text.NormalizationForm.FormKC).Trim(), @"\s+", " ").ToLowerInvariant());
        }
        if (tags.Overlaps(["adult","18+","成人","成人向","成人短剧","bl成人","成人bl","bl成人短剧","成人bl短剧","bl 成人","成人 bl"])) return "成人专区";
        if (tags.Contains("bl")) return "BL 短剧";
        return tags.IsSubsetOf(["","extras","extra","public","everyone","all","全部","全员","全員","公开","公開","短剧入口","周边","周邊","周边视频","周邊視頻","周边入口"]) ? "" : "unknown";
    }

    // A sparse result cannot make a restricted title public for this login.
    private readonly Dictionary<string, string> restrictions = new();
    private void ObserveArea(CatalogFilm film)
    {
        var area = Area(film.Metadata?.AccessGroups);
        if (area.Length == 0 || string.IsNullOrWhiteSpace(film.AssetKey)) return;
        restrictions[film.AssetKey] = restrictions.TryGetValue(film.AssetKey, out var prior) && prior != area
            ? "unknown" : area;
    }

    internal bool VisibleIn(CatalogFilm film, string area) =>
        !string.IsNullOrWhiteSpace(film.AssetKey) && film.Metadata != null &&
        (area.Length == 0 || Areas.Contains(area)) && Area(film.Metadata.AccessGroups) == area &&
        (!restrictions.TryGetValue(film.AssetKey, out var known) || known == area);

    private async Task<string> CheckAccount(CancellationToken cancel, StoredLogin? saved = null)
    {
        var viewer = await ConfirmLogin(cancel);
        cancel.ThrowIfCancellationRequested();
        if (string.IsNullOrWhiteSpace(viewer.CsrfToken)) throw new JsonException();
        // Older records have only a cookie. Require positive email confirmation
        // before migrating them. A bound session must never change members.
        if (saved != null && (viewer.Role != "member" || string.IsNullOrWhiteSpace(viewer.Member?.Id)
            || (saved.MemberId != null && saved.MemberId != viewer.Member.Id)
            || !(viewer.Member.EmailAccount ?? (saved.MemberId != null))))
        {
            ClearSession();
            throw new SessionExpired();
        }
        if (saved == null && (viewer.Member?.EmailAccount == false ||
            viewer.Role != "admin" && (viewer.Role != "member" || string.IsNullOrWhiteSpace(viewer.Member?.Id))))
            throw new JsonException();
        ClearPosters();
        restrictions.Clear();
        csrf = viewer.CsrfToken;
        Administrator = viewer.Role == "admin";
        memberId = viewer.Member?.Id;
#if CATALOG_CHECKS
        CanReadUsage = viewer.Role == "member" && !string.IsNullOrWhiteSpace(memberId);
#endif
        CanBrowseExtras = viewer.Role == "admin" || viewer.Member?.ContentScopes?.Contains("extras") == true;
        var root = http.BaseAddress!.GetLeftPart(UriPartial.Authority);
        AccountKey = viewer.Role == "admin" ? root + "/admin" :
            viewer.Role == "member" && !string.IsNullOrWhiteSpace(memberId) ? root + "/member/" + memberId : null;
        Areas = viewer.Role == "admin" ? ["BL 短剧", "成人专区"] : AccountKey == null ? [] :
            (viewer.Member?.VipTypes ?? viewer.Member?.ContentScopes ?? []).Select(tag => Area([tag]))
                .Where(a => a == "成人专区" || a == "BL 短剧" && CanBrowseExtras).Distinct().ToArray();
        StartsWithExtras = CanBrowseExtras && viewer.Member?.VipTypes is ["bl"];
        CanUseShelf = viewer.Role == "admin" || (viewer.Role == "member" && !string.IsNullOrEmpty(memberId));
        Shelf = null;
        CanPlay = viewer.Member?.CanPlay != false;
        return viewer.Member?.Name ?? viewer.Role;
    }

    public async Task<CatalogPage> List(string query, int offset = 0, string? revision = null,
        string channel = "recommended", string view = "newGood")
    {
        var section = channel == "recommended" ? "" : "&channel=" + Uri.EscapeDataString(channel);
        if (channel == "extras" && !CanBrowseExtras) throw new InvalidOperationException("当前账号无法访问短剧。");
        var scope = channel == "extras" ? "&section=extras" : CanBrowseExtras ? "&includeExtras=true" : "";
        var path = query.Length > 0 ? "search?q=" + Uri.EscapeDataString(query) + scope
            : view == "random" ? $"browse-assets?mode=random&limit=24&seed={Guid.NewGuid():N}" + section
            : $"browse-assets?mode=paged&limit=24&offset={offset}" + "&view=" + Uri.EscapeDataString(view)
                + section + (revision == null ? "" : "&revision=" + Uri.EscapeDataString(revision));
        var page = await Request<CatalogPage>(path);
        if (page.Results == null || page.Results.Any(x => x == null || string.IsNullOrEmpty(x.AssetKey))) throw new JsonException();
        foreach (var film in page.Results) ObserveArea(film);
        return page;
    }

    public async Task<CatalogFilm> GetDetail(CatalogFilm film)
    {
        var key = film.PublicId ?? film.AssetKey;
        if (key is "" or "." or "..") throw new JsonException();
        var detail = (await Request<Detail>("library-assets/" + Uri.EscapeDataString(key))).Result ?? throw new JsonException();
        ObserveArea(detail);
        if (detail.AssetKey != film.AssetKey) throw new JsonException();
        return detail;
    }

    // Scope the cache to this login. Recheck the cache after waiting to coalesce duplicate requests.
    private readonly SemaphoreSlim posterGate = new(1, 1);
    private readonly Dictionary<string, byte[]> posterCache = new();
    private readonly Queue<string> posterOrder = new();
    private int posterBytes;
    private int generation;

    public async Task<byte[]?> GetPoster(CatalogFilm film, CancellationToken token = default)
    {
        var path = film.Poster;
        if (csrf == null || path == null || !path.StartsWith("/api/posters/", StringComparison.Ordinal)
            || path.IndexOfAny(['?', '#', '\\']) >= 0 || Uri.UnescapeDataString(path).Contains("..")) return null;
        var current = generation;
        await posterGate.WaitAsync(token);
        try
        {
            if (generation != current) return null;
            if (posterCache.TryGetValue(path, out var cached)) return cached;
            using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
            deadline.CancelAfter(TimeSpan.FromSeconds(18));
            using var response = await http.GetAsync(path, deadline.Token);
            if (generation != current) return null;
            if (response.StatusCode == HttpStatusCode.Unauthorized) { ClearSession(); throw new SessionExpired(response); }
            if (!response.IsSuccessStatusCode || response.Content.Headers.ContentType?.MediaType?.StartsWith("image/") != true) return null;
            var data = await response.Content.ReadAsByteArrayAsync(token);
            if (generation != current) return null;
            while (posterOrder.Count >= 64 || posterBytes + data.Length > 16 * 1024 * 1024)
            {
                var oldest = posterOrder.Dequeue();
                posterBytes -= posterCache[oldest].Length;
                posterCache.Remove(oldest);
            }
            posterOrder.Enqueue(path);
            posterCache.Add(path, data);
            posterBytes += data.Length;
            return data;
        }
        finally { posterGate.Release(); }
    }

    private void ClearPosters()
    {
        generation++;
        posterCache.Clear();
        posterOrder.Clear();
        posterBytes = 0;
    }

    public async Task Logout()
    {
        try
        {
            if (csrf != null && !(await Request<LogoutResult>("auth/logout", new {})).Ok) throw new JsonException();
        }
        finally { ClearSession(); }
    }

#if CATALOG_CHECKS
    public bool CanReadUsage { get; private set; }
    public sealed record Balance([property: System.Text.Json.Serialization.JsonRequired] decimal Remaining, string UnitSymbol);
    public sealed record UsageOwner(string Id, Balance Credits);
    public sealed record Charge(string Id, string Title, string Reason, DateTimeOffset ChargedAt,
        [property: System.Text.Json.Serialization.JsonRequired] decimal Credits, string? Line)
    {
        public string Detail
        {
            get
            {
                var kind = Reason switch { "playback_stream" => "播放", "cache_reserved" => "缓存", _ => "其他" };
                var route = Line switch { "domestic" => " · 国内", "international" => " · 国际", _ => "" };
                return $"{kind}{route} · {ChargedAt.ToLocalTime():yyyy-MM-dd HH:mm:ss}";
            }
        }
    }
    public sealed record Usage(UsageOwner Member, Charge[] Entries);
    public async Task<Usage> ReadUsage()
    {
        var owner = memberId;
        if (!CanReadUsage) throw new PlaybackError("仅会员可查看扣费记录。");
        var usage = await Request<Usage>("member/credit-usage?limit=50");
        if (owner != memberId || usage.Member == null || usage.Member.Id != owner || usage.Member.Credits is not { Remaining: >= 0 } balance
            || string.IsNullOrWhiteSpace(balance.UnitSymbol) || usage.Entries is not { Length: <= 50 } entries
            || entries.Any(x => x == null || string.IsNullOrWhiteSpace(x.Id) || string.IsNullOrWhiteSpace(x.Title)
                || x.Credits < 0 || x.ChargedAt == default)
            || entries.Select(x => x.Id).Distinct().Count() != entries.Length)
            throw new PlaybackError("无法核对扣费记录，请稍后刷新。");
        return usage;
    }

#endif
    private void ClearSession()
    {
        Interlocked.Exchange(ref playbackUntil, 0);
        ClearPosters();
        Shelf = null;
        restrictions.Clear();
        Areas = [];
        AccountKey = null;
        CanBrowseExtras = StartsWithExtras = false;
        CanUseShelf = false;
        csrf = null;
        memberId = null;
#if CATALOG_CHECKS
        CanReadUsage = false;
#endif
        CanPlay = false;
    }
    public void Dispose() { ClearSession(); http.Dispose(); }
}

internal sealed class LogoutNotice
{
    private long generation;
    public void Invalidate() => generation++;

    public async Task Finish(CatalogClient retiring, Action<string> display)
    {
        var ticket = ++generation;
        var message = "";
        try { await retiring.Logout(); }
        catch (SessionExpired) { }
        catch { message = "已清除本机登录，服务器未确认退出。"; }
        finally { retiring.Dispose(); }
        if (ticket == generation) display(message);
    }
}
