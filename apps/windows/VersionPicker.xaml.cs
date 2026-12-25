using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace WWP;

public partial class VersionPicker : Window
{
    private readonly Episode[] versions;
    private readonly int current;
    private readonly ShortEpisode[]? shorts;
    internal int SelectedIndex => Matches.SelectedItem is VersionMatch row ? row.Index : -1;

    private readonly double[]? positions;
    internal VersionPicker(Episode[] versions, int current, double[]? positions = null, ShortEpisode[]? shorts = null)
    {
        this.shorts = shorts;
        this.versions = versions;
        this.current = current;
        this.positions = positions;
        InitializeComponent();
        if (shorts != null)
        {
            Title = "全部剧集";
            SearchHint.Text = "输入集号或标题";
            Choose.Content = "播放";
        }
        if (current >= 0 && current < versions.Length) Locate.Content = $"定位当前 #{current + 1}";
        else Locate.Visibility = Visibility.Collapsed;
        Refresh();
        Loaded += (_, _) => Query.Focus();
    }

    private void LocateCurrent(object sender, RoutedEventArgs e)
    {
        if (Query.Text.Length == 0) Refresh();
        else Query.Clear();
        Matches.Focus();
    }

    private void Filter(object sender, TextChangedEventArgs e)
    {
        if (Matches != null) Refresh();
    }

    private void Refresh()
    {
        var rows = shorts == null ? VersionMatch.Search(versions, Query.Text) : ShortEpisode.Search(shorts, Query.Text);
        if (positions != null)
            rows = rows.Select(row => positions[row.Index] > 0
                ? row with { Details = row.Details + "\n已看 " + ResumeEntry.Clock(positions[row.Index]) }
                : row).ToArray();
        Summary.Text = rows.Length == 0 ? "没有匹配的版本或剧集" : $"{rows.Length} / {shorts?.Length ?? versions.Length} 项";
        Matches.ItemsSource = rows;
        Matches.SelectedItem = rows.FirstOrDefault(row => row.Index == current) ?? rows.FirstOrDefault();
        Choose.IsEnabled = SelectedIndex >= 0;
        if (Matches.SelectedItem != null) Matches.ScrollIntoView(Matches.SelectedItem);
    }

    private void Selected(object sender, SelectionChangedEventArgs e) => Choose.IsEnabled = SelectedIndex >= 0;
    private void Accept(object sender, RoutedEventArgs e)
    {
        if (SelectedIndex >= 0) DialogResult = true;
    }

    private void DoubleClickRow(object sender, MouseButtonEventArgs e)
    {
        if (e.ChangedButton == MouseButton.Left && sender is ListBoxItem { IsSelected: true }) Accept(sender, e);
    }
}
