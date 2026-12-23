import path from "node:path";
import { encodeChaptersCaption } from "../../packages/shared/src/chapters.ts";

export const SUPPORTED_VIDEO_EXTENSIONS = new Set([".mp4", ".m4v", ".mov", ".mkv", ".ts", ".webm"]);

export function parseEpisodeNumberFromFilename(filename) {
  const stem = path.basename(filename, path.extname(filename)).trim();
  const patterns = [
    /(?:\u7b2c\s*0*(\d{1,4})\s*[\u96c6\u8bdd\u671f\u6bb5\u56de])/,
    /(?:^|[\s._\-\/[(\uff08])(?:ep|e|episode|part|pt)\s*\.?\s*0*(\d{1,4})(?=$|[\s._\-\/)\]\uff09])/i,
    /(?:^|[\s._\-\[])0*(\d{1,4})(?:$|[\s._\-\]])/,
    /(\d{1,4})$/
  ];
  for (const pattern of patterns) {
    const match = stem.match(pattern);
    if (match) {
      const value = Number(match[1]);
      if (Number.isFinite(value) && value > 0) return value;
    }
  }
  return undefined;
}

export function discoverEpisodeEntries(filePaths) {
  const entries = [];
  const unparsed = [];
  for (const filePath of filePaths) {
    if (path.basename(filePath).startsWith("._")) continue;
    const ext = path.extname(filePath).toLowerCase();
    if (!SUPPORTED_VIDEO_EXTENSIONS.has(ext)) continue;
    const ep = parseEpisodeNumberFromFilename(filePath);
    if (ep === undefined) {
      unparsed.push(filePath);
      continue;
    }
    entries.push({ episodeNumber: ep, filePath, fileName: path.basename(filePath) });
  }
  entries.sort((a, b) => a.episodeNumber - b.episodeNumber || a.fileName.localeCompare(b.fileName));

  const duplicates = [];
  const seen = new Set();
  const unique = [];
  for (const entry of entries) {
    if (seen.has(entry.episodeNumber)) {
      duplicates.push(entry);
      continue;
    }
    seen.add(entry.episodeNumber);
    unique.push(entry);
  }

  const missingEpisodes = [];
  if (unique.length > 0) {
    const first = unique[0].episodeNumber;
    const last = unique[unique.length - 1].episodeNumber;
    for (let ep = first; ep <= last; ep += 1) {
      if (!seen.has(ep)) missingEpisodes.push(ep);
    }
  }

  return { episodes: unique, duplicates, unparsed, missingEpisodes };
}

export function formatEpisodeRangeLabel(startEp, endEp, padWidth = 2) {
  const start = String(startEp).padStart(padWidth, "0");
  const end = String(endEp).padStart(padWidth, "0");
  return startEp === endEp ? `第${start}集` : `第${start}-${end}集`;
}

export function formatSegmentFileName(prefix, startEp, endEp, padWidth = 2) {
  const safePrefix = (prefix || "short-drama")
    .trim()
    .replace(/[<>:"/\\|?*\x00-\x1f]+/g, "_")
    .replace(/\s+/g, "_")
    .slice(0, 64) || "short-drama";
  const start = String(startEp).padStart(padWidth, "0");
  const end = String(endEp).padStart(padWidth, "0");
  return startEp === endEp
    ? `${safePrefix}_ep${start}.mp4`
    : `${safePrefix}_ep${start}-${end}.mp4`;
}

/**
 * Plans incremental segments from discovered episodes + optional prior manifest.
 *
 * tailPolicy:
 * - "append-if-large" (default): keep prior tail untouched when priorTail.count >= minTailKeep;
 *   otherwise mark prior tail for replacement and merge its episodes with new episodes.
 * - "always-append": never replace any published segment; only pack newly arrived episodes.
 * - "merge-tail": always replace an incomplete prior tail and repack from its startEpisode.
 */
export function planShortDramaSegments(episodes, options = {}) {
  const segmentSize = Math.max(1, Math.floor(Number(options.segmentSize ?? 25)));
  const minTailKeep = Math.max(1, Math.floor(Number(options.minTailKeep ?? 10)));
  const tailPolicy = options.tailPolicy ?? "append-if-large";
  const previousSegments = Array.isArray(options.previousSegments) ? options.previousSegments : [];
  const prefix = options.prefix ?? "short-drama";

  const sortedEpisodes = [...episodes].sort((a, b) => a.episodeNumber - b.episodeNumber);
  const maxEp = sortedEpisodes.at(-1)?.episodeNumber ?? 1;
  const padWidth = Math.max(2, String(maxEp).length);

  const keptSegments = [];
  const replacedSegments = [];
  const coveredEpisodes = new Set();

  const sortedPrev = [...previousSegments].sort((a, b) => a.startEpisode - b.startEpisode);
  for (let idx = 0; idx < sortedPrev.length; idx += 1) {
    const seg = sortedPrev[idx];
    const isLastPrev = idx === sortedPrev.length - 1;
    const count = seg.episodeCount ?? (seg.endEpisode - seg.startEpisode + 1);
    const isFull = seg.status === "full" || count >= segmentSize;
    const hasNewAfter = sortedEpisodes.some((ep) => ep.episodeNumber > seg.endEpisode);

    const shouldReplaceTail =
      isLastPrev &&
      !isFull &&
      hasNewAfter &&
      (tailPolicy === "merge-tail" || (tailPolicy === "append-if-large" && count < minTailKeep));

    if (shouldReplaceTail) {
      // Ensure we actually have the source episodes to rebuild this tail; otherwise keep it safely.
      const canRebuild = sortedEpisodes.some((ep) => ep.episodeNumber >= seg.startEpisode && ep.episodeNumber <= seg.endEpisode);
      if (canRebuild) {
        replacedSegments.push({ ...seg, action: "replace" });
        continue;
      }
    }

    keptSegments.push({ ...seg, action: "keep" });
    for (let ep = seg.startEpisode; ep <= seg.endEpisode; ep += 1) {
      coveredEpisodes.add(ep);
    }
  }

  const pendingEpisodes = sortedEpisodes.filter((ep) => !coveredEpisodes.has(ep.episodeNumber));
  const createdSegments = [];

  for (let offset = 0; offset < pendingEpisodes.length; offset += segmentSize) {
    const slice = pendingEpisodes.slice(offset, offset + segmentSize);
    const startEpisode = slice[0].episodeNumber;
    const endEpisode = slice[slice.length - 1].episodeNumber;
    const status = slice.length >= segmentSize ? "full" : "tail";
    const label = formatEpisodeRangeLabel(startEpisode, endEpisode, padWidth);
    const fileName = formatSegmentFileName(prefix, startEpisode, endEpisode, padWidth);
    createdSegments.push({
      action: "create",
      status,
      startEpisode,
      endEpisode,
      episodeCount: slice.length,
      label,
      fileName,
      episodes: slice
    });
  }

  return {
    segmentSize,
    tailPolicy,
    minTailKeep,
    keptSegments,
    replacedSegments,
    createdSegments,
    allSegments: [...keptSegments, ...createdSegments].sort((a, b) => a.startEpisode - b.startEpisode)
  };
}

export function buildChaptersFromDurations(episodesWithDuration) {
  const chapters = [];
  let cursor = 0;
  for (const item of episodesWithDuration) {
    const duration = Math.max(0.1, Number(item.durationSeconds) || 0.1);
    const startSeconds = Math.round(cursor * 10) / 10;
    cursor += duration;
    const endSeconds = Math.round(cursor * 10) / 10;
    chapters.push({
      episodeNumber: item.episodeNumber,
      startSeconds,
      endSeconds,
      ...(item.title ? { title: item.title } : {})
    });
  }
  return {
    chapters,
    totalDurationSeconds: Math.round(cursor * 10) / 10
  };
}

export function buildSegmentNotionCaption(label, chapters) {
  const directive = encodeChaptersCaption(chapters);
  if (!directive) return label;
  return `${label}\n${directive}`;
}

export function buildFfmetadataChapters(chapters) {
  const lines = [";FFMETADATA1"];
  for (const ch of chapters) {
    const startMs = Math.max(0, Math.round(ch.startSeconds * 1000));
    const endMs = Math.max(startMs + 100, Math.round((ch.endSeconds ?? ch.startSeconds + 1) * 1000));
    const title = (ch.title || `第${ch.episodeNumber}集`).replace(/([=;#\\\n])/g, "\\$1");
    lines.push("[CHAPTER]");
    lines.push("TIMEBASE=1/1000");
    lines.push(`START=${startMs}`);
    lines.push(`END=${endMs}`);
    lines.push(`title=${title}`);
  }
  return `${lines.join("\n")}\n`;
}

export function canLosslessConcat(probes) {
  if (!probes.length) return false;
  const first = probes[0];
  if (!first.videoCodec || !first.width || !first.height) return false;
  const webSafeVideo = ["h264", "hevc"].includes(first.videoCodec.toLowerCase());
  const webSafeAudio = !first.audioCodec || first.audioCodec.toLowerCase() === "aac";
  if (!webSafeVideo || !webSafeAudio) return false;

  return probes.every((p) => (
    p.videoCodec?.toLowerCase() === first.videoCodec.toLowerCase() &&
    p.width === first.width &&
    p.height === first.height &&
    (p.pixFmt ?? "") === (first.pixFmt ?? "") &&
    (p.audioCodec?.toLowerCase() ?? "") === (first.audioCodec?.toLowerCase() ?? "") &&
    (p.audioSampleRate ?? 0) === (first.audioSampleRate ?? 0) &&
    (p.audioChannels ?? 0) === (first.audioChannels ?? 0)
  ));
}

export function detectOrientationFromProbes(probes) {
  const first = probes.find((p) => p.width > 0 && p.height > 0);
  if (!first) return undefined;
  return first.height > first.width ? "portrait" : "landscape";
}
