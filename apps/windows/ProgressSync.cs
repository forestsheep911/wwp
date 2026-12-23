using System.Net;
using System.Net.Http;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace WWP;

internal sealed record ResumeEntry(string AssetKey, string? PublicId, string Name, string Id,
    string? Episode, string Line, double Seconds, double Duration)
{
    [JsonIgnore]
    public string Title => string.IsNullOrWhiteSpace(Episode) || Episode == Name ? Name : $"{Name} · {Episode}";
    public static int[] MatchingIndices(ResumeEntry[] rows, string query)
    {
        var terms = query.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        return Enumerable.Range(0, rows.Length).Where(i =>
        {
            var label = $"{rows[i].Title} {rows[i].Summary}";
            return terms.All(term => term.StartsWith('#') ? term == $"#{i + 1}"
                : label.Contains(term, StringComparison.OrdinalIgnoreCase));
        }).ToArray();
    }

    public static string Clock(double time)
    {
        var seconds = (long)time;
        return (seconds >= 3600 ? $"{seconds / 3600}:" : "") + $"{seconds / 60 % 60:00}:{seconds % 60:00}";
    }
    [JsonIgnore]
    public string Summary => $"{Clock(Seconds)} / {Clock(Duration)}";
}
internal sealed record ProgressSnapshot(string Revision, ResumeEntry[] Entries);

internal sealed partial class CatalogClient
{
    public bool CanSync => CanPlay && CanUseShelf && !string.IsNullOrEmpty(memberId);

    public async Task<ProgressSnapshot> ReadProgress()
    {
        if (!CanSync) throw new PlaybackError("请先登录可播放的会员账号。");
        try
        {
            var snapshot = await Request<ProgressSnapshot>("member/progress");
            if (string.IsNullOrEmpty(snapshot.Revision) || snapshot.Entries is not { Length: <= 50 }
                || snapshot.Entries.Any(x => x == null || string.IsNullOrEmpty(x.Id)
                    || !(x.Seconds >= 1 && x.Seconds < x.Duration - .5 && x.Duration < 1e10)
                    || x.Line is not ("domestic" or "international"))
                || snapshot.Entries.Select(x => x.Id).Distinct().Count() != snapshot.Entries.Length)
                throw new JsonException();
            return snapshot;
        }
        catch (HttpRequestException e) when (e.StatusCode == HttpStatusCode.NotFound)
        {
            throw new PlaybackError("该站点暂不支持进度同步。");
        }
    }

    // Resolve by source ID, never by label or the current order of the episodes.
    public async Task<(CatalogFilm Film, int Index)> ResolveResume(ResumeEntry entry)
    {
        if (!CanSync) throw new PlaybackError("请先登录可播放的会员账号。");
        var film = await GetShelfDetail(new CatalogFilm(entry.AssetKey, entry.Name, entry.PublicId));
        if (film == null || film.AssetKey != entry.AssetKey)
            throw new PlaybackError("原影片已不可用，请在片库重新选择。");
        Episode[] episodes = film.Variants is { Length: > 0 } ? film.Variants : [new Episode(film.AssetKey, film.Name)];
        var index = Array.FindIndex(episodes, e => e.AssetKey == entry.Id);
        if (index < 0 || index != Array.FindLastIndex(episodes, e => e.AssetKey == entry.Id))
            throw new PlaybackError("原片源已不可用，请在片库重新选集。");
        if (!(await ReadProgress()).Entries.Contains(entry))
            throw new PlaybackError("站点进度已更新，请重新打开站点续播。");
        return (film, index);
    }

    internal static string? ResumeLabel(CatalogFilm film, Episode episode, double seconds)
    {
        var video = film.Variants?.FirstOrDefault(x => x.AssetKey == episode.AssetKey);
        if (film.Metadata?.CatalogSection == "extras" && video?.ShortLabel(seconds) is { Length: <= 512 } label)
            return new string(label.Select(c => char.IsControl(c) ? ' ' : c).ToArray());
        return video?.Label;
    }

    private static ResumeEntry Entry(CatalogFilm film, Episode episode, PlaybackProgress progress) =>
        new(film.AssetKey, film.PublicId, film.Name, episode.AssetKey,
            ResumeLabel(film, episode, progress.Seconds),
            progress.Line, progress.Seconds, progress.Duration);

    public async Task PublishProgress(ProgressSnapshot snapshot, CatalogFilm film, Episode episode, PlaybackProgress progress)
    {
        if (!CanSync || progress.WriteFailed || (progress.Seconds > 0 && !progress.CanUpload))
            throw new PlaybackError("请先播放此集，保存有效的本机进度。");
        var changes = new Dictionary<string, ResumeEntry?> {
            [episode.AssetKey] = progress.CanUpload ? Entry(film, episode, progress) : null
        };
        await WriteProgress(snapshot, changes);
        progress.Matched();
    }

    public async Task ClearEpisode(string key, string expected, bool synced, string? directory = null)
    {
        var local = Progress(key, directory);
        if (!CanPlay || local.WriteFailed || local.Stamp != expected || synced != Progress("", directory).AutoEnabled)
            throw new PlaybackError("进度已变化，请重新确认。");
        if (synced)
        {
            var snapshot = await ReadProgress();
            var entry = snapshot.Entries.SingleOrDefault(row => row.Id == key);
            if (entry != null)
            {
                var remote = PlaybackProgress.Fingerprint(entry.Seconds, entry.Duration);
                if (remote != local.Baseline && remote != expected)
                    throw new PlaybackError("站点进度已变化，请先比较本集进度。");
                await WriteProgress(snapshot, new Dictionary<string, ResumeEntry?> { [key] = null });
            }
        }
        local.Adopt(null);
    }

    public async Task<string?> SyncFilm(CatalogFilm film, string? directory = null, bool enable = false)
    {
        if (!CanSync) return null;
        var setting = Progress("", directory);
        if (!enable && !setting.AutoEnabled) return null;
        try
        {
            var snapshot = await ReadProgress();
            if (enable) setting.EnableAuto(true);
            var remote = snapshot.Entries.ToDictionary(x => x.Id);
            var changes = new Dictionary<string, ResumeEntry?>();
            var downloads = new Dictionary<string, PlaybackProgress>();
            var matched = new List<PlaybackProgress>();
            var episodes = film.Variants is { Length: > 0 } ? film.Variants : [new Episode(film.AssetKey, film.Name)];
            string? conflict = null;
            foreach (var episode in episodes)
            {
                var id = episode.AssetKey;
                var local = Progress(id, directory);
                if (local.WriteFailed) throw new PlaybackError("无法读取本机进度。");
                var entry = remote.GetValueOrDefault(id);
                var there = entry == null ? null : PlaybackProgress.Fingerprint(entry.Seconds, entry.Duration);
                var baseline = local.Baseline;
                if (local.Stamp == there)
                {
                    if (baseline != there) matched.Add(local);
                }
                else if (local.Stamp == baseline) downloads[id] = local;
                else if (there == baseline && (local.Seconds == 0 || local.CanUpload))
                {
                    changes[id] = local.CanUpload ? Entry(film, episode, local) : null;
                    matched.Add(local);
                }
                else conflict ??= $"「{episode.Label}」进度有差异，请比较本集进度。";
            }
            if (changes.Count > 0)
            {
                var ordered = changes.OrderByDescending(x => Progress(x.Key, directory).Updated)
                    .ToDictionary(x => x.Key, x => x.Value);
                if (ordered.Values.Count(x => x != null) > 50) return "待同步集数超过 50，请逐集比较。";
                await WriteProgress(snapshot, ordered);
            }
            foreach (var local in matched) local.Matched();
            foreach (var entry in snapshot.Entries.Reverse())
                if (downloads.Remove(entry.Id, out var local)) local.Adopt(entry);
            foreach (var local in downloads.Values) local.Adopt(null);
            return conflict;
        }
        catch (SessionExpired) { throw; }
        catch (PlaybackError error) { return error.Message; }
        catch (Exception)
        {
            return setting.AutoEnabled ? "同步未完成，已保留本机记录。再次打开详情时重试。"
                : "未能开启同步，已保留本机记录。";
        }
    }

    private async Task WriteProgress(ProgressSnapshot snapshot, Dictionary<string, ResumeEntry?> changes)
    {
        var entries = changes.Values.OfType<ResumeEntry>().Concat(
            snapshot.Entries.Where(x => !changes.ContainsKey(x.Id))).Take(50).ToArray();
        try
        {
            var saved = await Request<ProgressSnapshot>("member/progress", new ProgressSnapshot(snapshot.Revision, entries));
            if (!saved.Entries.SequenceEqual(entries)) throw new JsonException();
        }
        catch (HttpRequestException e) when (e.StatusCode == HttpStatusCode.Conflict)
        {
            throw new PlaybackError("站点记录已更新，请重新比较进度。");
        }
    }
}
