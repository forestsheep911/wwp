import type { PlaybackLine } from "@wwpdw/shared";

export const playbackLineStorageKey = "wwpdw-playback-line";

export function readPlaybackLine(): PlaybackLine {
  try {
    const stored = localStorage.getItem(playbackLineStorageKey);
    return stored === "international" ? "international" : "domestic";
  } catch {
    return "domestic";
  }
}

export function writePlaybackLine(line: PlaybackLine): boolean {
  try {
    localStorage.setItem(playbackLineStorageKey, line);
    return true;
  } catch {
    return false;
  }
}

export function playbackLineLabel(line: PlaybackLine) {
  return line === "domestic" ? "国内" : "国际";
}
