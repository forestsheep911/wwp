import { readSession, writeSession } from "../session-state";
import { historyEntryKey } from "../navigation";
import { useState } from "react";
import { CheckCircle2, Eye, Play, Star } from "lucide-react";
import type { CacheAsset, CreditPolicyResponse, MediaVariant } from "@wwpdw/shared";
import { Badge } from "../../components/ui/badge";
import { Button } from "../../components/ui/button";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "../../components/ui/tabs";
import {
  bestSummary,
  directorLine,
  formatBytes,
  formatDateTime,
  metadataLine,
  titleInitial,
  variantHasSizeMetadata,
  variantSpecText,
  visibleTags
} from "../format";
import { genreBadgeClass } from "../genre-style";
import { copy } from "../i18n";
import type { CollectionMark, FavoriteEntry, ResultWithCache } from "../types";
import { EmptyState } from "./EmptyState";
import { PosterImage } from "./PosterImage";
import { shouldOpenDetailInCurrentTab } from "../detail-link";

interface FavoriteCandidate {
  entry: FavoriteEntry;
  result: ResultWithCache;
  variant?: MediaVariant;
  ready: boolean;
}

const favoriteSections: Array<{
  mark: CollectionMark;
  icon: typeof Star;
  className: string;
}> = [
  { mark: "wantToWatch", icon: Eye, className: "text-sky-200" },
  { mark: "watching", icon: Play, className: "text-sky-200" },
  { mark: "watched", icon: CheckCircle2, className: "text-emerald-200" }
];

export function FavoritesPanel({
  cachedAssets,
  creditPolicy,
  favorites,
  getDetailHref,
  onOpenDetail,
  onRemove,
  onSelect
}: {
  cachedAssets: CacheAsset[];
  creditPolicy: CreditPolicyResponse;
  favorites: FavoriteEntry[];
  getDetailHref: (result: ResultWithCache) => string;
  onOpenDetail: (result: ResultWithCache) => void;
  onRemove: (assetKey: string, mark: CollectionMark) => void;
  onSelect: (result: ResultWithCache, variant: MediaVariant) => void;
}) {
  const cachedByAssetKey = new Map(cachedAssets.map((asset) => [asset.assetKey, asset]));
  const sections = favoriteSections.map((section) => ({
    ...section,
    candidates: favorites
      .filter((entry) => markTimestamp(entry, section.mark))
      .map((entry) => hydrateFavorite(entry, cachedByAssetKey))
  }));
  const defaultSection = sections.find((section) => section.candidates.length > 0)?.mark ?? "wantToWatch";

  const [activeSection, setActiveSection] = useState(() => readSession<string>("favorites-section", defaultSection));
  const [query, setQuery] = useState(() => readSession<string>("favorites-query", ""));
  const [sort, setSort] = useState(() => readSession<string>("favorites-sort", "newest"));
  const shownSections = sections.map(section => ({ ...section, candidates: section.candidates.filter(candidate => !query.trim() || [candidate.result.title,  ...(candidate.result.metadata?.genres ?? [])].join(" ").toLocaleLowerCase().includes(query.trim().toLocaleLowerCase())).sort((a, b) => { const delta = (markTimestamp(b.entry, section.mark) ?? b.entry.addedAt).localeCompare(markTimestamp(a.entry, section.mark) ?? a.entry.addedAt); return sort === "oldest" ? -delta : delta; }) }));

  if (favorites.length === 0) {
    return (
      <div className="grid gap-3">
        <EmptyState
          icon={<Star className="h-5 w-5" />}
          title={copy.favorites.empty}
          description={copy.favorites.emptyHint}
        />
      </div>
    );
  }

  return (
    <section className="cinema-collection min-w-0">
      <div className="grid min-w-0 gap-4 rounded-xl border border-slate-800 bg-slate-950/70 p-3 shadow-2xl shadow-black/20 sm:rounded-lg sm:p-4">
        <div className="min-w-0">
          <h2 className="text-2xl font-semibold leading-tight text-slate-50">{copy.favorites.title}</h2>
          <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-400">想看、在看和看过的作品，都在这里。</p>
        </div>

        <Tabs className="min-w-0" value={activeSection} onValueChange={value => { setActiveSection(value); writeSession("favorites-section", value); }}>
          <TabsList className="grid w-full min-w-0 grid-cols-3 rounded-xl bg-slate-950/72 sm:flex sm:w-fit sm:rounded-md">
            {sections.map((section) => {
              const Icon = section.icon;
              return (
                <TabsTrigger
                  className="min-h-11 min-w-0 flex-wrap gap-1 rounded-lg px-1 text-xs data-[state=active]:bg-emerald-400 data-[state=active]:text-slate-950 sm:px-3 sm:text-sm sm:rounded-md"
                  key={section.mark}
                  value={section.mark}
                >
                  <Icon className={`hidden h-4 w-4 sm:block ${section.className}`} />
                  {copy.favorites.sections[section.mark]}
                  <Badge variant="secondary">{section.candidates.length}</Badge>
                </TabsTrigger>
              );
            })}
          </TabsList>

          <div className="cinema-collection-toolbar"><input aria-label="搜索我的片单" placeholder="搜索我的片单" value={query} onChange={event => { setQuery(event.target.value); writeSession("favorites-query", event.target.value); }} /><select aria-label="片单排序" value={sort} onChange={event => { setSort(event.target.value); writeSession("favorites-sort", event.target.value); }}><option value="newest">最近标记</option><option value="oldest">最早标记</option></select></div>
          {shownSections.map((section) => (
            <TabsContent className="mt-4 min-w-0" key={section.mark} value={section.mark}>
              <FavoriteSection
                creditPolicy={creditPolicy}
                section={section}
                getDetailHref={getDetailHref}
                onOpenDetail={onOpenDetail}
                onRemove={onRemove}
                onSelect={onSelect}
              />
            </TabsContent>
          ))}
        </Tabs>
      </div>
    </section>
  );
}

function markTimestamp(entry: FavoriteEntry, mark: CollectionMark) {
  if (mark === "favorite") {
    return entry.favoriteAt;
  }
  if (mark === "wantToWatch") {
    return entry.wantToWatchAt;
  }
  if (mark === "watching") return entry.watchingAt;
  return entry.watchedAt;
}

function FavoriteSection({
  creditPolicy,
  section,
  getDetailHref,
  onOpenDetail,
  onRemove,
  onSelect
}: {
  creditPolicy: CreditPolicyResponse;
  section: (typeof favoriteSections)[number] & { candidates: FavoriteCandidate[] };
  getDetailHref: (result: ResultWithCache) => string;
  onOpenDetail: (result: ResultWithCache) => void;
  onRemove: (assetKey: string, mark: CollectionMark) => void;
  onSelect: (result: ResultWithCache, variant: MediaVariant) => void;
}) {
  const [limit, updateLimit] = useState(() => readSession(`favorites-count:${historyEntryKey()}`, 50));
  const setLimit = (update: (value: number) => number) => updateLimit(value => { const next = update(value); writeSession(`favorites-count:${historyEntryKey()}`, next); return next; });
  return (
    <div className="min-w-0">
      {section.candidates.length ? (
        <div className="grid min-w-0 gap-3">
          {section.candidates.slice(0, limit).map((candidate) => (
            <FavoriteCard
              candidate={candidate}
              creditPolicy={creditPolicy}
              key={`${section.mark}-${candidate.entry.assetKey}`}
              mark={section.mark}
              getDetailHref={getDetailHref}
              onOpenDetail={onOpenDetail}
              onRemove={onRemove}
              onSelect={onSelect}
            />
          ))}
          {section.candidates.length > limit && <Button variant="outline" onClick={()=>setLimit(count=>count+50)}>加载更多（还有 {section.candidates.length-limit} 部）</Button>}
        </div>
      ) : (
        <div className="rounded-xl border border-dashed border-slate-800 bg-slate-950/45 px-4 py-5 text-sm font-semibold text-slate-500 sm:rounded-md">
          {copy.favorites.sectionEmpty[section.mark]}
        </div>
      )}
    </div>
  );
}

function hydrateFavorite(entry: FavoriteEntry, cachedByAssetKey: Map<string, CacheAsset>): FavoriteCandidate {
  const result = entry.result;
  const variants = result.variants ?? [];
  const hydratedVariants = variants.map((variant) => ({
    ...variant,
    cache: cachedByAssetKey.get(variant.assetKey) ?? variant.cache
  }));
  const readyVariant = hydratedVariants.find((variant) => variant.cache?.status === "ready");
  const variant = readyVariant ?? hydratedVariants[0];

  return {
    entry,
    result: {
      ...result,
      cache: result.cache ?? cachedByAssetKey.get(result.assetKey),
      variants: hydratedVariants
    },
    variant,
    ready: variant?.cache?.status === "ready"
  };
}

function FavoriteCard({
  candidate,
  creditPolicy,
  mark,
  getDetailHref,
  onOpenDetail,
  onRemove,
  onSelect
}: {
  candidate: FavoriteCandidate;
  creditPolicy: CreditPolicyResponse;
  mark: CollectionMark;
  getDetailHref: (result: ResultWithCache) => string;
  onOpenDetail: (result: ResultWithCache) => void;
  onRemove: (assetKey: string, mark: CollectionMark) => void;
  onSelect: (result: ResultWithCache, variant: MediaVariant) => void;
}) {
  const { entry, result, variant, ready } = candidate;
  const unavailableLabel = result.source === "douban" ? "尚未匹配本站影片" : copy.favorites.noPlayableVariant;
  const detailLink = variant ? {
    href: getDetailHref(result),
    onClick: (event: React.MouseEvent<HTMLAnchorElement>) => {
      if (shouldOpenDetailInCurrentTab(event)) { event.preventDefault(); onOpenDetail(result); }
    }
  } : undefined;
  const tags = visibleTags(result.metadata?.genres).slice(0, 4);
  const timestamp = markTimestamp(entry, mark) ?? entry.addedAt;
  const removeLabel = mark === "favorite"
    ? copy.favorites.remove
    : mark === "wantToWatch"
      ? copy.favorites.removeWantToWatch
      : mark === "watching" ? copy.favorites.removeWatching : copy.favorites.removeWatched;
  const stampedLabel = entry.doubanImport && !entry.doubanImport.markedAt ? "豆瓣未提供标记日期" : mark === "favorite"
    ? copy.favorites.addedAt(formatDateTime(timestamp))
    : mark === "wantToWatch"
      ? copy.favorites.wantToWatchAt(formatDateTime(timestamp))
      : mark === "watching" ? copy.favorites.watchingAt(formatDateTime(timestamp)) : copy.favorites.watchedAt(formatDateTime(timestamp));

  return <article className="cinema-favorite-row">
    <a {...detailLink} aria-label={variant ? `查看${result.title}详情` : undefined} className="cinema-favorite-poster"><MoviePoster result={result} /></a>
    <div className="cinema-favorite-copy">
      <h3 className="text-base font-semibold leading-6 text-slate-100"><a {...detailLink}>{result.title}</a></h3>
      <p className="text-xs leading-5 text-slate-400">{metadataLine(result)}{tags.length ? ` · ${tags.slice(0, 2).join(" / ")}` : ""}</p>
      <p className="text-xs leading-5 text-slate-500">{stampedLabel}</p>
      {!variant ? <span className="text-xs text-amber-200">{unavailableLabel}</span> : null}
      {entry.doubanImport?.comment || entry.doubanImport?.rating != null || entry.doubanImport?.tags ? <details className="text-xs leading-5 text-slate-400"><summary className="min-h-11 cursor-pointer py-3">我的评分与短评</summary>{entry.doubanImport?.rating != null ? <p>我的评分：{entry.doubanImport.rating} / 10</p> : null}{entry.doubanImport?.comment ? <p className="whitespace-pre-wrap break-words">{entry.doubanImport.comment}</p> : null}{entry.doubanImport?.tags ? <p>我的标签：{entry.doubanImport.tags}</p> : null}</details> : null}
    </div>
    <div className="cinema-favorite-actions">
      {variant ? <><Button size="sm" variant={ready ? "default" : "secondary"} onClick={() => onSelect(result, variant)}><Play className="h-4 w-4" />{ready ? copy.watchlist.play : copy.watchlist.prepare}</Button><Button asChild size="sm" variant="ghost"><a {...detailLink}>详情</a></Button></> : null}
      <Button size="sm" variant="ghost" aria-label={removeLabel} onClick={() => onRemove(entry.assetKey, mark)}>移出</Button>
    </div>
  </article>;
}

function MoviePoster({ result }: { result: ResultWithCache }) {
  return (
    <div className="relative aspect-[2/3] overflow-hidden rounded-md bg-slate-900">
      <div className="poster-placeholder absolute inset-0 grid place-items-center text-3xl font-black">
        {titleInitial(result.title)}
      </div>
      <PosterImage
        alt={result.title}
        className="absolute inset-0 h-full w-full object-cover"
        result={result}
      />
    </div>
  );
}
