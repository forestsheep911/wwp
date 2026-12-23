namespace WWP;

// Freeze the visible order before playback updates the library's recent sort.
internal sealed class LocalQueue
{
    public IReadOnlyList<Film> Items { get; }
    public int Index { get; private set; }
    public Film Current => Items[Index];
    public bool Automatic { get; set; }
    public bool HasPrevious => Index > 0;
    public bool HasNext => Index + 1 < Items.Count;

    private int? initialBookmark;
    private bool restart;

    public LocalQueue(IEnumerable<Film> visible, Film selected, int? bookmark = null, bool fromBeginning = false)
    {
        restart = fromBeginning;
        initialBookmark = bookmark;
        var snapshot = visible.Where(item => item.Sample == selected.Sample).ToList();
        Index = snapshot.IndexOf(selected);
        if (Index < 0)
        {
            snapshot = [selected];
            Index = 0;
        }
        Items = snapshot.AsReadOnly();
    }

    public bool Select(int target)
    {
        if (target < 0 || target >= Items.Count || target == Index) return false;
        initialBookmark = null;
        restart = false;
        Index = target;
        return true;
    }

    // A library start override applies to one open, never a retry or the next film.
    public double? TakeStart(LibraryState state, double duration)
    {
        var mark = initialBookmark;
        initialBookmark = null;
        if (restart)
        {
            restart = false;
            return 0;
        }
        if (mark is int second)
            return state.Marks(Current).Contains(second) && LibraryState.BookmarkSecond(second, duration) != null
                ? second : null;
        return Resume(state.Positions.GetValueOrDefault(Current.Key), duration);
    }

    public bool AdvanceAfterEnd() => Automatic && Select(Index + 1);

    public static double Resume(double position, double duration) =>
        double.IsFinite(position) && position > 0 && position < duration - .5 ? position : 0;

    public static void SavePosition(LibraryState state, Film film, double position, double duration, bool ended)
    {
        if (!ended && (!double.IsFinite(position) || position < 0 || !double.IsFinite(duration) || duration <= 0)) return;
        state.Positions[film.Key] = ended ? 0 : Resume(position, duration);
        state.LastPlayed[film.Key] = DateTime.UtcNow.Ticks;
    }
}
