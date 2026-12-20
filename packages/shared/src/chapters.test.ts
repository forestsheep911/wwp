import assert from "node:assert/strict";
import test from "node:test";
import {
  encodeChaptersCaption,
  episodeRangeFromLabel,
  expandWorkEpisodes,
  findEpisodeAtTime,
  parseChaptersFromText
} from "./chapters.js";

test("encodeChaptersCaption and parseChaptersFromText round-trip compact chapter timestamps", () => {
  const input = [
    { episodeNumber: 1, startSeconds: 0, endSeconds: 138.4 },
    { episodeNumber: 2, startSeconds: 138.4, endSeconds: 281 },
    { episodeNumber: 3, startSeconds: 281, endSeconds: 410, title: "反转" }
  ];
  const caption = encodeChaptersCaption(input);
  assert.equal(caption, "wwp-chapters:v1 1:0-138.4,2:138.4-281,3:281-410|反转");
  assert.ok(caption.length < 200);

  const parsed = parseChaptersFromText(`分段合集 说明\n${caption}`);
  assert.deepEqual(parsed, input);
});

test("combined episode ranges sort with chapter segments without invented seek points", () => {
  const combined = { assetKey: "combined", label: "第01–33集合并版" };
  const chapters = { assetKey: "chapters", label: "第83-85集", metadata: { chapters: [{ episodeNumber: 83, startSeconds: 0 }] } };
  const extra = { assetKey: "extra", label: "番外 第1-3集" };
  const items = expandWorkEpisodes([chapters, extra, combined]);
  assert.deepEqual(items.map((item) => item.variantAssetKey), ["combined", "chapters", "extra"]);
  assert.equal(items[0].episodeNumber, 1);
  assert.equal(items[0].label, combined.label);
  assert.equal(items[0].startSeconds, undefined);
  assert.equal(items[0].isChapter, false);
  assert.deepEqual(episodeRangeFromLabel("水母版 第３４－５９集合并版"), { start: 34, end: 59 });
  assert.equal(episodeRangeFromLabel("第33-01集"), undefined);
  assert.equal(episodeRangeFromLabel(extra.label), undefined);
});

test("parseChaptersFromText also parses JSON and human-readable timestamp lines", () => {
  const jsonParsed = parseChaptersFromText('wwp-chapters:json [{"ep":26,"s":0,"e":120},{"ep":27,"s":120,"e":255}]');
  assert.deepEqual(jsonParsed, [
    { episodeNumber: 26, startSeconds: 0, endSeconds: 120 },
    { episodeNumber: 27, startSeconds: 120, endSeconds: 255 }
  ]);

  const linesParsed = parseChaptersFromText("第1集 00:00\n第2集 02:18\n第3集 04:41");
  assert.deepEqual(linesParsed, [
    { episodeNumber: 1, startSeconds: 0, endSeconds: 138 },
    { episodeNumber: 2, startSeconds: 138, endSeconds: 281 },
    { episodeNumber: 3, startSeconds: 281 }
  ]);
});

test("expandWorkEpisodes merges segmented chapters and standalone episodes in continuous order", () => {
  const seg1 = {
    assetKey: "seg-1",
    label: "第01-25集",
    metadata: {
      chapters: [
        { episodeNumber: 1, startSeconds: 0, endSeconds: 120 },
        { episodeNumber: 2, startSeconds: 120, endSeconds: 250 }
      ]
    }
  };
  const seg2 = {
    assetKey: "seg-2",
    label: "第26-50集",
    metadata: {
      chapters: [
        { episodeNumber: 26, startSeconds: 0, endSeconds: 140 },
        { episodeNumber: 27, startSeconds: 140, endSeconds: 290 }
      ]
    }
  };
  const tailEp = {
    assetKey: "ep-28",
    label: "第28集",
    metadata: { episodeNumber: 28 }
  };

  const expanded = expandWorkEpisodes([seg2, tailEp, seg1]);
  assert.deepEqual(expanded.map((e) => e.episodeNumber), [1, 2, 26, 27, 28]);
  assert.equal(expanded[0].variantAssetKey, "seg-1");
  assert.equal(expanded[0].isChapter, true);
  assert.equal(expanded[1].startSeconds, 120);
  assert.equal(expanded[4].variantAssetKey, "ep-28");
  assert.equal(expanded[4].isChapter, false);

  assert.equal(findEpisodeAtTime(seg1.metadata.chapters, 0)?.episodeNumber, 1);
  assert.equal(findEpisodeAtTime(seg1.metadata.chapters, 125)?.episodeNumber, 2);
});
