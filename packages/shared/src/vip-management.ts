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
