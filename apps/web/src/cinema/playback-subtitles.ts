import type Artplayer from "artplayer";
import type { PlaybackSubtitle } from "@wwpdw/shared";

const names = new Map([["zh-Hans", "简体中文"], ["zh-Hant", "繁體中文"], ["en", "English"], ["ja", "日本語"], ["zh-Hans-x-en", "简中＋英文"], ["zh-Hant-x-en", "繁中＋英文"]]);

// Native tracks also work when a mobile browser takes the video fullscreen.
export function installPlaybackSubtitles(art: Artplayer, subtitles: PlaybackSubtitle[] = []) {
  const tracks = subtitles.filter(item => names.has(item.language)).map(({language, vtt}) => {
    const element = document.createElement("track");
    element.kind = "subtitles";
    element.srclang = language;
    element.label = names.get(language)!;
    element.src = URL.createObjectURL(new Blob([vtt], {type: "text/vtt"}));
    art.video.append(element);
    return element;
  });
  if (!tracks.length) return () => {};
  let selected = 0;
  function apply() {
    tracks.forEach((element, index) => {
      element.track.mode = index === selected ? "showing" : "disabled";
    });
  }
  // Keep current cues above Artplayer’s custom timeline while controls are open.
  const position = () => {
    const active = tracks[selected]?.track.activeCues;
    if (!active) return;
    const height = Math.max(art.video.clientHeight, 1);
    const line = art.controls.show ? Math.max(45, 90 - 7200 / height) : 88;
    for (const cue of Array.from(active) as VTTCue[]) {
      cue.snapToLines = false;
      const extraLines = cue.text.split("\n").length - 1;
      cue.line = Math.max(20, line - 10 * extraLines);
    }
  };
  art.video.classList.add("wwp-captioned");
  tracks.forEach(track => track.addEventListener("cuechange", position));
  art.on("control", position);
  art.on("resize", position);
  apply();
  art.video.addEventListener("loadedmetadata", apply);
  art.controls.add({
    name: "soft-subtitles",
    position: "right",
    index: 1,
    html: "字幕",
    selector: [...tracks.map((track, i) => ({ html: track.label, value: i, default: i === 0 })),
      {html: "关闭", value: -1}],
    onSelect(item) {
      selected = Number(item.value);
      apply();
      return "字幕";
    }
  });
  return () => {
    art.off("control", position);
    art.off("resize", position);
    art.video.classList.remove("wwp-captioned");
    art.video.removeEventListener("loadedmetadata", apply);
    for (const track of tracks) {
      track.removeEventListener("cuechange", position);
      track.remove();
      URL.revokeObjectURL(track.src);
    }
    art.controls.remove("soft-subtitles");
  };
}
