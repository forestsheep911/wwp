import { createHash } from "node:crypto";
import type { CacheAsset, CacheJob, CacheStatus } from "@wwpdw/shared";
import { addDays, cacheAssetIdleTtlDays, isFreshReady } from "./jobs.js";

export type CacheAssetOwner = { assetKey: string; id?: string; attemptId?: string };

export class CacheJobOwnershipError extends Error {
  constructor() {
    super("Cache job attempt no longer owns this asset.");
    this.name = "CacheJobOwnershipError";
  }
}

const stage: Record<CacheStatus, number> = {
  queued: 0, fetching: 1, downloading: 2, uploading: 3, processing: 4, ready: 5, failed: 5
};

function mayAdvance(current: CacheStatus, next: CacheStatus) {
  if (current === "ready" || current === "failed") return next === current;
  return stage[next] >= stage[current];
}

export function assetOwnedByJob(asset: CacheAsset | undefined, job: CacheAssetOwner): asset is CacheAsset {
  return Boolean(asset && asset.assetKey === job.assetKey && asset.jobId === job.id && asset.attemptId === job.attemptId);
}

export function maySaveJobAttempt(current: CacheJob | undefined, next: CacheJob, publishedAsset?: CacheAsset) {
  return Boolean(current && current.id === next.id && current.assetKey === next.assetKey
    && current.attemptId === next.attemptId && (mayAdvance(current.status, next.status)
      // Media publication is authoritative if a duplicate worker failed before the ready job write.
      || (next.status === "ready" && publishedAsset?.status === "ready" && publishedAsset.playbackUrl && assetOwnedByJob(publishedAsset, next))));
}

// The updater is synchronous and may run again after a storage CAS conflict.
export function ownedAssetUpdate(current: CacheAsset | undefined, job: CacheAssetOwner, update: (asset: CacheAsset) => CacheAsset | undefined) {
  if (!assetOwnedByJob(current, job)) return undefined;
  const next = update(structuredClone(current));
  if (!next) return undefined;
  if (!assetOwnedByJob(next, job)) throw new Error("A cache job update cannot change asset ownership.");
  return mayAdvance(current.status, next.status) ? next : undefined;
}

export function playedAssetUpdate(current: CacheAsset, expected: CacheAsset, playedAt: Date) {
  if (!isFreshReady(current) || current.playbackUrl !== expected.playbackUrl) return undefined;
  const previousPlayedAt = new Date(current.lastPlayedAt ?? "").getTime();
  const effectivePlayedAt = new Date(Math.max(playedAt.getTime(), Number.isFinite(previousPlayedAt) ? previousPlayedAt : 0));
  return {
    ...current,
    lastPlayedAt: effectivePlayedAt.toISOString(),
    expiresAt: addDays(effectivePlayedAt, cacheAssetIdleTtlDays()).toISOString(),
    media: current.media?.contentLength ? current.media : expected.media
  };
}

export function cacheJobAttemptKey(job: Pick<CacheJob, "id" | "attemptId">) {
  return createHash("sha256").update(JSON.stringify([job.id, job.attemptId ?? null])).digest("hex").slice(0, 32);
}
