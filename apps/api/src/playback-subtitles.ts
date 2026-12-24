import { setTimeout as delay } from "node:timers/promises";
import type { PlaybackSubtitle } from "@wwpdw/shared";

// The page is the Media Assets row, never the work shared by several edits.
const keyPattern = /^notion-page-([a-f0-9-]{32,36})-media-asset-([a-f0-9]{32})$/i;
const languages = new Set(["zh-Hans", "zh-Hant", "en", "ja", "zh-Hans-x-en", "zh-Hant-x-en"]);

export function subtitlePage(assetKey: string, title: string) {
  return /软字幕|軟字幕|\bsoftsub\b/i.test(title) ? keyPattern.exec(assetKey)?.[2] : undefined;
}

export function checkVtt(text: string) {
  if (!text.startsWith("WEBVTT\n\n") || Buffer.byteLength(text) > 240_000) throw Error("Invalid WebVTT header or size");
  let previous = -1;
  for (const cue of text.slice(8).trim().split(/\n{2,}/)) {
    const [times, ...lines] = cue.split("\n");
    const pair = times.split(" --> ");
    if (pair.length !== 2 || !lines.join("").trim() || lines.some(line => line.includes("-->"))) throw Error("Invalid WebVTT cue");
    const [start, end] = pair.map(time => {
      if (!/^\d{2}:[0-5]\d:[0-5]\d\.\d{3}$/.test(time)) throw Error("Invalid WebVTT time");
      const [h,m,s] = time.split(":").map(Number);
      return h * 3600 + m * 60 + s;
    });
    if (start < previous || end <= start) throw Error("Invalid WebVTT timeline");
    previous = start;
  }
}

export function subtitleBlock(assetKey: string, language: string, vtt: string) {
  if (!keyPattern.test(assetKey) || !languages.has(language)) throw Error("Invalid subtitle binding");
  checkVtt(vtt);
  const chunks = vtt.match(/[\s\S]{1,950}/gu)!;
  if (chunks.length > 100) throw Error("Track too large for a single Notion code block");
  const text = (content: string) => ({type: "text" as const, text: {content}});
  return {type: "code" as const, code: {
    language: "plain text" as const,
    caption: [text(`wwp-webvtt:v1 ${assetKey} ${language}`)],
    rich_text: chunks.map(text)
  }};
}

type Span = {plain_text: string};
type Code = {caption: Span[]; rich_text: Span[]};
export function readSubtitleBlocks(assetKey: string, codes: Code[]) {
  const tracks: PlaybackSubtitle[] = [];
  const prefix = `wwp-webvtt:v1 ${assetKey} `;
  for (const code of codes) {
    const caption = code.caption.map(item => item.plain_text).join("");
    if (!caption.startsWith(prefix)) continue;
    const language = caption.slice(prefix.length);
    if (!languages.has(language) || tracks.some(t => t.language === language)) continue;
    const vtt = code.rich_text.map(item => item.plain_text).join("").replace(/\r\n?/g, "\n");
    try { checkVtt(vtt); } catch { continue; }
    tracks.push({language, vtt});
  }
  return tracks.length ? tracks : undefined;
}

// Subtitle failures must never fail an already paid playback or trigger a second charge.
export async function playbackSubtitles(source: {
  subtitles?(page: string, key: string): Promise<PlaybackSubtitle[] | undefined>
}, assetKey: string, title: string) {
  const page = subtitlePage(assetKey, title);
  if (!page || !source.subtitles) return;
  const timeout = new AbortController();
  try {
    return await Promise.race([
      source.subtitles(page, assetKey),
      delay(8000, undefined, { signal: timeout.signal })
    ]);
  } catch { return undefined; }
  finally { timeout.abort(); }
}
