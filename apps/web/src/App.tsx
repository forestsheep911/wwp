import { useSessionDraft } from "./cinema/use-session-draft";
import { websitePeopleAvailable, identityRevision, subscribeToIdentities, resolveIdentity } from "./cinema/public-identities";
import { commitNavigation, navigatePage, backTo, useLocationRoute, historyEntryKey, restoreScroll, saveScroll } from "./cinema/navigation";
import { forgetSession, readSession, writeSession, setSessionScope, clearSessionState } from "./cinema/session-state";
import { getMemberCollection, markMemberCollection } from "./api";
import { membershipPrompt } from "./cinema/vip-access";
import { canAccessExtrasSection, expandWorkEpisodes, type CollectionResponse } from "@wwpdw/shared";
import { DoubanImportPanel } from "./cinema/components/DoubanImportPanel";
import { lazy, Suspense, useSyncExternalStore, type FormEvent, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import type {
  AccessRole,
  AdminCacheJobEntry,
  AdminLoginAuditEntry,
  AuthCheckResponse,
  CacheAsset,
  CacheJob,
  CreditPolicyResponse,
  CreditPreviewResponse,
  MediaVariant,
  ForumThreadEntry,
  ForumThreadSummary,
  MemberCreditUsageResponse,
  MemberNoticeEntry,
  MovieRequestEntry,
  MovieRequestStatus,
  PlaybackAdmissionResponse,
  PlaybackLine,
  PlaybackResponse,
  PublicPersonDetail,
  PublicPersonSummary,
  SearchResponse,
  SearchResult
} from "@wwpdw/shared";
import {
  adjustMemberCredits as adjustMemberCreditsApi,
  browseAssets,
  checkAccess,
  clearAccessKey,
  createAdminNotice,
  createForumReply,
  createForumThread,
  createResetInvitation,
  createMovieRequest,
  deleteCachedAsset,
  deleteCacheJob,
  deleteMemberAccessCode,
  ensureCache,
  errorMessage,
  getCacheAsset,
  getCacheStatus,
  getDirectDownload,
  getForumThread,
  getLibraryAsset,
  getCreditPolicy,
  getPlayback,
  getPerson,
  releasePlaybackAdmission,
  requestPlaybackAdmission,
  transientFailure,
  ApiError,
  isUnauthorizedError,
  listCachedAssets,
  listCacheJobs,
  listForumThreads,
  listMemberInvitations,
  listLoginAudit,
  listMemberCodes,
  listMemberCreditUsage,
  listAdminNotices,
  listMovieRequests,
  listOwnMovieRequests,
  listOwnNotices,
  listOwnCreditUsage,
  listDevices,
  logout,
  markOwnNoticeRead,
  previewCredit,
  revokeMemberAccessCode,
  retryCacheJob,
  revokeDevice,
  searchAssets,
  searchPeople,
  setMemberContentScopes as setMemberContentScopesApi,
  setMemberCredits as setMemberCreditsApi,
  updateMemberProfile,
  updateMovieRequestStatus as updateMovieRequestStatusApi,
  setAccessKey
} from "./api";
import type { LoginDevice } from "./api";
import { AccessGate } from "./cinema/components/AccessGate";
import { VipMembershipDialog } from "./cinema/components/VipMembership";
import { AdminPanel } from "./cinema/components/AdminPanel";
import { CacheTasksPanel } from "./cinema/components/CacheTasksPanel";
import { CachedShelf } from "./cinema/components/CachedShelf";
import { HomeFeed } from "./cinema/components/HomeFeed";
import { CinemaLayout } from "./cinema/components/CinemaLayout";
import { CreditConfirmDialog } from "./cinema/components/CreditConfirmDialog";
import { CreditUsageDialog } from "./cinema/components/CreditUsageDialog";
import { DirectDownloadDialog, type DirectDownloadDialogState } from "./cinema/components/DirectDownloadDialog";
import { DiscoverSearchHero } from "./cinema/components/DiscoverSearchHero";
import { FavoritesPanel } from "./cinema/components/FavoritesPanel";
import { ForumPanel } from "./cinema/components/ForumPanel";
import { HelpPanel } from "./cinema/components/HelpPanel";
import { HistoryPanel } from "./cinema/components/HistoryPanel";
import { LibraryTab } from "./cinema/components/LibraryTab";
import { ExtrasTab } from "./cinema/components/ExtrasTab";
import { PeopleDirectory } from "./cinema/components/PeopleDirectory";
import { PersonDetail } from "./cinema/components/PersonDetail";
import { MovieRequestDialog } from "./cinema/components/MovieRequestDialog";
import { NoticeInboxDialog } from "./cinema/components/NoticeInboxDialog";
import { Player, type PlayerEpisodeItem } from "./cinema/components/Player";
import { PlaybackOpening } from "./cinema/components/PlaybackOpening";
import { PlaybackQueue } from "./cinema/components/PlaybackQueue";
import { startVisiblePoll } from "./cinema/visible-poll";
import { ProfileDialog } from "./cinema/components/ProfileDialog";
import { ProfilePage } from "./cinema/components/ProfilePage";
import { SearchDialog } from "./cinema/components/SearchDialog";
import { ServiceWakeDialog } from "./cinema/components/ServiceWakeDialog";
import { TaskDock } from "./cinema/components/TaskDock";
import { WatchlistPanel } from "./cinema/components/WatchlistPanel";
import { ToastProvider, useToast } from "./components/ui/toast";
import { cacheErrorLabel, variantSpecText } from "./cinema/format";
import { copy } from "./cinema/i18n";
import {
  mergeCacheAssetIntoResults,
  trackedCacheNeedsStatusRefresh,
  variantToCacheTarget
} from "./cinema/cache-flow";
import {
  defaultBrowseView,
  historyStateRoute,
  routeFromLocation,
  routeUrl,
  sameRoute,
  type CinemaRoute,
  type RoutePlaybackLine
} from "./cinema/routing";
import {
  favoriteStorageKey,
  historyStorageKey,
  memberScopedStorageKey,
  readJsonStorage,
  writeJsonStorage
} from "./cinema/storage";
import { applyAppearance, readStoredAppearance, saveAppearance, type AppSkin } from "./cinema/appearance";
import { catalogSnapshot } from "./cinema/catalog-cache";
import { browseCacheTtlMs, clearBrowseCache, browseCacheKey, readBrowseCache, writeBrowseCache } from "./cinema/browse-cache";
import { mergeBrowsePage } from "./cinema/browse-page";
import {
  resolveBrowseRequest,
  type BrowseLoadMode
} from "./cinema/browse-load-policy";
import { releaseFailedBrowseRoute, scheduleBrowseRoute } from "./cinema/browse-route-scheduler";
import {
  browseResponseIsCurrent,
  finishBrowseRequest,
  invalidateBrowseRequests,
  startBrowseRequest,
  type BrowseRequestState
} from "./cinema/browse-state";
import { ConnectionWait } from "./cinema/components/ConnectionWait";
import { useBackgroundWake } from "./cinema/use-service-wake";
import { serviceWakeProbeEnabled } from "./cinema/service-wake";
import { variantVideoCodec } from "./cinema/media-compatibility";
import { directDownloadUrl, directPlaybackUrl, isNotionPlaybackUrl, triggerDirectDownload } from "./cinema/download";
import { readPlaybackLine } from "./cinema/playback-line";
import {
  libraryScrollRouteKey,
  libraryScrollTarget
} from "./cinema/library-scroll";
import type {
  AppTab,
  AppTheme,
  BrowseChannel,
  BrowseViewId,
  CollectionMark,
  FavoriteEntry,
  HistoryAssetStatusMap,
  LibraryViewMode,
  ManagedMemberCode,
  ManagedMemberInvitation,
  PlaybackHistoryEntry,
  ResultWithCache,
  TrackedCacheItem
} from "./cinema/types";
import { defaultCreditPolicy } from "./cinema/types";
import { createScopedRefresh } from "./cinema/scoped-refresh";
import { loadIndependentSection } from "./cinema/independent-load";
import { createPlaybackOwnership, type PlaybackOwnershipToken } from "./cinema/playback-ownership";

type PendingCreditAction =
  | {
    kind: "cache";
    target: SearchResult;
    line: PlaybackLine;
    after?: "historyRecache";
  }
  | {
    kind: "playback";
    assetKey: string;
    line: PlaybackLine;
    result?: SearchResult;
    options?: { syncHistory?: boolean };
    ownership?: PlaybackOwnershipToken;
  };

type AdminOperationToken = { epoch: number; id: number };

type ActivePlayback = PlaybackResponse & {
  freePlayback?: {
    result?: SearchResult;
  };
};

const freePlaybackExpiresFallbackMs = 55 * 60 * 1000;

const StatisticsDashboard = lazy(() => import("./cinema/components/StatisticsDashboard").then((module) => ({
  default: module.StatisticsDashboard
})));

function canPreviewServiceWakeDialog() {
  if (!import.meta.env.DEV) {
    return false;
  }

  return ["localhost", "127.0.0.1", "::1"].includes(window.location.hostname);
}

function shouldOpenServiceWakePreview() {
  if (!canPreviewServiceWakeDialog()) {
    return false;
  }

  return new URLSearchParams(window.location.search).has("wake");
}

interface BrowseViewCacheEntry {
  refreshedAt?: number;
  results: ResultWithCache[];
  hasMore: boolean;
  nextOffset: number;
  mode: BrowseLoadMode;
  catalogRevision?: string;
}

const browseRetryDelaysMs = [1_000, 2_000, 4_000, 8_000, 16_000, 30_000] as const;

function favoriteKeyForIdentity(role?: AccessRole, memberId?: string) {
  return memberScopedStorageKey(favoriteStorageKey, memberId ?? role ?? "guest");
}

function normalizeFavorites(entries: FavoriteEntry[]) {
  return entries.map((entry) => ({
    ...entry,
    favoriteAt: undefined,
    wantToWatchAt: (entry.watchedAt || entry.watchingAt) ? undefined : entry.wantToWatchAt ?? entry.favoriteAt ?? entry.addedAt
  }));
}

function CinemaApp() {
  const peopleEnabled = websitePeopleAvailable();
  const { showToast } = useToast();
  const locationRoute = useLocationRoute();
  const [initialRoute] = useState<CinemaRoute>(() => routeFromLocation());
  const [hasStoredAccessKey] = useState(false);
  const [sessionNotice, setSessionNotice] = useState("");
  const [unlocked, setUnlocked] = useState(false);
  const [authRestoring, setAuthRestoring] = useState(true);
  const [connectionFailed, setConnectionFailed] = useState(false);
  const [passwordResetToken, setPasswordResetToken] = useState(() =>
    new URLSearchParams(window.location.hash.slice(1)).get("passwordReset") ?? undefined
  );
  const [vipOpen, setVipOpen] = useState(false);
  const [vipPrompt, setVipPrompt] = useState("");
  const [authHandoffVersion, setAuthHandoffVersion] = useState(0);
  const [role, setRole] = useState<AccessRole | undefined>();
  const [member, setMember] = useState<AuthCheckResponse["member"]>();
  const [activeTab, setActiveTab] = useState<AppTab>(initialRoute.tab);
  const [browseChannel, setBrowseChannel] = useState<BrowseChannel>(initialRoute.browseChannel);
  const [browseView, setBrowseView] = useState<BrowseViewId>(initialRoute.browseView);
  const [theme, setTheme] = useState<AppTheme>(() => readStoredAppearance().theme);
  const [skin, setSkin] = useState<AppSkin>(() => readStoredAppearance().skin);
  const [preferredPlaybackLine] = useState<PlaybackLine>(() => readPlaybackLine());
  const [libraryViewMode, setLibraryViewMode] = useState<LibraryViewMode>(() => readJsonStorage("wwp-library-view", "gallery"));
  useEffect(() => { writeJsonStorage("wwp-library-view", libraryViewMode); }, [libraryViewMode]);
  const [query, setQuery] = useState(initialRoute.query);
  const [personId, setPersonId] = useState<string | undefined>(initialRoute.personId);
  const [person, setPerson] = useState<PublicPersonDetail | undefined>();
  const [personWorks, setPersonWorks] = useState<SearchResult[]>([]);
  const [personWorksLoading, setPersonWorksLoading] = useState(false);
  const [personWorksError, setPersonWorksError] = useState("");
  const [personLoading, setPersonLoading] = useState(Boolean(initialRoute.personId));
  const [personError, setPersonError] = useState("");
  const [directoryPeople, setDirectoryPeople] = useState<PublicPersonSummary[]>([]);
  const [directoryTotal, setDirectoryTotal] = useState(0);
  const [directoryWorkRelationshipCount, setDirectoryWorkRelationshipCount] = useState(0);
  const [directoryNextOffset, setDirectoryNextOffset] = useState<number | undefined>();
  const [directoryQuery, setDirectoryQuery] = useState(initialRoute.tab === "people" ? initialRoute.query : "");
  const [directoryAppliedQuery, setDirectoryAppliedQuery] = useState("");
  const [directoryLoading, setDirectoryLoading] = useState(false);
  const [directoryLoadingMore, setDirectoryLoadingMore] = useState(false);
  const [directoryRequestedQuery, setDirectoryRequestedQuery] = useState<string | undefined>();
  const [directoryError, setDirectoryError] = useState("");
  const [detailAssetKey, setDetailAssetKey] = useState<string | undefined>(initialRoute.detailAssetKey);
  const [routedDetailResult, setRoutedDetailResult] = useState<ResultWithCache | undefined>();
  const [detailError, setDetailError] = useState("");
  const [detailLoading, setDetailLoading] = useState(Boolean(initialRoute.detailAssetKey));
  const [results, setResults] = useState<ResultWithCache[]>([]);
  const [browseResults, setBrowseResults] = useState<ResultWithCache[]>([]);
  const [browseLoading, setBrowseLoading] = useState(
    () => initialRoute.tab === "library" && initialRoute.query.trim().length === 0
  );
  const [browseLoadingMore, setBrowseLoadingMore] = useState(false);
  const [browseRetryVersion, setBrowseRetryVersion] = useState(0);
  const [libraryScrollRestoreVersion, setLibraryScrollRestoreVersion] = useState(0);
  const [browseHasMore, setBrowseHasMore] = useState(false);
  const [browseNextOffset, setBrowseNextOffset] = useState(0);
  const [browseCatalogRevision, setBrowseCatalogRevision] = useState<string | undefined>();
  const [browseLoadMode, setBrowseLoadMode] = useState<BrowseLoadMode>("random");
  const browseViewCacheRef = useRef(new Map<string, BrowseViewCacheEntry>());
  const [job, setJob] = useState<CacheJob | undefined>();
  const [asset, setAsset] = useState<CacheAsset | undefined>();
  const [trackedItems, setTrackedItems] = useState<TrackedCacheItem[]>([]);
  const [playback, setPlayback] = useState<ActivePlayback | undefined>();
  const playbackOwnershipRef = useRef(createPlaybackOwnership(async id => { await releasePlaybackAdmission(id); }));
  const playbackRenewRequestRef = useRef(0);
  const creditActionRequestRef = useRef(0);
  const creditConfirmBusyRef = useRef(false);
  const signOutBusyRef = useRef(false);
  const downloadWindowsRef = useRef(new Set<Window>());
  const [playbackOpening, setPlaybackOpening] = useState(Boolean(initialRoute.playerAssetKey));
  const [playbackQueue, setPlaybackQueue] = useState<{
    admission: PlaybackAdmissionResponse;
    line: PlaybackLine;
    result?: SearchResult;
    options: { syncHistory?: boolean };
    ownership: PlaybackOwnershipToken;
  }>();
  const [downloadRequestAssetKeys, setDownloadRequestAssetKeys] = useState<string[]>([]);
  const [directDownloadDialog, setDirectDownloadDialog] = useState<DirectDownloadDialogState | undefined>();
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchDraft, setSearchDraft] = useState("");
  const [searchScope, setSearchScope] = useState("all");
  const [searchSavedAt, setSearchSavedAt] = useState(0);
  const [searchSessionReady, setSearchSessionReady] = useState("");
  const searchTriggerRef = useRef<HTMLElement | null>(null);
  const [profileOpen, setProfileOpen] = useState(false);
  const [sessions, setSessions] = useState<LoginDevice[]>([]);
  const [sessionsLoading, setSessionsLoading] = useState(false);
  const [sessionsError, setSessionsError] = useState("");
  const [profileLoading, setProfileLoading] = useState(false);
  const [profileError, setProfileError] = useState("");
  const [creditUsageOpen, setCreditUsageOpen] = useState(false);
  const [creditUsageLoading, setCreditUsageLoading] = useState(false);
  const [creditUsageError, setCreditUsageError] = useState("");
  const [creditUsage, setCreditUsage] = useState<MemberCreditUsageResponse | undefined>();
  const [creditConfirmOpen, setCreditConfirmOpen] = useState(false);
  const [creditConfirmLoading, setCreditConfirmLoading] = useState(false);
  const [creditPreview, setCreditPreview] = useState<CreditPreviewResponse | undefined>();
  const [pendingCreditAction, setPendingCreditAction] = useState<PendingCreditAction | undefined>();
  const [creditPolicy, setCreditPolicy] = useState<CreditPolicyResponse>(defaultCreditPolicy);
  const [movieRequestOpen, setMovieRequestOpen] = useState(false);
  const [movieRequestText, setMovieRequestText] = useState("");
  const [movieRequestLoading, setMovieRequestLoading] = useState(false);
  const [movieRequestError, setMovieRequestError] = useState("");
  const [ownMovieRequests, setOwnMovieRequests] = useState<MovieRequestEntry[]>([]);
  const [ownMovieRequestsLoaded, setOwnMovieRequestsLoaded] = useState(false);
  const [noticeInboxOpen, setNoticeInboxOpen] = useState(false);
  const [noticeLoading, setNoticeLoading] = useState(false);
  const [noticeError, setNoticeError] = useState("");
  const [ownNotices, setOwnNotices] = useState<MemberNoticeEntry[]>([]);
  const [ownNoticesLoaded, setOwnNoticesLoaded] = useState(false);
  const [adminNotices, setAdminNotices] = useState<MemberNoticeEntry[]>([]);
  const [adminNoticesLoading, setAdminNoticesLoading] = useState(false);
  const [forumThreads, setForumThreads] = useState<ForumThreadSummary[]>([]);
  const [forumThread, setForumThread] = useState<ForumThreadEntry | undefined>();
  const [forumThreadsLoaded, setForumThreadsLoaded] = useState(false);
  const [forumLoading, setForumLoading] = useState(false);
  const [forumThreadLoading, setForumThreadLoading] = useState(false);
  const [forumSubmitting, setForumSubmitting] = useState(false);
  const [forumReplySubmitting, setForumReplySubmitting] = useState(false);
  const [forumError, setForumError] = useState("");
  const [forumDraftTitle, setForumDraftTitle] = useState("");
  const [forumDraftBody, setForumDraftBody] = useState("");
  const [forumReplyText, setForumReplyText] = useState("");
  const [searchLoading, setSearchLoading] = useState(false);
  const [searchPreviewLoading, setSearchPreviewLoading] = useState(false);
  const [searchPreviewResults, setSearchPreviewResults] = useState<ResultWithCache[]>([]);
  const [searchPreviewPeople, setSearchPreviewPeople] = useState<PublicPersonSummary[]>([]);
  const [searchDialogError, setSearchDialogError] = useState("");
  const [detailOpenedFromSearch, setDetailOpenedFromSearch] = useState(false);
  const [serviceWakePreviewOpen, setServiceWakePreviewOpen] = useState(() => shouldOpenServiceWakePreview());
  const [focusedLibraryAssetKey, setFocusedLibraryAssetKey] = useState<string | undefined>();
  const [cacheRequestAssetKeys, setCacheRequestAssetKeys] = useState<string[]>([]);
  const [error, setError] = useState("");
  // The old shared history has no owner. Leave it untouched and never attribute it to a login.
  const historyKey = memberScopedStorageKey(historyStorageKey, member?.id ?? role ?? "guest");
  const [storedHistory, setStoredHistory] = useState<{ key: string; items: PlaybackHistoryEntry[] }>({ key: "", items: [] });
  const routesRevision = useSyncExternalStore(subscribeToIdentities, identityRevision);
  const history = useMemo(() => {
    if (storedHistory.key !== historyKey) return [];
    return storedHistory.items.filter(item => role === "admin" || resolveIdentity("video", item.assetKey));
  }, [historyKey, storedHistory, routesRevision, role]);
  useEffect(() => {
    function syncHistory(event?: StorageEvent) {
      if (!event || event.key === historyKey || event.key === null) {
        setStoredHistory({ key: historyKey, items: readJsonStorage<PlaybackHistoryEntry[]>(historyKey, []) });
      }
    }
    syncHistory();
    window.addEventListener("storage", syncHistory);
    return () => window.removeEventListener("storage", syncHistory);
  }, [historyKey]);
  const [favorites, setFavorites] = useState<FavoriteEntry[]>([]);
  const [collectionRevision, setCollectionRevision] = useState("0");
  const [collectionUndoId, setCollectionUndoId] = useState<string>();
  const [collectionReady, setCollectionReady] = useState(false);
  const [collectionError, setCollectionError] = useState("");
  const [collectionBusy, setCollectionBusy] = useState(false);
  const collectionBusyRef = useRef(false);
  const collectionEpoch = useRef(0);
  const collectionReadSequence = useRef(0);
  const [legacyRecords, setLegacyRecords] = useState<unknown[]>([]);
  function resetCollectionSession() {
    collectionEpoch.current += 1;
    collectionReadSequence.current += 1;
    collectionBusyRef.current = false;
    setCollectionBusy(false);
    setFavorites([]);
    setCollectionRevision("0");
    setCollectionReady(false);
    setCollectionUndoId(undefined);
    setCollectionError("");
    setLegacyRecords([]);
  }
  function acceptCollection(value: CollectionResponse) {
    collectionReadSequence.current += 1;
    setFavorites(value.entries);
    setCollectionRevision(value.revision);
    setCollectionUndoId(value.undoImportId);
    setCollectionReady(true);
    setCollectionError("");
  }
  async function refreshCollection() {
    const epoch = collectionEpoch.current;
    const sequence=++collectionReadSequence.current;
    try {const value=await getMemberCollection();if(epoch===collectionEpoch.current && sequence===collectionReadSequence.current) acceptCollection(value);}
    catch(e){if(epoch===collectionEpoch.current && sequence===collectionReadSequence.current) {
      if (isUnauthorizedError(e)) { handleRequestError(e, "读取个人片单失败。"); return; }
      setCollectionError(e instanceof Error ? e.message : "读取个人片单失败。");
    }}
  }
  useEffect(() => {
    if (!unlocked) return;
    void refreshCollection();
    const focus = () => { if (!collectionBusyRef.current) void refreshCollection(); };
    window.addEventListener("focus", focus);
    return () => window.removeEventListener("focus", focus);
  }, [unlocked, member?.id, role]);
  useEffect(() => {
    if (unlocked && activeTab === "favorites" && !collectionBusyRef.current) void refreshCollection();
  }, [activeTab]);

  const [, setHistoryAssetStatus] = useState<HistoryAssetStatusMap>({});
  const [cachedAssets, setCachedAssets] = useState<CacheAsset[]>([]);
  const [cachedAssetsLoading, setCachedAssetsLoading] = useState(false);
  const cachedAssetsRefreshRef = useRef(createScopedRefresh<CacheAsset[]>());
  const [adminUnlocked, setAdminUnlocked] = useState(false);
  const adminRefreshRef = useRef({
    members: createScopedRefresh<{ codes: ManagedMemberCode[]; invitations: ManagedMemberInvitation[]; availableAccessGroups?: string[] }>(),
    audit: createScopedRefresh<AdminLoginAuditEntry[]>(),
    requests: createScopedRefresh<MovieRequestEntry[]>(),
    notices: createScopedRefresh<MemberNoticeEntry[]>(),
    jobs: createScopedRefresh<AdminCacheJobEntry[]>()
  });
  const adminOperationRequestRef = useRef(0);
  const adminOperationBusyRef = useRef(false);
  const [adminError, setAdminError] = useState("");
  const [adminLoading, setAdminLoading] = useState(false);
  const [cacheJobsLoading, setCacheJobsLoading] = useState(false);
  const [memberBulkCredits, setMemberBulkCredits] = useState(1);
  const [memberCreditEdits, setMemberCreditEdits] = useState<Record<string, number>>({});
  const [memberCodes, setMemberCodes] = useState<ManagedMemberCode[]>([]);
  const [availableAccessGroups, setAvailableAccessGroups] = useState<string[]>([]);
  const [memberInvitations, setMemberInvitations] = useState<ManagedMemberInvitation[]>([]);
  const [extrasResults, setExtrasResults] = useState<ResultWithCache[]>([]);
  const [extrasLoading, setExtrasLoading] = useState(false);
  const [extrasLoadingMore, setExtrasLoadingMore] = useState(false);
  const [extrasHasMore, setExtrasHasMore] = useState(false);
  const [extrasNextOffset, setExtrasNextOffset] = useState<number | undefined>(undefined);
  const [extrasError, setExtrasError] = useState("");
  const [extrasLoadedForAccount, setExtrasLoadedForAccount] = useState<string | undefined>(undefined);
  const extrasRequestRef = useRef(0);
  const [searchIncludeExtras, setSearchIncludeExtras] = useState(false);
  const [autoPlayNext, setAutoPlayNext] = useState(true);
  const [playbackInitialSeekSeconds, setPlaybackInitialSeekSeconds] = useState<number | undefined>(undefined);
  const pendingSeekSecondsRef = useRef<number | undefined>(undefined);
  const [cacheJobs, setCacheJobs] = useState<AdminCacheJobEntry[]>([]);
  const [loginAudit, setLoginAudit] = useState<AdminLoginAuditEntry[]>([]);
  const [loginAuditLoading, setLoginAuditLoading] = useState(false);
  const [adminMovieRequests, setAdminMovieRequests] = useState<MovieRequestEntry[]>([]);
  const [adminMovieRequestsLoading, setAdminMovieRequestsLoading] = useState(false);
  const adminCacheJobLimit = 100;
  const loginAuditLimit = 100;
  const movieRequestLimit = 100;
  const forumThreadLimit = 80;
  const historyInitializedRef = useRef(false);
  const libraryScrollPositionsRef = useRef(new Map<string, number>());
  const pendingLibraryScrollRestoreRef = useRef<{ key: string; top: number } | undefined>(undefined);
  const accountRequestEpochRef = useRef(0);
  const profileSaveRequestRef = useRef(0);
  const profileSaveAbortRef = useRef<AbortController | undefined>(undefined);
  const profileSaveBusyRef = useRef(false);
  const sessionsRefreshRef = useRef(createScopedRefresh<LoginDevice[]>());
  const creditUsageRequestRef = useRef(0);
  const creditUsageAbortRef = useRef<AbortController | undefined>(undefined);
  const forumCreateRequestRef = useRef(0);
  const forumCreateBusyRef = useRef(false);
  const forumListRequestRef = useRef(0);
  const ownMovieRequestsRefreshRef = useRef(createScopedRefresh<MovieRequestEntry[]>());
  const ownNoticesRefreshRef = useRef(createScopedRefresh<MemberNoticeEntry[]>());
  const forumThreadRequestRef = useRef(0);
  const forumReplyRequestRef = useRef(0);
  const searchPreviewRequestRef = useRef(0);
  const [submittedSearch, setSubmittedSearch] = useState<{ query: string }>();
  const detailRequestRef = useRef(0);
  const directoryRequestRef = useRef(0);
  const directoryAbortRef = useRef<AbortController | undefined>(undefined);
  const personDetailRequestRef = useRef(0);
  const personDetailAbortRef = useRef<AbortController | undefined>(undefined);
  const personWorksRequestRef = useRef(0);
  const personWorksAbortRef = useRef<AbortController | undefined>(undefined);
  const searchAbortRef = useRef<AbortController | undefined>(undefined);
  const librarySearchRequestRef = useRef(0);
  const librarySearchAbortRef = useRef<AbortController | undefined>(undefined);
  const forumThreadsAutoLoadRef = useRef(false);
  const browseRouteLoadRef = useRef("");
  const browseRetryRef = useRef<{ routeKey: string; attempt: number; timer?: number }>({
    routeKey: "",
    attempt: 0
  });
  const browseRequestStateRef = useRef<BrowseRequestState>({
    active: { id: 0, key: "" },
    loadingInitial: false,
    loadingMore: false
  });
  const trackedPollKey = useMemo(
    () =>
      trackedItems
        .filter((item) => trackedCacheNeedsStatusRefresh(item))
        .map((item) => `${item.job.id}:${item.job.status}:${item.asset?.status ?? "missing"}`)
        .join("|"),
    [trackedItems]
  );

  const trackedPreparingItems = useMemo(
    () => trackedItems.filter((item) => trackedCacheNeedsStatusRefresh(item)),
    [trackedItems]
  );

  const trackedByAssetKey = useMemo(() => {
    const itemsByAssetKey = new Map<string, TrackedCacheItem>();
    for (const item of trackedItems) {
      if (!itemsByAssetKey.has(item.job.assetKey)) {
        itemsByAssetKey.set(item.job.assetKey, item);
      }
    }
    return itemsByAssetKey;
  }, [trackedItems]);

  const favoriteAssetKeys = useMemo(
    () => new Set(favorites.filter((item) => item.wantToWatchAt).map((item) => item.assetKey)),
    [favorites]
  );

  const collectionMarksByAssetKey = useMemo(() => {
    const marks = new Map<string, FavoriteEntry>();
    favorites.forEach((item) => marks.set(item.assetKey, item));
    return marks;
  }, [favorites]);

  useBackgroundWake(serviceWakeProbeEnabled({ unlocked }));
  const serviceWakePreviewEnabled = canPreviewServiceWakeDialog();
  useLayoutEffect(() => {
    applyAppearance(theme, skin);
    saveAppearance(theme, skin);
  }, [theme, skin]);

  useEffect(() => {
    const previous = window.history.scrollRestoration;
    window.history.scrollRestoration = "manual";
    return () => {
      window.history.scrollRestoration = previous;
    };
  }, []);

  useLayoutEffect(() => {
    if (activeTab !== "library" || !detailAssetKey) {
      return;
    }

    window.scrollTo({ top: 0, left: 0, behavior: "auto" });
  }, [activeTab, detailAssetKey]);

  useLayoutEffect(() => {
    if (activeTab !== "library" || detailAssetKey) {
      return;
    }

    const pending = pendingLibraryScrollRestoreRef.current;
    if (!pending || pending.key !== libraryScrollKey({ browseChannel, browseView, query })) {
      return;
    }

    let frame = 0;
    let attempts = 0;
    const restore = () => {
      const documentHeight = Math.max(
        document.documentElement.scrollHeight,
        document.body.scrollHeight
      );
      const maximumTop = Math.max(0, documentHeight - window.innerHeight);
      const target = libraryScrollTarget(pending.top, documentHeight, window.innerHeight);
      window.scrollTo({ top: target, left: 0, behavior: "auto" });
      attempts += 1;

      const reachedSavedHeight = maximumTop + 1 >= pending.top;
      const reachedTarget = Math.abs(window.scrollY - target) <= 2;
      if ((reachedSavedHeight && reachedTarget) || attempts >= 24) {
        pendingLibraryScrollRestoreRef.current = undefined;
        return;
      }

      frame = window.requestAnimationFrame(restore);
    };

    restore();
    return () => window.cancelAnimationFrame(frame);
  }, [
    activeTab,
    browseChannel,
    browseLoading,
    browseLoadingMore,
    browseResults.length,
    browseView,
    detailAssetKey,
    libraryScrollRestoreVersion,
    query,
    results.length
  ]);

  const canAccessExtras = canAccessExtrasSection(role ? { role, contentScopes: member?.contentScopes } : undefined);
  const canPlay = member?.canPlay !== false;
  const currentAccountScopeKey = `${role ?? "guest"}:${member?.id ?? ""}:${canPlay}:${member?.vipTypes?.join(",") ?? ""}:${(member?.contentScopes ?? []).join(",")}`;

  function permittedRoute(route: CinemaRoute): CinemaRoute {
    if (route.tab === "admin" && role && role !== "admin") {
      return {
        ...route,
        tab: "library"
      };
    }
    if (route.tab === "extras" && role && !canAccessExtras) {
      return {
        ...route,
        tab: "library"
      };
    }
    return route;
  }

  async function refreshExtrasAssets(options: { append?: boolean } = {}) {
    if (!unlocked || !canAccessExtras) {
      setExtrasResults([]);
      setExtrasHasMore(false);
      setExtrasNextOffset(undefined);
      setExtrasError("");
      return;
    }
    const append = options.append === true;
    const offset = append ? (extrasNextOffset ?? extrasResults.length) : 0;
    const requestId = ++extrasRequestRef.current;
    if (append) {
      setExtrasLoadingMore(true);
    } else {
      setExtrasLoading(true);
    }
    setExtrasError("");
    try {
      const response = await browseAssets(60, offset, {
        channel: "extras",
        view: "recent",
        mode: "paged",
        line: preferredPlaybackLine
      });
      if (extrasRequestRef.current !== requestId) return;
      setExtrasResults((current) => {
        if (!append) return response.results;
        const seen = new Set(current.map((item) => item.assetKey));
        return [...current, ...response.results.filter((item) => !seen.has(item.assetKey))];
      });
      setExtrasHasMore(Boolean(response.hasMore));
      setExtrasNextOffset(response.nextOffset);
      setExtrasLoadedForAccount(currentAccountScopeKey);
    } catch (extrasFetchError) {
      if (extrasRequestRef.current !== requestId) return;
      if (isUnauthorizedError(extrasFetchError)) {
        handleRequestError(extrasFetchError, "读取周边内容失败。");
        return;
      }
      setExtrasError(cacheErrorLabel(errorMessage(extrasFetchError, "读取周边内容失败，请稍后重试。")));
    } finally {
      if (extrasRequestRef.current === requestId) {
        setExtrasLoading(false);
        setExtrasLoadingMore(false);
      }
    }
  }

  function writeRoute(route: CinemaRoute, mode: "push" | "replace") {
    const nextRoute = permittedRoute(route);
    commitNavigation(nextRoute, mode);
  }

  function routeForCurrentView(overrides: Partial<CinemaRoute> = {}): CinemaRoute {
    return {
      ...locationRoute,
      graph: false,
      page: "list",
      section: undefined,
      threadId: undefined,
      tab: activeTab,
      browseChannel,
      browseView,
      query,
      personId,
      detailAssetKey,
      playerAssetKey: playback?.assetKey,
      playerLine: playback?.freePlayback ? "free" : playback?.line,
      ...overrides
    };
  }

  function libraryScrollKey(route: Pick<CinemaRoute, "browseChannel" | "browseView" | "query">) {
    return libraryScrollRouteKey(route);
  }

  function rememberLibraryScrollPosition() {
    const key = libraryScrollKey({ browseChannel, browseView, query });
    libraryScrollPositionsRef.current.set(key, window.scrollY);
  }

  function queueLibraryScrollRestore(route: Pick<CinemaRoute, "browseChannel" | "browseView" | "query">) {
    const key = libraryScrollKey(route);
    const top = libraryScrollPositionsRef.current.get(key);
    if (top === undefined) {
      return;
    }

    pendingLibraryScrollRestoreRef.current = { key, top };
    setLibraryScrollRestoreVersion((version) => version + 1);
  }

  function navigateToTab(nextTab: AppTab) {
    const nextRoute = permittedRoute(routeForCurrentView({
      tab: nextTab,
      personId: undefined,
      detailAssetKey: undefined,
      playerAssetKey: undefined
    }));
    resetPlayback();
    setPersonId(undefined);
    setPerson(undefined);
    setDetailAssetKey(undefined);
    setDetailOpenedFromSearch(false);
    setActiveTab(nextRoute.tab);
    writeRoute(nextRoute, "push");
    window.scrollTo({ top: 0, left: 0, behavior: "auto" });
  }

  function openBrowsePreset(nextChannel: BrowseChannel, nextBrowseView: BrowseViewId, options: { refresh?: boolean; params?: CinemaRoute["params"] } = {}) {
    const routeMode = options.refresh && nextChannel === browseChannel && nextBrowseView === browseView
      ? "replace"
      : "push";
    setBrowseChannel(nextChannel);
    setBrowseView(nextBrowseView);
    setDetailAssetKey(undefined);
    setDetailOpenedFromSearch(false);
    setError("");
    setQuery("");
    setResults([]);
    resetPlayback();
    setActiveTab("library");
    writeRoute({
      tab: "library",
      browseChannel: nextChannel,
      browseView: nextBrowseView,
      params: options.params ?? (nextChannel === browseChannel ? locationRoute.params : undefined),
      query: "",
      detailAssetKey: undefined,
      playerAssetKey: undefined
    }, routeMode);
    scheduleCurrentBrowseRoute({
      tab: "library",
      browseChannel: nextChannel,
      browseView: nextBrowseView,
      query: ""
    }, {
      force: options.refresh === true
    });
  }

  function openBrowseChannel(nextChannel: BrowseChannel) {
    openBrowsePreset(nextChannel, defaultBrowseView(nextChannel));
  }

  function browseRouteLoadKey(channel: BrowseChannel, view: BrowseViewId) {
    return `${channel}:${view}`;
  }

  function scheduleCurrentBrowseRoute(route: CinemaRoute, options: { force?: boolean } = {}) {
    const routeKey = browseRouteLoadKey(route.browseChannel, route.browseView);
    if (browseRetryRef.current.routeKey && browseRetryRef.current.routeKey !== routeKey) {
      cancelBrowseRetry();
    }
    const scheduled = scheduleBrowseRoute(
      options.force ? "" : browseRouteLoadRef.current,
      {
        tab: route.tab,
        channel: route.browseChannel,
        view: route.browseView,
        query: route.query
      },
      () => refreshBrowseAssets({
        channel: route.browseChannel,
        view: route.browseView,
        force: options.force === true
      })
    );
    if (scheduled.scheduled) {
      browseRouteLoadRef.current = scheduled.routeKey;
    }
    return scheduled.scheduled;
  }

  function cancelBrowseRetry() {
    if (browseRetryRef.current.timer !== undefined) {
      window.clearTimeout(browseRetryRef.current.timer);
    }
    browseRetryRef.current = { routeKey: "", attempt: 0 };
  }

  function scheduleBrowseRetry(routeKey: string) {
    const current = browseRetryRef.current;
    const attempt = current.routeKey === routeKey ? current.attempt : 0;
    const delayMs = browseRetryDelaysMs[attempt];
    if (delayMs === undefined || current.timer !== undefined) {
      return;
    }

    const retry = {
      routeKey,
      attempt: attempt + 1,
      timer: window.setTimeout(() => {
        if (browseRetryRef.current.routeKey !== routeKey) {
          return;
        }
        browseRetryRef.current.timer = undefined;
        setBrowseRetryVersion((version) => version + 1);
      }, delayMs)
    };
    browseRetryRef.current = retry;
  }

  function openBrowseView(nextView: BrowseViewId, options: { refresh?: boolean } = {}) {
    openBrowsePreset(browseChannel, nextView, options);
  }

  function openLibraryDetail(result: ResultWithCache) {
    setActiveTab("library");
    rememberLibraryScrollPosition();
    setPersonId(undefined);
    setPerson(undefined);
    setDetailOpenedFromSearch(false);
    setDetailAssetKey(result.assetKey);
    setDetailError("");
    writeSession(`detail:${currentAccountScopeKey}:${result.assetKey}`, catalogSnapshot(result));
    setRoutedDetailResult(result);
    setDetailLoading(false);
    setFocusedLibraryAssetKey(result.assetKey);
    resetPlayback();
    writeRoute(routeForCurrentView({
      tab: "library",
      personId: undefined,
      detailAssetKey: result.assetKey,
      playerAssetKey: undefined
    }), "push");
  }

  function libraryDetailHref(result: ResultWithCache) {
    return routeUrl(routeForCurrentView({
      tab: "library",
      personId: undefined,
      detailAssetKey: result.assetKey,
      playerAssetKey: undefined
    }));
  }

  async function loadLibraryDetail(nextAssetKey: string) {
    const requestId = ++detailRequestRef.current;
    const key = `detail:${currentAccountScopeKey}:${nextAssetKey}`;
    const saved = readSession<ResultWithCache | undefined>(key, undefined, browseCacheTtlMs);
    setDetailLoading(!saved);
    setDetailError("");
    setRoutedDetailResult(saved);
    try {
      const response = await getLibraryAsset(nextAssetKey);
      if (detailRequestRef.current !== requestId) return;
      writeSession(key, catalogSnapshot(response.result));
      setRoutedDetailResult(response.result);
      setError("");
    } catch (detailLoadError) {
      if (detailRequestRef.current !== requestId) return;
      if (saved && transientFailure(detailLoadError)) return;
      forgetSession(key);
      setRoutedDetailResult(undefined);
      setDetailError(errorMessage(detailLoadError, "条目加载失败。"));
      handleRequestError(detailLoadError, "条目加载失败。");
    } finally {
      if (detailRequestRef.current === requestId) setDetailLoading(false);
    }
  }

  async function loadPersonDetail(nextPersonId: string) {
    const requestId = ++personDetailRequestRef.current;
    personDetailAbortRef.current?.abort();
    const controller = new AbortController();
    personDetailAbortRef.current = controller;
    const key = `person:${currentAccountScopeKey}:${nextPersonId}`;
    const saved = readSession<PublicPersonDetail | undefined>(key, undefined, browseCacheTtlMs);
    setPerson(saved);
    setPersonLoading(!saved);
    setPersonError("");
    setPersonWorks([]);
    const isCurrent = () => requestId === personDetailRequestRef.current && routeFromLocation().personId === nextPersonId;
    await Promise.all([
      loadIndependentSection(signal => getPerson(nextPersonId, signal), {
        signal: controller.signal,
        isCurrent,
        value: value => { writeSession(key, value); setPerson(value); },
        error: personLoadError => {
          if (isUnauthorizedError(personLoadError)) { handleRequestError(personLoadError, "人物资料加载失败。"); return; }
          if (saved && transientFailure(personLoadError)) return;
          forgetSession(key);
          setPerson(undefined);
          setPersonError(errorMessage(personLoadError, "人物资料加载失败。"));
        },
        finish: () => { personDetailAbortRef.current = undefined; setPersonLoading(false); }
      }),
      loadPersonWorks(nextPersonId)
    ]);
  }

  async function loadPersonWorks(nextPersonId: string) {
    const requestId = ++personWorksRequestRef.current;
    personWorksAbortRef.current?.abort();
    const controller = new AbortController();
    personWorksAbortRef.current = controller;
    setPersonWorksLoading(true);
    setPersonWorksError("");
    await loadIndependentSection(signal => browseAssets(100, 0, { mode: "paged", personId: nextPersonId, signal }), {
      signal: controller.signal,
      isCurrent: () => requestId === personWorksRequestRef.current && routeFromLocation().personId === nextPersonId,
      value: response => setPersonWorks(response.results),
      error: worksLoadError => {
        if (isUnauthorizedError(worksLoadError)) { handleRequestError(worksLoadError, "作品列表加载失败。"); return; }
        setPersonWorksError(errorMessage(worksLoadError, "作品列表加载失败。"));
      },
      finish: () => { personWorksAbortRef.current = undefined; setPersonWorksLoading(false); }
    });
  }

  async function refreshPeopleDirectory(nextQuery = directoryQuery) {
    const requestId = ++directoryRequestRef.current;
    directoryAbortRef.current?.abort();
    const controller = new AbortController();
    directoryAbortRef.current = controller;
    setDirectoryRequestedQuery(nextQuery);
    setDirectoryLoading(true);
    setDirectoryLoadingMore(false);
    setDirectoryError("");
    if (nextQuery !== directoryAppliedQuery) setDirectoryPeople([]);
    try {
      const saved = readSession<{ people: PublicPersonSummary[]; total: number; workRelationshipCount: number; nextOffset?: number } | undefined>(`people:${currentAccountScopeKey}:${nextQuery}`, undefined, browseCacheTtlMs);
      const response = saved ?? await searchPeople(nextQuery, 48, 0, controller.signal);
      if (directoryRequestRef.current !== requestId) return;
      setDirectoryPeople(response.people);
      setDirectoryTotal(response.total);
      setDirectoryWorkRelationshipCount(response.workRelationshipCount);
      setDirectoryNextOffset(response.nextOffset);
      setDirectoryAppliedQuery(nextQuery);
      if (!saved) writeSession(`people:${currentAccountScopeKey}:${nextQuery}`, response);
    } catch (directoryLoadError) {
      if (directoryRequestRef.current !== requestId) return;
      if (isUnauthorizedError(directoryLoadError)) {
        handleRequestError(directoryLoadError, "人物索引加载失败。");
        return;
      }
      setDirectoryError(errorMessage(directoryLoadError, "人物索引加载失败。"));
    } finally {
      if (directoryRequestRef.current === requestId) {
        directoryAbortRef.current = undefined;
        setDirectoryLoading(false);
      }
    }
  }

  async function loadMorePeople() {
    if (directoryNextOffset === undefined || directoryLoading || directoryLoadingMore || directoryQuery !== directoryAppliedQuery) return;
    const requestId = ++directoryRequestRef.current;
    directoryAbortRef.current?.abort();
    const controller = new AbortController();
    directoryAbortRef.current = controller;
    setDirectoryLoadingMore(true);
    setDirectoryError("");
    try {
      const response = await searchPeople(directoryAppliedQuery, 48, directoryNextOffset, controller.signal);
      if (directoryRequestRef.current !== requestId) return;
      setDirectoryPeople((current) => {
        const merged = new Map(current.map((entry) => [entry.personId, entry]));
        for (const entry of response.people) merged.set(entry.personId, entry);
        const people = [...merged.values()];
        writeSession(`people:${currentAccountScopeKey}:${directoryAppliedQuery}`, { ...response, people });
        return people;
      });
      setDirectoryTotal(response.total);
      setDirectoryWorkRelationshipCount(response.workRelationshipCount);
      setDirectoryNextOffset(response.nextOffset);
    } catch (directoryLoadError) {
      if (directoryRequestRef.current !== requestId) return;
      if (isUnauthorizedError(directoryLoadError)) {
        handleRequestError(directoryLoadError, "更多人物加载失败。");
        return;
      }
      setDirectoryError(errorMessage(directoryLoadError, "更多人物加载失败。"));
    } finally {
      if (directoryRequestRef.current === requestId) {
        directoryAbortRef.current = undefined;
        setDirectoryLoadingMore(false);
      }
    }
  }

  function openPersonDetail(nextPersonId: string, targetTab: "library" | "people" = "people") {
    if (targetTab === "library") rememberLibraryScrollPosition();
    setPersonId(nextPersonId);
    setPerson(undefined);
    setPersonWorks([]);
    setDetailAssetKey(undefined);
    detailRequestRef.current += 1;
    setRoutedDetailResult(undefined);
    setDetailLoading(false);
    setDetailOpenedFromSearch(false);
    resetPlayback();
    setActiveTab(targetTab);
    writeRoute(routeForCurrentView({
      tab: targetTab,
      personId: nextPersonId,
      detailAssetKey: undefined,
      playerAssetKey: undefined
    }), "push");
    void loadPersonDetail(nextPersonId);
  }

  function closePersonDetail() {
    backTo({ tab: "people", browseChannel, browseView, query: "" });
  }

  function openWorkFromPerson(result: SearchResult) {
    setPersonId(undefined);
    setPerson(undefined);
    setResults((current) => current.some((entry) => entry.assetKey === result.assetKey) ? current : [result, ...current]);
    setDetailOpenedFromSearch(false);
    setDetailAssetKey(result.assetKey);
    setDetailError("");
    writeSession(`detail:${currentAccountScopeKey}:${result.assetKey}`, catalogSnapshot(result));
    setRoutedDetailResult(result);
    setDetailLoading(false);
    setFocusedLibraryAssetKey(result.assetKey);
    setActiveTab("library");
    writeRoute(routeForCurrentView({
      tab: "library",
      personId: undefined,
      detailAssetKey: result.assetKey,
      playerAssetKey: undefined
    }), "push");
  }

  function closeLibraryDetail() {
    backTo({ tab: "library", browseChannel, browseView, query: "" });
  }

  function clearSearchResults() {
    setError("");
    setDetailAssetKey(undefined);
    setRoutedDetailResult(undefined);
    setDetailLoading(false);
    setFocusedLibraryAssetKey(undefined);
    setDetailOpenedFromSearch(false);
    setQuery("");
    setResults([]);
    writeRoute(routeForCurrentView({
      tab: "library",
      query: "",
      detailAssetKey: undefined,
      playerAssetKey: undefined
    }), "push");
  }

  function mergeTrackedItem(currentItem: TrackedCacheItem, nextItem: TrackedCacheItem): TrackedCacheItem {
    return {
      ...nextItem,
      job: {
        ...nextItem.job,
        progress: Math.max(currentItem.job.progress, nextItem.job.progress)
      }
    };
  }

  function upsertTrackedItem(nextItem: TrackedCacheItem) {
    setTrackedItems((currentItems) => {
      const existing = currentItems.find((item) => item.job.id === nextItem.job.id);
      const mergedItem = existing ? mergeTrackedItem(existing, nextItem) : nextItem;
      return [
        mergedItem,
        ...currentItems.filter((item) => item.job.id !== nextItem.job.id)
      ].slice(0, 10);
    });
  }

  function mergeCacheAssetIntoBrowseCache(asset?: CacheAsset) {
    if (!asset) {
      return;
    }

    for (const [cacheKey, entry] of browseViewCacheRef.current) {
      const results = mergeCacheAssetIntoResults(entry.results, asset);
      if (results !== entry.results) {
        browseViewCacheRef.current.set(cacheKey, {
          ...entry,
          results
        });
      }
    }
  }

  function mergeCacheAssetIntoVisibleResults(asset?: CacheAsset) {
    if (!asset) {
      return;
    }

    setResults((currentResults) => mergeCacheAssetIntoResults(currentResults, asset));
    setBrowseResults((currentResults) => mergeCacheAssetIntoResults(currentResults, asset));
    setSearchPreviewResults((currentResults) => mergeCacheAssetIntoResults(currentResults, asset));
    mergeCacheAssetIntoBrowseCache(asset);
  }

  function handleRequestError(errorValue: unknown, fallback: string) {
    if (isUnauthorizedError(errorValue)) {
      if (errorValue instanceof ApiError && errorValue.sessionEnd) {
        const notice = new Map([
          ["device_replaced", "新设备登录时替换了本设备，请重新登录。"],
          ["device_logout", "本设备已在其他设备上被移除，请重新登录。"],
          ["admin_revoked", "管理员已移除本设备，请重新登录。"]
        ]).get(errorValue.sessionEnd);
        if (notice) setSessionNotice(notice);
      }
      resetDiscoveryLoads();
      clearSessionState();
      void clearBrowseCache();
      setMember(undefined);
      setAuthRestoring(false);
      clearAccessKey();
      setUnlocked(false);
      setRole(undefined);
      browseRouteLoadRef.current = "";
      cancelBrowseRetry();
      setAdminUnlocked(false);
      resetPlayback();
      setPlaybackOpening(false);
      setJob(undefined);
      setAsset(undefined);
      setTrackedItems([]);
      setCacheRequestAssetKeys([]);
      setDownloadRequestAssetKeys([]);
      setDirectDownloadDialog(undefined);
      return;
    }

    setError(cacheErrorLabel(errorMessage(errorValue, fallback)));
  }

  async function refreshResults(
    options: { showLoading: boolean; activateLibrary: boolean },
    queryOverride = query
  ) {
    const normalizedQuery = queryOverride.trim();
    const requestId = ++librarySearchRequestRef.current;
    librarySearchAbortRef.current?.abort();
    const controller = new AbortController();
    librarySearchAbortRef.current = controller;
    const requestRoute = routeFromLocation();
    const isCurrent = () => requestId === librarySearchRequestRef.current && !controller.signal.aborted;
    if (!normalizedQuery) {
      setResults([]);
      setError("");
      setSearchLoading(false);
      librarySearchAbortRef.current = undefined;
      return true;
    }

    setSearchLoading(options.showLoading);
    if (options.showLoading) {
      setError("");
    }
    try {
      const response = await searchAssets(normalizedQuery, undefined, controller.signal);
      if (!isCurrent() || !sameRoute(requestRoute, routeFromLocation())) return false;
      setResults(response.results);
      setFocusedLibraryAssetKey(undefined);
      if (options.activateLibrary) {
        setActiveTab("library");
      }
      return true;
    } catch (searchError) {
      if (!isCurrent() || !sameRoute(requestRoute, routeFromLocation())) return false;
      handleRequestError(searchError, copy.fallbackErrors.searchFailed);
      return false;
    } finally {
      if (isCurrent()) {
        librarySearchAbortRef.current = undefined;
        setSearchLoading(false);
      }
    }
  }

  async function runSearch(event?: FormEvent<HTMLFormElement>) {
    event?.preventDefault();
    const normalizedQuery = query.trim();
    setDetailAssetKey(undefined);
    setDetailOpenedFromSearch(false);
    const accepted = await refreshResults({ showLoading: true, activateLibrary: true }, normalizedQuery);
    if (!accepted) return;
    writeRoute({
      tab: "library",
      browseChannel,
      browseView,
      query: normalizedQuery
    }, "push");
  }

  function runDialogSearch(event?: FormEvent<HTMLFormElement>) {
    event?.preventDefault();
    if (searchDraft.trim()) {
      if (submittedSearch?.query !== searchDraft.trim()) { setSearchPreviewResults([]); setSearchPreviewPeople([]); writeSession("search-scroll", 0); }
      setSearchSavedAt(0);
      setSubmittedSearch({ query: searchDraft.trim() });
      if (locationRoute.page === "search") commitNavigation({ ...locationRoute, query: searchDraft.trim(), scope: searchScope, includeExtras: searchIncludeExtras }, "push");
    }
  }

  function openSearchDialog() {
    searchTriggerRef.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    setSearchOpen(true);
  }

  function handleSearchDialogOpenChange(open: boolean) {
    if (open) { openSearchDialog(); return; }
    setSearchOpen(false);
    if (locationRoute.page === "search") {
      navigateToTab("library");
      return;
    }
    requestAnimationFrame(() => searchTriggerRef.current?.focus());
  }

  function openSearchResult(result: ResultWithCache) {
    const normalizedQuery = submittedSearch?.query ?? searchDraft.trim();
    setError("");
    setSearchDialogError("");
    setResults((currentResults) => {
      const sourceResults = searchPreviewResults.length > 0 ? searchPreviewResults : currentResults;
      return sourceResults.some((item) => item.assetKey === result.assetKey)
        ? sourceResults
        : [result, ...sourceResults];
    });
    setQuery("");
    setActiveTab("library");
    resetPlayback();
    setFocusedLibraryAssetKey(result.assetKey);
    setDetailAssetKey(result.assetKey);
    setDetailError("");
    writeSession(`detail:${currentAccountScopeKey}:${result.assetKey}`, catalogSnapshot(result));
    setRoutedDetailResult(result);
    setDetailLoading(false);
    setDetailOpenedFromSearch(true);
    setSearchOpen(false);
    writeRoute({
      tab: "library",
      browseChannel,
      browseView,
      query: "",
      detailAssetKey: result.assetKey,
      playerAssetKey: undefined
    }, "push");
  }

  async function refreshResultsInBackground() {
    await refreshResults({ showLoading: false, activateLibrary: false });
  }

  function updateCurrentMemberCreditsFromPreview(preview: CreditPreviewResponse) {
    if (preview.remaining === undefined) {
      return;
    }

    updateCurrentMemberCredits({
      unit: "clover",
      unitSymbol: preview.unitSymbol,
      remaining: preview.remaining
    });
  }

  async function previewCreditAction(action: PendingCreditAction) {
    const request = action.kind === "cache"
      ? {
        action: "cache" as const,
        assetKey: action.target.assetKey,
        title: action.target.title,
        result: action.target
      }
      : {
        action: "playback" as const,
        assetKey: action.assetKey
      };

    return previewCredit({ ...request, line: action.line });
  }

  function closeCreditConfirm() {
    if (creditConfirmLoading) {
      return;
    }

    creditActionRequestRef.current += 1;
    setCreditConfirmOpen(false);
    setCreditPreview(undefined);
    setPendingCreditAction(undefined);
  }

  async function requestCreditAction(action: PendingCreditAction) {
    const epoch = accountRequestEpochRef.current;
    const requestId = ++creditActionRequestRef.current;
    const isCurrent = () => epoch === accountRequestEpochRef.current && requestId === creditActionRequestRef.current
      && (action.kind !== "playback" || !action.ownership || playbackOwnershipRef.current.isCurrent(action.ownership));
    creditConfirmBusyRef.current = false;
    setCreditConfirmLoading(false);
    setCreditConfirmOpen(false);
    setPendingCreditAction(undefined);
    setError("");
    let resolvedPolicy = creditPolicy;
    if (resolvedPolicy.billingEnabled !== false) {
      try {
        resolvedPolicy = await getCreditPolicy();
        if (!isCurrent()) return;
        setCreditPolicy(resolvedPolicy);
      } catch {
        // Fall through to the existing preview path when policy refresh is unavailable.
      }
    }
    if (!isCurrent()) return;
    if (resolvedPolicy.billingEnabled === false || (action.kind === "cache" && resolvedPolicy.cacheCredits === 0)) {
      try {
        await executeCreditAction(action);
      } catch (actionError) {
        if (!isCurrent()) return;
        if (action.kind === "playback") setPlaybackOpening(false);
        handleRequestError(actionError, copy.fallbackErrors.creditAction);
      }
      return;
    }

    try {
      const preview = await previewCreditAction(action);
      if (!isCurrent()) return;
      updateCurrentMemberCreditsFromPreview(preview);
      setPendingCreditAction(action);
      setCreditPreview(preview);
      if (action.kind === "playback") setPlaybackOpening(false);
      setCreditConfirmOpen(true);
    } catch (previewError) {
      if (!isCurrent()) return;
      if (action.kind === "playback") setPlaybackOpening(false);
      handleRequestError(previewError, copy.fallbackErrors.checkCredit);
    }
  }

  async function confirmCreditAction() {
    if (!pendingCreditAction || creditConfirmBusyRef.current) {
      return;
    }

    const action = pendingCreditAction;
    const epoch = accountRequestEpochRef.current;
    const requestId = creditActionRequestRef.current;
    const isCurrent = () => epoch === accountRequestEpochRef.current && requestId === creditActionRequestRef.current;
    creditConfirmBusyRef.current = true;
    setCreditConfirmLoading(true);
    try {
      await executeCreditAction(action);
      if (!isCurrent()) return;
      setCreditConfirmOpen(false);
      setCreditPreview(undefined);
      setPendingCreditAction(undefined);
    } catch (confirmError) {
      if (!isCurrent()) return;
      handleRequestError(confirmError, copy.fallbackErrors.creditAction);
    } finally {
      if (isCurrent()) { creditConfirmBusyRef.current = false; setCreditConfirmLoading(false); }
    }
  }

  async function executeCreditAction(action: PendingCreditAction) {
    if (action.kind === "cache") {
      await executeCache(action.target, action.line, action.after);
      return;
    }

    await executeOpenPlayer(action.assetKey, action.line, action.result, action.options, action.ownership);
  }

  function buildFreePlayback(
    response: { assetKey: string; title: string; downloadUrl: string; expiresAt?: string },
    result?: SearchResult,
    title?: string
  ): ActivePlayback {
    return {
      assetKey: response.assetKey,
      title: title || result?.title || response.title,
      playbackUrl: directPlaybackUrl(response.downloadUrl),
      expiresAt: response.expiresAt ?? new Date(Date.now() + freePlaybackExpiresFallbackMs).toISOString(),
      videoCodec: variantVideoCodec(result, response.assetKey),
      freePlayback: { result }
    };
  }

  function needsMembership(result?: SearchResult) {
    const prompt = membershipPrompt(member, result);
    if (!prompt) return false;
    setVipPrompt(prompt);
    setVipOpen(true);
    return true;
  }

  async function enterFreePlayback(
    assetKey: string,
    result?: SearchResult,
    options: { syncHistory?: boolean; title?: string } = {}
  ) {
    if (needsMembership(result)) {
      if (options.syncHistory === false) {
        closePlayer();
      } else {
        pendingSeekSecondsRef.current = undefined;
        setPlaybackOpening(false);
      }
      return;
    }
    const owner = playbackOwnershipRef.current;
    const token = owner.begin({ assetKey, line: "free" });
    playbackRenewRequestRef.current += 1;
    setPlayback(undefined);
    setPlaybackQueue(undefined);
    setPlaybackOpening(true);
    try {
      const response = await getDirectDownload(result ? result : { assetKey });
      if (!owner.isCurrent(token)) return;
      if (!isNotionPlaybackUrl(response.downloadUrl)) {
        throw new Error("此规格暂时没有可直接播放的文件地址。");
      }
      const nextPlayback = buildFreePlayback(response, result, options.title);
      const startSeconds = pendingSeekSecondsRef.current;
      setPlaybackInitialSeekSeconds(startSeconds);
      pendingSeekSecondsRef.current = undefined;
      setPlayback(nextPlayback);
      setPlaybackOpening(false);
      rememberPlayback(nextPlayback, result);
      if (options.syncHistory !== false) {
        writeRoute(routeForCurrentView({
          playerAssetKey: nextPlayback.assetKey,
          playerLine: "free",
          playerStartSeconds: startSeconds
        }), "push");
      }
    } catch (playbackError) {
      if (!owner.isCurrent(token)) return;
      resetPlayback(false);
      handleRequestError(playbackError, "暂时无法获取播放地址。");
    }
  }

  function openFreePlaybackTab(
    assetKey: string,
    result?: SearchResult,
    options: { workKey?: string; startSeconds?: number; title?: string } = {}
  ) {
    if (needsMembership(result)) return;
    if (canPlay) {
      const playerUrl = routeUrl(routeForCurrentView({
        detailAssetKey: options.workKey,
        playerAssetKey: assetKey,
        playerLine: "free",
        playerStartSeconds: options.startSeconds
      }));
      const playerWindow = window.open(playerUrl, "_blank");
      if (playerWindow) {
        playerWindow.opener = null;
        return;
      }
    }
    pendingSeekSecondsRef.current = options.startSeconds;
    void enterFreePlayback(assetKey, result, { title: options.title });
  }

  function selectResult(result: ResultWithCache, variant: MediaVariant, startSeconds?: number) {
    const target = variantToCacheTarget(result, variant);
    openFreePlaybackTab(variant.assetKey, target, {
      workKey: result.assetKey,
      startSeconds,
      title: `${result.title} / ${variantSpecText(result.title, variant)}`
    });
  }

  async function downloadResult(result: ResultWithCache, variant: MediaVariant) {
    const target = variantToCacheTarget(result, variant);
    await startDirectDownload(target);
  }

  async function startDirectDownload(target: SearchResult) {
    if (needsMembership(target)) return;
    setError("");
    const downloadWindow = window.open("about:blank", "_blank");
    if (downloadWindow) {
      downloadWindow.opener = null;
    }
    await requestDirectDownload(target, { autoDownload: true, downloadWindow });
  }

  async function requestDirectDownload(
    target: SearchResult,
    options: { autoDownload: boolean; downloadWindow?: Window | null }
  ) {
    const epoch = accountRequestEpochRef.current;
    if (options.downloadWindow) downloadWindowsRef.current.add(options.downloadWindow);
    setDirectDownloadDialog({
      assetKey: target.assetKey,
      title: target.title,
      status: "loading",
      target,
      autoDownload: options.autoDownload
    });
    setDownloadRequestAssetKeys((currentKeys) => (
      currentKeys.includes(target.assetKey) ? currentKeys : [...currentKeys, target.assetKey]
    ));
    try {
      const response = await getDirectDownload(target);
      if (epoch !== accountRequestEpochRef.current) { options.downloadWindow?.close(); return undefined; }
      setDirectDownloadDialog((current) => current?.assetKey === target.assetKey ? {
        assetKey: response.assetKey,
        title: response.title,
        status: "ready",
        downloadUrl: response.downloadUrl,
        expiresAt: response.expiresAt,
        target,
        autoDownload: false
      } : current);
      if (options.autoDownload) {
        const downloadUrl = directDownloadUrl(response.downloadUrl, response.title);
        if (options.downloadWindow) {
          options.downloadWindow.location.replace(downloadUrl);
        } else {
          triggerDirectDownload(response.downloadUrl, response.title);
        }
      }
      return response;
    } catch (downloadError) {
      options.downloadWindow?.close();
      if (epoch !== accountRequestEpochRef.current) return undefined;
      if (isUnauthorizedError(downloadError)) {
        setDirectDownloadDialog(undefined);
        handleRequestError(downloadError, copy.fallbackErrors.directDownload);
      } else {
        setDirectDownloadDialog((current) => current?.assetKey === target.assetKey ? {
          ...current,
          status: "error",
          target,
          autoDownload: options.autoDownload,
          error: errorMessage(downloadError, copy.fallbackErrors.directDownload)
        } : current);
      }
      return undefined;
    } finally {
      if (options.downloadWindow) downloadWindowsRef.current.delete(options.downloadWindow);
      if (epoch === accountRequestEpochRef.current) {
        setDownloadRequestAssetKeys((currentKeys) => currentKeys.filter((assetKey) => assetKey !== target.assetKey));
      }
    }
  }

  async function redownloadCurrentDialog() {
    const target = directDownloadDialog?.target;
    if (!target) return;
    setError("");
    const downloadWindow = window.open("about:blank", "_blank");
    if (downloadWindow) {
      downloadWindow.opener = null;
    }
    await requestDirectDownload(target, { autoDownload: true, downloadWindow });
  }

  async function executeCache(target: SearchResult, line: PlaybackLine, after?: "historyRecache") {
    const epoch = accountRequestEpochRef.current;
    const actionId = creditActionRequestRef.current;
    const sourceRoute = routeFromLocation();
    const canNavigate = () => epoch === accountRequestEpochRef.current
      && actionId === creditActionRequestRef.current && sameRoute(sourceRoute, routeFromLocation());
    setError("");
    resetPlayback(false);
    setCacheRequestAssetKeys((currentKeys) => (
      currentKeys.includes(target.assetKey) ? currentKeys : [...currentKeys, target.assetKey]
    ));
    try {
      const response = await ensureCache(target, line);
      if (epoch !== accountRequestEpochRef.current) return;
      updateCurrentMemberCredits(response.memberCredits);
      setJob(response.job);
      setAsset(response.asset);
      upsertTrackedItem({
        job: response.job,
        asset: response.asset,
        result: target
      });
      mergeCacheAssetIntoVisibleResults(response.asset);
      if (response.asset.status === "ready" && canNavigate()) {
        await openPlayer(response.asset.assetKey, target, { target: "currentTab", line });
      }
      if (canNavigate()) await refreshResultsInBackground();
      if (epoch !== accountRequestEpochRef.current) return;
      if (after === "historyRecache" && canNavigate()) {
        navigateToTab("library");
        await refreshHistoryAssetStatus();
      }
    } catch (cacheError) {
      if (epoch !== accountRequestEpochRef.current) return;
      handleRequestError(cacheError, copy.fallbackErrors.cacheRequest);
    } finally {
      if (epoch === accountRequestEpochRef.current) {
        setCacheRequestAssetKeys((currentKeys) => currentKeys.filter((assetKey) => assetKey !== target.assetKey));
      }
    }
  }

  function rememberPlayback(response: PlaybackResponse, result?: SearchResult) {
    const entry = {
      assetKey: response.assetKey,
      title: response.title,
      playedAt: new Date().toISOString(),
      contentType: response.media?.contentType,
      contentLength: response.media?.contentLength,
      result
    };
    setStoredHistory(current => {
      const latestHistory = readJsonStorage(historyKey, current.key === historyKey ? current.items : []);
      const previous = latestHistory.find(item => item.assetKey === response.assetKey);
      const next = [{
        ...entry,
        result: result ?? previous?.result,
        contentType: entry.contentType ?? previous?.contentType,
        contentLength: entry.contentLength ?? previous?.contentLength
      }, ...latestHistory.filter((item) => item.assetKey !== response.assetKey)].slice(0, 20);
      // Playback obtains a fresh URL by key. Do not persist signed addresses or catalog snapshots.
      const items = next.map(({ result: _result, ...item }) => item);
      writeJsonStorage(historyKey, items);
      return { key: historyKey, items };
    });
  }

  async function openPlayer(
    assetKey = asset?.assetKey,
    result?: SearchResult,
    options: { syncHistory?: boolean; target?: "newTab" | "currentTab"; line?: PlaybackLine } = {}
  ) {
    if (!assetKey) {
      return;
    }

    if (needsMembership(result)) return;
    if (options.target !== "currentTab") {
      const playerUrl = routeUrl(routeForCurrentView({
        detailAssetKey: undefined,
        playerAssetKey: assetKey,
        playerLine: options.line ?? preferredPlaybackLine
      }));
      const playerWindow = window.open(playerUrl, "_blank");
      if (playerWindow) {
        playerWindow.opener = null;
        return;
      }
    }

    const line = options.line ?? preferredPlaybackLine;
    const ownership = playbackOwnershipRef.current.begin({ assetKey, line });
    playbackRenewRequestRef.current += 1;
    setPlayback(undefined);
    setPlaybackQueue(undefined);
    setPlaybackOpening(true);
    await requestCreditAction({
      kind: "playback",
      assetKey,
      line,
      ownership,
      result,
      options: { syncHistory: options.syncHistory }
    });
  }

  async function executeOpenPlayer(
    assetKey = asset?.assetKey,
    line: PlaybackLine,
    result?: SearchResult,
    options: { syncHistory?: boolean } = {},
    ownership?: PlaybackOwnershipToken
  ) {
    if (!assetKey) {
      return;
    }
    const owner = playbackOwnershipRef.current;
    const token = ownership ?? owner.begin({ assetKey, line });
    if (!owner.isCurrent(token)) return;
    setPlaybackOpening(true);
    try {
      const admission = await requestPlaybackAdmission(assetKey, owner.ticketId(token), line);
      if (!owner.adoptTicket(token, admission.ticketId)) return;
      if (admission.status === "queued") {
        setPlayback(undefined);
        setPlaybackOpening(false);
        setPlaybackQueue({ admission, line, result, options, ownership: token });
        if (options.syncHistory !== false) {
          writeRoute(routeForCurrentView({ playerAssetKey: assetKey, playerLine: line }), "push");
        }
        return;
      }
      await enterAdmittedPlayback(admission, line, result, options, token);
    } catch (playbackError) {
      if (!owner.isCurrent(token)) return;
      resetPlayback(false);
      handleRequestError(playbackError, copy.fallbackErrors.playbackNotReady);
    }
  }

  async function enterAdmittedPlayback(
    admission: PlaybackAdmissionResponse,
    line: PlaybackLine,
    result?: SearchResult,
    options: { syncHistory?: boolean } = {},
    ownership?: PlaybackOwnershipToken
  ) {
    const owner = playbackOwnershipRef.current;
    const token = ownership ?? owner.current();
    if (!token || !owner.adoptTicket(token, admission.ticketId)) return;
    try {
      const response = await getPlayback(admission.assetKey, admission.ticketId, line);
      if (!owner.isCurrent(token)) return;
      const nextPlayback = {
        ...response,
        videoCodec: response.videoCodec ?? variantVideoCodec(result, admission.assetKey)
      };
      updateCurrentMemberCredits(nextPlayback.memberCredits);
      setPlaybackQueue(undefined);
      setPlaybackInitialSeekSeconds(pendingSeekSecondsRef.current);
      pendingSeekSecondsRef.current = undefined;
      setPlayback(nextPlayback);
      setPlaybackOpening(false);
      rememberPlayback(nextPlayback, result);
      if (options.syncHistory !== false) {
        writeRoute(routeForCurrentView({
          playerAssetKey: nextPlayback.assetKey,
          playerLine: line
        }), "push");
      }
    } catch (playbackError) {
      if (!owner.isCurrent(token)) return;
      resetPlayback(false);
      handleRequestError(playbackError, copy.fallbackErrors.playbackNotReady);
    }
  }

  async function renewCurrentPlayback(
    assetKey: string,
    line: RoutePlaybackLine = playback?.freePlayback ? "free" : (playback?.line ?? preferredPlaybackLine)
  ) {
    const owner = playbackOwnershipRef.current;
    const token = owner.current();
    if (!token || token.assetKey !== assetKey || token.line !== line) return undefined;
    const requestId = ++playbackRenewRequestRef.current;
    const isCurrent = () => owner.isCurrent(token) && requestId === playbackRenewRequestRef.current;
    if (line === "free") {
      try {
        const freeResult = playback?.assetKey === assetKey ? playback.freePlayback?.result : undefined;
        const response = await getDirectDownload(freeResult ? freeResult : { assetKey });
        if (!isCurrent()) return undefined;
        if (!isNotionPlaybackUrl(response.downloadUrl)) return undefined;
        const renewed = buildFreePlayback(
          response,
          freeResult,
          playback?.assetKey === assetKey ? playback.title : undefined
        );
        setPlayback((currentPlayback) => (
          currentPlayback?.assetKey === assetKey && currentPlayback.freePlayback
            ? { ...renewed, title: currentPlayback.title, videoCodec: currentPlayback.videoCodec }
            : currentPlayback
        ));
        rememberPlayback(renewed, freeResult);
        return renewed;
      } catch (renewError) {
        if (!isCurrent() || transientFailure(renewError)) return undefined;
        handleRequestError(renewError, "暂时无法刷新播放地址。");
        return undefined;
      }
    }
    try {
      const preview = await previewCreditAction({
        kind: "playback",
        assetKey,
        line,
        ownership: token,
        options: { syncHistory: false }
      });
      if (!isCurrent()) return undefined;
      updateCurrentMemberCreditsFromPreview(preview);

      if (preview.chargeable) {
        setPendingCreditAction({
          kind: "playback",
          assetKey,
          line,
          ownership: token,
          options: { syncHistory: false }
        });
        setCreditPreview(preview);
        setCreditConfirmOpen(true);
        return undefined;
      }

      const response = await getPlayback(assetKey, owner.ticketId(token), line);
      if (!isCurrent()) return undefined;
      updateCurrentMemberCredits(response.memberCredits);
      setPlayback((currentPlayback) => (
        currentPlayback?.assetKey === assetKey && currentPlayback.line === line
          ? { ...response, videoCodec: response.videoCodec ?? currentPlayback.videoCodec }
          : currentPlayback
      ));
      rememberPlayback(response);
      return response;
    } catch (renewError) {
      if (!isCurrent() || transientFailure(renewError)) return undefined;
      handleRequestError(renewError, copy.fallbackErrors.playbackNotReady);
      return undefined;
    }
  }

  function resetPlayback(invalidateCreditAction = true) {
    playbackOwnershipRef.current.invalidate();
    playbackRenewRequestRef.current += 1;
    if (invalidateCreditAction) {
      creditActionRequestRef.current += 1;
      creditConfirmBusyRef.current = false;
      setCreditConfirmOpen(false);
      setCreditConfirmLoading(false);
      setCreditPreview(undefined);
      setPendingCreditAction(undefined);
    }
    setPlayback(undefined);
    setPlaybackQueue(undefined);
    setPlaybackOpening(false);
    setPlaybackInitialSeekSeconds(undefined);
    if (invalidateCreditAction) {
      pendingSeekSecondsRef.current = undefined;
    }
  }

  function closePlayer() {
    resetPlayback();
    writeRoute(routeForCurrentView({
      playerAssetKey: undefined
    }), "replace");
  }

  useEffect(() => {
    if (!playback) return;
    const ticketId = playback.admission?.ticketId;
    const owner = playbackOwnershipRef.current;
    const token = owner.current();
    if (!token) return;
    let disposed = false;
    let pending = false;
    const keepAlive = async () => {
      if (disposed || pending || !owner.isCurrent(token)) return;
      pending = true;
      try {
        if (ticketId) {
          const admission = await requestPlaybackAdmission(playback.assetKey, ticketId, playback.line);
          owner.adoptTicket(token, admission.ticketId);
        } else {
          // Direct media links can outlive the login that obtained them.
          await checkAccess({ syncIdentities: false });
        }
      } catch (error) {
        // A failed network request is not a confirmed revocation.
        if (!disposed && owner.isCurrent(token) && isUnauthorizedError(error)) {
          handleRequestError(error, "登录已失效，请重新登录。");
        }
      } finally {
        pending = false;
      }
    };
    const timer = window.setInterval(keepAlive, ticketId ? 20_000 : 60_000);
    const handleVisibility = () => {
      if (document.visibilityState === "visible") void keepAlive();
    };
    document.addEventListener("visibilitychange", handleVisibility);
    window.addEventListener("online", keepAlive);
    return () => {
      disposed = true;
      window.clearInterval(timer);
      window.removeEventListener("online", keepAlive);
      document.removeEventListener("visibilitychange", handleVisibility);
    };
  }, [playback?.admission?.ticketId, playback?.assetKey, playback?.line]);

  function clearHistory() {
    setStoredHistory({ key: historyKey, items: [] });
    writeJsonStorage(historyKey, []);
    setHistoryAssetStatus({});
  }

  async function saveCollectionMark(assetKey: string, mark: CollectionMark, active: boolean) {
    if (!collectionReady) {showToast({title:"片单尚未就绪",description:"请在我的片单中刷新账号数据后重试。"});return;}
    if (collectionBusyRef.current) return;
    const epoch=collectionEpoch.current;
    collectionBusyRef.current=true;setCollectionBusy(true);
    try {
      const value=await markMemberCollection(assetKey, mark === "favorite" ? "wantToWatch" : mark, active, collectionRevision);
      if(epoch===collectionEpoch.current) acceptCollection(value);
    } catch(e) {
      if(epoch===collectionEpoch.current) {
        if (isUnauthorizedError(e)) { handleRequestError(e, "保存片单失败。"); return; }
        const message=e instanceof Error ? e.message : "保存失败，请刷新后重试。";
        setCollectionError(message);
        showToast({title:"片单保存失败",description:message});
      }
    } finally {if(epoch===collectionEpoch.current) {collectionBusyRef.current=false;setCollectionBusy(false);}}
  }
  function updateCollectionMark(result: ResultWithCache, mark: CollectionMark) {
    const entry=favorites.find(item=>item.assetKey===result.assetKey);
    const field=mark === "watching" ? "watchingAt" : mark === "watched" ? "watchedAt" : "wantToWatchAt";
    void saveCollectionMark(result.assetKey,mark,!entry?.[field]);
  }
  function toggleFavorite(result: ResultWithCache) { updateCollectionMark(result,"wantToWatch"); }
  function removeCollectionMark(assetKey: string, mark: CollectionMark) { void saveCollectionMark(assetKey,mark,false); }

  async function refreshHistoryAssetStatus() {
    if (!canPlay) return;

    const assetKeys = Array.from(new Set(history.map((item) => item.assetKey)));
    if (assetKeys.length === 0) {
      setHistoryAssetStatus({});
      return;
    }

    try {
      const statuses = await Promise.all(
        assetKeys.map(async (assetKey) => [
          assetKey,
          await getCacheAsset(assetKey)
        ] as const)
      );
      setHistoryAssetStatus(Object.fromEntries(statuses));
    } catch (historyStatusError) {
      handleRequestError(historyStatusError, copy.fallbackErrors.historyStatus);
    }
  }

  async function refreshCachedAssets(options: { force?: boolean } = {}) {
    if (!canPlay) return;

    // A completed mutation/job invalidates reads started before that change.
    if (options.force) cachedAssetsRefreshRef.current.reset();
    return cachedAssetsRefreshRef.current.run(
      signal => listCachedAssets(100, undefined, signal).then(response => response.items.map(item => item.asset)),
      {
        start: () => setCachedAssetsLoading(true),
        value: setCachedAssets,
        error: cachedAssetsError => handleRequestError(cachedAssetsError, copy.fallbackErrors.cachedTitles),
        finish: () => setCachedAssetsLoading(false)
      }
    );
  }

  function browseViewCacheKey(channel: BrowseChannel, view?: BrowseViewId) {
    return view ? `${channel}:${view}` : undefined;
  }

  function applyBrowseCache(entry: BrowseViewCacheEntry) {
    setBrowseResults(entry.results);
    setBrowseHasMore(entry.hasMore);
    setBrowseNextOffset(entry.nextOffset);
    setBrowseLoadMode(entry.mode);
    setBrowseCatalogRevision(entry.catalogRevision);
  }

  function saveBrowseView(key: string, persistentKey: string | undefined, entry: BrowseViewCacheEntry) {
    const snapshot = { ...entry, results: entry.results.map(catalogSnapshot) };
    browseViewCacheRef.current.set(key, snapshot);
    writeSession(`browse:${key}`, snapshot);
    if (persistentKey) void writeBrowseCache(persistentKey, snapshot);
  }

  function applyBrowseResponse(
    response: { results: ResultWithCache[]; hasMore?: boolean; nextOffset?: number; mode?: BrowseLoadMode; catalogRevision?: string; reset?: boolean },
    append: boolean,
    mode: BrowseLoadMode,
    cacheKey?: string,
    persistentCacheKey?: string
  ) {
    setBrowseResults((currentResults) => {
      const nextResults = mergeBrowsePage(currentResults, response.results, { append, reset: response.reset });
      if (cacheKey) {
        const entry = {
          refreshedAt: Date.now(),
          results: nextResults,
          hasMore: Boolean(response.hasMore),
          nextOffset: response.nextOffset ?? 0,
          mode: response.mode ?? mode,
          catalogRevision: response.catalogRevision
        };
        saveBrowseView(cacheKey, persistentCacheKey, entry);
      }
      return nextResults;
    });
    setBrowseHasMore(Boolean(response.hasMore));
    setBrowseNextOffset(response.nextOffset ?? 0);
    setBrowseLoadMode(response.mode ?? mode);
    setBrowseCatalogRevision(response.catalogRevision);
  }

  function refreshBrowseAssets(
    options: { append?: boolean; mode?: BrowseLoadMode; limit?: number; channel?: BrowseChannel; view?: BrowseViewId; force?: boolean } = {}
  ): boolean {
    const resolvedRequest = resolveBrowseRequest(browseView, options);
    const { append, limit, mode, view: requestView } = resolvedRequest;
    const requestChannel = options.channel ?? browseChannel;
    let seed = requestView === "lucky" ? routeFromLocation().params?.seed : undefined;
    if (requestView === "lucky" && !seed) {
      seed = String(Math.floor(Math.random() * 0x7fffffff));
      commitNavigation({ ...routeFromLocation(), params: { ...routeFromLocation().params, seed } }, "replace");
    }
    const cacheKey = `${currentAccountScopeKey}:${browseViewCacheKey(requestChannel, requestView)}:${seed ?? ""}`;
    const persistentCacheKey = browseCacheKey(
      currentAccountScopeKey,
      requestChannel,
      requestView
    );
    let cachedBrowseView = !append && !options.force
      ? browseViewCacheRef.current.get(cacheKey) ?? readSession<BrowseViewCacheEntry | undefined>(`browse:${cacheKey}`, undefined)
      : undefined;
    if (cachedBrowseView && Date.now() - (cachedBrowseView.refreshedAt ?? 0) > browseCacheTtlMs) {
      cachedBrowseView = undefined;
    }
    const requestStart = startBrowseRequest(browseRequestStateRef.current, {
      append,
      hasMore: browseHasMore,
      key: browseRouteLoadKey(requestChannel, requestView)
    });
    if (!requestStart.started) {
      return false;
    }
    const request = requestStart.request;
    browseRequestStateRef.current = requestStart.state;
    setBrowseLoadingMore(requestStart.state.loadingMore);
    if (!append) {
      setBrowseLoading(true);
    }
    void (async () => {
      try {
        if (requestView !== "lucky" && !append && !options.force && !cachedBrowseView) {
          const persistedEntry = await readBrowseCache<BrowseViewCacheEntry>(persistentCacheKey);
          if (!browseResponseIsCurrent(browseRequestStateRef.current.active, request)) return;
          if (persistedEntry) {
            cachedBrowseView = persistedEntry.value;
            browseViewCacheRef.current.set(cacheKey, cachedBrowseView);
          }
        }
        if (cachedBrowseView) {
          applyBrowseCache(cachedBrowseView);
          // Keep a seeded draw stable and avoid reloading on immediate back navigation.
          if (requestView === "lucky" || Date.now() - (cachedBrowseView.refreshedAt ?? 0) < 60_000) return;
        } else if (!append && requestView === "lucky") {
          setBrowseResults([]);
          setBrowseHasMore(false);
          setBrowseNextOffset(0);
          setBrowseLoadMode("random");
        }

        const offset = append ? browseNextOffset : 0;
        const response = await browseAssets(limit, offset, {
          mode,
          channel: requestChannel,
          view: requestView,
          seed,
          revision: append ? browseCatalogRevision : undefined
        });

        if (!browseResponseIsCurrent(browseRequestStateRef.current.active, request)) {
          return;
        }
        cancelBrowseRetry();
        // Preserve already loaded pages and scroll position when the catalog hasn't changed.
        if (cachedBrowseView && cachedBrowseView.results.length > response.results.length &&
            response.catalogRevision && response.catalogRevision === cachedBrowseView.catalogRevision && !response.reset) {
          const updated = { ...cachedBrowseView, refreshedAt: Date.now(),
            results: mergeBrowsePage(response.results, cachedBrowseView.results.slice(response.results.length), { append: true }) };
          saveBrowseView(cacheKey, persistentCacheKey, updated);
          applyBrowseCache(updated);
          return;
        }
        applyBrowseResponse(response, append, mode, cacheKey, persistentCacheKey);
      } catch (browseError) {
        if (browseResponseIsCurrent(browseRequestStateRef.current.active, request)) {
          if (cachedBrowseView && transientFailure(browseError)) return;
          if (cachedBrowseView) {
            browseViewCacheRef.current.delete(cacheKey);
            setBrowseResults([]);
            forgetSession(`browse:${cacheKey}`);
            void clearBrowseCache(persistentCacheKey);
          }
          handleRequestError(browseError, copy.fallbackErrors.browseTitles);
          if (!isUnauthorizedError(browseError) && !append) {
            browseRouteLoadRef.current = releaseFailedBrowseRoute(
              browseRouteLoadRef.current,
              request.key,
              append
            );
            scheduleBrowseRetry(request.key);
          }
        }
      } finally {
        const currentRequestState = browseRequestStateRef.current;
        const finishedRequestState = finishBrowseRequest(currentRequestState, request);
        if (finishedRequestState === currentRequestState) {
          return;
        }
        browseRequestStateRef.current = finishedRequestState;
        if (append) {
          setBrowseLoadingMore(finishedRequestState.loadingMore);
        } else {
          setBrowseLoading(false);
        }
      }
    })();
    return true;
  }

  function applyAuth(auth: AuthCheckResponse) {
    resetDiscoveryLoads();
    setSessionScope(auth.member?.id ?? auth.role);
    browseViewCacheRef.current.clear();
    setAuthRestoring(false);
    setRole(auth.role);
    setMember(auth.member);
    setAdminUnlocked(auth.role === "admin");
    const legacy=normalizeFavorites(readJsonStorage<FavoriteEntry[]>(favoriteKeyForIdentity(auth.role, auth.member?.id), []));
    setLegacyRecords(legacy.flatMap(entry => entry.doubanImport ? [entry.doubanImport] : []));
  }

  function completeAuth(auth: AuthCheckResponse) {
    setSessionNotice("");
    applyAuth(auth);
    if (auth.reviewDevices && auth.role === "member") setProfileOpen(true);
    setUnlocked(true);
    setAuthHandoffVersion((currentVersion) => currentVersion + 1);
  }

  function updateCurrentMemberCredits(credits: NonNullable<AuthCheckResponse["member"]>["credits"]) {
    if (!credits) {
      return;
    }

    setMember((currentMember) => (
      currentMember
        ? {
          ...currentMember,
          credits
        }
        : currentMember
    ));
  }

  function handleAdminRequestError(errorValue: unknown, fallback: string) {
    if (isUnauthorizedError(errorValue)) {
      handleRequestError(errorValue, fallback);
      return;
    }
    if (errorValue instanceof Error && errorValue.name === "AbortError") return;
    setAdminError(errorMessage(errorValue, fallback));
  }

  function beginAdminOperation(): AdminOperationToken | undefined {
    if (!adminUnlocked || adminOperationBusyRef.current) return undefined;
    const operation = { epoch: accountRequestEpochRef.current, id: ++adminOperationRequestRef.current };
    adminOperationBusyRef.current = true;
    setAdminLoading(true);
    setAdminError("");
    return operation;
  }

  function adminOperationIsCurrent(operation: AdminOperationToken) {
    return operation.epoch === accountRequestEpochRef.current && operation.id === adminOperationRequestRef.current;
  }

  function finishAdminOperation(operation: AdminOperationToken) {
    if (!adminOperationIsCurrent(operation)) return;
    adminOperationBusyRef.current = false;
    setAdminLoading(false);
  }

  function invalidateAdminRead(section: keyof typeof adminRefreshRef.current) {
    adminRefreshRef.current[section].reset();
    if (section === "audit") setLoginAuditLoading(false);
    if (section === "requests") setAdminMovieRequestsLoading(false);
    if (section === "notices") setAdminNoticesLoading(false);
    if (section === "jobs") setCacheJobsLoading(false);
  }

  function resetAdminContentLoads() {
    for (const refresh of Object.values(adminRefreshRef.current)) refresh.reset();
    adminOperationRequestRef.current += 1;
    adminOperationBusyRef.current = false;
    setAdminLoading(false);
    setAdminError("");
    setMemberBulkCredits(1);
    setMemberCreditEdits({});
    setMemberCodes([]);
    setAvailableAccessGroups([]);
    setMemberInvitations([]);
    setLoginAudit([]);
    setLoginAuditLoading(false);
    setAdminMovieRequests([]);
    setAdminMovieRequestsLoading(false);
    setAdminNotices([]);
    setAdminNoticesLoading(false);
    setCacheJobs([]);
    setCacheJobsLoading(false);
  }

  async function refreshMemberCodes() {
    if (!adminUnlocked) return;
    return adminRefreshRef.current.members.run(
      signal => Promise.all([listMemberCodes(signal), listMemberInvitations(signal)])
        .then(([codes, invitations]) => ({
          codes: codes.codes,
          invitations: invitations.invitations,
          availableAccessGroups: codes.availableAccessGroups
        })),
      {
        start: () => setAdminError(""),
        value: response => {
          setMemberCodes(response.codes);
          if (response.availableAccessGroups) {
            setAvailableAccessGroups(response.availableAccessGroups);
          }
          setMemberInvitations(current => response.invitations.map(invitation => ({
            ...invitation,
            code: current.find(item => item.id === invitation.id)?.code
          })));
        },
        error: errorValue => handleAdminRequestError(errorValue, copy.fallbackErrors.memberAccess),
        finish() {}
      }
    );
  }

  async function refreshLoginAudit() {
    if (!adminUnlocked) return;
    return adminRefreshRef.current.audit.run(
      signal => listLoginAudit(loginAuditLimit, signal).then(response => response.events),
      {
        start: () => { setAdminError(""); setLoginAuditLoading(true); }, value: setLoginAudit,
        error: errorValue => handleAdminRequestError(errorValue, copy.fallbackErrors.loginAudit),
        finish: () => setLoginAuditLoading(false)
      }
    );
  }

  async function refreshAdminMovieRequests() {
    if (!adminUnlocked) return;
    return adminRefreshRef.current.requests.run(
      signal => listMovieRequests(movieRequestLimit, signal).then(response => response.requests),
      {
        start: () => { setAdminError(""); setAdminMovieRequestsLoading(true); }, value: setAdminMovieRequests,
        error: errorValue => handleAdminRequestError(errorValue, copy.fallbackErrors.movieRequests),
        finish: () => setAdminMovieRequestsLoading(false)
      }
    );
  }

  async function refreshAdminNotices() {
    if (!adminUnlocked) return;
    return adminRefreshRef.current.notices.run(
      signal => listAdminNotices(100, signal).then(response => response.notices),
      {
        start: () => { setAdminError(""); setAdminNoticesLoading(true); }, value: setAdminNotices,
        error: errorValue => handleAdminRequestError(errorValue, "无法加载站内信。"),
        finish: () => setAdminNoticesLoading(false)
      }
    );
  }

  async function refreshCacheJobs() {
    if (!adminUnlocked) return;
    return adminRefreshRef.current.jobs.run(
      signal => listCacheJobs(adminCacheJobLimit, signal).then(response => response.jobs),
      {
        start: () => { setAdminError(""); setCacheJobsLoading(true); }, value: setCacheJobs,
        error: errorValue => handleAdminRequestError(errorValue, copy.fallbackErrors.cacheJobs),
        finish: () => setCacheJobsLoading(false)
      }
    );
  }

  async function retryAdminCacheJob(jobId: string) {
    const operation = beginAdminOperation();
    if (!operation) return;
    setCacheJobsLoading(true);
    try {
      const response = await retryCacheJob(jobId);
      if (!adminOperationIsCurrent(operation)) return;
      invalidateAdminRead("jobs");
      upsertTrackedItem({
        job: response.job,
        asset: response.asset
      });
      await refreshCacheJobs();
    } catch (retryError) {
      if (!adminOperationIsCurrent(operation)) return;
      handleAdminRequestError(retryError, copy.fallbackErrors.retryCacheJob);
    } finally {
      if (adminOperationIsCurrent(operation)) setCacheJobsLoading(false);
      finishAdminOperation(operation);
    }
  }

  async function deleteAdminCacheJob(jobId: string) {
    const operation = beginAdminOperation();
    if (!operation) return;
    setCacheJobsLoading(true);
    try {
      const response = await deleteCacheJob(jobId);
      if (!adminOperationIsCurrent(operation)) return;
      invalidateAdminRead("jobs");
      cachedAssetsRefreshRef.current.reset();
      if (response.jobId) {
        setTrackedItems((currentItems) => currentItems.filter((item) => item.job.id !== response.jobId));
      }
      if (response.assetKey) {
        setCachedAssets((currentAssets) => currentAssets.filter((item) => item.assetKey !== response.assetKey));
      }
      await refreshCacheJobs();
      if (!adminOperationIsCurrent(operation)) return;
      await refreshCachedAssets({ force: true });
    } catch (deleteError) {
      if (!adminOperationIsCurrent(operation)) return;
      handleAdminRequestError(deleteError, copy.fallbackErrors.deleteCacheEntry);
    } finally {
      if (adminOperationIsCurrent(operation)) setCacheJobsLoading(false);
      finishAdminOperation(operation);
    }
  }

  async function deleteAdminCachedAsset(assetKey: string) {
    const operation = beginAdminOperation();
    if (!operation) return;
    setCachedAssetsLoading(true);
    try {
      const response = await deleteCachedAsset(assetKey);
      if (!adminOperationIsCurrent(operation)) return;
      invalidateAdminRead("jobs");
      cachedAssetsRefreshRef.current.reset();
      if (response.assetKey) {
        setCachedAssets((currentAssets) => currentAssets.filter((item) => item.assetKey !== response.assetKey));
      }
      if (response.jobId) {
        setTrackedItems((currentItems) => currentItems.filter((item) => item.job.id !== response.jobId));
      }
      await refreshCacheJobs();
      if (!adminOperationIsCurrent(operation)) return;
      await refreshCachedAssets({ force: true });
    } catch (deleteError) {
      if (!adminOperationIsCurrent(operation)) return;
      handleAdminRequestError(deleteError, copy.fallbackErrors.deleteCachedVideo);
    } finally {
      if (adminOperationIsCurrent(operation)) setCachedAssetsLoading(false);
      finishAdminOperation(operation);
    }
  }

  async function updateAdminMovieRequestStatus(id: string, status: MovieRequestStatus) {
    const operation = beginAdminOperation();
    if (!operation) return;
    try {
      const response = await updateMovieRequestStatusApi(id, { status });
      if (!adminOperationIsCurrent(operation)) return;
      invalidateAdminRead("requests");
      setAdminMovieRequests((currentRequests) => currentRequests.map((request) => (
        request.id === id ? response.request : request
      )));
    } catch (requestError) {
      if (!adminOperationIsCurrent(operation)) return;
      handleAdminRequestError(requestError, copy.fallbackErrors.updateMovieRequest);
    } finally {
      finishAdminOperation(operation);
    }
  }

  async function createMemberNotice(input: Parameters<typeof createAdminNotice>[0]) {
    const operation = beginAdminOperation();
    if (!operation) return false;
    try {
      const response = await createAdminNotice(input);
      if (!adminOperationIsCurrent(operation)) return false;
      invalidateAdminRead("notices");
      setAdminNotices((currentNotices) => [
        response.notice,
        ...currentNotices.filter((notice) => notice.id !== response.notice.id)
      ]);
      showToast({
        title: "站内信已发送",
        description: response.notice.audience === "all" ? "所有成员都会看到这条公告。" : "目标成员会在站内信里看到它。",
        variant: "success"
      });
      return true;
    } catch (noticeError) {
      if (!adminOperationIsCurrent(operation)) return false;
      handleAdminRequestError(noticeError, "无法发送站内信。");
      return false;
    } finally {
      finishAdminOperation(operation);
    }
  }

  function setMemberCreditEdit(id: string, value: number) {
    setMemberCreditEdits((currentCredits) => ({
      ...currentCredits,
      [id]: value
    }));
  }

  async function updateMemberCredits(id: string) {
    const currentCode = memberCodes.find((code) => code.id === id);
    const submittedEdit = memberCreditEdits[id];
    const credits = submittedEdit ?? currentCode?.credits.remaining ?? 0;
    if (!Number.isFinite(credits) || credits < 0) {
      setAdminError(copy.admin.errors.creditNonNegative);
      return;
    }

    const operation = beginAdminOperation();
    if (!operation) return;
    try {
      const response = await setMemberCreditsApi(id, { credits });
      if (!adminOperationIsCurrent(operation)) return;
      invalidateAdminRead("members");
      setMemberCodes((currentCodes) => currentCodes.map((code) => (
        code.id === id
          ? { ...response.code, code: code.code }
          : code
      )));
      setMemberCreditEdits(current => Object.is(current[id], submittedEdit)
        ? { ...current, [id]: response.code.credits.remaining }
        : current);
    } catch (creditUpdateError) {
      if (!adminOperationIsCurrent(operation)) return;
      handleAdminRequestError(creditUpdateError, copy.fallbackErrors.updateCredits);
    } finally {
      finishAdminOperation(operation);
    }
  }

  async function updateMemberContentScopes(id: string, contentScopes: string[]) {
    const operation = beginAdminOperation();
    if (!operation) return false;
    try {
      const response = await setMemberContentScopesApi(id, { contentScopes });
      if (!adminOperationIsCurrent(operation)) return false;
      invalidateAdminRead("members");
      setMemberCodes((currentCodes) => currentCodes.map((code) => (
        code.id === id
          ? { ...response.code, code: code.code }
          : code
      )));
      return true;
    } catch (scopeUpdateError) {
      if (!adminOperationIsCurrent(operation)) return false;
      handleAdminRequestError(scopeUpdateError, "更新成员内容权限失败。");
      return false;
    } finally {
      finishAdminOperation(operation);
    }
  }

  async function adjustMemberCredits(delta: number) {
    const submittedEdits = memberCreditEdits;
    const normalizedDelta = Math.trunc(delta);
    if (!Number.isFinite(normalizedDelta) || normalizedDelta === 0) {
      setAdminError(copy.admin.errors.creditAdjustment);
      return;
    }

    const operation = beginAdminOperation();
    if (!operation) return;
    try {
      const response = await adjustMemberCreditsApi({ delta: normalizedDelta });
      if (!adminOperationIsCurrent(operation)) return;
      invalidateAdminRead("members");
      setMemberCodes((currentCodes) => response.codes.map((code) => {
        const currentCode = currentCodes.find((item) => item.id === code.id);
        return {
          ...code,
          code: currentCode?.code
        };
      }));
      setMemberCreditEdits(current => Object.fromEntries(Object.entries(current)
        .filter(([id, value]) => !Object.is(value, submittedEdits[id]))));
    } catch (creditUpdateError) {
      if (!adminOperationIsCurrent(operation)) return;
      handleAdminRequestError(creditUpdateError, copy.fallbackErrors.adjustCredits);
    } finally {
      finishAdminOperation(operation);
    }
  }

  async function generateResetInvitation(id: string) {
    const operation = beginAdminOperation();
    if (!operation) return false;
    try {
      const response = await createResetInvitation(id);
      if (!adminOperationIsCurrent(operation)) return false;
      invalidateAdminRead("members");
      setMemberInvitations((currentInvitations) => [
        response.invitation,
        ...currentInvitations.filter((invitation) => invitation.id !== response.invitation.id)
      ]);
      showToast({
        title: copy.toast.resetInviteCreated.title,
        description: copy.toast.resetInviteCreated.description,
        variant: "success"
      });
      return true;
    } catch (passcodeUpdateError) {
      if (!adminOperationIsCurrent(operation)) return false;
      handleAdminRequestError(passcodeUpdateError, copy.fallbackErrors.resetInvitation);
      return false;
    } finally {
      finishAdminOperation(operation);
    }
  }

  async function revokeMemberCode(id: string) {
    const operation = beginAdminOperation();
    if (!operation) return;
    try {
      const response = await revokeMemberAccessCode(id);
      if (!adminOperationIsCurrent(operation)) return;
      invalidateAdminRead("members");
      setMemberCodes((currentCodes) => currentCodes.map((code) => (
        code.id === id
          ? { ...response.code, code: code.code }
          : code
      )));
    } catch (revokeError) {
      if (!adminOperationIsCurrent(operation)) return;
      handleAdminRequestError(revokeError, copy.fallbackErrors.revokeCode);
    } finally {
      finishAdminOperation(operation);
    }
  }

  async function deleteMemberCode(id: string) {
    const operation = beginAdminOperation();
    if (!operation) return;
    try {
      await deleteMemberAccessCode(id);
      if (!adminOperationIsCurrent(operation)) return;
      invalidateAdminRead("members");
      setMemberCodes((currentCodes) => currentCodes.filter((code) => code.id !== id));
    } catch (deleteError) {
      if (!adminOperationIsCurrent(operation)) return;
      handleAdminRequestError(deleteError, copy.fallbackErrors.deleteCode);
    } finally {
      finishAdminOperation(operation);
    }
  }
  async function copyMemberCode(code: string) {
    try {
      await navigator.clipboard?.writeText(code);
      showToast({
        title: copy.toast.copied.title,
        description: copy.toast.copied.description,
        variant: "success"
      });
    } catch {
      showToast({
        title: copy.toast.copyFailed.title,
        description: copy.toast.copyFailed.description,
        variant: "error"
      });
    }
  }

  function resetCreditUsageRequest() {
    creditUsageRequestRef.current += 1;
    creditUsageAbortRef.current?.abort();
    creditUsageAbortRef.current = undefined;
    setCreditUsageLoading(false);
  }

  async function openOwnCreditUsage() {
    if (routeFromLocation().section !== "usage" || routeFromLocation().tab !== "profile") { navigatePage({ tab: "profile", browseChannel, browseView, query: "", section: "usage" }); return; }
    resetCreditUsageRequest();
    const epoch = accountRequestEpochRef.current;
    const requestId = creditUsageRequestRef.current;
    const controller = new AbortController();
    creditUsageAbortRef.current = controller;
    const isCurrent = () => epoch === accountRequestEpochRef.current
      && requestId === creditUsageRequestRef.current
      && !controller.signal.aborted
      && routeFromLocation().tab === "profile"
      && routeFromLocation().section === "usage";
    setCreditUsageOpen(true);
    setCreditUsageLoading(true);
    setCreditUsageError("");
    setCreditUsage(undefined);
    try {
      const response = await listOwnCreditUsage(100, controller.signal);
      if (!isCurrent()) return;
      setCreditUsage(response);
      updateCurrentMemberCredits(response.member?.credits);
    } catch (usageError) {
      if (!isCurrent()) return;
      if (isUnauthorizedError(usageError)) {
        handleRequestError(usageError, copy.fallbackErrors.spendingRecord);
        return;
      }
      setCreditUsageError(errorMessage(usageError, copy.fallbackErrors.spendingRecord));
    } finally {
      if (isCurrent()) {
        creditUsageAbortRef.current = undefined;
        setCreditUsageLoading(false);
      }
    }
  }

  function resetMemberContentLoads() {
    accountRequestEpochRef.current += 1;
    resetAdminContentLoads();
    profileSaveRequestRef.current += 1;
    profileSaveAbortRef.current?.abort();
    profileSaveAbortRef.current = undefined;
    profileSaveBusyRef.current = false;
    setProfileLoading(false);
    setProfileError("");
    sessionsRefreshRef.current.reset();
    setSessions([]);
    setSessionsLoading(false);
    setSessionsError("");
    resetCreditUsageRequest();
    setCreditUsage(undefined);
    setCreditUsageError("");
    setCreditUsageOpen(false);
    forumCreateRequestRef.current += 1;
    forumCreateBusyRef.current = false;
    forumListRequestRef.current += 1;
    setForumSubmitting(false);
    ownMovieRequestsRefreshRef.current.reset();
    ownNoticesRefreshRef.current.reset();
    forumThreadRequestRef.current += 1;
    forumReplyRequestRef.current += 1;
    setOwnMovieRequests([]);
    setOwnMovieRequestsLoaded(false);
    setMovieRequestLoading(false);
    setMovieRequestError("");
    setOwnNotices([]);
    setOwnNoticesLoaded(false);
    setNoticeLoading(false);
    setNoticeError("");
    setForumThread(undefined);
    setForumThreads([]);
    setForumThreadsLoaded(false);
    forumThreadsAutoLoadRef.current = false;
    setForumLoading(false);
    setForumThreadLoading(false);
    setForumReplySubmitting(false);
    setForumError("");
  }

  async function refreshOwnMovieRequests(showLoading = false) {
    if (role !== "member" && role !== "admin") return;
    if (showLoading) setMovieRequestLoading(true);
    return ownMovieRequestsRefreshRef.current.run(
      signal => listOwnMovieRequests(movieRequestLimit, signal).then(response => response.requests),
      {
        start: () => setMovieRequestError(""),
        value: requests => {
          setOwnMovieRequests(requests);
          setOwnMovieRequestsLoaded(true);
        },
        error: requestError => {
          if (isUnauthorizedError(requestError)) {
            handleRequestError(requestError, copy.fallbackErrors.movieRequests);
            return;
          }
          setMovieRequestError(errorMessage(requestError, copy.fallbackErrors.movieRequests));
        },
        finish: () => setMovieRequestLoading(false)
      }
    );
  }

  function openMovieRequestDialog() {
    if (routeFromLocation().section !== "requests" || routeFromLocation().tab !== "profile") { navigatePage({ tab: "profile", browseChannel, browseView, query: "", section: "requests" }); return; }
    setMovieRequestOpen(true);
    void refreshOwnMovieRequests(!ownMovieRequestsLoaded);
  }

  async function refreshOwnNotices(showLoading = false) {
    if (role !== "member") return;
    if (showLoading) setNoticeLoading(true);
    return ownNoticesRefreshRef.current.run(
      signal => listOwnNotices(100, signal).then(response => response.notices),
      {
        start: () => setNoticeError(""),
        value: notices => {
          setOwnNotices(notices);
          setOwnNoticesLoaded(true);
        },
        error: noticeListError => {
          if (isUnauthorizedError(noticeListError)) {
            handleRequestError(noticeListError, "无法加载站内信。");
            return;
          }
          setNoticeError(errorMessage(noticeListError, "无法加载站内信。"));
        },
        finish: () => setNoticeLoading(false)
      }
    );
  }

  function openNoticeInbox() {
    if (routeFromLocation().section !== "notices" || routeFromLocation().tab !== "profile") { navigatePage({ tab: "profile", browseChannel, browseView, query: "", section: "notices" }); return; }
    setNoticeInboxOpen(true);
    void refreshOwnNotices(true);
  }

  async function markNoticeRead(id: string) {
    const epoch = accountRequestEpochRef.current;
    setNoticeLoading(true);
    setNoticeError("");
    try {
      const response = await markOwnNoticeRead(id);
      if (epoch !== accountRequestEpochRef.current) return;
      ownNoticesRefreshRef.current.reset();
      setOwnNotices((currentNotices) => currentNotices.map((notice) => (
        notice.id === id ? response.notice : notice
      )));
    } catch (noticeReadError) {
      if (epoch !== accountRequestEpochRef.current) return;
      if (isUnauthorizedError(noticeReadError)) {
        handleRequestError(noticeReadError, "无法标记已读。");
        return;
      }
      setNoticeError(errorMessage(noticeReadError, "无法标记已读。"));
    } finally {
      if (epoch === accountRequestEpochRef.current) setNoticeLoading(false);
    }
  }

  async function submitMovieRequest(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const text = movieRequestText.trim();
    if (!text) {
      setMovieRequestError(copy.request.errors.describe);
      return;
    }

    const epoch = accountRequestEpochRef.current;
    setMovieRequestLoading(true);
    setMovieRequestError("");
    try {
      const response = await createMovieRequest({ text });
      if (epoch !== accountRequestEpochRef.current) return;
      ownMovieRequestsRefreshRef.current.reset();
      setOwnMovieRequests((currentRequests) => [
        response.request,
        ...currentRequests.filter((request) => request.id !== response.request.id)
      ]);
      setOwnMovieRequestsLoaded(true);
      setMovieRequestText(current => current.trim() === text ? "" : current);
      showToast({
        title: copy.toast.requestSubmitted.title,
        description: copy.toast.requestSubmitted.description,
        variant: "success"
      });
    } catch (requestError) {
      if (epoch !== accountRequestEpochRef.current) return;
      if (isUnauthorizedError(requestError)) {
        handleRequestError(requestError, copy.fallbackErrors.submitRequest);
        return;
      }
      setMovieRequestError(errorMessage(requestError, copy.fallbackErrors.submitRequest));
    } finally {
      if (epoch === accountRequestEpochRef.current) setMovieRequestLoading(false);
    }
  }

  async function openForumThread(threadId: string, options: { showLoading?: boolean } = {}) {
    const epoch = accountRequestEpochRef.current;
    const requestId = ++forumThreadRequestRef.current;
    const isCurrent = () => epoch === accountRequestEpochRef.current
      && requestId === forumThreadRequestRef.current
      && routeFromLocation().tab === "forum"
      && routeFromLocation().threadId === threadId;
    if (options.showLoading ?? true) setForumThreadLoading(true);
    setForumError("");
    try {
      const response = await getForumThread(threadId);
      if (!isCurrent()) return;
      setForumThread(response.thread);
      setForumReplyText(readSession(`draft:reply:${member?.id ?? role}:${threadId}`, ""));
    } catch (forumThreadError) {
      if (!isCurrent()) return;
      if (isUnauthorizedError(forumThreadError)) {
        handleRequestError(forumThreadError, copy.fallbackErrors.forum);
        return;
      }
      setForumError(errorMessage(forumThreadError, copy.fallbackErrors.forum));
    } finally {
      if (isCurrent()) setForumThreadLoading(false);
    }
  }

  async function refreshForumThreads(showLoading = true) {
    const epoch = accountRequestEpochRef.current;
    const requestId = ++forumListRequestRef.current;
    const isCurrent = () => epoch === accountRequestEpochRef.current && requestId === forumListRequestRef.current;
    setForumThreadsLoaded(true);
    if (showLoading) {
      setForumLoading(true);
    }
    setForumError("");
    try {
      const response = await listForumThreads(forumThreadLimit);
      if (!isCurrent()) return;
      setForumThreads(response.threads);
      const currentThreadId = routeFromLocation().threadId ?? forumThread?.id;
      const nextThreadId = currentThreadId;
      if (nextThreadId) {
        await openForumThread(nextThreadId, { showLoading: false });
      } else {
        setForumThread(undefined);
      }
    } catch (forumListError) {
      if (!isCurrent()) return;
      if (isUnauthorizedError(forumListError)) {
        handleRequestError(forumListError, copy.fallbackErrors.forum);
        return;
      }
      setForumError(errorMessage(forumListError, copy.fallbackErrors.forum));
    } finally {
      if (isCurrent()) setForumLoading(false);
    }
  }

  async function submitForumThread(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const title = forumDraftTitle.trim();
    const body = forumDraftBody.trim();
    if (!title) {
      setForumError(copy.forum.errors.titleRequired);
      return;
    }
    if (!body) {
      setForumError(copy.forum.errors.bodyRequired);
      return;
    }
    if (forumCreateBusyRef.current) return;
    const submittedRoute = routeFromLocation();
    if (submittedRoute.tab !== "forum") return;
    const epoch = accountRequestEpochRef.current;
    const requestId = ++forumCreateRequestRef.current;
    const ownsRequest = () => epoch === accountRequestEpochRef.current && requestId === forumCreateRequestRef.current;
    const isCurrent = () => ownsRequest() && sameRoute(routeFromLocation(), submittedRoute);
    forumCreateBusyRef.current = true;
    setForumSubmitting(true);
    setForumError("");
    try {
      const response = await createForumThread({ title, body });
      if (!isCurrent()) return;
      forumListRequestRef.current += 1;
      forumThreadRequestRef.current += 1;
      forumReplyRequestRef.current += 1;
      setForumLoading(false);
      setForumThreadLoading(false);
      setForumReplySubmitting(false);
      setForumThreads((currentThreads) => [
        response.thread,
        ...currentThreads.filter((thread) => thread.id !== response.thread.id)
      ].slice(0, forumThreadLimit));
      setForumThread(response.thread);
      commitNavigation({ ...routeFromLocation(), tab: "forum", page: "thread", threadId: response.thread.id }, "push");
      setForumThreadsLoaded(true);
      setForumDraftTitle(current => current.trim() === title ? "" : current);
      setForumDraftBody(current => current.trim() === body ? "" : current);
      setForumReplyText("");
    } catch (forumCreateError) {
      if (!isCurrent()) return;
      if (isUnauthorizedError(forumCreateError)) {
        handleRequestError(forumCreateError, copy.fallbackErrors.submitForumThread);
        return;
      }
      setForumError(errorMessage(forumCreateError, copy.fallbackErrors.submitForumThread));
    } finally {
      if (ownsRequest()) {
        forumCreateBusyRef.current = false;
        setForumSubmitting(false);
      }
    }
  }

  async function submitForumReply(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const body = forumReplyText.trim();
    if (!forumThread) return;
    if (!body) {
      setForumError(copy.forum.errors.replyRequired);
      return;
    }

    const threadId = forumThread.id;
    const epoch = accountRequestEpochRef.current;
    const requestId = ++forumReplyRequestRef.current;
    const isCurrent = () => epoch === accountRequestEpochRef.current
      && requestId === forumReplyRequestRef.current
      && routeFromLocation().tab === "forum"
      && routeFromLocation().threadId === threadId;
    if (!isCurrent()) return;
    setForumReplySubmitting(true);
    setForumError("");
    try {
      const response = await createForumReply(threadId, { body });
      if (!isCurrent()) return;
      // Reads started before this reply must not hide the accepted reply.
      forumThreadRequestRef.current += 1;
      forumListRequestRef.current += 1;
      setForumLoading(false);
      setForumThreadLoading(false);
      setForumThread(response.thread);
      setForumThreads((currentThreads) => [
        response.thread,
        ...currentThreads.filter((thread) => thread.id !== response.thread.id)
      ].slice(0, forumThreadLimit));
      setForumReplyText(current => current.trim() === body ? "" : current);
    } catch (forumReplyError) {
      if (!isCurrent()) return;
      if (isUnauthorizedError(forumReplyError)) {
        handleRequestError(forumReplyError, copy.fallbackErrors.submitForumReply);
        return;
      }
      setForumError(errorMessage(forumReplyError, copy.fallbackErrors.submitForumReply));
    } finally {
      if (isCurrent()) setForumReplySubmitting(false);
    }
  }

  async function openMemberCreditUsage(id: string) {
    resetCreditUsageRequest();
    const epoch = accountRequestEpochRef.current;
    const requestId = creditUsageRequestRef.current;
    const controller = new AbortController();
    creditUsageAbortRef.current = controller;
    const isCurrent = () => epoch === accountRequestEpochRef.current
      && requestId === creditUsageRequestRef.current && !controller.signal.aborted;
    setCreditUsageOpen(true);
    setCreditUsageLoading(true);
    setCreditUsageError("");
    setCreditUsage(undefined);
    try {
      const response = await listMemberCreditUsage(id, 100, controller.signal);
      if (!isCurrent()) return;
      setCreditUsage(response);
      setMemberCodes((currentCodes) => currentCodes.map((code) => (
        code.id === id && response.member
          ? { ...code, credits: response.member.credits }
          : code
      )));
    } catch (usageError) {
      if (!isCurrent()) return;
      if (isUnauthorizedError(usageError)) {
        handleRequestError(usageError, copy.fallbackErrors.memberSpendingRecord);
        return;
      }
      setCreditUsageError(errorMessage(usageError, copy.fallbackErrors.memberSpendingRecord));
    } finally {
      if (isCurrent()) {
        creditUsageAbortRef.current = undefined;
        setCreditUsageLoading(false);
      }
    }
  }

  async function saveOwnProfile(name: string, newPasscode?: string) {
    if (profileSaveBusyRef.current) return;
    const epoch = accountRequestEpochRef.current;
    const requestId = ++profileSaveRequestRef.current;
    const controller = new AbortController();
    profileSaveAbortRef.current = controller;
    const isCurrent = () => epoch === accountRequestEpochRef.current
      && requestId === profileSaveRequestRef.current && !controller.signal.aborted;
    profileSaveBusyRef.current = true;
    setProfileLoading(true);
    setProfileError("");
    try {
      const response = await updateMemberProfile({ name, newPasscode }, controller.signal);
      if (!isCurrent() || response.code.id !== member?.id) return;
      if (newPasscode) setAccessKey(newPasscode);
      setMember((current) => current?.id === response.code.id
        ? { ...current, name: response.code.name, credits: response.code.credits }
        : current);
      setProfileOpen(false);
      showToast({
        title: copy.toast.profileSaved.title,
        description: newPasscode ? copy.toast.profileSaved.withPasscode : copy.toast.profileSaved.nameOnly,
        variant: "success"
      });
    } catch (profileUpdateError) {
      if (!isCurrent()) return;
      if (isUnauthorizedError(profileUpdateError)) {
        handleRequestError(profileUpdateError, copy.fallbackErrors.updateProfile);
        return;
      }
      setProfileError(errorMessage(profileUpdateError, copy.fallbackErrors.updateProfile));
    } finally {
      if (isCurrent()) {
        profileSaveAbortRef.current = undefined;
        profileSaveBusyRef.current = false;
        setProfileLoading(false);
      }
    }
  }

  async function refreshSessions() {
    return sessionsRefreshRef.current.run(
      signal => listDevices(role === "admin", signal).then(response => response.devices),
      {
        start: () => {
          setSessionsLoading(true);
          setSessionsError("");
        },
        value: setSessions,
        error: sessionError => {
          if (isUnauthorizedError(sessionError)) {
            handleRequestError(sessionError, "无法加载已登录设备。");
            return;
          }
          setSessionsError(errorMessage(sessionError, "无法加载已登录设备。"));
        },
        finish: () => setSessionsLoading(false)
      }
    );
  }

  async function removeSession(id: string) {
    const epoch = accountRequestEpochRef.current;
    setSessionsError("");
    try {
      const { self } = await revokeDevice(id, role === "admin");
      if (epoch !== accountRequestEpochRef.current) return;
      if (self) lockCinema();
      else await refreshSessions();
    } catch (sessionError) {
      if (epoch !== accountRequestEpochRef.current) return;
      if (isUnauthorizedError(sessionError)) {
        handleRequestError(sessionError, "无法退出该设备。");
        return;
      }
      setSessionsError(errorMessage(sessionError, "无法退出该设备。"));
    }
  }

  function resetDiscoveryLoads() {
    resetPlayback();
    for (const downloadWindow of downloadWindowsRef.current) downloadWindow.close();
    downloadWindowsRef.current.clear();
    resetMemberContentLoads();
    resetCollectionSession();
    detailRequestRef.current += 1;
    setRoutedDetailResult(undefined);
    setDetailLoading(false);
    setDetailError("");
    librarySearchRequestRef.current += 1;
    librarySearchAbortRef.current?.abort();
    librarySearchAbortRef.current = undefined;
    setSearchLoading(false);
    setResults([]);
    browseRequestStateRef.current = invalidateBrowseRequests(browseRequestStateRef.current);
    browseViewCacheRef.current.clear();
    browseRouteLoadRef.current = "";
    cancelBrowseRetry();
    setBrowseResults([]);
    setBrowseLoading(false);
    setBrowseLoadingMore(false);
    setBrowseHasMore(false);
    setBrowseNextOffset(0);
    setBrowseCatalogRevision(undefined);
    historyInitializedRef.current = false;
    directoryRequestRef.current += 1;
    directoryAbortRef.current?.abort();
    directoryAbortRef.current = undefined;
    personDetailRequestRef.current += 1;
    personWorksRequestRef.current += 1;
    searchPreviewRequestRef.current += 1;
    personDetailAbortRef.current?.abort();
    personWorksAbortRef.current?.abort();
    searchAbortRef.current?.abort();
    personDetailAbortRef.current = undefined;
    personWorksAbortRef.current = undefined;
    searchAbortRef.current = undefined;
    cachedAssetsRefreshRef.current.reset();
    setPersonId(undefined);
    setPerson(undefined);
    setPersonWorks([]);
    setPersonWorksLoading(false);
    setPersonWorksError("");
    extrasRequestRef.current += 1;
    setExtrasLoading(false);
    setExtrasLoadingMore(false);
    setExtrasLoadedForAccount(undefined);
    setExtrasResults([]);
    setSearchPreviewLoading(false);
    setSearchPreviewResults([]);
    setSearchPreviewPeople([]);
    setSearchDialogError("");
    setSearchSavedAt(0);
    setPersonError("");
    setPersonLoading(false);
    setDirectoryRequestedQuery(undefined);
    setDirectoryPeople([]);
    setDirectoryNextOffset(undefined);
    setDirectoryTotal(0);
    setDirectoryWorkRelationshipCount(0);
    setDirectoryError("");
    setDirectoryLoading(false);
    setDirectoryLoadingMore(false);
    setCachedAssetsLoading(false);
    setCachedAssets([]);
  }

  async function signOut() {
    if (signOutBusyRef.current) return;
    const epoch = accountRequestEpochRef.current;
    signOutBusyRef.current = true;
    try {
      await logout();
      if (epoch === accountRequestEpochRef.current) lockCinema();
    } catch (logoutError) {
      if (epoch !== accountRequestEpochRef.current) return;
      if (isUnauthorizedError(logoutError)) lockCinema();
      else showToast({ title: "退出未完成", description: errorMessage(logoutError, "请检查网络后重试。") });
    } finally {
      signOutBusyRef.current = false;
    }
  }

  function lockCinema() {
    resetDiscoveryLoads();
    clearSessionState();
    void clearBrowseCache();
    setSearchSessionReady("");
    setSearchDraft("");
    setSubmittedSearch(undefined);
    setSearchPreviewResults([]);
    clearAccessKey();
    setAuthRestoring(false);
    setUnlocked(false);
    setRole(undefined);
    setMember(undefined);
    setProfileOpen(false);
    setVipOpen(false);
    setVipPrompt("");
    setProfileError("");
    setCreditUsageOpen(false);
    setCreditUsageError("");
    setCreditUsage(undefined);
    setCreditConfirmOpen(false);
    setCreditConfirmLoading(false);
    setCreditPreview(undefined);
    setPendingCreditAction(undefined);
    setPlaybackOpening(false);
    setMovieRequestOpen(false);
    setMovieRequestText("");
    setMovieRequestError("");
    setOwnMovieRequests([]);
    setOwnMovieRequestsLoaded(false);
    setNoticeInboxOpen(false);
    setNoticeLoading(false);
    setNoticeError("");
    setOwnNotices([]);
    setOwnNoticesLoaded(false);
    setAdminNotices([]);
    setAdminNoticesLoading(false);
    setForumThreads([]);
    setForumThread(undefined);
    setForumThreadsLoaded(false);
    forumThreadsAutoLoadRef.current = false;
    setForumLoading(false);
    setForumThreadLoading(false);
    setForumSubmitting(false);
    setForumReplySubmitting(false);
    setForumError("");
    setForumDraftTitle("");
    setForumDraftBody("");
    setForumReplyText("");
    setAdminUnlocked(false);
    setActiveTab("library");
    setBrowseChannel("recommended");
    setQuery("");
    setResults([]);
    setFavorites([]);
    setBrowseResults([]);
    setBrowseLoading(false);
    browseRouteLoadRef.current = "";
    cancelBrowseRetry();
    setBrowseLoadingMore(false);
    setBrowseHasMore(false);
    setBrowseNextOffset(0);
    setBrowseCatalogRevision(undefined);
    resetPlayback();
    setJob(undefined);
    setAsset(undefined);
    setMemberCodes([]);
    setAvailableAccessGroups([]);
    setMemberInvitations([]);
    setMemberBulkCredits(1);
    setCacheJobs([]);
    setLoginAudit([]);
    setAdminMovieRequests([]);
    setTrackedItems([]);
    setCacheRequestAssetKeys([]);
    setDownloadRequestAssetKeys([]);
    setDirectDownloadDialog(undefined);
    setCachedAssets([]);
    historyInitializedRef.current = false;
    setBrowseView(defaultBrowseView("recommended"));
    setDetailAssetKey(undefined);
    writeRoute({
      tab: "library",
      browseChannel: "recommended",
      browseView: defaultBrowseView("recommended"),
      query: ""
    }, "replace");
  }

  useEffect(() => {
    if (!unlocked) {
      return;
    }

    function handleSearchShortcut(event: KeyboardEvent) {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        openSearchDialog();
      }
    }

    window.addEventListener("keydown", handleSearchShortcut);
    return () => window.removeEventListener("keydown", handleSearchShortcut);
  }, [unlocked, searchSessionReady]);

  useEffect(() => {
    if (!unlocked || searchSessionReady !== currentAccountScopeKey || (!searchOpen && locationRoute.page !== "search") || !submittedSearch) {
      searchPreviewRequestRef.current += 1;
      setSearchDialogError("");
      setSearchPreviewLoading(false);
      return;
    }

    if (searchSavedAt && Date.now() - searchSavedAt < 10 * 60_000) return;
    const normalizedQuery = submittedSearch.query;
    const requestId = searchPreviewRequestRef.current + 1;
    searchPreviewRequestRef.current = requestId;

    if (!normalizedQuery) {
      setSearchPreviewResults([]);
      setSearchPreviewPeople([]);
      setSearchDialogError("");
      setSearchPreviewLoading(false);
      return;
    }

    setSearchDialogError("");
    setSearchPreviewLoading(true);
    const controller = new AbortController();
    searchAbortRef.current = controller;
    const isCurrent = () => searchPreviewRequestRef.current === requestId && !controller.signal.aborted;
    const timer = window.setTimeout(async () => {
      const errors = { works: "", people: "" };
      const failed = (section: keyof typeof errors, previewError: unknown) => {
        if (isUnauthorizedError(previewError)) {
          handleRequestError(previewError, copy.fallbackErrors.searchFailed);
          return;
        }
        errors[section] = `${section === "works" ? "影片搜索" : "人物搜索"}：${cacheErrorLabel(errorMessage(previewError, copy.fallbackErrors.searchFailed))}`;
        setSearchDialogError(Object.values(errors).filter(Boolean).join("；"));
      };
      const finish = () => {};
      await Promise.all([
        loadIndependentSection(
          signal => searchAssets(normalizedQuery, undefined, signal, {
            includeExtras: canAccessExtras && searchIncludeExtras
          }),
          {
            signal: controller.signal, isCurrent,
            value: response => setSearchPreviewResults(response.results),
            error: error => { setSearchPreviewResults([]); failed("works", error); },
            finish
          }
        ),
        peopleEnabled ? loadIndependentSection(signal => searchPeople(normalizedQuery, 20, 0, signal), {
          signal: controller.signal, isCurrent,
          value: response => setSearchPreviewPeople(response.people),
          error: error => { setSearchPreviewPeople([]); failed("people", error); },
          finish
        }) : undefined
      ]);
      if (isCurrent()) {
        searchAbortRef.current = undefined;
        setSearchSavedAt(errors.works || errors.people ? 0 : Date.now());
        setSearchPreviewLoading(false);
      }
    }, 0);

    return () => {
      window.clearTimeout(timer);
      controller.abort();
      if (searchAbortRef.current === controller) searchAbortRef.current = undefined;
      searchPreviewRequestRef.current += 1;
    };
  }, [submittedSearch, searchOpen, locationRoute.page, unlocked, searchSessionReady, member?.id, role, peopleEnabled, canAccessExtras, searchIncludeExtras]);

  useEffect(() => {
    if (!canAccessExtras) {
      setSearchIncludeExtras(false);
      setExtrasResults([]);
      setExtrasLoadedForAccount(undefined);
      if (activeTab === "extras") {
        setActiveTab("home");
      }
      return;
    }
    if (unlocked && activeTab === "extras" && extrasLoadedForAccount !== currentAccountScopeKey && !extrasLoading) {
      void refreshExtrasAssets();
    }
  }, [unlocked, activeTab, canAccessExtras, currentAccountScopeKey, extrasLoadedForAccount]);

  useEffect(() => {
    if (!unlocked) {
      return;
    }

    getCreditPolicy()
      .then(setCreditPolicy)
      .catch(() => {
        setCreditPolicy(defaultCreditPolicy);
      });
  }, [unlocked]);

  useEffect(() => {
    const activeItems = trackedItems.filter((item) => trackedCacheNeedsStatusRefresh(item));
    if (activeItems.length === 0) {
      return;
    }

    return startVisiblePoll(async (isActive) => {
      try {
        // Sequential requests also bound amplification when many jobs are tracked.
        const responses = [];
        for (const item of activeItems) {
          if (!isActive() || document.hidden) return;
          responses.push(await getCacheStatus(item.job.id));
        }
        if (!isActive()) return false;
        const responseByJobId = new Map(responses.map((response) => [response.job.id, response]));

        setTrackedItems((currentItems) =>
          currentItems.map((item) => {
            const response = responseByJobId.get(item.job.id);
            return response
              ? mergeTrackedItem(item, {
                job: response.job,
                asset: response.asset,
                result: item.result
              })
              : item;
          })
        );

        const focusedResponse = job?.id ? responseByJobId.get(job.id) : undefined;
        if (focusedResponse) {
          setJob(focusedResponse.job);
          setAsset(focusedResponse.asset);
        }

        responses.forEach((response) => mergeCacheAssetIntoVisibleResults(response.asset));

        if (responses.some((response) => response.asset?.status === "ready" || response.job.status === "failed")) {
          await refreshResultsInBackground();
          if (activeTab === "cached" || activeTab === "tasks") {
            await refreshCachedAssets({ force: true });
          }
        }
      } catch (statusError) {
        if (!isActive()) return false;
        handleRequestError(statusError, copy.fallbackErrors.statusRefresh);
        throw statusError;
      }
    }, 5_000);
  }, [trackedPollKey, job?.id, query, activeTab]);

  useEffect(() => {
    if (!authRestoring) {
      return;
    }

    let cancelled = false;
    checkAccess()
      .then((auth) => {
        if (cancelled) {
          return;
        }
        completeAuth(auth);
      })
      .catch((authError) => {
        if (cancelled) {
          return;
        }
        setAuthRestoring(false);
        if (isUnauthorizedError(authError)) handleRequestError(authError, copy.access.errors.passcodeMismatch);
        else setConnectionFailed(true);
      });

    return () => {
      cancelled = true;
    };
  }, [authRestoring, unlocked]);

  useEffect(() => {
    if (!unlocked || !role || authHandoffVersion === 0) {
      return;
    }

    scheduleCurrentBrowseRoute(routeForCurrentView());
  }, [authHandoffVersion, role, unlocked]);

  useEffect(() => {
    if (!unlocked || !role || historyInitializedRef.current) {
      return;
    }

    historyInitializedRef.current = true;
    const initialPermittedRoute = permittedRoute({
      ...routeFromLocation(),
      tab: routeFromLocation().tab,
      browseChannel: initialRoute.browseChannel,
      browseView: initialRoute.browseView,
      query,
      personId: routeFromLocation().personId,
      detailAssetKey: routeFromLocation().detailAssetKey,
      playerAssetKey: routeFromLocation().playerAssetKey
    });
    setActiveTab(initialPermittedRoute.tab);
    setBrowseChannel(initialPermittedRoute.browseChannel);
    setBrowseView(initialPermittedRoute.browseView);
    setQuery(initialPermittedRoute.query);
    setPersonId(initialPermittedRoute.personId);
    setDetailAssetKey(initialPermittedRoute.detailAssetKey);
    writeRoute(
      initialPermittedRoute.playerAssetKey
        ? { ...initialPermittedRoute, playerLine: "free" }
        : initialPermittedRoute,
      "replace"
    );

    if (initialPermittedRoute.query.trim() && initialPermittedRoute.tab === "library" && initialPermittedRoute.page !== "search") {
      void refreshResults({ showLoading: true, activateLibrary: false }, initialPermittedRoute.query);
    }

    if (initialPermittedRoute.personId) {
      void loadPersonDetail(initialPermittedRoute.personId);
    }

    if (initialPermittedRoute.detailAssetKey) {
      void loadLibraryDetail(initialPermittedRoute.detailAssetKey);
    }

    if (initialPermittedRoute.playerAssetKey) {
      pendingSeekSecondsRef.current = initialPermittedRoute.playerStartSeconds;
      void enterFreePlayback(initialPermittedRoute.playerAssetKey, undefined, { syncHistory: false });
    }
  }, [activeTab, initialRoute.playerAssetKey, query, role, unlocked]);

  useEffect(() => {
    function applyRouteFromHistory(event: PopStateEvent) {
      const requestedRoute = routeFromLocation();
      setSearchOpen(false);
      const nextRoute = permittedRoute(requestedRoute);
      const nextQuery = nextRoute.query.trim();

      const canonicalUrl = routeUrl(nextRoute);
      const currentUrl = `${window.location.pathname}${window.location.search}`;
      if (!sameRoute(requestedRoute, nextRoute) || canonicalUrl !== currentUrl) {
        writeRoute(nextRoute, "replace");
      }

      if (nextRoute.tab === "library" && !nextRoute.detailAssetKey) {
        queueLibraryScrollRestore(nextRoute);
      }

      setError("");
      setActiveTab(nextRoute.tab);
      setBrowseChannel(nextRoute.browseChannel);
      setBrowseView(nextRoute.browseView);
      setQuery(nextRoute.query);
      if (nextRoute.tab === "people" && !nextRoute.personId) setDirectoryQuery(nextRoute.query);
      setPersonId(nextRoute.personId);
      setDetailAssetKey(nextRoute.detailAssetKey);
      setDetailOpenedFromSearch(false);

      if (nextRoute.detailAssetKey) {
        void loadLibraryDetail(nextRoute.detailAssetKey);
      } else {
        detailRequestRef.current += 1;
        setRoutedDetailResult(undefined);
        setDetailLoading(false);
      }

      if (nextRoute.personId) {
        void loadPersonDetail(nextRoute.personId);
      } else {
        setPerson(undefined);
        setPersonWorks([]);
        setPersonError("");
      }

      if (!nextRoute.playerAssetKey) {
        resetPlayback();
      }

      if (nextQuery && nextRoute.tab === "library" && nextRoute.page !== "search") {
        void refreshResults({ showLoading: true, activateLibrary: false }, nextQuery);
      } else {
        setResults([]);
      }

      if (nextRoute.tab === "cached") {
        void refreshCachedAssets();
      }

      if (nextRoute.tab === "history") {
        void refreshHistoryAssetStatus();
      }

      if (nextRoute.playerAssetKey && (nextRoute.playerAssetKey !== playback?.assetKey || !playback?.freePlayback)) {
        pendingSeekSecondsRef.current = nextRoute.playerStartSeconds;
        void enterFreePlayback(nextRoute.playerAssetKey, undefined, { syncHistory: false });
      }
      if (canPlay && nextRoute.playerAssetKey && nextRoute.playerLine !== "free") {
        writeRoute({ ...nextRoute, playerLine: "free" }, "replace");
      }
    }

    window.addEventListener("popstate", applyRouteFromHistory);
    return () => window.removeEventListener("popstate", applyRouteFromHistory);
  }, [role, adminUnlocked, canPlay, history.length, playback?.assetKey, playback?.freePlayback, playback?.line]);

  useEffect(() => {
    if (!profileOpen || !unlocked || !role) return;
    void refreshSessions();
    return () => sessionsRefreshRef.current.reset();
  }, [profileOpen, unlocked, role, member?.id, authHandoffVersion]);

  useEffect(() => {
    if (activeTab === "admin" && adminUnlocked) {
      void refreshMemberCodes();
      void refreshCachedAssets();
      void refreshCacheJobs();
      void refreshAdminMovieRequests();
      void refreshAdminNotices();
      void refreshLoginAudit();
    }
  }, [activeTab, adminUnlocked]);

  useEffect(() => {
    if (activeTab === "admin" && role && role !== "admin") {
      const nextRoute = routeForCurrentView({
        tab: "library",
        detailAssetKey: undefined,
        playerAssetKey: undefined
      });
      setActiveTab(nextRoute.tab);
      setDetailAssetKey(undefined);
      writeRoute(nextRoute, "replace");
    }
  }, [activeTab, role]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (activeTab === "history") {
      void refreshHistoryAssetStatus();
    }
  }, [activeTab, canPlay, history.length, role, unlocked]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (activeTab === "cached" || activeTab === "tasks") {
      void refreshCachedAssets();
    }
  }, [activeTab, canPlay, role, unlocked]);

  useEffect(() => {
    if (unlocked && (role === "member" || role === "admin") && !ownMovieRequestsLoaded) {
      void refreshOwnMovieRequests(false);
    }
  }, [unlocked, role, member?.id, ownMovieRequestsLoaded]);

  useEffect(() => {
    if (!vipOpen || !member?.emailAccount) return;
    let current = true;
    const snapshot = member;
    void checkAccess().then(auth => {
      if (!current || auth.member?.id !== snapshot.id) return;
      if (snapshot.vipTypes?.join() !== auth.member.vipTypes?.join()) {
        completeAuth(auth);
      } else {
        setMember(previous => previous === snapshot ? auth.member : previous);
      }
    }).catch(e => { if (current) handleRequestError(e, "会员状态刷新失败。"); });
    return () => { current = false; };
  }, [vipOpen, member?.id, authHandoffVersion]);

  useEffect(() => {
    if (unlocked && role === "member" && !ownNoticesLoaded) {
      void refreshOwnNotices(false);
    }
  }, [unlocked, role, member?.id, ownNoticesLoaded]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (activeTab === "forum" && !forumThreadsLoaded && !forumThreadsAutoLoadRef.current) {
      forumThreadsAutoLoadRef.current = true;
      void refreshForumThreads(true);
    }
  }, [activeTab, forumThreadsLoaded, role, member?.id, unlocked]);

  useEffect(() => () => {
    playbackOwnershipRef.current.invalidate();
    playbackRenewRequestRef.current += 1;
    creditActionRequestRef.current += 1;
    for (const downloadWindow of downloadWindowsRef.current) downloadWindow.close();
    downloadWindowsRef.current.clear();
    directoryRequestRef.current += 1;
    personDetailRequestRef.current += 1;
    personWorksRequestRef.current += 1;
    directoryAbortRef.current?.abort();
    personDetailAbortRef.current?.abort();
    personWorksAbortRef.current?.abort();
    searchAbortRef.current?.abort();
    cachedAssetsRefreshRef.current.reset();
    for (const refresh of Object.values(adminRefreshRef.current)) refresh.reset();
    accountRequestEpochRef.current += 1;
    profileSaveAbortRef.current?.abort();
    creditUsageAbortRef.current?.abort();
    sessionsRefreshRef.current.reset();
    ownMovieRequestsRefreshRef.current.reset();
    ownNoticesRefreshRef.current.reset();
    librarySearchRequestRef.current += 1;
    librarySearchAbortRef.current?.abort();
  }, []);

  useEffect(() => {
    if (personId) return;
    personDetailRequestRef.current += 1;
    personWorksRequestRef.current += 1;
    personDetailAbortRef.current?.abort();
    personWorksAbortRef.current?.abort();
    setPersonLoading(false);
    setPersonWorksLoading(false);
  }, [personId]);

  useEffect(() => {
    if (!peopleEnabled || !unlocked || !role || activeTab !== "people" || personId || directoryQuery === directoryRequestedQuery) {
      return;
    }
    if (directoryRequestedQuery === undefined) {
      void refreshPeopleDirectory(directoryQuery);
      return;
    }
    const timer = window.setTimeout(() => void refreshPeopleDirectory(directoryQuery), 300);
    return () => window.clearTimeout(timer);
  }, [activeTab, directoryRequestedQuery, directoryQuery, peopleEnabled, personId, role, unlocked]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (activeTab === "library" && query.trim().length === 0) {
      scheduleCurrentBrowseRoute(routeForCurrentView());
    }
  }, [activeTab, browseChannel, browseResults.length, browseRetryVersion, browseView, query, role, unlocked]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (activeTab === "watchlist" && browseResults.length === 0 && !browseLoading) {
      void refreshBrowseAssets({ mode: "paged", limit: 100, view: "newGood" });
    }
  }, [activeTab, browseLoading, browseResults.length, role, unlocked]);

  const serviceWakePreviewButton = serviceWakePreviewEnabled ? (
    <button
      type="button"
      className="fixed bottom-4 right-4 z-50 hidden rounded-full border border-emerald-300/30 bg-slate-950/90 px-3 py-2 text-xs font-semibold text-emerald-100 shadow-lg shadow-black/30 backdrop-blur transition hover:border-emerald-200 hover:bg-slate-900 sm:block"
      onClick={() => setServiceWakePreviewOpen(true)}
    >
      等待态预览
    </button>
  ) : null;

  const serviceWakeDialog = (
    <ServiceWakeDialog
      dismissible
      open={serviceWakePreviewOpen}
      onOpenChange={setServiceWakePreviewOpen}
    />
  );

  useEffect(() => {
    if (!unlocked) return;
    setSessionScope(member?.id ?? role ?? "guest");
    const cancel = restoreScroll();
    const save = () => saveScroll();
    window.addEventListener("pagehide", save);
    return () => { cancel(); window.removeEventListener("pagehide", save); };
  }, [unlocked, member?.id, role, locationRoute.tab, locationRoute.detailAssetKey, locationRoute.personId, locationRoute.threadId, locationRoute.query, historyEntryKey()]);

  useEffect(() => {
    if (!unlocked) return;
    const scope = member?.id ?? role ?? "guest";
    setSessionScope(scope);
    const saved = readSession<{ draft: string; submitted?: { query: string }; results: ResultWithCache[]; people?: PublicPersonSummary[]; scope: string; includeExtras?: boolean; savedAt: number }>(`search:${currentAccountScopeKey}`, { draft: "", results: [], scope: "all", savedAt: 0 });
    setSearchDraft(saved.draft); setSubmittedSearch(saved.submitted); setSearchPreviewResults(saved.results); setSearchPreviewPeople(saved.people ?? []);
    const includeExtras = canAccessExtras && (saved.scope === "extras" || Boolean(saved.includeExtras));
    setSearchIncludeExtras(includeExtras);
    setSearchScope(saved.scope === "ready" || (saved.scope === "extras" && !includeExtras) ? "all" : saved.scope);
    setSearchSavedAt(includeExtras === saved.includeExtras ? saved.savedAt : 0);
    setSearchSessionReady(currentAccountScopeKey);
  }, [unlocked, currentAccountScopeKey]);
  useEffect(() => {
    if (!unlocked || searchSessionReady !== currentAccountScopeKey) return;
    writeSession(`search:${currentAccountScopeKey}`, { draft: searchDraft, submitted: submittedSearch, results: searchPreviewResults.map(catalogSnapshot), people: searchPreviewPeople, scope: searchScope, includeExtras: searchIncludeExtras, savedAt: searchSavedAt }, { draft: searchDraft, submitted: submittedSearch, results: [], people: [], scope: searchScope, includeExtras: searchIncludeExtras, savedAt: 0 });
  }, [unlocked, searchSessionReady, searchDraft, submittedSearch, searchPreviewResults, searchPreviewPeople, searchScope, searchIncludeExtras, searchSavedAt, member?.id, role]);
  useEffect(() => {
    if (!unlocked || !searchSessionReady || locationRoute.page !== "search") return;
    const scope = locationRoute.scope ?? "all";
    setSearchDraft(locationRoute.query);
    setSearchScope(scope === "extras" && !canAccessExtras ? "all" : scope);
    const includeExtras = canAccessExtras && (scope === "extras" || Boolean(locationRoute.includeExtras));
    if (searchIncludeExtras !== includeExtras) {
      setSearchIncludeExtras(includeExtras);
      setSearchSavedAt(0);
    }
    if (submittedSearch?.query !== locationRoute.query) { setSearchSavedAt(0); setSearchPreviewResults([]); setSearchPreviewPeople([]); setSubmittedSearch(locationRoute.query ? { query: locationRoute.query } : undefined); }
  }, [unlocked, searchSessionReady, locationRoute.page, locationRoute.query, locationRoute.scope, locationRoute.includeExtras, canAccessExtras]);

  const draftScope = member?.id ?? role ?? "guest";
  useSessionDraft(`forum-title:${draftScope}`, forumDraftTitle, setForumDraftTitle, unlocked && Boolean(searchSessionReady));
  useSessionDraft(`forum-body:${draftScope}`, forumDraftBody, setForumDraftBody, unlocked && Boolean(searchSessionReady));
  useSessionDraft(`reply:${draftScope}:${forumThread?.id ?? ""}`, forumReplyText, setForumReplyText, unlocked && Boolean(searchSessionReady) && Boolean(forumThread));
  useSessionDraft(`request:${draftScope}`, movieRequestText, setMovieRequestText, unlocked && Boolean(searchSessionReady));
  useEffect(() => {
    if (!unlocked) return;
    forumThreadRequestRef.current += 1;
    forumReplyRequestRef.current += 1;
    setForumThreadLoading(false);
    setForumReplySubmitting(false);
    if (locationRoute.tab === "forum" && locationRoute.threadId) { setForumThread(undefined); void openForumThread(locationRoute.threadId); }
    if (locationRoute.tab !== "profile" || locationRoute.section !== "usage") resetCreditUsageRequest();
    if (locationRoute.tab === "profile") {
      setMovieRequestOpen(locationRoute.section === "requests"); setNoticeInboxOpen(locationRoute.section === "notices"); setCreditUsageOpen(locationRoute.section === "usage");
      if (locationRoute.section === "requests") openMovieRequestDialog();
      if (locationRoute.section === "notices") openNoticeInbox();
      if (locationRoute.section === "usage") void openOwnCreditUsage();
    } else { setMovieRequestOpen(false); setNoticeInboxOpen(false); setCreditUsageOpen(false); }
  }, [unlocked, role, member?.id, locationRoute.tab, locationRoute.threadId, locationRoute.section]);
  useEffect(() => {
    if (!unlocked || locationRoute.tab !== "people" || locationRoute.personId) return;
    if (directoryQuery === locationRoute.query) return;
    const timer = setTimeout(() => commitNavigation({ ...routeFromLocation(), query: directoryQuery }, "replace"), 300);
    return () => clearTimeout(timer);
  }, [directoryQuery, unlocked, locationRoute.tab, locationRoute.personId]);

  if (connectionFailed) {
    return (
      <main className="grid min-h-dvh place-content-center gap-4 text-center">
        <p role="alert">连接失败，请检查网络后重试。</p>
        <button className="rounded-lg bg-emerald-700 px-6 py-3 text-white" onClick={() => {
          setConnectionFailed(false);
          setAuthRestoring(true);
        }}>重新连接</button>
      </main>
    );
  }

  if (authRestoring) {
    if (locationRoute.playerAssetKey) return <PlaybackOpening onCancel={closePlayer} />;
    return (
      <main className="mx-auto min-h-dvh max-w-screen-xl p-5" aria-busy="true">
        <div className="my-5 h-7 w-36 rounded bg-slate-500/15" aria-hidden="true" />
        <div className="grid grid-cols-3 gap-4 sm:grid-cols-4 lg:grid-cols-6" aria-hidden="true">
          {Array.from({ length: 12 }, (_, index) =>
            <div key={index} className="aspect-[2/3] rounded-xl bg-slate-500/10 motion-safe:animate-pulse" />)}
        </div>
        <ConnectionWait />
      </main>
    );
  }

  if (!unlocked || passwordResetToken) {
    return (
      <>
        {serviceWakeDialog}
        <AccessGate
          sessionNotice={sessionNotice}
          passwordResetToken={passwordResetToken}
          onPasswordResetExit={(reset) => {
            const url = new URL(window.location.href);
            if (new URLSearchParams(url.hash.slice(1)).has("passwordReset")) {
              url.hash = "";
              window.history.replaceState(window.history.state, "", url);
            }
            setPasswordResetToken(undefined);
            if (reset) lockCinema();
          }}
          theme={theme}
          skin={skin}
          onSkinChange={setSkin}
          onToggleTheme={() => setTheme((currentTheme) => (currentTheme === "dark" ? "light" : "dark"))}
          onUnlock={(auth, options) => {
            completeAuth(auth);
            if (options?.openProfile) {
              setProfileOpen(true);
            }
          }}
        />
        {serviceWakePreviewButton}
      </>
    );
  }

  const searchSurface = (
      <SearchDialog
        error={searchDialogError}
        loading={searchPreviewLoading || searchLoading}
        key={searchSessionReady}
        standalone={locationRoute.page === "search"}
        scope={searchScope}
        onScopeChange={(scope) => {
          setSearchScope(scope);
          if (locationRoute.page === "search") {
            commitNavigation({ ...locationRoute, scope, includeExtras: searchIncludeExtras || scope === "extras" }, "push");
          }
        }}
        canSearchExtras={canAccessExtras}
        includeExtras={canAccessExtras && searchIncludeExtras}
        onIncludeExtrasChange={(next) => {
          setSearchIncludeExtras(next);
          if (locationRoute.page === "search" && searchScope === "all" && next !== searchIncludeExtras) {
            commitNavigation({ ...locationRoute, includeExtras: next }, "replace");
          }
          setSearchSavedAt(0);
        }}
        open={searchOpen || locationRoute.page === "search"}
        query={searchDraft}
        submittedQuery={submittedSearch?.query}
        results={searchPreviewResults}
        people={peopleEnabled ? searchPreviewPeople : []}
        onOpenChange={handleSearchDialogOpenChange}
        onQueryChange={setSearchDraft}
        onSearch={(event) => void runDialogSearch(event)}
        onRetry={() => {
          if (!submittedSearch || searchPreviewLoading) return;
          setSearchSavedAt(0);
          setSubmittedSearch({ ...submittedSearch });
        }}
        onSelectResult={openSearchResult}
        onSelectPerson={(nextPersonId) => {
          setSearchOpen(false);
          openPersonDetail(nextPersonId);
        }}
      />
  );

  const creditConfirmDialog = (
    <CreditConfirmDialog
      policy={creditPolicy}
      loading={creditConfirmLoading}
      open={creditConfirmOpen}
      preview={creditPreview}
      onCancel={closeCreditConfirm}
      onConfirm={() => void confirmCreditAction()}
    />
  );

  if (playbackOpening) {
    return <PlaybackOpening onCancel={closePlayer} />;
  }

  const activePlaybackWork = playback?.assetKey
    ? [
      routedDetailResult,
      ...extrasResults,
      ...results,
      ...browseResults,
      ...searchPreviewResults
    ]
      .filter((item): item is ResultWithCache => Boolean(item))
      .find((item) => item.variants?.some((variant) => variant.assetKey === playback.assetKey))
    : undefined;

  const activePlayerPlaylist: PlayerEpisodeItem[] | undefined = (() => {
    const expanded = expandWorkEpisodes(activePlaybackWork?.variants);
    if (expanded.length <= 1) return undefined;
    return expanded.map((ep) => ({
      id: ep.id,
      assetKey: ep.variantAssetKey,
      label: ep.label,
      episodeNumber: ep.episodeNumber,
      startSeconds: ep.startSeconds,
      endSeconds: ep.endSeconds,
      isChapter: ep.isChapter
    }));
  })();

  function handleSelectPlayerEpisode(episode: PlayerEpisodeItem) {
    if (!activePlaybackWork) return;
    const targetVariant = activePlaybackWork.variants?.find((variant) => variant.assetKey === episode.assetKey);
    if (!targetVariant) return;
    pendingSeekSecondsRef.current = episode.startSeconds;
    const target = variantToCacheTarget(activePlaybackWork, targetVariant);
    void enterFreePlayback(episode.assetKey, target, {
      syncHistory: true,
      title: `${activePlaybackWork.title} / ${variantSpecText(activePlaybackWork.title, targetVariant)}`
    });
  }

  function handlePlayerPlaybackEnded() {
    if (autoPlayNext && activePlayerPlaylist && playback?.assetKey) {
      // Find the first episode belonging to the next segment after the current playback assetKey.
      let lastIndexInCurrentSegment = -1;
      for (let idx = 0; idx < activePlayerPlaylist.length; idx += 1) {
        if (activePlayerPlaylist[idx].assetKey === playback.assetKey) {
          lastIndexInCurrentSegment = idx;
        }
      }
      const nextEpisode = lastIndexInCurrentSegment >= 0
        ? activePlayerPlaylist[lastIndexInCurrentSegment + 1]
        : undefined;
      if (nextEpisode && nextEpisode.assetKey !== playback.assetKey) {
        handleSelectPlayerEpisode(nextEpisode);
        return;
      }
    }
    closePlayer();
  }

  if (playback) {
    return (
      <>
        <Player
          playback={playback}
          orientation={activePlaybackWork?.metadata?.aspectOrientation}
          initialSeekSeconds={playbackInitialSeekSeconds}
          playlist={activePlayerPlaylist}
          autoPlayNext={autoPlayNext}
          onToggleAutoPlayNext={setAutoPlayNext}
          onSelectEpisode={handleSelectPlayerEpisode}
          onClose={closePlayer}
          onPlaybackEnded={handlePlayerPlaybackEnded}
          onRenewPlayback={() => renewCurrentPlayback(
            playback.assetKey,
            playback.freePlayback ? "free" : (playback.line ?? preferredPlaybackLine)
          )}
        />
        {creditConfirmDialog}
        {searchSurface}
      </>
    );
  }

  if (playbackQueue) {
    return (
      <PlaybackQueue
        admission={playbackQueue.admission}
        onAdmitted={(admission) => {
          void enterAdmittedPlayback(admission, playbackQueue.line, playbackQueue.result, {
            ...playbackQueue.options,
            syncHistory: false
          }, playbackQueue.ownership);
        }}
        onCancel={closePlayer}
        onUpdate={(admission) => {
          if (!playbackOwnershipRef.current.adoptTicket(playbackQueue.ownership, admission.ticketId)) return;
          setPlaybackQueue((current) => current?.ownership === playbackQueue.ownership
            ? { ...current, admission }
            : current);
        }}
      />
    );
  }

  if (locationRoute.page === "notFound") return <main className="p-12"><h1>页面不存在</h1><p>请检查链接，或返回片库。</p><a href="/">返回片库</a></main>;
  const showAdmin = role === "admin";
  const accountLabel = role === "admin" ? copy.common.admin : member?.name ?? copy.common.member;
  const accountDetail = role === "admin"
    ? copy.common.admin
    : member?.canPlay === false
      ? "浏览会员"
      : member?.emailAccount
      ? "VIP 会员"
      : copy.common.cinemaMember;
  const noticeUnreadCount = ownNotices.filter((notice) => !notice.readAt).length;

  return (
    <>
      {serviceWakeDialog}
      {serviceWakePreviewButton}
      {member?.emailAccount && (
        <VipMembershipDialog
          key={`vip-${member.id}`}
          member={member}
          open={vipOpen}
          prompt={vipPrompt}
          onOpenChange={open => { setVipOpen(open); if (!open) setVipPrompt(""); }}
          onRedeemed={(auth) => {
            setVipPrompt("");
            completeAuth(auth);
            void refreshOwnNotices();
          }}
        />
      )}
      {locationRoute.page !== "search" && searchSurface}
      <DirectDownloadDialog
        state={directDownloadDialog}
        onOpenChange={(open) => {
          if (!open) setDirectDownloadDialog(undefined);
        }}
        onDownloadAgain={() => void redownloadCurrentDialog()}
      />
      <ProfileDialog
        error={profileError}
        loading={profileLoading}
        member={member}
        open={profileOpen}
        onOpenChange={(open) => {
          setProfileOpen(open);
          if (!open) {
            setProfileError("");
          }
        }}
        onSubmit={(name, newPasscode) => void saveOwnProfile(name, newPasscode)}
        admin={showAdmin}
        onRefresh={() => void refreshSessions()}
        sessions={sessions}
        sessionsLoading={sessionsLoading}
        sessionsError={sessionsError}
        onRevokeSession={removeSession}
      />
      <CreditUsageDialog
        error={creditUsageError}
        loading={creditUsageLoading}
        open={creditUsageOpen}
        usage={creditUsage}
        onOpenChange={(open) => {
          setCreditUsageOpen(open);
          if (!open && locationRoute.tab === "profile" && locationRoute.section) backTo({ tab: "profile", browseChannel, browseView, query: "" });
          if (!open) {
            resetCreditUsageRequest();
            setCreditUsageError("");
          }
        }}
      />
      {creditConfirmDialog}
      <MovieRequestDialog
        error={movieRequestError}
        loading={movieRequestLoading}
        open={movieRequestOpen}
        requestText={movieRequestText}
        requests={ownMovieRequests}
        onOpenChange={(open) => {
          setMovieRequestOpen(open);
          if (!open && locationRoute.tab === "profile" && locationRoute.section) backTo({ tab: "profile", browseChannel, browseView, query: "" });
          if (!open) {
            setMovieRequestError("");
          }
        }}
        onRequestTextChange={setMovieRequestText}
        onSubmit={(event) => void submitMovieRequest(event)}
      />
      <NoticeInboxDialog
        error={noticeError}
        loading={noticeLoading}
        notices={ownNotices}
        open={noticeInboxOpen}
        unreadCount={noticeUnreadCount}
        onMarkRead={(id) => void markNoticeRead(id)}
        onOpenChange={(open) => {
          setNoticeInboxOpen(open);
          if (!open && locationRoute.tab === "profile" && locationRoute.section) backTo({ tab: "profile", browseChannel, browseView, query: "" });
          if (!open) {
            setNoticeError("");
          }
        }}
      />
      <CinemaLayout
        onOpenVip={member?.emailAccount ? () => setVipOpen(true) : undefined}
        vipLabel="会员中心"
        activeTab={activeTab}
        accountDetail={accountDetail}
        accountLabel={accountLabel}
        canChangePasscode={role === "member"}
        noticeUnreadCount={noticeUnreadCount}
        showAdmin={showAdmin}
        onActiveTabChange={navigateToTab}
        onLock={() => void signOut()}
        onOpenHome={() => navigateToTab("home")}
        onOpenCategories={() => openBrowseChannel("recommended")}
        onOpenExtras={canAccessExtras ? () => navigateToTab("extras") : undefined}
        extras={canAccessExtras ? (
          <ExtrasTab
            results={extrasResults}
            loading={extrasLoading}
            loadingMore={extrasLoadingMore}
            hasMore={extrasHasMore}
            error={extrasError}
            isAdmin={showAdmin}
            getDetailHref={libraryDetailHref}
            onOpenDetail={openLibraryDetail}
            onRefresh={() => void refreshExtrasAssets()}
            onLoadMore={() => void refreshExtrasAssets({ append: true })}
          />
        ) : undefined}
        home={activeTab === "home" ? <HomeFeed
          key={currentAccountScopeKey}
          scope={currentAccountScopeKey}
          onUnauthorized={lockCinema}
          workHref={libraryDetailHref}
          onOpenWork={openLibraryDetail}
          onBrowse={({ channel, genres }) => {
            openBrowsePreset(channel, defaultBrowseView(channel), { params: genres?.length ? { genres: genres.join(",") } : {} });
            window.scrollTo(0, 0);
          }}
        /> : null}
        onOpenWatchlist={() => navigateToTab("watchlist")}
        onOpenNotices={openNoticeInbox}
        onOpenSearch={openSearchDialog}
        library={locationRoute.page === "search" ? searchSurface : personId && activeTab === "library" ? (
          <PersonDetail
            person={person}
            works={personWorks}
            worksLoading={personWorksLoading}
            worksError={personWorksError}
            loading={personLoading}
            error={personError}
            backLabel="返回片库"
            onBack={closePersonDetail}
            onOpenWork={openWorkFromPerson}
            onRetry={() => void loadPersonDetail(personId)}
            onRetryWorks={() => void loadPersonWorks(personId)}
          />
        ) : (
          <LibraryTab
            creditPolicy={creditPolicy}
            query={query}
            error={error}
            focusedAssetKey={focusedLibraryAssetKey}
            viewMode={libraryViewMode}
            results={results}
            browseChannel={browseChannel}
            browseResults={browseResults}
            browseView={browseView}
            browseLoading={browseLoading}
            browseLoadingMore={browseLoadingMore}
            browseHasMore={browseHasMore}
            browseLoadMode={browseLoadMode}
            historyItems={history}
            trackedItems={trackedItems}
            pendingAssetKeys={cacheRequestAssetKeys}
            pendingDownloadAssetKeys={downloadRequestAssetKeys}
            favoriteAssetKeys={favoriteAssetKeys}
            collectionMarksByAssetKey={collectionMarksByAssetKey}
            trackedByAssetKey={trackedByAssetKey}
            onFocusedAssetHandled={() => setFocusedLibraryAssetKey(undefined)}
            onToggleFavorite={toggleFavorite}
            onUpdateCollectionMark={updateCollectionMark}
            onBrowsePresetChange={openBrowsePreset}
            onBrowseViewChange={openBrowseView}
            detailAssetKey={detailAssetKey}
            detailResult={routedDetailResult}
            detailLoading={detailLoading}
            detailError={detailError}
            getDetailHref={libraryDetailHref}
            onOpenDetail={openLibraryDetail}
            onOpenPerson={(nextPersonId) => openPersonDetail(nextPersonId, "library")}
            onCloseDetail={closeLibraryDetail}
            onClearSearch={clearSearchResults}
            onRefreshBrowse={(options) => void refreshBrowseAssets(options)}
            onViewModeChange={setLibraryViewMode}
            onSelect={(selectedResult, variant, startSeconds) => void selectResult(selectedResult, variant, startSeconds)}
            onDownload={(selectedResult, variant) => void downloadResult(selectedResult, variant)}
          />
        )}
        people={personId && activeTab === "people" ? (
          <PersonDetail
            person={person}
            works={personWorks}
            worksLoading={personWorksLoading}
            worksError={personWorksError}
            loading={personLoading}
            error={personError}
            backLabel="返回人物索引"
            onBack={closePersonDetail}
            onOpenWork={openWorkFromPerson}
            onRetry={() => void loadPersonDetail(personId)}
            onRetryWorks={() => void loadPersonWorks(personId)}
          />
        ) : (
          <PeopleDirectory
            people={directoryPeople}
            total={directoryTotal}
            workRelationshipCount={directoryWorkRelationshipCount}
            query={directoryQuery}
            loading={directoryLoading}
            loadingMore={directoryLoadingMore}
            hasMore={directoryNextOffset !== undefined}
            error={directoryError}
            onQueryChange={setDirectoryQuery}
            onLoadMore={() => void loadMorePeople()}
            onOpenPerson={(nextPersonId) => openPersonDetail(nextPersonId, "people")}
            onRetry={() => void refreshPeopleDirectory(directoryQuery)}
          />
        )}
        statistics={(
          <Suspense fallback={<div className="h-[34rem] animate-pulse rounded-2xl border border-slate-800 bg-slate-950/72" />}>
            <StatisticsDashboard />
          </Suspense>
        )}
        cached={(
          <CachedShelf
            cachedAssets={cachedAssets}
            creditPolicy={creditPolicy}
            loading={cachedAssetsLoading}
            onOpen={(cachedAsset) => openFreePlaybackTab(cachedAsset.assetKey, undefined, { title: cachedAsset.title })}
            onRefresh={() => void refreshCachedAssets()}
          />
        )}
        history={(
          <HistoryPanel
            items={history}
            onClear={clearHistory}
            onPlay={(assetKey, result) => openFreePlaybackTab(assetKey, result)}
          />
        )}
        favorites={(
          <div className="grid gap-4">
          {collectionError && <p role="alert">{collectionError} <button type="button" onClick={()=>void refreshCollection()}>刷新片单</button></p>}
          {!collectionReady && <p role="status">正在读取账号片单…</p>}
          <DoubanImportPanel key={`${member?.id ?? role ?? "guest"}:${collectionEpoch.current}`} disabled={!collectionReady || collectionBusy}
            collection={{entries:favorites,revision:collectionRevision,undoImportId:collectionUndoId}}
            legacyRecords={legacyRecords} onImport={acceptCollection} />
          <FavoritesPanel
            getDetailHref={libraryDetailHref}
            onOpenDetail={openLibraryDetail}
            favorites={favorites}
            onRemove={removeCollectionMark}
            onSelect={(selectedResult, variant) => void selectResult(selectedResult, variant)}
          />
          </div>
        )}
        watchlist={(
          <div className="grid gap-4">
            <DiscoverSearchHero onOpenSearch={openSearchDialog} />
            <WatchlistPanel
              browseHasMore={browseHasMore}
              browseLoading={browseLoading}
              browseLoadingMore={browseLoadingMore}
              browseResults={browseResults}
              favoriteAssetKeys={favoriteAssetKeys}
              onLoadMore={() => void refreshBrowseAssets({ append: true, mode: "paged", limit: 100, view: "newGood" })}
              onRefresh={() => void refreshBrowseAssets({ mode: "paged", limit: 100, view: "newGood" })}
              onToggleFavorite={toggleFavorite}
              getDetailHref={libraryDetailHref}
              onOpenDetail={openLibraryDetail}
              onSelect={(selectedResult, variant) => void selectResult(selectedResult, variant)}
            />
          </div>
        )}
        forum={(
          <ForumPanel
            currentMemberId={member?.id}
            draftBody={forumDraftBody}
            draftTitle={forumDraftTitle}
            error={forumError}
            loaded={forumThreadsLoaded}
            loading={forumLoading}
            replyBody={forumReplyText}
            replying={forumReplySubmitting}
            selectedThread={forumThread}
            submitting={forumSubmitting}
            threadLoading={forumThreadLoading}
            threads={forumThreads}
            onDraftBodyChange={setForumDraftBody}
            onDraftTitleChange={setForumDraftTitle}
            onRefresh={() => void refreshForumThreads(true)}
            onReplyBodyChange={setForumReplyText}
            onSelectThread={(threadId) => navigatePage({ ...locationRoute, tab: "forum", threadId, page: "thread" })}
            onSubmitReply={(event) => void submitForumReply(event)}
            onSubmitThread={(event) => void submitForumThread(event)}
          />
        )}
        help={<HelpPanel />}
        profile={(
          <ProfilePage
            vipActive={Boolean(member?.emailAccount && member.canPlay)}
            onOpenVip={member?.emailAccount ? () => setVipOpen(true) : undefined}
            accountDetail={accountDetail}
            accountLabel={accountLabel}
            canChangePasscode={role === "member"}
            canRequestMovie={role === "member" || role === "admin"}
            noticeUnreadCount={noticeUnreadCount}
            showAdmin={showAdmin}
            theme={theme}
            skin={skin}
            onSkinChange={setSkin}
            onLock={() => void signOut()}
            onOpenAdmin={() => navigateToTab("admin")}
            onOpenCached={() => navigateToTab("cached")}
            onOpenFavorites={() => navigateToTab("favorites")}
            onOpenPeople={peopleEnabled ? () => navigateToTab("people") : undefined}
            onOpenStatistics={() => navigateToTab("statistics")}
            onOpenForum={() => navigateToTab("forum")}
            onOpenHelp={() => navigateToTab("help")}
            onOpenHistory={() => navigateToTab("history")}
            onOpenMovieRequest={openMovieRequestDialog}
            onOpenNotices={openNoticeInbox}
            onOpenProfile={() => setProfileOpen(true)}
            onOpenTasks={() => navigateToTab("tasks")}
            onToggleTheme={() => setTheme((currentTheme) => (currentTheme === "dark" ? "light" : "dark"))}
          />
        )}
        tasks={(
          <CacheTasksPanel
            cachedAssets={cachedAssets}
            creditPolicy={creditPolicy}
            currentMemberId={member?.id}
            loadingCached={cachedAssetsLoading}
            preparingItems={trackedItems}
            onOpenPlayer={(assetKey, result) => openFreePlaybackTab(assetKey, result)}
            onRefreshCached={() => void refreshCachedAssets()}
          />
        )}
        admin={showAdmin ? (
          <AdminPanel
            adminUnlocked={adminUnlocked}
            adminError={adminError}
            adminLoading={adminLoading}
            cacheJobs={cacheJobs}
            cacheJobsLoading={cacheJobsLoading}
            cachedAssets={cachedAssets}
            cachedAssetsLoading={cachedAssetsLoading}
            loginAudit={loginAudit}
            loginAuditLoading={loginAuditLoading}
            movieRequests={adminMovieRequests}
            movieRequestsLoading={adminMovieRequestsLoading}
            memberNotices={adminNotices}
            memberNoticesLoading={adminNoticesLoading}
            memberBulkCredits={memberBulkCredits}
            memberCreditEdits={memberCreditEdits}
            memberCodes={memberCodes}
            availableAccessGroups={availableAccessGroups}
            memberInvitations={memberInvitations}
            setMemberBulkCredits={setMemberBulkCredits}
            setMemberCreditEdit={setMemberCreditEdit}
            onCopy={(code) => void copyMemberCode(code)}
            onDelete={deleteMemberCode}
            onRefreshJobs={() => void refreshCacheJobs()}
            onRefreshCachedAssets={() => void refreshCachedAssets()}
            onOpenDevices={() => setProfileOpen(true)}
            onRefreshLoginAudit={() => void refreshLoginAudit()}
            onRefreshMovieRequests={() => void refreshAdminMovieRequests()}
            onRefreshNotices={() => void refreshAdminNotices()}
            onCreateNotice={(input) => createMemberNotice(input)}
            onRetryCacheJob={(jobId) => void retryAdminCacheJob(jobId)}
            onDeleteCacheJob={(jobId) => void deleteAdminCacheJob(jobId)}
            onDeleteCachedAsset={(assetKey) => void deleteAdminCachedAsset(assetKey)}
            onUpdateCredits={updateMemberCredits}
            onUpdateContentScopes={updateMemberContentScopes}
            onAdjustCredits={(delta) => void adjustMemberCredits(delta)}
            onCreateResetInvitation={generateResetInvitation}
            onUpdateMovieRequestStatus={(id, status) => void updateAdminMovieRequestStatus(id, status)}
            onViewCreditUsage={(id) => void openMemberCreditUsage(id)}
            onRevoke={revokeMemberCode}
          />
        ) : undefined}
      />
      {activeTab !== "tasks" ? (
          <TaskDock
            creditPolicy={creditPolicy}
            items={trackedItems}
            onOpenPlayer={(assetKey, result) => openFreePlaybackTab(assetKey, result)}
          onOpenTasks={() => navigateToTab("tasks")}
        />
      ) : null}
    </>
  );
}

export default function App() {
  return (
    <ToastProvider>
      <CinemaApp />
    </ToastProvider>
  );
}
