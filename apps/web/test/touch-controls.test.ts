import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { shouldOpenDetailInCurrentTab } from "../src/cinema/detail-link";

const read = (path: string) => readFileSync(new URL(path, import.meta.url), "utf8");
const layout = read("../src/cinema/components/CinemaLayout.tsx");
const profile = read("../src/cinema/components/ProfilePage.tsx");
const library = read("../src/cinema/components/LibraryTab.tsx");
const styles = read("../src/styles.css");
const redesignStyles = read("../src/cinema/redesign.css");

test("touch navigation keeps labelled search and opens secondary destinations from the profile", () => {
  assert.match(layout, /aria-label="搜索影片"/);
  assert.doesNotMatch(layout, /aria-label="更多功能"/);
  for (const label of ["我的片单", "播放历史", "片库统计", "使用说明"]) assert.ok(profile.includes(label));
  assert.match(layout, /onOpenCenter=\{\(\) => onActiveTabChange\("profile"\)\}/);
  const account = layout.slice(layout.indexOf("function AccountMenu("));
  assert.doesNotMatch(account, /onOpen(?:Favorites|Forum|History|NowPlaying)/);
  assert.match(layout, /aria-label="手机快捷导航"/);
  assert.match(redesignStyles, /@media \(max-width: 1023px\)[\s\S]*?\.cinema-desktop-nav, \.cinema-header-search\s*\{\s*display: none/);
});

test("tablet touch controls retain 44px targets and filters start collapsed", () => {
  assert.match(styles, /\[data-ui-button\],[\s\S]*?min-height: 44px;\s*min-width: 44px/);
  assert.match(library, /\[filterOpen, setFilterOpen\] = useState\(false\)/);
  assert.match(redesignStyles, /\.library-categories button\s*\{[^}]*min-height: 44px/);
});

test("card detail navigation stays a native link and the detail view keeps collection actions", () => {
  const card = library.slice(library.indexOf("function DesktopMovieCard("), library.indexOf("function MovieCard("));
  assert.match(card, /<a[^>]*href=\{getDetailHref\(result\)\}/);
  assert.doesNotMatch(card, /<Button\b/);
  assert.match(library, /<CollectionMarkButton[^>]+mark="wantToWatch"/);
  assert.match(library, /aria-label="管理观影片单"/);
  const tap = { button: 0, defaultPrevented: false, metaKey: false, ctrlKey: false, shiftKey: false, altKey: false };
  assert.equal(shouldOpenDetailInCurrentTab(tap), true);
  assert.equal(shouldOpenDetailInCurrentTab({ ...tap, metaKey: true }), false);
  assert.equal(shouldOpenDetailInCurrentTab({ ...tap, ctrlKey: true }), false);
  assert.equal(shouldOpenDetailInCurrentTab({ ...tap, button: 1 }), false);
});
