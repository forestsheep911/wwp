import { Search } from "lucide-react";
import { copy } from "../i18n";

export function DiscoverSearchHero({ onOpenSearch }: { onOpenSearch: () => void }) {
  return (
    <header className="flex items-center justify-between gap-3">
      <h1 className="text-xl font-bold sm:text-2xl">{copy.watchlist.title}</h1>
      <button type="button" onClick={onOpenSearch}
        className="flex min-h-11 items-center gap-2 rounded-lg bg-slate-900 px-3 text-sm text-slate-300 lg:hidden">
        <Search className="h-4 w-4" aria-hidden="true" />
        搜索全库
      </button>
    </header>
  );
}
