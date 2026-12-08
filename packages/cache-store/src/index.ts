export { CacheJobOwnershipError, assetOwnedByJob } from "./job-ownership.js";
export { withLocalStateLock } from "./local-state-lock.js";
export { createCollectionDocumentStore, LocalCollectionDocumentStore, CollectionConflict } from "./member-collection-store.js";
export type { CollectionDocumentStore } from "./member-collection-store.js";
export { AzurePublicIdentityStorage, PublicIdentityConflict } from "./public-identity-storage.js";
export type { PublicIdentityRegistry, PublicIdentityStorage } from "./public-identity-storage.js";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { AzureCacheStore } from "./azure.js";
import { FilesystemCacheStore } from "./filesystem.js";
import { LocalCacheStore } from "./local.js";
import { LocalMovieCatalogStore } from "./movie-catalog.js";
import { LocalPersonCatalogStore } from "./person-catalog.js";
import { AzurePersonCatalogStore } from "./person-catalog-azure.js";
import { AzureSearchIndexStore, LocalSearchIndexStore } from "./search-index.js";
import { AzureTspdtBrowseStore, LocalTspdtBrowseStore, LocalTspdtRankingStore } from "./tspdt-ranking.js";
import type { CacheBackend, CacheStore } from "./types.js";

export type { CacheBackend, CacheStore } from "./types.js";
export { addDays, cacheAssetIdleTtlDays, createJob, isFreshReady } from "./jobs.js";
export { AzureCacheStore } from "./azure.js";
export { FilesystemCacheStore } from "./filesystem.js";
export { LocalCacheStore } from "./local.js";
export { moviePosterCandidates, withMoviePosters, isCachedPoster } from "./poster-cache.js";
export type {
  SearchIndexEntry,
  SearchIndexRun,
  SearchIndexStats,
  SearchIndexStore,
  SearchIndexSyncMode,
  SearchIndexSyncStatus
} from "./search-index.js";
export { AzureSearchIndexStore, LocalSearchIndexStore } from "./search-index.js";
export type {
  MovieCatalogBuildOptions,
  MovieCatalogBuildSummary,
  MovieCatalogStore
} from "./movie-catalog.js";
export {
  buildMovieCatalogFromResults,
  emptyMovieCatalogState,
  LocalMovieCatalogStore,
  summarizeMovieCatalog
} from "./movie-catalog.js";
export type {
  PersonCatalogBuildOptions,
  PersonCatalogBuildSummary,
  PersonCatalogStore
} from "./person-catalog.js";
export type { AzurePersonCatalogStoreOptions, PersonCatalogTableClient } from "./person-catalog-azure.js";
export { AzurePersonCatalogStore } from "./person-catalog-azure.js";
export {
  buildPersonCatalogFromWorks,
  emptyPersonCatalogState,
  LocalPersonCatalogStore,
  mergePersonCatalogEntries,
  rebuildDerivedPersonIndexes,
  resolvePersonId,
  summarizePersonCatalog
} from "./person-catalog.js";
export type {
  TspdtRankingBuildOptions,
  TspdtBrowseEntry,
  TspdtBrowseState,
  TspdtBrowseStore,
  TspdtRankingStore,
  TspdtSourceEntry
} from "./tspdt-ranking.js";
export {
  AzureTspdtBrowseStore,
  buildTspdtBrowseState,
  buildTspdtRanking,
  LocalTspdtBrowseStore,
  LocalTspdtRankingStore
} from "./tspdt-ranking.js";

const moduleDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(moduleDir, "../../..");
const defaultStatePath = path.join(repoRoot, ".local-data", "cache-state.json");
const defaultSearchIndexPath = path.join(repoRoot, ".local-data", "search-index.json");
const defaultMovieCatalogPath = path.join(repoRoot, ".local-data", "movie-catalog.json");
const defaultPersonCatalogPath = path.join(repoRoot, ".local-data", "person-catalog.json");
const defaultTspdtRankingPath = path.join(repoRoot, ".local-data", "tspdt-ranking-2026.json");
const defaultTspdtBrowsePath = path.join(repoRoot, ".local-data", "tspdt-browse-2026.json");

export function createCacheStore(backend = process.env.CACHE_BACKEND as CacheBackend): CacheStore {
  if (backend === "azure") {
    return new AzureCacheStore();
  }
  if (backend === "filesystem") {
    return new FilesystemCacheStore(
      process.env.WWPDW_MEDIA_ROOT ?? path.join(repoRoot, ".local-data", "home-storage")
    );
  }

  return new LocalCacheStore(process.env.WWPDW_LOCAL_DATA_DIR
    ? path.resolve(process.env.WWPDW_LOCAL_DATA_DIR, "cache-state.json")
    : defaultStatePath);
}

export function createSearchIndexStore(
  backend = (process.env.SEARCH_INDEX_BACKEND ?? process.env.CACHE_BACKEND) as CacheBackend
): LocalSearchIndexStore | AzureSearchIndexStore {
  if (backend === "azure") {
    return new AzureSearchIndexStore();
  }

  return new LocalSearchIndexStore(process.env.WWPDW_LOCAL_DATA_DIR
    ? path.resolve(process.env.WWPDW_LOCAL_DATA_DIR, "search-index.json")
    : defaultSearchIndexPath);
}

export function createMovieCatalogStore(): LocalMovieCatalogStore {
  return new LocalMovieCatalogStore(process.env.WWPDW_LOCAL_DATA_DIR
    ? path.resolve(process.env.WWPDW_LOCAL_DATA_DIR, "movie-catalog.json")
    : defaultMovieCatalogPath);
}

export function createPersonCatalogStore(
  backend = (process.env.PERSON_CATALOG_BACKEND ?? process.env.SEARCH_INDEX_BACKEND ?? process.env.CACHE_BACKEND) as CacheBackend
): LocalPersonCatalogStore | AzurePersonCatalogStore {
  if (backend === "azure") {
    return new AzurePersonCatalogStore();
  }
  return new LocalPersonCatalogStore(process.env.WWPDW_LOCAL_DATA_DIR
    ? path.resolve(process.env.WWPDW_LOCAL_DATA_DIR, "person-catalog.json")
    : defaultPersonCatalogPath);
}

export function createTspdtRankingStore(): LocalTspdtRankingStore {
  return new LocalTspdtRankingStore(process.env.WWPDW_LOCAL_DATA_DIR
    ? path.resolve(process.env.WWPDW_LOCAL_DATA_DIR, "tspdt-ranking-2026.json")
    : defaultTspdtRankingPath);
}

export function createTspdtBrowseStore(
  backend = (process.env.TSPDT_BROWSE_BACKEND ?? process.env.SEARCH_INDEX_BACKEND ?? process.env.CACHE_BACKEND) as CacheBackend
): LocalTspdtBrowseStore | AzureTspdtBrowseStore {
  if (backend === "azure") {
    return new AzureTspdtBrowseStore();
  }

  return new LocalTspdtBrowseStore(process.env.WWPDW_LOCAL_DATA_DIR
    ? path.resolve(process.env.WWPDW_LOCAL_DATA_DIR, "tspdt-browse-2026.json")
    : defaultTspdtBrowsePath);
}
