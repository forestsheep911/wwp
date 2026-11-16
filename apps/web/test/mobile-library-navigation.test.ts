import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const source = readFileSync(
  new URL("../src/cinema/components/LibraryTab.tsx", import.meta.url),
  "utf8"
);
const layoutSource = readFileSync(
  new URL("../src/cinema/components/CinemaLayout.tsx", import.meta.url),
  "utf8"
);
const stylesSource = readFileSync(
  new URL("../src/styles.css", import.meta.url),
  "utf8"
);
const redesignStyles = readFileSync(new URL("../src/cinema/redesign.css", import.meta.url), "utf8");

test("library categories and ranking choices share an accessible navigation", () => {
  const navigation = source.slice(
    source.indexOf("function BrowseNavigation"),
    source.indexOf("function filterLabels")
  );
  assert.match(navigation, /<nav[^>]*aria-label="影片快捷筛选"/);
  assert.match(navigation, /onBrowsePresetChange\(channel\.id, sort\)/);
  assert.match(navigation, /<select aria-label="选择榜单"/);
  assert.match(navigation, /onBrowsePresetChange\("movie", event\.target\.value/);
  assert.doesNotMatch(navigation, /(?:sm|md|lg):hidden/);
  assert.match(layoutSource, /aria-label="手机快捷导航"/);
});

test("portrait tablets retain a responsive poster gallery", () => {
  assert.match(
    stylesSource,
    /@media \(min-width: 768px\) and \(max-width: 1023px\)[\s\S]*?grid-template-columns: repeat\(3, minmax\(0, 1fr\)\)/
  );
  assert.match(redesignStyles, /@media \(max-width: 1023px\)[\s\S]*?\.library-home \.gallery-results-grid\s*\{[^}]*grid-template-columns: repeat\(4,minmax\(0,1fr\)\)/);
});

test("poster cards expose native detail links and separately labelled collection actions", () => {
  const card = source.slice(source.indexOf("function DesktopMovieCard"), source.indexOf("function MovieCard"));
  assert.match(card, /<a[\s\S]*?href=\{getDetailHref\(result\)\}[\s\S]*?aria-label=\{`\$\{result\.title\}，查看详情`\}/);
  assert.match(card, /<MoviePoster/);
  assert.match(card, /aria-pressed=\{wanted\}/);
  assert.match(card, /aria-label=\{`\$\{wanted \? "取消想看" : "想看"\}：\$\{result\.title\}`\}/);
});

test("the library filter starts closed and remains available through a labelled trigger", () => {
  assert.match(source, /\[filterOpen, setFilterOpen\] = useState\(false\)/);
  assert.match(source, /aria-label="筛选片库" data-library-filter-trigger/);
  assert.match(source, /<Dialog open=\{open\} onOpenChange=\{onOpenChange\}/);
  assert.match(source, /aria-label="收起筛选"/);
});
