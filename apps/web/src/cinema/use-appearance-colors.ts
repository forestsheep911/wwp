export interface AppearanceColors {
  accent300: string;
  accent400: string;
  accent500: string;
  work: string;
  background: string;
  label: string;
  muted: string;
  grid: string;
}

// Canvas renderers do not resolve CSS variables, and their color parsers may not
// support Tailwind's oklch values. Let the browser convert them to sRGB first.
function canvasColor(value: string, fallback: string, context: CanvasRenderingContext2D | null) {
  if (!context) return value || fallback;
  try {
    context.clearRect(0, 0, 1, 1);
    context.fillStyle = fallback;
    context.fillStyle = value || fallback;
    context.fillRect(0, 0, 1, 1);
    const [red, green, blue, alpha] = context.getImageData(0, 0, 1, 1).data;
    return `rgba(${red}, ${green}, ${blue}, ${alpha / 255})`;
  } catch {
    return value || fallback;
  }
}

export function readAppearanceColors(root = document.documentElement): AppearanceColors {
  const style = getComputedStyle(root);
  const light = root.dataset.theme === "light";
  const canvas = root.ownerDocument.createElement("canvas");
  canvas.width = canvas.height = 1;
  const context = canvas.getContext("2d", { willReadFrequently: true });
  const color = (name: string, fallback: string) => canvasColor(style.getPropertyValue(name).trim(), fallback, context);
  return {
    accent300: color("--color-emerald-300", "#6ee7b7"),
    accent400: color("--color-emerald-400", "#34d399"),
    accent500: color("--color-emerald-500", "#10b981"),
    work: color("--chart-3", "#fcd34d"),
    background: color("--page-background", style.getPropertyValue("--skin-page-background").trim() || (light ? "#f8fafc" : "#020617")),
    label: color("--chart-label", light ? "#334155" : "#cbd5e1"),
    muted: color("--chart-muted", "#64748b"),
    grid: color("--chart-grid", light ? "#cbd5e1" : "#1e293b")
  };
}

export function observeAppearanceColors(onChange: (colors: AppearanceColors) => void, root = document.documentElement) {
  let previous = "";
  const update = () => {
    const colors = readAppearanceColors(root);
    const key = JSON.stringify(colors);
    if (key === previous) return;
    previous = key;
    onChange(colors);
  };
  const observer = new MutationObserver(update);
  observer.observe(root, { attributes: true, attributeFilter: ["data-theme", "data-skin"] });
  update();
  return () => observer.disconnect();
}
