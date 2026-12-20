export interface MediaVariantChapter {
  episodeNumber: number;
  title?: string;
  startSeconds: number;
  endSeconds?: number;
}

export interface ChapterCapableVariant {
  assetKey: string;
  label: string;
  metadata?: {
    episodeNumber?: number;
    episodeEndNumber?: number;
    chapters?: MediaVariantChapter[];
  };
  cache?: {
    status?: string;
  };
}

export interface WorkEpisodeTarget<TVariant extends ChapterCapableVariant = ChapterCapableVariant> {
  id: string;
  variantAssetKey: string;
  variant: TVariant;
  episodeNumber?: number;
  label: string;
  startSeconds?: number;
  endSeconds?: number;
  isChapter: boolean;
}

/** Identify an explicitly labelled main-episode range without inventing chapter timings. */
export function episodeRangeFromLabel(label: string): { start: number; end: number } | undefined {
  const text = label.normalize("NFKC");
  if (/番外|花絮|特辑|特輯|\b(?:extra|special)\b/i.test(text)) return undefined;
  const match = text.match(/第\s*(\d{1,4})\s*[-~–—至到]\s*(\d{1,4})\s*[集话話]/u);
  if (!match) return undefined;
  const start = Number(match[1]);
  const end = Number(match[2]);
  return start > 0 && end >= start ? { start, end } : undefined;
}

function formatCompactSeconds(seconds: number): string {
  const safe = Math.max(0, Math.round(seconds * 10) / 10);
  return Number.isInteger(safe) ? String(safe) : safe.toFixed(1);
}

export function encodeChaptersCaption(chapters: readonly MediaVariantChapter[]): string {
  if (!chapters.length) return "";
  const sorted = [...chapters]
    .filter((ch) => Number.isFinite(ch.episodeNumber) && ch.episodeNumber > 0 && Number.isFinite(ch.startSeconds) && ch.startSeconds >= 0)
    .sort((a, b) => a.episodeNumber - b.episodeNumber || a.startSeconds - b.startSeconds);
  if (!sorted.length) return "";
  const tokens = sorted.map((ch) => {
    const start = formatCompactSeconds(ch.startSeconds);
    const range = ch.endSeconds !== undefined && Number.isFinite(ch.endSeconds) && ch.endSeconds > ch.startSeconds
      ? `${start}-${formatCompactSeconds(ch.endSeconds)}`
      : start;
    const cleanTitle = ch.title?.trim().replace(/[,|:\r\n]+/g, " ").trim();
    const isDefaultTitle = !cleanTitle || cleanTitle === `第${ch.episodeNumber}集` || cleanTitle === `第 ${ch.episodeNumber} 集` || cleanTitle === `EP${ch.episodeNumber}`;
    return isDefaultTitle ? `${ch.episodeNumber}:${range}` : `${ch.episodeNumber}:${range}|${cleanTitle}`;
  });
  return `wwp-chapters:v1 ${tokens.join(",")}`;
}

function parseClockTimestamp(raw: string): number | undefined {
  const parts = raw.trim().split(":").map((part) => Number(part));
  if (parts.some((n) => !Number.isFinite(n) || n < 0)) return undefined;
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  return undefined;
}

export function parseChaptersFromText(text: string | undefined | null): MediaVariantChapter[] | undefined {
  if (typeof text !== "string" || !text.trim()) return undefined;
  const trimmed = text.trim();

  // 1. Compact format: wwp-chapters:v1 1:0-138,2:138-281
  const v1Match = trimmed.match(/wwp-chapters:v1\s+([^\r\n]+)/i);
  if (v1Match) {
    const parsed: MediaVariantChapter[] = [];
    for (const token of v1Match[1].split(",")) {
      const item = token.trim();
      if (!item) continue;
      const m = item.match(/^(\d+):(\d+(?:\.\d+)?)(?:-(\d+(?:\.\d+)?))?(?:\|(.+))?$/);
      if (!m) continue;
      const episodeNumber = Number(m[1]);
      const startSeconds = Number(m[2]);
      const endSeconds = m[3] !== undefined ? Number(m[3]) : undefined;
      const title = m[4]?.trim() || undefined;
      if (episodeNumber > 0 && Number.isFinite(startSeconds) && startSeconds >= 0) {
        parsed.push({
          episodeNumber,
          startSeconds,
          ...(endSeconds !== undefined && Number.isFinite(endSeconds) && endSeconds > startSeconds ? { endSeconds } : {}),
          ...(title ? { title } : {})
        });
      }
    }
    return normalizeChapters(parsed);
  }

  // 2. JSON format: wwp-chapters:json [...]
  const jsonMatch = trimmed.match(/wwp-chapters:json\s+(\[[\s\S]*?\])/i);
  if (jsonMatch) {
    try {
      const rawList = JSON.parse(jsonMatch[1]) as Array<Record<string, unknown>>;
      if (Array.isArray(rawList)) {
        const parsed: MediaVariantChapter[] = [];
        for (const item of rawList) {
          const ep = Number(item.episodeNumber ?? item.ep);
          const start = Number(item.startSeconds ?? item.start ?? item.s);
          const endRaw = item.endSeconds ?? item.end ?? item.e;
          const end = endRaw !== undefined ? Number(endRaw) : undefined;
          const title = typeof item.title === "string" && item.title.trim() ? item.title.trim() : undefined;
          if (Number.isFinite(ep) && ep > 0 && Number.isFinite(start) && start >= 0) {
            parsed.push({
              episodeNumber: Math.floor(ep),
              startSeconds: start,
              ...(end !== undefined && Number.isFinite(end) && end > start ? { endSeconds: end } : {}),
              ...(title ? { title } : {})
            });
          }
        }
        return normalizeChapters(parsed);
      }
    } catch {
      // Ignore malformed JSON.
    }
  }

  // 3. Human-written timestamp lines (at least 2 episodes): "第1集 00:00" or "EP01 02:18"
  const lines = trimmed.split(/\r?\n/);
  const lineChapters: MediaVariantChapter[] = [];
  for (const line of lines) {
    const m =
      line.match(/(?:\u7b2c\s*0*(\d{1,4})\s*[\u96c6\u8bdd\u671f\u6bb5]|(?:ep|e|episode)\s*\.?\s*0*(\d{1,4}))\s*[-:\s]+\s*(\d{1,2}:\d{2}(?::\d{2})?)/i) ??
      line.match(/^(\d{1,2}:\d{2}(?::\d{2})?)\s*[-:\s]+\s*(?:\u7b2c\s*0*(\d{1,4})\s*[\u96c6\u8bdd\u671f\u6bb5]|(?:ep|e|episode)\s*\.?\s*0*(\d{1,4}))/i);
    if (!m) continue;
    const isTimestampFirst = m[1]?.includes(":");
    const ep = Number(isTimestampFirst ? (m[2] ?? m[3]) : (m[1] ?? m[2]));
    const seconds = parseClockTimestamp(isTimestampFirst ? m[1] : m[3]);
    if (Number.isFinite(ep) && ep > 0 && seconds !== undefined) {
      lineChapters.push({ episodeNumber: ep, startSeconds: seconds });
    }
  }
  if (lineChapters.length >= 2) {
    return normalizeChapters(lineChapters);
  }

  return undefined;
}

function normalizeChapters(chapters: MediaVariantChapter[]): MediaVariantChapter[] | undefined {
  if (!chapters.length) return undefined;
  const byEpisode = new Map<number, MediaVariantChapter>();
  for (const ch of chapters) {
    if (!byEpisode.has(ch.episodeNumber)) {
      byEpisode.set(ch.episodeNumber, ch);
    }
  }
  const sorted = [...byEpisode.values()].sort(
    (a, b) => a.episodeNumber - b.episodeNumber || a.startSeconds - b.startSeconds
  );
  // Fill missing endSeconds from next chapter's startSeconds when monotonically increasing.
  return sorted.map((ch, idx) => {
    if (ch.endSeconds !== undefined) return ch;
    const next = sorted[idx + 1];
    if (next && next.startSeconds > ch.startSeconds) {
      return { ...ch, endSeconds: next.startSeconds };
    }
    return ch;
  });
}

export function findEpisodeAtTime(
  chapters: readonly MediaVariantChapter[] | undefined,
  currentSeconds: number
): MediaVariantChapter | undefined {
  if (!chapters?.length || !Number.isFinite(currentSeconds) || currentSeconds < 0) {
    return undefined;
  }
  let match: MediaVariantChapter | undefined;
  for (const ch of chapters) {
    if (currentSeconds + 0.35 >= ch.startSeconds) {
      match = ch;
    } else {
      break;
    }
  }
  return match ?? chapters[0];
}

export function expandWorkEpisodes<TVariant extends ChapterCapableVariant>(
  variants: readonly TVariant[] | undefined
): Array<WorkEpisodeTarget<TVariant>> {
  if (!variants?.length) return [];
  const items: Array<{ target: WorkEpisodeTarget<TVariant>; order: number }> = [];

  for (const variant of variants) {
    const chapters = variant.metadata?.chapters;
    if (chapters && chapters.length > 0) {
      for (const ch of chapters) {
        items.push({
          order: items.length,
          target: {
            id: `${variant.assetKey}#ep-${ch.episodeNumber}`,
            variantAssetKey: variant.assetKey,
            variant,
            episodeNumber: ch.episodeNumber,
            label: ch.title || `第 ${ch.episodeNumber} 集`,
            startSeconds: ch.startSeconds,
            endSeconds: ch.endSeconds,
            isChapter: true
          }
        });
      }
    } else {
      const range = episodeRangeFromLabel(variant.label);
      const ep = variant.metadata?.episodeNumber ?? range?.start;
      items.push({
        order: items.length,
        target: {
          id: variant.assetKey,
          variantAssetKey: variant.assetKey,
          variant,
          episodeNumber: ep,
          label: range && range.start === ep && range.end > range.start ? variant.label : ep !== undefined ? `第 ${ep} 集` : variant.label,
          isChapter: false
        }
      });
    }
  }

  const hasEpisodeNumbers = items.some((entry) => entry.target.episodeNumber !== undefined);
  if (hasEpisodeNumbers) {
    items.sort((a, b) => {
      const aEp = a.target.episodeNumber ?? Number.MAX_SAFE_INTEGER;
      const bEp = b.target.episodeNumber ?? Number.MAX_SAFE_INTEGER;
      return aEp - bEp || a.order - b.order;
    });
  }

  return items.map((entry) => entry.target);
}
