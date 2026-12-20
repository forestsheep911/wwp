import assert from "node:assert/strict";
import test from "node:test";

import type { CacheJob, MediaVariant, SearchResult } from "@wwpdw/shared";
import {
  availabilityLabel,
  basicInfoLine,
  bestDetailSummary,
  bestSummary,
  groupEpisodeVariantsBySpec,
  jobMessageLabel,
  variantHasSizeMetadata,
  variantEpisodeLabel,
  variantSpecLabels,
  variantSpecText,
  variantsNeedDefaultEditionLabel
} from "../src/cinema/format";

test("queued preparation jobs show their live queue position", () => {
  const job: CacheJob = {
    id: "job-2",
    assetKey: "film-2",
    title: "第二部影片",
    source: "Notion",
    status: "queued",
    progress: 0,
    message: "Waiting for a cache worker.",
    queuePosition: 2,
    queueLength: 4,
    createdAt: "2026-07-28T00:00:00.000Z",
    updatedAt: "2026-07-28T00:00:00.000Z"
  };

  assert.equal(jobMessageLabel(job), "准备排队中 · 第 2 位，共 4 项");
});

test("combined episode ranges are grouped and sorted with numbered chapters", () => {
  const base: MediaVariant = { assetKey: "base", label: "", sourceUrl: "https://example.local/video.mp4", kind: "video", summary: "" };
  const chapters = { ...base, assetKey: "83", label: "第83-85集", metadata: { episodeNumber: 83, episodeEndNumber: 85 } };
  const combined = { ...base, assetKey: "1", label: "第01–33集合并版" };
  const [group] = groupEpisodeVariantsBySpec("顶级差距", [chapters, combined]);
  assert.deepEqual(group.variants.map((variant) => variant.assetKey), ["1", "83"]);
  assert.equal(variantEpisodeLabel(combined), "第1-33集");
  assert.equal(group.episodeCount, 36);
});

function result(overrides: Partial<SearchResult>): SearchResult {
  return {
    assetKey: "test-movie",
    title: "测试影片",
    source: "Notion collection",
    sourceUrl: "https://example.local/movie",
    durationLabel: "",
    updatedAt: "2026-07-06T00:00:00.000Z",
    summary: "",
    ...overrides
  };
}

test("bestSummary keeps real metadata descriptions", () => {
  assert.equal(
    bestSummary(result({
      summary: "已整理 3 个可播放规格，可直接选择版本观看。",
      metadata: {
        description: "这是一段真正的影片简介。"
      }
    })),
    "这是一段真正的影片简介。"
  );
});

test("bestSummary hides generated playable-spec summaries when movie metadata is missing", () => {
  assert.equal(
    bestSummary(result({
      summary: "3 playable specs found in this movie entry"
    })),
    "暂无影片简介"
  );

  assert.equal(
    bestDetailSummary(result({
      summary: "已整理 3 个可播放规格，可直接选择版本观看。"
    })),
    "暂无影片简介"
  );
});

test("bestSummary ignores metadata status labels and falls back to a real plot", () => {
  assert.equal(
    bestSummary(result({
      summary: "已整理 3 个可播放规格，可直接选择版本观看。",
      metadata: {
        info: "partial",
        external: {
          omdb: {
            source: "omdb",
            fetchedAt: "2026-07-06T00:00:00.000Z",
            plot: "A real plot from a metadata provider."
          }
        }
      }
    })),
    "A real plot from a metadata provider."
  );
});

test("basicInfoLine hides long slash-separated cast dumps", () => {
  assert.equal(
    basicInfoLine(result({
      metadata: {
        description: "一段真正的影片简介。",
        info: "安德鲁·加菲尔德 / 克莱尔·芙伊 / 妮可拉·考夫兰 / 杰西卡·古宁 / 朗可卡·莎格蕾 / 依莱·阿诺斯 / 珍妮弗·穆德 / 菲尼克斯·拉罗什 / 马克·希普 / 达斯汀·德姆瑞·伯恩斯"
      }
    })),
    ""
  );
});

test("basicInfoLine displays organization roles without merging their meaning", () => {
  assert.equal(
    basicInfoLine(result({
      metadata: {
        productionCompanies: ["A24", "Plan B Entertainment"],
        studios: ["Studio Ponoc"],
        distributors: ["Toho（日本院线）"]
      }
    })),
    "制作：A24 / Plan B Entertainment · 工作室：Studio Ponoc · 发行：Toho（日本院线）"
  );
});

test("variantSpecLabels formats Media Assets metadata as structured tags", () => {
  const variant: MediaVariant = {
    assetKey: "media-assets-elio-1080p",
    label: "地球特派员 简英 1.72GB",
    sourceUrl: "https://example.local/elio.mp4",
    kind: "file",
    summary: "Structured Media Assets row.",
    metadata: {
      structuredSource: "media_assets",
      resolution: "1080p",
      videoCodec: "HEVC",
      container: "mp4",
      edition: "Director's Cut",
      durationSeconds: 7_920,
      approximateSizeGb: 1.72,
      subtitleLanguages: ["zh-Hans", "en"],
      sourceLineage: ["encode"]
    }
  };

  assert.deepEqual(variantSpecLabels(variant), [
    "导演剪辑版",
    "1080p",
    "2小时12分",
    "简英",
    "1.72G"
  ]);
  assert.equal(variantSpecText("地球特派员 Elio (2025)", variant), "导演剪辑版 / 1080p / 2小时12分 / 简英 / 1.72G");
  assert.equal(variantHasSizeMetadata(variant), true);
});

test("variantSpecLabels hides a lone default theatrical edition", () => {
  const variant: MediaVariant = {
    assetKey: "pressure-compact",
    label: "诺曼底72小时 简英 1.01GB",
    sourceUrl: "https://example.local/pressure.mp4",
    kind: "file",
    summary: "Structured Media Assets row.",
    metadata: {
      structuredSource: "media_assets",
      edition: "theatrical",
      resolution: "1080p",
      subtitleLanguages: ["zh-Hans", "en"],
      approximateSizeGb: 1.01
    }
  };

  assert.deepEqual(variantSpecLabels(variant), ["1080p", "简英", "1.01G"]);
});

test("variantSpecLabels keeps dubbed and original-audio variants visibly distinct", () => {
  const base: MediaVariant = {
    assetKey: "1917-1080p",
    label: "1917 中英双语字幕烧录 1080p H.265 4.36GB",
    sourceUrl: "https://example.local/1917.mp4",
    kind: "file",
    summary: "Structured Media Assets row.",
    metadata: {
      structuredSource: "media_assets",
      resolution: "1080p",
      subtitleLanguages: ["zh-Hans", "en"],
      approximateSizeGb: 4.36
    }
  };

  const mandarin: MediaVariant = {
    ...base,
    assetKey: "1917-mandarin-1080p",
    metadata: { ...base.metadata, audioLanguages: ["zh-Mandarin"] }
  };
  const english: MediaVariant = {
    ...base,
    assetKey: "1917-english-1080p",
    metadata: { ...base.metadata, audioLanguages: ["en"] }
  };

  assert.deepEqual(variantSpecLabels(mandarin), ["1080p", "国配", "简英", "4.36G"]);
  assert.deepEqual(variantSpecLabels(english), ["1080p", "英语", "简英", "4.36G"]);
});

test("variantSpecLabels can show theatrical when sibling cuts require distinction", () => {
  const theatrical: MediaVariant = {
    assetKey: "film-theatrical",
    label: "影片 4.2GB",
    sourceUrl: "https://example.local/theatrical.mp4",
    kind: "file",
    summary: "Theatrical cut.",
    metadata: { structuredSource: "media_assets", edition: "theatrical", resolution: "1080p" }
  };
  const extended: MediaVariant = {
    assetKey: "film-extended",
    label: "影片 加长版 4.8GB",
    sourceUrl: "https://example.local/extended.mp4",
    kind: "file",
    summary: "Extended cut.",
    metadata: { structuredSource: "media_assets", edition: "extended", resolution: "1080p" }
  };

  assert.equal(variantsNeedDefaultEditionLabel([theatrical, extended]), true);
  assert.deepEqual(variantSpecLabels(theatrical, { includeDefaultEdition: true }), ["院线版", "1080p"]);
  assert.deepEqual(variantSpecLabels(extended, { includeDefaultEdition: true }), ["加长版", "1080p"]);
});

test("variantSpecText falls back to cleaned labels without structured metadata", () => {
  const variant: MediaVariant = {
    assetKey: "legacy-elio",
    label: "地球特派员 简英 1.72GB",
    sourceUrl: "https://example.local/elio.mp4",
    kind: "file",
    summary: "Legacy page variant."
  };

  assert.deepEqual(variantSpecLabels(variant), []);
  assert.equal(variantSpecText("地球特派员 Elio (2025)", variant), "简英 1.72GB");
  assert.equal(variantHasSizeMetadata(variant), false);
});

test("variantSpecText shows a collection episode range", () => {
  const variant: MediaVariant = {
    assetKey: "collection-01-05",
    label: "剧集合集 / Episode 01-05",
    sourceUrl: "https://example.local/collection-01-05.mp4",
    kind: "file",
    summary: "Structured Media Assets row.",
    metadata: {
      structuredSource: "media_assets",
      episodeNumber: 1,
      episodeEndNumber: 5,
      subtitleLanguages: ["zh-Hans"],
      approximateSizeGb: 4.82
    }
  };

  assert.equal(variantSpecText("剧集", variant), "第1-5集 / 简 / 4.82G");
});

test("groupEpisodeVariantsBySpec keeps each spec together and orders its episodes", () => {
  const variants: MediaVariant[] = [
    {
      assetKey: "small-episode-2",
      label: "检察官的提案 第一季 繁 0.35GB / Episode 02",
      sourceUrl: "https://example.local/small-2.mp4",
      kind: "file",
      summary: "Structured Media Assets row.",
      sourceBreadcrumb: ["检察官的提案 第一季", "检察官的提案 第一季 繁 0.35GB"],
      metadata: { structuredSource: "media_assets", episodeNumber: 2, resolution: "1080p", subtitleLanguages: ["zh-Hant"], approximateSizeGb: 0.35 }
    },
    {
      assetKey: "full-episode-1",
      label: "检察官的提案 第一季 繁 1080p / Episode 01",
      sourceUrl: "https://example.local/full-1.mp4",
      kind: "file",
      summary: "Structured Media Assets row.",
      sourceBreadcrumb: ["检察官的提案 第一季", "检察官的提案 第一季 繁 1080p"],
      metadata: { structuredSource: "media_assets", episodeNumber: 1, resolution: "1080p", subtitleLanguages: ["zh-Hant"], approximateSizeGb: 1.04 }
    },
    {
      assetKey: "small-episode-1",
      label: "检察官的提案 第一季 繁 0.35GB / Episode 01",
      sourceUrl: "https://example.local/small-1.mp4",
      kind: "file",
      summary: "Structured Media Assets row.",
      sourceBreadcrumb: ["检察官的提案 第一季", "检察官的提案 第一季 繁 0.35GB"],
      metadata: { structuredSource: "media_assets", episodeNumber: 1, resolution: "1080p", subtitleLanguages: ["zh-Hant"], approximateSizeGb: 0.35 }
    },
    {
      assetKey: "full-episode-2",
      label: "检察官的提案 第一季 繁 1080p / Episode 02",
      sourceUrl: "https://example.local/full-2.mp4",
      kind: "file",
      summary: "Structured Media Assets row.",
      sourceBreadcrumb: ["检察官的提案 第一季", "检察官的提案 第一季 繁 1080p"],
      metadata: { structuredSource: "media_assets", episodeNumber: 2, resolution: "1080p", subtitleLanguages: ["zh-Hant"], approximateSizeGb: 1.08 }
    }
  ];

  assert.deepEqual(
    groupEpisodeVariantsBySpec("检察官的提案 第一季", variants).map((group) => ({
      labels: group.labels,
      episodes: group.variants.map((variant) => variant.metadata?.episodeNumber)
    })),
    [
      { labels: ["1080p", "繁"], episodes: [1, 2] },
      { labels: ["1080p", "繁", "0.35G"], episodes: [1, 2] }
    ]
  );
});

test("groupEpisodeVariantsBySpec merges episode rows with matching displayed specs", () => {
  const variants: MediaVariant[] = [5, 6, 7].map((episodeNumber) => ({
    assetKey: `episode-${episodeNumber}`,
    label: `示例剧集 第${episodeNumber}集 1080p 繁 0.7GB`,
    sourceUrl: `https://example.local/${episodeNumber}.mp4`,
    sourcePageId: `episode-page-${episodeNumber}`,
    kind: "file",
    summary: "Structured Media Assets row.",
    metadata: {
      mediaAssetPageId: `media-asset-${episodeNumber}`,
      episodeNumber,
      resolution: "1080p",
      subtitleLanguages: ["zh-Hant"],
      approximateSizeGb: 0.7
    }
  }));

  const [group] = groupEpisodeVariantsBySpec("示例剧集", variants);
  assert.equal(groupEpisodeVariantsBySpec("示例剧集", variants).length, 1);
  assert.deepEqual(group.labels, ["1080p", "繁", "0.7G"]);
  assert.deepEqual(group.variants.map((variant) => variant.metadata?.episodeNumber), [5, 6, 7]);
});

test("groupEpisodeVariantsBySpec counts and labels collection coverage", () => {
  const variants: MediaVariant[] = [
    {
      assetKey: "collection-1",
      label: "剧集 简 4.8GB/合集 / Episode 01-05",
      sourceUrl: "https://example.local/1.mp4",
      kind: "file",
      summary: "Structured Media Assets row.",
      sourceBreadcrumb: ["剧集", "剧集 简 4.8GB/合集"],
      metadata: { episodeNumber: 1, episodeEndNumber: 5, subtitleLanguages: ["zh-Hans"] }
    },
    {
      assetKey: "collection-2",
      label: "剧集 简 4.7GB/合集 / Episode 06-10",
      sourceUrl: "https://example.local/2.mp4",
      kind: "file",
      summary: "Structured Media Assets row.",
      sourceBreadcrumb: ["剧集", "剧集 简 4.8GB/合集"],
      metadata: { episodeNumber: 6, episodeEndNumber: 10, subtitleLanguages: ["zh-Hans"] }
    }
  ];

  const [group] = groupEpisodeVariantsBySpec("剧集", variants);
  assert.equal(group.episodeCount, 10);
  assert.equal(group.rangeLabel, "第1-10集");
});

test("availability counts distinct episodes across editions, ranges and chapter bundles", () => {
  const video: MediaVariant = { assetKey: "one", label: "高清", kind: "video", summary: "", sourceUrl: "" };
  const episodes = Array.from({ length: 30 }, (_, index) => ({
    ...video, assetKey: "e" + index, metadata: { episodeNumber: index + 1 }
  }));
  assert.equal(availabilityLabel(), "");
  assert.equal(availabilityLabel([video, { ...video, assetKey: "two" }]), "2 个规格");
  assert.equal(availabilityLabel(episodes), "30 集");
  assert.equal(availabilityLabel([
    { ...video, metadata: { episodeNumber: 4, episodeEndNumber: 9 } },
    { ...video, assetKey: "other", metadata: { episodeNumber: 12, episodeEndNumber: 13 } }
  ]), "8 集");
  assert.equal(availabilityLabel([
    ...episodes,
    { ...video, metadata: { episodeNumber: 1, episodeEndNumber: 31 } },
    { ...video, assetKey: "bundle", metadata: { chapters: [
      { episodeNumber: 31, startSeconds: 0 },
      { episodeNumber: 32, startSeconds: 45 }
    ] } }
  ]), "32 集");
});
