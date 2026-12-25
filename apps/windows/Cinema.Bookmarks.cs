using System.Windows;
using System.Windows.Controls;

namespace WWP;

public partial class Cinema
{
    private bool resumeAfterBookmarks;
    private long hideBookmarkNoticeAt;

    private void ResetBookmarks()
    {
        resumeAfterBookmarks = false;
        BookmarkPanel.Visibility = BookmarkNotice.Visibility = Visibility.Collapsed;
        Screen.IsEnabled = true;
        BookmarkList.ItemsSource = null;
        BookmarkButton.Content = "书签";
        BookmarkButton.IsEnabled = false;
    }

    private void RefreshBookmarks()
    {
        if (queue == null || !opened) return;
        var times = state.Marks(queue.Current);
        BookmarkButton.IsEnabled = true;
        BookmarkButton.Content = times.Count == 0 ? "书签" : $"书签 {times.Count}";
        BookmarkButton.Foreground = times.Count == 0 ? System.Windows.Media.Brushes.White
            : (System.Windows.Media.Brush)FindResource("Mint");
        if (!BookmarkPanel.IsVisible) return;
        BookmarkList.ItemsSource = times.Select(second => new
        {
            Second = second, Stamp = Clock(second), Available = second < Seek.Maximum
        }).ToArray();
        BookmarkEmpty.Visibility = times.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void ShowBookmarks(object sender, RoutedEventArgs e)
    {
        if (queue == null || !opened || BookmarkPanel.IsVisible) return;
        QueuePanel.Visibility = ShortcutGuide.Visibility = BookmarkNotice.Visibility = Visibility.Collapsed;
        resumeAfterBookmarks = playing;
        if (playing) PauseOrPlay(sender, e);
        BookmarkMessage.Text = "按 B 添加书签，按逗号或句号前后跳转";
        BookmarkPanel.Visibility = Visibility.Visible;
        Screen.IsEnabled = false;
        RefreshBookmarks();
        BookmarkAdd.Focus();
    }

    private void CloseBookmarks(object sender, RoutedEventArgs e)
    {
        BookmarkPanel.Visibility = Visibility.Collapsed;
        Screen.IsEnabled = true;
        BookmarkButton.Focus();
        if (resumeAfterBookmarks && !playing && opened && queue != null) PauseOrPlay(sender, e);
        resumeAfterBookmarks = false;
    }

    private void PlaybackFeedback(string text)
    {
        if (BookmarkPanel.IsVisible) { BookmarkMessage.Text = text; return; }
        BookmarkNotice.Text = text;
        BookmarkNotice.Visibility = Visibility.Visible;
        hideBookmarkNoticeAt = Environment.TickCount64 + 1800;
    }

    private void AddBookmark(object sender, RoutedEventArgs e)
    {
        if (!opened || queue == null) return;
        if (LibraryState.BookmarkSecond(Video.Position.TotalSeconds, Seek.Maximum) is int second)
            EditBookmark(second, true);
        else PlaybackFeedback("当前无法添加书签");
    }

    private void DeleteBookmark(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: int second }) EditBookmark(second, false);
    }

    private void EditBookmark(int second, bool add)
    {
        if (queue == null || !opened) return;
        var updated = state.EditBookmark(queue.Current, second, add);
        if (updated == null) { PlaybackFeedback((add ? "已有书签 · " : "书签已移除 · ") + Clock(second)); return; }
        if (!Save(updated)) { PlaybackFeedback("未能保存书签更改，已保留原记录"); return; }
        state = updated;
        RefreshBookmarks();
        if (!add) BookmarkAdd.Focus();
        PlaybackFeedback((add ? "已添加书签 · " : "已删除书签 · ") + Clock(second));
    }

    private void PickBookmark(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: int second } || !opened || queue == null
            || !state.Marks(queue.Current).Contains(second) || second >= Seek.Maximum) return;
        SeekBookmark(second);
        CloseBookmarks(sender, e);
    }

    private void JumpBookmark(bool forward)
    {
        if (!opened || queue == null) return;
        if (state.AdjacentBookmark(queue.Current, Video.Position.TotalSeconds, Seek.Maximum, forward) is int second)
        {
            SeekBookmark(second);
            PlaybackFeedback("书签 · " + Clock(second));
        }
        else PlaybackFeedback(forward ? "没有下一个书签" : "没有上一个书签");
    }

    private void SeekBookmark(int second)
    {
        SeekTo(second);
        RenderCaption();
    }
}
