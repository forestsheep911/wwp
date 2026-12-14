export type CatalogSection = "library" | "extras";

export const EXTRAS_ACCESS_SCOPE = "extras";

export const VIP_BITS = {
  cinema: 1, "short-drama": 2, bl: 4, adult: 8,
  music: 16, comics: 32 // Reserved. Only VIP_TYPES can be issued.
} as const;

export const VIP_TYPES = [
  { id: "cinema", label: "普通影视 VIP", scopes: ["extras"] },
  { id: "bl", label: "BL 短剧 VIP", scopes: ["extras", "bl"] },
  { id: "adult", label: "成人向 VIP", scopes: ["extras", "adult"] }
] as const;

export type VipType = (typeof VIP_TYPES)[number]["id"];
export type VipExpirations = Partial<Record<VipType, string>>;
export const VIP_MAX_DURATION_DAYS = 3650;

export interface PredefinedContentScope {
  id: string;
  label: string;
  description: string;
}

export const PREDEFINED_CONTENT_SCOPES: readonly PredefinedContentScope[] = [
  {
    id: EXTRAS_ACCESS_SCOPE,
    label: "短剧入口",
    description: "允许进入「短剧」独立分区及搜索短剧"
  },
  {
    id: "bl",
    label: "BL",
    description: "允许查看标有「BL」可见分组的内容"
  },
  {
    id: "adult",
    label: "成人向",
    description: "允许查看标有「成人向」可见分组的内容"
  }
];

const PUBLIC_SCOPE_MARKERS = new Set([
  "all",
  "public",
  "everyone",
  "全员",
  "全員",
  "全部",
  "公开",
  "公開"
]);

const SCOPE_ALIASES: Record<string, string> = {
  extras: EXTRAS_ACCESS_SCOPE,
  extra: EXTRAS_ACCESS_SCOPE,
  周边: EXTRAS_ACCESS_SCOPE,
  周邊: EXTRAS_ACCESS_SCOPE,
  周边视频: EXTRAS_ACCESS_SCOPE,
  周邊視頻: EXTRAS_ACCESS_SCOPE,
  周边入口: EXTRAS_ACCESS_SCOPE,
  短剧入口: EXTRAS_ACCESS_SCOPE,
  bl: "bl",
  adult: "adult",
  "18+": "adult",
  成人: "adult",
  成人向: "adult",
  成人短剧: "adult",
  bl成人: "adult",
  成人bl: "adult",
  bl成人短剧: "adult",
  成人bl短剧: "adult",
  "bl 成人": "adult",
  "成人 bl": "adult"
};

export function normalizeAccessScope(raw: string | undefined | null): string {
  if (typeof raw !== "string") return "";
  const compact = raw.normalize("NFKC").trim().replace(/\s+/g, " ");
  if (!compact) return "";
  const lower = compact.toLowerCase();
  if (PUBLIC_SCOPE_MARKERS.has(lower)) return "";
  return SCOPE_ALIASES[lower] ?? lower;
}

export function normalizeAccessScopes(values?: readonly string[] | null): string[] {
  if (!values?.length) return [];
  const seen = new Set<string>();
  const result: string[] = [];
  for (const raw of values) {
    const normalized = normalizeAccessScope(raw);
    if (!normalized || seen.has(normalized)) continue;
    seen.add(normalized);
    result.push(normalized);
  }
  return result;
}

export function contentScopeDisplayLabel(scope: string): string {
  const normalized = normalizeAccessScope(scope);
  const preset = PREDEFINED_CONTENT_SCOPES.find((entry) => entry.id === normalized);
  return preset ? preset.label : scope.trim();
}

export interface AccessControlledMetadata {
  catalogSection?: CatalogSection;
  accessGroups?: readonly string[];
}

export interface AccessControlledIdentity {
  role?: "admin" | "member";
  contentScopes?: readonly string[];
  vipTypes?: readonly VipType[];
}

export function isExtrasResult(
  result: { metadata?: AccessControlledMetadata } | undefined | null
): boolean {
  return result?.metadata?.catalogSection === "extras";
}

export function requiredAccessScopesForResult(
  result: { metadata?: AccessControlledMetadata } | undefined | null
): string[] {
  if (!result) return [];
  const tags = normalizeAccessScopes(result.metadata?.accessGroups);
  // Adult takes precedence over BL. Keep other custom restrictions conjunctive.
  const groups = tags.includes("adult") ? tags.filter(tag => tag !== "bl") : tags;
  if (isExtrasResult(result) && !groups.includes(EXTRAS_ACCESS_SCOPE)) {
    return [EXTRAS_ACCESS_SCOPE, ...groups];
  }
  return groups;
}

export function canAccessExtrasSection(
  identity: AccessControlledIdentity | undefined | null
): boolean {
  if (!identity) return false;
  if (identity.role === "admin") return true;
  return normalizeAccessScopes(identity.contentScopes).includes(EXTRAS_ACCESS_SCOPE);
}

export function canAccessResult(
  result: { metadata?: AccessControlledMetadata } | undefined | null,
  identity: AccessControlledIdentity | undefined | null
): boolean {
  if (!result || !identity) return false;
  if (identity.role === "admin") return true;
  const required = requiredAccessScopesForResult(result);
  if (identity.vipTypes && !required.includes("bl") && !required.includes("adult")) {
    if (!identity.vipTypes.includes("cinema")) return false;
  }
  if (required.length === 0) return true;
  const granted = new Set(normalizeAccessScopes(identity.contentScopes));
  return required.every((scope) => granted.has(scope));
}


// Email members can inspect both ordinary catalogs before unlocking playback.
export function canBrowseResult(
  result: { metadata?: AccessControlledMetadata } | undefined | null,
  identity: AccessControlledIdentity | undefined | null
) {
  if (!identity?.vipTypes) return canAccessResult(result, identity);
  if (!result) return false;
  const groups = requiredAccessScopesForResult(result);
  if (groups.every(group => group === EXTRAS_ACCESS_SCOPE)) return true;
  return canAccessResult(result, identity);
}
