export const historyStorageKey = "wwpdw-playback-history";
export const favoriteStorageKey = "wwpdw-favorites";
export const themeStorageKey = "wwpdw-theme";

export function memberScopedStorageKey(key: string, memberId?: string) {
  return memberId ? `${key}:${memberId}` : key;
}

export function readJsonStorage<T>(key: string, fallback: T): T {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : fallback;
  } catch {
    return fallback;
  }
}

// Browser preferences and caches are optional; callers retain their in-memory
// state when persistence is blocked, full or cannot serialize the supplied value.
export function writeJsonStorage<T>(key: string, value: T): boolean {
  try {
    const serialized = JSON.stringify(value);
    if (serialized === undefined) return false;
    localStorage.setItem(key, serialized);
    return true;
  } catch {
    return false;
  }
}
