import type { PersonCatalogState } from "@wwpdw/shared";

/** API consumers only read this shared snapshot; never mutate it. */
export function createPersonCatalogReader(
  load: () => Promise<PersonCatalogState>,
  ttlMs = 60_000,
  now = Date.now
) {
  let snapshot: PersonCatalogState | undefined;
  let expiresAt = 0;
  let pending: Promise<PersonCatalogState> | undefined;
  return {
    getState(): Promise<PersonCatalogState> {
      if (snapshot && now() < expiresAt) return Promise.resolve(snapshot);
      if (pending) return pending;
      // Release the old catalog before loading its replacement. Concurrent
      // person/profile/works requests must not each parse the full catalog.
      snapshot = undefined;
      pending = Promise.resolve().then(load).then(state => {
        snapshot = state;
        expiresAt = now() + ttlMs;
        return state;
      }).finally(() => { pending = undefined; });
      return pending;
    }
  };
}
