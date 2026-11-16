import { readJsonStorage, themeStorageKey, writeJsonStorage } from "./storage";
import type { AppTheme } from "./types";

export const skinStorageKey = "wwpdw-skin";

export const skinOptions = [
  { id: "emerald", label: "翡翠绿", description: "清爽明快的经典配色", swatches: ["#34d399", "#102622", "#d1fae5"] },
  { id: "ocean", label: "深海蓝", description: "安静通透的海蓝色调", swatches: ["#38bdf8", "#0b2038", "#e0f2fe"] },
  { id: "violet", label: "暮光紫", description: "柔和沉静的紫色氛围", swatches: ["#c4b5fd", "#241a38", "#ede9fe"] },
  { id: "amber", label: "琥珀金", description: "温暖复古的胶片色调", swatches: ["#fbbf24", "#2a2016", "#fef3c7"] },
  { id: "rose", label: "玫瑰红", description: "轻柔温润的玫瑰色调", swatches: ["#fda4af", "#301a25", "#ffe4e6"] }
] as const;

export type AppSkin = typeof skinOptions[number]["id"];

export function readStoredAppearance(): { theme: AppTheme; skin: AppSkin } {
  const theme = readJsonStorage<unknown>(themeStorageKey, "dark");
  const skin = readJsonStorage<unknown>(skinStorageKey, "emerald");
  return {
    theme: theme === "light" ? "light" : "dark",
    skin: skinOptions.some(option => option.id === skin) ? skin as AppSkin : "emerald"
  };
}

export function applyAppearance(theme: AppTheme, skin: AppSkin) {
  document.documentElement.dataset.theme = theme;
  document.documentElement.dataset.skin = skin;
  document.documentElement.style.colorScheme = theme;
  const background = getComputedStyle(document.documentElement).getPropertyValue("--page-background").trim();
  if (background) document.querySelector('meta[name="theme-color"]')?.setAttribute("content", background);
}

export function saveAppearance(theme: AppTheme, skin: AppSkin) {
  // Restricted or full browser storage must not prevent an in-memory skin change.
  for (const [key, value] of [[themeStorageKey, theme], [skinStorageKey, skin]]) {
    try { writeJsonStorage(key, value); } catch { /* The current page still uses the selected appearance. */ }
  }
}
