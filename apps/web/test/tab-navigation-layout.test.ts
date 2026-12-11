import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const appSource = readFileSync(new URL("../src/App.tsx", import.meta.url), "utf8");
const stylesSource = readFileSync(new URL("../src/styles.css", import.meta.url), "utf8");
const layoutSource = readFileSync(
  new URL("../src/cinema/components/CinemaLayout.tsx", import.meta.url),
  "utf8",
);
const librarySource = readFileSync(
  new URL("../src/cinema/components/LibraryTab.tsx", import.meta.url),
  "utf8",
);
const redesignStyles = readFileSync(new URL("../src/cinema/redesign.css", import.meta.url), "utf8");

test("switching primary tabs returns the page to the top", () => {
  const navigateToTab = appSource.match(
    /function navigateToTab\([\s\S]*?\n  function openBrowsePreset/,
  )?.[0];

  assert.ok(navigateToTab);
  assert.match(
    navigateToTab,
    /window\.scrollTo\(\{ top: 0, left: 0, behavior: "auto" \}\)/,
  );
});

test("desktop layout reserves a stable vertical scrollbar gutter", () => {
  assert.match(
    stylesSource,
    /@media \(min-width: 640px\)[\s\S]*?scrollbar-gutter: stable/,
  );
});

test("the root page blocks vertical overscroll behind floating navigation", () => {
  assert.match(
    stylesSource,
    /html\s*\{[^}]*overscroll-behavior-y:\s*none/,
  );
  assert.match(
    stylesSource,
    /body\s*\{[^}]*overscroll-behavior-y:\s*none/,
  );
});

test("the account menu does not lock or reposition the document scroll", () => {
  assert.match(layoutSource, /<DropdownMenu modal=\{false\} open=\{open\}/);
});

test("the library filter dialog contains keyboard and touch scrolling", () => {
  assert.match(librarySource, /role="region" aria-label="筛选条件" tabIndex=\{0\}/);
  const scrollStyles = redesignStyles.match(/\.library-filter-scroll\s*\{[^}]*\}/)?.[0];
  assert.ok(scrollStyles);
  assert.match(scrollStyles, /overflow-y: auto/);
  assert.match(scrollStyles, /overscroll-behavior: contain/);
  assert.match(scrollStyles, /scrollbar-gutter: stable/);
  assert.match(redesignStyles, /\.library-filter-scroll:focus-visible/);
});

test("home page headings use sans-serif Heiti instead of serif fonts", () => {
  const homePageStyles = readFileSync(
    new URL("../src/cinema/home-page.css", import.meta.url),
    "utf8",
  );
  assert.doesNotMatch(homePageStyles, /SimSun|Songti SC|Noto Serif/);
  assert.match(homePageStyles, /--home-display:[^;]*PingFang SC[^;]*Microsoft YaHei[^;]*sans-serif/);
  assert.match(homePageStyles, /\.cinema-home-feature-copy h2\s*\{[^}]*font-family:\s*var\(--home-display\)/);
});

test("retired cache preparation entries are hidden from user navigation and filters", () => {
  const profileSource = readFileSync(
    new URL("../src/cinema/components/ProfilePage.tsx", import.meta.url),
    "utf8",
  );
  assert.doesNotMatch(layoutSource, /copy\.layout\.tasks|>准备<|onSelect=\{onOpenTasks\}/);
  assert.doesNotMatch(profileSource, /准备任务|已准备影片/);
  assert.doesNotMatch(librarySource, /label="准备状态"/);
});

test("movie detail places back and marks in the poster column and spans secondary tabs full width", () => {
  assert.match(redesignStyles, /\.cinema-detail-grid\s*\{[^}]*grid-template-areas:\s*"aside main" "secondary secondary"/);
  assert.match(redesignStyles, /@media \(max-width: 639px\)[\s\S]*?\.cinema-detail-aside,\s*\.cinema-detail-main\s*\{\s*display:\s*contents/);
  assert.match(librarySource, /className="cinema-detail-aside"[\s\S]*?data-detail-back[\s\S]*?cinema-detail-poster[\s\S]*?cinema-detail-marks/);
  assert.match(librarySource, /className="cinema-detail-tabs-row"/);
});

test("library browse status row only renders when filters are active", () => {
  assert.match(librarySource, /\{filterIsActive \? \(\s*<div className="library-browse-status"/);
  assert.doesNotMatch(librarySource, /继续滚动载入更多|电影与剧集 · 全部题材/);
});
