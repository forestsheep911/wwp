import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import local.wwp.cinema.SubtitleTrack;

class SubtitleChecks {
    static SubtitleTrack parse(byte[] bytes) {
        return SubtitleTrack.Companion.read(new ByteArrayInputStream(bytes));
    }

    static void check(boolean condition) {
        if (!condition) throw new AssertionError();
    }

    static void reject(byte[] data) {
        try { parse(data); throw new AssertionError("Invalid track accepted"); }
        catch (Exception expected) { }
    }

    public static void main(String[] args) {
        var srt = parse(("\uFEFF1\r\n00:00:03,100 --> 00:00:05,000\r\n<i>第二行</i>\r\n\r\n" +
            "2\r\n00:00:01,000 --> 00:00:08,000\r\n第一行\r\nA &amp; B").getBytes(StandardCharsets.UTF_8));
        check(srt.textAt(999).isEmpty());
        check(srt.textAt(3100).equals("第一行\nA & B\n第二行"));
        check(srt.textAt(5000).equals("第一行\nA & B"));
        check(srt.textAt(8000).isEmpty());
        check(srt.textAt(1000).equals(srt.textAt(3099)));
        var vtt = parse(("WEBVTT\n\nNOTE hidden\n00:00.000 --> 00:10.000\nignored\n\n" +
            "id\n00:02.000 --> 00:03.500 align:start\n字幕").getBytes(StandardCharsets.UTF_16));
        check(vtt.textAt(2000).equals("字幕") && vtt.textAt(3500).isEmpty());
        reject("00:02.000 --> 00:01.000\ninvalid".getBytes(StandardCharsets.UTF_8));
        reject(new byte[] {(byte)0xff});
        reject(new byte[8 * 1024 * 1024 + 1]);
        System.out.println("SRT, WebVTT, UTF-16, overlapping cues, backward seek and invalid input passed");
    }
}
