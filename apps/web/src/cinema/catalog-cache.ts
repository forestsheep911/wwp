import type { ResultWithCache } from "./types";

// A cache hit can describe availability, but opening media always needs a fresh URL.
export function catalogSnapshot(result: ResultWithCache): ResultWithCache {
  const top = result.cache?.playbackUrl
    ? { ...result, cache: { ...result.cache, playbackUrl: undefined } }
    : result;
  if (!top.variants?.some(variant => variant.cache?.playbackUrl)) return top;
  return {
    ...top,
    variants: top.variants.map(variant => variant.cache?.playbackUrl
      ? { ...variant, cache: { ...variant.cache, playbackUrl: undefined } }
      : variant)
  };
}
