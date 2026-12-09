import React, { useState } from "react";
import { createRoot } from "react-dom/client";
import { defaultCreditPolicy, mockSearchResults } from "@wwpdw/shared";
import { CinemaLayout } from "../../src/cinema/components/CinemaLayout";
import { ProfilePage } from "../../src/cinema/components/ProfilePage";
import { applyAppearance, type AppSkin } from "../../src/cinema/appearance";
import { LibraryTab } from "../../src/cinema/components/LibraryTab";
import { FavoritesPanel } from "../../src/cinema/components/FavoritesPanel";
import { DoubanImportPanel } from "../../src/cinema/components/DoubanImportPanel";
import { Dialog, DialogContent, DialogTitle, DialogDescription } from "../../src/components/ui/dialog";
import type { AppTab, AppTheme, BrowseChannel, BrowseViewId, FavoriteEntry, ResultWithCache } from "../../src/cinema/types";
import "../../src/styles.css";

// Isolated responsive fixture: no account, API, or production data required.
const films: ResultWithCache[] = Array.from({ length: 12 }, (_, i) => ({
  ...mockSearchResults[i % 3], assetKey: `fixture-${i}`,
  title: ["月光下的漫游", "与家人的夏日时光", "沿途的风景：一段漫长的旅行"][i % 3],
  metadata: { ...mockSearchResults[i % 3].metadata, posterUrl: undefined, genres: ["剧情", "冒险"] }
}));
function Review() {
  const loading = new URLSearchParams(location.search).has("loading");
  const partial = new URLSearchParams(location.search).has("partial");
  const [partialState, setPartialState] = useState("loading");
  const [partialFilms, setPartialFilms] = useState(films);
  const [activeTab, setTab] = useState<AppTab>(new URLSearchParams(location.search).has("collection") ? "favorites" : "library");
  const [channel, setChannel] = useState<BrowseChannel>("recommended");
  const [view, setView] = useState<BrowseViewId>("recent");
  const [detail, setDetail] = useState<ResultWithCache>();
  const [favorites, setFavorites] = useState(new Set<string>());
  const [marks, setMarks] = useState(new Map<string, FavoriteEntry>());
  const [action, setAction] = useState("");
  const [noticeOpen, setNoticeOpen] = useState(false);
  const [theme, setTheme] = useState<AppTheme>("dark");
  const [skin, setSkin] = useState<AppSkin>("emerald");
  const noop = () => {};
  const placeholder = <p data-review-action>{action || activeTab}</p>;
  const entries = Array.from({ length: 1002 }, (_, i) => ({
    assetKey: `saved-${i}`, title: films[0].title, addedAt: "2026-09-17",
    [i < 953 ? "wantToWatchAt" : i < 957 ? "watchingAt" : "watchedAt"]: "2026-09-17",
    result: { ...films[0], assetKey: `saved-${i}`, metadata: { ...films[0].metadata, posters: [{source: "blob" as const, url: "/api/posters/fixture.webp"}] }, variants: i % 2 ? [] : films[0].variants }
  }));
  const collection = <div className="grid min-w-0 gap-4">
    <DoubanImportPanel collection={{entries,revision:"fixture"}} onImport={noop} legacyRecords={[]} disabled />
    <FavoritesPanel favorites={entries} onRemove={noop}
      getDetailHref={film => `?detail=${film.assetKey}`} onOpenDetail={film => {setDetail(film);setTab("library");}}
      onSelect={() => setAction("prepare")} />
  </div>;
  const library = <LibraryTab creditPolicy={defaultCreditPolicy} query="" error="" viewMode="gallery"
    results={[]} browseChannel={channel} browseResults={loading ? [] : partial ? partialFilms : films} browseView={view} browseLoading={loading}
    browseLoadingMore={partial && partialState === "loading"} browseHasMore={partial && partialState !== "done"} browseLoadMode="paged" historyItems={[]} trackedItems={[]}
    pendingAssetKeys={[]} pendingDownloadAssetKeys={[]} favoriteAssetKeys={favorites}
    collectionMarksByAssetKey={marks} trackedByAssetKey={new Map()}
    onToggleFavorite={film => setFavorites(old => { const next = new Set(old); next.has(film.assetKey) ? next.delete(film.assetKey) : next.add(film.assetKey); return next; })}
    onUpdateCollectionMark={(film, mark) => setMarks(old => {
      const next = new Map(old);
      const entry = next.get(film.assetKey) ?? { assetKey: film.assetKey, title: film.title, result: film, addedAt: new Date().toISOString() };
      const field = mark === "watched" ? "watchedAt" : mark === "watching" ? "watchingAt" : "wantToWatchAt";
      next.set(film.assetKey, { ...entry, [field]: entry[field] ? undefined : new Date().toISOString() });
      return next;
    })} onBrowsePresetChange={(c, v) => { setChannel(c); setView(v); }} onBrowseViewChange={setView}
    detailAssetKey={detail?.assetKey} detailResult={detail} getDetailHref={film => `?detail=${film.assetKey}`}
    onOpenDetail={setDetail} onOpenPerson={noop} onCloseDetail={() => setDetail(undefined)} onClearSearch={noop}
    onRefreshBrowse={noop} onViewModeChange={noop} onSelect={noop} onDownload={noop} />;
  const profile = <ProfilePage accountLabel="测试观众" accountDetail="普通账户" canChangePasscode canRequestMovie
    noticeUnreadCount={3} showAdmin={false} theme={theme} skin={skin} onSkinChange={next => {
      setSkin(next);
      applyAppearance(theme, next);
    }}
    onOpenAdmin={noop} onOpenFavorites={() => setTab("favorites")} onOpenHistory={() => setTab("history")}
    onOpenPeople={() => setTab("people")} onOpenStatistics={() => setTab("statistics")} onOpenForum={() => setTab("forum")}
    onOpenHelp={() => setTab("help")} onOpenMovieRequest={noop} onOpenNotices={() => setNoticeOpen(true)}
    onOpenProfile={noop} onOpenSpending={noop} onLock={noop} onToggleTheme={() => {
      const next = theme === "dark" ? "light" : "dark";
      setTheme(next);
      applyAppearance(next, skin);
    }} />;
  return <><CinemaLayout activeTab={activeTab} accountLabel="测试观众" accountDetail="普通账户" canChangePasscode
    noticeUnreadCount={3} home={library} library={library} people={placeholder} statistics={placeholder} cached={placeholder}
    forum={placeholder} history={placeholder} favorites={collection} watchlist={placeholder}
    help={placeholder} profile={profile} tasks={placeholder} showAdmin={false} onActiveTabChange={setTab} onLock={noop}
    onOpenHome={() => setTab("library")} onOpenCategories={() => setTab("library")} onOpenWatchlist={() => setTab("watchlist")}
    onOpenNotices={() => setNoticeOpen(true)} onOpenProfile={noop} onOpenSpending={noop}
    onOpenSearch={() => { setAction("搜索已打开"); setTab("help"); }} />
    <Dialog open={noticeOpen} onOpenChange={setNoticeOpen}><DialogContent><DialogTitle>测试站内信</DialogTitle><DialogDescription>验证菜单到对话框的交接。</DialogDescription></DialogContent></Dialog>
    {partial ? <div className="fixed bottom-0 right-0 z-[200] bg-slate-800 p-2">
      <button onClick={() => { setPartialFilms([...films, ...films.map(film => ({ ...film, assetKey: `${film.assetKey}-next` }))]); setPartialState("done"); }}>Finish fixture</button>
      <button onClick={() => setPartialState("failed")}>Fail fixture</button>
      <button onClick={() => setPartialState("loading")}>Retry fixture</button>
    </div> : null}
  </>;
}
createRoot(document.getElementById("root")!).render(<Review />);
