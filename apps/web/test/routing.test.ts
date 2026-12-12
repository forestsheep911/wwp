import assert from "node:assert/strict";
import test from "node:test";
import { routeFromUrl, routeUrl } from "../src/cinema/routing";
import { installPublicIdentities } from "../src/cinema/public-identities";
const root = "https://example.test";
installPublicIdentities([
 {kind:"work",id:"w_abc",key:"notion-page-1",title:"花样年华",path:"/works/花样年华-w_abc",aliases:["old-work"]},
 {kind:"person",id:"p_abc",key:"person-1",title:"梁朝伟",path:"/people/梁朝伟-p_abc",aliases:[]},
 {kind:"video",id:"v_abc",key:"notion-video-1",title:"",path:"/watch/v_abc",aliases:[]}
]);
const parse = (path: string) => routeFromUrl(new URL(path, root));
const serialize = (path: string) => decodeURI(routeUrl(parse(path), root));
test("legacy links canonicalize without origin query leakage", () => {
 assert.equal(serialize("/movie/notion-page-1?q=old"), "/works/花样年华-w_abc");
 assert.equal(serialize("/?detail=old-work"), "/works/花样年华-w_abc");
 assert.equal(serialize("/?person=person-1"), "/people/梁朝伟-p_abc");
 assert.equal(serialize("/?play=notion-video-1"), "/watch/v_abc");
});
test("old now-playing links return to the homepage", () => {
  for (const path of ["/now-playing", "/nowPlaying", "/?tab=nowPlaying"]) {
    assert.equal(parse(path).tab, "home");
    assert.equal(serialize(path), "/");
  }
});
test("names are decorative and graph centers resolve independently of their title", () => {
 assert.equal(parse("/works/旧名字-w_abc/graph?depth=1").detailAssetKey, "notion-page-1");
 assert.equal(serialize("/works/旧名字-w_abc/graph?depth=1"), "/works/花样年华-w_abc/graph?depth=1");
 assert.equal(parse("/people/梁朝伟-p_abc/graph").personId, "person-1");
});
test("all list/detail destinations round trip", () => {
 for (const path of ["/", "/people?q=Tony", "/search?q=Tony&scope=movie", "/search?q=Tony&extras=1", "/forum/thread-1", "/admin/jobs", "/profile/notices", "/tasks", "/favorites", "/library?channel=tv&view=topRated&decade=1990s&seed=42"]) assert.equal(serialize(path), path);
});
test("home is the default and old browse links resolve to categories", () => {
  assert.equal(parse("/").tab, "home");
  assert.equal(parse("/library").tab, "library");
  assert.equal(parse("/library?channel=children").browseChannel, "children");
  assert.equal(serialize("/?channel=animation&view=recent"), "/library?channel=animation&view=recent");
  assert.equal(serialize("/?view=recent"), "/library?view=recent");
  assert.equal(serialize("/home"), "/");
});
test("watch links preserve an explicitly selected line across authentication and canonicalization", () => {
 for (const line of ["domestic", "international", "free"] as const) {
  const route = parse(`/?play=notion-video-1&line=${line}`);
  assert.equal(route.playerAssetKey, "notion-video-1");
  assert.equal(route.playerLine, line);
  assert.equal(routeUrl(route, root), `/watch/v_abc?line=${line}`);
  assert.equal(parse(routeUrl(route, root)).playerLine, line);
 }
});
test("watch links without a valid explicit line still require a line selection", () => {
 assert.equal(parse("/watch/v_abc").playerLine, undefined);
 assert.equal(parse("/watch/v_abc?line=invalid").playerLine, undefined);
 assert.equal(serialize("/watch/v_abc?line=invalid"), "/watch/v_abc");
 assert.equal(parse("/?line=domestic").playerLine, undefined);
 assert.equal(serialize("/?line=domestic"), "/");
});
test("watch links preserve the associated work and a requested chapter start", () => {
  const route = parse("/watch/v_abc?line=free&detail=w_abc&t=42.5");
  assert.equal(route.detailAssetKey, "notion-page-1");
  assert.equal(route.playerStartSeconds, 42.5);
  assert.equal(routeUrl(route, root), "/watch/v_abc?line=free&detail=w_abc&t=42.5");
  assert.equal(parse("/watch/v_abc?t=-1").playerStartSeconds, undefined);
  assert.equal(parse("/watch/v_abc?t=0").playerStartSeconds, 0);
});
test("watch links still work before a video has a public identity", () => {
  const route = parse("/library?play=unknown-video&line=free");
  assert.equal(routeUrl(route, root), "/library?play=unknown-video&line=free");
  assert.equal(parse(routeUrl(route, root)).playerAssetKey, "unknown-video");
});
test("unknown and malformed addresses do not silently become the library", () => {
 assert.equal(parse("/nonsense").page, "notFound"); assert.equal(parse("/%ZZ").page, "notFound");
});
