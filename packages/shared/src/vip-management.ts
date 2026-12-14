import { VIP_TYPES, type VipType } from "./content-access.js";

export type VipAction = "extend" | "permanent" | "cancel";
export interface VipChange {
  daysByType?: VipDays;
  at: string;
  action: VipAction | "redeem";
  types: VipType[];
  durationDays?: number;
  codeHint?: string;
}
export interface VipUser {
  id: string;
  name: string;
  email: string;
  createdAt: string;
  active: boolean;
  grants: Partial<Record<VipType, string>>; // ISO expiry or "permanent"
  revision: string;
}
export interface VipPreset {
  name: string;
  types: VipType[];
  durationDays: number;
}
export interface VipOffer {
  daysByType?: VipDays;
  id: string;
  hint: string;
  types: VipType[];
  durationDays?: number;
  issuedAt?: string;
  redeemedAt?: string;
  redeemedBy?: string;
  revokedAt?: string;
}
export const PUBLIC_PLANS = [
  { id: "cinema", title: "普通影视", description: "电影、剧集、普通短剧", prices: [5, 13, 48] },
  { id: "bl", title: "BL 短剧", description: "可单独开通或叠加", prices: [3, 8, 28] }
] as const;
export const VIP_TERMS = [
  { title: "月卡", days: 30, months: 1 },
  { title: "季卡", days: 90, months: 3 },
  { title: "年卡", days: 365, months: 12 }
] as const;
export interface VipDashboard {
  users: VipUser[];
  offers: VipOffer[];
  presets: VipPreset[];
}
export type VipCommand =
  | { action: VipAction; id: string; revision: string; type: VipType; durationDays?: number }
  | { action: "revoke"; id: string }
  | { action: "save"; preset: VipPreset }
  | { action: "remove"; name: string };

export type PublicPlanId = typeof PUBLIC_PLANS[number]["id"];
export type VipDays = Partial<Record<VipType, number>>;
export const MAX_REQUEST_MONTHS = 120;

// Q1 fixes the field order to cinema, BL. The checksum detects typos, not payment.
export function quoteVip(months: Partial<Record<PublicPlanId, number>>) {
  const counts = [months.cinema ?? 0, months.bl ?? 0];
  if (!counts.some(Boolean) || counts.some(n => !Number.isInteger(n) || n < 0 || n > MAX_REQUEST_MONTHS)) return;
  const items = PUBLIC_PLANS.flatMap(plan => {
    const n = months[plan.id];
    if (!n) return [];
    const units = [n % 3, Math.floor(n % 12 / 3), Math.floor(n / 12)];
    const days = units.reduce((sum, count, i) => sum + VIP_TERMS[i].days * count, 0);
    const price = units.reduce((sum, count, i) => sum + plan.prices[i] * count, 0);
    const label = units.map((count, i) => count ? count + [" 个月", " 季", " 年"][i] : "").reverse().filter(Boolean).join(" + ");
    return [{ id: plan.id, title: plan.title, months: n, days, price, label }];
  });
  const total = items.reduce((sum, item) => sum + item.price, 0);
  const body = "Q1-" + counts.join("-");
  const check = Array.from(body + JSON.stringify(items.map(i => [i.price, i.days])))
    .reduce((hash, c) => (hash * 31 + c.charCodeAt(0)) % 10007, 0);
  return { items, total, code: body + "-" + String(check).padStart(5, "0") };
}

export function parseVipRequest(input: unknown) {
  if (typeof input !== "string" || input.length > 40) return;
  const code = input.trim().toUpperCase();
  const match = /^Q1-(\d{1,3})-(\d{1,3})-\d{5}$/.exec(code);
  if (!match) return;
  const quote = quoteVip({ cinema: Number(match[1]), bl: Number(match[2]) });
  return quote?.code === code ? quote : undefined;
}

export function vipDurationText(entry: { types: VipType[]; durationDays?: number; daysByType?: VipDays }) {
  return VIP_TYPES.filter(p => entry.types.includes(p.id)).map(p => {
    const days = entry.daysByType?.[p.id] ?? entry.durationDays;
    return p.label + (days ? " · " + days + " 天" : "");
  }).join("、");
}
