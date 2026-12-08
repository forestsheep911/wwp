import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

import {
  applyLocalFileSizes,
  buildAssetProperties,
  buildMissingProperties,
  buildReplacementProperties,
  DEFAULT_MAX_ASSETS,
  candidatesFromOrganizerPage,
  comparableUploadFileName,
  metadataOverrideMatches,
  episodeWithinRange,
  parseAssetMetadata,
  playablePlacementIssue,
  resolutionFromDimensions,
  selectablePages
} from "./notion-media-assets-write-series.mjs";

test("local media root overrides inferred spec size with decimal file bytes", () => {
  const mediaRoot = fs.mkdtempSync(path.join(os.tmpdir(), "wwp-media-assets-"));
  fs.writeFileSync(path.join(mediaRoot, "sample.mp4"), Buffer.alloc(6_000_000));
  const candidates = [{
    originalFileName: "sample.mp4",
    metadata: { approximateSizeGb: 9.9 }
  }];
  try {
    const [sized] = applyLocalFileSizes(candidates, mediaRoot);
    assert.notEqual(sized, candidates[0]);
    assert.equal(sized.metadata.approximateSizeGb, 0.01);
    assert.equal(candidates[0].metadata.approximateSizeGb, 9.9);
  } finally {
    fs.rmSync(mediaRoot, { recursive: true, force: true });
  }
});

test("resolution mapping uses measured dimensions when the spec title omits resolution", () => {
  assert.equal(resolutionFromDimensions(1440, 1080), "1080p");
  assert.equal(resolutionFromDimensions(1280, 720), "720p");
  assert.equal(resolutionFromDimensions(3840, 2160), "2160p");
  assert.equal(resolutionFromDimensions(undefined, 1080), undefined);
});

test("episodeWithinRange bounds series asset work before child-page reads", () => {
  assert.equal(episodeWithinRange(123, 123, 130), true);
  assert.equal(episodeWithinRange(122, 123, 130), false);
  assert.equal(episodeWithinRange(131, 123, 130), false);
  assert.equal(episodeWithinRange(7, undefined, undefined), true);
});

test("series asset writer default batch covers a 110-episode season", () => {
  assert.equal(DEFAULT_MAX_ASSETS, 200);
});

test("metadata overrides survive Notion filename punctuation cleanup on the exact episode page", () => {
  const localName = "【AGE】[JOJO&UHA-WING&Kamigami][180253][01][720P][CHS] AVC.mp4";
  const notionName = "【AGE】JOJOUHA-WINGKamigami18025301720PCHS_AVC.mp4";

  assert.equal(comparableUploadFileName(localName), comparableUploadFileName(notionName));
  assert.equal(metadataOverrideMatches({
    sourcePageId: "episode-01",
    mediaBlockId: "media-01",
    originalFileName: notionName
  }, {
    sourcePageId: "episode-01",
    originalFileName: localName
  }), true);
  assert.equal(metadataOverrideMatches({
    sourcePageId: "episode-02",
    mediaBlockId: "media-02",
    originalFileName: notionName
  }, {
    sourcePageId: "episode-01",
    originalFileName: localName
  }), false);
});

const mediaAssetsDataSource = {
  properties: {
    Name: { type: "title" },
    Work: { type: "relation" },
    "Asset Type": { type: "select" },
    "Media Availability": { type: "select" },
    "Display Label": { type: "rich_text" },
    "Episode Number": { type: "number" },
    "Episode End": { type: "number" },
    Resolution: { type: "select" },
    "Video Codec": { type: "select" },
    Container: { type: "select" },
    "Approx Size GB": { type: "number" },
    "Audio Codec": { type: "select" },
    "Audio Channel Layout": { type: "rich_text" },
    "Audio Languages": { type: "multi_select" },
    "Subtitle Languages": { type: "multi_select" },
    "Source Lineage": { type: "multi_select" },
    "Playback Verified": { type: "checkbox" },
    "Hide from Website": { type: "checkbox" },
    "Original File Name": { type: "rich_text" },
    "Source Page ID": { type: "rich_text" },
    "Media Block ID": { type: "rich_text" },
    "Developer Memo": { type: "rich_text" }
  }
};

test("parseAssetMetadata recognizes Korean audio tags in series filenames", () => {
  const metadata = parseAssetMetadata(
    "检察官的提案 第一季 繁 1080p Episode 02",
    "The.Prosecutors.Proposal.S01E02.1080p.h265.kor.cht.mp4",
    2
  );

  assert.deepEqual(metadata.audioLanguages, ["ko"]);
  assert.deepEqual(metadata.subtitleLanguages, ["zh-Hant"]);
  assert.equal(metadata.videoCodec, "hevc");
  assert.equal(metadata.container, "mp4");
});

test("parseAssetMetadata recognizes common Japanese and English filename audio tags", () => {
  const japanese = parseAssetMetadata(
    "赛博朋克：边缘行者 第一季 日语繁 H.265 / Episode 01",
    "Cyberpunk.Edgerunners.2022.S01E01.1080p.hevc.jpn.cht.mp4",
    1
  );
  const english = parseAssetMetadata(
    "火线 第一季 简英 H.265 / Episode 01",
    "The.Wire.2002.S01E01.1080p.hevc.eng.chseng.mp4",
    1
  );

  assert.deepEqual(japanese.audioLanguages, ["ja"]);
  assert.deepEqual(english.audioLanguages, ["en"]);
});

test("parseAssetMetadata recognizes 960p legacy series files", () => {
  const metadata = parseAssetMetadata(
    "北斗神拳 日语 简 H.265 0.13GB/集 / Episode 40",
    "Hokuto.no.Ken.E040.960p.h265.cht.low.mp4",
    40
  );

  assert.equal(metadata.resolution, "960p");
  assert.equal(metadata.videoCodec, "hevc");
  assert.equal(metadata.container, "mp4");
  assert.deepEqual(metadata.subtitleLanguages, ["zh-Hans"]);
});

test("verified spec subtitle label overrides a conflicting filename marker", () => {
  const metadata = parseAssetMetadata(
    "北斗神拳 日语 简 H.265 0.13GB/集 / Episode 40",
    "Hokuto.no.Ken.E040.960p.h265.cht.low.mp4",
    40
  );

  assert.deepEqual(metadata.subtitleLanguages, ["zh-Hans"]);
});

test("series collection metadata preserves the inclusive episode range", () => {
  const metadata = parseAssetMetadata(
    "检察官的提案 第一季 简 1080p Episode 01-05",
    "The.Prosecutors.Proposal.S01E01-E05.1080p.h265.chs.mp4",
    1,
    5
  );

  assert.equal(metadata.episodeNumber, 1);
  assert.equal(metadata.episodeEndNumber, 5);
  const properties = buildAssetProperties(mediaAssetsDataSource, {
    workPageId: "work-page",
    name: "检察官的提案 / Episode 01-05",
    displayLabel: "检察官的提案 第一季 简 1080p / Episode 01-05",
    originalFileName: "The.Prosecutors.Proposal.S01E01-E05.1080p.h265.chs.mp4",
    sourcePageId: "collection-page",
    mediaBlockId: "media-block",
    metadata
  });
  assert.equal(properties["Episode Number"].number, 1);
  assert.equal(properties["Episode End"].number, 5);
});

test("series writer rejects playable files under source specs", () => {
  assert.equal(
    playablePlacementIssue("银河英雄传说 日语中字 原盘 0.08-0.44GB/集", "Galaxy.Heroes.1988.E001.h265.cht.low.mp4")?.kind,
    "playable_media_in_source_spec"
  );
  assert.equal(playablePlacementIssue("银河英雄传说 繁 H.265 0.06-0.23GB/集", "Galaxy.Heroes.1988.E001.h265.cht.low.mp4"), null);
});

test("new upload-backed series assets are visible when no viewing risk is recorded", () => {
  const properties = buildAssetProperties(mediaAssetsDataSource, {
    workPageId: "work-page",
    name: "检察官的提案 / Episode 02",
    displayLabel: "检察官的提案 第一季 繁 1080p / Episode 02",
    originalFileName: "The.Prosecutors.Proposal.S01E02.1080p.h265.kor.cht.mp4",
    sourcePageId: "episode-page",
    mediaBlockId: "media-block",
    metadata: { episodeNumber: 2, resolution: "1080p", videoCodec: "hevc", container: "mp4" }
  });

  assert.equal(properties["Playback Verified"].checkbox, true);
  assert.equal(properties["Hide from Website"].checkbox, false);
});

test("an explicit series visibility hold remains honored", () => {
  const properties = buildAssetProperties(mediaAssetsDataSource, {
    workPageId: "work-page",
    name: "检察官的提案 / Episode 02",
    displayLabel: "检察官的提案 第一季 繁 1080p / Episode 02",
    originalFileName: "The.Prosecutors.Proposal.S01E02.1080p.h265.kor.cht.mp4",
    sourcePageId: "episode-page",
    mediaBlockId: "media-block",
    hideFromWebsite: true,
    visibilityReason: "实测播放无声，等待替换音轨",
    metadata: { episodeNumber: 2, resolution: "1080p", videoCodec: "hevc", container: "mp4" }
  });

  assert.equal(properties["Playback Verified"].checkbox, true);
  assert.equal(properties["Hide from Website"].checkbox, true);
});

test("buildMissingProperties fills empty existing fields without overwriting human values", () => {
  const candidate = {
    workPageId: "work-page",
    name: "检察官的提案 / Episode 02",
    displayLabel: "检察官的提案 第一季 繁 1080p / Episode 02",
    originalFileName: "The.Prosecutors.Proposal.S01E02.1080p.h265.kor.cht.mp4",
    sourcePageId: "episode-page",
    mediaBlockId: "media-block",
    metadata: {
      episodeNumber: 2,
      resolution: "1080p",
      videoCodec: "hevc",
      container: "mp4",
      approximateSizeGb: 0.09,
      audioLanguages: ["ko"],
      subtitleLanguages: ["zh-Hant"],
      sourceLineage: ["encode", "WEB-DL"]
    }
  };
  const existingPage = {
    properties: {
      Name: { type: "title", title: [{ plain_text: "检察官的提案 / Episode 02" }] },
      Work: { type: "relation", relation: [{ id: "work-page" }] },
      Resolution: { type: "select", select: { name: "720p" } },
      "Audio Languages": { type: "multi_select", multi_select: [] },
      "Approx Size GB": { type: "number", number: null },
      "Source Page ID": { type: "rich_text", rich_text: [] },
      "Media Block ID": { type: "rich_text", rich_text: [] },
      "Playback Verified": { type: "checkbox", checkbox: true },
      "Hide from Website": { type: "checkbox", checkbox: false }
    }
  };

  const patch = buildMissingProperties(mediaAssetsDataSource, existingPage, candidate);

  assert.equal(patch.Resolution, undefined);
  assert.equal(patch["Playback Verified"], undefined);
  assert.equal(patch["Hide from Website"], undefined);
  assert.deepEqual(patch["Audio Languages"], { multi_select: [{ name: "ko" }] });
  assert.deepEqual(patch["Approx Size GB"], { number: 0.09 });
  assert.equal(patch["Source Page ID"].rich_text[0].text.content, "episode-page");
  assert.equal(patch["Media Block ID"].rich_text[0].text.content, "media-block");
});

test("buildReplacementProperties changes only explicitly allowed technical fields", () => {
  const candidate = {
    workPageId: "work-page",
    name: "银河英雄传说 / Episode 01",
    displayLabel: "银河英雄传说 简 H.265 0.08-0.44GB/集 / Episode 01",
    originalFileName: "Galaxy.Heroes.1988.E001.mp4",
    sourcePageId: "episode-page",
    mediaBlockId: "media-block",
    replaceExistingFields: ["Subtitle Languages"],
    metadata: { episodeNumber: 1, subtitleLanguages: ["zh-Hans"] }
  };
  const existingPage = {
    properties: {
      Name: { type: "title", title: [{ plain_text: "银河英雄传说 / Episode 01" }] },
      Work: { type: "relation", relation: [{ id: "work-page" }] },
      "Subtitle Languages": { type: "multi_select", multi_select: [{ name: "zh-Hant" }] },
      "Playback Verified": { type: "checkbox", checkbox: true },
      "Hide from Website": { type: "checkbox", checkbox: false }
    }
  };

  const patch = buildReplacementProperties(mediaAssetsDataSource, existingPage, candidate);

  assert.deepEqual(patch, {
    "Subtitle Languages": { multi_select: [{ name: "zh-Hans" }] }
  });
  assert.equal(patch.Name, undefined);
  assert.equal(patch["Display Label"], undefined);
  assert.equal(patch.Work, undefined);
  assert.equal(patch["Playback Verified"], undefined);
  assert.equal(patch["Hide from Website"], undefined);
});

test("buildReplacementProperties supports explicit audio compatibility corrections", () => {
  const patch = buildReplacementProperties(mediaAssetsDataSource, {
    properties: {
      "Audio Codec": { type: "select", select: { name: "aac" } },
      "Audio Channel Layout": { type: "rich_text", rich_text: [{ plain_text: "5.1" }] }
    }
  }, {
    name: "铁拳教育 第一季 / Episode 01",
    replaceExistingFields: ["Audio Codec", "Audio Channel Layout"],
    metadata: { audioCodec: "aac", audioChannelLayout: "2.0" }
  });

  assert.deepEqual(patch, {
    "Audio Channel Layout": { rich_text: [{ text: { content: "2.0" } }] }
  });
});

test("buildReplacementProperties rejects protected fields", () => {
  assert.throws(
    () => buildReplacementProperties(mediaAssetsDataSource, { properties: {} }, {
      name: "unsafe",
      replaceExistingFields: ["Hide from Website"],
      metadata: {}
    }),
    /protected or unknown fields/
  );
});

test("buildReplacementProperties is idempotent after the correction is present", () => {
  const displayLabel = "银河英雄传说 简 H.265 0.08-0.44GB/集";
  const patch = buildReplacementProperties(mediaAssetsDataSource, {
    properties: {
      Name: { type: "title", title: [{ plain_text: displayLabel }] },
      "Display Label": { type: "rich_text", rich_text: [{ plain_text: displayLabel }] },
      "Subtitle Languages": { type: "multi_select", multi_select: [{ name: "zh-Hans" }] }
    }
  }, {
    name: displayLabel,
    canonicalSpecTitle: displayLabel,
    displayLabel,
    replaceExistingFields: ["Name", "Display Label", "Subtitle Languages"],
    metadata: { subtitleLanguages: ["zh-Hans"] }
  });

  assert.deepEqual(patch, {});
});

test("buildReplacementProperties rejects partial title corrections", () => {
  for (const field of ["Name", "Display Label"]) {
    assert.throws(() => buildReplacementProperties(mediaAssetsDataSource, { properties: {} }, {
      name: "规格标题",
      displayLabel: "规格标题",
      canonicalSpecTitle: "规格标题",
      replaceExistingFields: [field],
      metadata: {}
    }), /must replace Name and Display Label together/u);
  }
});

test("series writer consumes a bounded manual organizer report without another episode scan", () => {
  const organizerPage = {
    pageId: "work-page",
    title: "银河英雄传说 銀河英雄伝説 (1988)",
    specPages: [{
      pageId: "spec-page",
      title: "银河英雄传说 繁 H.265 0.08-0.44GB/集",
      episodePages: [
        { pageId: "episode-1", title: "Episode 01-05", episodeNumber: 1, episodeEndNumber: 5 },
        { pageId: "episode-2", title: "Episode 06", episodeNumber: 6 }
      ]
    }],
    specMedia: [
      {
        blockId: "media-1",
        name: "Galaxy.Heroes.1988.E001-E005.832x624.h265.cht.low.mp4",
        playable: true,
        structuralStatus: "valid_episode_media",
        path: [
          "银河英雄传说 銀河英雄伝説 (1988)",
          "child_page:银河英雄传说 繁 H.265 0.08-0.44GB/集",
          "child_page:Episode 01-05",
          "video"
        ]
      },
      {
        blockId: "media-2",
        name: "Galaxy.Heroes.1988.E006.832x624.h265.cht.low.mp4",
        playable: true,
        structuralStatus: "valid_episode_media",
        path: [
          "银河英雄传说 銀河英雄伝説 (1988)",
          "child_page:银河英雄传说 繁 H.265 0.08-0.44GB/集",
          "child_page:Episode 06",
          "video"
        ]
      }
    ]
  };

  assert.equal(selectablePages({ pages: [organizerPage] }, 0, 1, false, false).length, 1);
  const result = candidatesFromOrganizerPage(organizerPage);
  assert.equal(result.issues.length, 0);
  assert.equal(result.candidates.length, 2);
  assert.equal(result.candidates[0].specPageId, "spec-page");
  assert.equal(result.candidates[0].sourcePageId, "episode-1");
  assert.equal(result.candidates[0].mediaBlockId, "media-1");
  assert.equal(result.candidates[0].metadata.episodeNumber, 1);
  assert.equal(result.candidates[0].metadata.episodeEndNumber, 5);
});
