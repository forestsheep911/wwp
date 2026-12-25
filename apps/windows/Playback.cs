using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;

namespace WWP;

#if CATALOG_CHECKS
internal sealed record Offer(string AssetKey, string Line, string Action, decimal Credits,
    string UnitSymbol, bool Chargeable, bool CanAfford, decimal? Remaining, decimal? RemainingAfter, string? FreeReason, string? WindowExpiresAt)
{
    public DateTimeOffset? ReplayDeadline => !Chargeable && FreeReason == "playback_replay"
        && DateTimeOffset.TryParse(WindowExpiresAt, CultureInfo.InvariantCulture, DateTimeStyles.None, out var until)
        ? until : null;

    public bool ExpiredAt(DateTimeOffset now) => ReplayDeadline is { } end && now >= end;

    public string FreeSummary
    {
        get
        {
            if (Chargeable || FreeReason != "playback_replay") return "本次播放无需积分";
            return ReplayDeadline is { } until
                ? $"本线路免费重播至 {until.ToLocalTime():yyyy-MM-dd HH:mm:ss}" : "本次为免费重播";
        }
    }

    public string? BalanceSummary => Chargeable && Remaining is >= 0
        ? $"当前余额 {Remaining:G29} {UnitSymbol}" + (CanAfford && RemainingAfter is >= 0
            ? $" · 预计剩余 {RemainingAfter:G29} {UnitSymbol}" : "")
        : null;

    // A new balance alone does not change the price the viewer accepted.
    public bool Matches(Offer current) => CanAfford && current.CanAfford && AssetKey == current.AssetKey
        && Line == current.Line && Action == current.Action && Chargeable == current.Chargeable
        && Credits == current.Credits && UnitSymbol == current.UnitSymbol;
}
#endif
internal sealed class PlaybackError(string message, bool retryable = false) : Exception(message)
{
    public bool Retryable { get; } = retryable;
}

internal sealed partial class CatalogClient
{
    private sealed record DirectGrant(string AssetKey, string DownloadUrl, DateTimeOffset? ExpiresAt);

    // Shared by initial grants and MediaBridge renewals. Wall time is only
    // used to interpret an HTTP date, never to count down the interval.
    private long playbackUntil;
    internal long PlaybackDelay => Math.Max(0, Interlocked.Read(ref playbackUntil) - Environment.TickCount64);

    private void HoldPlayback(HttpResponseMessage response)
    {
        if (response.StatusCode is not (HttpStatusCode.TooManyRequests or HttpStatusCode.ServiceUnavailable)) return;
        var header = response.Headers.RetryAfter;
        var delay = header?.Delta ?? (header?.Date - (response.Headers.Date ?? DateTimeOffset.UtcNow));
        if (delay == null || delay.Value <= TimeSpan.Zero)
        {
            if (response.StatusCode != HttpStatusCode.TooManyRequests) return;
            delay = TimeSpan.FromSeconds(10);
        }
        long until = Environment.TickCount64 + (long)Math.Ceiling(delay.Value.TotalMilliseconds);
        long old;
        do
        {
            old = Interlocked.Read(ref playbackUntil);
            if (old >= until) return;
        } while (Interlocked.CompareExchange(ref playbackUntil, until, old) != old);
    }

    public async Task PlayWithRetry(string key, Func<Uri, Task<PlaybackError?>> play,
        Func<PlaybackError, bool> retry, CancellationToken cancel, Action<long>? waiting = null)
    {
        while (true)
        {
            cancel.ThrowIfCancellationRequested();
            try
            {
                var address = await Direct(key, cancel);
                cancel.ThrowIfCancellationRequested();
                await using var bridge = new MediaBridge(address, null, token => Direct(key, token, retryInterrupted: false));
                var uri = await bridge.Start(cancel);
                cancel.ThrowIfCancellationRequested();
                var failure = await play(uri);
                if (bridge.RenewalFailure is SessionExpired) throw new SessionExpired();
                if (failure == null) return;
                throw bridge.RenewalFailure as PlaybackError ?? bridge.MediaFailure ?? failure;
            }
            catch (PlaybackError error)
            {
                // Dispose the previous listener and upstream requests before prompting.
                cancel.ThrowIfCancellationRequested();
                if (!error.Retryable) throw;
                if (waiting == null && PlaybackDelay > 0) throw;
                if (waiting != null)
                {
                    var owner = csrf;
                    while (PlaybackDelay is var ms && ms > 0)
                    {
                        waiting((ms + 999) / 1000);
                        await Task.Delay((int)Math.Min(ms, 1000), cancel);
                        cancel.ThrowIfCancellationRequested();
                        if (owner == null || csrf != owner || !CanPlay) throw new PlaybackError("播放会话已更改，请重新打开影片。");
                    }
                }
                if (!retry(error)) throw;
            }
        }
    }

    public async Task<Uri> Direct(string key, CancellationToken cancel = default, bool retryInterrupted = true)
    {
        if (!CanPlay || csrf == null) throw new PlaybackError("当前账号仅可浏览。");
        cancel.ThrowIfCancellationRequested();
        if (PlaybackDelay > 0) throw new PlaybackError("站点暂时限制播放请求。", true);
        var session = csrf;
        DirectGrant grant;
        try
        {
            grant = await Request<DirectGrant>("direct-download", new { assetKey = key }, cancel: cancel);
        }
        catch (HttpRequestException error) when (retryInterrupted && error.StatusCode == null &&
            error.HttpRequestError == HttpRequestError.ResponseEnded)
        {
            await Task.Delay(1000, cancel);
            if (!CanPlay || csrf != session) throw new PlaybackError("播放会话已更改，请重新打开影片。");
            return await Direct(key, cancel, retryInterrupted: false);
        }
        catch (HttpRequestException error)
        {
            throw new PlaybackError(error.StatusCode switch
            {
                HttpStatusCode.Forbidden => "当前账号没有这部影片的观看权限。",
                HttpStatusCode.NotFound => "该影片已下架或不可访问。",
                HttpStatusCode.Conflict or HttpStatusCode.Gone => "影片地址暂不可用，请稍后重试。",
                HttpStatusCode.TooManyRequests => "请求过于频繁，请稍后重试。",
                null => "播放请求中断，请检查网络后重试。",
                _ => "播放服务暂不可用，请稍后重试。"
            }, error.StatusCode is null or HttpStatusCode.Conflict or HttpStatusCode.Gone ||
                (int?)error.StatusCode >= 500 || (error.StatusCode == HttpStatusCode.TooManyRequests && PlaybackDelay > 0));
        }
        catch (OperationCanceledException) when (!cancel.IsCancellationRequested)
        {
            throw new PlaybackError("获取影片地址超时。", true);
        }
        catch (JsonException)
        {
            throw new PlaybackError("无法读取影片地址，请稍后重试。");
        }
        if (grant.AssetKey != key || grant.ExpiresAt <= DateTimeOffset.UtcNow ||
            !Uri.TryCreate(grant.DownloadUrl, UriKind.Absolute, out var uri) ||
#if CATALOG_CHECKS
            (uri.Scheme != "https" && !(http.BaseAddress!.IsLoopback && uri.GetLeftPart(UriPartial.Authority) == http.BaseAddress.GetLeftPart(UriPartial.Authority))) ||
#else
            uri.Scheme != "https" ||
#endif
            uri.Host.Length == 0 || uri.UserInfo.Length != 0 || uri.Fragment.Length != 0)
            throw new PlaybackError("影片地址暂不可用，请稍后重试。");
        return uri;
    }

    public PlaybackProgress Progress(string key, string? directory = null) =>
        new(http.BaseAddress!.AbsoluteUri, memberId, key, directory);

#if CATALOG_CHECKS
    private sealed record Readiness(bool Playable);
    private sealed record Seat(string Status, string AssetKey, string? TicketId, int? Position);
    private sealed record Grant(string AssetKey, string Line, string PlaybackUrl);

    private static string Segment(string value)
    {
        if (string.IsNullOrWhiteSpace(value) || value is "." or "..") throw new JsonException();
        return Uri.EscapeDataString(value);
    }

    public async Task<Offer> Quote(string key, string line, bool check = true)
    {
        if (!CanPlay || csrf == null || line is not ("domestic" or "international"))
            throw new PlaybackError("当前账号或线路无法播放。");
        if (check && !(await Request<Readiness>($"assets/{Segment(key)}?line={line}")).Playable)
            throw new PlaybackError("线路未就绪，请切换线路。");
        var quote = await Request<Offer>("credit-preview", new { action = "playback", assetKey = key, line });
        if (quote.AssetKey != key || quote.Line != line || quote.Action != "playback" ||
            quote.Credits < 0 || quote.Chargeable != (quote.Credits > 0) || string.IsNullOrWhiteSpace(quote.UnitSymbol))
            throw new PlaybackError("无法核对播放费用。");
        return quote;
    }

    public sealed class Playback(CatalogClient client, Offer offer) : IAsyncDisposable
    {
        private string? ticket;
        private MediaBridge? media;
        private bool started;

        private async Task<Seat> Admission()
        {
            var path = $"playback-admission/{Segment(offer.AssetKey)}?line={offer.Line}";
            if (ticket != null) path += "&ticket=" + Segment(ticket);
            var seat = await client.Request<Seat>(path);
            if (seat.AssetKey != offer.AssetKey || (ticket != null && seat.TicketId != ticket)
                || seat.Status is not ("queued" or "admitted")
                || (seat.Status == "queued" && string.IsNullOrEmpty(seat.TicketId)))
                throw new PlaybackError("播放席位无效。");
            ticket = seat.TicketId;
            return seat;
        }

        public async Task<Uri> Start(Action<string> status, CancellationToken cancel)
        {
            if (started || !offer.CanAfford) throw new PlaybackError("请重新检查费用。");
            started = true;
            cancel.ThrowIfCancellationRequested();
            // Keep the first response even if cancelled, so DisposeAsync can release its ticket.
            while (true)
            {
                var seat = await Admission();
                cancel.ThrowIfCancellationRequested();
                if (seat.Status == "admitted") break;
                status(seat.Position is > 0 ? $"排队中 · 第 {seat.Position} 位" : "排队中");
                await Task.Delay(TimeSpan.FromSeconds(3), cancel);
            }
            status("正在核对播放费用…");
            if (!offer.Matches(await client.Quote(offer.AssetKey, offer.Line, false)))
                throw new PlaybackError("费用或余额已变化，请重新确认。");
            cancel.ThrowIfCancellationRequested();
            var path = $"playback/{Segment(offer.AssetKey)}?line={offer.Line}";
            if (ticket != null) path += "&admission=" + Segment(ticket);
            status("正在获取播放地址…");
            cancel.ThrowIfCancellationRequested();
            Grant grant;
            try { grant = await client.Request<Grant>(path, new { }); }
            catch (Exception error) when (offer.Chargeable && !cancel.IsCancellationRequested &&
                (error is IOException or JsonException or TaskCanceledException ||
                 error is HttpRequestException httpError && (httpError.StatusCode == null || (int)httpError.StatusCode >= 500)))
            {
                throw new PlaybackError("未收到有效的开播结果。请先核对扣费记录，避免重复扣费。");
            }
            cancel.ThrowIfCancellationRequested();
            if (grant.AssetKey != offer.AssetKey || grant.Line != offer.Line ||
                !Uri.TryCreate(client.http.BaseAddress, grant.PlaybackUrl, out var source) ||
                source.UserInfo.Length != 0 || source.Fragment.Length != 0 || string.IsNullOrEmpty(source.Host))
                throw new PlaybackError(offer.Chargeable ? "播放地址无效。请先核对扣费记录，避免重复扣费。" : "播放地址无效。");
            bool local = source.GetLeftPart(UriPartial.Authority) == client.http.BaseAddress!.GetLeftPart(UriPartial.Authority);
            if (local ? !source.AbsolutePath.StartsWith("/api/media/", StringComparison.Ordinal) : source.Scheme != "https")
                throw new PlaybackError("暂不支持该片源格式，请检查线路。");
            media = new MediaBridge(source, local ? client.http : null);
            return await media.Start(cancel);
        }

        public async Task Renew()
        {
            if (ticket != null && (await Admission()).Status != "admitted")
                throw new PlaybackError("播放席位已失效。");
        }

        public async ValueTask DisposeAsync()
        {
            try
            {
                if (media != null) await media.DisposeAsync();
            }
            finally
            {
                if (ticket != null)
                {
                    var id = ticket;
                    ticket = null;
                    await client.Request<JsonElement>("playback-admission-ticket/" + Segment(id), delete: true);
                }
            }
        }
    }
#endif
}

internal sealed class PlaybackProgress
{
    private readonly string? path;
    public CaptionPreference? ReadSubtitle()
    {
        if (path == null) return null;
        try
        {
            var file = new FileInfo(path + ".subtitle");
            return file.Exists && file.Length <= 1024
                ? JsonSerializer.Deserialize<CaptionPreference>(File.ReadAllBytes(file.FullName)) : null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { return null; }
    }

    public bool SaveSubtitle(CaptionPreference? value)
    {
        if (path == null) return true;
        var target = path + ".subtitle";
        try
        {
            if (value == null) { if (File.Exists(target)) File.Delete(target); return true; }
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            var temp = target + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try
            {
                File.WriteAllBytes(temp, JsonSerializer.SerializeToUtf8Bytes(value));
                File.Move(temp, target, true);
            }
            finally { File.Delete(temp); }
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }

    public bool AutoEnabled => path != null && File.Exists(path + ".enabled");
    public void EnableAuto(bool enable)
    {
        if (path == null) throw new PlaybackError("无法识别会员账号。");
        if (!enable) { File.Delete(path + ".enabled"); return; }
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path + ".enabled", "1");
    }

    public string? Baseline => path != null && File.Exists(path + ".base")
        ? NormalizeBaseline(File.ReadAllText(path + ".base")) : null;
    internal static string NormalizeBaseline(string value) =>
        value.EndsWith("/domestic", StringComparison.Ordinal) || value.EndsWith("/international", StringComparison.Ordinal)
            ? value[..value.LastIndexOf('/')] : value;
    public string? Stamp => Seconds > 0 ? Fingerprint(Seconds, Duration) : null;
    public static string Fingerprint(double seconds, double duration) =>
        FormattableString.Invariant($"{seconds:R}/{duration:R}");

    public void Matched()
    {
        if (path == null || WriteFailed) throw new PlaybackError("无法保存本机进度。");
        if (Stamp == null) { File.Delete(path + ".base"); return; }
        var tmp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            File.WriteAllText(tmp, Stamp);
            File.Move(tmp, path + ".base", true);
        }
        finally { File.Delete(tmp); }
    }

    public void Adopt(ResumeEntry? entry)
    {
        Line = entry?.Line ?? "domestic";
        Save(entry?.Seconds ?? 0, entry?.Duration ?? 1, entry == null);
        Matched();
    }
    public double Seconds { get; private set; }
    public string Line { get; set; } = "domestic";
    private string savedLine = "domestic";
    public double Duration { get; private set; }
    public bool CanUpload => Seconds >= 1 && Seconds < Duration - .5 && Duration < 1e10;
    private DateTime updated;
    public DateTime Updated => updated;

    public static Episode? NextAfterCompletion(CatalogFilm film, Episode current, bool completed) =>
        completed ? NextEpisode(film, current) : null;

    public static int Neighbor(CatalogFilm film, Episode[] items, int index, bool forward)
    {
        if (index < 0 || index >= items.Length) return -1;
        var current = items[index];
        int adjacent = index + (forward ? 1 : -1);
        int fallback = adjacent >= 0 && adjacent < items.Length ? adjacent : -1;
        if (!MemberShelf.IsSeries(film) || film.Metadata?.CatalogSection == "extras") return fallback;
        if (current.First == null) return fallback;
        long wanted = forward ? (long)current.Last!.Value + 1 : current.First.Value - 1L;
        int best = -1, score = -1;
        var source = current.Metadata;
        for (int i = 0; i < items.Length; i++)
        {
            var other = items[i];
            if ((forward ? other.First : other.Last) != wanted || other.Code.Season != current.Code.Season
                || string.IsNullOrWhiteSpace(other.AssetKey) || other.AssetKey == current.AssetKey) continue;
            var target = other.Metadata;
            int rank = (!string.IsNullOrWhiteSpace(source?.Edition) && source.Edition == target?.Edition ? 4 : 0)
                + (source?.AudioLanguages is { Length: > 0 } audio && target?.AudioLanguages is { } tracks && audio.SequenceEqual(tracks) ? 2 : 0)
                + (current.Quality.Length > 0 && current.Quality == other.Quality ? 1 : 0);
            if (rank > score) { best = i; score = rank; }
        }
        return best;
    }

    public static Episode? NextEpisode(CatalogFilm film, Episode current)
    {
        if (!MemberShelf.IsSeries(film) || film.Variants is not { Length: > 1 } items)
            return null;
        var index = Neighbor(film, items, Array.IndexOf(items, current), true);
        if (index < 0) return null;
        var next = items[index];
        return string.IsNullOrWhiteSpace(next.AssetKey) || next.AssetKey == current.AssetKey ? null : next;
    }

    public static (int Index, string Line) Preferred(Episode[] episodes, Func<string, PlaybackProgress> read, CatalogFilm? film = null)
    {
        var newest = DateTime.MinValue;
        var selection = (ShortEpisode.Expand(film).FirstOrDefault()?.VideoIndex ?? 0, "domestic");
        for (int i = 0; i < episodes.Length; i++)
        {
            var progress = read(episodes[i].AssetKey);
            if (progress.Seconds <= 0 || progress.updated <= newest) continue;
            newest = progress.updated;
            selection = (i, progress.Line);
        }
        return selection;
    }
    public bool WriteFailed { get; private set; }

    public PlaybackProgress(string origin, string? member, string key, string? directory)
    {
        if (string.IsNullOrWhiteSpace(member)) return;
        directory ??= Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "WWP", "Online");
        var id = SHA256.HashData(JsonSerializer.SerializeToUtf8Bytes(new[] { origin, member, key }));
        path = Path.Combine(directory, Convert.ToHexString(id) + ".position");
        try
        {
            if (!File.Exists(path)) return;
            // Older clients stored only the invariant seconds value.
            var fields = File.ReadAllLines(path);
            if (fields.Length > 0 && double.TryParse(fields[0], CultureInfo.InvariantCulture, out var t)
                && double.IsFinite(t) && t > 0 && t < TimeSpan.MaxValue.TotalSeconds)
            {
                Seconds = t;
                updated = File.GetLastWriteTimeUtc(path);
                if (fields.Length > 1 && fields[1] == "international") savedLine = Line = fields[1];
                if (fields.Length > 2 && double.TryParse(fields[2], CultureInfo.InvariantCulture, out var length)
                    && double.IsFinite(length) && length > 0) Duration = length;
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { WriteFailed = true; }
    }

    // Selecting restart must not erase progress if admission or media opening fails.
    public double StartAt(double duration, bool restart, MediaChapter? chapter = null)
    {
        if (restart) return 0;
        if (chapter != null) return chapter.Start >= 0 && chapter.Start < duration ? chapter.Start : 0;
        return Seconds >= duration - .5 ? 0 : Seconds;
    }

    public void UserSeek(double target, double duration)
    {
        // Only an explicit rewind can invalidate a resume point before the first second.
        if (target is >= 0 and < 1) Save(0, duration, ended: true);
    }

    public void Save(double time, double duration, bool ended = false)
    {
        if (path == null || !double.IsFinite(time) || !double.IsFinite(duration) || duration <= 0) return;
        if (ended) time = 0;
        else if (time < 1 || time >= duration - .5) return;
        if (time == Seconds && (time == 0 || (duration == Duration && savedLine == Line))) return;
        try
        {
            if (time == 0) File.Delete(path);
            else
            {
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                var tmp = path + "." + Environment.ProcessId + ".tmp";
                try
                {
                    File.WriteAllLines(tmp, new[] { time.ToString(CultureInfo.InvariantCulture), Line,
                        duration.ToString(CultureInfo.InvariantCulture) });
                    File.Move(tmp, path, true);
                }
                finally { File.Delete(tmp); }
            }
            Seconds = time;
            Duration = duration;
            savedLine = Line;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { WriteFailed = true; }
    }
}
