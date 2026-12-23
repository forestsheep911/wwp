using Microsoft.Win32;
using System.IO;
using System.Net.Http;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;

namespace WWP;

public partial class Cinema
{
    private SubtitleTrack? captions;
    private int captionOffset, captionGeneration;
    private bool captionsVisible;
    private string captionName = "", externalName = "";
    private ContextMenu? captionMenu;
    private Mp4Captions? embedded;
    private Mp4Captions.Track? selectedTrack;
    private CancellationTokenSource? scan, reading;
    private readonly Dictionary<Mp4Captions.Sample, string> lines = [];
    private string? embeddedError;

    private void RememberCaptions()
    {
        var value = !captionsVisible ? CaptionPreference.Off :
            selectedTrack != null && embedded != null ? CaptionPreference.For(embedded, selectedTrack) : null;
        if (!online.SaveSubtitle(value)) embeddedError = "无法保存字幕偏好";
    }

    private async Task RestoreCaptions()
    {
        var saved = online.ReadSubtitle();
        if (saved?.Language != null && Video.Source is Uri source)
        {
            int generation = captionGeneration;
            await FindEmbedded(source);
            if (generation != captionGeneration || !opened) return;
            if (embedded != null && saved.Match(embedded) is { } track)
            {
                int index = embedded.Tracks.ToList().IndexOf(track);
                SelectTrack(track, $"字幕轨 {index + 1} · {track.Language}", automatic: true);
                return;
            }
        }
    }

    private void StopReading()
    {
        reading?.Cancel();
        reading = null;
        lines.Clear();
    }

    private static bool CaptionError(Exception e) => e is IOException or InvalidDataException or
        OperationCanceledException or ArgumentException or HttpRequestException or UnauthorizedAccessException or
        NotSupportedException or OverflowException;

    private async Task FindEmbedded(Uri source)
    {
        using var operation = new CancellationTokenSource(TimeSpan.FromSeconds(20));
        scan = operation;
        embeddedError = null;
        try
        {
            var result = await Task.Run(() => Mp4Captions.Open(source, operation.Token));
            if (scan == operation) embedded = result;
        }
        catch (Exception e) when (CaptionError(e))
        {
            if (scan == operation) embeddedError = "无法读取片内字幕，可重试或载入外挂字幕";
        }
        finally
        {
            if (scan == operation) scan = null;
        }
    }

    private string EmbeddedLine(Mp4Captions.Track track, double seconds)
    {
        var currentLine = track.At(seconds);
        string? text = "";
        if (currentLine is { } line) lines.TryGetValue(line, out text);
        if (reading == null)
        {
            // Only one read in flight. Preload at most one upcoming cue.
            var next = currentLine != null && text == null ? currentLine :
                track.At(currentLine?.End ?? seconds, 3);
            if (next is { } cue && cue.Start <= seconds + 3 && !lines.ContainsKey(cue))
                _ = ReadEmbedded(track, cue);
        }
        return text ?? "";
    }

    private async Task ReadEmbedded(Mp4Captions.Track track, Mp4Captions.Sample cue)
    {
        using var operation = new CancellationTokenSource();
        reading = operation;
        try
        {
            var line = await Task.Run(() => track.Text(cue, operation.Token));
            if (reading != operation) return;
            if (lines.Count >= 32) lines.Remove(lines.Keys.First());
            lines[cue] = line;
        }
        catch (Exception e) when (CaptionError(e))
        {
            if (reading != operation) return;
            embeddedError = "片内字幕读取中断，请重新选择字幕轨";
            captionsVisible = false;
        }
        finally
        {
            if (reading == operation) reading = null;
        }
        RenderCaption();
    }

    private void SelectTrack(Mp4Captions.Track? track, string name, bool automatic = false, bool visible = true)
    {
        captionGeneration++;
        StopReading();
        selectedTrack = track;
        embeddedError = null;
        captionName = name;
        captionsVisible = visible;
        if (!automatic) RememberCaptions();
        captionOffset = 0;
        timer.Interval = TimeSpan.FromMilliseconds(100);
        RenderCaption();
    }

    private void ResetCaptions()
    {
        captionGeneration++;
        scan?.Cancel();
        scan = null;
        StopReading();
        embedded = null;
        selectedTrack = null;
        embeddedError = null;
        captionMenu?.IsOpen = false;
        captionMenu = null;
        captions = null;
        captionName = externalName = "";
        captionsVisible = false;
        captionOffset = 0;
        CaptionText.Text = "";
        CaptionBox.Visibility = Visibility.Collapsed;
        CaptionButton.Content = "字幕";
        timer.Interval = TimeSpan.FromMilliseconds(500);
    }

    private void RenderCaption()
    {
        string? text = "";
        if (opened && captionsVisible)
            text = selectedTrack != null ? EmbeddedLine(selectedTrack, Video.Position.TotalSeconds - captionOffset / 1000d)
                : captions?.TextAt(Video.Position, captionOffset) ?? "";
        if (CaptionText.Text != text) CaptionText.Text = text;
        CaptionBox.Visibility = text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        CaptionButton.Content = embeddedError != null ? "字幕 !" : captionsVisible ? "字幕 ✓" : "字幕";
    }

    private void ToggleCaptions()
    {
        captionGeneration++;
        captionsVisible = !captionsVisible;
        if (!captionsVisible) StopReading();
        else embeddedError = null;
        RememberCaptions();
        RenderCaption();
    }

    private void ShiftCaptions(int steps)
    {
        if (!captionsVisible) { PlaybackFeedback("请先开启字幕"); return; }
        captionOffset = steps == 0 ? 0 : CaptionStep.Shift(captionOffset, steps);
        RenderCaption();
        PlaybackFeedback($"字幕偏移 {captionOffset / 1000.0:+0.0;-0.0;0.0} 秒");
    }

    private async Task CycleCaptions()
    {
        if (scan != null) { PlaybackFeedback("正在查找片内字幕…"); return; }
        if (embedded == null && Video.Source is Uri source && !(captionsVisible && selectedTrack == null))
        {
            int generation = captionGeneration;
            PlaybackFeedback("正在查找片内字幕…");
            await FindEmbedded(source);
            if (!opened || captionGeneration != generation) return;
        }
        var tracks = embedded?.Tracks ?? Array.Empty<Mp4Captions.Track>();
        var step = CaptionStep.Next(tracks, selectedTrack, captionsVisible, captions != null);
        switch (step.Source)
        {
            case CaptionSource.Embedded:
                var track = tracks[step.Index];
                SelectTrack(track, $"字幕轨 {step.Index + 1} · {track.Language}");
                break;
            case CaptionSource.External:
                SelectTrack(null, externalName);
                break;
            default:
                if (!captionsVisible) { PlaybackFeedback(embeddedError ?? "未找到字幕，可载入 SRT 或 WebVTT"); return; }
                ToggleCaptions();
                break;
        }
        PlaybackFeedback(captionsVisible ? captionName : "字幕已关闭");
    }

    private void ShowCaptions(object sender, RoutedEventArgs e)
    {
        var menu = new ContextMenu { PlacementTarget = CaptionButton, Placement = PlacementMode.Bottom };
        captionMenu = menu;
        void Add(string title, Action action)
        {
            var item = new MenuItem { Header = title };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        if (embeddedError != null) menu.Items.Add(new MenuItem { Header = embeddedError, IsEnabled = false });
        if (embedded != null)
        {
            if (embedded.Tracks.Count == 0)
                menu.Items.Add(new MenuItem { Header = "未找到支持的 MP4 文本字幕", IsEnabled = false });
            for (int i = 0; i < embedded.Tracks.Count; i++)
            {
                var track = embedded.Tracks[i];
                string name = $"字幕轨 {i + 1} · {track.Language}";
                Add(name + (captionsVisible && selectedTrack == track ? " ✓" : ""), () => SelectTrack(track, name));
            }
            menu.Items.Add(new Separator());
        }
        else if (scan != null) menu.Items.Add(new MenuItem { Header = "正在查找片内字幕…", IsEnabled = false });
        else if (opened && Video.Source is Uri source)
        {
            var video = Video;
            Add("查找片内字幕…", async () => {
                await FindEmbedded(source);
                if (opened && video == Video && IsActive && captionMenu == menu)
                    ShowCaptions(sender, e);
            });
        }
        Add("载入外挂字幕…", ChooseCaptions);
        if (captions != null || selectedTrack != null)
        {
            menu.Items.Add(new Separator());
            menu.Items.Add(new MenuItem { Header = captionName, IsEnabled = false });
            Add(captionsVisible ? "关闭字幕" : "显示字幕", ToggleCaptions);
            if (selectedTrack != null && captions != null)
                Add("切换到外挂字幕", () => SelectTrack(null, externalName));
            if (captionsVisible)
            {
                menu.Items.Add(new MenuItem { Header = $"字幕偏移 {captionOffset / 1000.0:+0.0;-0.0;0.0} 秒", IsEnabled = false });
                Add("提前 0.5 秒", () => ShiftCaptions(-1));
                Add("延后 0.5 秒", () => ShiftCaptions(1));
                Add("恢复原时间", () => ShiftCaptions(0));
            }
        }
        menu.IsOpen = true;
    }

    private void ChooseCaptions()
    {
        var dialog = new OpenFileDialog { Filter = "字幕文件|*.srt;*.vtt", Title = "选择外挂字幕" };
        var resume = playing;
        if (resume) Video.Pause();
        try
        {
            if (dialog.ShowDialog(this) == true && IsVisible && Screen.IsVisible)
                _ = ReadCaptions(dialog.FileName);
        }
        finally
        {
            if (resume && playing && IsVisible && Screen.IsVisible) Video.Play();
        }
    }

    private async Task ReadCaptions(string path, bool adjacent = false, bool visible = true)
    {
        if (!adjacent)
        {
            scan?.Cancel();
            scan = null;
        }
        var generation = ++captionGeneration;
        try
        {
            var file = adjacent ? await Task.Run(() => SubtitleTrack.Adjacent(path)) : path;
            if (file == null || generation != captionGeneration) return;
            var result = await Task.Run(() => SubtitleTrack.Load(file));
            if (generation != captionGeneration) return;
            captions = result;
            externalName = Path.GetFileName(file);
            SelectTrack(null, externalName, adjacent, visible);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException or InvalidDataException)
        {
            if (generation == captionGeneration && IsVisible)
                MessageBox.Show(this, "无法读取字幕，请选择 8 MB 内的 SRT 或 WebVTT 文件。", "WWP");
        }
    }
}
