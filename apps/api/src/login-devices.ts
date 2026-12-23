import { createHash } from "node:crypto";
import type { SessionRecord, SessionSubject } from "./session-store.js";

const names = { web: "网页", ios: "iOS", macos: "macOS", tvos: "tvOS", android: "Android", windows: "Windows" };
export type DeviceHint = { installation: string; device: string };

// Client-supplied grouping hint only. Never use this to authenticate a session.
export function deviceHint(header: string | string[] | undefined, browser: string, model?: string | string[]): DeviceHint | undefined {
  if (typeof header !== "string") return;
  const match = /^(web|ios|macos|tvos|android|windows):[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.exec(header);
  if (!match) return;
  const platform = match[1].toLowerCase() as keyof typeof names;
  const detail = typeof model === "string" && /^[A-Za-z0-9][A-Za-z0-9 .,()+_-]{0,47}$/.test(model)
    ? model.trim() : "";
  const label = platform === "web" ? "网页 · " + browser : names[platform] + " App";
  return { installation: header.toLowerCase(), device: detail ? label + " · " + detail : label };
}

export function deviceKey(subject: SessionSubject, installation: string) {
  const account = subject.role === "member" ? subject.memberId : null;
  return createHash("sha256").update(JSON.stringify([account, installation])).digest("hex");
}

export function recordDeviceKey(record: SessionRecord) {
  return record.deviceId ?? deviceKey(record.subject, "legacy:" + record.id);
}

export function summarizeDevices(records: SessionRecord[], active: Set<string>, current: string) {
  const groups = new Map<string, SessionRecord[]>();
  for (const record of records) {
    const key = recordDeviceKey(record);
    const group = groups.get(key) ?? [];
    group.push(record);
    groups.set(key, group);
  }
  const devices = Array.from(groups, ([id, group]) => {
    group.sort((a,b) => b.createdAt.localeCompare(a.createdAt));
    const live = group.filter(r => active.has(r.id));
    const latest = live[0] ?? group[0];
    const subject = latest.subject;
    return {
      id, device: latest.device ?? "未知设备", legacy: !latest.deviceId,
      account: subject.role === "admin" ? "管理员" : subject.memberName,
      memberId: subject.role === "member" ? subject.memberId : undefined,
      current: live.some(r => r.id === current), activeCount: live.length,
      lastSeenAt: (live.length ? live : group).reduce((time, r) => r.lastSeenAt > time ? r.lastSeenAt : time, ""),
      logins: group.slice(0, 10).map(r => ({
        createdAt: r.createdAt, provider: r.subject.authProvider,
        status: active.has(r.id) ? "active" : r.revokedAt ? "revoked" : "expired",
        revokedAt: r.revokedAt
      }))
    };
  });
  devices.sort((a,b) => Number(b.current) - Number(a.current) || b.lastSeenAt.localeCompare(a.lastSeenAt));
  return [...devices.filter(d => d.activeCount), ...devices.filter(d => !d.activeCount).slice(0, 30)];
}

export const memberDeviceLimit = 3;
interface ReplacementChoice { device: string; suffix: string; lastSeenAt: string; replaceDevice: string }
export class DeviceLimitError extends Error {
  constructor(readonly devices: ReplacementChoice[], readonly remaining: number) {
    super("最多同时登录 3 台设备，请选择要退出的旧设备。");
  }
}

// Only offer a replacement after credential verification. A choice is tied to
// the exact sessions displayed, so a stale prompt cannot remove a later login.
export function replacementVictims(live: SessionRecord[], next: SessionRecord, choice: unknown) {
  if (next.subject.role === "admin") return [];
  const groups = new Map<string, SessionRecord[]>();
  for (const r of live) {
    const key = recordDeviceKey(r);
    if (key === next.deviceId) continue;
    const group = groups.get(key) ?? [];
    group.push(r);
    groups.set(key, group);
  }
  const needed = groups.size + 1 - memberDeviceLimit;
  if (needed <= 0) return [];
  const candidates = Array.from(groups, ([key, records]) => {
    const latest = records.reduce((a, b) => a.lastSeenAt > b.lastSeenAt ? a : b);
    const token = createHash("sha256").update(JSON.stringify([key, next.deviceId, records.map(r => r.id).sort()])).digest("hex");
    return { key, records, latest, token };
  });
  const selected = typeof choice === "string" ? new Set(choice.split(",")) : new Set<string>();
  let chosen = candidates.filter(c => selected.has(c.token));
  if (chosen.length !== selected.size || chosen.length > needed) chosen = [];
  if (chosen.length === needed) return chosen.flatMap(c => c.records);
  // Pre-limit accounts can need more than one selection. Do not apply any
  // revocation until the final confirmation and the new session commit together.
  throw new DeviceLimitError(candidates.filter(c => !chosen.includes(c))
    .sort((a, b) => a.latest.lastSeenAt.localeCompare(b.latest.lastSeenAt))
    .map(({ key, latest, token }) => ({
      device: latest.device ?? "旧版设备", suffix: key.slice(0, 6), lastSeenAt: latest.lastSeenAt,
      replaceDevice: [...chosen.map(c => c.token), token].join(",")
    })), needed - chosen.length);
}
