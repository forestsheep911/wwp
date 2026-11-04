import { useSessionDraft } from "./cinema/use-session-draft";
import { websitePeopleAvailable } from "./cinema/public-identities";
import { commitNavigation, navigatePage, backTo, useLocationRoute, historyEntryKey, restoreScroll, saveScroll } from "./cinema/navigation";
import { readSession, writeSession, setSessionScope, clearSessionState } from "./cinema/session-state";
import { getMemberCollection, markMemberCollection } from "./api";
import type { CollectionResponse } from "@wwpdw/shared";
import { DoubanImportPanel } from "./cinema/components/DoubanImportPanel";
import { lazy, Suspense, type FormEvent, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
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
  createSignupInvitation,
  createMovieRequest,
  deleteCachedAsset,
  deleteCacheJob,
  deleteMemberAccessCode,
  ensureCache,
  errorMessage,
  getAccessKey,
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
  listSessions,
  markOwnNoticeRead,
  previewCredit,
  revokeMemberAccessCode,
  retryCacheJob,
  revokeSession,
  searchAssets,
  searchPeople,
  setMemberCredits as setMemberCreditsApi,
  updateMemberProfile,
  updateMovieRequestStatus as updateMovieRequestStatusApi,
  setAccessKey
} from "./api";
import type { BrowserSession } from "./api";
import { AccessGate } from "./cinema/components/AccessGate";
import { AdminPanel } from "./cinema/components/AdminPanel";
import { CacheTasksPanel } from "./cinema/components/CacheTasksPanel";
import { CachedShelf } from "./cinema/components/CachedShelf";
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
import { PeopleDirectory } from "./cinema/components/PeopleDirectory";
import { PersonDetail } from "./cinema/components/PersonDetail";
import { MovieRequestDialog } from "./cinema/components/MovieRequestDialog";
import { NoticeInboxDialog } from "./cinema/components/NoticeInboxDialog";
import { NowPlayingPanel } from "./cinema/components/NowPlayingPanel";
import { Player } from "./cinema/components/Player";
import {
  PlaybackLineDialog,
  type PlaybackLineChoice
} from "./cinema/components/PlaybackLineDialog";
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
  type CinemaRoute
} from "./cinema/routing";
import {
  favoriteStorageKey,
  historyStorageKey,
  memberScopedStorageKey,
  readJsonStorage,
  themeStorageKey,
  writeJsonStorage
} from "./cinema/storage";
import { browseCacheKey, readBrowseCache, writeBrowseCache } from "./cinema/browse-cache";
import { mergeBrowsePage } from "./cinema/browse-page";
import {
  resolveBrowseRequest,
  type BrowseLoadMode
} from "./cinema/browse-load-policy";
import { releaseFailedBrowseRoute, scheduleBrowseRoute } from "./cinema/browse-route-scheduler";
import {
  browseResponseIsCurrent,
  finishBrowseRequest,
  startBrowseRequest,
  type BrowseRequestState
} from "./cinema/browse-state";
import { useColdStartWakeDialog } from "./cinema/use-service-wake";
import { serviceWakeProbeEnabled } from "./cinema/service-wake";
import { variantVideoCodec } from "./cinema/media-compatibility";
import { directDownloadUrl, triggerDirectDownload } from "./cinema/download";
import {
  readPlaybackLine,
  writePlaybackLine
} from "./cinema/playback-line";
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
  };

type PlaybackLineDialogState = PlaybackLineChoice & {
  result?: SearchResult;
  after?: "historyRecache";
  options?: { syncHistory?: boolean; target?: "newTab" | "currentTab" };
};

const StatisticsDashboard = lazy(() => import("./cinema/components/StatisticsDashboard").then((module) => ({
  default: module.StatisticsDashboard
})));

const defaultMemberCredits = 200;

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
  results: ResultWithCache[];
  hasMore: boolean;
  nextOffset: number;
  mode: BrowseLoadMode;
  catalogRevision?: string;
}

const browseRetryDelaysMs = [1_000, 2_000, 4_000, 8_000, 16_000, 30_000] as const;

function isAppTheme(value: unknown): value is AppTheme {
  return value === "dark" || value === "light";
}

function readStoredTheme(): AppTheme {
  const storedTheme = readJsonStorage<unknown>(themeStorageKey, "dark");
  return isAppTheme(storedTheme) ? storedTheme : "dark";
}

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
  const { showToast } = useToast();
  const peopleEnabled = websitePeopleAvailable();
  const locationRoute = useLocationRoute();
  const [initialRoute] = useState<CinemaRoute>(() => routeFromLocation());
  const [hasStoredAccessKey] = useState(false);
  const [unlocked, setUnlocked] = useState(false);
  const [authRestoring, setAuthRestoring] = useState(true);
  const [authHandoffVersion, setAuthHandoffVersion] = useState(0);
  const [role, setRole] = useState<AccessRole | undefined>();
  const [member, setMember] = useState<AuthCheckResponse["member"]>();
  const [activeTab, setActiveTab] = useState<AppTab>(initialRoute.tab);
  const [browseChannel, setBrowseChannel] = useState<BrowseChannel>(initialRoute.browseChannel);
  const [browseView, setBrowseView] = useState<BrowseViewId>(initialRoute.browseView);
  const [theme, setTheme] = useState<AppTheme>(() => readStoredTheme());
  const [preferredPlaybackLine, setPreferredPlaybackLine] = useState<PlaybackLine>(() => readPlaybackLine());
  const [libraryViewMode, setLibraryViewMode] = useState<LibraryViewMode>(() => readJsonStorage("wwp-library-view", "gallery"));
  useEffect(() => { writeJsonStorage("wwp-library-view", libraryViewMode); }, [libraryViewMode]);
  const [query, setQuery] = useState(initialRoute.query);
  const [personId, setPersonId] = useState<string | undefined>(initialRoute.personId);
  const [person, setPerson] = useState<PublicPersonDetail | undefined>();
  const [personWorks, setPersonWorks] = useState<SearchResult[]>([]);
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
  const [directoryLoaded, setDirectoryLoaded] = useState(false);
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
  const [playback, setPlayback] = useState<PlaybackResponse | undefined>();
  const [playbackOpening, setPlaybackOpening] = useState(Boolean(initialRoute.playerAssetKey));
  const [playbackQueue, setPlaybackQueue] = useState<{
    admission: PlaybackAdmissionResponse;
    line: PlaybackLine;
    result?: SearchResult;
    options: { syncHistory?: boolean };
  }>();
  const [playbackLineChoice, setPlaybackLineChoice] = useState<PlaybackLineDialogState>();
  const [downloadRequestAssetKeys, setDownloadRequestAssetKeys] = useState<string[]>([]);
  const [directDownloadDialog, setDirectDownloadDialog] = useState<DirectDownloadDialogState | undefined>();
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchDraft, setSearchDraft] = useState("");
  const [searchScope, setSearchScope] = useState("all");
  const [searchSavedAt, setSearchSavedAt] = useState(0);
  const [searchSessionReady, setSearchSessionReady] = useState("");
  const searchTriggerRef = useRef<HTMLElement | null>(null);
  const [profileOpen, setProfileOpen] = useState(false);
  const [sessions, setSessions] = useState<BrowserSession[]>([]);
  const [sessionsLoading, setSessionsLoading] = useState(false);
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
  const [history, setHistory] = useState<PlaybackHistoryEntry[]>(() => readJsonStorage(historyStorageKey, []));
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
    catch(e){if(epoch===collectionEpoch.current) setCollectionError(e instanceof Error ? e.message : "读取个人片单失败。");}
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

  const [historyAssetStatus, setHistoryAssetStatus] = useState<HistoryAssetStatusMap>({});
  const [cachedAssets, setCachedAssets] = useState<CacheAsset[]>([]);
  const [cachedAssetsLoading, setCachedAssetsLoading] = useState(false);
  const [adminUnlocked, setAdminUnlocked] = useState(false);
  const [adminError, setAdminError] = useState("");
  const [adminLoading, setAdminLoading] = useState(false);
  const [cacheJobsLoading, setCacheJobsLoading] = useState(false);
  const [adminKeyInput, setAdminKeyInput] = useState("");
  const [memberCredits, setMemberCredits] = useState(defaultMemberCredits);
  const [memberBulkCredits, setMemberBulkCredits] = useState(1);
  const [memberCreditEdits, setMemberCreditEdits] = useState<Record<string, number>>({});
  const [memberCodes, setMemberCodes] = useState<ManagedMemberCode[]>([]);
  const [memberInvitations, setMemberInvitations] = useState<ManagedMemberInvitation[]>([]);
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
  const ownMovieRequestsRefreshRef = useRef<Promise<void> | undefined>(undefined);
  const searchPreviewRequestRef = useRef(0);
  const [submittedSearch, setSubmittedSearch] = useState<{ query: string }>();
  const detailRequestRef = useRef(0);
  const directoryRequestRef = useRef(0);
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

  const coldStartWakeDialog = useColdStartWakeDialog({ enabled: serviceWakeProbeEnabled({ unlocked }) });
  const serviceWakePreviewEnabled = canPreviewServiceWakeDialog();
  const serviceWakeDialogOpen = serviceWakePreviewOpen || coldStartWakeDialog.open;

  function handleServiceWakeDialogOpenChange(open: boolean) {
    coldStartWakeDialog.setOpen(open);
    if (!open) {
      setServiceWakePreviewOpen(false);
    }
  }

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
    document.documentElement.style.colorScheme = theme;
    writeJsonStorage(themeStorageKey, theme);
  }, [theme]);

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

  function rememberPlaybackLine(line: PlaybackLine) {
    writePlaybackLine(line);
    setPreferredPlaybackLine(line);
  }

  function permittedRoute(route: CinemaRoute): CinemaRoute {
    if (route.tab === "admin" && role && role !== "admin") {
      return {
        ...route,
        tab: "library"
      };
    }
    return route;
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
      playerLine: playback?.line,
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
    setPlayback(undefined);
    setPersonId(undefined);
    setPerson(undefined);
    setDetailAssetKey(undefined);
    setDetailOpenedFromSearch(false);
    setActiveTab(nextRoute.tab);
    writeRoute(nextRoute, "push");
    window.scrollTo({ top: 0, left: 0, behavior: "auto" });
  }

  function openBrowsePreset(nextChannel: BrowseChannel, nextBrowseView: BrowseViewId, options: { refresh?: boolean } = {}) {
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
    setPlayback(undefined);
    setActiveTab("library");
    writeRoute({
      tab: "library",
      browseChannel: nextChannel,
      browseView: nextBrowseView,
      params: nextChannel === browseChannel ? locationRoute.params : undefined,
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
    setRoutedDetailResult(result);
    setDetailLoading(false);
    setFocusedLibraryAssetKey(result.assetKey);
    setPlayback(undefined);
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
    setDetailLoading(true);
    setDetailError("");
    setRoutedDetailResult(undefined);
    try {
      const response = await getLibraryAsset(nextAssetKey);
      if (detailRequestRef.current !== requestId) return;
      setRoutedDetailResult(response.result);
      setError("");
    } catch (detailLoadError) {
      if (detailRequestRef.current !== requestId) return;
      setRoutedDetailResult(undefined);
      setDetailError(errorMessage(detailLoadError, "条目加载失败。"));
      handleRequestError(detailLoadError, "条目加载失败。");
    } finally {
      if (detailRequestRef.current === requestId) setDetailLoading(false);
    }
  }

  const personDetailRequestRef = useRef(0);
  async function loadPersonDetail(nextPersonId: string) {
    const requestId = ++personDetailRequestRef.current;
    setPersonLoading(true);
    setPersonError("");
    try {
      const [nextPerson, workResponse] = await Promise.all([
        getPerson(nextPersonId),
        browseAssets(100, 0, { mode: "paged", personId: nextPersonId })
      ]);
      if (requestId !== personDetailRequestRef.current || routeFromLocation().personId !== nextPersonId) return;
      setPerson(nextPerson);
      setPersonWorks(workResponse.results);
    } catch (personLoadError) {
      if (requestId !== personDetailRequestRef.current) return;
      setPerson(undefined);
      setPersonWorks([]);
      setPersonError(errorMessage(personLoadError, "人物资料加载失败。"));
    } finally {
      if (requestId === personDetailRequestRef.current) setPersonLoading(false);
    }
  }

  async function refreshPeopleDirectory(nextQuery = directoryQuery) {
    const requestId = ++directoryRequestRef.current;
    setDirectoryLoading(true);
    setDirectoryError("");
    if (nextQuery !== directoryAppliedQuery) setDirectoryPeople([]);
    try {
      const saved = readSession<{ people: PublicPersonSummary[]; total: number; workRelationshipCount: number; nextOffset?: number } | undefined>(`people:${nextQuery}`, undefined);
      const response = saved ?? await searchPeople(nextQuery, 48, 0);
      if (directoryRequestRef.current !== requestId) return;
      setDirectoryPeople(response.people);
      setDirectoryTotal(response.total);
      setDirectoryWorkRelationshipCount(response.workRelationshipCount);
      setDirectoryNextOffset(response.nextOffset);
      setDirectoryAppliedQuery(nextQuery);
      setDirectoryLoaded(true);
      writeSession(`people:${nextQuery}`, response);
    } catch (directoryLoadError) {
      if (directoryRequestRef.current !== requestId) return;
      setDirectoryError(errorMessage(directoryLoadError, "人物索引加载失败。"));
    } finally {
      if (directoryRequestRef.current === requestId) setDirectoryLoading(false);
    }
  }

  async function loadMorePeople() {
    if (directoryNextOffset === undefined || directoryLoading || directoryLoadingMore) return;
    const requestId = ++directoryRequestRef.current;
    setDirectoryLoadingMore(true);
    setDirectoryError("");
    try {
      const response = await searchPeople(directoryAppliedQuery, 48, directoryNextOffset);
      if (directoryRequestRef.current !== requestId) return;
      setDirectoryPeople((current) => {
        const merged = new Map(current.map((entry) => [entry.personId, entry]));
        for (const entry of response.people) merged.set(entry.personId, entry);
        const people = [...merged.values()];
        writeSession(`people:${directoryAppliedQuery}`, { ...response, people });
        return people;
      });
      setDirectoryTotal(response.total);
      setDirectoryWorkRelationshipCount(response.workRelationshipCount);
      setDirectoryNextOffset(response.nextOffset);
    } catch (directoryLoadError) {
      if (directoryRequestRef.current !== requestId) return;
      setDirectoryError(errorMessage(directoryLoadError, "更多人物加载失败。"));
    } finally {
      if (directoryRequestRef.current === requestId) setDirectoryLoadingMore(false);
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
    setPlayback(undefined);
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
      setAuthRestoring(false);
      clearAccessKey();
      setUnlocked(false);
      setRole(undefined);
      browseRouteLoadRef.current = "";
      cancelBrowseRetry();
      setAdminUnlocked(false);
      setPlayback(undefined);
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
    if (!normalizedQuery) {
      setResults([]);
      setError("");
      if (options.showLoading) {
        setSearchLoading(false);
      }
      return;
    }

    if (options.showLoading) {
      setSearchLoading(true);
      setError("");
    }
    try {
      const response = await searchAssets(normalizedQuery);
      setResults(response.results);
      setFocusedLibraryAssetKey(undefined);
      if (options.activateLibrary) {
        setActiveTab("library");
      }
    } catch (searchError) {
      handleRequestError(searchError, copy.fallbackErrors.searchFailed);
    } finally {
      if (options.showLoading) {
        setSearchLoading(false);
      }
    }
  }

  async function runSearch(event?: FormEvent<HTMLFormElement>) {
    event?.preventDefault();
    const normalizedQuery = query.trim();
    setDetailAssetKey(undefined);
    setDetailOpenedFromSearch(false);
    await refreshResults({ showLoading: true, activateLibrary: true }, normalizedQuery);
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
      if (locationRoute.page === "search") commitNavigation({ ...locationRoute, query: searchDraft.trim(), scope: searchScope }, "push");
    }
  }

  function openSearchDialog() {
    searchTriggerRef.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    setSearchOpen(true);
  }

  function handleSearchDialogOpenChange(open: boolean) {
    if (open) { openSearchDialog(); return; }
    setSearchOpen(false);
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
    setPlayback(undefined);
    setFocusedLibraryAssetKey(result.assetKey);
    setDetailAssetKey(result.assetKey);
    setDetailError("");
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

    const preview = await previewCredit({ ...request, line: action.line });
    updateCurrentMemberCreditsFromPreview(preview);
    return preview;
  }

  function closeCreditConfirm() {
    if (creditConfirmLoading) {
      return;
    }

    setCreditConfirmOpen(false);
    setCreditPreview(undefined);
    setPendingCreditAction(undefined);
    setPlaybackLineChoice(undefined);
  }

  async function requestCreditAction(action: PendingCreditAction) {
    setError("");
    let resolvedPolicy = creditPolicy;
    if (resolvedPolicy.billingEnabled !== false) {
      try {
        resolvedPolicy = await getCreditPolicy();
        setCreditPolicy(resolvedPolicy);
      } catch {
        // Fall through to the existing preview path when policy refresh is unavailable.
      }
    }
    if (resolvedPolicy.billingEnabled === false) {
      try {
        await executeCreditAction(action);
      } catch (actionError) {
        if (action.kind === "playback") setPlaybackOpening(false);
        handleRequestError(actionError, copy.fallbackErrors.creditAction);
      }
      return;
    }

    try {
      const preview = await previewCreditAction(action);
      setPendingCreditAction(action);
      setCreditPreview(preview);
      if (action.kind === "playback") setPlaybackOpening(false);
      setCreditConfirmOpen(true);
    } catch (previewError) {
      if (action.kind === "playback") setPlaybackOpening(false);
      handleRequestError(previewError, copy.fallbackErrors.checkCredit);
    }
  }

  async function confirmCreditAction() {
    if (!pendingCreditAction) {
      return;
    }

    setCreditConfirmLoading(true);
    try {
      await executeCreditAction(pendingCreditAction);
      setCreditConfirmOpen(false);
      setCreditPreview(undefined);
      setPendingCreditAction(undefined);
    } catch (confirmError) {
      handleRequestError(confirmError, copy.fallbackErrors.creditAction);
    } finally {
      setCreditConfirmLoading(false);
    }
  }

  async function executeCreditAction(action: PendingCreditAction) {
    if (action.kind === "cache") {
      await executeCache(action.target, action.line, action.after);
      return;
    }

    await executeOpenPlayer(action.assetKey, action.line, action.result, action.options);
  }

  async function openPlaybackLineDialog(
    assetKey: string,
    result?: SearchResult,
    options: {
      syncHistory?: boolean;
      target?: "newTab" | "currentTab";
      after?: "historyRecache";
      title?: string;
    } = {}
  ) {
    const title = options.title
      ?? result?.title
      ?? cachedAssets.find((item) => item.assetKey === assetKey)?.title
      ?? history.find((item) => item.assetKey === assetKey)?.title
      ?? "在线播放";
    setPlaybackLineChoice({
      assetKey,
      title,
      result,
      after: options.after,
      options: {
        syncHistory: options.syncHistory,
        target: options.target
      },
      canPrepare: Boolean(result),
      canDownload: Boolean(result),
      loading: true
    });

    try {
      const [domestic, international] = await Promise.all([
        getCacheAsset(assetKey, "domestic"),
        getCacheAsset(assetKey, "international")
      ]);
      setPlaybackLineChoice((current) => current?.assetKey === assetKey
        ? {
          ...current,
          loading: false,
          availability: { domestic, international }
        }
        : current);
    } catch (lineError) {
      setPlaybackLineChoice((current) => current?.assetKey === assetKey
        ? {
          ...current,
          loading: false,
          error: cacheErrorLabel(errorMessage(lineError, "暂时无法检查播放线路。"))
        }
        : current);
    }
  }

  async function choosePlaybackLine(line: PlaybackLine) {
    const choice = playbackLineChoice;
    if (!choice || choice.loading) {
      return;
    }
    const playable = choice.availability?.[line]?.playable;
    rememberPlaybackLine(line);
    setPlaybackLineChoice(undefined);

    if (playable) {
      await openPlayer(choice.assetKey, choice.result, {
        ...choice.options,
        line
      });
      return;
    }
    if (choice.result) {
      await requestCreditAction({
        kind: "cache",
        target: choice.result,
        line,
        after: choice.after
      });
    }
  }

  async function selectResult(result: ResultWithCache, variant: MediaVariant) {
    const target = variantToCacheTarget(result, variant);
    await openPlaybackLineDialog(variant.assetKey, target, {
      title: `${result.title} / ${variantSpecText(result.title, variant)}`
    });
  }

  async function downloadResult(result: ResultWithCache, variant: MediaVariant) {
    const target = variantToCacheTarget(result, variant);
    await startDirectDownload(target);
  }

  async function startDirectDownload(target: SearchResult) {
    setError("");
    const downloadWindow = window.open("about:blank", "_blank");
    if (downloadWindow) {
      downloadWindow.opener = null;
    }
    await requestDirectDownload(target, { autoDownload: true, downloadWindow });
  }

  async function downloadPlaybackLineChoice() {
    const target = playbackLineChoice?.result;
    if (!target) {
      return;
    }

    setPlaybackLineChoice(undefined);
    await startDirectDownload(target);
  }

  async function requestDirectDownload(
    target: SearchResult,
    options: { autoDownload: boolean; downloadWindow?: Window | null }
  ) {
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
      setDownloadRequestAssetKeys((currentKeys) => currentKeys.filter((assetKey) => assetKey !== target.assetKey));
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
    setError("");
    setPlayback(undefined);
    setCacheRequestAssetKeys((currentKeys) => (
      currentKeys.includes(target.assetKey) ? currentKeys : [...currentKeys, target.assetKey]
    ));
    try {
      const response = await ensureCache(target, line);
      updateCurrentMemberCredits(response.memberCredits);
      setJob(response.job);
      setAsset(response.asset);
      upsertTrackedItem({
        job: response.job,
        asset: response.asset,
        result: target
      });
      mergeCacheAssetIntoVisibleResults(response.asset);
      if (response.asset.status === "ready") {
        await openPlayer(response.asset.assetKey, target, { target: "currentTab", line });
      }
      await refreshResultsInBackground();
      if (after === "historyRecache") {
        navigateToTab("library");
        await refreshHistoryAssetStatus();
      }
    } catch (cacheError) {
      handleRequestError(cacheError, copy.fallbackErrors.cacheRequest);
    } finally {
      setCacheRequestAssetKeys((currentKeys) => currentKeys.filter((assetKey) => assetKey !== target.assetKey));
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
    setHistory((currentHistory) => {
      const next = [entry, ...currentHistory.filter((item) => item.assetKey !== response.assetKey)].slice(0, 20);
      writeJsonStorage(historyStorageKey, next);
      return next;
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

    setPlaybackOpening(true);
    await requestCreditAction({
      kind: "playback",
      assetKey,
      line: options.line ?? preferredPlaybackLine,
      result,
      options: { syncHistory: options.syncHistory }
    });
  }

  async function executeOpenPlayer(
    assetKey = asset?.assetKey,
    line: PlaybackLine,
    result?: SearchResult,
    options: { syncHistory?: boolean } = {}
  ) {
    if (!assetKey) {
      return;
    }

    setPlaybackOpening(true);
    try {
      const admission = await requestPlaybackAdmission(assetKey, undefined, line);
      if (admission.status === "queued") {
        setPlaybackOpening(false);
        setPlaybackQueue({ admission, line, result, options });
        if (options.syncHistory !== false) {
          writeRoute(routeForCurrentView({ playerAssetKey: assetKey, playerLine: line }), "push");
        }
        return;
      }
      await enterAdmittedPlayback(admission, line, result, options);
    } catch (playbackError) {
      setPlaybackOpening(false);
      handleRequestError(playbackError, copy.fallbackErrors.playbackNotReady);
    }
  }

  async function enterAdmittedPlayback(
    admission: PlaybackAdmissionResponse,
    line: PlaybackLine,
    result?: SearchResult,
    options: { syncHistory?: boolean } = {}
  ) {
    try {
      const response = await getPlayback(admission.assetKey, admission.ticketId, line);
      const nextPlayback = {
        ...response,
        videoCodec: response.videoCodec ?? variantVideoCodec(result, admission.assetKey)
      };
      updateCurrentMemberCredits(nextPlayback.memberCredits);
      setPlaybackQueue(undefined);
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
      if (admission.ticketId) {
        void releasePlaybackAdmission(admission.ticketId).catch(() => undefined);
      }
      setPlaybackQueue(undefined);
      setPlaybackOpening(false);
      handleRequestError(playbackError, copy.fallbackErrors.playbackNotReady);
    }
  }

  async function renewCurrentPlayback(assetKey: string) {
    try {
      const preview = await previewCreditAction({
        kind: "playback",
        assetKey,
        line: playback?.line ?? preferredPlaybackLine,
        options: { syncHistory: false }
      });

      if (preview.chargeable) {
        setPendingCreditAction({
          kind: "playback",
          assetKey,
          line: playback?.line ?? preferredPlaybackLine,
          options: { syncHistory: false }
        });
        setCreditPreview(preview);
        setCreditConfirmOpen(true);
        return undefined;
      }

      const response = await getPlayback(assetKey, playback?.admission?.ticketId, playback?.line ?? preferredPlaybackLine);
      updateCurrentMemberCredits(response.memberCredits);
      setPlayback((currentPlayback) => (
        currentPlayback?.assetKey === assetKey
          ? { ...response, videoCodec: response.videoCodec ?? currentPlayback.videoCodec }
          : currentPlayback
      ));
      rememberPlayback(response);
      return response;
    } catch (renewError) {
      handleRequestError(renewError, copy.fallbackErrors.playbackNotReady);
      return undefined;
    }
  }

  function closePlayer() {
    const ticketId = playback?.admission?.ticketId ?? playbackQueue?.admission.ticketId;
    if (ticketId) {
      void releasePlaybackAdmission(ticketId).catch(() => undefined);
    }
    setPlayback(undefined);
    setPlaybackQueue(undefined);
    setPlaybackOpening(false);
    writeRoute(routeForCurrentView({
      playerAssetKey: undefined
    }), "replace");
  }

  useEffect(() => {
    const ticketId = playback?.admission?.ticketId;
    if (!ticketId) return;
    const keepAlive = () => {
      void requestPlaybackAdmission(playback.assetKey, ticketId, playback.line).catch(() => undefined);
    };
    const timer = window.setInterval(keepAlive, 20_000);
    const handleVisibility = () => {
      if (document.visibilityState === "visible") keepAlive();
    };
    document.addEventListener("visibilitychange", handleVisibility);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", handleVisibility);
    };
  }, [playback?.admission?.ticketId, playback?.assetKey, playback?.line]);

  function clearHistory() {
    setHistory([]);
    writeJsonStorage(historyStorageKey, []);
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
        const message=e instanceof Error ? e.message : "保存失败，请刷新后重试。";
        setCollectionError(message);
        showToast({title:"片单保存失败",description:message});
      }
    } finally {collectionBusyRef.current=false;if(epoch===collectionEpoch.current) setCollectionBusy(false);}
  }
  function updateCollectionMark(result: ResultWithCache, mark: CollectionMark) {
    const entry=favorites.find(item=>item.assetKey===result.assetKey);
    const field=mark === "watching" ? "watchingAt" : mark === "watched" ? "watchedAt" : "wantToWatchAt";
    void saveCollectionMark(result.assetKey,mark,!entry?.[field]);
  }
  function toggleFavorite(result: ResultWithCache) { updateCollectionMark(result,"wantToWatch"); }
  function removeCollectionMark(assetKey: string, mark: CollectionMark) { void saveCollectionMark(assetKey,mark,false); }

  async function refreshHistoryAssetStatus() {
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

  async function refreshCachedAssets() {
    setCachedAssetsLoading(true);
    try {
      const response = await listCachedAssets(100);
      setCachedAssets(response.items.map((item) => item.asset));
    } catch (cachedAssetsError) {
      handleRequestError(cachedAssetsError, copy.fallbackErrors.cachedTitles);
    } finally {
      setCachedAssetsLoading(false);
    }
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
          results: nextResults,
          hasMore: Boolean(response.hasMore),
          nextOffset: response.nextOffset ?? 0,
          mode: response.mode ?? mode,
          catalogRevision: response.catalogRevision
        };
        browseViewCacheRef.current.set(cacheKey, entry);
        writeSession(`browse:${cacheKey}`, entry);
        if (persistentCacheKey) {
          void writeBrowseCache(persistentCacheKey, entry);
        }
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
    const cacheKey = `${browseViewCacheKey(requestChannel, requestView)}:${seed ?? ""}`;
    const persistentCacheKey = browseCacheKey(
      role === "member" && member?.id ? `member:${member.id}` : role ?? "guest",
      requestChannel,
      requestView
    );
    let cachedBrowseView = !append && !options.force && cacheKey ? browseViewCacheRef.current.get(cacheKey) ?? readSession<BrowseViewCacheEntry | undefined>(`browse:${cacheKey}`, undefined) : undefined;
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
      if (cachedBrowseView) {
        applyBrowseCache(cachedBrowseView);
      }
      if (requestView !== "lucky" && !append && !options.force && !cachedBrowseView) {
        const persistedEntry = await readBrowseCache<BrowseViewCacheEntry>(persistentCacheKey);
        if (!browseResponseIsCurrent(browseRequestStateRef.current.active, request)) {
          return;
        }
        if (persistedEntry) {
          cachedBrowseView = persistedEntry.value;
          if (cacheKey) {
            browseViewCacheRef.current.set(cacheKey, cachedBrowseView);
          }
          applyBrowseCache(cachedBrowseView);
        }
      }
      if (cachedBrowseView && !append && !options.force) {
        return;
      }
      if (!append) {
        if (!cachedBrowseView && requestView === "lucky") {
          setBrowseResults([]);
          setBrowseHasMore(false);
          setBrowseNextOffset(0);
          setBrowseLoadMode("random");
        }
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
        applyBrowseResponse(response, append, mode, cacheKey, persistentCacheKey);
      } catch (browseError) {
        if (browseResponseIsCurrent(browseRequestStateRef.current.active, request)) {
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

  async function recacheHistoryEntry(entry: PlaybackHistoryEntry) {
    if (!entry.result) {
      setError(copy.history.recacheHint);
      return;
    }

    await openPlaybackLineDialog(entry.assetKey, entry.result, { after: "historyRecache" });
  }

  function applyAuth(auth: AuthCheckResponse) {
    setSessionScope(auth.member?.id ?? auth.role);
    browseViewCacheRef.current.clear();
    setAuthRestoring(false);
    setRole(auth.role);
    setMember(auth.member);
    setAdminUnlocked(auth.role === "admin");
    collectionEpoch.current += 1;
    setFavorites([]);setCollectionRevision("0");setCollectionReady(false);setCollectionUndoId(undefined);setCollectionError("");
    const legacy=normalizeFavorites(readJsonStorage<FavoriteEntry[]>(favoriteKeyForIdentity(auth.role, auth.member?.id), []));
    setLegacyRecords(legacy.flatMap(entry => entry.doubanImport ? [entry.doubanImport] : []));
  }

  function completeAuth(auth: AuthCheckResponse) {
    applyAuth(auth);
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

  async function refreshMemberCodes() {
    if (!adminUnlocked) {
      return;
    }

    try {
      const [codesResponse, invitationsResponse] = await Promise.all([
        listMemberCodes(),
        listMemberInvitations()
      ]);
      setMemberCodes(codesResponse.codes);
      setMemberInvitations((currentInvitations) => invitationsResponse.invitations.map((invitation) => {
        const currentInvitation = currentInvitations.find((item) => item.id === invitation.id);
        return {
          ...invitation,
          code: currentInvitation?.code
        };
      }));
      setAdminError("");
    } catch (adminListError) {
      setAdminError(errorMessage(adminListError, copy.fallbackErrors.memberAccess));
    }
  }

  async function refreshLoginAudit() {
    if (!adminUnlocked) {
      return;
    }

    setLoginAuditLoading(true);
    try {
      const response = await listLoginAudit(loginAuditLimit);
      setLoginAudit(response.events);
      setAdminError("");
    } catch (auditError) {
      setAdminError(errorMessage(auditError, copy.fallbackErrors.loginAudit));
    } finally {
      setLoginAuditLoading(false);
    }
  }

  async function refreshAdminMovieRequests() {
    if (!adminUnlocked) {
      return;
    }

    setAdminMovieRequestsLoading(true);
    try {
      const response = await listMovieRequests(movieRequestLimit);
      setAdminMovieRequests(response.requests);
      setAdminError("");
    } catch (requestError) {
      setAdminError(errorMessage(requestError, copy.fallbackErrors.movieRequests));
    } finally {
      setAdminMovieRequestsLoading(false);
    }
  }

  async function refreshAdminNotices() {
    if (!adminUnlocked) {
      return;
    }

    setAdminNoticesLoading(true);
    try {
      const response = await listAdminNotices(100);
      setAdminNotices(response.notices);
      setAdminError("");
    } catch (noticeListError) {
      setAdminError(errorMessage(noticeListError, "无法加载站内信。"));
    } finally {
      setAdminNoticesLoading(false);
    }
  }

  async function refreshCacheJobs() {
    if (!adminUnlocked) {
      return;
    }

    setCacheJobsLoading(true);
    try {
      const response = await listCacheJobs(adminCacheJobLimit);
      setCacheJobs(response.jobs);
      setAdminError("");
    } catch (cacheJobError) {
      setAdminError(errorMessage(cacheJobError, copy.fallbackErrors.cacheJobs));
    } finally {
      setCacheJobsLoading(false);
    }
  }

  async function retryAdminCacheJob(jobId: string) {
    setCacheJobsLoading(true);
    setAdminError("");
    try {
      const response = await retryCacheJob(jobId);
      upsertTrackedItem({
        job: response.job,
        asset: response.asset
      });
      await refreshCacheJobs();
    } catch (retryError) {
      setAdminError(errorMessage(retryError, copy.fallbackErrors.retryCacheJob));
    } finally {
      setCacheJobsLoading(false);
    }
  }

  async function deleteAdminCacheJob(jobId: string) {
    setCacheJobsLoading(true);
    setAdminError("");
    try {
      const response = await deleteCacheJob(jobId);
      if (response.jobId) {
        setTrackedItems((currentItems) => currentItems.filter((item) => item.job.id !== response.jobId));
      }
      if (response.assetKey) {
        setCachedAssets((currentAssets) => currentAssets.filter((item) => item.assetKey !== response.assetKey));
      }
      await refreshCacheJobs();
      await refreshCachedAssets();
    } catch (deleteError) {
      setAdminError(errorMessage(deleteError, copy.fallbackErrors.deleteCacheEntry));
    } finally {
      setCacheJobsLoading(false);
    }
  }

  async function deleteAdminCachedAsset(assetKey: string) {
    setCachedAssetsLoading(true);
    setAdminError("");
    try {
      const response = await deleteCachedAsset(assetKey);
      if (response.assetKey) {
        setCachedAssets((currentAssets) => currentAssets.filter((item) => item.assetKey !== response.assetKey));
      }
      if (response.jobId) {
        setTrackedItems((currentItems) => currentItems.filter((item) => item.job.id !== response.jobId));
      }
      await refreshCacheJobs();
      await refreshCachedAssets();
    } catch (deleteError) {
      setAdminError(errorMessage(deleteError, copy.fallbackErrors.deleteCachedVideo));
    } finally {
      setCachedAssetsLoading(false);
    }
  }

  async function updateAdminMovieRequestStatus(id: string, status: MovieRequestStatus) {
    setAdminLoading(true);
    setAdminError("");
    try {
      const response = await updateMovieRequestStatusApi(id, { status });
      setAdminMovieRequests((currentRequests) => currentRequests.map((request) => (
        request.id === id ? response.request : request
      )));
    } catch (requestError) {
      setAdminError(errorMessage(requestError, copy.fallbackErrors.updateMovieRequest));
    } finally {
      setAdminLoading(false);
    }
  }

  async function createMemberNotice(input: Parameters<typeof createAdminNotice>[0]) {
    setAdminLoading(true);
    setAdminError("");
    try {
      const response = await createAdminNotice(input);
      setAdminNotices((currentNotices) => [
        response.notice,
        ...currentNotices.filter((notice) => notice.id !== response.notice.id)
      ]);
      showToast({
        title: "站内信已发送",
        description: response.notice.audience === "all" ? "所有成员都会看到这条公告。" : "目标成员会在站内信里看到它。",
        variant: "success"
      });
    } catch (noticeError) {
      setAdminError(errorMessage(noticeError, "无法发送站内信。"));
    } finally {
      setAdminLoading(false);
    }
  }

  async function unlockAdmin() {
    const candidate = adminKeyInput.trim();
    if (!candidate) {
      setAdminError(copy.admin.errors.enterAdminKey);
      return;
    }

    const previousKey = getAccessKey();
    setAdminLoading(true);
    setAdminError("");
    setAccessKey(candidate);
    try {
      const auth = await checkAccess();
      if (auth.role !== "admin") {
        setAccessKey(previousKey);
        setAdminError(copy.admin.errors.notAdminKey);
        return;
      }

      applyAuth(auth);
      setAdminKeyInput("");
      const [codesResponse, invitationsResponse] = await Promise.all([
        listMemberCodes(),
        listMemberInvitations()
      ]);
      setMemberCodes(codesResponse.codes);
      setMemberInvitations(invitationsResponse.invitations);
      await refreshCachedAssets();
      try {
        const jobsResponse = await listCacheJobs(adminCacheJobLimit);
        setCacheJobs(jobsResponse.jobs);
      } catch (cacheJobError) {
        setAdminError(errorMessage(cacheJobError, copy.fallbackErrors.cacheJobs));
      }
      try {
        setAdminMovieRequestsLoading(true);
        const requestsResponse = await listMovieRequests(movieRequestLimit);
        setAdminMovieRequests(requestsResponse.requests);
      } catch (requestError) {
        setAdminError(errorMessage(requestError, copy.fallbackErrors.movieRequests));
      } finally {
        setAdminMovieRequestsLoading(false);
      }
      try {
        setAdminNoticesLoading(true);
        const noticesResponse = await listAdminNotices(100);
        setAdminNotices(noticesResponse.notices);
      } catch (noticeError) {
        setAdminError(errorMessage(noticeError, "无法加载站内信。"));
      } finally {
        setAdminNoticesLoading(false);
      }
      try {
        setLoginAuditLoading(true);
        const auditResponse = await listLoginAudit(loginAuditLimit);
        setLoginAudit(auditResponse.events);
      } catch (auditError) {
        setAdminError(errorMessage(auditError, copy.fallbackErrors.loginAudit));
      } finally {
        setLoginAuditLoading(false);
      }
    } catch (adminAccessError) {
      setAccessKey(previousKey);
      setAdminError(errorMessage(adminAccessError, copy.fallbackErrors.adminKey));
    } finally {
      setAdminLoading(false);
    }
  }

  async function generateSignupInvitation() {
    setAdminLoading(true);
    setAdminError("");
    try {
      const response = await createSignupInvitation({
        credits: Number.isFinite(memberCredits) && memberCredits >= 0 ? memberCredits : defaultMemberCredits
      });
      setMemberInvitations((currentInvitations) => [
        response.invitation,
        ...currentInvitations.filter((invitation) => invitation.id !== response.invitation.id)
      ]);
      setMemberCredits(defaultMemberCredits);
      showToast({
        title: copy.toast.signupInviteCreated.title,
        description: copy.toast.signupInviteCreated.description,
        variant: "success"
      });
    } catch (generateError) {
      setAdminError(errorMessage(generateError, copy.fallbackErrors.generateInvitation));
    } finally {
      setAdminLoading(false);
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
    const credits = memberCreditEdits[id] ?? currentCode?.credits.remaining ?? 0;
    if (!Number.isFinite(credits) || credits < 0) {
      setAdminError(copy.admin.errors.creditNonNegative);
      return;
    }

    setAdminLoading(true);
    setAdminError("");
    try {
      const response = await setMemberCreditsApi(id, { credits });
      setMemberCodes((currentCodes) => currentCodes.map((code) => (
        code.id === id
          ? { ...response.code, code: code.code }
          : code
      )));
      setMemberCreditEdit(id, response.code.credits.remaining);
    } catch (creditUpdateError) {
      setAdminError(errorMessage(creditUpdateError, copy.fallbackErrors.updateCredits));
    } finally {
      setAdminLoading(false);
    }
  }

  async function adjustMemberCredits(delta: number) {
    const normalizedDelta = Math.trunc(delta);
    if (!Number.isFinite(normalizedDelta) || normalizedDelta === 0) {
      setAdminError(copy.admin.errors.creditAdjustment);
      return;
    }

    setAdminLoading(true);
    setAdminError("");
    try {
      const response = await adjustMemberCreditsApi({ delta: normalizedDelta });
      setMemberCodes((currentCodes) => response.codes.map((code) => {
        const currentCode = currentCodes.find((item) => item.id === code.id);
        return {
          ...code,
          code: currentCode?.code
        };
      }));
      setMemberCreditEdits({});
    } catch (creditUpdateError) {
      setAdminError(errorMessage(creditUpdateError, copy.fallbackErrors.adjustCredits));
    } finally {
      setAdminLoading(false);
    }
  }

  async function generateResetInvitation(id: string) {
    setAdminLoading(true);
    setAdminError("");
    try {
      const response = await createResetInvitation(id);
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
      setAdminError(errorMessage(passcodeUpdateError, copy.fallbackErrors.resetInvitation));
      return false;
    } finally {
      setAdminLoading(false);
    }
  }

  async function revokeMemberCode(id: string) {
    setAdminLoading(true);
    setAdminError("");
    try {
      const response = await revokeMemberAccessCode(id);
      setMemberCodes((currentCodes) => currentCodes.map((code) => (
        code.id === id
          ? { ...response.code, code: code.code }
          : code
      )));
    } catch (revokeError) {
      setAdminError(errorMessage(revokeError, copy.fallbackErrors.revokeCode));
    } finally {
      setAdminLoading(false);
    }
  }

  async function deleteMemberCode(id: string) {
    setAdminLoading(true);
    setAdminError("");
    try {
      await deleteMemberAccessCode(id);
      setMemberCodes((currentCodes) => currentCodes.filter((code) => code.id !== id));
    } catch (deleteError) {
      setAdminError(errorMessage(deleteError, copy.fallbackErrors.deleteCode));
    } finally {
      setAdminLoading(false);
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

  async function openOwnCreditUsage() {
    if (routeFromLocation().section !== "usage" || routeFromLocation().tab !== "profile") { navigatePage({ tab: "profile", browseChannel, browseView, query: "", section: "usage" }); return; }
    setCreditUsageOpen(true);
    setCreditUsageLoading(true);
    setCreditUsageError("");
    setCreditUsage(undefined);
    try {
      const response = await listOwnCreditUsage(100);
      setCreditUsage(response);
      updateCurrentMemberCredits(response.member?.credits);
    } catch (usageError) {
      if (isUnauthorizedError(usageError)) {
        handleRequestError(usageError, copy.fallbackErrors.spendingRecord);
        return;
      }
      setCreditUsageError(errorMessage(usageError, copy.fallbackErrors.spendingRecord));
    } finally {
      setCreditUsageLoading(false);
    }
  }

  async function refreshOwnMovieRequests(showLoading = false) {
    if (role !== "member" && role !== "admin") {
      return;
    }

    if (ownMovieRequestsRefreshRef.current) {
      if (showLoading && !ownMovieRequestsLoaded) {
        setMovieRequestLoading(true);
      }
      try {
        await ownMovieRequestsRefreshRef.current;
      } finally {
        if (showLoading) {
          setMovieRequestLoading(false);
        }
      }
      return;
    }

    if (showLoading) {
      setMovieRequestLoading(true);
    }
    setMovieRequestError("");

    const refreshPromise = (async () => {
      const response = await listOwnMovieRequests(movieRequestLimit);
      setOwnMovieRequests(response.requests);
      setOwnMovieRequestsLoaded(true);
    })();
    ownMovieRequestsRefreshRef.current = refreshPromise;

    try {
      await refreshPromise;
    } catch (requestError) {
      if (isUnauthorizedError(requestError)) {
        handleRequestError(requestError, copy.fallbackErrors.movieRequests);
        return;
      }
      if (showLoading || movieRequestOpen) {
        setMovieRequestError(errorMessage(requestError, copy.fallbackErrors.movieRequests));
      }
    } finally {
      ownMovieRequestsRefreshRef.current = undefined;
      if (showLoading) {
        setMovieRequestLoading(false);
      }
    }
  }

  function openMovieRequestDialog() {
    if (routeFromLocation().section !== "requests" || routeFromLocation().tab !== "profile") { navigatePage({ tab: "profile", browseChannel, browseView, query: "", section: "requests" }); return; }
    setMovieRequestOpen(true);
    void refreshOwnMovieRequests(!ownMovieRequestsLoaded);
  }

  async function refreshOwnNotices(showLoading = false) {
    if (role !== "member") {
      return;
    }

    if (showLoading) {
      setNoticeLoading(true);
    }
    setNoticeError("");
    try {
      const response = await listOwnNotices(100);
      setOwnNotices(response.notices);
      setOwnNoticesLoaded(true);
    } catch (noticeListError) {
      if (isUnauthorizedError(noticeListError)) {
        handleRequestError(noticeListError, "无法加载站内信。");
        return;
      }
      setNoticeError(errorMessage(noticeListError, "无法加载站内信。"));
    } finally {
      if (showLoading) {
        setNoticeLoading(false);
      }
    }
  }

  function openNoticeInbox() {
    if (routeFromLocation().section !== "notices" || routeFromLocation().tab !== "profile") { navigatePage({ tab: "profile", browseChannel, browseView, query: "", section: "notices" }); return; }
    setNoticeInboxOpen(true);
    void refreshOwnNotices(true);
  }

  async function markNoticeRead(id: string) {
    setNoticeLoading(true);
    setNoticeError("");
    try {
      const response = await markOwnNoticeRead(id);
      setOwnNotices((currentNotices) => currentNotices.map((notice) => (
        notice.id === id ? response.notice : notice
      )));
    } catch (noticeReadError) {
      setNoticeError(errorMessage(noticeReadError, "无法标记已读。"));
    } finally {
      setNoticeLoading(false);
    }
  }

  async function submitMovieRequest(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const text = movieRequestText.trim();
    if (!text) {
      setMovieRequestError(copy.request.errors.describe);
      return;
    }

    setMovieRequestLoading(true);
    setMovieRequestError("");
    try {
      const response = await createMovieRequest({ text });
      setOwnMovieRequests((currentRequests) => [
        response.request,
        ...currentRequests.filter((request) => request.id !== response.request.id)
      ]);
      setOwnMovieRequestsLoaded(true);
      setMovieRequestText("");
      showToast({
        title: copy.toast.requestSubmitted.title,
        description: copy.toast.requestSubmitted.description,
        variant: "success"
      });
    } catch (requestError) {
      if (isUnauthorizedError(requestError)) {
        handleRequestError(requestError, copy.fallbackErrors.submitRequest);
        return;
      }
      setMovieRequestError(errorMessage(requestError, copy.fallbackErrors.submitRequest));
    } finally {
      setMovieRequestLoading(false);
    }
  }

  async function openForumThread(threadId: string, options: { showLoading?: boolean } = {}) {
    if (options.showLoading ?? true) {
      setForumThreadLoading(true);
    }
    setForumError("");
    try {
      const response = await getForumThread(threadId);
      if (routeFromLocation().threadId && routeFromLocation().threadId !== threadId) return;
      setForumThread(response.thread);
      setForumReplyText(readSession(`draft:reply:${member?.id ?? role}:${threadId}`, ""));
    } catch (forumThreadError) {
      if (isUnauthorizedError(forumThreadError)) {
        handleRequestError(forumThreadError, copy.fallbackErrors.forum);
        return;
      }
      setForumError(errorMessage(forumThreadError, copy.fallbackErrors.forum));
    } finally {
      setForumThreadLoading(false);
    }
  }

  async function refreshForumThreads(showLoading = true) {
    setForumThreadsLoaded(true);
    if (showLoading) {
      setForumLoading(true);
    }
    setForumError("");
    try {
      const response = await listForumThreads(forumThreadLimit);
      setForumThreads(response.threads);
      const currentThreadId = routeFromLocation().threadId ?? forumThread?.id;
      const nextThreadId = currentThreadId;
      if (nextThreadId) {
        await openForumThread(nextThreadId, { showLoading: false });
      } else {
        setForumThread(undefined);
      }
    } catch (forumListError) {
      if (isUnauthorizedError(forumListError)) {
        handleRequestError(forumListError, copy.fallbackErrors.forum);
        return;
      }
      setForumError(errorMessage(forumListError, copy.fallbackErrors.forum));
    } finally {
      setForumLoading(false);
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

    setForumSubmitting(true);
    setForumError("");
    try {
      const response = await createForumThread({ title, body });
      setForumThreads((currentThreads) => [
        response.thread,
        ...currentThreads.filter((thread) => thread.id !== response.thread.id)
      ].slice(0, forumThreadLimit));
      setForumThread(response.thread);
      commitNavigation({ ...routeFromLocation(), tab: "forum", page: "thread", threadId: response.thread.id }, "push");
      setForumThreadsLoaded(true);
      setForumDraftTitle("");
      setForumDraftBody("");
      setForumReplyText("");
    } catch (forumCreateError) {
      if (isUnauthorizedError(forumCreateError)) {
        handleRequestError(forumCreateError, copy.fallbackErrors.submitForumThread);
        return;
      }
      setForumError(errorMessage(forumCreateError, copy.fallbackErrors.submitForumThread));
    } finally {
      setForumSubmitting(false);
    }
  }

  async function submitForumReply(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const body = forumReplyText.trim();
    if (!forumThread) {
      return;
    }
    if (!body) {
      setForumError(copy.forum.errors.replyRequired);
      return;
    }

    setForumReplySubmitting(true);
    setForumError("");
    try {
      const response = await createForumReply(forumThread.id, { body });
      setForumThread(response.thread);
      setForumThreads((currentThreads) => [
        response.thread,
        ...currentThreads.filter((thread) => thread.id !== response.thread.id)
      ].slice(0, forumThreadLimit));
      setForumReplyText("");
    } catch (forumReplyError) {
      if (isUnauthorizedError(forumReplyError)) {
        handleRequestError(forumReplyError, copy.fallbackErrors.submitForumReply);
        return;
      }
      setForumError(errorMessage(forumReplyError, copy.fallbackErrors.submitForumReply));
    } finally {
      setForumReplySubmitting(false);
    }
  }

  async function openMemberCreditUsage(id: string) {
    setCreditUsageOpen(true);
    setCreditUsageLoading(true);
    setCreditUsageError("");
    setCreditUsage(undefined);
    try {
      const response = await listMemberCreditUsage(id, 100);
      setCreditUsage(response);
      setMemberCodes((currentCodes) => currentCodes.map((code) => (
        code.id === id && response.member
          ? { ...code, credits: response.member.credits }
          : code
      )));
    } catch (usageError) {
      if (isUnauthorizedError(usageError)) {
        handleRequestError(usageError, copy.fallbackErrors.memberSpendingRecord);
        return;
      }
      setCreditUsageError(errorMessage(usageError, copy.fallbackErrors.memberSpendingRecord));
    } finally {
      setCreditUsageLoading(false);
    }
  }

  async function saveOwnProfile(name: string, newPasscode?: string) {
    setProfileLoading(true);
    setProfileError("");
    try {
      const response = await updateMemberProfile({
        name,
        newPasscode
      });
      if (newPasscode) {
        setAccessKey(newPasscode);
      }
      setMember({
        id: response.code.id,
        name: response.code.name,
        credits: response.code.credits
      });
      setProfileOpen(false);
      showToast({
        title: copy.toast.profileSaved.title,
        description: newPasscode ? copy.toast.profileSaved.withPasscode : copy.toast.profileSaved.nameOnly,
        variant: "success"
      });
    } catch (profileUpdateError) {
      setProfileError(errorMessage(profileUpdateError, copy.fallbackErrors.updateProfile));
    } finally {
      setProfileLoading(false);
    }
  }

  async function refreshSessions() {
    setSessionsLoading(true);
    try { setSessions((await listSessions()).sessions); }
    catch (sessionError) { setProfileError(errorMessage(sessionError, "无法加载已登录设备。")); }
    finally { setSessionsLoading(false); }
  }

  async function removeSession(id: string) {
    try {
      await revokeSession(id);
      setSessions((current) => current.filter((session) => session.id !== id));
      if (sessions.some((session) => session.id === id && session.current)) lockCinema();
    } catch (sessionError) { setProfileError(errorMessage(sessionError, "无法退出该设备。")); }
  }

  function lockCinema() {
    clearSessionState();
    setSearchSessionReady("");
    setSearchDraft("");
    setSubmittedSearch(undefined);
    setSearchPreviewResults([]);
    collectionEpoch.current += 1;
    setCollectionReady(false);
    setLegacyRecords([]);
    clearAccessKey();
    setAuthRestoring(false);
    setUnlocked(false);
    setRole(undefined);
    setMember(undefined);
    setProfileOpen(false);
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
    browseRequestStateRef.current = {
      ...browseRequestStateRef.current,
      loadingInitial: false,
      loadingMore: false
    };
    setBrowseLoadingMore(false);
    setBrowseHasMore(false);
    setBrowseNextOffset(0);
    setBrowseCatalogRevision(undefined);
    setPlayback(undefined);
    setJob(undefined);
    setAsset(undefined);
    setMemberCodes([]);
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
    if ((!searchOpen && locationRoute.page !== "search") || !submittedSearch) {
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
    const timer = window.setTimeout(async () => {
      try {
        const [response, peopleResponse] = await Promise.all([
          searchAssets(normalizedQuery),
          peopleEnabled ? searchPeople(normalizedQuery, 20) : undefined
        ]);
        if (searchPreviewRequestRef.current !== requestId) {
          return;
        }
        setSearchPreviewResults(response.results);
        setSearchPreviewPeople(peopleResponse?.people ?? []);
        setSearchSavedAt(Date.now());
      } catch (previewError) {
        if (searchPreviewRequestRef.current !== requestId) {
          return;
        }
        if (isUnauthorizedError(previewError)) {
          handleRequestError(previewError, copy.fallbackErrors.searchFailed);
          return;
        }
        setSearchDialogError(cacheErrorLabel(errorMessage(previewError, copy.fallbackErrors.searchFailed)));
      } finally {
        if (searchPreviewRequestRef.current === requestId) {
          setSearchPreviewLoading(false);
        }
      }
    }, 0);

    return () => {
      window.clearTimeout(timer);
      searchPreviewRequestRef.current += 1;
    };
  }, [submittedSearch, searchOpen, locationRoute.page, peopleEnabled]);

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
          if (activeTab === "cached" || activeTab === "favorites" || activeTab === "watchlist" || activeTab === "tasks") {
            await refreshCachedAssets();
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
        // A server-side configuration or network failure must not leave the
        // non-dismissible session-restoration dialog open forever.
        setAuthRestoring(false);
        handleRequestError(authError, copy.access.errors.passcodeMismatch);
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
    writeRoute(initialPermittedRoute, "replace");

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
      // A new player tab must resume the explicit selection from its URL.
      // A bare watch link still asks for a line in this tab.
      if (initialPermittedRoute.playerLine) {
        void openPlayer(initialPermittedRoute.playerAssetKey, undefined, {
          target: "currentTab",
          syncHistory: false,
          line: initialPermittedRoute.playerLine
        });
      } else {
        setPlaybackOpening(false);
        void openPlaybackLineDialog(initialPermittedRoute.playerAssetKey, undefined, { target: "currentTab" });
      }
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
        setPlayback(undefined);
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

      if (nextRoute.playerAssetKey && (nextRoute.playerAssetKey !== playback?.assetKey || nextRoute.playerLine !== playback?.line)) {
        if (nextRoute.playerLine) {
          void openPlayer(nextRoute.playerAssetKey, undefined, {
            target: "currentTab",
            syncHistory: false,
            line: nextRoute.playerLine
          });
        } else {
          setPlaybackOpening(false);
          void openPlaybackLineDialog(nextRoute.playerAssetKey, undefined, { target: "currentTab" });
        }
      }
    }

    window.addEventListener("popstate", applyRouteFromHistory);
    return () => window.removeEventListener("popstate", applyRouteFromHistory);
  }, [role, adminUnlocked, history.length, playback?.assetKey, playback?.line]);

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
  }, [activeTab, history.length, role, unlocked]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (activeTab === "cached" || activeTab === "favorites" || activeTab === "tasks" || activeTab === "watchlist") {
      void refreshCachedAssets();
    }
  }, [activeTab, role, unlocked]);

  useEffect(() => {
    if ((role === "member" || role === "admin") && !ownMovieRequestsLoaded) {
      void refreshOwnMovieRequests(false);
    }
  }, [role, ownMovieRequestsLoaded]);

  useEffect(() => {
    if (role === "member" && !ownNoticesLoaded) {
      void refreshOwnNotices(false);
    }
  }, [role, ownNoticesLoaded]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (activeTab === "forum" && !forumThreadsLoaded && !forumThreadsAutoLoadRef.current) {
      forumThreadsAutoLoadRef.current = true;
      void refreshForumThreads(true);
    }
  }, [activeTab, forumThreadsLoaded, role, unlocked]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (peopleEnabled && activeTab === "people" && !directoryLoaded && !directoryLoading) {
      void refreshPeopleDirectory();
    }
  }, [activeTab, directoryLoaded, directoryLoading, peopleEnabled, role, unlocked]);

  useEffect(() => {
    if (!peopleEnabled || !unlocked || !role || activeTab !== "people" || personId || !directoryLoaded || directoryQuery === directoryAppliedQuery) {
      return;
    }
    const timer = window.setTimeout(() => void refreshPeopleDirectory(directoryQuery), 300);
    return () => window.clearTimeout(timer);
  }, [activeTab, directoryAppliedQuery, directoryLoaded, directoryQuery, peopleEnabled, personId, role, unlocked]);

  useEffect(() => {
    if (!unlocked || !role) {
      return;
    }

    if (activeTab === "library" && cachedAssets.length === 0 && !cachedAssetsLoading) {
      void refreshCachedAssets();
    }
  }, [activeTab, role, unlocked]);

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
      dismissible={serviceWakePreviewOpen && !coldStartWakeDialog.open}
      open={serviceWakeDialogOpen}
      onOpenChange={handleServiceWakeDialogOpenChange}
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
    const saved = readSession<{ draft: string; submitted?: { query: string }; results: ResultWithCache[]; people?: PublicPersonSummary[]; scope: string; savedAt: number }>("search", { draft: "", results: [], scope: "all", savedAt: 0 });
    setSearchDraft(saved.draft); setSubmittedSearch(saved.submitted); setSearchPreviewResults(saved.results); setSearchPreviewPeople(saved.people ?? []); setSearchScope(saved.scope); setSearchSavedAt(saved.savedAt);
    setSearchSessionReady(scope);
  }, [unlocked, member?.id, role]);
  useEffect(() => {
    if (!unlocked || searchSessionReady !== (member?.id ?? role ?? "guest")) return;
    writeSession("search", { draft: searchDraft, submitted: submittedSearch, results: searchPreviewResults, people: searchPreviewPeople, scope: searchScope, savedAt: searchSavedAt }, { draft: searchDraft, submitted: submittedSearch, results: [], people: [], scope: searchScope, savedAt: 0 });
  }, [unlocked, searchSessionReady, searchDraft, submittedSearch, searchPreviewResults, searchPreviewPeople, searchScope, searchSavedAt, member?.id, role]);
  useEffect(() => {
    if (!unlocked || !searchSessionReady || locationRoute.page !== "search") return;
    setSearchDraft(locationRoute.query); setSearchScope(locationRoute.scope ?? "all");
    if (submittedSearch?.query !== locationRoute.query) { setSearchSavedAt(0); setSearchPreviewResults([]); setSubmittedSearch(locationRoute.query ? { query: locationRoute.query } : undefined); }
  }, [unlocked, searchSessionReady, locationRoute.page, locationRoute.query]);

  const draftScope = member?.id ?? role ?? "guest";
  useSessionDraft(`forum-title:${draftScope}`, forumDraftTitle, setForumDraftTitle, unlocked && Boolean(searchSessionReady));
  useSessionDraft(`forum-body:${draftScope}`, forumDraftBody, setForumDraftBody, unlocked && Boolean(searchSessionReady));
  useSessionDraft(`reply:${draftScope}:${forumThread?.id ?? ""}`, forumReplyText, setForumReplyText, unlocked && Boolean(searchSessionReady) && Boolean(forumThread));
  useSessionDraft(`request:${draftScope}`, movieRequestText, setMovieRequestText, unlocked && Boolean(searchSessionReady));
  useEffect(() => {
    if (!unlocked) return;
    if (locationRoute.tab === "forum" && locationRoute.threadId) { setForumThread(undefined); void openForumThread(locationRoute.threadId); }
    if (locationRoute.tab === "profile") {
      setMovieRequestOpen(locationRoute.section === "requests"); setNoticeInboxOpen(locationRoute.section === "notices"); setCreditUsageOpen(locationRoute.section === "usage");
      if (locationRoute.section === "requests") openMovieRequestDialog();
      if (locationRoute.section === "notices") openNoticeInbox();
      if (locationRoute.section === "usage") void openOwnCreditUsage();
    } else { setMovieRequestOpen(false); setNoticeInboxOpen(false); setCreditUsageOpen(false); }
  }, [unlocked, locationRoute.tab, locationRoute.threadId, locationRoute.section]);
  useEffect(() => {
    if (!unlocked || locationRoute.tab !== "people" || locationRoute.personId) return;
    if (directoryQuery === locationRoute.query) return;
    const timer = setTimeout(() => commitNavigation({ ...routeFromLocation(), query: directoryQuery }, "replace"), 300);
    return () => clearTimeout(timer);
  }, [directoryQuery, unlocked, locationRoute.tab, locationRoute.personId]);

  if (authRestoring) {
    if (initialRoute.playerAssetKey) {
      return <PlaybackOpening restoringSession />;
    }
    return (
      <ServiceWakeDialog
        open
        title={copy.access.restoringSession}
        onOpenChange={() => undefined}
      />
    );
  }

  if (!unlocked) {
    return (
      <>
        {serviceWakeDialog}
        <AccessGate
          theme={theme}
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
        onScopeChange={(scope) => { setSearchScope(scope); if (locationRoute.page === "search") commitNavigation({ ...locationRoute, scope }, "push"); }}
        open={searchOpen || locationRoute.page === "search"}
        query={searchDraft}
        submittedQuery={submittedSearch?.query}
        results={searchPreviewResults}
        people={peopleEnabled ? searchPreviewPeople : []}
        onOpenChange={handleSearchDialogOpenChange}
        onQueryChange={setSearchDraft}
        onSearch={(event) => void runDialogSearch(event)}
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
    return <PlaybackOpening />;
  }

  if (playback) {
    return (
      <>
        <Player
          playback={playback}
          onClose={closePlayer}
          onPlaybackEnded={closePlayer}
          onRenewPlayback={() => renewCurrentPlayback(playback.assetKey)}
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
          });
        }}
        onCancel={closePlayer}
        onUpdate={(admission) => {
          setPlaybackQueue((current) => current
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
    : member?.credits
      ? `${member.credits.remaining}${member.credits.unitSymbol}`
      : copy.common.cinemaMember;
  const noticeUnreadCount = ownNotices.filter((notice) => !notice.readAt).length;

  return (
    <>
      {serviceWakeDialog}
      {serviceWakePreviewButton}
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
          if (open) void refreshSessions();
          if (!open) {
            setProfileError("");
          }
        }}
        onSubmit={(name, newPasscode) => void saveOwnProfile(name, newPasscode)}
        sessions={sessions}
        sessionsLoading={sessionsLoading}
        onRevokeSession={(id) => void removeSession(id)}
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
            setCreditUsageError("");
          }
        }}
      />
      {creditConfirmDialog}
      <PlaybackLineDialog
        choice={playbackLineChoice}
        preferredLine={preferredPlaybackLine}
        onClose={() => setPlaybackLineChoice(undefined)}
        onDownload={() => void downloadPlaybackLineChoice()}
        onSelect={(line) => void choosePlaybackLine(line)}
      />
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
        activeTab={activeTab}
        accountDetail={accountDetail}
        accountLabel={accountLabel}
        canChangePasscode={role === "member"}
        canRequestMovie={role === "member" || role === "admin"}
        noticeUnreadCount={noticeUnreadCount}
        showAdmin={showAdmin}
        theme={theme}
        onActiveTabChange={navigateToTab}
        onLock={lockCinema}
        onOpenHome={() => openBrowseChannel("recommended")}
        onOpenPeople={peopleEnabled ? () => navigateToTab("people") : undefined}
        onOpenStatistics={() => navigateToTab("statistics")}
        onOpenForum={() => navigateToTab("forum")}
        onOpenFavorites={() => navigateToTab("favorites")}
        onOpenHelp={() => navigateToTab("help")}
        onOpenHistory={() => navigateToTab("history")}
        onOpenWatchlist={() => navigateToTab("watchlist")}
        onOpenNowPlaying={() => navigateToTab("nowPlaying")}
        onOpenMovieRequest={openMovieRequestDialog}
        onOpenNotices={openNoticeInbox}
        onOpenProfile={() => setProfileOpen(true)}
        onOpenSpending={() => void openOwnCreditUsage()}
        onOpenTasks={() => navigateToTab("tasks")}
        onOpenSearch={openSearchDialog}
        onToggleTheme={() => setTheme((currentTheme) => (currentTheme === "dark" ? "light" : "dark"))}
        library={locationRoute.page === "search" ? searchSurface : personId && activeTab === "library" ? (
          <PersonDetail
            person={person}
            works={personWorks}
            loading={personLoading}
            error={personError}
            backLabel="返回片库"
            onBack={closePersonDetail}
            onOpenWork={openWorkFromPerson}
            onRetry={() => void loadPersonDetail(personId)}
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
            onSelect={(selectedResult, variant) => void selectResult(selectedResult, variant)}
            onDownload={(selectedResult, variant) => void downloadResult(selectedResult, variant)}
          />
        )}
        people={personId && activeTab === "people" ? (
          <PersonDetail
            person={person}
            works={personWorks}
            loading={personLoading}
            error={personError}
            backLabel="返回人物索引"
            onBack={closePersonDetail}
            onOpenWork={openWorkFromPerson}
            onRetry={() => void loadPersonDetail(personId)}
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
            onOpen={(cachedAsset) => void openPlaybackLineDialog(cachedAsset.assetKey)}
            onRefresh={() => void refreshCachedAssets()}
          />
        )}
        history={(
          <HistoryPanel
            creditPolicy={creditPolicy}
            items={history}
            statusByAssetKey={historyAssetStatus}
            onClear={clearHistory}
            onPlay={(assetKey, result) => void openPlaybackLineDialog(assetKey, result)}
            onRecache={(entry) => void recacheHistoryEntry(entry)}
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
            cachedAssets={cachedAssets}
            creditPolicy={creditPolicy}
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
              cachedAssets={cachedAssets}
              creditPolicy={creditPolicy}
              favoriteAssetKeys={favoriteAssetKeys}
              historyItems={history}
              onLoadMore={() => void refreshBrowseAssets({ append: true, mode: "paged", limit: 100, view: "newGood" })}
              onRefresh={() => {
                void refreshCachedAssets();
                void refreshBrowseAssets({ mode: "paged", limit: 100, view: "newGood" });
              }}
              onToggleFavorite={toggleFavorite}
              onSelect={(selectedResult, variant) => void selectResult(selectedResult, variant)}
            />
          </div>
        )}
        nowPlaying={<NowPlayingPanel />}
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
            accountDetail={accountDetail}
            accountLabel={accountLabel}
            canChangePasscode={role === "member"}
            canRequestMovie={role === "member" || role === "admin"}
            noticeUnreadCount={noticeUnreadCount}
            showAdmin={showAdmin}
            theme={theme}
            onLock={lockCinema}
            onOpenAdmin={() => navigateToTab("admin")}
            onOpenCached={() => navigateToTab("cached")}
            onOpenFavorites={() => navigateToTab("favorites")}
            onOpenForum={() => navigateToTab("forum")}
            onOpenHelp={() => navigateToTab("help")}
            onOpenHistory={() => navigateToTab("history")}
            onOpenMovieRequest={openMovieRequestDialog}
            onOpenNotices={openNoticeInbox}
            onOpenNowPlaying={() => navigateToTab("nowPlaying")}
            onOpenProfile={() => setProfileOpen(true)}
            onOpenSpending={() => void openOwnCreditUsage()}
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
            preparingItems={trackedPreparingItems}
            onOpenPlayer={(assetKey, result) => void openPlaybackLineDialog(assetKey, result)}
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
            adminKeyInput={adminKeyInput}
            memberCredits={memberCredits}
            memberBulkCredits={memberBulkCredits}
            memberCreditEdits={memberCreditEdits}
            memberCodes={memberCodes}
            memberInvitations={memberInvitations}
            setAdminKeyInput={setAdminKeyInput}
            setMemberCredits={setMemberCredits}
            setMemberBulkCredits={setMemberBulkCredits}
            setMemberCreditEdit={setMemberCreditEdit}
            onUnlock={unlockAdmin}
            onGenerate={generateSignupInvitation}
            onCopy={(code) => void copyMemberCode(code)}
            onDelete={deleteMemberCode}
            onRefreshJobs={() => void refreshCacheJobs()}
            onRefreshCachedAssets={() => void refreshCachedAssets()}
            onRefreshLoginAudit={() => void refreshLoginAudit()}
            onRefreshMovieRequests={() => void refreshAdminMovieRequests()}
            onRefreshNotices={() => void refreshAdminNotices()}
            onCreateNotice={(input) => void createMemberNotice(input)}
            onRetryCacheJob={(jobId) => void retryAdminCacheJob(jobId)}
            onDeleteCacheJob={(jobId) => void deleteAdminCacheJob(jobId)}
            onDeleteCachedAsset={(assetKey) => void deleteAdminCachedAsset(assetKey)}
            onUpdateCredits={updateMemberCredits}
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
            onOpenPlayer={(assetKey, result) => void openPlaybackLineDialog(assetKey, result)}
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
