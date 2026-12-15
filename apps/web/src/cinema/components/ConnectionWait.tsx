import { useEffect, useState } from "react";
import { copy } from "../i18n";
import { ServiceWakeDialog } from "./ServiceWakeDialog";

export function ConnectionWait({ onCancel }: { onCancel?: () => void }) {
  const [stage, setStage] = useState<"silent" | "hint" | "dialog">("silent");
  useEffect(() => {
    const hint = window.setTimeout(() => setStage("hint"), 3000);
    const dialog = window.setTimeout(() => setStage("dialog"), 8000);
    return () => {
      window.clearTimeout(hint);
      window.clearTimeout(dialog);
    };
  }, []);
  if (stage === "silent") return null;
  if (stage === "hint") return (
    <div role="status" className="pointer-events-none fixed inset-x-0 top-0 z-50 bg-slate-900/95 py-2 text-center text-sm text-slate-100">
      {copy.access.wake.title}
    </div>
  );
  return <ServiceWakeDialog open dismissible={Boolean(onCancel)} onOpenChange={open => { if (!open) onCancel?.(); }} />;
}
