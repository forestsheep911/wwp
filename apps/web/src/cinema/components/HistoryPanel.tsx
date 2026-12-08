import { History, Play } from "lucide-react";
import type { SearchResult } from "@wwpdw/shared";
import { Button } from "../../components/ui/button";
import { Card, CardContent } from "../../components/ui/card";
import {
  formatBytes,
  formatLongDate
} from "../format";
import { copy } from "../i18n";
import type { PlaybackHistoryEntry } from "../types";
import { EmptyState } from "./EmptyState";

export function HistoryPanel({
  items,
  onClear,
  onPlay
}: {
  items: PlaybackHistoryEntry[];
  onClear: () => void;
  onPlay: (assetKey: string, result?: SearchResult) => void;
}) {
  if (items.length === 0) {
    return <EmptyState icon={<History className="h-5 w-5" />} title={copy.history.empty} />;
  }

  return (
    <div className="grid gap-3">
      <div className="grid gap-2 sm:flex sm:justify-end">
        <Button className="w-full sm:w-auto" type="button" variant="outline" size="sm" onClick={onClear}>
          {copy.history.clear}
        </Button>
      </div>
      {items.map((item) => (
        <Card key={`${item.assetKey}-${item.playedAt}`} className="rounded-xl sm:rounded-lg">
          <CardContent className="grid gap-3 p-4 sm:flex sm:items-center sm:justify-between sm:gap-4">
            <div className="min-w-0">
              <p className="truncate font-semibold text-slate-50">{item.title}</p>
              <p className="mt-1 text-sm leading-6 text-slate-400 sm:leading-normal">
                {formatLongDate(item.playedAt)} / {item.contentType ?? copy.common.unknown} / {formatBytes(item.contentLength)}
              </p>
            </div>
            <div className="grid gap-2 sm:flex">
              <Button className="w-full sm:w-auto" type="button" size="sm" onClick={() => onPlay(item.assetKey, item.result)}>
                <Play className="h-4 w-4" />
                {copy.watchlist.play}
              </Button>
            </div>
          </CardContent>
        </Card>
      ))}
    </div>
  );
}
