using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace WWP;

public partial class Cinema : Window
{
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(500) };
    private bool opened, playing, updating, full;
    private WindowState previous;

    private readonly PlaybackProgress online;
    private readonly bool restart;
    private readonly MediaChapter? startChapter;
    private readonly PlaybackSpeed speed = new();
    private static PlayerVolume sound = new();
    private bool ending;
    private PlaybackWait? playbackWait;
    internal double? RetryPosition { get; private set; }
    internal bool Completed { get; private set; }
    internal string? PlaybackMessage { get; private set; }

    private readonly Episode? episode;
    internal bool IsShortDrama { get; init; }
    private MediaChapter[] chapters = [];
    internal Cinema(Uri source, Episode episode, PlaybackProgress progress, bool restart, MediaChapter? chapter)
    {
        online = progress;
        this.restart = restart;
        startChapter = chapter;
        InitializeComponent();
        this.episode = episode;
        CreateVideo();
        Title = episode.Label;
        timer.Tick += (_, _) => Tick();
        Loaded += (_, _) =>
        {
            Elapsed.Text = "正在载入";
            ApplyVolume(sound);
            playbackWait = new PlaybackWait(Environment.TickCount64);
            timer.Start();
            Video.Source = source;
            playing = true;
            Video.Play();
        };
    }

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
        Video.MediaOpened -= Opened;
        Video.MediaEnded -= Ended;
        Video.MediaFailed -= Failed;
        Video.MouseLeftButtonUp -= PauseOrPlay;
        Video.Close();
        Video.Source = null;
        VideoHost.Children.Remove(Video);
    }

    private static string Clock(double seconds) => ResumeEntry.Clock(seconds);
    private long hideFeedbackAt;
    private void PlaybackFeedback(string text)
    {
        PlaybackNotice.Text = text;
        PlaybackNotice.Visibility = Visibility.Visible;
        hideFeedbackAt = Environment.TickCount64 + 1800;
    }

    private void Opened(object sender, RoutedEventArgs e)
    {
        if (sender != Video || Video.Parent != VideoHost || ending) return;
        if (!Video.NaturalDuration.HasTimeSpan || !Video.HasVideo)
        {
            PlaybackMessage = "无法读取视频，请检查系统解码器。";
            Finish(false);
            return;
        }
        ApplySpeed();
        Seek.Maximum = Video.NaturalDuration.TimeSpan.TotalSeconds;
        chapters = MediaChapter.Read(episode?.Metadata?.Chapters ?? default, Seek.Maximum);
        ChapterButton.Visibility = chapters.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        var target = Math.Clamp(online.StartAt(Seek.Maximum, restart, startChapter), 0, Seek.Maximum);
        playbackWait?.Seek(target);
        Video.Position = TimeSpan.FromSeconds(target);
        opened = true;
        TimeButton.IsEnabled = true;
        RefreshWait();
        _ = RestoreCaptions();
        updating = true;
        Seek.Value = playbackWait?.Position ?? Video.Position.TotalSeconds;
        updating = false;
        timer.Start();
        RenderCaption();
    }
    private void RefreshWait()
    {
        if (playbackWait == null) return;
        var message = playbackWait.Update(Environment.TickCount64, playing,
            opened ? Video.Position.TotalSeconds : null, opened && Video.IsBuffering);
        if (message != null) WaitNotice.Text = message;
        WaitNotice.Visibility = message == null ? Visibility.Collapsed : Visibility.Visible;
    }
    private readonly PlaybackDisplay display = new();

    private void Tick()
    {
        RefreshWait();
        display.Update(Environment.TickCount64,
            opened && playing && !ending && IsVisible && WindowState != WindowState.Minimized &&
            Screen.IsVisible && !Video.IsBuffering, opened ? Video.Position.TotalSeconds : 0);
        if (playbackWait?.TimedOut == true && !ending)
        {
            RetryPosition = playbackWait.Position;
            PlaybackMessage = playbackWait.TimeoutMessage;
            Finish(false);
            return;
        }
        if (!opened) return;
        if (PlaybackNotice.IsVisible && Environment.TickCount64 >= hideFeedbackAt)
            PlaybackNotice.Visibility = Visibility.Collapsed;
        updating = true;
        Seek.Value = playbackWait?.Position ?? Video.Position.TotalSeconds;
        updating = false;
        if (Math.Abs(online.Seconds - Seek.Value) >= 5)
            online.Save(Seek.Value, Seek.Maximum);
        RenderCaption();
        if (NextShort != null)
            StreamNext.Visibility = NextShort(Seek.Value) == null ? Visibility.Collapsed : Visibility.Visible;
        var name = IsShortDrama ? episode?.ShortLabel(Seek.Value, chapters) : null;
        if (name != null && Title != name) Title = name;
        var number = IsShortDrama ? MediaChapter.At(chapters, Seek.Value)?.Number ?? episode?.Metadata?.EpisodeNumber : null;
        Elapsed.Text = (number is > 0 ? $"第 {number} 集  " : "") + Clock(Seek.Value) + " / " + Clock(Seek.Maximum);
    }
    private void PauseOrPlay(object sender, RoutedEventArgs e)
    {
        if (!opened) return;
        if (playing) Video.Pause(); else Video.Play();
        playing = !playing;
        RefreshWait();
        Pause.Content = playing ? "暂停" : "播放";
    }
    private void ApplySpeed()
    {
        Video.SpeedRatio = speed.Value;
        SpeedButton.Content = PlaybackSpeed.Label(speed.Value);
    }
    private void ShowSpeed(object sender, RoutedEventArgs e)
    {
        var menu = new ContextMenu { PlacementTarget = SpeedButton,
            Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        foreach (var rate in PlaybackSpeed.Rates)
        {
            var option = new MenuItem { Header = rate == 1 ? "正常速度" : PlaybackSpeed.Label(rate), IsChecked = speed.Value == rate };
            option.Click += (_, _) => { speed.Select(rate); ApplySpeed(); };
            menu.Items.Add(option);
        }
        menu.IsOpen = true;
    }
    private void ApplyVolume(PlayerVolume value)
    {
        sound = value;
        Video.Volume = value.Level / 100.0;
        Video.IsMuted = value.Muted;
        SoundButton.Content = value.Label;
    }
    private void ShowVolume(object sender, RoutedEventArgs e)
    {
        var menu = new ContextMenu { PlacementTarget = SoundButton,
            Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        var mute = new MenuItem { Header = sound.Muted ? "取消静音" : "静音", InputGestureText = "M" };
        mute.Click += (_, _) => ApplyVolume(sound.Toggle());
        menu.Items.Add(mute);
        menu.Items.Add(new Separator());
        for (var level = 100; level > 0; level -= 10)
        {
            var value = new PlayerVolume(level);
            var option = new MenuItem { Header = $"{level}%", IsChecked = value == sound };
            option.Click += (_, _) => ApplyVolume(value);
            menu.Items.Add(option);
        }
        menu.IsOpen = true;
    }
    private void ShowChapters(object sender, RoutedEventArgs e)
    {
        var menu = new ContextMenu { PlacementTarget = ChapterButton,
            Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        var position = Video.Position.TotalSeconds;
        var current = chapters.LastOrDefault(entry => entry.Start <= position + .35);
        foreach (var chapter in chapters)
        {
            var option = new MenuItem { Header = $"{Clock(chapter.Start)}    {chapter.Title}", IsChecked = chapter == current };
            option.Click += (_, _) => { if (opened && !ending) Seek.Value = chapter.Start; };
            menu.Items.Add(option);
        }
        menu.IsOpen = true;
    }
    private void SeekChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (!updating && opened)
        {
            var target = PlaybackSeek.Limit(e.NewValue, Seek.Maximum, playing);
            online.UserSeek(target, Seek.Maximum);
            playbackWait?.Seek(target, Environment.TickCount64);
            Video.Position = TimeSpan.FromSeconds(target);
        }
    }
    private void Jump(object sender, RoutedEventArgs e) => MovePlayback(null, int.Parse((string)((Button)sender).Tag));
    private void MovePlayback(int? tenth, int delta)
    {
        if (!opened || ending || PlaybackSeek.Target(Seek.Maximum, Seek.Value, tenth, delta) is not double target) return;
        SeekTo(target);
    }
    private void SeekTo(double target)
    {
        target = PlaybackSeek.Limit(target, Seek.Maximum, playing);
        if (Seek.Value == target)
        {
            online.UserSeek(target, Seek.Maximum);
            playbackWait?.Seek(target, Environment.TickCount64);
            Video.Position = TimeSpan.FromSeconds(target);
        }
        else Seek.Value = target;
    }
    private void OpenTime(object sender, RoutedEventArgs e)
    {
        if (!opened || ending) return;
        ShortcutGuide.Visibility = Visibility.Collapsed;
        TimeDuration.Text = "影片时长  " + Clock(Seek.Maximum);
        TimePanel.Visibility = Visibility.Visible;
        TimeInput.Clear();
        UpdateTimeHint();
        TimeInput.Focus();
    }
    private void TimeChanged(object sender, TextChangedEventArgs e)
    {
        if (TimePanel.IsVisible) UpdateTimeHint();
    }
    private void UpdateTimeHint()
    {
        var target = PlaybackSeek.ParseTime(TimeInput.Text, Seek.Maximum);
        TimeSubmit.IsEnabled = target.HasValue;
        TimeHint.Text = target is double seconds ? "跳到 " + Clock(seconds) :
            string.IsNullOrWhiteSpace(TimeInput.Text) ? "输入秒数、分:秒或时:分:秒" : "请检查格式，时间须早于片尾。";
    }
    private void CloseTime(object sender, RoutedEventArgs e)
    {
        TimePanel.Visibility = Visibility.Collapsed;
        TimeButton.Focus();
    }
    private void SubmitTime(object sender, RoutedEventArgs e)
    {
        if (opened && !ending && PlaybackSeek.ParseTime(TimeInput.Text, Seek.Maximum) is double target)
        {
            CloseTime(sender, e);
            SeekTo(target);
        }
    }
    private void ToggleFull(object sender, RoutedEventArgs e)
    {
        if (!full) previous = WindowState;
        WindowState = WindowState.Normal;
        WindowStyle = full ? WindowStyle.SingleBorderWindow : WindowStyle.None;
        WindowState = full ? previous : WindowState.Maximized;
        full = !full;
    }
    private void ToggleShortcuts(object sender, RoutedEventArgs e)
    {
        ShortcutGuide.Visibility = ShortcutGuide.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible;
    }

    private void KeyPressed(object sender, KeyEventArgs e)
    {
        if (Screen.Visibility != Visibility.Visible) return;
        if (TimePanel.IsVisible)
        {
            if (e.Key == Key.Escape || (e.Key == Key.Enter && TimeInput.IsKeyboardFocused))
            {
                e.Handled = true;
                if (!e.IsRepeat)
                {
                    if (e.Key == Key.Escape) CloseTime(sender, e);
                    else SubmitTime(sender, e);
                }
            }
            return;
        }
        if (Keyboard.Modifiers == ModifierKeys.Control && e.Key == Key.J)
        {
            if (!e.IsRepeat) OpenTime(sender, e);
            e.Handled = true;
            return;
        }
        var modifiers = Keyboard.Modifiers;
        if (e.Key is Key.Left or Key.Right && modifiers is ModifierKeys.None or ModifierKeys.Shift)
        {
            var step = modifiers == ModifierKeys.Shift ? 1 : 10;
            MovePlayback(null, e.Key == Key.Left ? -step : step);
            e.Handled = true;
            return;
        }
        if (modifiers != ModifierKeys.None) return;
        int? tenth = e.Key switch
        {
            Key.Home => 0,
            >= Key.D1 and <= Key.D9 => e.Key - Key.D0,
            >= Key.NumPad1 and <= Key.NumPad9 => e.Key - Key.NumPad0,
            _ => null
        };
        if (tenth != null)
        {
            if (!e.IsRepeat) MovePlayback(tenth, 0);
            e.Handled = true;
            return;
        }
        switch (e.Key)
        {
            case Key.J: MovePlayback(null, -10); break;
            case Key.L: MovePlayback(null, 10); break;
            case Key.K: case Key.Space: if (!e.IsRepeat) PauseOrPlay(this, e); break;
            case Key.OemOpenBrackets: speed.Step(-1); ApplySpeed(); break;
            case Key.OemCloseBrackets: speed.Step(1); ApplySpeed(); break;
            case Key.D0: case Key.NumPad0: speed.Step(0); ApplySpeed(); break;
            case Key.S when opened: if (!e.IsRepeat) _ = CycleCaptions(); break;
            case Key.Z when opened: if (!e.IsRepeat) ShiftCaptions(-1); break;
            case Key.X when opened: if (!e.IsRepeat) ShiftCaptions(1); break;
            case Key.M: if (!e.IsRepeat) ApplyVolume(sound.Toggle()); break;
            case Key.Up: ApplyVolume(sound.Adjust(10)); break;
            case Key.Down: ApplyVolume(sound.Adjust(-10)); break;
            case Key.F: case Key.F11: if (!e.IsRepeat) ToggleFull(this, e); break;
            case Key.F1: if (!e.IsRepeat) ToggleShortcuts(this, e); break;
            case Key.Escape:
                if (e.IsRepeat) break;
                if (ShortcutGuide.Visibility == Visibility.Visible) ToggleShortcuts(this, e);
                else if (full) ToggleFull(this, e);
                else Finish(false);
                break;
            default: return;
        }
        e.Handled = true;
    }
    internal Func<double, EpisodePick?>? NextShort { get; set; }
    internal Func<EpisodePick?>? ChooseEpisode { get; set; }
    internal EpisodePick? PickedEpisode { get; private set; }

    private void PickEpisode(object sender, RoutedEventArgs e)
    {
        if (!opened || ending || ChooseEpisode == null) return;
        var resume = playing;
        if (resume) PauseOrPlay(sender, e);
        var target = ChooseEpisode();
        if (!opened || ending) return;
        if (target == null || target.SameVideo(episode) || string.IsNullOrWhiteSpace(target.Video.AssetKey))
        {
            if (target?.Part is { } part && target.SameVideo(episode) && part.Start >= 0 && part.Start < Seek.Maximum)
                SeekTo(part.Start);
            if (resume && !playing) PauseOrPlay(sender, e);
            return;
        }
        PickedEpisode = target;
        Finish(false);
    }

    internal bool NextRequested { get; private set; }

    private void SkipEpisode(object sender, RoutedEventArgs e)
    {
        if (!opened || ending || !StreamNext.IsVisible) return;
        if (NextShort != null)
        {
            var target = NextShort(Seek.Value);
            if (target?.Part is not { } part) return;
            if (target.SameVideo(episode))
            {
                if (part.Start < Seek.Maximum) SeekTo(part.Start);
                return;
            }
            PickedEpisode = target;
            Finish(false);
            return;
        }
        NextRequested = true;
        Finish(false);
    }

    private void Finish(bool ended)
    {
        ShortcutGuide.Visibility = Visibility.Collapsed;
        if (ending) return;
        ending = true;
        Completed = ended;
        StopStream(ended);
        Close();
    }
    private void Ended(object sender, RoutedEventArgs e)
    {
        if (sender == Video && opened) Finish(true);
    }
    private void Leave(object sender, RoutedEventArgs e) => Finish(false);
    private void Failed(object? sender, ExceptionRoutedEventArgs e)
    {
        if (sender != Video || Video.Parent != VideoHost || ending) return;
        if (opened) RetryPosition = playbackWait?.Position ?? Seek.Value;
        PlaybackMessage = "播放失败，请检查网络、文件和系统解码能力。HEVC 影片可能需要视频扩展。";
        Finish(false);
    }
    private void StopStream(bool ended)
    {
        ResetCaptions();
        timer.Stop();
        var savedPosition = playbackWait?.Position;
        playbackWait = null;
        WaitNotice.Visibility = Visibility.Collapsed;
        if (opened) online.Save(RetryPosition ?? savedPosition ?? Video.Position.TotalSeconds, Seek.Maximum, ended);
        opened = playing = false;
        ReleaseVideo();
    }
    private void ClosingWindow(object? sender, CancelEventArgs e)
    {
        if (ending) return;
        ending = true;
        StopStream(false);
    }
}
