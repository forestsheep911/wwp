using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace WWP;

public partial class CatalogWindow
{
    private bool retained, opened;
    private CatalogClient.LoginWait? loginWait;
    private readonly System.Windows.Threading.DispatcherTimer loginTimer = new() { Interval = TimeSpan.FromSeconds(1) };

    private void ApplyLoginWait(Exception error)
    {
        if (closed || error is not CatalogClient.LoginWait wait || wait.SecondsLeft == 0) return;
        loginWait = wait;
        loginTimer.Tick -= UpdateLoginWait;
        loginTimer.Tick += UpdateLoginWait;
        loginTimer.Start();
        UpdateLoginWait(null, EventArgs.Empty);
    }

    private void UpdateLoginWait(object? sender, EventArgs e)
    {
        var seconds = loginWait?.SecondsLeft ?? 0;
        LoginButton.IsEnabled = RetryRestore.IsEnabled = seconds == 0;
        LoginCountdown.Visibility = seconds == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (seconds > 0) LoginCountdown.Text = $"{seconds} 秒后可重试登录";
        else
        {
            loginTimer.Stop();
            loginWait = null;
        }
    }

    private string area = "";
    private bool VisibleHere(CatalogFilm film) =>
        client?.VisibleIn(film, area) == true;

    private void RemoveRestrictedRows()
    {
        if (client == null || closed) return;
        foreach (var film in Results.Items.Cast<CatalogFilm>().Where(x => !VisibleHere(x)).ToArray())
            Results.Items.Remove(film);
        if (showingShelf && ShelfResults.ItemsSource is ShelfEntry[] rows && rows.Any(x => !VisibleHere(x.Result)))
            ShelfResults.ItemsSource = rows.Where(x => VisibleHere(x.Result)).ToArray();
        if (selectedFilm != null && !VisibleHere(selectedFilm)) ClearDetail();
    }

    private void ForgetSaved(object sender, RoutedEventArgs e)
    {
        if (!AccountStorage.Forget()) { Notice.Text = "无法清除本机登录。"; return; }
        RetryRestore.Visibility = ForgetRestore.Visibility = Visibility.Collapsed;
        KeepLogin.IsChecked = false;
        Notice.Text = "本机登录已清除。";
    }

    private void SaveSession()
    {
        RetryRestore.Visibility = ForgetRestore.Visibility = Visibility.Collapsed;
        retained = false;
        if (KeepLogin.IsChecked == true && client?.ExportLogin() is { } login)
        {
            try { AccountStorage.Write(AccountStorage.Login, login); retained = true; return; }
            catch (Exception) { }
        }
        if (!AccountStorage.Forget() || KeepLogin.IsChecked == true)
            MessageBox.Show(this, "无法保存登录状态，请在关闭窗口前退出登录。", "WWP");
    }

    private async void RestoreWindow(object sender, RoutedEventArgs e)
    {
        if (busy || closed || loginWait != null) return;
        if (!opened)
        {
            opened = true;
            Application.Current.Deactivated += LockOnLeave;
            if (!AccountStorage.Exists(AccountStorage.Login)) return;
        }
        await Run(async () => {
            string name;
            try
            {
                var login = AccountStorage.Read<CatalogClient.StoredLogin>(AccountStorage.Login);
                // Never send a saved session to a different origin.
                if (login.Origin != Origin || login.Passcode)
                {
                    Notice.Text = "请重新登录影库。";
                    ForgetRestore.Visibility = Visibility.Visible;
                    return;
                }
                client = new CatalogClient(Origin);
                name = await AwaitLogin(token => client.RestoreLogin(login, token), restoring: true);
                if (closed) return;
                KeepLogin.IsChecked = true;
                Email.Clear();
                Secret.Clear();
                SaveSession();
            }
            catch (SessionExpired error)
            {
                AccountStorage.Forget();
                RetryRestore.Visibility = ForgetRestore.Visibility = Visibility.Collapsed;
                Reset(error.Notice ?? "登录已过期，请重新登录。", true);
                return;
            }
            catch (Exception error)
            {
                client?.Dispose();
                client = null;
                Notice.Text = error is LoginCancelled ? "已取消恢复，可稍后重试。" :
                    "未能恢复登录。" + CatalogClient.LoginFailure(error);
                ApplyLoginWait(error);
                RetryRestore.Visibility = ForgetRestore.Visibility = Visibility.Visible;
                return;
            }
            ShowCatalog(name);
            await Load("", 0);
        });
    }

    private void ShowCatalog(string name)
    {
        Viewer.Text = viewerName = name;
        if (client!.CanBrowseExtras && !Channel.Items.Contains(extrasChannel)) Channel.Items.Insert(1, extrasChannel);
        Zone.Visibility = client.Areas.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        Zone.Content = "专区";
        SiteHistory.Visibility = client.CanSync ? Visibility.Visible : Visibility.Collapsed;
        SwitchShelf.Visibility = client.CanUseShelf ? Visibility.Visible : Visibility.Collapsed;
        Access.Visibility = Visibility.Collapsed;
        Browse.Visibility = Visibility.Visible;
    }

    private void LockOnLeave(object? sender, EventArgs e)
    {
        if (area.Length == 0 || closed) return;
        // Discard private windows and pending requests when the application loses focus.
        Opacity = 0;
        pending?.Cancel();
        Dispatcher.BeginInvoke(new Action(() => { if (!closed) Close(); }));
    }

    private async void SwitchZone(object sender, RoutedEventArgs e)
    {
        if (busy || closed || client is not { AccountKey: { } owner } source) return;
        string target = "";
        if (area.Length == 0)
        {
            var gate = new ParentWindow(source, owner, Origin) { Owner = this };
            if (gate.ShowDialog() != true || closed || !ReferenceEquals(client, source)) return;
            target = gate.Selection;
            if (!source.Areas.Contains(target)) return;
        }
        await Run(async () => {
            area = target;
            SetShelfMode(false);
            ShelfTerm.Clear();
            ShelfResults.ItemsSource = null;
            ShelfFilter.SelectedIndex = 0;
            Term.Clear();
            ClearSearchHistory();
            query = "";
            savedBrowse = null;
            revision = null;
            next = null;
            More.Visibility = Visibility.Collapsed;
            Results.Items.Clear();
            ClearDetail();
            Zone.Content = area.Length == 0 ? "专区" : "退出专区";
            Viewer.Text = area.Length == 0 ? viewerName : area;
            Channel.SelectedIndex = 0;
            if (area.Length > 0 && source.CanBrowseExtras) Channel.SelectedItem = extrasChannel;
            Channel.IsEnabled = area.Length == 0;
            BrowseSort.SelectedIndex = area.Length == 0 ? 0 : 1;
            channelIndex = Channel.SelectedIndex;
            sortIndex = BrowseSort.SelectedIndex;
            BrowseFilters.Visibility = Visibility.Visible;
            await Load("", 0);
        });
    }
    private string viewerName = "";
}
