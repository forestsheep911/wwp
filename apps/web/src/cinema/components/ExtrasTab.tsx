import { useMemo, useState } from "react";
import { Clapperboard, Lock, Monitor, RefreshCw, Smartphone } from "lucide-react";
import { contentScopeDisplayLabel, expandWorkEpisodes } from "@wwpdw/shared";
import { followInternalLink } from "../internal-link";
import { bestSummary, formatDate, titleInitial, visibleTags } from "../format";
import type { ResultWithCache } from "../types";
import { Badge } from "../../components/ui/badge";
import { Button } from "../../components/ui/button";
import { EmptyState } from "./EmptyState";
import { PosterImage } from "./PosterImage";

interface ExtrasTabProps {
  results: ResultWithCache[];
  loading: boolean;
  loadingMore: boolean;
  hasMore: boolean;
  error: string;
  isAdmin: boolean;
  getDetailHref: (result: ResultWithCache) => string;
  onOpenDetail: (result: ResultWithCache) => void;
  onRefresh: () => void;
  onLoadMore: () => void;
}

const defaultRegions = ["大陆", "泰国", "日本", "韩国", "港台", "欧美", "其他"];

export function ExtrasTab({
  results,
  loading,
  loadingMore,
  hasMore,
  error,
  isAdmin,
  getDetailHref,
  onOpenDetail,
  onRefresh,
  onLoadMore
}: ExtrasTabProps) {
  const [selectedRegion, setSelectedRegion] = useState<string>("all");
  const [selectedOrientation, setSelectedOrientation] = useState<"all" | "portrait" | "landscape">("all");
  const [selectedTag, setSelectedTag] = useState<string>("all");

  const regions = useMemo(() => {
    const found = new Set<string>();
    for (const item of results) {
      const region = item.metadata?.region?.trim();
      if (region) found.add(region);
    }
    const ordered = defaultRegions.filter((region) => found.has(region));
    const custom = [...found].filter((region) => !ordered.includes(region)).sort((a, b) => a.localeCompare(b, "zh-CN"));
    return [...ordered, ...custom];
  }, [results]);

  const tags = useMemo(() => {
    const counts = new Map<string, number>();
    for (const item of results) {
      for (const tag of visibleTags(item.metadata?.genres)) {
        counts.set(tag, (counts.get(tag) ?? 0) + 1);
      }
    }
    return [...counts.entries()]
      .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0], "zh-CN"))
      .map(([tag]) => tag);
  }, [results]);

  const hasOrientationMetadata = useMemo(
    () => results.some((item) => Boolean(item.metadata?.aspectOrientation)),
    [results]
  );

  const filtered = useMemo(() => {
    return results.filter((item) => {
      if (selectedRegion !== "all") {
        if ((item.metadata?.region?.trim() || "") !== selectedRegion) return false;
      }
      if (selectedOrientation !== "all") {
        if (item.metadata?.aspectOrientation !== selectedOrientation) return false;
      }
      if (selectedTag !== "all") {
        const itemTags = visibleTags(item.metadata?.genres);
        if (!itemTags.includes(selectedTag)) return false;
      }
      return true;
    });
  }, [results, selectedRegion, selectedOrientation, selectedTag]);

  return (
    <section className="grid gap-5" aria-label="短剧片库">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold tracking-tight text-slate-50">短剧</h1>
          <p className="mt-1 text-sm text-slate-400">
            独立于主电影库的短剧专区，支持按单集精准跳播、竖屏舞台与账号权限分级展示。
          </p>
        </div>
        <Button type="button" variant="outline" size="sm" onClick={onRefresh} disabled={loading}>
          <RefreshCw className={`h-4 w-4 ${loading ? "animate-spin" : ""}`} />
          刷新
        </Button>
      </div>

      {regions.length > 0 || tags.length > 0 || hasOrientationMetadata ? (
        <div className="grid gap-2.5 rounded-xl border border-slate-800/80 bg-slate-950/60 p-3">
          {regions.length > 0 ? (
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-xs font-semibold text-slate-500">地区</span>
              <button
                type="button"
                aria-pressed={selectedRegion === "all"}
                className={`min-h-9 rounded-lg border px-3 text-xs font-semibold transition ${
                  selectedRegion === "all"
                    ? "border-emerald-300/40 bg-emerald-300 text-slate-950"
                    : "border-slate-800 bg-slate-900 text-slate-300 hover:bg-slate-800"
                }`}
                onClick={() => setSelectedRegion("all")}
              >
                全部 ({results.length})
              </button>
              {regions.map((region) => (
                <button
                  key={region}
                  type="button"
                  aria-pressed={selectedRegion === region}
                  className={`min-h-9 rounded-lg border px-3 text-xs font-semibold transition ${
                    selectedRegion === region
                      ? "border-emerald-300/40 bg-emerald-300 text-slate-950"
                      : "border-slate-800 bg-slate-900 text-slate-300 hover:bg-slate-800"
                  }`}
                  onClick={() => setSelectedRegion(region)}
                >
                  {region}
                </button>
              ))}
            </div>
          ) : null}

          {hasOrientationMetadata ? (
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-xs font-semibold text-slate-500">画幅</span>
              {([
                { id: "all", label: "全部画幅" },
                { id: "portrait", label: "竖屏" },
                { id: "landscape", label: "横屏" }
              ] as const).map((opt) => (
                <button
                  key={opt.id}
                  type="button"
                  aria-pressed={selectedOrientation === opt.id}
                  className={`min-h-8 rounded-lg border px-2.5 text-xs font-medium transition ${
                    selectedOrientation === opt.id
                      ? "border-sky-400/45 bg-sky-400/20 text-sky-200"
                      : "border-slate-800 bg-slate-900/70 text-slate-400 hover:bg-slate-800"
                  }`}
                  onClick={() => setSelectedOrientation(opt.id)}
                >
                  {opt.label}
                </button>
              ))}
            </div>
          ) : null}

          {tags.length > 0 ? (
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-xs font-semibold text-slate-500">题材</span>
              <button
                type="button"
                aria-pressed={selectedTag === "all"}
                className={`min-h-8 rounded-lg border px-2.5 text-xs font-medium transition ${
                  selectedTag === "all"
                    ? "border-emerald-300/40 bg-emerald-300/20 text-emerald-200"
                    : "border-slate-800 bg-slate-900/70 text-slate-400 hover:bg-slate-800"
                }`}
                onClick={() => setSelectedTag("all")}
              >
                全部题材
              </button>
              {tags.map((tag) => (
                <button
                  key={tag}
                  type="button"
                  aria-pressed={selectedTag === tag}
                  className={`min-h-8 rounded-lg border px-2.5 text-xs font-medium transition ${
                    selectedTag === tag
                      ? "border-emerald-300/40 bg-emerald-300/20 text-emerald-200"
                      : "border-slate-800 bg-slate-900/70 text-slate-400 hover:bg-slate-800"
                  }`}
                  onClick={() => setSelectedTag(tag)}
                >
                  {tag}
                </button>
              ))}
            </div>
          ) : null}
        </div>
      ) : null}

      {error ? (
        <div role="alert" className="rounded-lg border border-rose-400/30 bg-rose-400/10 px-4 py-3 text-sm text-rose-200">
          {error}
        </div>
      ) : null}

      {loading && results.length === 0 ? (
        <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5">
          {Array.from({ length: 8 }).map((_, index) => (
            <div key={index} className="grid gap-2">
              <div className="aspect-[2/3] animate-pulse rounded-xl bg-slate-800/70" />
              <div className="h-4 w-3/4 animate-pulse rounded bg-slate-800/60" />
              <div className="h-3 w-1/2 animate-pulse rounded bg-slate-800/40" />
            </div>
          ))}
        </div>
      ) : filtered.length === 0 ? (
        <EmptyState
          icon={<Clapperboard className="h-6 w-6" />}
          title={results.length === 0 ? "短剧片库暂时还没有可播放内容" : "当前筛选条件下没有内容"}
          description={
            results.length === 0
              ? "在 Notion 的「短剧 / Short Dramas」数据库添加剧目与分段视频并同步后，会出现在这里。"
              : "试试切换其他地区、画幅或题材。"
          }
        />
      ) : (
        <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5">
          {filtered.map((item) => {
            const expandedEpisodes = expandWorkEpisodes(item.variants);
            const episodeCount = expandedEpisodes.length;
            const readyCount = item.variants?.filter((v) => v.cache?.status === "ready").length ?? 0;
            const region = item.metadata?.region;
            const orientation = item.metadata?.aspectOrientation;
            const status = item.metadata?.extrasStatus;
            const totalEpisodes = item.metadata?.totalEpisodes;
            const episodeLabel = totalEpisodes
              ? (episodeCount > 0 && episodeCount < totalEpisodes ? `已更 ${episodeCount}/${totalEpisodes} 集` : `全 ${totalEpisodes} 集`)
              : item.metadata?.episodeSummary || (episodeCount > 1 ? `共 ${episodeCount} 集` : episodeCount === 1 ? "可播放" : "待补充");
            const accessGroups = item.metadata?.accessGroups ?? [];
            const itemTags = visibleTags(item.metadata?.genres).slice(0, 3);
            const castLine = item.metadata?.display?.castLine;
            const summary = bestSummary(item);

            return (
              <a
                key={item.assetKey}
                href={getDetailHref(item)}
                onClick={(event) => followInternalLink(event, () => onOpenDetail(item))}
                className="group flex flex-col overflow-hidden rounded-xl border border-slate-800/90 bg-slate-950/75 transition hover:border-emerald-400/45 hover:bg-slate-900/90 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400"
              >
                <div className="relative aspect-[2/3] w-full overflow-hidden bg-slate-900">
                  <div className="poster-placeholder absolute inset-0 grid place-items-center text-4xl font-black text-emerald-100/60">
                    {titleInitial(item.title)}
                  </div>
                  <PosterImage alt={item.title} className="absolute inset-0 h-full w-full object-cover transition duration-300 group-hover:scale-[1.03]" result={item} />
                  <div className="absolute inset-x-0 top-0 flex flex-wrap items-start justify-between gap-1 p-2">
                    <div className="flex flex-wrap gap-1">
                      {region ? <Badge variant="secondary" className="bg-slate-950/85 text-slate-100 backdrop-blur">{region}</Badge> : null}
                      {orientation === "portrait" ? (
                        <Badge variant="secondary" className="gap-0.5 bg-slate-950/85 text-sky-200 backdrop-blur">
                          <Smartphone className="h-3 w-3" />竖屏
                        </Badge>
                      ) : orientation === "landscape" ? (
                        <Badge variant="secondary" className="gap-0.5 bg-slate-950/85 text-slate-200 backdrop-blur">
                          <Monitor className="h-3 w-3" />横屏
                        </Badge>
                      ) : null}
                    </div>
                    {status ? <Badge variant="default" className="bg-emerald-400/90 text-slate-950">{status}</Badge> : null}
                  </div>
                  <div className="absolute inset-x-0 bottom-0 flex items-center justify-between gap-2 bg-gradient-to-t from-slate-950 via-slate-950/75 to-transparent px-2.5 pb-2 pt-8 text-xs text-slate-200">
                    <span className="truncate font-medium">{episodeLabel}</span>
                    {readyCount > 0 ? <Badge variant="default" className="px-1.5 py-0 text-[10px]">已备 {readyCount}段</Badge> : null}
                  </div>
                </div>

                <div className="flex flex-1 flex-col gap-1.5 p-3">
                  <h2 className="line-clamp-2 text-sm font-semibold leading-5 text-slate-100 group-hover:text-emerald-200">
                    {item.title}
                  </h2>
                  {castLine ? <p className="truncate text-xs text-slate-400">主演：{castLine}</p> : null}
                  {summary ? <p className="line-clamp-2 text-xs leading-5 text-slate-500">{summary}</p> : null}
                  <div className="mt-auto flex flex-wrap items-center gap-1 pt-1">
                    {itemTags.map((tag) => (
                      <Badge key={`${item.assetKey}-${tag}`} variant="muted" className="text-[11px]">{tag}</Badge>
                    ))}
                    {isAdmin && accessGroups.length > 0 ? (
                      accessGroups.map((group) => (
                        <Badge key={`${item.assetKey}-scope-${group}`} variant="warning" className="gap-1 text-[11px]">
                          <Lock className="h-3 w-3" />
                          {contentScopeDisplayLabel(group)}
                        </Badge>
                      ))
                    ) : null}
                  </div>
                  <p className="text-[11px] text-slate-500">更新于 {formatDate(item.updatedAt)}</p>
                </div>
              </a>
            );
          })}
        </div>
      )}

      {hasMore ? (
        <div className="flex justify-center pt-2">
          <Button type="button" variant="outline" onClick={onLoadMore} disabled={loadingMore}>
            {loadingMore ? "加载中..." : "加载更多"}
          </Button>
        </div>
      ) : null}
    </section>
  );
}
