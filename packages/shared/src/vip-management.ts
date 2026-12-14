import type { VipType } from "./content-access.js";

export type VipAction = "extend" | "permanent" | "cancel";
export interface VipChange {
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
  { id: "bl", title: "BL 短剧", description: "可单独开通，也可与普通影视叠加", prices: [3, 8, 28] }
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
