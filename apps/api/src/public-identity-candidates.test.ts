import assert from "node:assert/strict";
import test from "node:test";
import { emptyPersonCatalogState } from "@wwpdw/cache-store";
import type { SearchResult } from "@wwpdw/shared";
import { publicIdentityCandidates } from "./public-identity-candidates.js";

test("public routes exclude hidden works and hidden video variants without dropping visible works", () => {
  const result = (assetKey: string, hidden = false): SearchResult => ({
    assetKey, title: assetKey, source: "notion", updatedAt: "2026-10-23",
    sourceUrl: "https://example.com/video.mp4", durationLabel: "", summary: "",
    metadata: { hideFromWebsite: hidden, work: { workId: `work:${assetKey}`, kind: "movie", titles: [], updatedAt: "2026-10-23" } }
  });
  const visible = result("visible");
  visible.variants = [
    { assetKey: "visible-video", label: "Public", kind: "video", summary: "Public", sourceUrl: "https://example.com/public.mp4" },
    { assetKey: "hidden-video", label: "Hidden", kind: "video", summary: "Hidden", sourceUrl: "https://example.com/hidden.mp4", metadata: { hideFromWebsite: true } }
  ];
  const candidates = publicIdentityCandidates([visible, result("hidden", true)], emptyPersonCatalogState());
  assert.ok(candidates.some(c => c.kind === "work" && c.key === "visible"));
  assert.ok(candidates.some(c => c.kind === "video" && c.key === "visible-video"));
  assert.ok(candidates.every(c => c.key !== "hidden" && c.key !== "hidden-video"));
  const allHidden = publicIdentityCandidates([result("hidden", true)], emptyPersonCatalogState());
  assert.deepEqual(allHidden, []);
});
