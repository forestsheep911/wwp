import { useEffect } from "react";
import { wakeBackend } from "../api";
import { startSharedServiceWakeProbe } from "./service-wake";

// Returning to a tab must never interrupt browsing, even if the probe fails.
export function useBackgroundWake(enabled: boolean) {
  useEffect(() => {
    if (!enabled) return;
    function probe() {
      if (document.visibilityState === "visible") void startSharedServiceWakeProbe(wakeBackend);
    }
    window.addEventListener("focus", probe);
    document.addEventListener("visibilitychange", probe);
    return () => {
      window.removeEventListener("focus", probe);
      document.removeEventListener("visibilitychange", probe);
    };
  }, [enabled]);
}
