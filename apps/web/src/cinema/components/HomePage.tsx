import { useState, type ReactNode } from "react";
import { ChevronLeft, ChevronRight } from "lucide-react";
import type { SearchResult } from "@wwpdw/shared";
import { resultMatchesBrowseChannel } from "../browse-channel";
import { browseFilterGenres, yearForResult } from "../browse-filter";
import { bestSummary } from "../format";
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
  { name: "跟着线索走", description: "适合想一边看、一边猜的夜晚", genre: "悬疑", tone: "mystery" },
  { name: "去别的世界", description: "把今晚交给科幻与想象力", genre: "科幻", tone: "scifi" },
  { name: "笑一场吧", description: "想放松一下，就从喜剧找起", genre: "喜剧", tone: "comedy" }
];

function hasPoster(result: SearchResult) {
  const posters = result.metadata?.posters ?? result.metadata?.work?.media?.posters;
  const urls = [result.metadata?.posterUrl, ...(posters ?? []).map((poster) => poster.url)];
  return urls.some((url) => url && posterUrlPriority(url) < 99);
}

function workFacts(result: SearchResult) {
  return [yearForResult(result), ...browseFilterGenres([result]).slice(0, 2)].filter(Boolean).join(" / ");
}

function viewingNote(result: SearchResult) {
  const genres = browseFilterGenres([result]);
  const mood = moods.find(({ tone }) => genres.some((genre) => genreTone(genre) === tone));
  if (mood) return mood.description + "。";

  const director = result.metadata?.work?.display?.directorLine
    || result.metadata?.display?.directorLine
    || result.metadata?.directors?.[0];
  if (director) return `如果你想顺着导演选片，今晚可以从 ${director} 的这部作品看起。`;

  const year = Number(yearForResult(result));
  if (year > 0 && year < 1980) return "适合留给想看老片的一晚，看看那个年代的电影怎么讲故事。";
  if (resultMatchesBrowseChannel(result, "tv")) return "今晚想开一部剧，可以先从一集试起。";
  if (genres.includes("犯罪") && genres.some((genre) => ["爱情", "浪漫"].includes(genre))) {
    return "可以从人物关系看这部片。除了犯罪线，也可以留意人物之间的情感变化。";
  }
  const [genre] = genres;
  if (genre) return `如果今晚想看一部${genre}片，可以把它放在候选里。`;
  return "先看看故事和可用版本，再决定要不要把今晚留给它。";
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
            <div className="cinema-home-feature-copy">
              <h2 aria-live="polite" title={lead.title}>{lead.title}</h2>
              <p className="cinema-home-facts">{workFacts(lead)}</p>
              {synopsis !== copy.library.missingSummary && synopsis && <p className="cinema-home-synopsis">{synopsis}</p>}
              <div className="cinema-home-note">
                <span>为什么看</span>
                <p>{viewingNote(lead)}</p>
              </div>
              {workLink(lead, <>查看作品 <span aria-hidden="true">↗</span></>, "cinema-home-primary")}
            </div>
            <div className="cinema-home-feature-art" aria-hidden="true">
              <div className="cinema-home-poster">
                <PosterImage alt="" className="cinema-home-image" result={lead} priority />
              </div>
            </div>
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
                    <strong>{item.title}</strong>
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
              <span className="cinema-home-mood-genre">{mood.genre}</span>
              <strong>{mood.name}</strong>
              <span>{mood.description}</span>
              <span className="cinema-home-mood-arrow" aria-hidden="true">↗</span>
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
