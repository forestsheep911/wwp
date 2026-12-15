import { useEffect, useState, type ComponentProps } from "react";
import type { SearchResult } from "@wwpdw/shared";
import { readSession, writeSession, forgetSession } from "../session-state";
import { browseAssets, isUnauthorizedError, transientFailure } from "../../api";
import { catalogSnapshot } from "../catalog-cache";
import { browseCacheTtlMs } from "../browse-cache";
import { HomePage } from "./HomePage";

const dayMs = 24 * 60 * 60 * 1000;
const shanghaiOffsetMs = 8 * 60 * 60 * 1000;

function homeDay(now = Date.now()) {
  return new Date(now + shanghaiOffsetMs).toISOString().slice(0, 10);
}

type Feed = { kind: "loading" } | { kind: "ready"; items: SearchResult[] } | { kind: "error" };

export function HomeFeed({ scope, onUnauthorized, workHref, onOpenWork, onBrowse }: {
  scope: string;
  onUnauthorized: () => void;
  workHref: (result: SearchResult) => string;
  onOpenWork: (result: SearchResult) => void;
  onBrowse: ComponentProps<typeof HomePage>["onBrowse"];
}) {
  const [feed, setFeed] = useState<Feed>({ kind: "loading" });
  const [attempt, setAttempt] = useState(0);
  const [day, setDay] = useState(homeDay);

  useEffect(() => {
    const updateDay = () => setDay(homeDay());
    const nextMidnight = new Date(`${day}T00:00:00+08:00`).getTime() + dayMs;
    const timer = window.setTimeout(updateDay, Math.max(0, nextMidnight - Date.now()));
    document.addEventListener("visibilitychange", updateDay);
    return () => {
      window.clearTimeout(timer);
      document.removeEventListener("visibilitychange", updateDay);
    };
  }, [day]);

  useEffect(() => {
    const controller = new AbortController();
    const key = `home:${scope}:${day}`;
    const saved = readSession<SearchResult[] | undefined>(key, undefined, browseCacheTtlMs);
    setFeed(saved ? { kind: "ready", items: saved } : { kind: "loading" });
    void browseAssets(24, 0, { mode: "random", seed: `home-${day}`, signal: controller.signal }).then(
      ({ results }) => {
        if (controller.signal.aborted) return;
        writeSession(key, results.map(catalogSnapshot));
        setFeed({ kind: "ready", items: results });
      },
      error => {
        if (controller.signal.aborted || (saved && transientFailure(error))) return;
        forgetSession(key);
        if (isUnauthorizedError(error)) return onUnauthorized();
        setFeed({ kind: "error" });
      }
    );
    return () => controller.abort();
  }, [attempt, day, scope]);

  const items = feed.kind === "ready" ? feed.items : [];
  return <HomePage
    key={day}
    items={items}
    loading={feed.kind === "loading"}
    error={feed.kind === "error" ? "推荐暂时加载失败。" : ""}
    onRetry={() => { setFeed({ kind: "loading" }); setAttempt(value => value + 1); }}
    workHref={key => {
      const result = items.find(item => item.assetKey === key);
      return result ? workHref(result) : "/library";
    }}
    onOpenWork={key => {
      const result = items.find(item => item.assetKey === key);
      if (result) onOpenWork(result);
    }}
    onBrowse={onBrowse}
  />;
}
