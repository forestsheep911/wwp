import { useMemo, useState, type MouseEvent, type ReactNode } from "react";
import { Database, Film, Loader2, Play, RefreshCw, SlidersHorizontal, Star } from "lucide-react";
import type { MediaVariant, SearchResult } from "@wwpdw/shared";
import { Badge } from "../../components/ui/badge";
import { Button } from "../../components/ui/button";
import { PosterImage } from "./PosterImage";
import { calculateCompositeRatingForResult } from "../composite-rating";
import { followInternalLink } from "../internal-link";
import {
  bestSummary,
  directorLine,
  availabilityLabel,
  primaryFilmTitle,
  metadataLine,
  variantSpecText,
  visibleTags
} from "../format";
import { genreBadgeClass } from "../genre-style";
import { copy } from "../i18n";
import type { ResultWithCache } from "../types";
import { EmptyState } from "./EmptyState";

type WatchCategory = "all" | "movie" | "tv";
type WatchSort = "latest" | "rating";
type WatchType = "all" | "action" | "comedy" | "romance" | "scifi" | "crime" | "adventure" | "horror" | "animation" | "war" | "mystery" | "disaster" | "documentary";
type WatchRegion = "all" | "mainland" | "hongkong" | "taiwan" | "usa" | "japan" | "korea" | "uk" | "france" | "germany" | "italy" | "india" | "other";
type WatchYear = "all" | "2020s" | "2010s" | "2000s" | "90s" | "80s" | "earlier";

interface WatchCandidate {
  result: ResultWithCache;
  variant: MediaVariant;
}

const sortOptions: Array<{ id: WatchSort; label: string }> = [
  { id: "latest", label: copy.watchlist.sort.latest },
  { id: "rating", label: copy.watchlist.sort.rating }
];

const categoryOptions: Array<{ id: WatchCategory; label: string }> = [
  { id: "all", label: copy.watchlist.categories.all },
  { id: "movie", label: copy.watchlist.categories.movie },
  { id: "tv", label: copy.watchlist.categories.tv }
];

const typeOptions: Array<{ id: WatchType; label: string; aliases?: string[] }> = [
  { id: "all", label: copy.watchlist.all },
  { id: "action", label: "动作", aliases: ["动作", "action"] },
  { id: "comedy", label: "喜剧", aliases: ["喜剧", "comedy"] },
  { id: "romance", label: "爱情", aliases: ["爱情", "浪漫", "romance"] },
  { id: "scifi", label: "科幻", aliases: ["科幻", "sci-fi", "science fiction"] },
  { id: "crime", label: "犯罪", aliases: ["犯罪", "crime"] },
  { id: "adventure", label: "冒险", aliases: ["冒险", "adventure"] },
  { id: "horror", label: "恐怖", aliases: ["恐怖", "horror"] },
  { id: "animation", label: "动画", aliases: ["动画", "動畫", "animation", "anime"] },
  { id: "war", label: "战争", aliases: ["战争", "war"] },
  { id: "mystery", label: "悬疑", aliases: ["悬疑", "mystery", "suspense"] },
  { id: "disaster", label: "灾难", aliases: ["灾难", "disaster"] },
  { id: "documentary", label: "纪录片", aliases: ["纪录", "纪录片", "documentary"] }
];

const regionOptions: Array<{ id: WatchRegion; label: string; aliases?: string[] }> = [
  { id: "all", label: copy.watchlist.all },
  { id: "mainland", label: "中国大陆", aliases: ["中国大陆", "大陆", "china", "prc"] },
  { id: "hongkong", label: "中国香港", aliases: ["中国香港", "香港", "hong kong"] },
  { id: "taiwan", label: "中国台湾", aliases: ["中国台湾", "台湾", "taiwan"] },
  { id: "usa", label: "美国", aliases: ["美国", "usa", "united states"] },
  { id: "japan", label: "日本", aliases: ["日本", "japan"] },
  { id: "korea", label: "韩国", aliases: ["韩国", "south korea", "korea"] },
  { id: "uk", label: "英国", aliases: ["英国", "uk", "united kingdom"] },
  { id: "france", label: "法国", aliases: ["法国", "france"] },
  { id: "germany", label: "德国", aliases: ["德国", "germany"] },
  { id: "italy", label: "意大利", aliases: ["意大利", "italy"] },
  { id: "india", label: "印度", aliases: ["印度", "india"] },
  { id: "other", label: "其他" }
];

const yearOptions: Array<{ id: WatchYear; label: string }> = [
  { id: "all", label: copy.watchlist.all },
  { id: "2020s", label: "2020s" },
  { id: "2010s", label: "2010s" },
  { id: "2000s", label: "2000s" },
  { id: "90s", label: "90年代" },
  { id: "80s", label: "80年代" },
  { id: "earlier", label: "更早" }
];

export function WatchlistPanel({
  browseHasMore,
  browseLoading,
  browseLoadingMore,
  browseResults,
  favoriteAssetKeys,
  onLoadMore,
  onRefresh,
  onToggleFavorite,
  onOpenDetail,
  getDetailHref,
  onSelect
}: {
  browseHasMore: boolean;
  browseLoading: boolean;
  browseLoadingMore: boolean;
  browseResults: ResultWithCache[];
  favoriteAssetKeys: Set<string>;
  onLoadMore: () => void;
  onRefresh: () => void;
  onToggleFavorite: (result: ResultWithCache) => void;
  onOpenDetail: (result: ResultWithCache) => void;
  getDetailHref: (result: ResultWithCache) => string;
  onSelect: (result: ResultWithCache, variant: MediaVariant) => void;
}) {
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [activeCategory, setActiveCategory] = useState<WatchCategory>("all");
  const [activeSort, setActiveSort] = useState<WatchSort>("latest");
  const [activeType, setActiveType] = useState<WatchType>("all");
  const [activeRegion, setActiveRegion] = useState<WatchRegion>("all");
  const [activeYear, setActiveYear] = useState<WatchYear>("all");
  const candidates = useMemo(() => browseResults.flatMap((result) => {
    const variant = result.variants?.[0];
    return variant ? [{ result, variant }] : [];
  }), [browseResults]);
  const filteredCandidates = useMemo(
    () => sortCandidates(candidates.filter((candidate) => (
      matchesCategory(candidate.result, activeCategory) &&
      matchesType(candidate.result, activeType) &&
      matchesRegion(candidate.result, activeRegion) &&
      matchesYear(candidate.result, activeYear)
    )), activeSort),
    [activeCategory, activeRegion, activeSort, activeType, activeYear, candidates]
  );
  const selectedFilters = [
    activeCategory !== "all" && categoryOptions.find(item => item.id === activeCategory)?.label,
    activeType !== "all" && typeOptions.find(item => item.id === activeType)?.label,
    activeRegion !== "all" && regionOptions.find(item => item.id === activeRegion)?.label,
    activeYear !== "all" && yearOptions.find(item => item.id === activeYear)?.label
  ].filter(Boolean);
  const initialLoading = browseLoading && browseResults.length === 0;

  if (initialLoading) {
    return <EmptyState icon={<Loader2 className="h-5 w-5 animate-spin" />} title={copy.watchlist.loadingCatalog} />;
  }

  if (browseResults.length === 0) {
    return (
      <div className="grid gap-3">
        <div className="grid gap-2 sm:flex sm:justify-end">
          <Button className="w-full sm:w-auto" type="button" variant="outline" size="sm" onClick={onRefresh} disabled={browseLoading}>
            <RefreshCw className={`h-4 w-4 ${browseLoading ? "animate-spin" : ""}`} />
            {copy.watchlist.refresh}
          </Button>
        </div>
        <EmptyState icon={<Database className="h-5 w-5" />} title={copy.watchlist.empty} />
      </div>
    );
  }

  return (
    <section className="grid gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex gap-1" role="group" aria-label={copy.watchlist.rows.sort}>
          {sortOptions.map(option => (
            <FilterButton key={option.id} active={activeSort === option.id} onClick={() => setActiveSort(option.id)}>
              {option.label}
            </FilterButton>
          ))}
        </div>
        <div className="flex items-center gap-1">
          <Button type="button" variant="outline" aria-expanded={filtersOpen} aria-controls="discover-filters"
            onClick={() => setFiltersOpen(!filtersOpen)}>
            <SlidersHorizontal size={16} />
            {filtersOpen ? "收起" : "筛选"}{selectedFilters.length || ""}
          </Button>
          <Button type="button" variant="ghost" size="icon" onClick={onRefresh}
            aria-label={copy.common.refresh} disabled={browseLoading || browseLoadingMore}>
            <RefreshCw className={browseLoading || browseLoadingMore ? "animate-spin" : ""} size={16} />
          </Button>
        </div>
      </div>
      <div id="discover-filters" hidden={!filtersOpen} className="grid gap-3 rounded-xl border border-slate-800 p-3">
        <FilterRow label={copy.watchlist.rows.category}>
          {categoryOptions.map((option) => (
            <FilterButton key={option.id} active={activeCategory === option.id} onClick={() => setActiveCategory(option.id)}>
              {option.label}
            </FilterButton>
          ))}
        </FilterRow>
        <FilterRow label={copy.watchlist.rows.type}>
          {typeOptions.map((option) => (
            <FilterButton key={option.id} active={activeType === option.id} onClick={() => setActiveType(option.id)}>
              {option.label}
            </FilterButton>
          ))}
        </FilterRow>
        <FilterRow label={copy.watchlist.rows.region}>
          {regionOptions.map((option) => (
            <FilterButton key={option.id} active={activeRegion === option.id} onClick={() => setActiveRegion(option.id)}>
              {option.label}
            </FilterButton>
          ))}
        </FilterRow>
        <FilterRow label={copy.watchlist.rows.year}>
          {yearOptions.map((option) => (
            <FilterButton key={option.id} active={activeYear === option.id} onClick={() => setActiveYear(option.id)}>
              {option.label}
            </FilterButton>
          ))}
        </FilterRow>
      </div>

      <div className="flex flex-wrap items-center gap-x-3 text-sm text-slate-400" aria-live="polite">
        <span>{selectedFilters.length ? copy.watchlist.matched(filteredCandidates.length) : copy.watchlist.available(candidates.length)}</span>
        {selectedFilters.length > 0 && <>
          <span>{selectedFilters.join(" · ")}</span>
          <Button size="sm" variant="ghost" className="text-emerald-300" onClick={() => {
            setActiveCategory("all");
            setActiveType("all");
            setActiveRegion("all");
            setActiveYear("all");
          }}>清除筛选</Button>
        </>}
      </div>
      {filteredCandidates.length === 0 ? (
        <EmptyState icon={<Film className="h-5 w-5" />} title={copy.watchlist.emptyFilter} />
      ) : (
        <div className="grid gap-3 xl:grid-cols-2">
          {filteredCandidates.map((candidate) => (
            <WatchCandidateCard
              candidate={candidate}
              favorite={favoriteAssetKeys.has(candidate.result.assetKey)}
              key={candidate.result.assetKey}
              onToggleFavorite={onToggleFavorite}
              getDetailHref={getDetailHref}
              onOpenDetail={onOpenDetail}
              onSelect={onSelect}
            />
          ))}
        </div>
      )}

      {browseHasMore ? (
        <div className="grid gap-2 pt-1 sm:flex sm:justify-center">
          <Button className="w-full sm:w-auto" type="button" variant="outline" onClick={onLoadMore} disabled={browseLoadingMore}>
            {browseLoadingMore ? <Loader2 className="h-4 w-4 animate-spin" /> : <Database className="h-4 w-4" />}
            {copy.watchlist.loadMore}
          </Button>
        </div>
      ) : null}
    </section>
  );
}

function FilterRow({ children, label }: { children: ReactNode; label: string }) {
  return (
    <div className="grid min-w-0 gap-2 md:grid-cols-[4rem_minmax(0,1fr)] md:items-start">
      <div className="flex items-center gap-1.5 pt-1 text-sm font-bold text-emerald-300">
        <SlidersHorizontal className="h-3.5 w-3.5" />
        {label}
      </div>
      <div className="flex flex-wrap gap-1">{children}</div>
    </div>
  );
}

function FilterButton({ active, children, onClick }: { active: boolean; children: ReactNode; onClick: () => void }) {
  return (
    <Button aria-pressed={active} className="min-h-11 flex-none rounded-lg px-3 aria-pressed:bg-emerald-400/15 aria-pressed:text-emerald-300" type="button" size="sm" variant={active ? "secondary" : "ghost"} onClick={onClick}>
      {children}
    </Button>
  );
}

function sortCandidates(candidates: WatchCandidate[], sort: WatchSort) {
  const sorted = [...candidates];
  sorted.sort((left, right) => {
    if (sort === "rating") {
      return numericRating(right.result) - numericRating(left.result) || resultTime(right.result) - resultTime(left.result);
    }

    return resultTime(right.result) - resultTime(left.result);
  });
  return sorted;
}

function matchesCategory(result: SearchResult, category: WatchCategory) {
  if (category === "all") {
    return true;
  }

  return resultCategory(result) === category;
}

function matchesType(result: SearchResult, type: WatchType) {
  if (type === "all") {
    return true;
  }

  const option = typeOptions.find((item) => item.id === type);
  return option?.aliases?.some((alias) => genreText(result).includes(alias.toLowerCase())) ?? false;
}

function resultCategory(result: SearchResult): Exclude<WatchCategory, "all"> {
  const kind = result.metadata?.work?.kind ?? result.metadata?.kind;
  if (kind === "series" || kind === "season" || kind === "episode") {
    return "tv";
  }
  if (kind === "movie" || kind === "short" || kind === "special") {
    return "movie";
  }

  const type = [
    result.metadata?.type,
    result.metadata?.external?.omdb?.type,
    result.metadata?.display?.subtitle,
    result.metadata?.work?.display?.subtitle,
    result.title
  ].filter(Boolean).join(" ").toLowerCase();
  if (/series|season|episode|tv|mini[-\s]?series|剧集|电视剧|迷你剧|番剧/.test(type)) {
    return "tv";
  }
  return "movie";
}

function matchesRegion(result: SearchResult, region: WatchRegion) {
  if (region === "all") {
    return true;
  }

  const text = countryText(result);
  if (region === "other") {
    return !regionOptions.some((option) => option.id !== "all" && option.id !== "other" && option.aliases?.some((alias) => text.includes(alias.toLowerCase())));
  }

  const option = regionOptions.find((item) => item.id === region);
  return option?.aliases?.some((alias) => text.includes(alias.toLowerCase())) ?? false;
}

function matchesYear(result: SearchResult, yearFilter: WatchYear) {
  if (yearFilter === "all") {
    return true;
  }

  const year = releaseYear(result);
  if (!year) {
    return false;
  }

  if (yearFilter === "2020s") {
    return year >= 2020;
  }
  if (yearFilter === "2010s") {
    return year >= 2010 && year <= 2019;
  }
  if (yearFilter === "2000s") {
    return year >= 2000 && year <= 2009;
  }
  if (yearFilter === "90s") {
    return year >= 1990 && year <= 1999;
  }
  if (yearFilter === "80s") {
    return year >= 1980 && year <= 1989;
  }
  return year < 1980;
}

function genreText(result: SearchResult) {
  return [
    result.metadata?.genres?.join(" "),
    result.metadata?.work?.genres?.join(" "),
    result.metadata?.external?.omdb?.genres?.join(" "),
    result.metadata?.type,
    result.metadata?.kind,
    result.metadata?.work?.kind
  ].filter(Boolean).join(" ").toLowerCase();
}

function countryText(result: SearchResult) {
  return [
    result.metadata?.work?.release?.countries?.join(" "),
    result.metadata?.work?.countries?.join(" "),
    result.metadata?.release?.countries?.join(" "),
    result.metadata?.external?.omdb?.countries?.join(" ")
  ].filter(Boolean).join(" ").toLowerCase();
}

function releaseYear(result: SearchResult) {
  const value = [
    result.metadata?.year,
    result.metadata?.release?.year,
    result.metadata?.work?.release?.year,
    result.metadata?.external?.omdb?.year,
    result.metadata?.releaseDate
  ].find(Boolean);
  const year = value?.match(/\b(19|20)\d{2}\b/)?.[0];
  return year ? Number.parseInt(year, 10) : undefined;
}

function resultTime(result: SearchResult) {
  const year = releaseYear(result);
  return Math.max(timestamp(result.updatedAt), year ? timestamp(`${year}-01-01`) : 0);
}

function numericRating(result: SearchResult) {
  return calculateCompositeRatingForResult(result)?.score ?? 0;
}

function timestamp(value?: string) {
  if (!value) {
    return 0;
  }

  const time = new Date(value).getTime();
  return Number.isNaN(time) ? 0 : time;
}

function WatchCandidateCard({
  candidate,
  favorite,
  onToggleFavorite,
  onOpenDetail,
  getDetailHref,
  onSelect
}: {
  candidate: WatchCandidate;
  favorite: boolean;
  onToggleFavorite: (result: ResultWithCache) => void;
  onOpenDetail: (result: ResultWithCache) => void;
  getDetailHref: (result: ResultWithCache) => string;
  onSelect: (result: ResultWithCache, variant: MediaVariant) => void;
}) {
  const { result, variant } = candidate;
  const tags = [
    ...visibleTags(result.metadata?.genres),
    ...visibleTags(result.metadata?.work?.genres)
  ].filter((tag, index, tags) => tags.indexOf(tag) === index).slice(0, 4);
  const score = calculateCompositeRatingForResult(result)?.score;
  const summary = bestSummary(result);
  const multiple = (result.variants?.length ?? 0) > 1;
  const link = {
    href: getDetailHref(result),
    onClick: (event: MouseEvent<HTMLAnchorElement>) => followInternalLink(event, () => onOpenDetail(result))
  };

  return (
    <article className="grid min-w-0 grid-cols-[28%_minmax(0,1fr)] items-start gap-3 rounded-xl bg-slate-900 p-3 sm:grid-cols-[116px_minmax(0,1fr)] sm:gap-4 sm:p-4">
      <a {...link} aria-label={result.title} className="relative aspect-[2/3] overflow-hidden rounded-lg bg-slate-800">
        <PosterImage result={result} alt="" className="h-full w-full object-cover" />
      </a>
      <div className="grid min-w-0 gap-2">
        <div className="flex items-start justify-between gap-1">
          <div className="min-w-0">
            <h3 className="line-clamp-2 font-semibold leading-6">
              <a {...link} className="hover:text-emerald-300">{primaryFilmTitle(result)}</a>
            </h3>
            <p className="mt-1 text-xs text-slate-400">{metadataLine(result)}</p>
          </div>
          <Button type="button" size="icon" variant="ghost" className="-mr-1 -mt-1 shrink-0" aria-pressed={favorite}
            onClick={() => onToggleFavorite(result)} aria-label={favorite ? copy.favorites.unfavorite : copy.favorites.favorite}>
            <Star className={favorite ? "fill-amber-300 text-amber-300" : "text-slate-400"} />
          </Button>
        </div>
        <div className="flex flex-wrap items-center gap-2 text-xs">
          {score !== undefined && <span className="font-semibold text-emerald-300">综合 {score} / 100</span>}
          {tags.slice(0, 2).map(tag => <Badge className={genreBadgeClass(tag)} key={tag} variant="secondary">{tag}</Badge>)}
        </div>
        {directorLine(result) && <p className="hidden truncate text-xs text-slate-400 sm:block">{copy.library.director(directorLine(result))}</p>}
        {summary && summary !== copy.library.missingSummary && <p className="line-clamp-2 text-sm leading-5 text-slate-400">{summary}</p>}
        <div className="flex flex-wrap items-center justify-between gap-2">
          <span className="text-xs text-slate-400">{multiple ? availabilityLabel(result.variants) : variantSpecText(result.title, variant, { compact: true })}</span>
          {multiple
            ? <Button asChild size="sm" variant="secondary"><a {...link}>查看详情</a></Button>
            : <Button size="sm" variant="secondary" onClick={() => onSelect(result, variant)}><Play size={14} />播放</Button>}
        </div>
      </div>
    </article>
  );
}
