using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace WWP;

public partial class CatalogWindow
{
    private async void OpenSiteHistory(object sender, RoutedEventArgs e)
    {
        if (client is not { CanSync: true } source) return;
        await Run(async () =>
        {
            var snapshot = await source.ReadProgress();
            if (closed || source != client) return;
            if (snapshot.Entries.Length == 0)
            {
                Notice.Text = "当前账号在此站点没有未看完的影片。";
                return;
            }
            var visible = new List<ResumeEntry>();
            var allowed = new Dictionary<string, bool>();
            foreach (var item in snapshot.Entries)
            {
                if (!allowed.TryGetValue(item.AssetKey, out bool show))
                {
                    var detail = await source.GetShelfDetail(new CatalogFilm(item.AssetKey, item.Name, item.PublicId));
                    if (closed || source != client) return;
                    allowed[item.AssetKey] = show = detail?.Metadata != null && detail.AssetKey == item.AssetKey && VisibleHere(detail);
                }
                if (show) visible.Add(item);
            }
            var entry = PickResume(visible.ToArray());
            if (entry == null) { Notice.Text = ""; return; }
            var local = source.Progress(entry.Id);
            if (local.WriteFailed) throw new PlaybackError("无法读取本机进度。");
            var here = local.Seconds > 0 ? ResumeEntry.Clock(local.Seconds) : "暂无记录";
            if (MessageBox.Show(this, $"{entry.Title}\n{entry.Summary}\n\n本机  {here}\n仅更新本机这一集。",
                "采用站点进度？", MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel) != MessageBoxResult.OK)
            {
                Notice.Text = "进度未修改。";
                return;
            }
            ResetControls();
            var (film, index) = await source.ResolveResume(entry);
            if (closed || source != client) return;
            if (!VisibleHere(film)) return;
            local.Adopt(entry);
            SetShelfMode(false);
            await DisplayDetail(film, (index, entry.Line));
        });
    }

    private ResumeEntry? PickResume(ResumeEntry[] entries)
    {
        var dialog = new Window { Owner = this, Title = "站点续播", Width = 460, Height = 500, MinWidth = 320,
            MinHeight = 260, Background = Background, Foreground = Foreground, FontSize = 15,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false };
        var panel = new DockPanel { Margin = new Thickness(16) };
        var close = new Button { Content = "关闭", IsCancel = true, HorizontalAlignment = HorizontalAlignment.Right };
        DockPanel.SetDock(close, Dock.Bottom);
        panel.Children.Add(close);
        var list = new StackPanel();
        ResumeEntry? selected = null;
        var heading = new TextBlock { Margin = new Thickness(4, 4, 4, 8) };
        var query = new TextBox();
        System.Windows.Automation.AutomationProperties.SetName(query, "搜索续播记录");
        var scroll = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        panel.Children.Add(query);
        panel.Children.Add(heading);
        panel.Children.Add(scroll);
        void Refresh()
        {
            var matches = ResumeEntry.MatchingIndices(entries, query.Text);
            heading.Text = matches.Length == 0 ? "没有匹配的续播记录" :
                $"片名、集名或 #序号    {matches.Length} / {entries.Length}";
            list.Children.Clear();
            scroll.ScrollToTop();
            foreach (var index in matches)
            {
                var entry = entries[index];
                var row = new StackPanel();
                row.Children.Add(new TextBlock { Text = $"#{index + 1}  {entry.Title}", TextWrapping = TextWrapping.Wrap, FontWeight = FontWeights.Bold });
                row.Children.Add(new TextBlock { Text = entry.Summary, Margin = new Thickness(0, 5, 0, 8) });
                row.Children.Add(new ProgressBar { Maximum = entry.Duration, Value = entry.Seconds, Height = 4,
                    Foreground = (Brush)FindResource("Mint") });
                var button = new Button { Content = row };
                button.Click += (_, _) => { selected = entry; dialog.DialogResult = true; };
                list.Children.Add(button);
            }
        }
        query.TextChanged += (_, _) => Refresh();
        dialog.Loaded += (_, _) => query.Focus();
        Refresh();
        dialog.Content = panel;
        return dialog.ShowDialog() == true ? selected : null;
    }
}
