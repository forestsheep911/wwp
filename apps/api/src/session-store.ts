import { createHash, randomBytes, randomUUID, timingSafeEqual } from "node:crypto";
import { mkdir, open, readFile, rename, rm, writeFile } from "node:fs/promises";
import path from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { TableClient } from "@azure/data-tables";
import { DefaultAzureCredential } from "@azure/identity";

export type SessionSubject =
  | { role: "admin"; authProvider?: "passcode" | "oauth" | "password"; passwordVersion?: string; mfaVerifiedAt?: string }
  | { role: "member"; memberId: string; memberName: string; authProvider?: "passcode" | "oauth" | "password"; passwordVersion?: string; mfaVerifiedAt?: string };

export interface SessionRecord {
  id: string;
  secretHash: string;
  csrfToken: string;
  subject: SessionSubject;
  subjectGeneration?: number;
  createdAt: string;
  lastSeenAt: string;
  idleExpiresAt: string;
  absoluteExpiresAt: string;
  revokedAt?: string;
  revokedReason?: string;
  device?: string;
  ipAddress?: string;
  userAgent?: string;
}

export interface IssuedSession {
  id: string;
  secret: string;
  cookieValue: string;
  csrfToken: string;
  record: SessionRecord;
}

export interface AuthenticatedSession {
  id: string;
  subject: SessionSubject;
  csrfToken: string;
  idleExpiresAt: string;
  absoluteExpiresAt: string;
  renewed: boolean;
}

interface SubjectGeneration {
  generation: number;
  preservedSessionId?: string;
  updatedAt?: string;
  reason?: string;
}
export interface SessionIssuanceTicket { subject: string; generation: number }
export class SessionGenerationChangedError extends Error {
  constructor() { super("登录状态已变化，请重新登录。"); this.name = "SessionGenerationChangedError"; }
}
interface SessionState { sessions: Record<string, SessionRecord>; subjects?: Record<string, SubjectGeneration> }
interface SessionMutation<T> { record?: SessionRecord; value: T }
interface LocalStateMutation<T> { write?: boolean; value: T }
interface SessionStoreOptions {
  backend?: "local" | "azure";
  localDataDir?: string;
  accountName?: string;
  tableName?: string;
  now?: () => Date;
  idleTtlMs?: number;
  absoluteTtlMs?: number;
  renewalThresholdMs?: number;
  tableClient?: TableClient;
}

const sessionPartitionKey = "session";
const subjectPartitionKey = "session-subject";
const defaultIdleTtlMs = 30 * 24 * 60 * 60 * 1000;
const defaultAbsoluteTtlMs = 90 * 24 * 60 * 60 * 1000;
const defaultRenewalThresholdMs = 24 * 60 * 60 * 1000;
const localRenameRetryDelaysMs = [10, 25, 50, 100, 250];
const maximumSessionWriteAttempts = 8;
const localLockWaitMs = 5_000;
const sessionTouchIntervalMs = 60_000;

function positiveDuration(value: string | undefined, fallback: number) {
  const parsed = Number(value);
  return Number.isFinite(parsed) && parsed > 0 ? Math.floor(parsed) * 1000 : fallback;
}

function sha256(value: string) { return createHash("sha256").update(value, "utf8").digest("hex"); }
function rawSecret() { return randomBytes(32).toString("base64url"); }
function validSessionId(id: string) { return /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id); }
function subjectKey(subject: SessionSubject) { return subject.role === "admin" ? "admin" : `member:${subject.memberId}`; }
function checkedGeneration(value: number | undefined) {
  if (value === undefined) return 0;
  if (!Number.isSafeInteger(value) || value < 0) throw new Error("Invalid session subject generation.");
  return value;
}
function generationMatches(record: SessionRecord, subject: SubjectGeneration) {
  const generation = checkedGeneration(record.subjectGeneration);
  const current = checkedGeneration(subject.generation);
  return generation === current || (record.id === subject.preservedSessionId && generation < current);
}
function safeEqual(left: string, right: string) {
  const a = Buffer.from(left); const b = Buffer.from(right);
  return a.length === b.length && timingSafeEqual(a, b);
}

export class SessionStore {
  private readonly now: () => Date;
  private readonly idleTtlMs: number;
  private readonly absoluteTtlMs: number;
  private readonly renewalThresholdMs: number;
  private readonly backend: "local" | "azure";
  private readonly statePath: string;
  private readonly table?: TableClient;
  private localMutationTail: Promise<void> = Promise.resolve();

  constructor(options: SessionStoreOptions = {}) {
    this.now = options.now ?? (() => new Date());
    this.idleTtlMs = options.idleTtlMs ?? positiveDuration(process.env.WWPDW_SESSION_IDLE_SECONDS, defaultIdleTtlMs);
    this.absoluteTtlMs = options.absoluteTtlMs ?? positiveDuration(process.env.WWPDW_SESSION_ABSOLUTE_SECONDS, defaultAbsoluteTtlMs);
    this.renewalThresholdMs = options.renewalThresholdMs ?? positiveDuration(process.env.WWPDW_SESSION_RENEWAL_SECONDS, defaultRenewalThresholdMs);
    const configuredBackend =
      process.env.WWPDW_SESSION_BACKEND ??
      process.env.WWPDW_AUTH_BACKEND ??
      process.env.CACHE_BACKEND;
    this.backend = options.backend ?? (configuredBackend === "azure" ? "azure" : "local");
    this.statePath = path.join(options.localDataDir ?? process.env.WWPDW_LOCAL_DATA_DIR ?? ".local-data", "session-state.json");
    if (this.backend === "azure") {
      const account = options.accountName ?? process.env.AZURE_STORAGE_ACCOUNT_NAME ?? "stwwcachee9219db7";
      const table = options.tableName ?? process.env.AZURE_STORAGE_MEMBER_TABLE ?? "membercodes";
      this.table = options.tableClient ?? new TableClient(`https://${account}.table.core.windows.net`, table, new DefaultAzureCredential());
    }
  }

  async captureSubjectGeneration(subject: SessionSubject): Promise<SessionIssuanceTicket> {
    const current = await this.readSubject(subject);
    return { subject: subjectKey(subject), generation: current.generation };
  }

  async create(subject: SessionSubject, metadata: Pick<SessionRecord, "device" | "ipAddress" | "userAgent"> = {}, ticket?: SessionIssuanceTicket): Promise<IssuedSession> {
    const expected = ticket ?? await this.captureSubjectGeneration(subject);
    if (expected.subject !== subjectKey(subject)) throw new SessionGenerationChangedError();
    checkedGeneration(expected.generation);
    const now = this.now();
    const secret = rawSecret();
    const record: SessionRecord = {
      id: randomUUID(), secretHash: sha256(secret), csrfToken: rawSecret(), subject, subjectGeneration: expected.generation,
      createdAt: now.toISOString(), lastSeenAt: now.toISOString(),
      idleExpiresAt: new Date(now.getTime() + this.idleTtlMs).toISOString(),
      absoluteExpiresAt: new Date(now.getTime() + this.absoluteTtlMs).toISOString(), ...metadata
    };
    if (this.table) {
      if ((await this.readSubject(subject)).generation !== expected.generation) throw new SessionGenerationChangedError();
      await this.table.createEntity(this.entity(record));
      // The subject and session occupy separate rows. A concurrent revocation
      // can land between these writes; authentication also checks this fence.
      if ((await this.readSubject(subject)).generation !== expected.generation) {
        await this.revoke(record.id, "subject_changed_during_issuance");
        throw new SessionGenerationChangedError();
      }
    } else await this.mutateLocalState((state) => {
      if (checkedGeneration(state.subjects?.[subjectKey(subject)]?.generation) !== expected.generation) throw new SessionGenerationChangedError();
      if (state.sessions[record.id]) throw new Error("Session identifier already exists.");
      state.sessions[record.id] = record;
      return { write: true, value: undefined };
    });
    return { id: record.id, secret, cookieValue: `${record.id}.${secret}`, csrfToken: record.csrfToken, record };
  }

  async authenticate(cookieValue: string | undefined): Promise<AuthenticatedSession | undefined> {
    const [id, secret, ...extra] = (cookieValue ?? "").split(".");
    if (!id || !secret || extra.length || !validSessionId(id) || !/^[A-Za-z0-9_-]{43}$/.test(secret)) return undefined;
    return this.mutate<AuthenticatedSession | undefined>(id, async (record) => {
      const now = this.now();
      if (!record || record.revokedAt || new Date(record.idleExpiresAt) <= now || new Date(record.absoluteExpiresAt) <= now || !safeEqual(record.secretHash, sha256(secret))) return { value: undefined };
      if (!generationMatches(record, await this.readSubject(record.subject))) return { value: undefined };
      const remaining = new Date(record.idleExpiresAt).getTime() - now.getTime();
      const absolute = new Date(record.absoluteExpiresAt).getTime();
      const nextIdle = Math.min(absolute, now.getTime() + this.idleTtlMs);
      const renewed = remaining <= this.renewalThresholdMs;
      const updated = { ...record, lastSeenAt: now.toISOString(), idleExpiresAt: renewed ? new Date(nextIdle).toISOString() : record.idleExpiresAt };
      return {
        // Every request still reads revocation and expiry. Persisting last-seen
        // at most once a minute avoids a burst of reads contending on one ETag.
        record: renewed || now.getTime() - new Date(record.lastSeenAt).getTime() >= sessionTouchIntervalMs ? updated : undefined,
        value: { id: updated.id, subject: updated.subject, csrfToken: updated.csrfToken, idleExpiresAt: updated.idleExpiresAt, absoluteExpiresAt: updated.absoluteExpiresAt, renewed }
      };
    });
  }

  async listForSubject(subject: SessionSubject) {
    const [records, current] = await Promise.all([this.list(), this.readSubject(subject)]);
    return records.filter((record) => subjectKey(record.subject) === subjectKey(subject) && !record.revokedAt && generationMatches(record, current))
      .sort((a, b) => b.lastSeenAt.localeCompare(a.lastSeenAt));
  }
  async listActive() {
    const generations = new Map<string, Promise<SubjectGeneration>>();
    const records = await this.list();
    const active = await Promise.all(records.map(async (record) => {
      if (record.revokedAt) return undefined;
      const key = subjectKey(record.subject);
      let generation = generations.get(key);
      if (!generation) { generation = this.readSubject(record.subject); generations.set(key, generation); }
      return generationMatches(record, await generation) ? record : undefined;
    }));
    return active.filter((record): record is SessionRecord => Boolean(record)).sort((a, b) => b.lastSeenAt.localeCompare(a.lastSeenAt));
  }
  async revoke(id: string, reason = "logout") {
    if (!validSessionId(id)) return false;
    return this.mutate(id, (record) => {
      if (!record) return { value: false };
      if (record.revokedAt) return { value: true };
      return { record: { ...record, revokedAt: this.now().toISOString(), revokedReason: reason }, value: true };
    });
  }
  async revokeSubject(subject: SessionSubject, exceptId?: string, reason = "subject_revoked"): Promise<SessionIssuanceTicket> {
    // Fence issuance first, including sessions not present in a listing snapshot.
    const ticket = await this.advanceSubject(subject, exceptId, reason);
    for (const record of await this.list()) {
      if (!record.revokedAt && subjectKey(record.subject) === subjectKey(subject) && record.id !== exceptId && checkedGeneration(record.subjectGeneration) < ticket.generation) {
        await this.revoke(record.id, reason);
      }
    }
    return ticket;
  }

  private async readLocal(): Promise<SessionState> { try { return JSON.parse(await readFile(this.statePath, "utf8")) as SessionState; } catch (e) { if ((e as NodeJS.ErrnoException).code === "ENOENT") return { sessions: {} }; throw e; } }
  private async replaceLocalFile(temp: string) {
    for (let attempt = 0; ; attempt += 1) {
      try {
        await rename(temp, this.statePath);
        return;
      } catch (error) {
        const code = (error as NodeJS.ErrnoException).code;
        const retryDelay = localRenameRetryDelaysMs[attempt];
        if (!retryDelay || !["EACCES", "EBUSY", "EPERM"].includes(code ?? "")) throw error;
        await delay(retryDelay);
      }
    }
  }
  private async writeLocal(state: SessionState) {
    await mkdir(path.dirname(this.statePath), { recursive: true });
    const temp = `${this.statePath}.${randomUUID()}.tmp`;
    try {
      await writeFile(temp, `${JSON.stringify(state, null, 2)}\n`, "utf8");
      await this.replaceLocalFile(temp);
    } finally {
      await rm(temp, { force: true }).catch(() => undefined);
    }
  }
  private async acquireLocalLock() {
    await mkdir(path.dirname(this.statePath), { recursive: true });
    const startedAt = Date.now();
    for (;;) {
      try {
        return await open(`${this.statePath}.lock`, "wx", 0o600);
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
        // Do not steal an unknown lock: a different process can still own it.
        // Forced termination may require operator recovery after all writers stop.
        if (Date.now() - startedAt >= localLockWaitMs) throw new Error("Session storage is locked by another operation.");
        await delay(10);
      }
    }
  }
  private async mutateLocalState<T>(change: (state: SessionState) => LocalStateMutation<T> | Promise<LocalStateMutation<T>>): Promise<T> {
    const mutation = this.localMutationTail.then(async () => {
      const lock = await this.acquireLocalLock();
      try {
        const state = await this.readLocal();
        const result = await change(state);
        if (result.write) await this.writeLocal(state);
        return result.value;
      } finally {
        try { await lock.close(); }
        finally { await rm(`${this.statePath}.lock`, { force: true }); }
      }
    });
    this.localMutationTail = mutation.then(() => undefined, () => undefined);
    return mutation;
  }
  private mutateLocal<T>(id: string, change: (record: SessionRecord | undefined) => SessionMutation<T> | Promise<SessionMutation<T>>) {
    return this.mutateLocalState(async (state) => {
      const result = await change(state.sessions[id]);
      if (result.record) state.sessions[id] = result.record;
      return { write: Boolean(result.record), value: result.value };
    });
  }
  private async readSubject(subject: SessionSubject): Promise<SubjectGeneration> {
    if (!this.table) {
      const current = (await this.readLocal()).subjects?.[subjectKey(subject)] ?? { generation: 0 };
      checkedGeneration(current.generation);
      return current;
    }
    try {
      const entity = await this.table.getEntity<Record<string, unknown>>(subjectPartitionKey, sha256(subjectKey(subject)));
      const current = JSON.parse(String(entity.payload)) as SubjectGeneration;
      checkedGeneration(current.generation);
      return current;
    } catch (error) {
      if ((error as { statusCode?: number }).statusCode === 404) return { generation: 0 };
      throw error;
    }
  }
  private preservable(record: SessionRecord | undefined, subject: SessionSubject, current: SubjectGeneration) {
    const now = this.now();
    return record && subjectKey(record.subject) === subjectKey(subject) && !record.revokedAt
      && new Date(record.idleExpiresAt) > now && new Date(record.absoluteExpiresAt) > now && generationMatches(record, current);
  }
  private nextSubject(current: SubjectGeneration, record: SessionRecord | undefined, subject: SessionSubject, reason: string): SubjectGeneration {
    const generation = checkedGeneration(current.generation) + 1;
    checkedGeneration(generation);
    return { generation, preservedSessionId: this.preservable(record, subject, current) ? record!.id : undefined, updatedAt: this.now().toISOString(), reason };
  }
  private async advanceSubject(subject: SessionSubject, exceptId: string | undefined, reason: string): Promise<SessionIssuanceTicket> {
    const key = subjectKey(subject);
    if (!this.table) return this.mutateLocalState((state) => {
      const current = state.subjects?.[key] ?? { generation: 0 };
      const updated = this.nextSubject(current, exceptId ? state.sessions[exceptId] : undefined, subject, reason);
      state.subjects ??= {};
      state.subjects[key] = updated;
      return { write: true, value: { subject: key, generation: updated.generation } };
    });
    for (let attempt = 0; ; attempt += 1) {
      let entity;
      try { entity = await this.table.getEntity<Record<string, unknown>>(subjectPartitionKey, sha256(key)); }
      catch (error) { if ((error as { statusCode?: number }).statusCode !== 404) throw error; }
      const current = entity ? JSON.parse(String(entity.payload)) as SubjectGeneration : { generation: 0 };
      let preserved;
      if (exceptId && validSessionId(exceptId)) {
        try { preserved = JSON.parse(String((await this.table.getEntity<Record<string, unknown>>(sessionPartitionKey, exceptId)).payload)) as SessionRecord; }
        catch (error) { if ((error as { statusCode?: number }).statusCode !== 404) throw error; }
      }
      const updated = this.nextSubject(current, preserved, subject, reason);
      const nextEntity = { partitionKey: subjectPartitionKey, rowKey: sha256(key), payload: JSON.stringify(updated) };
      try {
        if (entity) {
          if (!entity.etag || entity.etag === "*") throw new Error("Session storage did not return a usable concurrency token.");
          await this.table.updateEntity(nextEntity, "Replace", { etag: entity.etag });
        } else await this.table.createEntity(nextEntity);
        return { subject: key, generation: updated.generation };
      } catch (error) {
        if (![409, 412].includes((error as { statusCode?: number }).statusCode ?? 0) || attempt + 1 >= maximumSessionWriteAttempts) throw error;
        await delay(Math.min(5 * (attempt + 1), 25));
      }
    }
  }

  private entity(record: SessionRecord) {
    return { partitionKey: sessionPartitionKey, rowKey: record.id, subjectKey: subjectKey(record.subject), revokedAt: record.revokedAt ?? "", payload: JSON.stringify(record) };
  }
  private async mutate<T>(id: string, change: (record: SessionRecord | undefined) => SessionMutation<T> | Promise<SessionMutation<T>>): Promise<T> {
    if (!this.table) return this.mutateLocal(id, change);
    for (let attempt = 0; ; attempt += 1) {
      let entity;
      try {
        entity = await this.table.getEntity<Record<string, unknown>>(sessionPartitionKey, id);
      } catch (error) {
        if ((error as { statusCode?: number }).statusCode === 404) return (await change(undefined)).value;
        throw error;
      }
      const result = await change(JSON.parse(String(entity.payload)) as SessionRecord);
      if (!result.record) return result.value;
      if (!entity.etag || entity.etag === "*") throw new Error("Session storage did not return a usable concurrency token.");
      try {
        await this.table.updateEntity(this.entity(result.record), "Replace", { etag: entity.etag });
        return result.value;
      } catch (error) {
        const status = (error as { statusCode?: number }).statusCode;
        if (![404, 412].includes(status ?? 0) || attempt + 1 >= maximumSessionWriteAttempts) throw error;
        await delay(Math.min(5 * (attempt + 1), 25));
      }
    }
  }

  private async list() { if (!this.table) return Object.values((await this.readLocal()).sessions); const records: SessionRecord[] = []; for await (const entity of this.table.listEntities<Record<string, unknown>>({ queryOptions: { filter: `PartitionKey eq '${sessionPartitionKey}'` } })) records.push(JSON.parse(String(entity.payload)) as SessionRecord); return records; }
}

export function createSessionStore(options: SessionStoreOptions = {}) { return new SessionStore(options); }
