import { canAccessResult, requiredAccessScopesForResult, type AccessControlledMetadata, type AuthCheckResponse } from "@wwpdw/shared";

type Viewer = Pick<NonNullable<AuthCheckResponse["member"]>, "emailAccount" | "canPlay" | "vipTypes" | "contentScopes">;

export function membershipPrompt(member?: Viewer, result?: { metadata?: AccessControlledMetadata }) {
  if (!member?.emailAccount || (member.canPlay && (!result || canAccessResult(result, member)))) return "";
  const scopes = requiredAccessScopesForResult(result);
  if (!result || scopes.includes("adult")) return "请兑换对应权益后再观看。";
  return scopes.includes("bl") ? "观看此片需要 BL 短剧 VIP。" : "观看此片需要普通影视 VIP。";
}
