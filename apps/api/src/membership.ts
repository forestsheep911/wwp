import { createHash, randomBytes, randomUUID, scrypt, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";
import { normalizeAccessScopes, VIP_TYPES, type VipType } from "@wwpdw/shared";
import { membershipAccountKey, type AccessIdentity, type AccessStore } from "./access-store.js";

const derivePassword = promisify(scrypt);
const resetLifetimeMs = 30 * 60_000;
const codeLifetimeMs = 30 * 24 * 60 * 60_000;

interface EmailAccount {
  email: string;
  passwordHash: string;
  passwordVersion: string;
  vipTypes: VipType[];
  reset?: { hash: string; expiresAt: number };
}

interface VipCode {
  type: VipType;
  expiresAt: number;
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

async function passwordHash(password: string) {
  const salt = randomBytes(16).toString("hex");
  const key = await derivePassword(password, salt, 64) as Buffer;
  return `${salt}:${key.toString("hex")}`;
}

async function matchesPassword(password: string, stored?: string) {
  const [salt, key] = (stored ?? `${"0".repeat(32)}:${"0".repeat(128)}`).split(":");
  const candidate = await derivePassword(password, salt, 64) as Buffer;
  return timingSafeEqual(candidate, Buffer.from(key, "hex")) && Boolean(stored);
}

const emailKey = (email: string) => `email:${hash(email)}`;

export class Membership {
  constructor(private readonly store: AccessStore) {}

  async register(email: string, name: string, password: string) {
    const id = randomUUID();
    const account: EmailAccount = { email, passwordHash: await passwordHash(password), passwordVersion: randomUUID(), vipTypes: [] };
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
    const { vipTypes, passwordVersion } = account.value;
    const scopes = VIP_TYPES.filter(({ id: type }) => vipTypes.includes(type)).flatMap(({ scopes }) => [...scopes]);
    return {
      ...member,
      passwordVersion,
      vipTypes,
      canPlay: vipTypes.length > 0,
      contentScopes: normalizeAccessScopes(scopes)
    };
  }

  async issue(type: VipType) {
    const code = randomBytes(16).toString("hex").toUpperCase();
    const expiresAt = Date.now() + codeLifetimeMs;
    const value: VipCode = { type, expiresAt };
    if (!await this.store.writeMembership([{ key: `vip:${hash(code)}`, value }])) {
      throw new Error("VIP code could not be issued");
    }
    return { code, type, expiresAt: new Date(expiresAt).toISOString() };
  }

  async redeem(id: string, code: string) {
    const codeKey = `vip:${hash(code)}`;
    const key = membershipAccountKey(id);
    for (let attempt = 0; attempt < 5; attempt += 1) {
      const account = await this.store.readMembership<EmailAccount>(key);
      const offer = await this.store.readMembership<VipCode>(codeKey);
      if (!account || !offer) return false;
      if (offer.value.redeemedBy === id) return true;
      if (offer.value.redeemedBy || offer.value.expiresAt <= Date.now()) return false;
      if (account.value.vipTypes.includes(offer.value.type)) return false;
      const updated = await this.store.writeMembership([
        { key, version: account.version, value: { ...account.value, vipTypes: [...account.value.vipTypes, offer.value.type] } },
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
  const { WWPDW_RESEND_API_KEY: apiKey, WWPDW_PASSWORD_RESET_FROM: from, WWPDW_PASSWORD_RESET_URL: resetUrl } = env;
  if (!apiKey || !from || !resetUrl) return undefined;
  const url = URL.parse(resetUrl);
  if (!url || url.username || url.password) return undefined;
  const localHttp = env.NODE_ENV !== "production" && url.protocol === "http:"
    && ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
  if (url.protocol !== "https:" && !localHttp) return undefined;
  return async (email: string, token: string) => {
    const link = new URL(url);
    link.hash = new URLSearchParams({ passwordReset: token }).toString();
    const response = await send("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        from, to: [email], subject: "重设 WWP 密码",
        text: `请在 30 分钟内打开链接重设密码。\n\n${link.href}\n\n如果你没有发起密码重设，可以忽略这封邮件。`
      }),
      signal: AbortSignal.timeout(10_000)
    });
    if (!response.ok) throw new Error(`Password reset email delivery failed (${response.status})`);
  };
}
