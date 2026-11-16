import { randomUUID } from "node:crypto";
import { mkdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import path from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { CacheJobOwnershipError, maySaveJobAttempt, ownedAssetUpdate, playedAssetUpdate, type CacheAssetOwner } from "./job-ownership.js";
import { withLocalStateLock } from "./local-state-lock.js";
import { withMoviePosters, moviePosterCandidates, isCachedPoster } from "./poster-cache.js";
import {
  type CacheAsset,
  type CacheJob,
  type CacheStatus,
  type LocalCacheState,
  type SearchResult,
  emptyCacheState
} from "@wwpdw/shared";
import {
  addDays,
  cacheAssetIdleTtlDays,
  createJob,
  isFreshReady,
  isIdleReadyAsset,
  sourceTraceFromResult
} from "./jobs.js";
import type { CacheStore, CleanupExpiredResult, DeleteCacheEntryInput, DeleteCacheEntryResult } from "./types.js";

const terminalStatuses: CacheStatus[] = ["ready", "failed"];

function jobActivityTime(job: CacheJob) {
  return job.lastRequestedAt ?? job.updatedAt ?? job.createdAt;
}

function cacheAssetActivityTime(asset: CacheAsset) {
  return asset.lastPlayedAt ?? asset.cachedAt ?? asset.lastRequestedAt;
}

function cacheRemovalReason(asset: CacheAsset, now: Date) {
  if (isIdleReadyAsset(asset, now)) {
    return "idle";
  }

  return undefined;
}

export class LocalCacheStore implements CacheStore {
  readonly backend = "local" as const;
  readonly description: string;

  constructor(private readonly statePath: string) {
    this.description = `local:${statePath}`;
  }

  async getHealth() {
    return {
      backend: this.backend,
      statePath: this.statePath
    };
  }

  async listAssets(assetKeys: string[]) {
    const state = await this.readState();
    return Object.fromEntries(
      assetKeys
        .map((assetKey) => [assetKey, state.assets[assetKey]] as const)
        .filter((entry): entry is readonly [string, CacheAsset] => Boolean(entry[1]))
    );
  }

  async listCachedAssets(limit: number) {
    const state = await this.readState();
    return Object.values(state.assets)
      .filter((asset) => isFreshReady(asset))
      .sort((left, right) => cacheAssetActivityTime(right).localeCompare(cacheAssetActivityTime(left)))
      .slice(0, limit);
  }

  async getAsset(assetKey: string) {
    const state = await this.readState();
    return state.assets[assetKey];
  }

  async getJob(jobId: string) {
    const state = await this.readState();
    return state.jobs[jobId];
  }

  async ensureCache(result: SearchResult) {
    return this.updateState((state) => {
      const existingAsset = state.assets[result.assetKey];
      const existingJob = existingAsset?.jobId ? state.jobs[existingAsset.jobId] : undefined;

      if (isFreshReady(existingAsset) && existingJob) {
        existingAsset.lastRequestedAt = new Date().toISOString();
        return { asset: existingAsset, job: existingJob };
      }

      if (existingAsset && existingJob && !terminalStatuses.includes(existingJob.status)) {
        existingAsset.lastRequestedAt = new Date().toISOString();
        return { asset: existingAsset, job: existingJob };
      }

      const job = createJob({
        assetKey: result.assetKey,
        title: result.title,
        source: result.source,
        sourceUrl: result.sourceUrl,
        sourcePageId: result.sourcePageId,
        sourceBreadcrumb: result.sourceBreadcrumb,
        ...sourceTraceFromResult(result)
      });

      const asset: CacheAsset = {
        assetKey: result.assetKey,
        title: result.title,
        source: result.source,
        status: "queued",
        jobId: job.id,
        attemptId: job.attemptId,
        lastRequestedAt: job.createdAt
      };

      state.jobs[job.id] = job;
      state.assets[result.assetKey] = asset;

      return { asset, job };
    });
  }

  async syncQueue() {
    return;
  }

  async listActiveJobs(limit: number) {
    const state = await this.readState();
    return Object.values(state.jobs)
      .filter((job) => !terminalStatuses.includes(job.status))
      .sort((left, right) => left.createdAt.localeCompare(right.createdAt))
      .slice(0, limit);
  }

  async listRecentJobs(limit: number) {
    const state = await this.readState();
    return Object.values(state.jobs)
      .sort((left, right) => jobActivityTime(right).localeCompare(jobActivityTime(left)))
      .slice(0, limit);
  }

  async retryJob(jobId: string, refreshedResult?: SearchResult) {
    return this.updateState((state) => {
      const job = state.jobs[jobId];
      if (!job || job.status !== "failed") {
        return undefined;
      }

      const now = new Date().toISOString();
      const refreshedTrace = refreshedResult ? sourceTraceFromResult(refreshedResult) : undefined;
      const nextJob: CacheJob = {
        ...job,
        attemptId: randomUUID(),
        title: refreshedResult?.title ?? job.title,
        source: refreshedResult?.source ?? job.source,
        sourceUrl: refreshedResult?.sourceUrl ?? job.sourceUrl,
        sourcePageId: refreshedResult?.sourcePageId ?? job.sourcePageId,
        sourceBreadcrumb: refreshedResult?.sourceBreadcrumb ?? job.sourceBreadcrumb,
        sourceMediaBlockId: refreshedTrace?.sourceMediaBlockId ?? job.sourceMediaBlockId,
        sourceMediaAssetPageId: refreshedTrace?.sourceMediaAssetPageId ?? job.sourceMediaAssetPageId,
        status: "queued",
        progress: 0,
        message: "Waiting for a cache worker.",
        updatedAt: now,
        lastRequestedAt: now,
        completedAt: undefined,
        error: undefined,
        resolve: undefined
      };
      const asset: CacheAsset = {
        assetKey: nextJob.assetKey,
        title: nextJob.title,
        source: nextJob.source,
        status: "queued",
        jobId: nextJob.id,
        attemptId: nextJob.attemptId,
        lastRequestedAt: now
      };

      state.jobs[nextJob.id] = nextJob;
      state.assets[nextJob.assetKey] = asset;
      return { job: nextJob, asset };
    });
  }

  async deleteCacheEntry(input: DeleteCacheEntryInput): Promise<DeleteCacheEntryResult> {
    return this.updateState((state) => {
      const job = input.jobId ? state.jobs[input.jobId] : undefined;
      const assetKey = input.assetKey ?? job?.assetKey;
      const asset = assetKey ? state.assets[assetKey] : undefined;
      const jobId = input.jobId ?? asset?.jobId;
      const result: DeleteCacheEntryResult = {
        assetKey,
        jobId,
        deletedAsset: false,
        deletedJob: false,
        deletedBlob: false,
        errors: []
      };

      if (assetKey && asset && (!input.jobId || asset.jobId === input.jobId)) {
        delete state.assets[assetKey];
        result.deletedAsset = true;
      }

      if (jobId && state.jobs[jobId]) {
        delete state.jobs[jobId];
        result.deletedJob = true;
      }

      return result;
    });
  }

  async saveJob(job: CacheJob) {
    await this.updateState((state) => {
      state.jobs[job.id] = job;
    });
  }

  async saveAsset(asset: CacheAsset) {
    await this.updateState((state) => {
      state.assets[asset.assetKey] = asset;
    });
  }

  async saveJobForAttempt(job: CacheJob) {
    return this.updateState((state) => {
      if (!maySaveJobAttempt(state.jobs[job.id], job, state.assets[job.assetKey])) return false;
      state.jobs[job.id] = job;
      return true;
    });
  }

  async updateAssetForJob(job: CacheAssetOwner, update: (asset: CacheAsset) => CacheAsset | undefined) {
    return this.updateState((state) => {
      const next = ownedAssetUpdate(state.assets[job.assetKey], job, update);
      if (next) state.assets[job.assetKey] = next;
      return next;
    });
  }

  async finalizeReadyAsset(job: CacheJob) {
    const cachedAt = new Date().toISOString();
    const asset: CacheAsset = {
      assetKey: job.assetKey,
      title: job.title,
      source: job.source,
      status: "ready",
      jobId: job.id,
      attemptId: job.attemptId,
      playbackUrl: `mock://cached-videos/${encodeURIComponent(job.assetKey)}`,
      expiresAt: addDays(new Date(cachedAt), cacheAssetIdleTtlDays()).toISOString(),
      cachedAt,
      lastRequestedAt: job.createdAt,
      media: {
        checkedAt: new Date().toISOString(),
        contentType: "application/x-wwpdw-mock",
        blobName: `mock://cached-videos/${encodeURIComponent(job.assetKey)}`,
        rangeSupported: false,
        mp4: {
          status: "not_mp4",
          inspectedBytes: 0,
          notes: "Local mock playback does not create a real media blob."
        }
      }
    };

    const published = await this.updateAssetForJob(job, (current) => current.status === "ready" ? current : ({
      ...asset,
      lastRequestedAt: current.lastRequestedAt,
      requestedByMemberId: current.requestedByMemberId,
      requestedByMemberName: current.requestedByMemberName
    }));
    if (!published) throw new CacheJobOwnershipError();
    return published;
  }

  async cacheMoviePosters(result: SearchResult) {
    return result;
  }

  async hydrateMoviePosterUrls(result: SearchResult) {
    return withMoviePosters(result, moviePosterCandidates(result).filter(isCachedPoster));
  }

  async getPlayback(assetKey: string) {
    const asset = await this.getAsset(assetKey);
    if (!isFreshReady(asset) || !asset?.playbackUrl) {
      return undefined;
    }

    const playedAt = new Date();
    const updated = await this.updateAssetForJob({ id: asset.jobId, assetKey, attemptId: asset.attemptId }, (current) => playedAssetUpdate(current, asset, playedAt));
    if (!updated) return undefined;

    return {
      assetKey: updated.assetKey,
      title: updated.title,
      playbackUrl: updated.playbackUrl!,
      expiresAt: updated.expiresAt!,
      media: updated.media
    };
  }

  async cleanupExpired(now = new Date()): Promise<CleanupExpiredResult> {
    return this.updateState((state) => {
      const result: CleanupExpiredResult = {
        scannedAssets: 0,
        expiredAssets: 0,
        idleExpiredAssets: 0,
        deletedAssets: 0,
        deletedJobs: 0,
        deletedBlobs: 0,
        errors: []
      };

      for (const [assetKey, asset] of Object.entries(state.assets)) {
        result.scannedAssets += 1;
        const removalReason = cacheRemovalReason(asset, now);
        if (!removalReason) {
          continue;
        }

        result.expiredAssets += 1;
        if (removalReason === "idle") {
          result.idleExpiredAssets += 1;
        }
        delete state.assets[assetKey];
        result.deletedAssets += 1;

        if (asset.jobId && state.jobs[asset.jobId]) {
          delete state.jobs[asset.jobId];
          result.deletedJobs += 1;
        }
      }

      return result;
    });
  }

  private async readState(): Promise<LocalCacheState> {
    try {
      const raw = await readFile(this.statePath, "utf8");
      return JSON.parse(raw) as LocalCacheState;
    } catch (error) {
      const code = (error as NodeJS.ErrnoException).code;
      if (code === "ENOENT") {
        return emptyCacheState();
      }
      throw error;
    }
  }

  private async writeState(state: LocalCacheState): Promise<void> {
    await mkdir(path.dirname(this.statePath), { recursive: true });
    const tempPath = `${this.statePath}.${process.pid}.${randomUUID()}.tmp`;
    try {
      await writeFile(tempPath, `${JSON.stringify(state, null, 2)}\n`, "utf8");
      for (let attempt = 0; ; attempt += 1) {
        try {
          await rename(tempPath, this.statePath);
          break;
        } catch (error) {
          if (attempt >= 4 || !["EACCES", "EPERM", "EBUSY"].includes((error as NodeJS.ErrnoException).code ?? "")) throw error;
          await delay(10 * (attempt + 1));
        }
      }
    } finally {
      await rm(tempPath, { force: true });
    }
  }

  private async updateState<T>(mutator: (state: LocalCacheState) => T | Promise<T>) {
    return withLocalStateLock(this.statePath, async () => {
      const state = await this.readState();
      const result = await mutator(state);
      await this.writeState(state);
      return result;
    });
  }
}
