using System.Windows;
using System.Windows.Controls;

namespace WWP;

public partial class Cinema
{
    private LocalQueue? queue;
    private string libraryTitle = "";
    private MediaElement Video = null!;

    // WPF can deliver decoder events after a source switch. Each item owns its event source.
    private void CreateVideo()
    {
        Video = new MediaElement { LoadedBehavior = MediaState.Manual, UnloadedBehavior = MediaState.Close };
        Video.MediaOpened += Opened;
        Video.MediaEnded += Ended;
        Video.MediaFailed += Failed;
        Video.MouseLeftButtonUp += PauseOrPlay;
        VideoHost.Children.Add(Video);
    }

    private void ReleaseVideo()
    {
        if (Video.Parent != VideoHost) return;
        TimePanel.Visibility = Visibility.Collapsed;
        TimeButton.IsEnabled = false;
        ResetBookmarks();
        Video.MediaOpened -= Opened;
        Video.MediaEnded -= Ended;
        Video.MediaFailed -= Failed;
        Video.MouseLeftButtonUp -= PauseOrPlay;
        Video.Close();
        Video.Source = null;
        VideoHost.Children.Remove(Video);
    }

    private void Start(object sender, RoutedEventArgs e) => StartLocal();

    private void StartAtBookmark(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: int second } && current != null && state.Marks(current).Contains(second))
            StartLocal(second);
    }

    private void StartLocal(int? bookmark = null, bool fromBeginning = false)
    {
        if (current == null || online != null || importing != null || Screen.IsVisible) return;
        libraryTitle = Title;
        queue = new LocalQueue(Titles.Items.Cast<Film>(), current, bookmark, fromBeginning);
        Library.Visibility = Visibility.Collapsed;
        Screen.Visibility = Visibility.Visible;
        QueueControls.Visibility = QueueHint.Visibility = queue.Items.Count > 1 ? Visibility.Visible : Visibility.Collapsed;
        BookmarkHint.Visibility = BookmarkButton.Visibility = Visibility.Visible;
        QueueList.ItemsSource = queue.Items;
        Automatic.IsChecked = false;
        speed.Step(0);
        PlayLocal();
    }

    private void PlayLocal()
    {
        if (queue == null) return;
        current = queue.Current;
        Title = current.Name + " · " + libraryTitle;
        QueuePanel.Visibility = LocalError.Visibility = ShortcutGuide.Visibility = Visibility.Collapsed;
        QueueList.SelectedIndex = queue.Index;
        PreviousMovie.IsEnabled = queue.HasPrevious;
        NextMovie.IsEnabled = queue.HasNext;
        PreviousMovie.Opacity = queue.HasPrevious ? 1 : .4;
        NextMovie.Opacity = queue.HasNext ? 1 : .4;
        PreviousMovie.ToolTip = queue.HasPrevious ? $"上一部 · P    {queue.Items[queue.Index - 1].Name}" : "已是第一部";
        NextMovie.ToolTip = queue.HasNext ? $"下一部 · N    {queue.Items[queue.Index + 1].Name}" : "已是最后一部";
        UpdateQueueLabel();
        ResetBookmarks();
        Elapsed.Text = "正在载入";
        Seek.Value = 0;
        Pause.Content = "暂停";
        CreateVideo();
        ApplyVolume(sound);
        Video.Source = new Uri(current.File);
        playing = true;
        Video.Play();
    }

    private void StopLocal(bool ended)
    {
        ResetCaptions();
        timer.Stop();
        var finishedFilm = opened ? current : null;
        if (finishedFilm != null)
            LocalQueue.SavePosition(state, finishedFilm, Video.Position.TotalSeconds, Seek.Maximum, ended);
        opened = playing = false;
        ReleaseVideo();
        if (finishedFilm != null) Save();
    }

    private void SwitchLocal(int index)
    {
        if (queue?.Select(index) != true) return;
        StopLocal(false);
        PlayLocal();
    }

    private void RetryLocal(object sender, RoutedEventArgs e)
    {
        if (queue == null) return;
        StopLocal(false);
        PlayLocal();
    }

    private void PreviousLocal(object sender, RoutedEventArgs e)
    {
        if (queue != null) SwitchLocal(queue.Index - 1);
    }

    private void NextLocal(object sender, RoutedEventArgs e)
    {
        if (queue != null) SwitchLocal(queue.Index + 1);
    }

    private void PickLocal(object sender, SelectionChangedEventArgs e) => SwitchLocal(QueueList.SelectedIndex);

    private void ToggleQueue(object sender, RoutedEventArgs e)
    {
        if (queue == null || queue.Items.Count <= 1) return;
        ShortcutGuide.Visibility = Visibility.Collapsed;
        QueuePanel.Visibility = QueuePanel.IsVisible ? Visibility.Collapsed : Visibility.Visible;
        if (QueuePanel.IsVisible) QueueList.ScrollIntoView(queue.Current);
    }

    private void ChangeAutomatic(object sender, RoutedEventArgs e)
    {
        if (queue == null) return;
        queue.Automatic = Automatic.IsChecked == true;
        UpdateQueueLabel();
    }

    private void UpdateQueueLabel()
    {
        if (queue == null) return;
        QueueButton.Content = $"{queue.Index + 1} / {queue.Items.Count}";
        QueueButton.Foreground = queue.Automatic ? (System.Windows.Media.Brush)FindResource("Mint") : System.Windows.Media.Brushes.White;
        QueueButton.ToolTip = $"播放列表 · L    {queue.Current.Name}" + (queue.Automatic ? "    自动连播已开启" : "");
    }

    private void LocalFailure(bool invalidBookmark = false)
    {
        ResetCaptions();
        timer.Stop();
        opened = playing = false;
        ReleaseVideo();
        FailedTitle.Text = invalidBookmark ? "这个书签已不可用" : $"无法播放「{current?.Name}」";
        FailureDetail.Text = invalidBookmark ? "可以按原进度播放，再检查书签。" : "请检查磁盘和视频格式，也可返回片库重新定位文件。";
        RetryButton.Content = invalidBookmark ? "按原进度播放" : "重新载入";
        Elapsed.Text = "载入失败";
        LocalError.Visibility = Visibility.Visible;
    }
}
