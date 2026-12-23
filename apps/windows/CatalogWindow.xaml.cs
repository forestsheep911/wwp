using System.IO;
using System.Windows.Media;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media.Imaging;

namespace WWP;

public partial class CatalogWindow : Window
{
    private CatalogClient? client;
    private string? revision;
    private int? next;
    private string query = "";
    private CatalogPage? savedBrowse;
    private readonly RecentSearches recentSearches = new();
    private int channelIndex, sortIndex;
    private readonly ComboBoxItem extrasChannel = new() { Content = "短剧", Tag = "extras" };
    private readonly LogoutNotice logoutNotice = new();
    private bool closed, busy;
    private CatalogFilm? selectedFilm;
    private bool showingShelf, updatingList;
    private CancellationTokenSource? pending;
    private CancellationTokenSource? loginRequest;
    private void CancelSignIn(object sender, RoutedEventArgs e)
    {
        if (loginRequest == null) return;
        CancelLogin.IsEnabled = false;
        Notice.Text = "正在取消…";
        loginRequest.Cancel();
    }

    private async Task<string> AwaitLogin(Func<CancellationToken, Task<string>> request, bool restoring)
    {
        using var cancel = new CancellationTokenSource();
        loginRequest = cancel;
        CancelLogin.Content = restoring ? "取消恢复" : "取消登录";
        CancelLogin.IsEnabled = true;
        CancelLogin.Visibility = Visibility.Visible;
        string action = restoring ? "正在恢复登录" : "正在登录";
        Notice.Text = action + "…";
        var elapsed = System.Diagnostics.Stopwatch.StartNew();
        var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        timer.Tick += (_, _) => {
            if (!closed && !cancel.IsCancellationRequested && elapsed.Elapsed.TotalSeconds >= 5)
                Notice.Text = $"{action}，已等 {(int)elapsed.Elapsed.TotalSeconds} 秒。首次启动可能较慢。";
        };
        timer.Start();
        try
        {
            var name = await request(cancel.Token);
            cancel.Token.ThrowIfCancellationRequested();
            return name;
        }
        catch (Exception) when (cancel.IsCancellationRequested) { throw new LoginCancelled(); }
        finally
        {
            timer.Stop();
            CancelLogin.Visibility = Visibility.Collapsed;
            loginRequest = null;
        }
    }

    private sealed class LoginCancelled : Exception { }
    private string progressLine = "domestic";
    private const string Origin = CatalogClient.Cloud;

    public CatalogWindow() => InitializeComponent();

    private async Task Run(Func<Task> action)
    {
        if (busy || closed) return;
        busy = true;
        ContentArea.IsEnabled = false;
        Notice.Text = "正在连接…";
        try { await action(); }
        catch (PlaybackError e) { Notice.Text = e.Message; }
        catch (OperationCanceledException) when (pending?.IsCancellationRequested == true) { Notice.Text = "已取消播放。"; }
        catch (SessionExpired error) { Reset(error.Notice ?? (Browse.IsVisible ? "登录已过期，请重新登录。" : CatalogClient.LoginFailure(error)), Access.IsVisible); }
        catch (Exception error) when (Access.IsVisible)
        {
            Reset(CatalogClient.LoginFailure(error), true);
            ApplyLoginWait(error);
        }
        catch (Exception) {
            Notice.Text = pending == null ? "加载失败，请检查网络后重试。" : "播放请求中断，请检查网络后重试。";
        }
        finally
        {
            RemoveRestrictedRows();
            busy = false;
            ContentArea.IsEnabled = true;
            if (closed) await FinishShutdown();
        }
    }

    private void Reset(string message, bool keepCredentials = false)
    {
        logoutNotice.Invalidate();
        if (client != null && retained && !AccountStorage.Forget()) message += " 无法清除本机登录。";
        retained = false;
        area = "";
        Zone.Visibility = Visibility.Collapsed;
        Channel.IsEnabled = true;
        SiteHistory.Visibility = Visibility.Collapsed;
        progressLine = "domestic";
        client?.Dispose();
        client = null;
        SetShelfMode(false);
        ShelfTerm.Clear();
        ShelfFilter.SelectedIndex = 0;
        ShelfResults.ItemsSource = null;
        SwitchShelf.Visibility = Visibility.Collapsed;
        Browse.Visibility = Visibility.Collapsed;
        Access.Visibility = Visibility.Visible;
        if (!keepCredentials)
        {
            Email.Clear();
            Secret.Clear();
        }
        Term.Clear();
        Results.Items.Clear();
        next = null;
        revision = null;
        query = "";
        savedBrowse = null;
        ClearSearchHistory();
        channelIndex = Channel.SelectedIndex = 0;
        Channel.Items.Remove(extrasChannel);
        sortIndex = BrowseSort.SelectedIndex = 0;
        BrowseFilters.Visibility = Visibility.Visible;
        Viewer.Text = "";
        ClearDetail();
        More.Visibility = Visibility.Collapsed;
        Notice.Text = message;
    }

    private void LoginKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter || Keyboard.Modifiers != ModifierKeys.None) return;
        e.Handled = true;
        if (e.IsRepeat || busy || closed) return;
        if (sender == Email && !string.IsNullOrWhiteSpace(Email.Text))
            Secret.Focus();
        else
            SignIn(sender, e);
    }

    private string SelectReplacement(CatalogClient.DeviceLimit limit)
    {
        var list = new StackPanel { Margin = new Thickness(18) };
        var dialog = new Window {
            Owner = this, Title = "已达到 3 台设备上限", Width = 510, Height = 400,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, Background = Background, Foreground = Foreground,
            Content = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }
        };
        list.Children.Add(new TextBlock { Text = limit.Remaining > 1 ? $"还需选择 {limit.Remaining} 台，选齐后才会退出。" : "选择一台旧设备退出，为本机腾出名额。" });
        string? choice = null;
        foreach (var device in limit.Devices)
        {
            var title = $"{device.Device} #{device.Suffix}";
            var button = new Button { Content = $"{title} · 最近活跃 {device.LastSeenAt.LocalDateTime:g}" };
            button.Click += (_, _) => {
                if (limit.Remaining == 1 && MessageBox.Show(dialog, $"退出所选设备并登录本机？最后选择的是 {title}。",
                    "确认退出", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes) return;
                choice = device.ReplaceDevice;
                dialog.DialogResult = true;
            };
            list.Children.Add(button);
        }
        list.Children.Add(new Button { Content = "取消登录", IsCancel = true });
        if (dialog.ShowDialog() != true || choice == null || closed) throw new LoginCancelled();
        return choice;
    }

    private async void SignIn(object sender, RoutedEventArgs e)
    {
        if (busy || closed || !Access.IsVisible || loginWait != null) return;
        logoutNotice.Invalidate();
        var address = CatalogClient.LoginAddress(Email.Text);
        if (address == null) { Notice.Text = "请输入邮箱地址。"; Email.Focus(); return; }
        using var value = Secret.SecurePassword;
        if (value.Length == 0) { Notice.Text = "请输入密码。"; Secret.Focus(); return; }
        await Run(async () => {
            client = new CatalogClient(Origin);
            string name;
            try
            {
                string? replacement = null;
                while (true)
                {
                    try {
                        name = await AwaitLogin(token => client.Login(address, Secret.Password, token, replacement), restoring: false);
                        break;
                    }
                    catch (CatalogClient.LimitReached error) when (!closed) {
                        replacement = SelectReplacement(error.Limit);
                    }
                }
            }
            catch (LoginCancelled)
            {
                Secret.Clear();
                Reset("已取消登录。", true);
                return;
            }
            Secret.Clear();
            Email.Clear();
            if (closed) return;
            SaveSession();
            ShowCatalog(name);
            await Load("", 0);
        });
    }

    private async Task EndSession()
    {
        var current = client;
        client = null;
        if (current == null) return;
        if (closed && retained) { current.Dispose(); return; }
        if (!closed) {
            retained = false;
            KeepLogin.IsChecked = false;
            if (!AccountStorage.Forget()) MessageBox.Show(this, "无法删除保存的会话。请确认服务器已退出。");
        }
        if (!closed) Reset("已在本机退出。");
        await logoutNotice.Finish(current, message => {
            if (!closed) Notice.Text = message;
        });
    }
    private async Task FinishShutdown()
    {
        try { await EndSession().WaitAsync(TimeSpan.FromSeconds(4)); }
        catch (TimeoutException) { }
        finally { Application.Current?.Shutdown(); }
    }

    private async void ClosedWindow(object? sender, EventArgs e)
    {
        closed = true;
        loginTimer.Stop();
        Application.Current.Deactivated -= LockOnLeave;
        loginRequest?.Cancel();
        pending?.Cancel();
        if (!busy) await FinishShutdown();
        else
        {
            // Do not keep a headless process alive if a request ignores cancellation.
            await Task.Delay(TimeSpan.FromSeconds(5));
            Application.Current?.Shutdown();
        }
    }
    private async void OpenDevices(object sender, RoutedEventArgs e) => await Run(async () =>
    {
        if (client is not { } source) return;
        while (!closed && source == client)
        {
            var devices = await source.Devices();
            if (closed || source != client) return;
            Notice.Text = "";
            var list = new StackPanel { Margin = new Thickness(18) };
            var dialog = new Window {
                Owner = this, Title = "登录设备", Width = 510, Height = 540,
                WindowStartupLocation = WindowStartupLocation.CenterOwner,
                Background = Background, Foreground = Foreground,
                Content = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }
            };
            CatalogClient.LoginDevice? target = null;
            var refresh = new Button { Content = "刷新", HorizontalAlignment = HorizontalAlignment.Right };
            refresh.Click += (_, _) => dialog.DialogResult = true;
            list.Children.Add(refresh);
            var used = devices.Count(item => item.ActiveCount > 0);
            var quota = source.Administrator ? "管理员不限数量" : used > 3 ? $"请移除 {used - 3} 台旧设备" : "最多 3 台";
            list.Children.Add(new TextBlock { Text = $"已登录 {used} 台 · {quota}" });
            foreach (var item in devices)
            {
                var state = item.Current ? "当前设备" : item.Removable ? "已登录" : "已退出或失效";
                list.Children.Add(new TextBlock { Text = item.Title + "   ·   " + state,
                    FontWeight = FontWeights.Bold, Margin = new Thickness(0, 14, 0, 4) });
                if (item.Logins.FirstOrDefault() is { } recent)
                    list.Children.Add(new TextBlock { Text = $"最近登录 {recent.CreatedAt.LocalDateTime:g}" });
                list.Children.Add(new TextBlock { Text = $"最近活跃 {item.LastSeenAt.LocalDateTime:g}" });
                var history = new StackPanel();
                foreach (var login in item.Logins)
                {
                    var method = login.Provider switch { "password" => "密码", "passcode" => "通行码", _ => "其他" };
                    var status = login.Status switch { "active" => "已登录", "revoked" => "已退出", _ => "已失效" };
                    history.Children.Add(new TextBlock { Text = $"{login.CreatedAt.LocalDateTime:g} · {method} · {status}" });
                }
                list.Children.Add(new Expander { Header = "登录记录", Content = history, Foreground = Foreground });
                if (!item.Removable) continue;
                var remove = new Button { Content = "退出此设备", HorizontalAlignment = HorizontalAlignment.Left };
                remove.Click += (_, _) => {
                    if (MessageBox.Show(dialog, $"结束本账号在 {item.Title} 上的全部登录？", "确认退出",
                        MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes) return;
                    target = item;
                    dialog.DialogResult = true;
                };
                list.Children.Add(remove);
            }
            if (dialog.ShowDialog() != true || closed || source != client) return;
            if (target != null) await source.RevokeDevice(target);
        }
    });

    private async void SignOut(object sender, RoutedEventArgs e)
    {
        if (!busy && !closed) await EndSession();
    }
    private void ClearSearchHistory()
    {
        recentSearches.Clear();
        SearchHistory.Visibility = Visibility.Collapsed;
    }
    private void OpenSearchHistory(object sender, RoutedEventArgs e)
    {
        var menu = new ContextMenu { PlacementTarget = SearchHistory,
            Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        menu.Items.Add(new MenuItem { Header = "本次登录的最近搜索", IsEnabled = false });
        foreach (var term in recentSearches.Terms)
        {
            var option = new MenuItem { Header = new TextBlock { Text = term, MaxWidth = 360,
                TextTrimming = TextTrimming.CharacterEllipsis }, ToolTip = term };
            option.Click += async (_, _) =>
            {
                Term.Text = term;
                await Run(() => Load(term, 0));
            };
            menu.Items.Add(option);
        }
        menu.Items.Add(new Separator());
        var clear = new MenuItem { Header = "清空最近搜索" };
        clear.Click += (_, _) => ClearSearchHistory();
        menu.Items.Add(clear);
        menu.IsOpen = true;
    }
    private async void Search(object sender, RoutedEventArgs e) => await Run(() => Load(Term.Text.Trim(), 0));
    private void SearchKey(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter) { e.Handled = true; Search(sender, e); }
    }
    private void ShowAll(object sender, RoutedEventArgs e) { Term.Clear(); Search(sender, e); }
    private async void Next(object sender, RoutedEventArgs e)
    {
        if (query.Length == 0 && ((ComboBoxItem)BrowseSort.SelectedItem).Tag as string == "random")
            await Run(() => Load("", 0));
        else if (next is int offset) await Run(() => Load(query, offset));
    }
    private async void FilterCatalog(object sender, SelectionChangedEventArgs e)
    {
        if (client == null || busy || closed || updatingList) return;
        await Run(() => {
            if (sender == Channel)
            {
                if (Channel.SelectedItem == extrasChannel) BrowseSort.SelectedIndex = 1;
                else if (e.RemovedItems.Contains(extrasChannel)) BrowseSort.SelectedIndex = 0;
            }
            return Load("", 0);
        });
        updatingList = true;
        try
        {
            Channel.SelectedIndex = channelIndex;
            BrowseSort.SelectedIndex = sortIndex;
        }
        finally { updatingList = false; }
    }

    private async Task Load(string term, int offset)
    {
        var page = term == "" && offset == 0 && query != "" ? savedBrowse : null;
        page ??= await client!.List(term, offset, offset == 0 ? null : revision,
            (string)((ComboBoxItem)Channel.SelectedItem).Tag, (string)((ComboBoxItem)BrowseSort.SelectedItem).Tag);
        if (closed) return;
        int cursor = offset;
        var random = term.Length == 0 && ((ComboBoxItem)BrowseSort.SelectedItem).Tag as string == "random";
        for (int i = 0; i < 3 && !random && term == "" && !page.Results.Any(VisibleHere)
            && page.Reset != true && page.Next(cursor) is int more; i++)
        {
            cursor = more;
            page = await client!.List(term, cursor, page.CatalogRevision ?? revision,
                (string)((ComboBoxItem)Channel.SelectedItem).Tag, (string)((ComboBoxItem)BrowseSort.SelectedItem).Tag);
            if (closed) return;
        }
        if (term == "") savedBrowse = null;
        else if (query == "" && (Results.Items.Count > 0 || revision != null))
            savedBrowse = CatalogPage.Snapshot(Results.Items.Cast<CatalogFilm>(), revision, next);
        if (page.Reset == true || offset == 0)
        {
            Results.Items.Clear();
            ClearDetail();
            revision = null;
        }
        channelIndex = Channel.SelectedIndex;
        sortIndex = BrowseSort.SelectedIndex;
        BrowseFilters.Visibility = term == "" ? Visibility.Visible : Visibility.Collapsed;
        query = term;
        if (offset == 0 && page.Results.Any(VisibleHere)) recentSearches.Remember(term);
        SearchHistory.Visibility = term == "" && recentSearches.Terms.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        revision = page.CatalogRevision ?? revision;
        var seen = Results.Items.Cast<CatalogFilm>().Select(x => x.AssetKey).ToHashSet();
        foreach (var film in page.Results)
            if (VisibleHere(film) && seen.Add(film.AssetKey)) Results.Items.Add(film);
        next = term.Length == 0 && !random ? page.Next(cursor) : null;
        More.Content = random ? "换一批" : "加载更多";
        More.Visibility = random || next != null ? Visibility.Visible : Visibility.Collapsed;
        Notice.Text = Results.Items.Count == 0 ? "未找到影片" : $"已显示 {Results.Items.Count} 部，选择影片查看详情。";
    }
    private void LoadCover(object sender, RoutedEventArgs e) => BindCover((Image)sender);
    private void UnloadCover(object sender, RoutedEventArgs e) => ClearCover((Image)sender);
    private void ChangeCover(object sender, DependencyPropertyChangedEventArgs e)
    {
        if (sender is Image { IsLoaded: true } image) BindCover(image);
    }

    private static void ClearCover(Image image)
    {
        if (image.Tag is CancellationTokenSource request) request.Cancel();
        image.Tag = null;
        image.Source = null;
    }

    private async void BindCover(Image image)
    {
        ClearCover(image);
        var source = client;
        var row = image.DataContext;
        var film = row as CatalogFilm ?? (row as ShelfEntry)?.Result;
        if (closed || source == null || film?.Poster == null) return;
        using var request = new CancellationTokenSource();
        image.Tag = request;
        try
        {
            var data = await source.GetPoster(film, request.Token);
            if (data == null || request.IsCancellationRequested) return;
            var cover = await Task.Run(() => DecodeCover(data, 160), request.Token);
            if (!closed && client == source && image.Tag == request && image.DataContext == row)
                image.Source = cover;
        }
        catch (SessionExpired error) { if (!closed && client == source && !busy) Reset(error.Notice ?? "登录已过期，请重新登录。"); }
        catch (Exception) { /* A missing or unreadable thumbnail leaves the placeholder visible. */ }
        finally { if (image.Tag == request) image.Tag = null; }
    }

    private static BitmapImage DecodeCover(byte[] bytes, int width)
    {
        using var stream = new MemoryStream(bytes);
        var bitmap = new BitmapImage();
        bitmap.BeginInit();
        bitmap.CacheOption = BitmapCacheOption.OnLoad;
        bitmap.DecodePixelWidth = width;
        bitmap.StreamSource = stream;
        bitmap.EndInit();
        bitmap.Freeze();
        return bitmap;
    }

    private void ClearDetail()
    {
        ResetControls();
        selectedFilm = null;
        RefreshPermission.Visibility = Visibility.Collapsed;
        MarkBar.Children.Clear();
        MarkBar.Visibility = Visibility.Collapsed;
        DetailScroll.ScrollToTop();
        Options.Visibility = Visibility.Collapsed;
        EpisodeList.ItemsSource = null;
        Poster.Source = null;
        FilmTitle.Text = Info.Text = Credits.Text = Synopsis.Text = Episodes.Text = "";
    }
    private async void Selected(object sender, SelectionChangedEventArgs e)
    {
        if (updatingList || busy || closed) return;
        var film = showingShelf ? (ShelfResults.SelectedItem as ShelfEntry)?.Result : Results.SelectedItem as CatalogFilm;
        if (film == null) return;
        ClearDetail();
        await Run(async () => {
            var detail = showingShelf ? await client!.GetShelfDetail(film) : await client!.GetDetail(film);
            if (closed) return;
            if (detail == null)
            {
                ShowInfo(film);
                Notice.Text = "影片暂不在影视库中，仍可管理片单标记。";
                return;
            }
            await DisplayDetail(detail);
        });
    }

    private async void RefreshAccess(object sender, RoutedEventArgs e)
    {
        if (client is not { CanPlay: false } source || selectedFilm is not { } film) return;
        await Run(async () => {
            if (!await source.RefreshAccess())
            {
                Notice.Text = "尚未获得观看权限。";
                return;
            }
            if (closed || source != client) return;
            SiteHistory.Visibility = source.CanSync ? Visibility.Visible : Visibility.Collapsed;
            Episodes.Text = "";
            await DisplayDetail(film);
        });
    }

    private async Task DisplayDetail(CatalogFilm detail, (int Index, string Line)? resume = null)
    {
        if (client == null) return;
        if (!VisibleHere(detail)) { ClearDetail(); Notice.Text = "当前区域无法查看该影片。"; return; }
        ShowInfo(detail);
        RefreshPermission.Visibility = client.CanPlay ? Visibility.Collapsed : Visibility.Visible;
        string? syncNotice = null;
        if (client.CanPlay)
        {
            var episodes = detail.Variants is { Length: > 0 } ? detail.Variants :
                new[] { new Episode(detail.AssetKey, detail.Name) };
            var source = client;
            syncNotice = resume == null ? await Task.Run(() => source.SyncFilm(detail))
                : "已采用站点进度。";
            if (closed || source != client) return;
            AutoProgress.Visibility = source.CanSync ? Visibility.Visible : Visibility.Collapsed;
            AutoProgress.Content = source.Progress("").AutoEnabled ? "关闭自动同步" : "开启自动同步";
            var preferred = resume ?? await Task.Run(() => PlaybackProgress.Preferred(episodes, key => source.Progress(key), detail));
            if (closed || source != client) return;
            var series = MemberShelf.IsSeries(detail);
            AutomaticNext.IsChecked = false;
            AutomaticNext.Visibility = (series || detail.Metadata?.CatalogSection == "extras") && episodes.Length > 1 ? Visibility.Visible : Visibility.Collapsed;
            PreviousVersion.Content = series ? "上一集" : "前一项";
            NextVersion.Content = series ? "下一集" : "后一项";
            FindVersion.Content = series ? "搜索选集" : "搜索版本";
            FindVersion.Visibility = PreviousVersion.Visibility = NextVersion.Visibility =
                episodes.Length > 1 ? Visibility.Visible : Visibility.Collapsed;
            VersionHeading.Visibility = VersionBar.Visibility =
                client.CanPlay && ShortEpisode.Expand(detail).Length > 1 ? Visibility.Collapsed : Visibility.Visible;
            EpisodeList.ItemsSource = episodes;
            EpisodeList.SelectedIndex = preferred.Index;
            progressLine = preferred.Line;
            CompareProgress.Visibility = client.CanSync ? Visibility.Visible : Visibility.Collapsed;
            Options.Visibility = Visibility.Visible;
        }
        else if (detail.Variants is { Length: > 0 })
            Episodes.Text = "版本与剧集\n" + string.Join("\n\n", detail.Variants.Select(x => x.Details));
        Notice.Text = client.CanPlay ? syncNotice ?? "" : "当前账号仅可浏览。";
        try
        {
            var bytes = await client.GetPoster(detail);
            if (bytes == null || closed) return;
            var bitmap = await Task.Run(() => DecodeCover(bytes, 520));
            if (closed) return;
            Poster.Source = bitmap;
        }
        catch (SessionExpired) { throw; }
        catch { Notice.Text = "海报暂时无法显示。"; }
    }

    private void ShowInfo(CatalogFilm film)
    {
        selectedFilm = film;
        FilmTitle.Text = film.Name;
        Info.Text = film.Info;
        Credits.Text = film.Credits;
        Synopsis.Text = film.Description;
        RenderMarks();
    }

    private void SetShelfMode(bool enabled)
    {
        showingShelf = enabled;
        CatalogList.Visibility = CatalogBar.Visibility = enabled ? Visibility.Collapsed : Visibility.Visible;
        ShelfResults.Visibility = ShelfBar.Visibility = enabled ? Visibility.Visible : Visibility.Collapsed;
        SwitchShelf.Content = enabled ? "返回影视库" : "在线片单";
        Title = enabled ? "WWP 在线片单" : "WWP 在线影视库";
        Results.SelectedIndex = ShelfResults.SelectedIndex = -1;
        ClearDetail();
    }

    private async void ToggleShelf(object sender, RoutedEventArgs e)
    {
        if (showingShelf)
        {
            SetShelfMode(false);
            Notice.Text = $"已显示 {Results.Items.Count} 部，选择影片查看详情。";
            return;
        }
        await Run(async () => {
            await client!.RefreshShelf();
            if (closed) return;
            SetShelfMode(true);
            DisplayShelf();
        });
        if (showingShelf && !closed) ShelfTerm.Focus();
    }

    private async void RefreshShelf(object sender, RoutedEventArgs e) =>
        await Run(async () => {
            await client!.RefreshShelf();
            if (closed) return;
            if (showingShelf) DisplayShelf();
            else Notice.Text = "请选择观看状态，再点已选状态可移除。";
            RenderMarks();
        });

    private void FilterShelf(object sender, RoutedEventArgs e)
    {
        if (showingShelf && !busy) DisplayShelf();
    }

    private void DisplayShelf()
    {
        if (client?.Shelf is not MemberShelf shelf) return;
        WatchMark? filter = ShelfFilter.SelectedIndex switch {
            1 => WatchMark.WantToWatch, 2 => WatchMark.Watching, 3 => WatchMark.Watched, _ => null
        };
        var matches = shelf.Filter(ShelfTerm.Text, filter).Where(x => VisibleHere(x.Result)).ToArray();
        var selected = matches.FirstOrDefault(x => x.AssetKey == selectedFilm?.AssetKey);
        updatingList = true;
        try
        {
            ShelfResults.ItemsSource = matches;
            ShelfResults.SelectedItem = selected;
            if (selected == null) ClearDetail();
        }
        finally { updatingList = false; }
        Notice.Text = !shelf.Entries.Any(x => VisibleHere(x.Result)) ? "片单为空。在影视库选择影片，点击「标记观看状态」即可添加。" :
            matches.Length == 0 ? "没有匹配的影片。" : $"在线片单    /    {matches.Length} 部";
    }

    private void RenderMarks()
    {
        MarkBar.Children.Clear();
        if (selectedFilm == null || client?.CanUseShelf != true) return;
        MarkBar.Visibility = Visibility.Visible;
        if (client.Shelf == null)
        {
            var load = new Button { Content = "标记观看状态" };
            load.Click += RefreshShelf;
            MarkBar.Children.Add(load);
            return;
        }
        var current = client.Shelf.MarkFor(selectedFilm);
        foreach (var mark in Enum.GetValues<WatchMark>())
        {
            if (mark == WatchMark.Watching && current != mark && !MemberShelf.IsSeries(selectedFilm)) continue;
            var button = new Button { Content = mark.Label(), ToolTip = "标记为" + mark.Label() };
            if (current == mark)
            {
                button.Content = "✓ " + mark.Label();
                button.Background = (Brush)FindResource("Mint");
                button.Foreground = Brushes.Black;
                button.ToolTip = "从在线片单移除";
            }
            button.Click += async (_, _) => await ChangeMark(mark);
            MarkBar.Children.Add(button);
        }
    }

    private Task ChangeMark(WatchMark mark) => Run(async () =>
    {
        if (selectedFilm == null || client == null) return;
        var removing = client.Shelf?.MarkFor(selectedFilm) == mark;
        try
        {
            var applied = await client.TryMark(selectedFilm, mark);
            if (closed) return;
            if (showingShelf) DisplayShelf();
            Notice.Text = !applied ? "片单已在其他设备更新，请核对后重新选择。" :
                removing ? "已从在线片单移除。" : "已标记为" + mark.Label() + "。";
        }
        catch (SessionExpired) { throw; }
        catch (Exception)
        {
            Notice.Text = "无法确认修改结果，请刷新片单后核对。";
            if (showingShelf) { ShelfResults.ItemsSource = null; ClearDetail(); }
        }
        finally { if (!closed) RenderMarks(); }
    });

    private void SearchVersions(object sender, RoutedEventArgs e)
    {
        if (busy || EpisodeList.ItemsSource is not Episode[] episodes) return;
        var picker = new VersionPicker(episodes, EpisodeList.SelectedIndex) { Owner = this };
        if (picker.ShowDialog() == true && !closed && !busy && EpisodeList.ItemsSource == episodes)
            EpisodeList.SelectedIndex = picker.SelectedIndex;
    }

    private int Neighbor(bool forward) => selectedFilm != null && EpisodeList.ItemsSource is Episode[] items
        ? PlaybackProgress.Neighbor(selectedFilm, items, EpisodeList.SelectedIndex, forward) : -1;

    private void StepVersion(object sender, RoutedEventArgs e)
    {
        if (busy || EpisodeList.SelectedIndex < 0) return;
        var index = Neighbor(sender == NextVersion);
        if (index >= 0 && index < EpisodeList.Items.Count) EpisodeList.SelectedIndex = index;
    }

    private void VersionChanged(object sender, SelectionChangedEventArgs e)
    {
        ResetControls();
        var index = EpisodeList.SelectedIndex;
        int count = EpisodeList.Items.Count;
        PreviousVersion.IsEnabled = Neighbor(false) >= 0;
        NextVersion.IsEnabled = Neighbor(true) >= 0;
        ShowPosition();
        EpisodeHeading.Text = count > 1 && index >= 0 ? $"版本与剧集  ·  {index + 1} / {count}" : "版本与剧集";
    }

    private void ShowPosition()
    {
        EpisodePosition.Visibility = Visibility.Collapsed;
        if (client == null || EpisodeList.SelectedItem is not Episode episode) return;
        var progress = client.Progress(episode.AssetKey);
        if (client.CanPlay) RenderStart(episode);
        if (progress.Seconds <= 0 || progress.WriteFailed) return;
        var title = selectedFilm?.Metadata?.CatalogSection == "extras" ? episode.ShortLabel(progress.Seconds) : null;
        Watched.Text = (title == null ? "" : "上次看到 · " + title + "\n") + "已看 " + ResumeEntry.Clock(progress.Seconds);
        if (progress.CanUpload)
        {
            Watched.Text += " / " + ResumeEntry.Clock(progress.Duration);
            Fraction.Value = progress.Seconds / progress.Duration;
        }
        Fraction.Visibility = progress.CanUpload ? Visibility.Visible : Visibility.Collapsed;
        EpisodePosition.Visibility = Visibility.Visible;
    }

    private void ResetControls()
    {
        if (ReviewNext != null)
        {
            ReviewNext.Visibility = Visibility.Collapsed;
            ReviewNext.Tag = null;
        }
        if (Confirm == null) return;
        Confirm.Visibility = Visibility.Collapsed;
        ShortBar.Visibility = Visibility.Collapsed;
        if (ChapterStart != null)
        {
            ChapterStart.Visibility = Visibility.Collapsed;
            ChapterStart.Items.Clear();
        }
        if (Restart != null) Restart.Visibility = Visibility.Collapsed;
    }

    private async void ClearEpisode(object sender, RoutedEventArgs e)
    {
        if (busy || client is not { } source || selectedFilm is not { } film ||
            EpisodeList.SelectedItem is not Episode episode) return;
        var local = source.Progress(episode.AssetKey);
        if (local.Stamp is not { } stamp || local.WriteFailed) return;
        var synced = source.Progress("").AutoEnabled;
        var scope = synced ? "将从本机和当前站点清除，其他设备同步后也会移除。" : "只清除本机的这条进度。";
        var title = string.Join(" · ", new[] { film.Name, episode.Label, ResumeEntry.Clock(local.Seconds) }.Distinct());
        if (MessageBox.Show(this, title + "\n" + scope, "清除观看进度？", MessageBoxButton.OKCancel,
            MessageBoxImage.Question, MessageBoxResult.Cancel) != MessageBoxResult.OK || client != source ||
            !ReferenceEquals(EpisodeList.SelectedItem, episode)) return;
        await Run(async () => {
            await source.ClearEpisode(episode.AssetKey, stamp, synced);
            if (closed || source != client) return;
            ShowPosition();
            Notice.Text = "已清除本集进度。";
        });
    }

    private async void ToggleAuto(object sender, RoutedEventArgs e)
    {
        if (client?.CanSync != true || selectedFilm == null || busy) return;
        var setting = client.Progress("");
        var enable = !setting.AutoEnabled;
        if (enable && MessageBox.Show(this,
            "当前站点和账号下，打开影片或退出播放时同步该作品的片名、剧集、片源标识和进度。播完会同步清除，站点保留最近 50 条。",
            "开启自动同步？", MessageBoxButton.OKCancel, MessageBoxImage.Question) != MessageBoxResult.OK) return;
        await Run(async () => {
            if (!enable)
            {
                setting.EnableAuto(false);
                AutoProgress.Content = "开启自动同步";
                Notice.Text = "已关闭自动同步。";
                return;
            }
            var film = selectedFilm;
            var source = client;
            var notice = await Task.Run(() => source.SyncFilm(film, enable: true));
            if (closed) return;
            AutoProgress.Content = source.Progress("").AutoEnabled ? "关闭自动同步" : "开启自动同步";
            var episodes = (Episode[])EpisodeList.ItemsSource;
            var preferred = PlaybackProgress.Preferred(episodes, key => source.Progress(key), film);
            EpisodeList.SelectedIndex = preferred.Index;
            progressLine = preferred.Line;
            ShowPosition();
            Notice.Text = notice ?? "已开启自动同步。";
        });
    }

    private async void CompareEpisode(object sender, RoutedEventArgs e)
    {
        if (client == null || selectedFilm == null || EpisodeList.SelectedItem is not Episode episode) return;
        await Run(async () =>
        {
            var snapshot = await client.ReadProgress();
            if (closed) return;
            var remote = snapshot.Entries.FirstOrDefault(x => x.Id == episode.AssetKey);
            var local = client.Progress(episode.AssetKey);
            if (local.WriteFailed) throw new PlaybackError("无法读取本机进度。");
            static string Format(double seconds, string line) => seconds <= 0 ? "暂无记录" :
                ResumeEntry.Clock(seconds);
            var comparison = episode.Label + "\n本机  " + Format(local.Seconds, local.Line)
                + "\n站点  " + (remote == null ? "暂无记录" : Format(remote.Seconds, remote.Line));
            if (remote != null && remote.Seconds == local.Seconds && remote.Duration == local.Duration && local.CanUpload)
            {
                local.Matched();
                Notice.Text = "本集进度一致。";
                return;
            }
            if (remote == null && local.Seconds == 0)
            {
                local.Matched();
                Notice.Text = "本机和站点都没有本集记录。";
                return;
            }
            var dialog = new Window { Owner = this, Title = "比较本集进度", Width = 390,
                SizeToContent = SizeToContent.Height, WindowStartupLocation = WindowStartupLocation.CenterOwner,
                Background = Background, Foreground = Foreground, ResizeMode = ResizeMode.NoResize };
            var panel = new StackPanel { Margin = new Thickness(22) };
            dialog.Content = panel;
            panel.Children.Add(new TextBlock { Text = comparison, TextWrapping = TextWrapping.Wrap });
            bool upload = false;
            void Option(string label, bool send)
            {
                var button = new Button { Content = label, Margin = new Thickness(0, 12, 0, 0) };
                button.Click += (_, _) => { upload = send; dialog.DialogResult = true; };
                panel.Children.Add(button);
            }
            Option(remote == null ? "清除本机进度" : "用站点进度覆盖本机", false);
            if (local.Seconds == 0) Option("清除站点进度", true);
            else if (!local.CanUpload) panel.Children.Add(new TextBlock { Text = "旧记录缺少时长，请播放后再上传。" });
            if (local.CanUpload)
            {
                panel.Children.Add(new TextBlock { Text = "上传包含片名、剧集、片源标识与进度。站点保留最近 50 条。",
                    TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 10, 0, 0) });
                Option("上传本机进度至站点", true);
            }
            panel.Children.Add(new Button { Content = "取消", IsCancel = true, Margin = new Thickness(0, 12, 0, 0) });
            if (dialog.ShowDialog() != true) { Notice.Text = "进度未修改。"; return; }
            if (upload)
            {
                await client.PublishProgress(snapshot, selectedFilm, episode, local);
                Notice.Text = local.Seconds == 0 ? "已清除站点进度。" : "已上传本集进度。";
            }
            else
            {
                local.Adopt(remote);
                ShowPosition();
                progressLine = local.Line;
                Notice.Text = remote == null ? "已清除本机进度。" : "已采用站点进度。";
            }
        });
    }

    private MediaChapter? SelectedChapter => (ChapterStart.SelectedItem as ComboBoxItem)?.Tag as MediaChapter;

    private void ChangeChapter(object sender, SelectionChangedEventArgs e)
    {
        if (ChapterStart.SelectedIndex < 0) return;
        var action = SelectedChapter is MediaChapter chapter
            ? "播放 · " + chapter.Display
            : (string)((ComboBoxItem)ChapterStart.Items[0]).Tag;
        Confirm.Content = action;
    }

    private void PlayNext(object sender, RoutedEventArgs e)
    {
        if (busy || closed || client?.CanPlay != true || ReviewNext.Tag is not EpisodePick next ||
            EpisodeList.SelectedItem is not Episode current || next.SameVideo(current) ||
            !EpisodeList.Items.Contains(next.Video)) return;
        EpisodeList.SelectedItem = next.Video;
        if (ReferenceEquals(EpisodeList.SelectedItem, next.Video)) PlayOnline((object?)next.Part ?? Confirm, e);
    }

    private void RenderStart(Episode episode)
    {
        if (client == null) return;
        ChapterStart.Items.Clear();
        Restart.Visibility = Visibility.Collapsed;
        ChapterStart.Visibility = Visibility.Collapsed;
        var progress = client.Progress(episode.AssetKey);
        var seconds = progress.Seconds;
        var action = seconds > 0 ? "继续观看 · " + ResumeEntry.Clock(seconds) : "立即播放";
        Confirm.Content = action;
        var shorts = ShortEpisode.Expand(selectedFilm);
        ShortBar.Visibility = shorts.Length > 1 ? Visibility.Visible : Visibility.Collapsed;
        if (shorts.Length > 1 && selectedFilm?.Variants is { } videos)
        {
            foreach (var button in new[] { PreviousShort, NextShort })
            {
                var target = ShortEpisode.Adjacent(shorts, videos, episode, seconds, button == NextShort)?.Part;
                button.Tag = target;
                button.IsEnabled = target != null;
                button.ToolTip = target?.Label;
            }
        }
        ShortEpisodes.Content = $"全部剧集 · {shorts.Length} 集";
        var options = episode.StartOptions(progress.Duration);
        if (options.Length > 0)
        {
            ChapterStart.Items.Add(new ComboBoxItem { Content = seconds > 0 ? action : "从头播放 · 可选择章节", Tag = action });
            foreach (var chapter in options)
                ChapterStart.Items.Add(new ComboBoxItem { Content = chapter.Display, Tag = chapter });
            ChapterStart.SelectedIndex = 0;
            ChapterStart.Visibility = Visibility.Visible;
        }
        Confirm.Visibility = Visibility.Visible;
        if (seconds > 0)
        {
            Restart.Tag = selectedFilm?.Variants is { } parts ? ShortEpisode.Current(shorts, parts, episode, seconds) : null;
            Restart.Content = Restart.Tag == null ? "从头播放" : "重播本集";
            Restart.Visibility = Visibility.Visible;
        }
    }

    private void CancelRequest(object sender, RoutedEventArgs e)
    {
        pending?.Cancel();
        CancelPlay.IsEnabled = false;
        Notice.Text = "正在取消…";
    }

    private void StepShort(object sender, RoutedEventArgs e)
    {
        if (busy || closed || client?.CanPlay != true || sender is not Button { Tag: ShortEpisode target }) return;
        EpisodeList.SelectedIndex = target.VideoIndex;
        PlayOnline(target, e);
    }

    private void PickShort(object sender, RoutedEventArgs e)
    {
        if (busy || closed || client?.CanPlay != true || selectedFilm is not { } film) return;
        var shorts = ShortEpisode.Expand(film);
        var picker = new VersionPicker([], -1, shorts: shorts) { Owner = this };
        if (picker.ShowDialog() != true || closed || busy || !ReferenceEquals(film, selectedFilm)) return;
        var target = shorts[picker.SelectedIndex];
        EpisodeList.SelectedIndex = target.VideoIndex;
        PlayOnline(target, e);
    }

    private async void PlayOnline(object sender, RoutedEventArgs e)
    {
        if (client == null || !client.CanPlay || busy || EpisodeList.SelectedItem is not Episode episode) return;
        EpisodePick? picked = null;
        var manualNext = false;
        if (sender == Restart && Restart.Tag is ShortEpisode replay) sender = replay;
        var chapter = sender is ShortEpisode shortEpisode ? new MediaChapter(shortEpisode.Label, shortEpisode.Start)
            : sender == Restart ? null : SelectedChapter;
        ResetControls();
        using var cancel = new CancellationTokenSource();
        pending = cancel;
        CancelPlay.IsEnabled = true;
        CancelPlay.Visibility = Visibility.Visible;
        await Run(async () =>
        {
            var source = client;
            var film = selectedFilm;
            var shorts = ShortEpisode.Expand(film);
            var following = EpisodePick.Following(film, episode, shorts);
            EpisodePick? next = null;
            Notice.Text = "正在获取影片地址…";
            var progress = source.Progress(episode.AssetKey);
            progress.Line = progressLine;
            var restart = sender == Restart;
            double? resumeAt = null;
            var previous = progress.Stamp;
            var elapsed = System.Diagnostics.Stopwatch.StartNew();
            var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
            timer.Tick += (_, _) =>
            {
                if (!closed && client == source && elapsed.Elapsed.TotalSeconds >= 5)
                    Notice.Text = $"正在等待站点响应，已等 {(int)elapsed.Elapsed.TotalSeconds} 秒";
            };
            timer.Start();
            try
            {
                await source.PlayWithRetry(episode.AssetKey, uri =>
                {
                    timer.Stop();
                    CancelPlay.Visibility = Visibility.Collapsed;
                    var start = resumeAt is double time ? new MediaChapter("", time) : chapter;
                    var player = new Cinema(uri, episode, progress, restart && resumeAt == null, start) { Owner = this, IsShortDrama = film?.Metadata?.CatalogSection == "extras" };
                    if (following != null)
                    {
                        player.StreamAutoplay.SetBinding(CheckBox.IsCheckedProperty,
                            new System.Windows.Data.Binding(nameof(CheckBox.IsChecked))
                            {
                                Source = AutomaticNext,
                                Mode = System.Windows.Data.BindingMode.TwoWay
                            });
                        player.StreamNext.Visibility = player.StreamAutoplay.Visibility = Visibility.Visible;
                    }
                    if (film?.Variants is { } parts && (shorts.Length > 1 || (parts.Length > 1 && MemberShelf.IsSeries(film))))
                    {
                        if (shorts.Length > 0)
                        {
                            player.NextShort = seconds => ShortEpisode.Adjacent(shorts, parts, episode, seconds, true);
                            player.StreamNext.Visibility = Visibility.Collapsed;
                        }
                        player.StreamPicker.Visibility = Visibility.Visible;
                        player.ChooseEpisode = () =>
                        {
                            if (shorts.Length > 1)
                            {
                                var selector = new VersionPicker([], -1, shorts: shorts) { Owner = player };
                                return selector.ShowDialog() == true ? shorts[selector.SelectedIndex].Pick(parts) : null;
                            }
                            var positions = parts.Select(part => source.Progress(part.AssetKey).Seconds).ToArray();
                            var picker = new VersionPicker(parts, Array.IndexOf(parts, episode), positions) { Owner = player };
                            return picker.ShowDialog() == true ? new EpisodePick(parts[picker.SelectedIndex]) : null;
                        };
                    }
                    player.ShowDialog();
                    resumeAt = player.RetryPosition ?? resumeAt;
                    if (progress.WriteFailed) throw new PlaybackError("无法保存本机进度。");
                    if (player.PlaybackMessage != null)
                        return Task.FromResult<PlaybackError?>(new PlaybackError(player.PlaybackMessage, true));
                    Notice.Text = player.Completed ? "已看完。" : "已退出播放。";
                    picked = player.PickedEpisode;
                    manualNext = player.NextRequested;
                    if (manualNext || player.Completed) next = following;
                    return Task.FromResult<PlaybackError?>(null);
                }, error =>
                {
                    timer.Stop();
                    if (closed || client != source || !source.CanPlay) return false;
                    var seconds = resumeAt ?? (restart ? 0 : chapter?.Start ?? progress.Seconds);
                    var prompt = seconds > 0 ? $"从 {ResumeEntry.Clock(seconds)} 重试播放？" : "重试播放？";
                    if (MessageBox.Show(this, error.Message + "\n" + prompt, episode.Label,
                        MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes) return false;
                    elapsed.Restart();
                    timer.Start();
                    Notice.Text = "正在重新获取影片地址…";
                    CancelPlay.Visibility = Visibility.Visible;
                    return true;
                }, cancel.Token, remaining =>
                {
                    timer.Stop();
                    if (closed || client != source) return;
                    CancelPlay.Visibility = Visibility.Visible;
                    Notice.Text = $"站点暂时限制播放请求，{remaining} 秒后可重试。";
                });
            }
            catch (Exception error) when (error is PlaybackError or OperationCanceledException)
            {
                timer.Stop();
                CancelPlay.Visibility = Visibility.Collapsed;
                if (!closed && source == client && film != null && !progress.WriteFailed && progress.Stamp != previous)
                    await Task.Run(() => source.SyncFilm(film));
                throw;
            }
            finally { timer.Stop(); }
            if (!closed && film != null && source == client)
            {
                var notice = await Task.Run(() => source.SyncFilm(film));
                if (notice != null) Notice.Text = notice;
                if (next != null && !closed && source == client && film == selectedFilm &&
                    ReferenceEquals(EpisodeList.SelectedItem, episode))
                {
                    ReviewNext.Tag = next;
                    var resume = next.Part == null ? source.Progress(next.Video.AssetKey).Seconds : 0;
                    ReviewNext.Content = $"播放下一集 · {next.Part?.Label ?? next.Video.Label}" +
                        (resume > 0 ? " · " + ResumeEntry.Clock(resume) : "");
                    ReviewNext.Visibility = Visibility.Visible;
                    ReviewNext.BringIntoView();
                }
            }
        });
        if (!closed) ShowPosition();
        CancelPlay.Visibility = Visibility.Collapsed;
        pending = null;
        if (picked != null && !closed && IsActive && !cancel.IsCancellationRequested &&
            client?.CanPlay == true && ReferenceEquals(EpisodeList.SelectedItem, episode) &&
            EpisodeList.Items.Contains(picked.Video))
        {
            EpisodeList.SelectedItem = picked.Video;
            if (ReferenceEquals(EpisodeList.SelectedItem, picked.Video)) PlayOnline((object?)picked.Part ?? Confirm, e);
        }
        else if (!closed && IsActive && !cancel.IsCancellationRequested &&
            (manualNext || AutomaticNext.IsChecked == true) && ReviewNext.Tag is EpisodePick)
            PlayNext(ReviewNext, e);
    }

}
