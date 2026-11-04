import type { PublicIdentity } from "@wwpdw/shared";
const entries = new Map<string, PublicIdentity>();
let peopleEnabled = true;
export function installPublicIdentities(value: PublicIdentity[], websitePeopleEnabled = true) {
  peopleEnabled = websitePeopleEnabled;
  entries.clear();
  for (const entry of value) for (const key of [entry.key, entry.id, ...entry.aliases]) entries.set(`${entry.kind}:${key}`, entry);
}
export function websitePeopleAvailable() {
  return peopleEnabled;
}
export function resolveIdentity(kind: PublicIdentity["kind"], key: string) {
  return entries.get(`${kind}:${key}`);
}
export function entityPath(kind: PublicIdentity["kind"], key: string) {
  return resolveIdentity(kind, key)?.path;
}
