import { createHash, randomBytes, randomUUID, scrypt, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";
import { EmailClient } from "@azure/communication-email";
import { DefaultAzureCredential } from "@azure/identity";
import { normalizeAccessScopes, VIP_TYPES, type VipExpirations, type VipType } from "@wwpdw/shared";
import { membershipAccountKey, type AccessIdentity, type AccessStore } from "./access-store.js";

const derivePassword = promisify(scrypt);
const resetLifetimeMs = 30 * 60_000;
const dayMs = 24 * 60 * 60_000;
const codeLifetimeMs = 30 * dayMs;

interface EmailAccount {
  email: string;
  passwordHash: string;
  passwordVersion: string;
  vipTypes?: VipType[];
  vipExpiresAt?: VipExpirations;
  reset?: { hash: string; expiresAt: number };
}

interface VipCode {
  type: VipType;
  expiresAt: number;
  durationDays?: number;
  redeemedBy?: string;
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
    const { passwordVersion, vipTypes: permanent = [], vipExpiresAt = {} } = account.value;
    const now = this.now();
    const active = VIP_TYPES.filter(({ id }) => permanent.includes(id) || Date.parse(vipExpiresAt[id] ?? "") > now);
    return {
      ...member,
      passwordVersion,
      vipTypes: active.map(({ id }) => id),
      vipExpiresAt,
      canPlay: active.length > 0,
      contentScopes: normalizeAccessScopes(active.flatMap(({ scopes }) => [...scopes]))
    };
  }

  async issue(type: VipType, durationDays: number) {
    const code = randomBytes(16).toString("hex").toUpperCase();
    const expiresAt = this.now() + codeLifetimeMs;
    const value: VipCode = { type, expiresAt, durationDays };
    if (!await this.store.writeMembership([{ key: `vip:${hash(code)}`, value }])) {
      throw new Error("VIP code could not be issued");
    }
    return { code, type, durationDays, expiresAt: new Date(expiresAt).toISOString() };
  }

  async redeem(id: string, code: string) {
    const codeKey = `vip:${hash(code)}`;
    const key = membershipAccountKey(id);
    for (let attempt = 0; attempt < 5; attempt += 1) {
      const account = await this.store.readMembership<EmailAccount>(key);
      const offer = await this.store.readMembership<VipCode>(codeKey);
      if (!account || !offer) return false;
      if (offer.value.redeemedBy === id) return true;
      const { type, durationDays, expiresAt, redeemedBy } = offer.value;
      const now = this.now();
      if (redeemedBy || expiresAt <= now) return false;
      const permanent = account.value.vipTypes ?? [];
      if (permanent.includes(type)) return false;
      const value = { ...account.value };
      if (durationDays === undefined) {
        value.vipTypes = [...permanent, type];
        if (value.vipExpiresAt) delete value.vipExpiresAt[type];
      } else {
        const currentExpiry = Date.parse(value.vipExpiresAt?.[type] ?? "") || 0;
        value.vipExpiresAt = {
          ...value.vipExpiresAt,
          [type]: new Date(Math.max(now, currentExpiry) + durationDays * dayMs).toISOString()
        };
      }
      const updated = await this.store.writeMembership([
        { key, version: account.version, value },
        { key: codeKey, version: offer.version, value: { ...offer.value, redeemedBy: id } }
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
