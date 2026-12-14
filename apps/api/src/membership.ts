import { createHash, randomBytes, randomUUID, scrypt, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";
import { EmailClient } from "@azure/communication-email";
import { DefaultAzureCredential } from "@azure/identity";
import type { VipDays, VipCommand, VipPreset, VipDashboard, VipChange, MemberNoticeEntry } from "@wwpdw/shared";
import { VIP_MAX_DURATION_DAYS, normalizeAccessScopes, VIP_BITS, VIP_TYPES, type VipExpirations, type VipType } from "@wwpdw/shared";
import { membershipAccountKey, type AccessIdentity, type AccessStore } from "./access-store.js";

const derivePassword = promisify(scrypt);
const resetLifetimeMs = 30 * 60_000;
const dayMs = 24 * 60 * 60_000;

interface EmailAccount {
  email: string;
  passwordHash: string;
  passwordVersion: string;
  independentVip?: true;
  vipTypes?: VipType[];
  vipExpiresAt?: VipExpirations;
  reset?: { hash: string; expiresAt: number };
}

type StoredType = VipType | "short-drama";

function currentTypes(types: StoredType[]): VipType[] {
  return [...new Set(types.map(type => type === "short-drama" ? "cinema" : type))];
}

// Pre-mask plans also granted the public library. Later independent grants did not.
function legacyTypes(type: StoredType): VipType[] {
  return currentTypes(["cinema", type]);
}

function independentAccount(account: EmailAccount): EmailAccount {
  const permanent = new Set((account.vipTypes ?? []).flatMap(type =>
    account.independentVip ? currentTypes([type]) : legacyTypes(type)));
  const dates: VipExpirations = {};
  for (const [key, date] of Object.entries(account.vipExpiresAt ?? {})) {
    if (key !== "short-drama" && !VIP_TYPES.some(p => p.id === key)) continue;
    const type = key as StoredType;
    for (const id of account.independentVip ? currentTypes([type]) : legacyTypes(type)) {
      if (!permanent.has(id) && Date.parse(date) > (Date.parse(dates[id] ?? "") || 0)) dates[id] = date;
    }
  }
  return { ...account, independentVip: true, vipTypes: [...permanent], vipExpiresAt: dates };
}

interface VipCode {
  type?: StoredType;
  mask?: number;
  durationDays?: number;
  daysByType?: VipDays;
  redeemedBy?: string;
  issuedAt?: string;
  redeemedAt?: string;
  revokedAt?: string;
  hint?: string;
}

function validDays(days: unknown) {
  return typeof days === "number" && Number.isInteger(days) && days > 0 && days <= VIP_MAX_DURATION_DAYS;
}

function offerTypes(offer: VipCode) {
  if (offer.type) return legacyTypes(offer.type);
  const mask = offer.mask ?? 0;
  return VIP_TYPES.filter(({ id }) => (mask & VIP_BITS[id]) ||
    (id === "cinema" && (mask & VIP_BITS["short-drama"]))).map(({ id }) => id);
}

function changeRow(id: string, value: VipChange) {
  return { key: `history:${id}:${randomUUID()}`, value };
}

function hash(value: string) {
  return createHash("sha256").update(value).digest("hex");
}

export function normalizedEmail(value: unknown) {
  if (typeof value !== "string") return undefined;
  const email = value.trim().toLowerCase();
  return email.length <= 254 && /^[a-z0-9_+.!#$%&'*\/=^\x60{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+$/.test(email) ? email : undefined;
}

export function validPassword(value: unknown): value is string {
  return typeof value === "string" && value.length >= 12 && value.length <= 128;
}

export async function passwordHash(password: string) {
  const salt = randomBytes(16).toString("hex");
  const key = await derivePassword(password, salt, 64) as Buffer;
  return `${salt}:${key.toString("hex")}`;
}

export async function matchesPassword(password: string, stored?: string) {
  const [salt, key] = (stored ?? `${"0".repeat(32)}:${"0".repeat(128)}`).split(":");
  const candidate = await derivePassword(password, salt, 64) as Buffer;
  return timingSafeEqual(candidate, Buffer.from(key, "hex")) && Boolean(stored);
}

export function configuredAdministrator(raw: string | undefined) {
  if (!raw) return undefined;
  let value: { email?: unknown; passwordHash?: unknown; passwordVersion?: unknown; allowLegacyPasscode?: unknown };
  try {
    value = JSON.parse(raw);
  } catch {
    throw new Error("Invalid administrator credential configuration.");
  }
  const email = normalizedEmail(value?.email);
  if (!email || typeof value.passwordHash !== "string" || !/^[a-f0-9]{32}:[a-f0-9]{128}$/.test(value.passwordHash)
    || typeof value.passwordVersion !== "string" || !/^[a-f0-9-]{36}$/.test(value.passwordVersion)
    || (value.allowLegacyPasscode !== undefined && typeof value.allowLegacyPasscode !== "boolean")) {
    throw new Error("Invalid administrator credential configuration.");
  }
  return { email, passwordHash: value.passwordHash, passwordVersion: value.passwordVersion, allowLegacyPasscode: value.allowLegacyPasscode === true };
}

const emailKey = (email: string) => `email:${hash(email)}`;

export class Membership {
  constructor(private readonly store: AccessStore, private readonly now = Date.now) {}

  async register(email: string, name: string, password: string) {
    const id = randomUUID();
    const account: EmailAccount = { email, passwordHash: await passwordHash(password), passwordVersion: randomUUID() };
    const created = await this.store.createEmailMember(id, name, emailKey(email), account);
    return created ? this.identity(id) : undefined;
  }

  async authenticate(email: string, password: string) {
    const index = await this.store.readMembership<string>(emailKey(email));
    const account = index && await this.store.readMembership<EmailAccount>(membershipAccountKey(index.value));
    if (!await matchesPassword(password, account?.value.passwordHash) || !index || !account) return undefined;
    const identity = await this.identity(index.value);
    return identity?.passwordVersion === account.value.passwordVersion ? identity : undefined;
  }

  async identity(id: string): Promise<AccessIdentity | undefined> {
    const member = await this.store.getMemberIdentity(id);
    if (!member?.emailAccount) return member;
    const account = await this.store.readMembership<EmailAccount>(membershipAccountKey(id));
    if (!account) return undefined;
    const { passwordVersion, vipTypes: permanent = [], vipExpiresAt = {} } = independentAccount(account.value);
    const now = this.now();
    const active = VIP_TYPES.filter(({ id }) => permanent.includes(id) || Date.parse(vipExpiresAt[id] ?? "") > now);
    return {
      ...member,
      passwordVersion,
      vipTypes: active.map(({ id }) => id),
      vipExpiresAt,
      canPlay: active.length > 0,
      contentScopes: normalizeAccessScopes(["extras", ...active.flatMap(({ scopes }) => [...scopes])])
    };
  }

  // Materialize the current reminder on inbox access. Renewal changes the key,
  // so a read receipt never suppresses the next term's notification.
  async reminders(identity: AccessIdentity, markId?: string) {
    const notices: MemberNoticeEntry[] = [];
    if (!identity.emailAccount || !identity.memberId) return notices;
    const now = this.now();
    for (const { id, label } of VIP_TYPES) {
      if (!identity.vipTypes?.includes(id)) continue;
      const expiry = Date.parse(identity.vipExpiresAt?.[id] ?? "");
      const days = [1, 3, 7].find(d => expiry > now && expiry - now <= d * dayMs);
      if (!days) continue;
      const noticeId = "vip-" + hash([identity.memberId, id, expiry, days].join(":")).slice(0, 32);
      if (markId && noticeId !== markId) continue;
      const key = "read:" + noticeId;
      let readAt = (await this.store.readMembership<string>(key))?.value;
      if (markId && !readAt) {
        readAt = new Date(now).toISOString();
        if (!await this.store.writeMembership([{ key, value: readAt }])) {
          readAt = (await this.store.readMembership<string>(key))?.value;
        }
      }
      notices.push({ id: noticeId, audience: "member", targetMemberId: identity.memberId,
        createdByRole: "admin", createdAt: new Date(expiry - days * dayMs).toISOString(), readAt,
        title: `${label} 将在 ${days} 天内到期`, body: "可前往个人中心的会员中心查看到期时间，使用兑换码续期。" });
    }
    return notices;
  }

  async history(id: string) {
    const rows = await this.store.listMembership<VipChange>(`history:${id}:`);
    return [...rows.values()].map(({ value }) => ({ ...value, types: currentTypes(value.types) })).sort((a, b) => b.at.localeCompare(a.at));
  }

  async dashboard(): Promise<VipDashboard> {
    const members = await this.store.listMemberCodes();
    const accounts = await this.store.listMembership<EmailAccount>("account:");
    const users = members.flatMap(member => {
      const record = accounts.get(membershipAccountKey(member.id));
      if (!member.emailAccount || !record) return [];
      const account = independentAccount(record.value);
      const grants = { ...account.vipExpiresAt };
      for (const id of account.vipTypes ?? []) grants[id] = "permanent";
      return [{
        id: member.id, email: account.email, name: member.name, active: member.status === "active",
        createdAt: member.createdAt, revision: record.version, grants
      }];
    });
    const codes = await this.store.listMembership<VipCode>("vip:");
    const offers = [...codes].map(([key, { value }]) => ({
      id: key.slice(4), hint: value.hint ?? key.slice(-8), types: offerTypes(value),
      durationDays: value.durationDays, daysByType: value.daysByType, issuedAt: value.issuedAt, redeemedAt: value.redeemedAt,
      redeemedBy: value.redeemedBy, revokedAt: value.revokedAt
    })).sort((a, b) => (b.issuedAt ?? "").localeCompare(a.issuedAt ?? ""));
    const presets = await this.store.readMembership<VipPreset[]>("settings:vip");
    return { users, offers, presets: (presets?.value ?? []).map(p => ({ ...p, types: currentTypes(p.types) })) };
  }

  async manage(command: VipCommand) {
    if (!command || typeof command !== "object") return false;
    if (command.action === "revoke") {
      if (typeof command.id !== "string" || !/^[a-f0-9]{64}$/.test(command.id)) return false;
      const key = "vip:" + command.id;
      const row = await this.store.readMembership<VipCode>(key);
      if (!row || row.value.redeemedBy || row.value.revokedAt) return false;
      return this.store.writeMembership([{ key, version: row.version,
        value: { ...row.value, revokedAt: new Date(this.now()).toISOString() } }]);
    }
    if (command.action === "save" || command.action === "remove") {
      const key = "settings:vip";
      const row = await this.store.readMembership<VipPreset[]>(key);
      const presets = row?.value ?? [];
      let value: VipPreset[];
      if (command.action === "save") {
        const preset = command.preset;
        if (typeof preset?.name !== "string" || !preset.name.trim() || preset.name.length > 24 ||
          !validDays(preset.durationDays) || !Array.isArray(preset.types) || !preset.types.length ||
          presets.length >= 50 || presets.some(p => p.name === preset.name.trim())) return false;
        const types = VIP_TYPES.filter(plan => preset.types.includes(plan.id)).map(plan => plan.id);
        if (types.length !== preset.types.length) return false;
        value = [...presets, { name: preset.name.trim(), types, durationDays: preset.durationDays }];
      } else {
        value = presets.filter(p => p.name !== command.name);
        if (value.length === presets.length) return false;
      }
      return this.store.writeMembership([{ key, version: row?.version, value }]);
    }
    const { action, type, id, revision, durationDays } = command;
    if (type === "adult" && action !== "cancel") return false;
    if (!["extend", "permanent", "cancel"].includes(action) || !VIP_TYPES.some(p => p.id === type)
      || typeof id !== "string" || !/^[a-f0-9-]{36}$/.test(id)
      || (action === "extend" && !validDays(durationDays))) return false;
    const key = membershipAccountKey(id);
    const record = await this.store.readMembership<EmailAccount>(key);
    if (!record || revision !== record.version || !(await this.store.getMemberIdentity(id))?.emailAccount) return false;
    const value = independentAccount(record.value);
    const permanent = new Set(value.vipTypes);
    const dates = { ...value.vipExpiresAt };
    const now = this.now();
    const expiry = Date.parse(dates[type] ?? "") || 0;
    if (action === "cancel") {
      if (!permanent.delete(type) && expiry <= now) return false;
      delete dates[type];
    } else if (permanent.has(type)) {
      return false;
    } else if (action === "permanent") {
      permanent.add(type);
      delete dates[type];
    } else {
      dates[type] = new Date(Math.max(expiry, now) + durationDays! * dayMs).toISOString();
    }
    value.vipTypes = [...permanent];
    value.vipExpiresAt = dates;
    return this.store.writeMembership([
      { key, version: revision, value },
      changeRow(id, { action, types: [type], durationDays: action === "extend" ? durationDays : undefined,
        at: new Date(now).toISOString() })
    ]);
  }

  async issue(selection: VipType | VipType[], durationDays: number, count = 1, daysByType?: VipDays) {
    const types = Array.isArray(selection) ? selection : [selection];
    const mask = types.reduce((bits, type) => bits | VIP_BITS[type], 0);
    const issuedAt = new Date(this.now()).toISOString();
    const codes = Array.from({ length: count }, () => randomBytes(16).toString("hex").toUpperCase());
    const records = codes.map(code => ({
      key: `vip:${hash(code)}`, value: { mask, durationDays, daysByType, issuedAt, hint: code.slice(-8) }
    }));
    if (!await this.store.writeMembership(records)) throw new Error("VIP codes could not be issued");
    return { code: codes[0], codes, types, durationDays, daysByType, type: Array.isArray(selection) ? undefined : selection };
  }

  async redeem(id: string, code: string) {
    const codeKey = `vip:${hash(code)}`;
    const key = membershipAccountKey(id);
    for (let attempt = 0; attempt < 5; attempt += 1) {
      const account = await this.store.readMembership<EmailAccount>(key);
      const offer = await this.store.readMembership<VipCode>(codeKey);
      if (!account || !offer) return false;
      if (offer.value.redeemedBy === id) return true;
      const { durationDays, daysByType, redeemedBy, revokedAt } = offer.value;
      if (redeemedBy || revokedAt) return false;
      const types = offerTypes(offer.value);
      const value = independentAccount(account.value);
      const permanent = new Set(value.vipTypes);
      const pending = types.filter(id => !permanent.has(id));
      if (!pending.length) return false;
      const dates = { ...value.vipExpiresAt };
      const now = this.now();
      for (const id of pending) {
        const days = daysByType ? daysByType[id] : durationDays;
        if (daysByType && !validDays(days)) return false;
        if (days === undefined) {
          permanent.add(id);
          delete dates[id];
        } else {
          const start = Math.max(now, Date.parse(dates[id] ?? "") || 0);
          dates[id] = new Date(start + days * dayMs).toISOString();
        }
      }
      value.vipTypes = [...permanent];
      value.vipExpiresAt = dates;
      const redeemedAt = new Date(now).toISOString();
      const updated = await this.store.writeMembership([
        changeRow(id, { action: "redeem", types: pending, durationDays, daysByType, at: redeemedAt, codeHint: code.slice(-8) }),
        { key, version: account.version, value },
        { key: codeKey, version: offer.version, value: { ...offer.value, redeemedBy: id, redeemedAt } }
      ]);
      if (updated) return true;
    }
    return false;
  }

  async startReset(email: string) {
    const index = await this.store.readMembership<string>(emailKey(email));
    if (!index) return undefined;
    const key = membershipAccountKey(index.value);
    const account = await this.store.readMembership<EmailAccount>(key);
    if (!account || !await this.store.getMemberIdentity(index.value)) return undefined;
    const now = Date.now();
    if (account.value.reset && account.value.reset.expiresAt > now + resetLifetimeMs - 60_000) return undefined;
    const token = `${index.value}.${randomBytes(32).toString("base64url")}`;
    const reset = { hash: hash(token), expiresAt: now + resetLifetimeMs };
    const saved = await this.store.writeMembership([{ key, version: account.version, value: { ...account.value, reset } }]);
    return saved ? token : undefined;
  }

  async finishReset(token: string, password: string) {
    const id = token.split(".")[0];
    const key = membershipAccountKey(id);
    const account = await this.store.readMembership<EmailAccount>(key);
    const reset = account?.value.reset;
    if (!account || !reset || reset.expiresAt <= Date.now() || reset.hash !== hash(token)) return false;
    const value = { ...account.value, passwordHash: await passwordHash(password), passwordVersion: randomUUID(), reset: undefined };
    if (reset.expiresAt <= Date.now()) return false;
    return this.store.writeMembership([{ key, version: account.version, value }]);
  }
}

export function passwordResetMailer(env = process.env, send = fetch) {
  const {
    WWPDW_ACS_EMAIL_ENDPOINT: endpoint,
    WWPDW_RESEND_API_KEY: apiKey,
    WWPDW_PASSWORD_RESET_FROM: from,
    WWPDW_PASSWORD_RESET_URL: resetUrl,
  } = env;
  if (!(endpoint || apiKey) || !from || !resetUrl) return undefined;
  const url = URL.parse(resetUrl);
  if (!url || url.username || url.password) return undefined;
  const localHttp = env.NODE_ENV !== "production" && url.protocol === "http:"
    && ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
  if (url.protocol !== "https:" && !localHttp) return undefined;
  const azureEndpoint = endpoint && URL.parse(endpoint);
  if (endpoint && (!azureEndpoint || azureEndpoint.protocol !== "https:"
    || azureEndpoint.username || azureEndpoint.password || azureEndpoint.pathname !== "/"
    || azureEndpoint.search || azureEndpoint.hash)) return undefined;
  const azure = azureEndpoint && new EmailClient(azureEndpoint.origin, new DefaultAzureCredential({
    managedIdentityClientId: env.AZURE_CLIENT_ID,
  }));
  return async (email: string, token: string) => {
    const link = new URL(url);
    link.hash = new URLSearchParams({ passwordReset: token }).toString();
    const subject = "重设 WWP 密码";
    const text = `请在 30 分钟内打开链接重设密码。\n\n${link.href}\n\n如果你没有发起密码重设，可以忽略这封邮件。`;
    const signal = AbortSignal.timeout(10_000);
    if (azure) {
      const operation = await azure.beginSend({
        senderAddress: from,
        recipients: { to: [{ address: email }] },
        content: { subject, plainText: text },
      }, { abortSignal: signal });
      const result = await operation.pollUntilDone({ abortSignal: signal });
      if (result.status !== "Succeeded") throw new Error("Azure Communication Services did not send the password reset email");
      return;
    }
    const response = await send("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to: [email], subject, text }),
      signal
    });
    if (!response.ok) throw new Error(`Password reset email delivery failed (${response.status})`);
  };
}
