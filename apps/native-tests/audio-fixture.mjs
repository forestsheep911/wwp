import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

// Keep the bundled sample untouched. Language tags exercise AVFoundation selection
// without playing tones on a developer's speakers during UI tests.
export function dualAudioSample(subtitles = false, loops = 1, languages = ["eng", "jpn"]) {
  return multiAudioSample(subtitles, loops, languages);
}

export function multiAudioSample(subtitles, loops, languages) {
  const root = mkdtempSync(join(tmpdir(), "wwp-audio-"));
  try {
    const output = join(root, "dual.mp4");
    const source = fileURLToPath(new URL("../apple/WWP/scene1.mp4", import.meta.url));
    const inputs = [], streams = [];
    if (subtitles) {
      for (const [language, text] of [["zho", "测试片内中文字幕"], ["eng", "English subtitle track"]]) {
        const file = join(root, language + ".srt");
        writeFileSync(file, "1\n00:00:00,100 --> 00:00:23,900\n" + text + "\n");
        inputs.push("-i", file);
      }
      streams.push("-map", "2:s", "-map", "3:s", "-c:s", "mov_text",
        "-metadata:s:s:0", "language=zho", "-metadata:s:s:1", "language=eng",
        "-disposition:s:0", "0", "-disposition:s:1", "0");
    }
    execFileSync("ffmpeg", [
      "-nostdin", "-loglevel", "error", "-n", "-stream_loop", String(loops - 1), "-i", source,
      "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", ...inputs,
      "-map", "0:v", ...languages.flatMap(() => ["-map", "1:a"]), ...streams, "-t", String(24 * loops),
      "-c:v", "copy", "-c:a", "aac",
      ...languages.flatMap((language, index) => [
        "-metadata:s:a:" + index, "language=" + language,
        "-disposition:a:" + index, language === "eng" ? "default" : "0"
      ]),
      "-movflags", "+faststart", output
    ], { timeout: 30000, windowsHide: true });
    return readFileSync(output);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

// Cross the hour boundary in a few seconds by seeking to the last half minute.
// The clip is generated on demand, without large checked-in assets or audible sound.
export function hourSample({ timecode = false, seconds = 3624 } = {}) {
  // Twelve bars encode whole presentation seconds, least significant bit first.
  const bars = timecode ? ["-vf", [
    "drawbox=x=20:y=34:w=120:h=22:c=black:t=fill",
    ...Array.from({length:12}, (_, bit) =>
      `drawbox=x=${20 + bit * 10}:y=34:w=10:h=22:c=white:t=fill:enable='mod(floor(t/${2 ** bit}),2)'`)
  ].join(",")] : [];
  const root = mkdtempSync(join(tmpdir(), "wwp-hour-"));
  try {
    const output = join(root, "hour.mp4");
    execFileSync("ffmpeg", [
      "-nostdin", "-loglevel", "error", "-n", "-f", "lavfi", "-i",
      `testsrc2=size=160x90:rate=4:duration=${seconds}`, ...bars, "-c:v", "libx264", "-preset", "veryfast",
      "-crf", "35", "-threads", "2", "-g", "8", "-pix_fmt", "yuv420p", "-movflags", "+faststart", output
    ], { timeout: 60000, windowsHide: true });
    return readFileSync(output);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
