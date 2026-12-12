import { useState, type ReactNode } from "react";
import { ChevronLeft, ChevronRight, ArrowUpRight, Orbit, ScanSearch, Smile } from "lucide-react";
import type { SearchResult } from "@wwpdw/shared";
import { resultMatchesBrowseChannel } from "../browse-channel";
import { browseFilterGenres, yearForResult } from "../browse-filter";
import { bestSummary, primaryFilmTitle } from "../format";
import { calculateCompositeRatingForResult } from "../composite-rating";
import { genreTone } from "../genre-style";
import { copy } from "../i18n";
import { followInternalLink } from "../internal-link";
import { posterUrlPriority } from "../poster-state";
import { PosterImage } from "./PosterImage";
import "../home-page.css";

type BrowsePreset = { channel: "recommended" | "movie" | "tv" | "children"; genres?: string[] };

interface HomePageProps {
  items: SearchResult[];
  loading: boolean;
  error: string;
  onRetry: () => void;
  workHref: (assetKey: string) => string;
  onOpenWork: (assetKey: string) => void;
  onBrowse: (preset: BrowsePreset) => void;
}

const moods = [
  { name: "跟着线索走", description: "适合想一边看、一边猜的夜晚", genre: "悬疑", tone: "mystery", icon: ScanSearch },
  { name: "去别的世界", description: "把今晚交给科幻与想象力", genre: "科幻", tone: "scifi", icon: Orbit },
  { name: "笑一场吧", description: "想放松一下，就从喜剧找起", genre: "喜剧", tone: "comedy", icon: Smile }
];

function hasPoster(result: SearchResult) {
  const posters = result.metadata?.posters ?? result.metadata?.work?.media?.posters;
  const urls = [result.metadata?.posterUrl, ...(posters ?? []).map((poster) => poster.url)];
  return urls.some((url) => url && posterUrlPriority(url) < 99);
}

function workFacts(result: SearchResult) {
  return [yearForResult(result), ...browseFilterGenres([result]).slice(0, 2)].filter(Boolean).join(" / ");
}

function headline(result: SearchResult) {
  const title = primaryFilmTitle(result).trim().replace(/\s*[(（](?:19|20)\d{2}[)）]$/u, "");
  // Only condense bilingual titles on the feature. Keep the original title on the detail page.
  return title.match(/^([\p{Script=Han}·・]+(?:\s*第[一二三四五六七八九十\d]+季)?)\s+[A-Za-z].{3,}$/u)?.[1] || title || result.title;
}

function viewingNote(result: SearchResult) {
  const genres = browseFilterGenres([result]);
  const tones = new Set(genres.map(genreTone));
  if (tones.has("crime") && (tones.has("romance") || genres.includes("浪漫"))) {
    return "把它当作一段感情来看。到了要做选择的时候，谁更看重情义？";
  }
  if (tones.has("comedy") && resultMatchesBrowseChannel(result, "tv")) {
    return "留意笑点过后的反应。配角的一个眼神，有时比台词更有戏。";
  }
  if (tones.has("mystery")) return "先猜一次结局，再留意镜头把你的注意力引向了谁。";
  if (tones.has("documentary")) return "谁在讲述，谁一直沉默？带着这个问题看，故事会多一层。";
  if (tones.has("scifi")) return "先找出这个世界里最反常的一条规则，再看它怎样改变日常生活。";
  if (tones.has("comedy")) return "留意那些让人笑过之后，又有点替角色尴尬的瞬间。";
  const director = result.metadata?.directors?.[0];
  if (director) return director + " 的作品。留意开场和收尾的镜头，看人物发生了什么变化。";
  const year = Number(yearForResult(result));
  if (year > 0 && year < 1980) return "看看" + year + "年的街道、衣着和生活节奏，背景里也藏着故事。";
  if (tones.has("crime")) return "把注意力放在动机上。谁最早越过了自己的底线？";
  if (tones.has("romance")) return "留意两个人共处时的沉默，看看关系从哪个瞬间开始变化。";
  return "记住开场时人物最想得到的东西，到结尾再想想，答案变了吗？";
}

export function HomePage({ items, loading, error, onRetry, workHref, onOpenWork, onBrowse }: HomePageProps) {
  const [selectedKey, setSelectedKey] = useState<string>();
  const uniqueItems = [...new Map(items.map((item) => [item.assetKey, item])).values()];
  const withPosters = uniqueItems.filter(hasPoster);
  const spotlightCandidates = [
    withPosters.find((item) => resultMatchesBrowseChannel(item, "movie")),
    withPosters.find((item) => resultMatchesBrowseChannel(item, "tv")),
    ...withPosters,
    ...uniqueItems
  ];
  const spotlight = [...new Set(spotlightCandidates.filter((item) => item !== undefined))].slice(0, 4);
  const selectedIndex = Math.max(0, spotlight.findIndex((item) => item.assetKey === selectedKey));
  const lead = spotlight[selectedIndex];
  const featuredKeys = new Set(spotlight.map((item) => item.assetKey));
  const rating = lead && calculateCompositeRatingForResult(lead);
  const synopsis = lead && bestSummary(lead);
  const furtherViewing = uniqueItems.filter((item) => !featuredKeys.has(item.assetKey)).slice(0, 3);
  const availableGenres = browseFilterGenres(uniqueItems);

  function workLink(item: SearchResult, label: ReactNode, className: string) {
    const href = workHref(item.assetKey);
    const open = () => onOpenWork(item.assetKey);
    return href
      ? <a className={className} href={href} onClick={(event) => followInternalLink(event, open)}>{label}</a>
      : <button className={className} type="button" onClick={open}>{label}</button>;
  }

  return (
    <div className="cinema-home">
      <h1 className="sr-only">首页</h1>

      {lead ? (
        <section className="cinema-home-featured" aria-label="今日主推">
          <div className="cinema-home-feature-heading">
            <p className="cinema-home-kicker">今日主推 <span className="cinema-home-position">{String(selectedIndex + 1).padStart(2, "0")} / {String(spotlight.length).padStart(2, "0")}</span></p>
            {spotlight.length > 1 && (
              <div className="cinema-home-feature-navigation" role="group" aria-label="逐部切换主推">
                <button type="button" aria-label="上一部主推" aria-controls="cinema-home-spotlight"
                  onClick={() => setSelectedKey(spotlight[(selectedIndex + spotlight.length - 1) % spotlight.length].assetKey)}>
                  <ChevronLeft aria-hidden="true" size={18} />
                </button>
                <button type="button" aria-label="下一部主推" aria-controls="cinema-home-spotlight"
                  onClick={() => setSelectedKey(spotlight[(selectedIndex + 1) % spotlight.length].assetKey)}>
                  <ChevronRight aria-hidden="true" size={18} />
                </button>
              </div>
            )}
          </div>
          <div className="cinema-home-spotlight" id="cinema-home-spotlight">
            <div className="cinema-home-backdrop" aria-hidden="true">
              <PosterImage result={lead} alt="" className="cinema-home-image" priority />
            </div>
            <div className="cinema-home-feature-copy">
              <h2 aria-live="polite" title={lead.title}>{headline(lead)}</h2>
              <p className="cinema-home-facts">{workFacts(lead)}</p>
              {rating && <p className="cinema-home-score">综合评分 <b>{rating.score}</b> / 100</p>}
              {synopsis !== copy.library.missingSummary && synopsis && <p className="cinema-home-synopsis">{synopsis}</p>}
              <div className="cinema-home-note">
                <span>观影角度</span>
                <p>{viewingNote(lead)}</p>
              </div>
              {workLink(lead, <>查看详情 <ChevronRight aria-hidden="true" size={17} /></>, "cinema-home-primary")}
            </div>
            {workLink(lead, (
              <span className="cinema-home-poster">
                <PosterImage alt={lead.title} className="cinema-home-image" result={lead} priority />
              </span>
            ), "cinema-home-feature-art")}
          </div>
          {spotlight.length > 1 && (
            <div className="cinema-home-feature-options" role="group" aria-label="切换主推作品">
              {spotlight.map((item) => (
                <button
                  key={item.assetKey}
                  type="button"
                  aria-pressed={item.assetKey === lead.assetKey}
                  aria-controls="cinema-home-spotlight"
                  onClick={() => setSelectedKey(item.assetKey)}
                >
                  <span className="cinema-home-feature-thumb">
                    <PosterImage alt="" className="cinema-home-image" result={item} />
                  </span>
                  <span className="cinema-home-feature-label">
                    <strong title={item.title}>{headline(item)}</strong>
                    <span>{workFacts(item)}</span>
                  </span>
                </button>
              ))}
            </div>
          )}
        </section>
      ) : (
        <section className="cinema-home-state" aria-live="polite">
          <p className="cinema-home-kicker">今日主推</p>
          <p>{error ? "暂时无法加载选片。" : loading ? "正在加载今日选片…" : "暂无选片，可以先按心情找找。"}</p>
          {error && <button className="cinema-home-primary" type="button" onClick={onRetry}>重试</button>}
        </section>
      )}

      <section aria-labelledby="cinema-home-moods">
        <div className="cinema-home-section-heading">
          <h2 id="cinema-home-moods">按心情选片</h2>
          <button type="button" onClick={() => onBrowse({ channel: "recommended" })}>逛影视库 <span aria-hidden="true">↗</span></button>
        </div>
        <div className="cinema-home-moods">
          {moods.map((mood) => (
            <button
              key={mood.tone}
              type="button"
              onClick={() => onBrowse({
                channel: "recommended",
                genres: [availableGenres.find((genre) => genreTone(genre) === mood.tone) ?? mood.genre]
              })}
            >
              <mood.icon size={22} aria-hidden="true" />
              <span className="cinema-home-mood-genre">{mood.genre}</span>
              <strong>{mood.name}</strong>
              <span>{mood.description}</span>
              <ArrowUpRight className="cinema-home-mood-arrow" size={17} aria-hidden="true" />
            </button>
          ))}
        </div>
      </section>

      {furtherViewing.length > 0 && (
        <section aria-labelledby="cinema-home-more">
          <div className="cinema-home-section-heading">
            <h2 id="cinema-home-more">值得留意</h2>
          </div>
          <ol className="cinema-home-reading-list">
            {furtherViewing.map((item, index) => (
              <li key={item.assetKey}>
                <span className="cinema-home-entry-number" aria-hidden="true">{String(index + 1).padStart(2, "0")}</span>
                <div className="cinema-home-mini-poster">
                  <PosterImage alt="" className="cinema-home-image" result={item} />
                </div>
                <div>
                  <h3>{workLink(item, item.title, "cinema-home-entry-title")}</h3>
                  <p className="cinema-home-facts">{workFacts(item)}</p>
                  <p className="cinema-home-entry-summary">{bestSummary(item)}</p>
                </div>
              </li>
            ))}
          </ol>
        </section>
      )}
    </div>
  );
}
