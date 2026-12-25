using WWP;
using System.Diagnostics;

static void Check(bool ok)
{
    if (!ok) throw new InvalidOperationException("Catalog check failed");
}
if (args.Contains("--devices"))
{
    var handler = new DeviceHandler();
    using var client = new CatalogClient(handler);
    try { await client.Login("viewer@example.test", "fixture-only"); Check(false); }
    catch (CatalogClient.LimitReached e) {
        Check(e.Limit.Remaining == 1 && e.Limit.Devices.Length == 3);
        await client.Login("viewer@example.test", "fixture-only", replaceDevice: e.Limit.Devices[1].ReplaceDevice);
    }
    var devices = await client.Devices();
    Check(devices.Length == 2 && devices[0].Current && !devices[0].Removable && devices[1].Removable);
    Check(devices[1].Logins.Single().Provider == "password");
    try { await client.RevokeDevice(devices[0]); Check(false); } catch (System.Text.Json.JsonException) { }
    await client.RevokeDevice(devices[1]);
    Check(handler.Deletes == 1);
    try { await client.Devices(); Check(false); }
    catch (SessionExpired error) { Check(error.Notice?.Contains("替换") == true); }
    Console.WriteLine("PASS Windows device registration, history and authenticated remote logout");
    return;
}
if (args.Contains("--series-order"))
{
    Episode FileAt(string key, string label, string quality = "4K", int? number = null, int? end = null) =>
        new(key, label, new(null, number, end, quality, null, null, null, null, null, null, null));
    Episode[] files = [FileAt("low", "S02E01", "1080p"), FileAt("other", "S01E02"),
        FileAt("low2", "第２季 第２話", "1080p"), FileAt("high", "第二季第一集", "2160p"),
        FileAt("high2", "S02E02", "2160"), new("bonus", "花絮"), new("unknown", "第三集"),
        FileAt("gap", "S2E4"), FileAt("merged", "S2E5", "4K", 5, 7), FileAt("end", "2x08")];
    var orderFilm = new CatalogFilm("show", "Series", Metadata: new(null, null, null, null, null, null, "series"), Variants: files);
    Check(PlaybackProgress.NextEpisode(orderFilm, files[0]) == files[2]);
    Check(EpisodePick.Following(orderFilm, files[3], [])?.Video == files[4]);
    Check(PlaybackProgress.NextEpisode(orderFilm, files[4]) == null);
    Check(PlaybackProgress.NextEpisode(orderFilm, files[8]) == files[9]);
    foreach (var query in new[] { "S2E2 4K", "第二季第二话 #5", "２ｘ０２ 2160p" })
        Check(VersionMatch.Search(files, query).Single().Index == 4);
    Check(VersionMatch.Search(files, "S2E6").Single().Index == 8);
    Check(PlaybackProgress.Neighbor(orderFilm, files, 4, false) == 3);
    Check(PlaybackProgress.Neighbor(orderFilm, files, 7, false) == -1);
    Check(PlaybackProgress.Neighbor(orderFilm, files, 9, false) == 8);
    Check(PlaybackProgress.Neighbor(orderFilm with { Metadata = null }, files, 0, true) == 1);
    Check(PlaybackProgress.Neighbor(orderFilm with { Metadata = orderFilm.Metadata! with { CatalogSection = "extras" } }, files, 0, true) == 1);
    Check(new Episode("a", "第二季第一百零二集").First == 102);
    foreach (var label in new[] { "第十十集", "第一集 花絮", "第二季第一集第二集", "S02E00", "1080p" })
        Check(new Episode("bad", label).First == null);
    Check(FileAt("b", "S02E03", "4K", 6).First == 6);
    Console.WriteLine("PASS mixed seasons, reordered copies, gaps, merged ranges and original indexes");
    return;
}
if (args.Contains("--windows-access") || args.Contains("--windows-restore"))
{
    Check(CatalogClient.Area(["extras", "BL"]) == "BL 短剧");
    Check(CatalogClient.Area(["bl", "18+"]) == "成人专区");
    Check(CatalogClient.Area(["extras"]) == "" && CatalogClient.Area(["private"]) == "unknown");
    const string origin = "http://127.0.0.1:18567";
    CatalogClient.StoredLogin saved;
    using (var first = new CatalogClient(origin))
    {
        await first.Login("viewer@example.test", "fixture-only");
        Check(first.Areas.SequenceEqual(["BL 短剧"]));
        saved = first.ExportLogin() ?? throw new InvalidOperationException();
        Check(saved.MemberId != null);
    }
    using var client = new CatalogClient(origin);
    foreach (var invalid in new[] { saved with { Passcode = true }, saved with { Origin = CatalogClient.Home }, saved with { ExpiresUtc = DateTime.UtcNow } })
    {
        try { await client.RestoreLogin(invalid, default); Check(false); }
        catch (SessionExpired) { }
    }
    var windowsRestore = args.Contains("--windows-restore");
    if (windowsRestore)
    {
        using var transient = new CatalogClient(origin);
        await transient.RestoreLogin(saved, default);
        Check(transient.ExportLogin()?.MemberId == saved.MemberId && transient.Areas.SequenceEqual(["BL 短剧"]));
    }
    using (var held = new CatalogClient(origin))
    {
        try { await held.RestoreLogin(saved, default); Check(false); }
        catch (CatalogClient.LoginWait wait)
        {
            Check(wait.SecondsLeft == (windowsRestore ? 2 : 1));
            Check(held.AccountKey == null && !held.CanPlay);
            await Task.Delay(TimeSpan.FromSeconds(wait.SecondsLeft));
            Check(wait.SecondsLeft == 0);
        }
    }
    await client.RestoreLogin(saved, default);
    Check(client.Areas.SequenceEqual(["BL 短剧"]));
    await client.Logout();
    using var secondViewer = new CatalogClient(origin);
    await secondViewer.Login("viewer@example.test", "fixture-only");
    Check(secondViewer.Areas.Length == 0);
    await secondViewer.Logout();
    return;
}
if (args.Contains("--grant-retry"))
{
    foreach (var scenario in new[] { "once", "twice", "cancel", "limited", "denied", "renewal", "logout" })
    {
        using var stop = new CancellationTokenSource();
        var handler = new GrantHandler(scenario, stop);
        using var client = new CatalogClient(handler);
        await client.Login("viewer@example.test", "fixture-only", stop.Token);
        var grant = client.Direct("demo/episode", stop.Token, retryInterrupted: scenario != "renewal");
        if (scenario == "logout") await client.Logout();
        try
        {
            var address = await grant;
            Check(scenario == "once" && address.Host == "example.test");
        }
        catch (OperationCanceledException) when (scenario == "cancel" && stop.IsCancellationRequested) { }
        catch (PlaybackError error) when (scenario is not ("once" or "cancel"))
        {
            Check(error.Retryable == (scenario is "twice" or "renewal" or "limited"));
            if (scenario == "limited")
            {
                Check(client.PlaybackDelay is > 0 and <= 10000);
                try { await client.Direct("demo/episode"); Check(false); }
                catch (PlaybackError held) { Check(held.Retryable && handler.Attempts == 1); }
            }
        }
        Check(handler.Attempts == (scenario is "once" or "twice" ? 2 : 1));
    }
    Console.WriteLine("Grant retry checks passed");
    return;
}
if (args.Contains("--confirmation-transport"))
{
    const string origin = "http://127.0.0.1:18567";
    using (var interrupted = new CatalogClient(origin))
    {
        try { await interrupted.Login("viewer@example.test", "fixture-only"); Check(false); }
        catch (HttpRequestException) { }
        Check(interrupted.AccountKey == null && interrupted.ExportLogin() == null);
    }
    using var retry = new CatalogClient(origin);
    Check(await retry.Login("viewer@example.test", "fixture-only") == "测试观众");
    await retry.Logout();
    return;
}
if (args.Contains("--confirmation"))
{
    using (var stop = new CancellationTokenSource())
    {
        var handler = new ConfirmationHandler("post", stop);
        using var client = new CatalogClient(handler);
        try { await client.Login("  ", "fixture-only"); Check(false); } catch (ArgumentException) { }
        try { await client.Login("viewer@example.test", ""); Check(false); } catch (ArgumentException) { }
        var old = new CatalogClient.StoredLogin(CatalogClient.Home, "fixture", DateTime.UtcNow.AddDays(1), true);
        var legacy = System.Text.Json.JsonSerializer.Deserialize<CatalogClient.StoredLogin>(System.Text.Json.JsonSerializer.Serialize(old))!;
        try { await client.RestoreLogin(legacy, default); Check(false); } catch (SessionExpired) { }
        Check(!System.Text.Json.JsonSerializer.Serialize(old with { Passcode = false }).Contains("Passcode"));
        Check(handler.Posts == 0 && handler.Checks == 0);
    }
    foreach (var (bound, email, allowed) in new (string?, bool?, bool)[] {
        (null, true, true), (null, null, false), (null, false, false),
        ("a", true, true), ("a", null, true), ("a", false, false), ("b", true, false)
    })
    {
        using var client = new CatalogClient(new RestoreHandler(email));
        var saved = new CatalogClient.StoredLogin(CatalogClient.Home, "fixture", DateTime.UtcNow.AddDays(1), MemberId: bound);
        try { await client.RestoreLogin(saved, default); Check(allowed); }
        catch (SessionExpired) { Check(!allowed); }
        Check(allowed ? client.ExportLogin()?.MemberId == "a" :
            client.AccountKey == null && client.ExportLogin() == null && !client.CanPlay);
    }
    foreach (var scenario in new[] { "wrongPassword", "rejectedCheck" })
    {
        using var stop = new CancellationTokenSource();
        var handler = new ConfirmationHandler(scenario, stop);
        using var client = new CatalogClient(handler);
        try { await client.Login("viewer@example.test", "fixture-only"); Check(false); }
        catch (Exception error)
        {
            string hint = CatalogClient.LoginFailure(error);
            Check(scenario == "wrongPassword" ? hint.Contains("邮箱或密码") : hint.Contains("确认登录状态") && !hint.Contains("密码"));
        }
        Check(handler.Posts == 1 && handler.Checks == (scenario == "wrongPassword" ? 0 : 1));
        Check(client.AccountKey == null && client.ExportLogin() == null);
    }
    var timeout = CatalogClient.LoginFailure(new HttpRequestException("private", null, System.Net.HttpStatusCode.GatewayTimeout));
    Check(timeout.Contains("影库响应超时") && !timeout.Contains("private"));
    Check(CatalogClient.LoginFailure(new TaskCanceledException()) == timeout);
    Check(CatalogClient.LoginFailure(new HttpRequestException("private", null, System.Net.HttpStatusCode.TooManyRequests)).Contains("频繁"));
    foreach (var code in new[] { 400, 403, 429, 500, 502, 503, 504 })
    {
        var hint = CatalogClient.LoginFailure(new HttpRequestException("private", null, (System.Net.HttpStatusCode)code));
        Check(!hint.Contains("家庭站") && !hint.Contains("云端站") && !hint.Contains("连接设置") && !hint.Contains("private"));
    }
    foreach (var scenario in new[] { "postHold", "restoreHold", "restore408" })
    {
        using var stop = new CancellationTokenSource();
        var handler = new ConfirmationHandler(scenario, stop);
        using var client = new CatalogClient(handler);
        var saved = new CatalogClient.StoredLogin(CatalogClient.Home, "fixture", DateTime.UtcNow.AddDays(1), MemberId: "a");
        try
        {
            if (scenario == "postHold") await client.Login("viewer@example.test", "fixture-only");
            else await client.RestoreLogin(saved, default);
            Check(scenario == "restore408" && handler.Checks == 2 && client.ExportLogin()?.MemberId == "a");
        }
        catch (CatalogClient.LoginWait wait)
        {
            Check(scenario != "restore408" && wait.SecondsLeft == 2);
            await Task.Delay(2100);
            Check(wait.SecondsLeft == 0);
            Check(handler.Checks == (scenario == "postHold" ? 0 : 1));
        }
        Check(handler.Posts == (scenario == "postHold" ? 1 : 0) && handler.Logouts == 0);
    }
    foreach (var scenario in new[] { "drop", "gateway", "twice", "limited", "later", "cancel", "post", "missingId", "unknownRole", "blankToken" })
    {
        using var stop = new CancellationTokenSource();
        var handler = new ConfirmationHandler(scenario, stop);
        using var client = new CatalogClient(handler);
        try
        {
            var name = await client.Login("viewer@example.test", "fixture-only", stop.Token);
            Check(name == "viewer" && scenario is "drop" or "gateway");
        }
        catch (HttpRequestException) when (scenario is "twice" or "limited" or "later" or "post") { }
        catch (OperationCanceledException) when (scenario == "cancel" && stop.IsCancellationRequested) { }
        catch (System.Text.Json.JsonException) when (scenario is "missingId" or "unknownRole" or "blankToken")
        {
            Check(client.AccountKey == null && !client.CanPlay && client.ExportLogin() == null);
        }
        Check(handler.Logouts == (scenario is "missingId" or "unknownRole" or "blankToken" or "twice" or "limited" or "later" or "cancel" ? 1 : 0));
        Check(handler.Posts == 1 && handler.Checks == (scenario switch {
            "post" => 0, "drop" or "gateway" or "twice" => 2, _ => 1 }));
    }
    Console.WriteLine("Confirmation checks passed");
    return;
}
if (args.Contains("--bl"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("bl@example.test", "fixture-only");
    Check(device.CanBrowseExtras && device.StartsWithExtras);
    bool zones = args.Contains("--windows-zones");
    CatalogFilm Only(CatalogPage page, string area) => page.Results.Single(film => device.VisibleIn(film, area));
    var firstPage = await device.List("", channel: "extras", view: "recent");
    if (zones) Check(Only(firstPage, "").AssetKey == "ordinary");
    var shortFilm = Only(firstPage, "BL 短剧");
    Check(shortFilm.Info.Contains("BL 短剧"));
    var hit = Only(await device.List("lake", channel: "extras"), "BL 短剧");
    Check(hit.AssetKey == shortFilm.AssetKey);
    var detail = await device.GetDetail(hit);
    Check(device.VisibleIn(detail, "BL 短剧") && !device.VisibleIn(detail, ""));
    var shorts = ShortEpisode.Expand(detail);
    Check(shorts.Select(x => x.Number).SequenceEqual(new int?[] { 1, 26, 27, 29 }));
    Check(ShortEpisode.Search(shorts, "2").Length == 0);
    var target = shorts[ShortEpisode.Search(shorts, "27").Single().Index];
    Check(target == shorts[ShortEpisode.Search(shorts, "湖心").Single().Index]);
    Check(target.VideoIndex == 1 && target.Start == 11.5);
    Check(ShortEpisode.Expand(detail with { Metadata = null }).Length == 0);
    var videos = detail.Variants!;
    var intro = videos[1] with { Metadata = videos[1].Metadata! with {
        Chapters = System.Text.Json.JsonSerializer.SerializeToElement(new[] {
            new { episodeNumber = 27, startSeconds = 11.5 },
            new { episodeNumber = 26, startSeconds = 3.0 }
        })
    }};
    Episode[] introVideos = [videos[0], intro, videos[2]];
    var introFilm = detail with { Variants = introVideos };
    var introRows = ShortEpisode.Expand(introFilm);
    Check(CatalogClient.ResumeLabel(introFilm, intro, 1) == "第 26 集");
    Check(ShortEpisode.Current(introRows, introVideos, intro, 0)?.Start == 3);
    Check(ShortEpisode.Adjacent(introRows, introVideos, intro, 1, true)?.Part?.Number == 27);
    Check(ShortEpisode.Adjacent(introRows, introVideos, intro, 1, false)?.Part?.Number == 1);
    Check(ShortEpisode.Current(introRows, introVideos, intro, 11.49)?.Number == 26);
    Check(ShortEpisode.Current(introRows, introVideos, intro, 11.5)?.Number == 27);
    Check(ShortEpisode.Current(introRows, introVideos, new Episode("missing", "已移除"), 0) == null);
    var reordered = detail with { Variants = [videos[2], videos[0], videos[1]] };
    var orderedRows = ShortEpisode.Expand(reordered);
    var fromFirst = EpisodePick.Following(reordered, videos[0], orderedRows)!;
    Check(fromFirst.Part?.Number == 26 && fromFirst.Video == videos[1]);
    Check(EpisodePick.Following(reordered, videos[1], orderedRows)?.Part?.Number == 29);
    Check(EpisodePick.Following(reordered, videos[2], orderedRows) == null);
    Check(EpisodePick.Following(reordered, new Episode("removed", "已移除"), orderedRows) == null);
    Check(CatalogClient.ResumeLabel(detail, videos[0], 3) == "第 1 集");
    Check(CatalogClient.ResumeLabel(detail, videos[1], 11.49) == "第 26 集");
    Check(CatalogClient.ResumeLabel(detail, videos[1], 11.5) == "第 27 集 · 湖心");
    Check(CatalogClient.ResumeLabel(detail with { Metadata = null }, videos[1], 14) == videos[1].Label);
    var switching = Environment.GetEnvironmentVariable("WWP_BL_SWITCH") == "1";
    foreach (var number in switching ? new[] { 27, 1, 27 } : new[] { 27 })
    {
        var choice = shorts.Single(row => row.Number == number).Pick(videos);
        var key = choice.Video.AssetKey;
        Check(choice.Part!.Start == (number == 27 ? 11.5 : 0));
        await using var bridge = new MediaBridge(await device.Direct(key), null, token => device.Direct(key, token));
        var uri = await bridge.Start(default);
        var hash = await FrameHash(uri.AbsoluteUri, choice.Part.Start.ToString(System.Globalization.CultureInfo.InvariantCulture));
        if (switching && number == 27)
        {
            var earlier = shorts.Single(row => row.Number == 26).Pick(videos);
            Check(earlier.SameVideo(choice.Video) && earlier.Part!.Start == 0);
            Check(!shorts.First().Pick(videos).SameVideo(choice.Video));
            Check(hash != await FrameHash(uri.AbsoluteUri, "0"));
        }
    }
    if (Environment.GetEnvironmentVariable("WWP_BL_RESUME") == "1")
    {
        var video = videos[1];
        var checkpoint = Directory.CreateTempSubdirectory("wwp-shorts-");
        try
        {
            var saved = device.Progress(video.AssetKey, checkpoint.FullName);
            PlaybackProgress ReadShort(string asset) => device.Progress(asset, checkpoint.FullName);
            Check(PlaybackProgress.Preferred(reordered.Variants!, ReadShort, reordered).Index == 1);
            Check(PlaybackProgress.Preferred(reordered.Variants!, ReadShort, reordered with { Metadata = null }).Index == 0);
            saved.Save(14, 24);
            Check(PlaybackProgress.Preferred(reordered.Variants!, ReadShort, reordered).Index == 2);
            Check(saved.StartAt(24, false, new MediaChapter(fromFirst.Part!.Label, fromFirst.Part.Start)) == 0);
            Check(saved.Seconds == 14);
            var position = device.Progress(video.AssetKey, checkpoint.FullName).StartAt(24, false);
            Check(position == 14 && CatalogClient.ResumeLabel(detail, video, position) == "第 27 集 · 湖心");
            await using var bridge = new MediaBridge(await device.Direct(video.AssetKey), null, token => device.Direct(video.AssetKey, token));
            var uri = await bridge.Start(default);
            await FrameHash(uri.AbsoluteUri, position.ToString(System.Globalization.CultureInfo.InvariantCulture));
            if (Environment.GetEnvironmentVariable("WWP_BL_NEXT") == "1")
            {
                var same = ShortEpisode.Adjacent(shorts, videos, video, 11.49, true)!;
                Check(same.SameVideo(video) && same.Part?.Number == 27 && same.Part.Start == 11.5);
                var last = ShortEpisode.Adjacent(shorts, videos, video, position, true)!;
                Check(!last.SameVideo(video) && last.Part?.Number == 29);
                Check(ShortEpisode.Adjacent(shorts, videos, last.Video, last.Part!.Start, true) == null);
                var key = last.Video.AssetKey;
                await using var nextBridge = new MediaBridge(await device.Direct(key), null, token => device.Direct(key, token));
                await FrameHash((await nextBridge.Start(default)).AbsoluteUri, last.Part.Start.ToString(System.Globalization.CultureInfo.InvariantCulture));
                if (Environment.GetEnvironmentVariable("WWP_BL_DETAIL") == "1")
                {
                    Check(ShortEpisode.Adjacent(shorts, videos, videos[0], 0, false) == null);
                    Check(ShortEpisode.Adjacent(shorts, videos, videos[0], 0, true)?.Part?.Number == 26);
                    Check(ShortEpisode.Adjacent(shorts, videos, video, position, false)?.Part?.Number == 26);
                    var back = ShortEpisode.Adjacent(shorts, videos, last.Video, 3, false)!;
                    Check(back == same);
                    var previousKey = back.Video.AssetKey;
                    await using var previousBridge = new MediaBridge(await device.Direct(previousKey), null, token => device.Direct(previousKey, token));
                    var previousUri = await previousBridge.Start(default);
                    var offset = back.Part!.Start.ToString(System.Globalization.CultureInfo.InvariantCulture);
                    var reference = await FrameHash(previousUri.AbsoluteUri, offset);
                    Check(reference != await FrameHash(previousUri.AbsoluteUri, "0"));
                    if (Environment.GetEnvironmentVariable("WWP_BL_REPLAY") == "1")
                    {
                        var replay = ShortEpisode.Current(shorts, videos, video, position)!;
                        Check(replay.Number == 27 && ShortEpisode.Current(shorts, videos, video, 11.49)?.Start == 0);
                        var start = saved.StartAt(24, false, new MediaChapter(replay.Label, replay.Start));
                        Check(start == 11.5 && saved.Seconds == 14);
                        await using var replayBridge = new MediaBridge(await device.Direct(previousKey), null, token => device.Direct(previousKey, token));
                        var replayUri = await replayBridge.Start(default);
                        Check(await FrameHash(replayUri.AbsoluteUri, start.ToString(System.Globalization.CultureInfo.InvariantCulture)) == reference);
                    }
                }
            }
        }
        finally { checkpoint.Delete(true); }
    }
    await device.Logout();
    Check(!device.CanBrowseExtras && !device.StartsWithExtras);
    await device.Login("mixed@example.test", "fixture-only");
    Check(device.CanBrowseExtras && !device.StartsWithExtras);
    var homePage = await device.List("");
    var searchPage = await device.List("lake");
    if (zones)
    {
        Check(Only(homePage, "").AssetKey == "ordinary");
        var sparse = searchPage.Results.Single(x => x.AssetKey == shortFilm.AssetKey);
        Check(sparse.Metadata != null && sparse.Metadata.AccessGroups == null);
        Check(Only(searchPage, "").AssetKey == "ordinary" && !device.VisibleIn(sparse, "BL 短剧"));
        Check(CatalogClient.Area(["ＢＬ"]) == "BL 短剧" && CatalogClient.Area([null!]) == "unknown");
    }
    var extrasPage = await device.List("", channel: "extras", view: "recent");
    Check(Only(extrasPage, "BL 短剧").Info.Contains("BL 短剧"));
    if (zones)
    {
        Check(Only(extrasPage, "").AssetKey == "ordinary");
        var cached = Only(searchPage, "");
        await device.RefreshShelf();
        var shelf = device.Shelf!.Entries;
        Check(shelf.Single(x => device.VisibleIn(x.Result, "")).AssetKey == "safe-film");
        Check(shelf.Single(x => device.VisibleIn(x.Result, "BL 短剧")).AssetKey == "ordinary");
        Check(!device.VisibleIn(cached, "") && !device.VisibleIn(shortFilm, "BL 短剧"));
        Console.WriteLine("Shelf restrictions hid stale search results and conflicting private labels");
    }
    await device.Logout();
    await device.Login("readonly@example.test", "fixture-only");
    Check(!device.CanBrowseExtras && !device.StartsWithExtras);
    if (zones) Check(device.VisibleIn(shortFilm with { Metadata = shortFilm.Metadata! with { AccessGroups = [] } }, ""));
    var plainPage = await device.List("");
    if (zones) Check(Only(plainPage, "").AssetKey == "public-film" && !device.VisibleIn(shortFilm, "BL 短剧"));
    await device.Logout();
    return;
}
if (args.Contains("--slow-grant"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("viewer@example.test", "fixture-only");
    const string key = "demo/episode";
    using var cancel = new CancellationTokenSource(TimeSpan.FromSeconds(6));
    try { await device.Direct(key, cancel.Token); throw new Exception("Expected cancellation"); }
    catch (OperationCanceledException) when (cancel.IsCancellationRequested) { }
    await using (var bridge = new MediaBridge(await device.Direct(key), null, token => device.Direct(key, token)))
    {
        var uri = await bridge.Start(default);
        await FrameHash(uri.AbsoluteUri, "3");
    }
    await device.Logout();
    return;
}
if (args.Contains("--login-recovery"))
{
    int last = Environment.GetEnvironmentVariable("WWP_CANCEL_LOGIN") == "1" ? 6 : 5;
    for (int attempt = 1; attempt <= last; attempt++)
    {
        using var loginClient = new CatalogClient("http://127.0.0.1:18567");
        using var cancel = new CancellationTokenSource();
        if (attempt == 5 && last == 6) cancel.CancelAfter(TimeSpan.FromSeconds(6));
        try
        {
            var name = await loginClient.Login("viewer@example.test", "fixture-only", cancel.Token);
            Check(attempt == last && name == "测试观众");
            await loginClient.Logout();
        }
        catch (OperationCanceledException) when (cancel.IsCancellationRequested) { }
        catch (SessionExpired) when (attempt is 2 or 4) { }
        catch (HttpRequestException e) when ((attempt == 1 && (int?)e.StatusCode == 400) ||
            (attempt == 3 && (int?)e.StatusCode == 429)) { }
    }
    Console.WriteLine("Login failures, cold start and logout passed");
    return;
}
if (args.Contains("--waiting"))
{
    var display = new PlaybackDisplay();
    Check(!display.ShouldRefresh(0, true, 0));
    Check(display.ShouldRefresh(500, true, .5));
    Check(!display.ShouldRefresh(1000, true, 1));
    Check(!display.ShouldRefresh(5500, true, 1));
    Check(display.ShouldRefresh(6000, true, 1.5));
    Check(!display.ShouldRefresh(6500, false, 1.5));
    Check(!display.ShouldRefresh(7000, true, 1.5));
    Check(display.ShouldRefresh(7500, true, 2));
    Check(!display.ShouldRefresh(13000, true, 0));
    Check(!display.ShouldRefresh(13500, true, double.NaN));
    var wait = new PlaybackWait(100);
    Check(wait.Update(1099, true, null, false) == null);
    Check(wait.Update(1100, true, null, false) == "正在载入影片…");
    Check(wait.Update(8100, true, null, false) == "缓冲较慢，已等 8 秒");
    Check(wait.Update(8200, true, 3600, true) != null);
    Check(wait.Update(8700, true, 3600.5, false) == null);
    Check(wait.Update(9200, true, 3600.5, false) == null);
    Check(wait.Update(9700, true, 3600.5, false) == "正在缓冲…");
    Check(wait.Update(16700, true, 3600.5, true) == "缓冲较慢，已等 8 秒");
    Check(wait.Update(17700, true, 3600.5, true) == "缓冲较慢，已等 9 秒");
    Check(wait.Update(17750, true, 3601, false) == null);
    Check(wait.Update(18750, true, 3601, true) == "正在缓冲…");
    Check(wait.Update(18800, false, 3601, true) == null);
    Check(wait.Update(58300, false, 3601, true) == null);
    Check(wait.Update(58400, true, 3601, true) == null);
    Check(wait.Update(58900, true, 3601.5, false) == null);
    Check(wait.Update(60000, true, 3510, true) == null);
    Check(wait.Update(61000, true, 3510, true) == "正在缓冲…");
    Check(wait.Update(61100, false, 3510, true) == null);
    Check(wait.Update(90000, true, 3510, true) == null);
    var opening = new PlaybackWait(0);
    opening.Update(30000, true, null, false);
    Check(opening.TimedOut && opening.Position == null);
    Check(opening.TimeoutMessage.Contains("载入超时"));
    var resume = new PlaybackWait(0);
    resume.Seek(3602);
    Check(resume.Update(12000, true, 0, false) == "正在定位播放进度，已等 12 秒");
    resume.Update(29999, true, 0, true);
    Check(!resume.TimedOut && resume.Position == 3602);
    resume.Update(30000, true, 0, true);
    Check(resume.TimedOut && resume.Position == 3602);
    Check(resume.TimeoutMessage.Contains("定位播放进度超时"));
    var stream = new PlaybackWait(0);
    stream.Seek(3598);
    stream.Update(8000, true, 3599, false);
    stream.Update(10000, true, 3601, false);
    stream.Update(39999, true, 0, true);
    Check(!stream.TimedOut && stream.Position == 3601);
    stream.Update(40000, true, 0, true);
    Check(stream.TimedOut && stream.Position == 3601);
    Check(stream.TimeoutMessage.Contains("缓冲超时"));
    stream.Seek(15, 41000);
    Check(stream.Update(71000, true, 0, true) != null && stream.TimedOut &&
        stream.Position == 15 && stream.TimeoutMessage.Contains("定位播放进度超时"));
    var jump = new PlaybackWait(0);
    jump.Seek(0);
    jump.Update(1000, true, 12, false);
    jump.Seek(3602.5, 2000);
    jump.Update(2300, true, 12, true);
    Check(jump.Position == 3602.5);
    jump.Update(2600, true, 12.2, false);
    Check(jump.Position == 3602.5);
    jump.Update(32000, true, 12.2, true);
    Check(jump.TimedOut && jump.Position == 3602.5);
    jump.Seek(6, 33000);
    jump.Update(33500, true, 3602.5, false);
    Check(jump.Position == 6);
    jump.Update(34000, true, 6.5, false);
    Check(!jump.TimedOut && jump.Position == 6.5 && jump.TimeoutMessage.Contains("缓冲超时"));
    wait.Seek(0, 119000);
    wait.Update(120000, true, 0, true);
    Check(!wait.TimedOut && wait.Position == 0);
    wait.Update(200000, false, 0, true);
    Check(!wait.TimedOut);
    Console.WriteLine("Playback waiting checks passed");
    return;
}
if (args.Contains("--bookmarks"))
{
    const string legacy = """
        {"Files":["a/1.mp4","b/1.mp4"],"Stars":["a/1.mp4"],"Positions":{"a/1.mp4":4.5},"LastPlayed":{"a/1.mp4":77}}
        """;
    var library = LibraryState.Read(legacy);
    var first = new Film("第一集", "a/1.mp4", "", false);
    var second = first with { File = "b/1.mp4" };
    var sample = first with { File = "scene0.mp4", Sample = true };
    Check(library.Marks(first).Count == 0 && library.Positions[first.Key] == 4.5);
    Check(LibraryState.BookmarkSecond(5.999, 24) == 5 && LibraryState.BookmarkSecond(0, 24) == 0);
    foreach (var value in new[] { -1.0, double.NaN, double.NegativeInfinity, 24, 24.5, double.PositiveInfinity })
        Check(LibraryState.BookmarkSecond(value, 24) == null);
    Check(LibraryState.BookmarkSecond(1, double.PositiveInfinity) == null);
    Check(library.EditBookmark(first, -1, true) == null);
    var saved = library.EditBookmark(first, 12, true)!.EditBookmark(first, 5, true)!
        .EditBookmark(second, 9, true)!.EditBookmark(sample, 0, true)!;
    Check(library.Bookmarks.Count == 0 && saved.EditBookmark(first, 5, true) == null);
    var reopened = LibraryState.Read(System.Text.Json.JsonSerializer.Serialize(saved));
    Check(reopened.Marks(first).SequenceEqual([5,12]) && reopened.Marks(second).SequenceEqual([9])
        && reopened.Marks(sample).SequenceEqual([0]));
    Check(reopened.AdjacentBookmark(first, 5.9, 24, false) == null);
    Check(reopened.AdjacentBookmark(first, 5.9, 24, true) == 12);
    Check(reopened.AdjacentBookmark(first, 12, 24, false) == 5);
    Check(reopened.AdjacentBookmark(first, 12, 24, true) == null);
    Check(reopened.AdjacentBookmark(first, 5, 12, true) == null);
    Check(reopened.AdjacentBookmark(first, double.NaN, 24, false) == null);
    var unmarked = first with { File = "other.mp4" };
    Check(reopened.Visible([first, second, sample, unmarked], "bookmarks", []).SequenceEqual([first, second, sample]));
    Check(reopened.Visible([first, second, sample, unmarked], "bookmarks", ["b", "MP4"]).SequenceEqual([second]));
    Check(reopened.Visible([first, second, sample], "resume", []).SequenceEqual([first]));
    Check(reopened.Visible([first, second, sample], "stars", []).SequenceEqual([first]));
    var restart = new LocalQueue([first, second], first, fromBeginning: true);
    Check(restart.TakeStart(reopened, 24) == 0 && restart.TakeStart(reopened, 24) == 4.5);
    var snapshot = LibraryState.Read(System.Text.Json.JsonSerializer.Serialize(reopened));
    LocalQueue.SavePosition(snapshot, second, 8, 24, false);
    var skipped = new LocalQueue([first, second], first, fromBeginning: true);
    Check(skipped.Select(1) && skipped.TakeStart(snapshot, 24) == 8);
    var cleared = LibraryState.Read(System.Text.Json.JsonSerializer.Serialize(snapshot.WithoutProgress(first)!));
    Check(!cleared.Positions.ContainsKey(first.Key) && !cleared.LastPlayed.ContainsKey(first.Key)
        && cleared.WithoutProgress(first) == null && snapshot.Positions[first.Key] == 4.5 && snapshot.LastPlayed[first.Key] == 77);
    Check(cleared.Files.Contains(first.File) && cleared.Stars.Contains(first.Key) && cleared.Marks(first).SequenceEqual([5,12])
        && cleared.Marks(sample).SequenceEqual([0]) && cleared.Marks(second).SequenceEqual([9])
        && cleared.Positions[second.Key] == 8 && cleared.Visible([first, second], "resume", []).SequenceEqual([second]));
    Console.WriteLine("Restart and selective progress clearing passed");
    var direct = new LocalQueue([first, second], first, 12);
    Check(direct.TakeStart(reopened, 24) == 12 && reopened.Positions[first.Key] == 4.5);
    Check(direct.TakeStart(reopened, 24) == 4.5);
    var switched = new LocalQueue([first, second], first, 12);
    Check(switched.Select(1) && switched.TakeStart(reopened, 24) == 0);
    var stale = new LocalQueue([first], first, 12);
    Check(stale.TakeStart(reopened, 12) == null && stale.TakeStart(reopened, 12) == 4.5);
    Check(new LocalQueue([first], first, 10).TakeStart(reopened, 24) == null);
    Check(new LocalQueue([sample], sample, 0).TakeStart(reopened, 24) == 0);
    Console.WriteLine("Library bookmark start passed: search, filter, one-shot seek, retry, stale marks and switching");
    reopened.Subtitles[first.Key] = CaptionPreference.Off;
    reopened = LibraryState.Read(System.Text.Json.JsonSerializer.Serialize(reopened));
    var moved = first with { File = "c/new.mp4" };
    Check(reopened.Relink(first.File, moved.File, 12) == null);
    Check(reopened.Relink(first.File, second.File, 24) == null);
    var updated = reopened.Relink(first.File, moved.File, 24)!;
    Check(reopened.Marks(first).Count == 2 && updated.Marks(first).Count == 0);
    Check(updated.Subtitles[moved.Key] == CaptionPreference.Off && !updated.Subtitles.ContainsKey(first.Key)
        && reopened.Subtitles.ContainsKey(first.Key));
    Check(updated.Marks(moved).SequenceEqual([5,12]) && updated.Stars.Contains(moved.Key)
        && updated.LastPlayed[moved.Key] == 77 && updated.Positions[moved.Key] == 4.5);
    LocalQueue.SavePosition(updated, moved, 24, 24, true);
    Check(updated.Positions[moved.Key] == 0 && updated.Marks(moved).Count == 2);
    var deleted = updated.EditBookmark(moved, 5, false)!;
    Check(updated.Marks(moved).Count == 2 && deleted.Marks(moved).SequenceEqual([12]));
    Check(deleted.EditBookmark(moved, 12, false)!.Bookmarks.Count == 2);
    Check(deleted.EditBookmark(moved, 5, false) == null);
    var removed = deleted.WithoutFilm(moved)!;
    Check(removed.Subtitles.Count == 0);
    Check(!removed.Files.Contains(moved.File) && !removed.Positions.ContainsKey(moved.Key)
        && !removed.Stars.Contains(moved.Key) && !removed.LastPlayed.ContainsKey(moved.Key)
        && removed.Marks(moved).Count == 0 && removed.Marks(second).Single() == 9 && removed.Marks(sample).Single() == 0);
    Check(removed.WithoutFilm(sample) == null && removed.WithoutFilm(moved) == null);
    foreach (var bad in new[] { """{"Bookmarks":null}""", """{"Bookmarks":{"x":null}}""", """{"Bookmarks":{"x":[-1]}}""" })
    {
        try { LibraryState.Read(bad); Check(false); }
        catch (System.Text.Json.JsonException) {}
    }
    Console.WriteLine("Bookmarks passed: legacy upgrade, invalid state, edit isolation, deduplication, navigation, resume, relink and removal");
    return;
}
if (args.Contains("--queue"))
{
    var one = new Film("第一集", "season1/1.mp4", "", false);
    var two = new Film("第二集", "season1/2.mp4", "", false);
    var three = new Film("第一集", "season2/1.mp4", "", false);
    var demo = new Film("第一集", "scene0.mp4", "", true);
    var visible = new List<Film> { three, demo, one, two };
    var queue = new LocalQueue(visible, one);
    Check(queue.Index == 1 && queue.Current == one && queue.HasPrevious && queue.HasNext);
    Check(new LocalQueue(visible, demo).Items.SequenceEqual(new[] { demo }));
    visible.Clear();
    Check(queue.Items.SequenceEqual(new[] { three, one, two }));
    Check(!queue.Automatic && !queue.AdvanceAfterEnd() && queue.Current == one);
    Check(!queue.Select(-1) && !queue.Select(3) && !queue.Select(1) && queue.Index == 1);
    var library = new LibraryState();
    LocalQueue.SavePosition(library, queue.Current, 11.5, 24, false);
    Check(queue.Select(0) && !queue.HasPrevious && queue.Current == three);
    LocalQueue.SavePosition(library, queue.Current, 8, 24, false);
    LocalQueue.SavePosition(library, demo, 3, 24, false);
    Check(library.Positions.Count == 3 && library.LastPlayed.Count == 3);
    Check(library.Positions[one.Key] == 11.5 && library.Positions[three.Key] == 8);
    LocalQueue.SavePosition(library, three, double.NaN, 24, false);
    Check(library.Positions[three.Key] == 8);
    queue.Automatic = true;
    LocalQueue.SavePosition(library, queue.Current, 23, 24, true);
    Check(queue.AdvanceAfterEnd() && queue.Current == one && library.Positions[three.Key] == 0);
    Check(LocalQueue.Resume(library.Positions[queue.Current.Key], 24) == 11.5);
    Check(LocalQueue.Resume(11.5, 10) == 0 && LocalQueue.Resume(23.5, 24) == 0);
    Check(queue.AdvanceAfterEnd() && queue.Current == two && !queue.HasNext);
    Check(!queue.AdvanceAfterEnd() && queue.Current == two);
    var single = new LocalQueue([one], two) { Automatic = true };
    Check(single.Current == two && single.Items.Count == 1 && !single.AdvanceAfterEnd());
    Check(!new LocalQueue(queue.Items, one).Automatic);
    Console.WriteLine("Local queue passed: snapshot, sample isolation, bounds, per-file resume, completion, auto advance and final stop");
    return;
}
if (args.Contains("--local-library"))
{
    var root = Directory.CreateTempSubdirectory("wwp-import-");
    try
    {
        var series = root.CreateSubdirectory("极夜");
        var season = series.CreateSubdirectory("第1季");
        var otherSeason = series.CreateSubdirectory("第2季");
        string Add(DirectoryInfo folder, string name)
        {
            var path = Path.Combine(folder.FullName, name);
            File.WriteAllText(path, "fixture");
            return path;
        }
        var ten = Add(season, "第10集.MKV");
        var two = Add(season, "第2集.mp4");
        var nextSeason = Add(otherSeason, "第2集.mp4");
        Add(season, "第2集.srt");
        Add(season, ".hidden.mp4");
        Add(root.CreateSubdirectory(".private"), "hidden.mp4");
        if (!OperatingSystem.IsWindows())
            Directory.CreateSymbolicLink(Path.Combine(season.FullName, "loop"), root.FullName);
        var missing = Path.Combine(root.FullName, "missing.mp4");
        var scan = LocalScan.Read([root.FullName, season.FullName, ten, missing], CancellationToken.None);
        Check(scan.Files.SequenceEqual(new[] { two, ten, nextSeason }));
        Check(scan.Failed == 1 && scan.Examples.Single() == "missing.mp4");
        var localMovie = new Film("第2集", two, "", false);
        Check(localMovie.FolderName == "第1季" && localMovie.Matches(["极夜", "1季", "2集", "MP4"]));
        Check(!localMovie.Matches(["第2季"]) && (localMovie with { File = nextSeason }).Matches(["第2季"]));
        var library = new LibraryState();
        Check(library.Merge(scan.Files) == 3);
        library.Stars.Add(two);
        library.Positions[two] = 12;
        library.LastPlayed[two] = 99;
        Check(library.Merge([two.ToUpperInvariant(), ten, nextSeason]) == 0);
        var json = System.Text.Json.JsonSerializer.Serialize(library);
        var restored = System.Text.Json.JsonSerializer.Deserialize<LibraryState>(json)!;
        Check(restored.Files.SequenceEqual(scan.Files) && restored.Stars.Contains(two)
            && restored.Positions[two] == 12 && restored.LastPlayed[two] == 99);
        using var cancel = new CancellationTokenSource();
        var eleven = Add(season, "第11集.mov");
        var expanded = LocalScan.Read([root.FullName], CancellationToken.None);
        Check(restored.Merge(expanded.Files) == 1);
        Check(restored.Files.SequenceEqual(new[] { two, ten, eleven, nextSeason }));
        Check(restored.Stars.Contains(two) && restored.Positions[two] == 12);
        try { LocalScan.Read([root.FullName], cancel.Token, new CancelFirstMovie(cancel)); Check(false); }
        catch (OperationCanceledException) when (cancel.IsCancellationRequested) {}
        Check(File.ReadAllText(two) == "fixture");
        var relocated = Path.Combine(otherSeason.FullName, "改名.mp4");
        File.Move(two, relocated);
        var snapshot = System.Text.Json.JsonSerializer.Serialize(restored);
        Check(restored.Relink(two, ten.ToUpperInvariant(), 24) == null);
        Check(restored.Relink(two, relocated, 12.1) == null);
        Check(restored.Relink(two, relocated, double.NaN) == null);
        Check(restored.Relink(missing, relocated, 24) == null);
        var changed = restored.Relink(two, relocated, 24)!;
        Check(System.Text.Json.JsonSerializer.Serialize(restored) == snapshot);
        var persisted = System.Text.Json.JsonSerializer.Deserialize<LibraryState>(
            System.Text.Json.JsonSerializer.Serialize(changed))!;
        Check(persisted.Files.SequenceEqual(new[] { relocated, ten, eleven, nextSeason }));
        Check(persisted.Stars.SetEquals([relocated]) && persisted.Positions[relocated] == 12
            && persisted.LastPlayed[relocated] == 99 && !persisted.Positions.ContainsKey(two)
            && !persisted.LastPlayed.ContainsKey(two));
        Check(File.ReadAllText(relocated) == "fixture" && !File.Exists(two));
        Console.WriteLine("Relink passed: conflicts, duration, original state isolation, order, favorite, resume and timestamp");
        Console.WriteLine("Recursive import, natural order, exclusions, overlap, missing file, cancellation, multi-term search and state reload passed");
    }
    finally { root.Delete(true); }
    return;
}
if (args.Contains("--index"))
{
    using var document = System.Text.Json.JsonDocument.Parse(Console.OpenStandardInput());
    var options = new System.Text.Json.JsonSerializerOptions(System.Text.Json.JsonSerializerDefaults.Web);
    var entries = document.RootElement.GetProperty("entries").EnumerateObject().Select(entry =>
        System.Text.Json.JsonSerializer.Deserialize<CatalogFilm>(entry.Value.GetProperty("result"), options)!).ToArray();
    Check(entries.Length > 0);
    int totalSpecs = 0;
    foreach (var candidate in entries)
    {
        Check(!string.IsNullOrEmpty(candidate.Name) && !string.IsNullOrEmpty(candidate.AssetKey));
        var versions = candidate.Variants ?? [];
        Check(versions.Select(x => x.AssetKey).Distinct().Count() == versions.Length);
        foreach (var version in versions)
        {
            Check(version.Heading.Length > 0 && version.AssetKey.Length > 0);
            if (version.Metadata?.Resolution is string resolution) Check(version.Specs.Contains(resolution));
            if (version.Specs.Length > 0) totalSpecs++;
        }
    }
    Console.WriteLine($"Windows decoded {entries.Length} records, {totalSpecs} variant specs and {entries.Count(x => x.Poster != null)} poster lists");
    return;
}
if (args.Contains("--resume"))
{
    var root = Directory.CreateTempSubdirectory("wwp-resume-");
    try
    {
        using var device = new CatalogClient("http://127.0.0.1:18567");
        await device.Login("first@example.test", Guid.NewGuid().ToString());
        var rows = (await device.ReadProgress()).Entries;
        Check(rows.Length == 3 && rows[0].Title == "极夜之湖 · 第二集" && rows[1].Summary == "1:03:00 / 2:00:00");
        Check(ResumeEntry.MatchingIndices(rows, "　 ").SequenceEqual([0, 1, 2]));
        Check(ResumeEntry.MatchingIndices(rows, "极夜　第一集 04 #3").SequenceEqual([2]));
        Check(ResumeEntry.MatchingIndices(rows, "#30").Length == 0);
        Check(ResumeEntry.MatchingIndices(rows, "demo/next").Length == 0);
        Check(ResumeEntry.MatchingIndices([rows[0] with { Name = "Test" }], "TEST 第二集").SequenceEqual([0]));
        var entry = rows[0];
        var wire = System.Text.Json.JsonSerializer.SerializeToElement(entry, System.Text.Json.JsonSerializerOptions.Web);
        Check(wire.EnumerateObject().Count() == 8 && !wire.TryGetProperty("title", out _) && !wire.TryGetProperty("summary", out _));
        Check(ResumeEntry.Clock(90061.9) == "25:01:01");
        PlaybackProgress Local(string key) => device.Progress(key, root.FullName);
        Local("demo/episode").Save(8, 24);
        foreach (var invalid in new[] { rows[2], rows[1], entry with { Seconds = 9 }, entry with { AssetKey = "unrelated" } })
        {
            try { await device.ResolveResume(invalid); throw new Exception("Stale or unavailable source accepted"); }
            catch (PlaybackError) {}
        }
        Check(Local(entry.Id).Seconds == 0 && (await device.ReadProgress()).Entries[2].Seconds == 8);
        var (resumeFilm, index) = await device.ResolveResume(entry);
        Check(index == 1 && resumeFilm.Variants![index].AssetKey == entry.Id && Local(entry.Id).Seconds == 0);
        Local(entry.Id).Adopt(entry);
        var saved = Local(entry.Id);
        Check(saved.Seconds == 13 && saved.StartAt(24, false) == 13 && saved.Line == "international"
            && saved.Baseline == saved.Stamp && Local("demo/episode").Seconds == 8 && !Local("").AutoEnabled);
        foreach (var line in new[] { "domestic", "international" })
            Check(PlaybackProgress.NormalizeBaseline($"13/24/{line}") == saved.Stamp);
        Check(PlaybackProgress.NormalizeBaseline("13/24") == saved.Stamp);
        Check(PlaybackProgress.NormalizeBaseline("14/24/international") != saved.Stamp);
        var address = await device.Direct(entry.Id);
        await using (var bridge = new MediaBridge(address, null))
        {
            var uri = await bridge.Start(default);
            using var client = new HttpClient();
            using var range = new HttpRequestMessage(HttpMethod.Get, uri);
            range.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(4096, 6143);
            using var result = await client.SendAsync(range);
            Check((int)result.StatusCode == 206 && result.Content.Headers.ContentRange?.From == 4096);
        }
        await device.Logout();
        await device.Login("second@example.test", Guid.NewGuid().ToString());
        Check((await device.ReadProgress()).Entries.Length == 0 && Local(entry.Id).Seconds == 0);
        try { await device.ResolveResume(entry); throw new Exception("Previous account record accepted"); }
        catch (PlaybackError) {}
        await device.Logout();
        Console.WriteLine("Site resume passed: missing, changed, exact source, legacy baseline, direct range, account isolation");
    }
    finally { root.Delete(true); }
    return;
}
if (args.Contains("--specs"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("readonly@example.test", Guid.NewGuid().ToString());
    var item = await device.GetDetail((await device.List("")).Results.Single());
    var versions = item.Variants!;
    Check(versions.Length == 3 && versions[0].Heading == "院线版");
    Check(versions[0].Specs == "1080p · HEVC · 音轨 普通话 · 字幕 简中、英语 · 约 2.46 GB");
    Check(versions[1].Specs == "2160p · HDR10 · 音轨 英语 · 字幕 无 · 4.74 GB");
    Check(versions[2].Specs == "" && versions[2].Heading == "幕后花絮");
    Check(VersionMatch.Search(versions, "   ").Select(x => x.Index).SequenceEqual([0, 1, 2]));
    Check(VersionMatch.Search(versions, "剪辑   hdr 2160 B").Single().Index == 1);
    Check(VersionMatch.Search(versions, "幕后").Single().Index == 2);
    Check(VersionMatch.Search(versions, "＃２ ４Ｋ hdr").Single().Index == 1);
    var uhd = versions[1] with { Metadata = versions[1].Metadata! with { Resolution = "4K", EpisodeNumber = 2 } };
    foreach (var query in new[] { "第2集 2160P", "第２集 ２１６０", "4k HDR" })
        Check(VersionMatch.Search([versions[0], uhd], query).Single().Index == 1);
    Check(VersionMatch.Search([uhd], "第1集 4k").Length == 0);
    foreach (var query in new[] { "#0", "#20", "demo/next", "#1 hdr", "1080 2160" })
        Check(VersionMatch.Search(versions, query).Length == 0);
    var merged = uhd with { Metadata = uhd.Metadata! with { EpisodeEndNumber = 5 } };
    var legacy = new Episode("legacy", "第 ０４ 集 ＨＤＲ");
    Check(VersionMatch.Search([legacy, merged], "第 4 集 #2 2160").Single().Index == 1);
    Check(VersionMatch.Search([legacy, merged], "第４集 HDR").Length == 2);
    Check(VersionMatch.Search([legacy, merged], "第6集").Length == 0);
    var match = VersionMatch.Search(versions, "#2 HDR").Single();
    Check(match.Index == 1 && match.Display.StartsWith("#2  导演剪辑版"));
    Check((await device.Quote(versions[match.Index].AssetKey, "international")).Credits == 7);
    Console.WriteLine("Combined version filters and original index passed");
    var deleted = item with { Metadata = item.Metadata! with { Posters = [], PosterUrl = "/api/posters/lake" } };
    Check(deleted.Poster == null);
    await device.Logout();
    Console.WriteLine("Version metadata, price, fallback and removed poster passed");
    return;
}
if (args.Contains("--ratings"))
{
    using var cases = System.Text.Json.JsonDocument.Parse(Console.OpenStandardInput());
    var options = new System.Text.Json.JsonSerializerOptions(System.Text.Json.JsonSerializerDefaults.Web);
    Check(cases.RootElement.GetArrayLength() > 0);
    foreach (var item in cases.RootElement.EnumerateArray())
    {
        var candidate = System.Text.Json.JsonSerializer.Deserialize<CatalogFilm>(item.GetProperty("film"), options)!;
        var score = item.GetProperty("score");
        Check(candidate.Score == (score.ValueKind == System.Text.Json.JsonValueKind.Null ? (int?)null : score.GetInt32()));
    }
    Console.WriteLine($"Windows matched web ratings for {cases.RootElement.GetArrayLength()} cases");
    return;
}
if (args.Contains("--browse"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("readonly@example.test", Guid.NewGuid().ToString());
    Check((await device.List("", channel: "movie")).Results.Single().Name == "电影精选");
    foreach (var source in new[] { "doubanRank", "imdbRank", "rottenRank" })
        Check((await device.List("", channel: "movie", view: source)).Results.Single().AssetKey == "movie-" + source);
    for (var batch = 1; batch <= 2; batch++)
    {
        var random = await device.List("", 9, "stale", "movie", "random");
        Check(random.Results.Single().AssetKey == "shuffle-" + batch && random.Next(0) == null);
    }
    Check((await device.List("a+b", channel: "movie", view: "random")).Results.Single().Name == "搜索命中");
    Console.WriteLine("Source rankings, global search and independent random batches passed");
    var ranked = await device.List("", channel: "movie", view: "topRated");
    Check(ranked.Results.Single().Name == "高分电影");
    var info = await device.GetDetail(ranked.Results.Single());
    Check(info.Credits.Contains("IMDb 8.6") && info.Credits.Contains("导演  陈三")
        && info.Credits.Contains("地区  中国") && info.Credits.Contains("主演  林一、林二"));
    Check((await device.List("a+b", channel: "movie", view: "topRated")).Results.Single().Name == "搜索命中");
    var updated = await device.List("", ranked.Next(0)!.Value, ranked.CatalogRevision, "movie", "topRated");
    Check(updated.Reset == true && updated.Next(1) == 1 && updated.Results.Single().Name == "新版榜单");
    var rows = updated.Results.ToList();
    var saved = CatalogPage.Snapshot(rows, updated.CatalogRevision, updated.Next(1));
    rows.Clear();
    Check(saved.Results.Single().Name == "新版榜单" && saved.Reset == false);
    var finalPage = await device.List("", saved.Next(0)!.Value, saved.CatalogRevision, "movie", "topRated");
    var complete = CatalogPage.Snapshot(saved.Results.Concat(finalPage.Results), saved.CatalogRevision, finalPage.Next(1));
    Check(complete.Results.Select(x => x.Name).SequenceEqual(new[] { "新版榜单", "更多电影" }) && complete.Next(0) == null);
    Check(finalPage.Next(1) == null && finalPage.Results.Single().Name == "更多电影");
    await device.Logout();
    Console.WriteLine("Channel, sort, credits, global search and reset pagination passed");
    return;
}
if (args.Contains("--access"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("viewer@example.test", Guid.NewGuid().ToString());
    foreach (var expected in new[] { "观看权限", "已下架", "影片地址", "影片地址", "播放服务", "频繁" })
    {
        int prompts = 0;
        try
        {
            await device.PlayWithRetry("demo/episode", _ => throw new Exception("Unexpected grant"),
                _ => { prompts++; return false; }, default);
            throw new Exception("Unexpected success");
        }
        catch (PlaybackError e)
        {
            Check(e.Message.Contains(expected) && !e.Message.Contains("扣费"));
            Check(prompts == (expected is "影片地址" or "播放服务" ? 1 : 0));
        }
        if (expected == "频繁")
        {
            Check(device.PlaybackDelay is > 0 and <= 10000);
            await Task.Delay((int)device.PlaybackDelay);
        }
        Check(device.CanPlay);
    }
    try { await device.Direct("demo/episode"); throw new Exception("Expired session accepted"); }
    catch (SessionExpired) { Check(!device.CanPlay); }
    Console.WriteLine("Denied or unavailable episode kept session, 401 cleared it");
    return;
}
if (args.Contains("--handoff"))
{
    var port = ushort.Parse(Environment.GetEnvironmentVariable("WWP_FIXTURE_PORT")!);
    using var device = new CatalogClient($"http://127.0.0.1:{port}");
    await device.Login("viewer@example.test", Environment.GetEnvironmentVariable("WWP_TEST_PASSWORD")!);
    var feature = await device.GetDetail((await device.List("Membership fixture film")).Results.Single());
    var key = feature.Variants!.Single().AssetKey;
    var directory = Directory.CreateTempSubdirectory("wwp-handoff-");
    try
    {
        PlaybackProgress Local() => device.Progress(key, directory.FullName);
        Check(await device.SyncFilm(feature, directory.FullName, enable: true) == null);
        Check(device.Progress("", directory.FullName).AutoEnabled);
        var saved = Local();
        var start = saved.StartAt(saved.Duration, false);
        var expected = double.Parse(Environment.GetEnvironmentVariable("WWP_POSITION")!, System.Globalization.CultureInfo.InvariantCulture);
        Check(start >= 3 && Math.Abs(start - expected) < .001);
        await using var bridge = new MediaBridge(await device.Direct(key), null, token => device.Direct(key, token));
        var uri = await bridge.Start(default);
        var frames = await FrameHash(uri.AbsoluteUri, start.ToString(System.Globalization.CultureInfo.InvariantCulture));
        Check(frames != await FrameHash(uri.AbsoluteUri, "12.5"));
        saved.Save(12.5, saved.Duration);
        Check(await device.SyncFilm(feature, directory.FullName) == null);
        Check((await device.ReadProgress()).Entries.Single().Seconds == 12.5);
        await device.Logout();
    }
    finally { directory.Delete(true); }
    return;
}
if (args.Contains("--member-api"))
{
    var port = ushort.Parse(Environment.GetEnvironmentVariable("WWP_FIXTURE_PORT")!);
    using var device = new CatalogClient($"http://127.0.0.1:{port}");
    Check(CatalogClient.LoginAddress("  ") == null);
    var address = CatalogClient.LoginAddress(" viewer@example.test ");
    Check(address == "viewer@example.test");
    await device.Login(address!, Environment.GetEnvironmentVariable("WWP_TEST_PASSWORD")!);
    Check(!device.CanPlay);
    var entry = (await device.List("Membership fixture film")).Results.Single();
    var feature = await device.GetDetail(entry);
    Check(feature.Variants?.Single().AssetKey == "fixture-video");
    Console.WriteLine("BROWSE_ONLY");
    Check(Console.ReadLine() == "ready" && await device.RefreshAccess());
    var location = await device.Direct(feature.Variants!.Single().AssetKey);
    await using var bridge = new MediaBridge(location, null, token => device.Direct("fixture-video", token));
    var uri = await bridge.Start(default);
    await FrameHash(uri.AbsoluteUri, "3");
    if (args.Contains("--local-only"))
    {
        var directory = Directory.CreateTempSubdirectory("wwp-offline-");
        try
        {
            var root = directory.FullName;
            device.Progress("fixture-video", root).Save(3, 24);
            Check(await device.SyncFilm(feature, root, enable: true) == "该站点暂不支持进度同步。");
            Check(!device.Progress("", root).AutoEnabled && device.Progress("fixture-video", root).Seconds == 3);
        }
        finally { directory.Delete(true); }
    }
    await device.Logout();
    Console.WriteLine("MEDIA_OK");
    return;
}
if (args.Contains("--logout-delay"))
{
    const string origin = "http://127.0.0.1:18567", key = "demo/episode";
    var directory = Directory.CreateTempSubdirectory("wwp-logout-");
    try
    {
        var notice = new LogoutNotice();
        var first = new CatalogClient(origin);
        await first.Login("first@example.test", Guid.NewGuid().ToString());
        first.Progress(key, directory.FullName).Save(9, 24);
        Check(first.Progress(key, directory.FullName).StartAt(24, false) == 9);
        string? feedback = null;
        var pendingLogout = notice.Finish(first, text => feedback = text);
        notice.Invalidate();
        var second = new CatalogClient(origin);
        await second.Login("second@example.test", Guid.NewGuid().ToString());
        Check(!pendingLogout.IsCompleted && second.CanPlay);
        Check(second.Progress(key, directory.FullName).StartAt(24, false) == 0);
        await pendingLogout;
        Check(feedback == null && !first.CanPlay && second.CanPlay);
        await second.List("");
        await using (var bridge = new MediaBridge(await second.Direct(key), null, token => second.Direct(key, token)))
        {
            var uri = await bridge.Start(default);
            await FrameHash(uri.AbsoluteUri, "3");
        }
        await notice.Finish(second, text => feedback = text);
        Check(!second.CanPlay && feedback?.Contains("未确认") == true);
        Console.WriteLine("Delayed logout, isolated progress and second account playback passed");
    }
    finally { directory.Delete(true); }
    return;
}

if (args.Contains("--hour"))
{
    Check(ResumeEntry.Clock(3599.9) == "59:59" && ResumeEntry.Clock(3600) == "1:00:00"
        && ResumeEntry.Clock(90061.9) == "25:01:01");
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("viewer@example.test", Guid.NewGuid().ToString());
    if (args.Contains("--refresh"))
    {
        Check(!device.CanPlay);
        try { await device.RefreshAccess(); throw new Exception("Expected service error"); }
        catch (HttpRequestException error) when ((int?)error.StatusCode == 503) { }
        Check(!device.CanPlay && !await device.RefreshAccess() && !device.CanPlay);
        Check(await device.RefreshAccess() && device.CanPlay && device.CanSync);
    }
    var dir = Directory.CreateTempSubdirectory("wwp-hour-");
    try
    {
        const string key = "demo/episode";
        var feature = await device.GetDetail((await device.List("")).Results.Single());
        PlaybackProgress Local() => device.Progress(key, dir.FullName);
        device.Progress("", dir.FullName).EnableAuto(true);
        Check(await device.SyncFilm(feature, dir.FullName) == null);
        Check(Local().Seconds == 3598 && Local().Duration == 3624);
        async Task<string> ReadFrames(bool first)
        {
            await using var bridge = new MediaBridge(await device.Direct(key), null, token => device.Direct(key, token));
            var uri = await bridge.Start(default);
            Check(uri.IsLoopback);
            var frames = await FrameHash(uri.AbsoluteUri, Local().StartAt(3624, false).ToString(System.Globalization.CultureInfo.InvariantCulture));
            if (!first) return frames;
            var target = PlaybackSeek.ParseTime("1：00：02", 3624) ?? throw new Exception("Invalid jump");
            var jumped = await FrameHash(uri.AbsoluteUri, target.ToString(System.Globalization.CultureInfo.InvariantCulture));
            Check(jumped != frames && jumped == await FrameHash(uri.AbsoluteUri, "3602"));
            Console.WriteLine("Time jump to 1:00:02 matched reference frames");
            var crossed = await FrameHash(uri.AbsoluteUri, "3602.5");
            Check(frames != crossed);
            return crossed;
        }
        var reference = await ReadFrames(true);
        Local().Save(3602.5, 3624);
        Check(await device.SyncFilm(feature, dir.FullName) == null);
        Check((await device.ReadProgress()).Entries.Single().Seconds == 3602.5);
        if (args.Contains("--retry-player"))
        {
            bool stalled = args.Contains("--stalled");
            using var held = new HttpClient { Timeout = TimeSpan.FromSeconds(8) };
            Task<byte[]>? download = null;
            int prompts = 0;
            Uri? previous = null;
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(3) };
            await device.PlayWithRetry(key, async uri =>
            {
                if (previous == null)
                {
                    previous = uri;
                    if (stalled)
                    {
                        download = held.GetByteArrayAsync(uri);
                        await Task.Delay(600);
                        Check(!download.IsCompleted);
                        var monitor = new PlaybackWait(0);
                        monitor.Seek(0);
                        monitor.Update(1000, true, 12, false);
                        monitor.Seek(Local().StartAt(3624, false), 2000);
                        monitor.Update(2500, true, 12, true);
                        monitor.Update(32000, true, 12.2, true);
                        Check(monitor.TimedOut && monitor.Position == 3602.5);
                        Local().Save(monitor.Position!.Value, 3624);
                        return new PlaybackError(monitor.TimeoutMessage, true);
                    }
                    var request = new HttpRequestMessage(HttpMethod.Get, uri);
                    request.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(0, 2047);
                    using var response = await http.SendAsync(request);
                    Check((int)response.StatusCode == 502);
                    return new PlaybackError("Media failed", true);
                }
                Check(uri != previous);
                var time = Local().StartAt(3624, false);
                Check(time == 3602.5);
                Check(await FrameHash(uri.AbsoluteUri, time.ToString(System.Globalization.CultureInfo.InvariantCulture)) == reference);
                return null;
            }, error =>
            {
                Check(++prompts == 1 && error.Message.Contains(stalled ? "定位播放进度超时" : "播放服务"));
                if (stalled)
                {
                    try { download!.WaitAsync(TimeSpan.FromSeconds(2)).GetAwaiter().GetResult(); throw new Exception("Stalled response completed"); }
                    catch (HttpRequestException) { }
                }
                try { using var reply = http.GetAsync(previous!).GetAwaiter().GetResult(); throw new Exception("Old listener survived"); }
                catch (HttpRequestException) { }
                return true;
            }, default);
            Check(prompts == 1);
            using var cancel = new CancellationTokenSource();
            cancel.Cancel();
            try
            {
                await device.PlayWithRetry(key, _ => throw new Exception(), _ => throw new Exception(), cancel.Token);
                throw new Exception("Cancellation ignored");
            }
            catch (OperationCanceledException) { }
            Console.WriteLine("Retry disposed old listener and resumed matching frames at 1:00:02.5");
        }
        else Check(await ReadFrames(false) == reference);
        Local().Save(3624, 3624, ended: true);
        Check(await device.SyncFilm(feature, dir.FullName) == null && Local().Seconds == 0
            && (await device.ReadProgress()).Entries.Length == 0);
        await device.Logout();
        Console.WriteLine("Hour boundary, renewed media frames and completion passed");
    }
    finally { dir.Delete(true); }
    return;
}
if (args.Contains("--direct"))
{
    var signed = new Uri("https://www.notion.so/signed/sample");
    Check(MediaBridge.AllowsRedirect(signed, new Uri("https://prod-files-secure.s3.us-west-2.amazonaws.com/video")));
    foreach (var blocked in new[] { "http://file.notion.so/v", "https://file.notion.so.invalid/v",
        "https://user@file.notion.so/v", "https://file.notion.so:8000/v", "https://127.0.0.1/v", "file:///movie" })
        Check(!MediaBridge.AllowsRedirect(signed, new Uri(blocked)));
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("readonly@example.test", Guid.NewGuid().ToString());
    try { await device.Direct("demo/episode"); throw new Exception("Read-only playback accepted"); }
    catch (PlaybackError) { }
    await device.Logout();
    await device.Login("viewer@example.test", Guid.NewGuid().ToString());
    using var player = new HttpClient();
    var clip = File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, "scene1.mp4"));
    Uri? previous = null;
    foreach (var offset in new[] { 0, clip.Length / 2 })
    {
        if (offset > 0 && (args.Contains("--hold-seconds") || args.Contains("--hold-date") || args.Contains("--hold-missing")))
        {
            using var cancelHold = new CancellationTokenSource();
            try
            {
                await device.PlayWithRetry("demo/episode", _ => throw new Exception("Unexpected grant"),
                    _ => throw new Exception("Early prompt"), cancelHold.Token,
                    seconds => { Check(seconds is > 0 and <= 20); cancelHold.Cancel(); });
                Check(false);
            }
            catch (OperationCanceledException) when (cancelHold.IsCancellationRequested) { }
            Check(device.PlaybackDelay > 0);
            try { await device.Direct("demo/next"); Check(false); }
            catch (PlaybackError held) { Check(held.Retryable && device.CanPlay); }

            var remaining = new List<long>();
            var prompts = 0;
            var played = 0;
            await device.PlayWithRetry("demo/episode", async uri =>
            {
                played++;
                using var request = new HttpRequestMessage(HttpMethod.Get, uri);
                request.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(offset, offset + 2047);
                using var response = await player.SendAsync(request);
                Check((int)response.StatusCode == 206 &&
                      (await response.Content.ReadAsByteArrayAsync()).SequenceEqual(clip.Skip(offset).Take(2048)));
                return null;
            }, _ => { Check(device.PlaybackDelay == 0); return ++prompts == 1; }, default, remaining.Add);
            Check(prompts == 1 && played == 1 && remaining.Count > 1 && remaining[^1] == 1 &&
                  remaining.SequenceEqual(remaining.OrderDescending()));
            Console.WriteLine($"Cancelled, reopened and resumed at byte {offset} after {remaining[0]}s with one prompt");
            await device.Logout();
            return;
        }
        var address = await device.Direct("demo/episode");
        Check(previous != address);
        previous = address;
        await using var bridge = new MediaBridge(address, null, token => device.Direct("demo/episode", token));
        var uri = await bridge.Start(default);
        Check(uri.IsLoopback && uri != address && uri.Query == "");
        async Task ReadRange(int from)
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, uri);
            req.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(from, from + 2047);
            using var response = await player.SendAsync(req);
            Check((int)response.StatusCode == 206 && response.Content.Headers.ContentRange?.From == from);
            Check((await response.Content.ReadAsByteArrayAsync()).SequenceEqual(clip.Skip(from).Take(2048)));
        }
        await ReadRange(offset);
        await Task.WhenAll(ReadRange(offset + 2048), ReadRange(offset + 4096));
        await ReadRange(offset + 6144);
    }
    await device.Logout();
    Console.WriteLine("Read-only denied, two fresh grants and range bytes verified");
    return;
}
if (args.Contains("--replay"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("viewer@example.test", Guid.NewGuid().ToString());
    var price = await device.Quote("demo/episode", "international");
    Check(!price.Chargeable && price.FreeSummary.StartsWith("本线路免费重播至 "));
    var end = price.ReplayDeadline!.Value;
    Check(!price.ExpiredAt(end.AddMilliseconds(-1)) && price.ExpiredAt(end) && price.ExpiredAt(end.AddHours(1)));
    Check(!(price with { FreeReason = null }).ExpiredAt(end));
    Check(!(price with { Chargeable = true }).ExpiredAt(end));
    Check((price with { WindowExpiresAt = "invalid" }).FreeSummary == "本次为免费重播");
    Check((price with { FreeReason = null }).FreeSummary == "本次播放无需积分");
    await using (var playback = new CatalogClient.Playback(device, price))
    {
        try { await playback.Start(_ => {}, default); throw new Exception("Unexpected playback"); }
        catch (PlaybackError error) { Check(error.Message.Contains("费用或余额已变化")); }
    }
    Check((await device.Quote("demo/episode", "international")).Chargeable);
    await device.Logout();
    Console.WriteLine("Expired replay rejected before paid playback");
    return;
}
if (args.Contains("--lost-grant"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("viewer@example.test", Guid.NewGuid().ToString());
    var price = await device.Quote("demo/episode", "international");
    await using (var playback = new CatalogClient.Playback(device, price))
    {
        try { await playback.Start(_ => {}, default); throw new Exception("Unexpected playback"); }
        catch (PlaybackError error) { Check(error.Message.Contains("核对扣费记录")); }
    }
    if (args.Contains("--usage"))
    {
        Check(device.CanReadUsage);
        var usage = await device.ReadUsage();
        Check(usage.Member.Credits.Remaining == 17.75m && usage.Entries.Length == 2 &&
              usage.Entries[0].Detail.Contains("播放 · 国际") && usage.Entries[1].Detail.Contains("缓存") &&
              usage.Entries[1].Credits == 0.25m);
        try { await device.ReadUsage(); throw new Exception("Accepted another member's history"); }
        catch (PlaybackError) { }
        Check((await device.ReadUsage()).Entries.Length == 0);
        Check((await device.ReadUsage()).Entries.Length == 2);
    }
    await device.Logout();
    Check(!device.CanReadUsage);
    Console.WriteLine("Interrupted grant detected and playback disposed");
    return;
}
if (args.Contains("--automatic-next"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("viewer@example.test", Guid.NewGuid().ToString());
    var showTitle = await device.GetDetail((await device.List("")).Results.Single());
    var directory = Directory.CreateTempSubdirectory("wwp-next-");
    try
    {
        var root = directory.FullName;
        Check(await device.SyncFilm(showTitle, root, enable: true) == null);
        var first = showTitle.Variants![0];
        async Task Watch(Episode part, double expected, double stop)
        {
            var saved = device.Progress(part.AssetKey, root);
            var start = saved.StartAt(24, false);
            Check(start == expected);
            await using (var bridge = new MediaBridge(await device.Direct(part.AssetKey), null))
            {
                var uri = await bridge.Start(default);
                var frames = await FrameHash(uri.AbsoluteUri, start.ToString(System.Globalization.CultureInfo.InvariantCulture));
                Check(frames != await FrameHash(uri.AbsoluteUri, "0"));
            }
            saved.Save(stop, 24, ended: stop == 24);
            Check(await device.SyncFilm(showTitle, root) == null);
        }
        Check(PlaybackProgress.NextEpisode(showTitle, first) == showTitle.Variants![1]);
        Check(EpisodePick.Following(showTitle, first, []) == new EpisodePick(showTitle.Variants![1]));
        Check(PlaybackProgress.NextEpisode(showTitle with { Metadata = null }, first) == null);
        Check(PlaybackProgress.NextEpisode(showTitle, showTitle.Variants![^1]) == null);
        await Watch(first, 2, 7);
        Check(PlaybackProgress.NextAfterCompletion(showTitle, first, false) == null);
        if (args.Contains("--skip-next"))
        {
            await Watch(first, 7, 10);
            var skippedTo = PlaybackProgress.NextEpisode(showTitle, first)!;
            if (args.Contains("--pick-episode"))
            {
                var match = VersionMatch.Search(showTitle.Variants!, "#3 第二集").Single();
                Check(match.Index == 2 && skippedTo != showTitle.Variants![match.Index]);
                skippedTo = showTitle.Variants![match.Index];
            }
            await Watch(skippedTo, 13, 24);
            var retained = (await device.ReadProgress()).Entries.Single();
            Check(retained.Id == first.AssetKey && retained.Seconds == 10);
            Check(device.Progress(first.AssetKey, root).StartAt(24, false) == 10);
            Console.WriteLine("Skipped at 10, resumed next at 13, retained first episode");
            return;
        }
        await Watch(first, 7, 24);
        var followingPart = PlaybackProgress.NextAfterCompletion(showTitle, first, true)!;
        var remaining = (await device.ReadProgress()).Entries.Single();
        Check(remaining.Id == followingPart.AssetKey && remaining.Seconds == 13);
        await Watch(followingPart, 13, 24);
        Check(PlaybackProgress.NextAfterCompletion(showTitle, followingPart, true) == null);
        Check((await device.ReadProgress()).Entries.Length == 0);
        Console.WriteLine("Resumed at 2, 7 and 13 seconds, finished both episodes");
    }
    finally
    {
        directory.Delete(true);
        await device.Logout();
    }
    return;
}
if (args.Contains("--mixed-series"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("viewer@example.test", Guid.NewGuid().ToString());
    var show = await device.GetDetail((await device.List("")).Results.Single());
    var rows = show.Variants!;
    var matches = VersionMatch.Search(rows, "S2 4K");
    Check(rows.Length == 6 && matches.Select(m => m.Index).SequenceEqual([3,4]));
    var first = rows[matches[0].Index];
    var second = PlaybackProgress.NextAfterCompletion(show, first, true);
    Check(second == rows[4] && PlaybackProgress.NextAfterCompletion(show, rows[4], true) == null);
    foreach (var file in new[] { first, second! })
    {
        await using var bridge = new MediaBridge(await device.Direct(file.AssetKey), null);
        var url = await bridge.Start(default);
        await FrameHash(url.AbsoluteUri, "3");
        Console.WriteLine($"Decoded {file.Label}");
    }
    await device.Logout();
    return;
}
if (args.Contains("--steps"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("viewer@example.test", Guid.NewGuid().ToString());
    var title = await device.GetDetail((await device.List("")).Results.Single());
    Check(MemberShelf.IsSeries(title));
    var versions = title.Variants!;
    Check(versions.Length == 2 && versions[1].Label == "第二集");
    var original = await device.Direct(versions[0].AssetKey);
    Check(PlaybackProgress.NextAfterCompletion(title, versions[0], false) == null);
    Check(PlaybackProgress.NextAfterCompletion(title, versions[1], true) == null);
    Check(PlaybackProgress.NextAfterCompletion(title with { Metadata = null }, versions[0], true) == null);
    Check(PlaybackProgress.NextAfterCompletion(title, new Episode("missing", "已移除"), true) == null);
    var following = PlaybackProgress.NextAfterCompletion(title, versions[0], true);
    Check(following == versions[1]);
    Check(PlaybackProgress.NextAfterCompletion(title with { Variants = new[] { versions[0], versions[0] } },
        versions[0], true) == null);
    var changed = await device.Direct(following!.AssetKey);
    Check(changed != original);
    await using (var bridge = new MediaBridge(changed, null))
    {
        using var player = new HttpClient();
        var uri = await bridge.Start(default);
        using var request = new HttpRequestMessage(HttpMethod.Get, uri);
        request.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(0, 2047);
        using var response = await player.SendAsync(request);
        Check((int)response.StatusCode == 206 && response.Content.Headers.ContentLength == 2048);
        await FrameHash(uri.AbsoluteUri, "13");
    }
    await device.Logout();
    Console.WriteLine("Checked episode order, completion gating and direct second episode bytes");
    return;
}
if (args.Contains("--posters"))
{
    using var device = new CatalogClient("http://127.0.0.1:18567");
    await device.Login("readonly@example.test", Guid.NewGuid().ToString());
    var start = await device.List("");
    var more = await device.List("", start.NextOffset!.Value, start.CatalogRevision);
    var items = start.Results.Concat(more.Results).ToArray();
    var covers = await Task.WhenAll(items.Select(item => device.GetPoster(item)));
    Check(covers.Length == 16);
    var byPath = new Dictionary<string, byte[]>();
    foreach (var (item, bytes) in items.Zip(covers))
    {
        if (item.Poster == "/api/posters/missing") { Check(bytes == null); continue; }
        Check(bytes is { Length: > 100 });
        if (!byPath.TryAdd(item.Poster!, bytes!)) Check(ReferenceEquals(byPath[item.Poster!], bytes));
    }
    Check(byPath.Count == 3);
    Check(!covers[0]!.SequenceEqual(covers[1]!) && !covers[1]!.SequenceEqual(covers[2]!));
    Check(ReferenceEquals(covers[0], await device.GetPoster(await device.GetDetail(items[0]))));
    await device.Logout();
    Check(await device.GetPoster(items[0]) == null);
    await device.Login("readonly@example.test", Guid.NewGuid().ToString());
    var fresh = await device.GetPoster(items[0]);
    Check(fresh != null && !ReferenceEquals(fresh, covers[0]));
    await device.Logout();
    Console.WriteLine("Poster checks passed: pagination, reuse, missing images, detail and session isolation");
    return;
}
if (args.Contains("--clear"))
{
    var port = ushort.Parse(Environment.GetEnvironmentVariable("WWP_FIXTURE_PORT")!);
    using var device = new CatalogClient($"http://127.0.0.1:{port}");
    await device.Login("one@example.test", Guid.NewGuid().ToString());
    var dir = Directory.CreateTempSubdirectory("wwp-clear-");
    try
    {
        var root = dir.FullName;
        var peer = Path.Combine(root, "peer");
        var series = new CatalogFilm("work", "极夜之湖", "w_123",
            Variants: [new Episode("episode/1", "第一集"), new Episode("episode/2", "第二集")]);
        PlaybackProgress First() => device.Progress("episode/1", root);
        First().Save(4, 24);
        device.Progress("episode/2", root).Save(9, 24);
        Check(await device.SyncFilm(series, root, enable: true) == null);
        Check(await device.SyncFilm(series, peer, enable: true) == null);
        device.Progress("episode/1", peer).Save(12, 24);
        Check(await device.SyncFilm(series, peer) == null);
        try { await device.ClearEpisode("episode/1", First().Stamp!, true, root); throw new Exception("Cleared newer progress"); }
        catch (PlaybackError error) { Check(error.Message.Contains("站点进度已变化")); }
        Check(First().Seconds == 4 && (await device.ReadProgress()).Entries.Single(e => e.Id == "episode/1").Seconds == 12);
        Check(await device.SyncFilm(series, root) == null && First().Seconds == 12);
        await device.ClearEpisode("episode/1", First().Stamp!, true, root);
        var remaining = (await device.ReadProgress()).Entries.Single();
        Check(remaining.Id == "episode/2" && remaining.Seconds == 9 && First().Seconds == 0);
        device.Progress("", root).EnableAuto(false);
        await device.ClearEpisode("episode/2", device.Progress("episode/2", root).Stamp!, false, root);
        Check(device.Progress("episode/2", root).Seconds == 0 && (await device.ReadProgress()).Entries.Single() == remaining);
        Check(await device.SyncFilm(series, root, enable: true) == null && device.Progress("episode/2", root).Seconds == 9);
        Console.WriteLine("Episode removal preserved other episodes, newer changes and local-only scope");
    }
    finally { dir.Delete(true); await device.Logout(); }
    return;
}
if (args.Contains("--sync"))
{
    var port = ushort.Parse(Environment.GetEnvironmentVariable("WWP_FIXTURE_PORT")!);
    using var device = new CatalogClient($"http://127.0.0.1:{port}");
    await device.Login("one@example.test", Guid.NewGuid().ToString());
    var dir = Directory.CreateTempSubdirectory("wwp-exchange-");
    try
    {
        var snapshot = await device.ReadProgress();
        var target = snapshot.Entries.Single(x => x.Id == "episode/1");
        Check(target.Seconds == 12.25 && target.Line == "international" && target.Name == "极夜之湖");
        var episode = new Episode(target.Id, target.Episode!);
        var syncFilm = new CatalogFilm(target.AssetKey, target.Name, target.PublicId, Variants: [episode]);
        var root = dir.FullName;
        PlaybackProgress Local() => device.Progress(target.Id, root);
        var setting = device.Progress("", root);
        Check(!setting.AutoEnabled && await device.SyncFilm(syncFilm, root) == null && Local().Seconds == 0);
        setting.EnableAuto(true);
        Check(!new PlaybackProgress("fixture", "other", "", root).AutoEnabled);
        Check(await device.SyncFilm(syncFilm, root) == null);
        var loaded = Local();
        Check(loaded.Seconds == 12.25 && loaded.Duration == 24 && loaded.CanUpload && loaded.Line == "international");
        loaded.Line = "domestic";
        loaded.Save(14.5, 24);
        Check(await device.SyncFilm(syncFilm, root) == null);
        try { await device.PublishProgress(snapshot, syncFilm, episode, loaded); throw new Exception("Stale write accepted"); }
        catch (PlaybackError error) { Check(error.Message.Contains("已更新")); }
        Check((await device.ReadProgress()).Entries.Single().Seconds == 14.5);
        var otherRoot = Path.Combine(root, "otherDevice");
        device.Progress("", otherRoot).EnableAuto(true);
        Check(await device.SyncFilm(syncFilm, otherRoot) == null);
        Local().Save(16, 24);
        device.Progress(target.Id, otherRoot).Save(18, 24);
        Check(await device.SyncFilm(syncFilm, otherRoot) == null);
        Check((await device.SyncFilm(syncFilm, root))?.Contains("差异") == true);
        Check(Local().Seconds == 16 && (await device.ReadProgress()).Entries.Single().Seconds == 18);
        Local().Adopt((await device.ReadProgress()).Entries.Single());
        Local().Save(24, 24, ended: true);
        Check(await device.SyncFilm(syncFilm, root) == null && (await device.ReadProgress()).Entries.Length == 0);
        Check(await device.SyncFilm(syncFilm, otherRoot) == null && device.Progress(target.Id, otherRoot).Seconds == 0);
        setting.EnableAuto(false);
        var changed = Local();
        changed.Line = "domestic";
        changed.Save(14.5, 24);
        Check(await device.SyncFilm(syncFilm, root) == null && (await device.ReadProgress()).Entries.Length == 0);
        setting.EnableAuto(true);
        Check(await device.SyncFilm(syncFilm, root) == null && Local().Baseline == Local().Stamp);
        await device.Logout();
        await device.Login("retry@example.test", Guid.NewGuid().ToString());
        Check(!device.Progress("", root).AutoEnabled && Local().Seconds == 0);
        device.Progress("", root).EnableAuto(true);
        Local().Save(9.5, 24);
        Check((await device.SyncFilm(syncFilm, root))?.Contains("未完成") == true);
        Check(Local().Seconds == 9.5 && Local().Baseline == null && (await device.ReadProgress()).Entries.Length == 0);
        Check(await device.SyncFilm(syncFilm, root) == null && (await device.ReadProgress()).Entries.Single().Seconds == 9.5);
        Check(Local().Baseline == Local().Stamp);
        Console.WriteLine("Windows preserved pending progress on HTTP 503 and retried after account switch");
        Console.WriteLine("Windows automatic sync passed opt-in, pull, push, conflict, completion and disable");
        Console.WriteLine("Windows client read Swift progress, changed route and time, rejected stale revision");
    }
    finally { dir.Delete(true); await device.Logout(); }
    return;
}
if (args.Contains("--episodes"))
{
    var recent = new RecentSearches();
    for (int i = 0; i < 10; i++) recent.Remember("片名 " + i);
    recent.Remember(" A+b ");
    recent.Remember("a+B");
    recent.Remember("  ");
    recent.Remember(new string('x', 121));
    Check(recent.Terms.Count == 8 && recent.Terms[0] == "a+B" && recent.Terms[^1] == "片名 3");
    recent.Clear();
    Check(recent.Terms.Count == 0);
    Console.WriteLine("Recent search order, length, capacity, duplicates and clear passed");
    Check(PlaybackSeek.ParseTime(" 1：02：03 ", 4000) == 3723);
    Check(PlaybackSeek.ParseTime("62:03", 4000) == 3723);
    Check(PlaybackSeek.ParseTime("90", 91) == 90 && PlaybackSeek.ParseTime("0", 1) == 0);
    Check(PlaybackSeek.ParseTime("23", 23.5) == 23 && PlaybackSeek.ParseTime("0", double.NaN) == null);
    foreach (var invalid in new[] { "", "1:", ":1", "1::3", "0:60", "1:60:00", "-1", "0.5", "24", "1:2:3:4", "1e1", "0:024", "99999999999999999999" })
        Check(PlaybackSeek.ParseTime(invalid, 24) == null);
    Console.WriteLine("Time input, hour boundaries and invalid targets passed");
    Check(PlaybackSeek.Target(24, 13, 0, 0) == 0);
    for (int digit = 1; digit <= 9; digit++)
        Check(PlaybackSeek.Target(24, 3, digit, 0) == 24.0 * digit / 10);
    Check(PlaybackSeek.Target(24, 12, null, -1) == 11 && PlaybackSeek.Target(24, 11, null, 10) == 21);
    Check(PlaybackSeek.Target(24, .5, null, -1) == 0 && PlaybackSeek.Target(24, 23.9, null, 1) == 24);
    Check(PlaybackSeek.Target(double.NaN, 0, 1, 0) == null && PlaybackSeek.Target(0, 0, null, 10) == null);
    Check(PlaybackSeek.Target(24, 12, 10, 0) == null);
    Console.WriteLine("Playback percentage, fine seek, Home, limits and unknown duration passed");
    var speed = new PlaybackSpeed();
    Check(speed.Value == 1 && PlaybackSpeed.Rates.Count == 7);
    speed.Select(1.5);
    speed.Step(1);
    Check(PlaybackSpeed.Label(speed.Value) == "1.75×");
    speed.Select(double.NaN);
    Check(speed.Value == 1.75);
    for (var i = 0; i < 10; i++) speed.Step(1);
    Check(speed.Value == 2);
    for (var i = 0; i < 10; i++) speed.Step(-1);
    Check(speed.Value == .5);
    speed.Step(0);
    Check(speed.Value == 1);
    Console.WriteLine("Playback speeds, stepping, limits and reset passed");
    var volume = new PlayerVolume();
    Check(volume.Toggle().Toggle() == volume && volume.Toggle().Adjust(-10) == new PlayerVolume(40, true));
    Check(volume.Adjust(80).Adjust(10).Level == 100 && volume.Toggle().Adjust(10) == new PlayerVolume(60));
    var quiet = volume.Adjust(-40).Adjust(-10);
    Check(quiet.Muted && quiet.Level == 10 && quiet.Toggle().Level == 10);
    Console.WriteLine("Player volume, limits, mute and restore passed");
    var sample = System.Text.Json.JsonSerializer.Deserialize<Episode>("""
        {"assetKey":"film","label":"合辑","metadata":{"durationSeconds":24,"chapters":[null,{"episodeNumber":"bad"},
        {"episodeNumber":2,"title":"湖心","startSeconds":11.5},{"episodeNumber":1,"startSeconds":0},
        {"episodeNumber":2,"startSeconds":13},{"episodeNumber":3,"startSeconds":24},{"episodeNumber":4,"startSeconds":-1}]}}
        """, new System.Text.Json.JsonSerializerOptions(System.Text.Json.JsonSerializerDefaults.Web))!;
    var rows = sample.Metadata!.Chapters;
    Check(MediaChapter.Read(rows, 24) is [{ Title: "第 1 集", Start: 0 }, { Title: "湖心", Start: 11.5 }]);
    Check(MediaChapter.Read(rows, double.NaN).Length == 0 && MediaChapter.Read(default, 24).Length == 0);
    var dir = Directory.CreateTempSubdirectory("wwp-episodes-");
    try
    {
        PlaybackProgress Read(string key) => new("fixture", "member", key, dir.FullName);
        Episode[] episodes = [new("special", "特别篇"), new("first", "第一集")];
        Check(PlaybackProgress.Preferred(episodes, Read) == (0, "domestic"));
        Read("special").Save(2, 24);
        var legacy = Directory.GetFiles(dir.FullName).Single();
        File.WriteAllText(legacy, "7.5");
        File.SetLastWriteTimeUtc(legacy, DateTime.UtcNow.AddMinutes(-1));
        Check(Read("special").Seconds == 7.5);
        var latest = Read("first");
        latest.Line = "international";
        latest.Save(12, 24);
        var choices = sample.StartOptions(0);
        Check(choices.Length == 2 && choices[1].Display == "00:00:11    湖心");
        Check(sample.StartOptions(10).Length == 1 && episodes[0].StartOptions(0).Length == 0);
        Check(latest.StartAt(24, false, choices[1]) == 11.5 && latest.StartAt(24, false, choices[0]) == 0);
        Check(latest.StartAt(10, false, choices[1]) == 0 && latest.StartAt(24, true, choices[1]) == 0);
        Check(latest.StartAt(24, false) == 12 && Read("first").Seconds == 12);
        Check(PlaybackProgress.Preferred(episodes, Read) == (1, "international"));
        Check(PlaybackProgress.Preferred(episodes.Reverse().ToArray(), Read) == (0, "international"));
        Check(Read("first").StartAt(24, true) == 0 && Read("first").Seconds == 12);
        Check(new PlaybackProgress("fixture", "other", "first", dir.FullName).Seconds == 0);
        Check(PlaybackSeek.Limit(24, 24, false) == 23.9);
        Check(PlaybackSeek.Limit(24, 24, true) == 24);
        Check(PlaybackSeek.Limit(0, .05, false) == 0);
        foreach (var paused in new[] { 23.5, 23.9, 24, 25 })
        {
            Read("first").Save(paused, 24);
            Check(Read("first").Seconds == 12);
        }
        foreach (var target in new[] { 0d, .99 })
        {
            var progress = Read("first");
            progress.Save(target, 24);
            progress.UserSeek(1, 24);
            Check(Read("first").Seconds == 12);
            progress.UserSeek(target, 24);
            Check(progress.Seconds == 0 && Read("first").Seconds == 0 && Read("special").Seconds == 7.5);
            progress.Save(12, 24);
        }
        Read("first").Save(24, 24, ended: true);
        Check(PlaybackProgress.Preferred(episodes, Read) == (0, "domestic"));
    }
    finally { dir.Delete(true); }
    Console.WriteLine("Episode reorder, route, legacy positions, restart, isolation and completion passed");
    return;
}
static async Task<Mp4Captions> VerifyEmbedded(Uri source)
{
    var movie = await Mp4Captions.Open(source, default);
    Check(movie.Tracks.Select(track => track.Language).SequenceEqual(["中文", "英语"]));
    var tracks = movie.Tracks;
    Check(CaptionStep.Next(tracks, null, false, true) == new CaptionStep(CaptionSource.Embedded, 0));
    Check(CaptionStep.Next(tracks, tracks[0], true, true) == new CaptionStep(CaptionSource.Embedded, 1));
    Check(CaptionStep.Next(tracks, tracks[1], true, true).Source == CaptionSource.External);
    Check(CaptionStep.Next(tracks, tracks[1], true, false).Source == CaptionSource.Off);
    Check(CaptionStep.Next(tracks, null, true, true).Source == CaptionSource.Off);
    Check(CaptionStep.Next([], null, false, true).Source == CaptionSource.External);
    Check(CaptionStep.Next([], null, false, false).Source == CaptionSource.Off);
    Check(CaptionStep.Next(tracks, tracks[1], false, false).Index == 0);
    Check(CaptionStep.Shift(0, -1) == -500 && CaptionStep.Shift(-500, 1) == 0);
    Check(tracks[0].At(.25 - CaptionStep.Shift(0, 1) / 1000d) == null);
    Console.WriteLine("Caption cycle, external fallback, off, wrap and delay passed");
    foreach (var track in movie.Tracks)
    {
        var memory = CaptionPreference.For(movie, track);
        Check(memory.Match(movie) == track && (memory with { Count = 2 }).Match(movie) == null);
        Check((memory with { Ordinal = -1 }).Match(movie) == null && CaptionPreference.Off.Match(movie) == null);
        var expected = track.Language == "中文" ? "测试片内中文字幕" : "English subtitle track";
        var cue = track.At(12)!.Value;
        Check(track.At(0.099) == null && track.At(0.1) == cue && track.At(0, 3) == cue);
        Check(track.At(23.89) == cue && track.At(24) == null);
        Check(await track.Text(cue, default) == expected);
        using var stopped = new CancellationTokenSource();
        stopped.Cancel();
        try { await track.Text(cue, stopped.Token); throw new Exception("Cancelled cue returned"); }
        catch (OperationCanceledException) { }
    }
    Console.WriteLine("MP4 Chinese and English cues, seek, gap, end and cancellation passed " + source.Scheme);
    return movie;
}

if (args.Contains("--embedded") && !args.Contains("--stream"))
{
    var file = Path.GetFullPath(args[Array.IndexOf(args, "--embedded") + 1]);
    await VerifyEmbedded(new Uri(file));
    Check((await Mp4Captions.Open(new Uri(Path.Combine(AppContext.BaseDirectory, "scene1.mp4")), default)).Tracks.Count == 0);
    var temp = Directory.CreateTempSubdirectory("wwp-embedded-");
    try
    {
        var original = await Mp4Captions.Open(new Uri(file), default);
        PlaybackProgress OpenPrefs(string origin = "site", string? member = "one", string key = "episode") =>
            new(origin, member, key, temp.FullName);
        var selected = CaptionPreference.For(original, original.Tracks[1]);
        Check(OpenPrefs().SaveSubtitle(selected));
        var resumed = OpenPrefs();
        resumed.Line = "international";
        var freshMovie = await Mp4Captions.Open(new Uri(file), default);
        var restored = resumed.ReadSubtitle()!.Match(freshMovie)!;
        Check(await restored.Text(restored.At(12)!.Value, default) == "English subtitle track");
        Check(OpenPrefs("another").ReadSubtitle() == null && OpenPrefs(member: "two").ReadSubtitle() == null
            && OpenPrefs(key: "second").ReadSubtitle() == null && OpenPrefs(member: null).ReadSubtitle() == null);
        Check(resumed.SaveSubtitle(CaptionPreference.Off) && OpenPrefs().ReadSubtitle() == CaptionPreference.Off);
        File.WriteAllText(Directory.GetFiles(temp.FullName, "*.subtitle").Single(), "{");
        Check(OpenPrefs().ReadSubtitle() == null);
        Check(resumed.SaveSubtitle(selected) && resumed.SaveSubtitle(null) && OpenPrefs().ReadSubtitle() == null);
        Console.WriteLine("Caption memory passed: English, off, episode, route, account, site, corruption and removal");
        var script = Path.Combine(temp.FullName, "gap.srt");
        var timed = Path.Combine(temp.FullName, "gap.mp4");
        File.WriteAllText(script, """
            1
            00:00:01,000 --> 00:00:02,000
            第一行

            2
            00:00:03,500 --> 00:00:06,000
            Second

            3
            00:00:06,000 --> 00:00:10,000
            Third

            """);
        using (var mux = Process.Start(new ProcessStartInfo("ffmpeg")
        {
            UseShellExecute = false,
            ArgumentList = { "-nostdin", "-loglevel", "error", "-i", file, "-i", script,
                "-map", "0:v:0", "-map", "1:s:0", "-c:v", "copy", "-c:s", "mov_text", timed }
        })!)
        {
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15));
            try { await mux.WaitForExitAsync(timeout.Token); }
            finally { if (!mux.HasExited) { mux.Kill(true); await mux.WaitForExitAsync(); } }
            Check(mux.ExitCode == 0);
        }
        var track = (await Mp4Captions.Open(new Uri(timed), default)).Tracks.Single();
        Check(track.At(0.999) == null && track.At(2) == null && track.At(3.499) == null);
        Check(track.At(2, 1) == null && track.At(2, 1.5) == track.At(3.5));
        Check(await track.Text(track.At(6)!.Value, default) == "Third" && track.At(10) == null);
        Check(await track.Text(track.At(5.999)!.Value, default) == "Second");
        Check(await track.Text(track.At(1)!.Value, default) == "第一行");
        Console.WriteLine("Tail index, cue gaps, adjacent cues and reverse seeks passed");

        var invalid = Path.Combine(temp.FullName, "invalid.mp4");
        var bytes = File.ReadAllBytes(file);
        foreach (var length in new[] { 0, 4, 16, 50, bytes.Length / 2 })
        {
            File.WriteAllBytes(invalid, bytes[..length]);
            try { Check((await Mp4Captions.Open(new Uri(invalid), default)).Tracks.Count == 0); }
            catch (InvalidDataException) { }
        }
        var offset = bytes.AsSpan().LastIndexOf("stco"u8);
        Check(offset > 0);
        bytes.AsSpan(offset + 12, 4).Fill(255);
        File.WriteAllBytes(invalid, bytes);
        Check((await Mp4Captions.Open(new Uri(invalid), default)).Tracks.Single().Language == "中文");
        try { await Mp4Captions.Open(new Uri("https://example.invalid/movie.mp4"), default); throw new Exception("Non-bridge URI accepted"); }
        catch (InvalidDataException) { }
    }
    finally { temp.Delete(true); }
    Console.WriteLine("No tracks, truncation, invalid sample offsets, independent tracks and non-bridge rejection passed");
    return;
}
if (args.Contains("--captions"))
{
    var sample = Path.Combine(AppContext.BaseDirectory, "scene0.mp4");
    var path = SubtitleTrack.Adjacent(sample)!;
    Check(path.EndsWith("scene0.srt"));
    var track = SubtitleTrack.Load(path);
    Check(track.TextAt(TimeSpan.Zero, 500) == "");
    Check(track.TextAt(TimeSpan.Zero, 0).Contains("Light lingers"));
    Check(track.TextAt(TimeSpan.FromSeconds(8), 0).Contains("lake"));
    Check(track.TextAt(TimeSpan.FromSeconds(8), 500).Contains("Light lingers"));
    Check(track.TextAt(TimeSpan.FromSeconds(24), 0) == "");
    Check(track.TextAt(TimeSpan.FromSeconds(7.5), -500).Contains("lake"));
    var vtt = SubtitleTrack.Load(Path.Combine(AppContext.BaseDirectory, "WWPCaptionProbe67.vtt"));
    Check(vtt.TextAt(TimeSpan.FromSeconds(1), 0) == "WWP subtitle import verified");
    var temp = Directory.CreateTempSubdirectory("wwp-subtitles-");
    try
    {
        var file = Path.Combine(temp.FullName, "video.vtt");
        File.WriteAllText(file, "WEBVTT\n\nNOTE ignore\n00:00.000 --> 00:09.000\ninvalid\n\n" +
            "00:02.000 --> 00:04.000 align:start\n<i>第二</i>\n\n1\n00:00:01,000 --> 00:00:08,000\nA &amp; B", System.Text.Encoding.Unicode);
        var adjacent = SubtitleTrack.Adjacent(Path.ChangeExtension(file, ".mp4"));
        Check(adjacent == file);
        var overlap = SubtitleTrack.Load(file);
        Check(overlap.TextAt(TimeSpan.FromSeconds(3), 0) == "A & B\n第二");
        Check(overlap.TextAt(TimeSpan.FromSeconds(4), 0) == "A & B");
        Check(overlap.TextAt(TimeSpan.Zero, 0) == "");
        File.WriteAllText(file, "00:10.000 --> 00:09.000\ninvalid");
        try { SubtitleTrack.Load(file); throw new Exception("Invalid interval accepted"); }
        catch (InvalidDataException) { }
    }
    finally { temp.Delete(true); }
    Console.WriteLine("Subtitle checks passed: SRT, WebVTT, UTF-16, adjacent files, seek, delay, overlap and invalid input");
    return;
}
const string fixture = "http://127.0.0.1:18567";
using var app = new CatalogClient(fixture);
using var other = new CatalogClient(fixture);
Check(await app.Login("readonly@example.test", Guid.NewGuid().ToString()) == "测试观众");
try { await other.List(""); throw new Exception("Shared cookie detected"); }
catch (SessionExpired) { }
if (args.Contains("--stream"))
{
    try { await app.Quote("demo/episode","international"); throw new Exception("Read-only user accepted"); }
    catch (PlaybackError) { }
}
var page = await app.List("");
Check(page.Results.Length == 1 && page.HasMore == true);
var next = await app.List("", page.NextOffset!.Value, page.CatalogRevision);
Check(next.Results[0].Name == "日落之前" && next.HasMore == false);
var film = await app.GetDetail(page.Results[0]);
Check(film.Description == "冬夜的湖面" && film.Info.Contains("2026"));
Check(await app.GetPoster(film) is { Length: > 100 });
Check(await app.GetPoster(new CatalogFilm("ignored","ignored", Metadata:
    new FilmMetadata(null,null,null,null,"https://example.invalid/image",null))) == null);
Check((await app.List("a+b")).Results.Single().Name == "搜索命中");
if (args.Contains("--shelf")) await ExerciseShelf(app, film);
try { await app.List("expired"); throw new Exception("Expired session accepted"); }
catch (SessionExpired) { }
Check(app.Shelf == null && !app.CanUseShelf);
await other.Login("viewer@example.test", Guid.NewGuid().ToString());
var firstEpisode = (await other.GetDetail(film)).Variants!.Single();
Check(firstEpisode.Label == "第一集");
if (args.Contains("--stream")) await ExercisePlayback(other, args.Contains("--decode"), firstEpisode,
    args.Contains("--embedded") ? Path.GetFullPath(args[Array.IndexOf(args, "--embedded") + 1]) : null);
if (args.Contains("--shelf"))
{
    Check(other.Shelf == null && other.CanUseShelf);
    await other.RefreshShelf();
    Check(other.Shelf?.Revision == "0");
}
await other.Logout();
Check(other.Shelf == null && !other.CanUseShelf);
try { await other.List(""); throw new Exception("Logged out session accepted"); }
catch (SessionExpired) { }
Console.WriteLine("Catalog checks passed: isolation, paging, details, poster, search, expiry, episodes and logout");

static async Task ExerciseShelf(CatalogClient client, CatalogFilm film)
{
    Check(!client.CanPlay && client.CanUseShelf && client.Shelf == null);
    await client.RefreshShelf();
    Check(client.Shelf?.Entries.Length == 0 && MemberShelf.IsSeries(film));
    var movie = new CatalogFilm("movie", "Test Film");
    Check(!MemberShelf.IsSeries(movie));
    Check(await client.GetShelfDetail(movie) == null);
    Check((await client.GetShelfDetail(film))?.Name == film.Name);
    try { await client.TryMark(movie, WatchMark.Watching); throw new Exception("Movie accepted as series"); }
    catch (ArgumentException) { }
    Check(await client.TryMark(film, WatchMark.WantToWatch));
    Check(client.Shelf!.MarkFor(film) == WatchMark.WantToWatch);
    Check(client.Shelf.Filter(" 极夜 ", WatchMark.WantToWatch).Single().Result.Name == film.Name);
    Check(client.Shelf.Filter("不存在", null).Length == 0);
    Check(client.Shelf.Filter("", WatchMark.Watching).Length == 0);
    Check(!await client.TryMark(film, WatchMark.Watched));
    Check(client.Shelf!.Revision == "2" && client.Shelf.MarkFor(film) == WatchMark.Watching);
    Check(client.Shelf.Filter("", WatchMark.Watching).Single().Status == "在看");
    Check(await client.TryMark(film, WatchMark.Watched));
    Check(client.Shelf!.MarkFor(film) == WatchMark.Watched);
    Check(await client.TryMark(film, WatchMark.Watched));
    Check(client.Shelf!.Entries.Length == 0 && client.Shelf.Revision == "4");
    var legacy = new ShelfEntry(movie.AssetKey, movie, null, null, null, DateTimeOffset.UnixEpoch);
    var recent = new ShelfEntry(film.AssetKey, film, null, null, DateTimeOffset.UtcNow, null);
    var mixed = new MemberShelf("test", [legacy, recent]);
    Check(mixed.Filter("film", WatchMark.WantToWatch).Single() == legacy);
    Check(mixed.Filter("", null).SequenceEqual(new[] { recent, legacy }));
    Console.WriteLine("Shelf checks passed: browse-only, add, filter, search, conflict refresh, update, remove and legacy favorites");
}

static async Task ExercisePlayback(CatalogClient client, bool decode, Episode episode, string? embedded)
{
    const string key = "demo/episode";
    try { await client.Quote(key, "domestic"); throw new Exception("Unready route accepted"); }
    catch (PlaybackError) { }
    var quote = await client.Quote(key, "international");
    Check(quote.Credits == 2 && quote.Chargeable && quote.CanAfford);
    using var cancel = new CancellationTokenSource();
    await using (var queued = new CatalogClient.Playback(client, quote))
    {
        try { await queued.Start(_ => cancel.Cancel(), cancel.Token); throw new Exception("Cancellation ignored"); }
        catch (OperationCanceledException) when (cancel.IsCancellationRequested) { }
    }
    await using (var changed = new CatalogClient.Playback(client, quote))
    {
        try { await changed.Start(_ => {}, default); throw new Exception("Price change ignored"); }
        catch (PlaybackError e) { Check(e.Message.Contains("费用")); }
    }
    var directory = Directory.CreateTempSubdirectory("wwp-test-");
    try
    {
        using var player = new HttpClient(new HttpClientHandler { UseProxy = false }) { Timeout = TimeSpan.FromSeconds(5) };
        var originalFile = embedded ?? Path.Combine(AppContext.BaseDirectory, "scene1.mp4");
        var clip = File.ReadAllBytes(originalFile);
        Uri? previous = null;
        for (int i = 0; i < 2; i++)
        {
            var progress = client.Progress(key, directory.FullName);
            Check(progress.Seconds == (i == 0 ? 0 : 12));
            await using (var run = new CatalogClient.Playback(client, quote))
            {
                var uri = await run.Start(_ => {}, default);
                Check(uri.IsLoopback && uri.Query == "" && uri != previous);
                if (embedded != null)
                {
                    var movie = await VerifyEmbedded(uri);
                    if (i == 0)
                    {
                        Check(progress.ReadSubtitle() == null);
                        Check(progress.SaveSubtitle(CaptionPreference.For(movie, movie.Tracks[1])));
                    }
                    else
                    {
                        var selected = progress.ReadSubtitle()!.Match(movie)!;
                        Check(await selected.Text(selected.At(progress.Seconds)!.Value, default) == "English subtitle track");
                        Check(progress.SaveSubtitle(CaptionPreference.Off));
                        Check(client.Progress(key, directory.FullName).ReadSubtitle() == CaptionPreference.Off);
                        Console.WriteLine("English restored across separate authorized playback URLs, then turned off");
                    }
                }
                using var bad = await player.GetAsync(new Uri(uri, "/unrelated"));
                Check((int)bad.StatusCode == 404);
                using var head = await player.SendAsync(new HttpRequestMessage(HttpMethod.Head, uri));
                Check(head.Content.Headers.ContentLength == clip.Length);
                var from = i == 0 ? 0 : clip.Length / 2;
                using var req = new HttpRequestMessage(HttpMethod.Get, uri);
                req.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(from, from + 2047);
                using var response = await player.SendAsync(req);
                Check((int)response.StatusCode == 206 && response.Content.Headers.ContentRange?.From == from);
                Check((await response.Content.ReadAsByteArrayAsync()).SequenceEqual(clip.Skip(from).Take(2048)));
                if (decode)
                {
                    var options = episode.StartOptions(progress.Duration);
                    Check(options is [{ Start: 0 }, { Title: "湖心", Start: 11.5 }, { Title: "第 3 集", Start: 19 }]);
                    var position = progress.StartAt(24, false, i == 0 ? options[1] : null);
                    Check(position == (i == 0 ? 11.5 : 12));
                    var start = position.ToString(System.Globalization.CultureInfo.InvariantCulture);
                    var original = await FrameHash(originalFile, start);
                    Check(original == await FrameHash(uri.AbsoluteUri, start));
                    Console.WriteLine($"Verified matching decoded frames at {start} seconds");
                }
                if (i == 0)
                {
                    await run.Renew();
                    progress.Save(12, 24);
                    Check(progress.StartAt(24, false) == 12);
                    Check(progress.StartAt(24, true) == 0);
                    Check(progress.StartAt(10, false) == 0);
                    Check(client.Progress(key, directory.FullName).Seconds == 12);
                    Check(new PlaybackProgress(fixture, "other", key, directory.FullName).Seconds == 0);
                    Check(client.Progress("other", directory.FullName).Seconds == 0);
                }
                else progress.Save(24, 24, true);
                Check(!progress.WriteFailed);
                previous = uri;
            }
            try { await player.GetAsync(previous); throw new Exception("Bridge still listening"); }
            catch (HttpRequestException) { }
        }
        Check(client.Progress(key, directory.FullName).Seconds == 0);
    }
    finally { directory.Delete(true); }
    Console.WriteLine("Playback checks passed: cancellation, repricing, renewal, range bytes, progress and cleanup");
}

static async Task<string> FrameHash(string source, string start)
{
    var info = new ProcessStartInfo("ffmpeg")
    {
        UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true,
        ArgumentList = { "-nostdin", "-loglevel", "error", "-ss", start, "-i", source, "-map", "0:v:0",
            "-frames:v", "12", "-f", "framehash", "-" }
    };
    info.Environment["no_proxy"] = "127.0.0.1,localhost";
    using var process = Process.Start(info)!;
    var output = process.StandardOutput.ReadToEndAsync();
    var errors = process.StandardError.ReadToEndAsync();
    using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15));
    try { await process.WaitForExitAsync(timeout.Token); }
    finally { if (!process.HasExited) process.Kill(true); }
    await errors;
    Check(process.ExitCode == 0);
    var frames = (await output).Split('\n').Where(line => line.StartsWith("0,")).ToList();
    Check(frames.Count == 12);
    return string.Join("\n", frames);
}

sealed class CancelFirstMovie(CancellationTokenSource source) : IProgress<int>
{
    public void Report(int count)
    {
        if (count == 1) source.Cancel();
    }
}

sealed class ConfirmationHandler(string scenario, CancellationTokenSource stop) : HttpMessageHandler
{
    public int Posts, Checks, Logouts;
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        var response = new HttpResponseMessage();
        if (request.Method == HttpMethod.Post && request.RequestUri!.AbsolutePath == "/api/auth/email-login")
        {
            Posts++;
            if (scenario == "wrongPassword") response.StatusCode = System.Net.HttpStatusCode.Unauthorized;
            if (scenario == "post") throw new HttpRequestException(HttpRequestError.ConnectionError);
            if (scenario == "postHold")
            {
                response.StatusCode = System.Net.HttpStatusCode.TooManyRequests;
                response.Headers.Add("Retry-After", "2");
            }
            response.Content = new StringContent("""{"csrfToken":"issued"}""");
        }
        else if (request.Method == HttpMethod.Post && request.RequestUri!.AbsolutePath == "/api/auth/logout")
        {
            token.ThrowIfCancellationRequested();
            if (request.Headers.GetValues("x-wwpdw-csrf-token").Single() != "issued") throw new InvalidOperationException();
            Logouts++;
            if (scenario == "later") throw new HttpRequestException(HttpRequestError.ConnectionError);
            response.Content = new StringContent("""{"ok":true}""");
        }
        else if (request.Method == HttpMethod.Get && request.RequestUri!.AbsolutePath == "/api/auth/check")
        {
            Checks++;
            if (scenario is "missingId" or "unknownRole" or "blankToken")
            {
                response.Content = new StringContent(System.Text.Json.JsonSerializer.Serialize(new {
                    role = scenario == "unknownRole" ? "unknown" : "member",
                    member = new { id = scenario == "missingId" ? null : "a", canPlay = true },
                    csrfToken = scenario == "blankToken" ? " " : "fixture"
                }));
                return Task.FromResult(response);
            }
            if (scenario == "twice" || Checks == 1 && scenario == "drop")
                throw new HttpRequestException(HttpRequestError.ResponseEnded);
            if (Checks == 1)
            {
                response.StatusCode = scenario == "limited" ? System.Net.HttpStatusCode.TooManyRequests
                    : System.Net.HttpStatusCode.ServiceUnavailable;
                if (scenario == "rejectedCheck") response.StatusCode = System.Net.HttpStatusCode.Unauthorized;
                if (scenario is "restore408" or "restoreHold") response.StatusCode = System.Net.HttpStatusCode.RequestTimeout;
                if (scenario == "restoreHold")
                {
                    var now = DateTimeOffset.FromUnixTimeSeconds(DateTimeOffset.UtcNow.ToUnixTimeSeconds() - 3600);
                    response.Headers.Date = now;
                    response.Headers.RetryAfter = new(now.AddSeconds(2));
                }
                if (scenario == "later") response.Headers.Add("Retry-After", "5");
                if (scenario == "cancel") stop.CancelAfter(50);
            }
            else response.Content = new StringContent("""{"role":"member","member":{"name":"viewer","id":"a"},"csrfToken":"fixture"}""");
        }
        else throw new InvalidOperationException();
        return Task.FromResult(response);
    }
}

sealed class GrantHandler(string scenario, CancellationTokenSource stop) : HttpMessageHandler
{
    public int Attempts;
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        var response = new HttpResponseMessage();
        switch (request.RequestUri!.AbsolutePath)
        {
            case "/api/auth/email-login": response.Content = new StringContent("{}"); break;
            case "/api/auth/check":
                response.Content = new StringContent("""{"role":"member","member":{"id":"a","name":"viewer","canPlay":true},"csrfToken":"fixture"}""");
                break;
            case "/api/auth/logout": response.Content = new StringContent("""{"ok":true}"""); break;
            case "/api/direct-download":
                Attempts++;
                if (scenario == "cancel") stop.CancelAfter(50);
                if (scenario == "limited") response.StatusCode = System.Net.HttpStatusCode.TooManyRequests;
                else if (scenario == "denied") response.StatusCode = System.Net.HttpStatusCode.Forbidden;
                else if (Attempts == 1 || scenario == "twice") throw new HttpRequestException(HttpRequestError.ResponseEnded);
                else response.Content = new StringContent("""{"assetKey":"demo/episode","downloadUrl":"https://example.test/media"}""");
                break;
            default: throw new InvalidOperationException();
        }
        return Task.FromResult(response);
    }
}

sealed class RestoreHandler(bool? email) : HttpMessageHandler
{
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        if (request.Method != HttpMethod.Get || request.RequestUri?.AbsolutePath != "/api/auth/check")
            throw new InvalidOperationException();
        return Task.FromResult(new HttpResponseMessage {
            Content = System.Net.Http.Json.JsonContent.Create(new {
                role = "member", member = new { id = "a", name = "viewer", emailAccount = email }, csrfToken = "fixture"
            })
        });
    }
}

sealed class DeviceHandler : HttpMessageHandler
{
    public int Deletes;
    private string? installation;
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        if (Deletes > 0) {
            var ended = new HttpResponseMessage(System.Net.HttpStatusCode.Unauthorized);
            ended.Headers.Add("x-wwpdw-session-end", "device_replaced");
            return Task.FromResult(ended);
        }
        var path = request.RequestUri!.AbsolutePath;
        if (path is "/api/auth/email-login" or "/api/auth/check")
        {
            var header = request.Headers.GetValues("x-wwpdw-device").Single();
            installation ??= header;
            if (header != installation || !header.StartsWith("windows:") || !Guid.TryParse(header[8..], out _))
                throw new InvalidOperationException();
        }
        object data;
        if (path == "/api/auth/email-login")
        {
            using var document = System.Text.Json.JsonDocument.Parse(request.Content!.ReadAsStream(token));
            if (!document.RootElement.TryGetProperty("replaceDevice", out var choice))
            {
                return Task.FromResult(new HttpResponseMessage(System.Net.HttpStatusCode.Conflict) {
                    Content = System.Net.Http.Json.JsonContent.Create(new {
                        code = "DEVICE_LIMIT", remaining = 1,
                        devices = Enumerable.Range(1, 3).Select(i => new {
                            device = "App", suffix = "abc00" + i, lastSeenAt = DateTimeOffset.UtcNow, replaceDevice = "choice" + i
                        })
                    })
                });
            }
            if (choice.GetString() != "choice2") throw new InvalidOperationException();
            data = new { csrfToken = "initial" };
        }
        else if (path == "/api/auth/check") data = new { csrfToken = "verified", role = "member",
            member = new { id = "viewer", name = "Test", emailAccount = true } };
        else if (path == "/api/auth/devices" && request.Method == HttpMethod.Get)
            data = new { devices = new[] { true, false }.Select(current => new {
                current, id = new string(current ? 'a' : 'b', 64), activeCount = 1,
                device = "App", lastSeenAt = DateTimeOffset.UtcNow,
                logins = new[] { new { createdAt = DateTimeOffset.UtcNow, status = "active", provider = "password" } }
            }) };
        else if (path == "/api/auth/devices/" + new string('b', 64) && request.Method == HttpMethod.Delete &&
                 request.Headers.GetValues("x-wwpdw-csrf-token").Single() == "verified" &&
                 request.Headers.GetValues("Origin").Single() == request.RequestUri.GetLeftPart(UriPartial.Authority))
        {
            Deletes++;
            data = new { self = false };
        }
        else throw new InvalidOperationException();
        return Task.FromResult(new HttpResponseMessage { Content = System.Net.Http.Json.JsonContent.Create(data) });
    }
}
