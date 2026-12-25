import { installPublicIdentities } from "./cinema/public-identities";
import type { PublicIdentity } from "@wwpdw/shared";
import type {
  AdminCacheJobsResponse,
  AdminLoginAuditResponse,
  AdjustMemberCreditsRequest,
  AdjustMemberCreditsResponse,
  AuthCheckResponse,
  CachedAssetsResponse,
  CacheAssetLookupResponse,
  ChangeMemberPasscodeRequest,
  ChangeMemberPasscodeResponse,
  CreateResetInvitationResponse,
  CreateMovieRequestRequest,
  CreateMovieRequestResponse,
  CreateForumReplyRequest,
  CreateForumReplyResponse,
  CreateForumThreadRequest,
  CreateForumThreadResponse,
  CreateMemberNoticeRequest,
  CreateMemberNoticeResponse,
  CreditPreviewRequest,
  CreditPreviewResponse,
  CreditPolicyResponse,
  DeleteCacheEntryResponse,
  DirectDownloadResponse,
  EnsureCacheResponse,
  ForumThreadResponse,
  ForumThreadsResponse,
  LibraryAssetResponse,
  MemberCodeListResponse,
  MemberCreditUsageResponse,
  MemberInvitationListResponse,
  MemberNoticeListResponse,
  MarkMemberNoticeReadResponse,
  MovieSummaryRequest,
  MovieSummaryResponse,
  NowPlayingResponse,
  MovieRequestsResponse,
  PlaybackAdmissionResponse,
  PlaybackLine,
  PlaybackResponse,
  PublicPersonDetail,
  PublicPersonListResponse,
  ResetMemberPasscodeRequest,
  ResetMemberPasscodeResponse,
  SearchResult,
  SearchResponse,
  SetMemberCreditsRequest,
  SetMemberCreditsResponse,
  UpdateMemberContentScopesRequest,
  UpdateMemberContentScopesResponse,
  UpdateMemberProfileRequest,
  UpdateMemberProfileResponse,
  UpdateMovieRequestStatusRequest,
  UpdateMovieRequestStatusResponse
} from "@wwpdw/shared";
import { apiRequestUrl, healthRequestUrl, normalizeApiBaseUrl } from "./api-routing";
import type { BrowseChannel } from "./cinema/types";
import type { BrowseViewId } from "./cinema/types";
import type { SiteStatistics } from "./cinema/site-statistics";
import { unwrapAuthenticatedSession, type AuthenticatedSessionEnvelope } from "./cinema/auth-session";
import { retryAfterCsrfRecovery } from "./csrf-recovery";

import { markServiceWakeWarm } from "./cinema/service-wake";

const apiBaseUrl = normalizeApiBaseUrl(import.meta.env.VITE_API_BASE_URL);

const backendWakeTimeoutMs = 20_000;
const backendWakeMaxAttempts = 4;
const backendWakeRetryDelayMs = 1_000;
let backendWakePromise: Promise<boolean> | undefined;

export class DeviceLimitError extends Error {
  constructor(readonly devices: Array<{ device: string; suffix: string; lastSeenAt: string; replaceDevice: string }>,
    readonly remaining: number) {
    super("最多同时登录 3 台设备");
  }
}

export class ApiError extends Error {
  constructor(
    message: string,
    readonly statusCode: number,
    readonly requestId: string,
    readonly retryAfterMs = 0,
    readonly sessionEnd?: string
  ) {
    super(message);
    this.name = "ApiError";
  }
}

let csrfToken = "";
let authGeneration = 0;
let authenticatedSubject: string | undefined;
let authRequestTail: Promise<void> = Promise.resolve();
type AuthSnapshot = { generation: number; subject?: string };

function authSnapshot(): AuthSnapshot {
  return { generation: authGeneration, subject: authenticatedSubject };
}

function sameAuthentication(snapshot: AuthSnapshot) {
  return snapshot.generation === authGeneration && snapshot.subject === authenticatedSubject;
}

function assertAuthentication(snapshot: AuthSnapshot) {
  if (sameAuthentication(snapshot)) return;
  throw authenticationChangedError();
}

function authenticationChangedError() {
  const error = new Error("登录状态已变化，请重试当前操作。");
  error.name = "AbortError";
  return error;
}

function assertAuthenticationGeneration(generation: number) {
  if (generation !== authGeneration) throw authenticationChangedError();
}

function authenticationSubject(auth: AuthCheckResponse) {
  return auth.role === "admin" ? "admin" : `member:${auth.member?.id ?? ""}`;
}

function serializeAuthentication<T>(action: () => Promise<T>) {
  const pending = authRequestTail.then(action);
  authRequestTail = pending.then(() => undefined, () => undefined);
  return pending;
}

function acceptAuthentication(auth: AuthCheckResponse, token: string | undefined, snapshot: AuthSnapshot) {
  assertAuthentication(snapshot);
  const subject = authenticationSubject(auth);
  // A different tab may have changed the shared session cookie.
  if (authenticatedSubject !== undefined && authenticatedSubject !== subject) {
    clearAccessKey();
    throw new ApiError("登录账号已在其他页面变更，请重新登录。", 401, "client-auth-context");
  }
  authenticatedSubject = subject;
  csrfToken = token ?? "";
}

function beginAuthenticationChange() {
  clearAccessKey();
  return authSnapshot();
}

export function getAccessKey() { return ""; }
export function setAccessKey(_value: string) { /* authentication is server-cookie-only */ }
export function clearAccessKey() {
  authGeneration += 1;
  authenticatedSubject = undefined;
  csrfToken = "";
}

export function transientFailure(error: unknown) {
  return error instanceof TypeError || (error instanceof Error && error.name === "TimeoutError") ||
    (error instanceof ApiError && (error.statusCode >= 500 || [408, 429].includes(error.statusCode)));
}

export function isUnauthorizedError(error: unknown) {
  return error instanceof ApiError && error.statusCode === 401;
}

export function errorMessage(error: unknown, fallback: string) {
  if (error instanceof ApiError) {
    return `${error.message} (request ${error.requestId})`;
  }

  return error instanceof Error ? error.message : fallback;
}

function apiUrl(path: string) {
  return apiRequestUrl(apiBaseUrl, path);
}

async function pollBackendReadiness(): Promise<boolean> {
  for (let attempt = 1; attempt <= backendWakeMaxAttempts; attempt++) {
    try {
      const response = await fetch(healthRequestUrl(apiBaseUrl), {
        cache: "no-store",
        signal: AbortSignal.timeout(backendWakeTimeoutMs)
      });
      if (response.status === 200) return true;
      if (response.status !== 408 && response.status < 500) return false;
    } catch {
      // Cold instances may outlast a single proxy request. Only this GET is retried.
    }
    if (attempt < backendWakeMaxAttempts) {
      await new Promise<void>(resolve => setTimeout(resolve, backendWakeRetryDelayMs));
    }
  }
  return false;
}

export async function wakeBackend() {
  backendWakePromise ??= pollBackendReadiness().finally(() => { backendWakePromise = undefined; });
  return backendWakePromise;
}

async function waitForAuthenticationBackend(authentication: AuthSnapshot) {
  const ready = await wakeBackend();
  assertAuthentication(authentication);
  if (!ready) throw new ApiError("服务暂时不可用，请稍后重试。", 503, "cold-start-readiness");
}

let volatileDevice: string | undefined;
function webDevice(id: string) {
  const model = navigator.userAgent.match(/Android [^;()]+; ([^;()]+?)(?: Build\/[^;()]*)?[;)]/)?.[1];
  return { "x-wwpdw-device": "web:" + id,
    ...(model && /^[A-Za-z0-9][A-Za-z0-9 .,()+_-]{0,47}$/.test(model) && model !== "K" ? { "x-wwpdw-model": model } : {}) };
}
function deviceHeaders(url: string): Record<string, string> {
  if (!/\/api\/auth\/(?:login|email-login|email-register|check)$/.test(url)) return {};
  const key = "wwp.installation.v1";
  try {
    const stored = localStorage.getItem(key);
    if (stored && /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(stored)) {
      return webDevice(stored);
    }
    volatileDevice ??= globalThis.crypto?.randomUUID?.();
    if (volatileDevice) localStorage.setItem(key, volatileDevice);
  } catch {
    volatileDevice ??= globalThis.crypto?.randomUUID?.();
  }
  return volatileDevice ? webDevice(volatileDevice) : {};
}

function createRequestId() {
  return globalThis.crypto?.randomUUID?.() ?? `req_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
}

async function request<T>(url: string, init?: RequestInit, options: { inAuthQueue?: boolean; recoverCsrf?: boolean; publicAuth?: boolean } = {}): Promise<T> {
  const authentication = authSnapshot();
  const method = init?.method ?? "GET";
  const unsafeRequest = !["GET", "HEAD"].includes(method);
  const performRequest = async (): Promise<T> => {
    assertAuthentication(authentication);
    if (unsafeRequest && authentication.subject === undefined && !options.publicAuth) {
      throw new ApiError("请重新登录后再操作。", 401, "client-auth-context");
    }
    const requestId = createRequestId();
    const response = await fetch(url, {
      ...init,
      signal: init?.signal ?? (url.includes("/api/auth/") || url.endsWith("/public-routes")
        ? AbortSignal.timeout(45_000) : undefined),
      credentials: "include",
      headers: {
        "Content-Type": "application/json",
        "x-request-id": requestId,
        ...deviceHeaders(url),
        ...(unsafeRequest && csrfToken ? { "x-wwpdw-csrf-token": csrfToken } : {}),
        ...init?.headers
      }
    });
    const responseRequestId = response.headers.get("x-request-id") ?? requestId;

    if (!response.ok) {
      const payload = await response.json().catch(() => ({}));
      if (response.status === 409 && payload.code === "DEVICE_LIMIT" && Array.isArray(payload.devices)) {
        assertAuthentication(authentication);
        throw new DeviceLimitError(payload.devices, payload.remaining);
      }
      const retryAfter = response.headers.get("Retry-After");
      const retryAfterMs = retryAfter
        ? (/^\d+(\.\d+)?$/.test(retryAfter) ? Number(retryAfter) * 1000 : Math.max(0, Date.parse(retryAfter) - Date.now()))
        : 0;
      throw new ApiError(
        payload.error ?? `Request failed with ${response.status}`,
        response.status,
        responseRequestId,
        Number.isFinite(retryAfterMs) ? retryAfterMs : 0,
        response.status === 401 ? response.headers.get("x-wwpdw-session-end") ?? undefined : undefined
      );
    }

    const payload = await response.json() as T;
    markServiceWakeWarm();
    return payload;
  };

  return retryAfterCsrfRecovery(
    performRequest,
    async () => {
      assertAuthentication(authentication);
      const auth = await (options.inAuthQueue ? readAccess(authentication, { syncIdentities: false }) : checkAccess());
      assertAuthentication(authentication);
      if (authenticationSubject(auth) !== authentication.subject) {
        // Never replay a previous account's body under the newly observed cookie.
        throw new Error("登录账号已变化，请重新执行当前操作。");
      }
    },
    (error) => unsafeRequest
      && options.recoverCsrf !== false
      && authentication.subject !== undefined
      && sameAuthentication(authentication)
      && error instanceof ApiError
      && error.statusCode === 403
      && error.message === "Cross-site request verification failed."
  );
}

function currentRouteNeedsPublicIdentities() {
  if (typeof window === "undefined") return false;
  return /^\/(?:works|people|watch)\//.test(window.location.pathname);
}

async function readAccess(authentication: AuthSnapshot, options: { syncIdentities?: boolean } = {}) {
  assertAuthentication(authentication);
  const identitiesTask = options.syncIdentities === false
    ? undefined
    : fetchPublicIdentities().catch((error) => ({ error }));
  const auth = await request<AuthCheckResponse & { csrfToken?: string }>(apiUrl("/api/auth/check"), undefined, { recoverCsrf: false });
  assertAuthentication(authentication);
  if (identitiesTask) {
    if (currentRouteNeedsPublicIdentities()) {
      const identities = await identitiesTask;
      assertAuthentication(authentication);
      if ("error" in identities) throw identities.error;
      installPublicIdentities(identities.entries, identities.peopleEnabled);
    } else {
      // The first restored session acquires its subject in acceptAuthentication below.
      // Bind this deferred result to that subject and the original login generation.
      const restored = { generation: authentication.generation, subject: authenticationSubject(auth) };
      void identitiesTask.then((identities) => {
        if (!sameAuthentication(restored) || "error" in identities) return;
        installPublicIdentities(identities.entries, identities.peopleEnabled);
      });
    }
  }
  acceptAuthentication(auth, auth.csrfToken, authentication);
  return auth;
}

export function checkAccess(options: { syncIdentities?: boolean } = {}) {
  const generation = authGeneration;
  return serializeAuthentication(() => {
    assertAuthenticationGeneration(generation);
    // An earlier queued restoration may discover the subject in this same
    // generation. Bind to it only after rejecting superseded auth intentions.
    return readAccess(authSnapshot(), options);
  });
}

export function login(passcode: string) {
  return authenticateCredentials("/api/auth/login", { passcode });
}

export function loginWithEmail(email: string, password: string, replaceDevice?: string) {
  return authenticateCredentials("/api/auth/email-login", { email, password, ...(replaceDevice ? { replaceDevice } : {}) });
}

export function registerWithEmail(email: string, password: string, name: string) {
  return authenticateCredentials("/api/auth/email-register", { email, password, name });
}

function authenticateCredentials(path: string, body: Record<string, string>) {
  const authentication = beginAuthenticationChange();
  return serializeAuthentication(async () => {
    assertAuthentication(authentication);
    await waitForAuthenticationBackend(authentication);
    const response = await request<AuthenticatedSessionEnvelope>(apiUrl(path), { method: "POST", body: JSON.stringify(body) }, { recoverCsrf: false, publicAuth: true });
    assertAuthentication(authentication);
    await loadPublicIdentities();
    acceptAuthentication(response.auth, response.csrfToken, authentication);
    return unwrapAuthenticatedSession(response);
  });
}

export function requestPasswordReset(email: string) {
  return request<{ ok: true }>(apiUrl("/api/auth/forgot-password"), {
    method: "POST", body: JSON.stringify({ email })
  }, { recoverCsrf: false, publicAuth: true });
}

export function resetPassword(token: string, password: string) {
  return request<{ ok: true }>(apiUrl("/api/auth/reset-password"), {
    method: "POST", body: JSON.stringify({ token, password })
  }, { recoverCsrf: false, publicAuth: true });
}

export function getVipDashboard() {
  return request<import("@wwpdw/shared").VipDashboard>(apiUrl("/api/admin/vip"));
}

export function manageVip(command: import("@wwpdw/shared").VipCommand) {
  return request<{ ok: true }>(apiUrl("/api/admin/vip"), { method: "POST", body: JSON.stringify(command) });
}

export function getVipHistory(id?: string) {
  return request<import("@wwpdw/shared").VipChange[]>(apiUrl("/api/member/vip-history" + (id ? "?id=" + encodeURIComponent(id) : "")));
}

export function issueVipCode(order: { types: import("@wwpdw/shared").VipType[]; durationDays: number; count: number } | { requestCode: string }) {
  return request<{ daysByType?: import("@wwpdw/shared").VipDays; code: string; codes: string[]; types: import("@wwpdw/shared").VipType[]; durationDays: number }>(apiUrl("/api/admin/vip-codes"), {
    method: "POST", body: JSON.stringify(order)
  });
}

export async function redeemVipCode(code: string) {
  const authentication = authSnapshot();
  const auth = await request<AuthCheckResponse>(apiUrl("/api/member/redeem-vip"), {
    method: "POST", body: JSON.stringify({ code })
  });
  assertAuthentication(authentication);
  await loadPublicIdentities();
  assertAuthentication(authentication);
  return auth;
}

export function logout() {
  // Invalidate pending business actions immediately, while retaining the CSRF
  // token needed to revoke this browser's current session.
  authGeneration += 1;
  const generation = authGeneration;
  return serializeAuthentication(async () => {
    assertAuthenticationGeneration(generation);
    try {
      // An invalidated login response can still have installed its Cookie.
      // Resolve that session inside the queue before trying to revoke it.
      if (authenticatedSubject === undefined) {
        try {
          await readAccess(authSnapshot(), { syncIdentities: false });
        } catch (error) {
          if (!isUnauthorizedError(error)) throw error;
          assertAuthenticationGeneration(generation);
          return { ok: true };
        }
      }
      assertAuthenticationGeneration(generation);
      const response = await request<{ ok: true }>(apiUrl("/api/auth/logout"), { method: "POST" }, { inAuthQueue: true });
      assertAuthenticationGeneration(generation);
      return response;
    } finally {
      if (generation === authGeneration) clearAccessKey();
    }
  });
}

export interface LoginDevice {
  id: string;
  device: string;
  legacy: boolean;
  account: string;
  memberId?: string;
  current: boolean;
  activeCount: number;
  lastSeenAt: string;
  logins: Array<{
    createdAt: string;
    provider?: "password" | "passcode" | "oauth";
    status: "active" | "revoked" | "expired";
    revokedAt?: string;
  }>;
}

export function listDevices(admin: boolean, signal?: AbortSignal) {
  return request<{ devices: LoginDevice[] }>(apiUrl(admin ? "/api/admin/devices" : "/api/auth/devices"), { signal });
}
export function revokeDevice(id: string, admin: boolean) {
  const authentication = authSnapshot();
  return serializeAuthentication(async () => {
    assertAuthentication(authentication);
    const path = admin ? "/api/admin/devices/" : "/api/auth/devices/";
    const response = await request<{ self: boolean }>(apiUrl(path + encodeURIComponent(id)), { method: "DELETE" }, { inAuthQueue: true });
    assertAuthentication(authentication);
    return response;
  });
}

export function changeMemberPasscode(input: ChangeMemberPasscodeRequest) {
  const authentication = authSnapshot();
  return request<ChangeMemberPasscodeResponse>(apiUrl("/api/auth/passcode"), {
    method: "POST",
    body: JSON.stringify(input)
  }).then((response) => {
    assertAuthentication(authentication);
    csrfToken = (response as ChangeMemberPasscodeResponse & { csrfToken?: string }).csrfToken ?? csrfToken;
    return response;
  });
}

export function updateMemberProfile(input: UpdateMemberProfileRequest, signal?: AbortSignal) {
  const authentication = authSnapshot();
  return request<UpdateMemberProfileResponse>(apiUrl("/api/member/profile"), {
    method: "POST",
    signal,
    body: JSON.stringify(input)
  }).then((response) => {
    assertAuthentication(authentication);
    csrfToken = (response as UpdateMemberProfileResponse & { csrfToken?: string }).csrfToken ?? csrfToken;
    return response;
  });
}

export function resetMemberPasscode(input: ResetMemberPasscodeRequest) {
  const authentication = beginAuthenticationChange();
  return serializeAuthentication(async () => {
    assertAuthentication(authentication);
    await waitForAuthenticationBackend(authentication);
    const response = await request<ResetMemberPasscodeResponse & AuthenticatedSessionEnvelope>(apiUrl("/api/auth/reset-passcode"), {
      method: "POST",
      body: JSON.stringify(input)
    }, { recoverCsrf: false, publicAuth: true });
    assertAuthentication(authentication);
    await loadPublicIdentities();
    acceptAuthentication(response.auth, response.csrfToken, authentication);
    return response;
  });
}

export function listOwnCreditUsage(limit = 50, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<MemberCreditUsageResponse>(apiUrl(`/api/member/credit-usage?${params.toString()}`), { signal });
}

export function createMovieRequest(input: CreateMovieRequestRequest) {
  return request<CreateMovieRequestResponse>(apiUrl("/api/member/movie-requests"), {
    method: "POST",
    body: JSON.stringify(input)
  });
}

export function listOwnMovieRequests(limit = 50, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<MovieRequestsResponse>(apiUrl(`/api/member/movie-requests?${params.toString()}`), { signal });
}

export function listOwnNotices(limit = 50, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<MemberNoticeListResponse>(apiUrl(`/api/member/notices?${params.toString()}`), { signal });
}

export function markOwnNoticeRead(id: string) {
  return request<MarkMemberNoticeReadResponse>(
    apiUrl(`/api/member/notices/${encodeURIComponent(id)}/read`),
    {
      method: "POST"
    }
  );
}

export function listForumThreads(limit = 50) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<ForumThreadsResponse>(apiUrl(`/api/forum/threads?${params.toString()}`));
}

export function createForumThread(input: CreateForumThreadRequest) {
  return request<CreateForumThreadResponse>(apiUrl("/api/forum/threads"), {
    method: "POST",
    body: JSON.stringify(input)
  });
}

export function getForumThread(id: string) {
  return request<ForumThreadResponse>(apiUrl(`/api/forum/threads/${encodeURIComponent(id)}`));
}

export function createForumReply(id: string, input: CreateForumReplyRequest) {
  return request<CreateForumReplyResponse>(
    apiUrl(`/api/forum/threads/${encodeURIComponent(id)}/replies`),
    {
      method: "POST",
      body: JSON.stringify(input)
    }
  );
}

export function searchAssets(
  query: string,
  line?: PlaybackLine,
  signal?: AbortSignal,
  options: { includeExtras?: boolean; section?: "library" | "extras" | "all" } = {}
) {
  const params = new URLSearchParams({ q: query });
  if (line) params.set("line", line);
  if (options.includeExtras) params.set("includeExtras", "true");
  if (options.section) params.set("section", options.section);
  return request<SearchResponse>(apiUrl(`/api/search?${params.toString()}`), { signal });
}

export function browseAssets(
  limit = 60,
  offset = 0,
  options: { mode?: "paged" | "random"; channel?: BrowseChannel | "extras"; view?: BrowseViewId; line?: PlaybackLine; personId?: string; seed?: string; revision?: string; signal?: AbortSignal } = {}
) {
  const params = new URLSearchParams({ limit: String(limit), offset: String(offset) });
  if (options.mode) {
    params.set("mode", options.mode);
  }
  if (options.channel && options.channel !== "recommended") {
    params.set("channel", options.channel);
  }
  if (options.view) {
    params.set("view", options.view);
  }
  if (options.line) {
    params.set("line", options.line);
  }
  if (options.personId) {
    params.set("person", options.personId);
  }
  if (options.seed) params.set("seed", options.seed);
  if (options.revision) {
    params.set("revision", options.revision);
  }
  return request<SearchResponse>(apiUrl(`/api/browse-assets?${params.toString()}`), { signal: options.signal });
}

export function getSiteStatistics(refresh = false) {
  return request<SiteStatistics>(apiUrl(refresh ? "/api/site-statistics?refresh=true" : "/api/site-statistics"));
}

export function searchPeople(query: string, limit = 20, offset = 0, signal?: AbortSignal) {
  const params = new URLSearchParams({ q: query, limit: String(limit), offset: String(offset) });
  return request<PublicPersonListResponse>(apiUrl(`/api/people?${params.toString()}`), { signal });
}

export function getPerson(personId: string, signal?: AbortSignal) {
  return request<PublicPersonDetail>(apiUrl(`/api/people/${encodeURIComponent(personId)}`), { signal });
}

export function getNowPlaying(options: { refresh?: boolean } = {}) {
  const params = new URLSearchParams();
  if (options.refresh) {
    params.set("refresh", "true");
  }
  const query = params.toString();
  return request<NowPlayingResponse>(apiUrl(`/api/now-playing${query ? `?${query}` : ""}`));
}

export function summarizeMovie(input: MovieSummaryRequest) {
  return request<MovieSummaryResponse>(apiUrl("/api/movie-summary"), {
    method: "POST",
    body: JSON.stringify(input)
  });
}

export function previewCredit(input: CreditPreviewRequest) {
  return request<CreditPreviewResponse>(apiUrl("/api/credit-preview"), {
    method: "POST",
    body: JSON.stringify(input)
  });
}

export function getCreditPolicy() {
  return request<CreditPolicyResponse>(apiUrl("/api/credit-policy"));
}

export function ensureCache(result: SearchResult, line?: PlaybackLine) {
  return request<EnsureCacheResponse>(apiUrl("/api/cache"), {
    method: "POST",
    body: JSON.stringify({
      assetKey: result.assetKey,
      result,
      line
    })
  });
}

export function getDirectDownload(target: SearchResult | { assetKey: string; result?: SearchResult }) {
  const result = "sourceUrl" in target ? target : target.result;
  return request<DirectDownloadResponse>(apiUrl("/api/direct-download"), {
    method: "POST",
    body: JSON.stringify({
      assetKey: target.assetKey,
      ...(result ? { result } : {})
    })
  });
}

export function getCacheStatus(jobId: string) {
  return request<EnsureCacheResponse>(apiUrl(`/api/cache/${encodeURIComponent(jobId)}`));
}

export function requestPlaybackAdmission(assetKey: string, ticketId?: string, line?: PlaybackLine) {
  const params = new URLSearchParams();
  if (ticketId) params.set("ticket", ticketId);
  if (line) params.set("line", line);
  const suffix = params.size > 0 ? `?${params.toString()}` : "";
  return request<PlaybackAdmissionResponse>(
    apiUrl(`/api/playback-admission/${encodeURIComponent(assetKey)}${suffix}`)
  );
}

export function releasePlaybackAdmission(ticketId: string) {
  return request<{ ok: true }>(
    apiUrl(`/api/playback-admission-ticket/${encodeURIComponent(ticketId)}`),
    { method: "DELETE", keepalive: true }
  );
}

export function getPlayback(assetKey: string, admissionTicketId?: string, line?: PlaybackLine) {
  const params = new URLSearchParams();
  if (admissionTicketId) params.set("admission", admissionTicketId);
  if (line) params.set("line", line);
  const suffix = params.size > 0 ? `?${params.toString()}` : "";
  return request<PlaybackResponse>(apiUrl(`/api/playback/${encodeURIComponent(assetKey)}${suffix}`), { method: "POST" });
}

export interface PlaybackClientDiagnostic {
  assetKey: string;
  event: string;
  readyState: number;
  networkState: number;
  currentTime?: number;
  duration?: number;
  bufferedEnd?: number;
  errorCode?: number;
}

export function reportPlaybackDiagnostic(diagnostic: PlaybackClientDiagnostic) {
  return request<{ ok: true }>(apiUrl("/api/playback-diagnostic"), {
    method: "POST",
    body: JSON.stringify(diagnostic)
  });
}

export function getCacheAsset(assetKey: string, line?: PlaybackLine) {
  const params = new URLSearchParams();
  if (line) params.set("line", line);
  const suffix = params.size > 0 ? `?${params.toString()}` : "";
  return request<CacheAssetLookupResponse>(apiUrl(`/api/assets/${encodeURIComponent(assetKey)}${suffix}`));
}

export function getLibraryAsset(assetKey: string) {
  return request<LibraryAssetResponse>(apiUrl(`/api/library-assets/${encodeURIComponent(assetKey)}`));
}

export function listCachedAssets(limit = 100, line?: PlaybackLine, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  if (line) params.set("line", line);
  return request<CachedAssetsResponse>(apiUrl(`/api/cached-assets?${params.toString()}`), { signal });
}

export function listMemberCodes(signal?: AbortSignal) {
  return request<MemberCodeListResponse>(apiUrl("/api/admin/member-codes"), { signal });
}

export function listMemberInvitations(signal?: AbortSignal) {
  return request<MemberInvitationListResponse>(apiUrl("/api/admin/member-invitations"), { signal });
}

export function listAdminNotices(limit = 100, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<MemberNoticeListResponse>(apiUrl(`/api/admin/notices?${params.toString()}`), { signal });
}

export function createAdminNotice(input: CreateMemberNoticeRequest) {
  return request<CreateMemberNoticeResponse>(apiUrl("/api/admin/notices"), {
    method: "POST",
    body: JSON.stringify(input)
  });
}

export function createResetInvitation(id: string) {
  return request<CreateResetInvitationResponse>(
    apiUrl(`/api/admin/member-codes/${encodeURIComponent(id)}/reset-invitation`),
    {
      method: "POST"
    }
  );
}

export function revokeMemberAccessCode(id: string) {
  return request<{ code: MemberCodeListResponse["codes"][number] }>(
    apiUrl(`/api/admin/member-codes/${encodeURIComponent(id)}/revoke`),
    {
      method: "POST"
    }
  );
}

export function deleteMemberAccessCode(id: string) {
  return request<{ ok: true }>(
    apiUrl(`/api/admin/member-codes/${encodeURIComponent(id)}/delete`),
    {
      method: "POST"
    }
  );
}

export function setMemberCredits(id: string, input: SetMemberCreditsRequest) {
  return request<SetMemberCreditsResponse>(
    apiUrl(`/api/admin/member-codes/${encodeURIComponent(id)}/credits`),
    {
      method: "POST",
      body: JSON.stringify(input)
    }
  );
}

export function setMemberContentScopes(id: string, input: UpdateMemberContentScopesRequest) {
  return request<UpdateMemberContentScopesResponse>(
    apiUrl(`/api/admin/member-codes/${encodeURIComponent(id)}/scopes`),
    {
      method: "POST",
      body: JSON.stringify(input)
    }
  );
}

export function adjustMemberCredits(input: AdjustMemberCreditsRequest) {
  return request<AdjustMemberCreditsResponse>(
    apiUrl("/api/admin/member-codes/credits/adjust"),
    {
      method: "POST",
      body: JSON.stringify(input)
    }
  );
}

export function listMemberCreditUsage(id: string, limit = 50, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<MemberCreditUsageResponse>(
    apiUrl(`/api/admin/member-codes/${encodeURIComponent(id)}/credit-usage?${params.toString()}`), { signal }
  );
}

export function listCacheJobs(limit = 20, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<AdminCacheJobsResponse>(apiUrl(`/api/admin/cache-jobs?${params.toString()}`), { signal });
}

export function listLoginAudit(limit = 50, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<AdminLoginAuditResponse>(apiUrl(`/api/admin/login-audit?${params.toString()}`), { signal });
}

export interface AdminOssPlaybackPocStatus {
  enabled: boolean;
  expiresMinutes: number;
  mediaUrl?: string;
  objectKey?: string;
  reason?: string;
}

export function getAdminOssPlaybackPocStatus() {
  return request<AdminOssPlaybackPocStatus>(apiUrl("/api/admin/oss-playback-poc"));
}

export type AdminOssPreparationStatus =
  | "queued"
  | "running"
  | "ready"
  | "failed"
  | "cancelling"
  | "cancelled";

export interface AdminOssPreparationJob {
  id: string;
  assetKey: string;
  title: string;
  objectKey: string;
  taskId: string;
  status: AdminOssPreparationStatus;
  progress: number;
  progressDeterminate?: boolean;
  message: string;
  expectedBytes?: number;
  transferredBytes?: number;
  partCount?: number;
  lastProgressAt?: string;
  contentLength?: number;
  contentType?: string;
  error?: string;
  createdAt: string;
  updatedAt: string;
  completedAt?: string;
}

export function listAdminOssPreparations(limit = 20) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<{
    enabled: boolean;
    concurrency: number;
    jobs: AdminOssPreparationJob[];
  }>(apiUrl(`/api/admin/oss-preparations?${params.toString()}`));
}

export function createAdminOssPreparation(assetKey: string) {
  return request<{ job: AdminOssPreparationJob }>(apiUrl("/api/admin/oss-preparations"), {
    method: "POST",
    body: JSON.stringify({ assetKey })
  });
}

export function cancelAdminOssPreparation(id: string) {
  return request<{ job: AdminOssPreparationJob }>(
    apiUrl(`/api/admin/oss-preparations/${encodeURIComponent(id)}/cancel`),
    { method: "POST" }
  );
}

export function deleteAdminOssPreparation(id: string) {
  return request<{ ok: true }>(
    apiUrl(`/api/admin/oss-preparations/${encodeURIComponent(id)}`),
    { method: "DELETE" }
  );
}

export function listMovieRequests(limit = 100, signal?: AbortSignal) {
  const params = new URLSearchParams({ limit: String(limit) });
  return request<MovieRequestsResponse>(apiUrl(`/api/admin/movie-requests?${params.toString()}`), { signal });
}

export function updateMovieRequestStatus(id: string, input: UpdateMovieRequestStatusRequest) {
  return request<UpdateMovieRequestStatusResponse>(
    apiUrl(`/api/admin/movie-requests/${encodeURIComponent(id)}/status`),
    {
      method: "POST",
      body: JSON.stringify(input)
    }
  );
}

export function retryCacheJob(jobId: string) {
  return request<EnsureCacheResponse>(
    apiUrl(`/api/admin/cache-jobs/${encodeURIComponent(jobId)}/retry`),
    {
      method: "POST"
    }
  );
}

export function deleteCacheJob(jobId: string) {
  return request<DeleteCacheEntryResponse>(
    apiUrl(`/api/admin/cache-jobs/${encodeURIComponent(jobId)}/delete`),
    {
      method: "POST"
    }
  );
}

export function deleteCachedAsset(assetKey: string) {
  return request<DeleteCacheEntryResponse>(
    apiUrl(`/api/admin/assets/${encodeURIComponent(assetKey)}/delete`),
    {
      method: "POST"
    }
  );
}

export function getMemberCollection() {
  return request<import("@wwpdw/shared").CollectionResponse>(apiUrl("/api/member/collection"));
}
export function previewMemberCollection(data: unknown, strategy: import("@wwpdw/shared").ImportStrategy) {
  return request<import("@wwpdw/shared").CollectionPreview>(apiUrl("/api/member/collection/preview"), { method: "POST", body: JSON.stringify({ data, strategy }) });
}
export function commitMemberCollection(id: string, confirmReplace: boolean) {
  return request<import("@wwpdw/shared").CollectionResponse>(apiUrl("/api/member/collection/commit"), { method: "POST", body: JSON.stringify({ id, confirmReplace }) });
}
export function undoMemberCollection(id: string, revision: string) {
  return request<import("@wwpdw/shared").CollectionResponse>(apiUrl("/api/member/collection/undo"), { method: "POST", body: JSON.stringify({ id, revision }) });
}
export function markMemberCollection(assetKey: string, mark: string, active: boolean, revision: string) {
  return request<import("@wwpdw/shared").CollectionResponse>(apiUrl("/api/member/collection/mark"), { method: "POST", body: JSON.stringify({ assetKey, mark, active, revision }) });
}

async function fetchPublicIdentities(): Promise<{ entries: PublicIdentity[]; peopleEnabled?: boolean }> {
  try {
    return await request<{ entries: PublicIdentity[]; peopleEnabled?: boolean }>(apiUrl("/api/public-routes"));
  } catch (error) {
    // Older API revisions do not expose public routes; they are optional for authentication.
    if (!(error instanceof ApiError && error.statusCode === 404)) throw error;
    return { entries: [] };
  }
}

export async function loadPublicIdentities() {
  const response = await fetchPublicIdentities();
  installPublicIdentities(response.entries, response.peopleEnabled);
}
