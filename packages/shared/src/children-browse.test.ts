import assert from "node:assert/strict";
import test from "node:test";
import { isChildrenBrowseEligible, type MovieMetadata, type SearchResult } from "./index.js";

const work: SearchResult = {
  assetKey: "example",
  title: "Example",
  source: "example",
  sourceUrl: "",
  durationLabel: "",
  updatedAt: "",
  summary: ""
};

const eligible: MovieMetadata = {
  effectiveMinimumAge: 13,
  contentRiskTags: ["儿童友好"],
  ratingLevel: ["PG-13"]
};

test("Children includes titles with compatible certificates, a child-friendly tag, and an age below 14", () => {
  assert.equal(isChildrenBrowseEligible({ ...work, metadata: eligible }), true);
  assert.equal(isChildrenBrowseEligible({
    ...work,
    metadata: { ...eligible, effectiveMinimumAge: 0, ratingLevel: ["G", " GB:PG "] }
  }), true);
});

const excluded: [string, MovieMetadata | undefined][] = [
  ["age 14", { ...eligible, effectiveMinimumAge: 14 }],
  ["invalid age", { ...eligible, effectiveMinimumAge: 12.5 }],
  ["missing age", { ...eligible, effectiveMinimumAge: undefined }],
  ["violence", { ...eligible, contentRiskTags: ["儿童友好", "暴力"] }],
  ["pending review", { ...eligible, contentRiskTags: ["儿童友好", "需人工复核"] }],
  ["unknown tag", { ...eligible, contentRiskTags: ["儿童友好", "新标签"] }],
  ["unknown certificate", { ...eligible, ratingLevel: ["未分级"] }],
  ["missing certificate", { ...eligible, ratingLevel: undefined }],
  ["restrictive certificate", { ...eligible, ratingLevel: ["PG-13", "GB:15"] }],
  ["restrictive OMDb certificate", {
    ...eligible,
    external: { omdb: { source: "omdb", fetchedAt: "", rated: "TV-14" } }
  }],
  ["PG-13 alone", { ratingLevel: ["PG-13"] }],
  ["missing metadata", undefined]
];

for (const [description, metadata] of excluded) {
  test(`Children excludes titles with ${description}`, () => {
    assert.equal(isChildrenBrowseEligible({ ...work, metadata }), false);
  });
}
