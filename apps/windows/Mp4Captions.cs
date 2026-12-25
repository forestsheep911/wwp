using System.Buffers.Binary;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;

namespace WWP;

// WPF MediaElement does not expose the MP4 timed-text tracks. Keep the index
// in memory and fetch just the active sample, including for a paused seek.
internal sealed class Mp4Captions
{
    private static readonly HttpClient Bridge = new(new HttpClientHandler
        { AllowAutoRedirect = false, UseCookies = false, UseProxy = false });
    private readonly Uri source;
    private long length;
    private const int MaxIndex = 16 * 1024 * 1024;
    private const int MaxSamples = 100_000;
    private readonly List<Track> tracks = [];
    public IReadOnlyList<Track> Tracks => tracks;

    private Mp4Captions(Uri source)
    {
        if (!source.IsFile && (source.Scheme != "http" || source.Host != "127.0.0.1" ||
            source.Query != "" || source.UserInfo != "" || source.Fragment != ""))
            throw new InvalidDataException();
        this.source = source;
    }

    private async Task<byte[]> Read(long offset, int size, CancellationToken cancel)
    {
        cancel.ThrowIfCancellationRequested();
        Require(offset >= 0 && size is > 0 and <= MaxIndex && (length == 0 || offset < length));
        if (source.IsFile)
        {
            await using var input = new FileStream(source.LocalPath, FileMode.Open, FileAccess.Read,
                FileShare.Read, 4096, FileOptions.Asynchronous | FileOptions.RandomAccess);
            Require(length == 0 || length == input.Length);
            length = input.Length;
            input.Position = offset;
            var bytes = new byte[(int)Math.Min(size, length - offset)];
            await input.ReadExactlyAsync(bytes, cancel);
            return bytes;
        }
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancel);
        timeout.CancelAfter(TimeSpan.FromSeconds(10));
        using var request = new HttpRequestMessage(HttpMethod.Get, source);
        request.Headers.Range = new RangeHeaderValue(offset, checked(offset + size - 1));
        using var response = await Bridge.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, timeout.Token);
        var range = response.Content.Headers.ContentRange;
        if (response.StatusCode != HttpStatusCode.PartialContent || range?.Unit != "bytes" ||
            range.From != offset || range.Length is not long total || total <= offset ||
            (length != 0 && total != length)) throw new InvalidDataException();
        length = total;
        int count = (int)Math.Min(size, total - offset);
        Require(range.To == offset + count - 1 && response.Content.Headers.ContentLength == count);
        var result = new byte[count];
        await using var stream = await response.Content.ReadAsStreamAsync(timeout.Token);
        await stream.ReadExactlyAsync(result, timeout.Token);
        return result;
    }

    public static async Task<Mp4Captions> Open(Uri source, CancellationToken cancel)
    {
        var movie = new Mp4Captions(source);
        var head = await movie.Read(0, 65536, cancel);
        var data = new List<(long Start, long End)>();
        long pos = 0, index = 0;
        int size = 0;
        for (int n = 0; pos < movie.length; n++)
        {
            Require(n < 32);
            var header = pos + 16 <= head.Length ? head.AsMemory((int)pos, 16)
                : (ReadOnlyMemory<byte>)await movie.Read(pos, 16, cancel);
            var (type, skip, extent) = Header(header, movie.length - pos);
            if (n == 0 && type != "ftyp") return movie;
            if (type == "mdat") data.Add((pos + skip, pos + extent));
            if (type == "moov")
            {
                Require(index == 0 && extent - skip is > 0 and <= MaxIndex);
                index = pos + skip;
                size = (int)(extent - skip);
            }
            pos += extent;
        }
        if (size == 0 || data.Count == 0) return movie;
        var moov = index + size <= head.Length ? head.AsMemory((int)index, size)
            : (ReadOnlyMemory<byte>)await movie.Read(index, size, cancel);
        var boxes = Children(moov);
        if (boxes.Any(b => b.Type == "mvex")) return movie;
        var mvhd = Find(boxes, "mvhd");
        var movieScale = U32(mvhd, VersionOffset(mvhd));
        Require(movieScale > 0);
        int remaining = MaxSamples;
        foreach (var box in boxes.Where(b => b.Type == "trak"))
        {
            cancel.ThrowIfCancellationRequested();
            if (movie.tracks.Count == 32 || remaining == 0) break;
            try
            {
                if (movie.ParseTrack(box.Body, movieScale, data, remaining) is Track track)
                {
                    remaining -= track.Count;
                    movie.tracks.Add(track);
                }
            }
            catch (Exception e) when (e is InvalidDataException or OverflowException)
            {
                // A malformed or unsupported track must not prevent other languages from loading.
            }
        }
        return movie;
    }

    private static void Require(bool valid)
    {
        if (!valid) throw new InvalidDataException("无效的 MP4 字幕索引。");
    }

    private static uint U32(ReadOnlyMemory<byte> b, int i)
    {
        Require(i >= 0 && i <= b.Length - 4);
        return BinaryPrimitives.ReadUInt32BigEndian(b.Span[i..]);
    }

    private static long I64(ReadOnlyMemory<byte> b, int i)
    {
        Require(i >= 0 && i <= b.Length - 8);
        return BinaryPrimitives.ReadInt64BigEndian(b.Span[i..]);
    }

    private static int VersionOffset(ReadOnlyMemory<byte> b) => (U32(b, 0) >> 24) switch
    {
        0 => 12, 1 => 20, _ => throw new InvalidDataException()
    };

    private static (string Type, int Skip, long Extent) Header(ReadOnlyMemory<byte> bytes, long available)
    {
        Require(bytes.Length >= 8);
        uint size = U32(bytes, 0);
        int skip = size == 1 ? 16 : 8;
        long extent = size switch { 0 => available, 1 => I64(bytes, 8), _ => size };
        Require(extent >= skip && extent <= available);
        return (Encoding.ASCII.GetString(bytes.Span.Slice(4, 4)), skip, extent);
    }

    private readonly record struct Box(string Type, ReadOnlyMemory<byte> Body);
    private static List<Box> Children(ReadOnlyMemory<byte> bytes)
    {
        var boxes = new List<Box>();
        while (!bytes.IsEmpty)
        {
            Require(boxes.Count < 1024);
            var (type, skip, extent) = Header(bytes, bytes.Length);
            boxes.Add(new(type, bytes.Slice(skip, (int)extent - skip)));
            bytes = bytes[(int)extent..];
        }
        return boxes;
    }

    private static ReadOnlyMemory<byte> Find(List<Box> boxes, string type) =>
        boxes.FirstOrDefault(b => b.Type == type).Body;

    private static int Rows(ReadOnlyMemory<byte> box, int width)
    {
        int count = checked((int)U32(box, 4));
        Require(count is > 0 and <= MaxSamples && box.Length == 8 + count * width);
        return count;
    }

    private static string Language(uint bits)
    {
        string code = new(Enumerable.Range(0, 3).Select(i => (char)(96 + ((bits >> (10 - i * 5)) & 31))).ToArray());
        return code switch
        {
            "zho" or "chi" => "中文", "eng" => "英语", "jpn" => "日语", "kor" => "韩语",
            "fra" or "fre" => "法语", "spa" => "西班牙语", "deu" or "ger" => "德语",
            "und" => "未标注语言", _ => code.All(char.IsAsciiLetterLower) ? code : "未标注语言"
        };
    }

    // Support a single continuous edit, optionally preceded by an empty lead-in.
    private static (double Shift, double End) Edit(List<Box> boxes, uint movieScale, uint scale)
    {
        var edits = Find(boxes, "edts");
        if (edits.IsEmpty) return (0, double.PositiveInfinity);
        var list = Find(Children(edits), "elst");
        bool wide = VersionOffset(list) == 20;
        int width = wide ? 20 : 12;
        int rows = Rows(list, width);
        Require(rows <= 2);
        double delay = 0;
        for (int i = 0; i < rows; i++)
        {
            int p = 8 + i * width;
            long duration = wide ? I64(list, p) : U32(list, p);
            long start = wide ? I64(list, p + 8) : unchecked((int)U32(list, p + 4));
            Require(duration >= 0 && U32(list, p + width - 4) == 65536);
            if (i == rows - 1)
            {
                Require(start >= 0);
                return (delay - (double)start / scale, delay + (double)duration / movieScale);
            }
            Require(start == -1);
            delay = (double)duration / movieScale;
        }
        throw new InvalidDataException();
    }

    private Track? ParseTrack(ReadOnlyMemory<byte> raw, uint movieScale, List<(long Start, long End)> data, int limit)
    {
        var track = Children(raw);
        var media = Children(Find(track, "mdia"));
        uint handler = U32(Find(media, "hdlr"), 8);
        if (handler is not (0x7362746c or 0x73756274 or 0x74657874)) return null; // sbtl, subt, text
        var table = Children(Find(Children(Find(media, "minf")), "stbl"));
        var desc = Find(table, "stsd");
        if (U32(desc, 4) != 1 || U32(desc, 12) != 0x74783367 || !Find(table, "ctts").IsEmpty) return null;
        var mdhd = Find(media, "mdhd");
        int field = VersionOffset(mdhd);
        uint scale = U32(mdhd, field);
        Require(scale != 0);
        string language = Language(U32(mdhd, field + (field == 12 ? 8 : 12)) >> 16);
        var (shift, end) = Edit(track, movieScale, scale);

        var sizes = Find(table, "stsz");
        uint fixedSize = U32(sizes, 4);
        int count = checked((int)U32(sizes, 8));
        Require(count > 0 && count <= limit && sizes.Length == (fixedSize == 0 ? 12 + count * 4 : 12));
        var times = Find(table, "stts");
        int runs = Rows(times, 8);
        var mapping = Find(table, "stsc");
        int maps = Rows(mapping, 12);
        var offsets = Find(table, "stco");
        bool wide = offsets.IsEmpty;
        if (wide) offsets = Find(table, "co64");
        int chunks = Rows(offsets, wide ? 8 : 4);
        Require(U32(mapping, 8) == 1 && chunks <= count && maps <= chunks && runs <= count);
        var samples = new List<Sample>();
        int sample = 0, map = 0, run = 0;
        uint left = 0, delta = 0;
        long time = 0;
        for (int chunk = 1; chunk <= chunks; chunk++)
        {
            long offset = wide ? I64(offsets, 8 * chunk) : U32(offsets, 4 + 4 * chunk);
            if (map + 1 < maps && U32(mapping, 20 + map * 12) == chunk) map++;
            uint entries = U32(mapping, 12 + map * 12);
            Require(entries > 0 && entries <= count - sample && U32(mapping, 16 + map * 12) == 1);
            for (int j = 0; j < entries; j++, sample++)
            {
                if (left == 0)
                {
                    Require(run < runs);
                    left = U32(times, 8 + run * 8);
                    delta = U32(times, 12 + run * 8);
                    Require(left > 0 && left <= count - sample);
                    run++;
                }
                left--;
                uint bytes = fixedSize == 0 ? U32(sizes, 12 + sample * 4) : fixedSize;
                Require(bytes <= 131072 && data.Any(m => offset >= m.Start && offset <= m.End - bytes));
                double start = shift + (double)time / scale;
                time += delta;
                double stop = Math.Min(end, shift + (double)time / scale);
                if (bytes > 2 && stop > Math.Max(0, start))
                    samples.Add(new(Math.Max(0, start), stop, offset, (int)bytes));
                offset += bytes;
            }
        }
        Require(sample == count && run == runs && left == 0 && map == maps - 1);
        return samples.Count == 0 ? null : new Track(this, language, samples);
    }

    internal readonly record struct Sample(double Start, double End, long Offset, int Size);

    internal sealed class Track(Mp4Captions movie, string language, List<Sample> samples)
    {
        public string Language => language;
        public int Count => samples.Count;

        public Sample? At(double seconds, double lookAhead = 0)
        {
            int lo = 0, hi = samples.Count;
            while (lo < hi)
            {
                int mid = (lo + hi) / 2;
                if (samples[mid].End <= seconds) lo = mid + 1;
                else hi = mid;
            }
            return lo < samples.Count && samples[lo].Start <= seconds + lookAhead ? samples[lo] : null;
        }

        public async Task<string> Text(Sample sample, CancellationToken cancel)
        {
            var bytes = await movie.Read(sample.Offset, sample.Size, cancel);
            Require(bytes.Length == sample.Size);
            int length = BinaryPrimitives.ReadUInt16BigEndian(bytes);
            Require(length <= bytes.Length - 2);
            var text = bytes.AsSpan(2, length);
            if (text.StartsWith(new byte[] { 0xfe, 0xff })) return new UnicodeEncoding(true, false, true).GetString(text[2..]);
            if (text.StartsWith(new byte[] { 0xff, 0xfe })) return new UnicodeEncoding(false, false, true).GetString(text[2..]);
            return new UTF8Encoding(false, true).GetString(text).TrimStart('\uFEFF');
        }
    }
}
