import test from "node:test";
import assert from "node:assert/strict";

import {
  buildShortDramaProperties,
  inferEpisodeLengthBucket,
  inferPackagingMode,
  planShortDramaPublish,
  splitRichText
} from "./short-drama-publisher.mjs";

test("buildShortDramaProperties maps metadata and infers short-drama defaults", () => {
  const manifest = {
    name: "逆袭短剧测试",
    orientation: "portrait",
    totalEpisodesPacked: 66,
    missingEpisodes: [],
    segments: [
      {
        label: "第01-25集",
        episodeCount: 25,
        chapters: [
          { episodeNumber: 1, startSeconds: 0, endSeconds: 130 },
          { episodeNumber: 2, startSeconds: 130, endSeconds: 265 }
        ]
      },
      {
        label: "第26-50集",
        episodeCount: 25,
        chapters: [
          { episodeNumber: 26, startSeconds: 0, endSeconds: 140 }
        ]
      }
    ]
  };

  assert.equal(inferEpisodeLengthBucket(manifest), "1-3分钟");
  assert.equal(inferPackagingMode(manifest), "分段合集");

  const props = buildShortDramaProperties(
    manifest,
    {
      region: "泰国",
      genres: "BL,甜宠,校园",
      languages: ["泰语", "简中"],
      accessGroups: "BL",
      year: 2026,
      cast: "A / B",
      sourceNote: "internal test"
    },
    { isCreate: true, posterUploadId: "fu_poster_1", posterFilename: "cover.jpg" }
  );

  assert.equal(props["剧名"].title[0].text.content, "逆袭短剧测试");
  assert.equal(props["画幅"].select.name, "竖屏");
  assert.equal(props["状态"].select.name, "连载中");
  assert.equal(props["总集数"].number, 66);
  assert.equal(props["单集时长"].select.name, "1-3分钟");
  assert.equal(props["封装形态"].select.name, "分段合集");
  assert.equal(props["地区"].select.name, "泰国");
  assert.deepEqual(props["题材"].multi_select, [{ name: "BL" }, { name: "甜宠" }, { name: "校园" }]);
  assert.deepEqual(props["可见分组"].multi_select, [{ name: "BL" }]);
  assert.equal(props["海报"].files[0].file_upload.id, "fu_poster_1");
  assert.equal(props["来源备注"].rich_text[0].text.content, "internal test");
});

test("planShortDramaPublish skips sealed published segments and deletes replaced tail blocks", () => {
  const manifest = {
    name: "测试剧",
    notionPageId: "page-1",
    pendingBlockDeletes: [
      { notionBlockId: "blk-tail-old", label: "第51-54集" }
    ],
    segments: [
      {
        label: "第01-25集",
        fileName: "测试剧_第01-25集.mp4",
        notionBlockId: "blk-1",
        notionCaption: "第01-25集\nwwp-chapters:v1 1:0-120"
      },
      {
        label: "第26-50集",
        fileName: "测试剧_第26-50集.mp4",
        // Missing notionBlockId locally, but already present on Notion with exact caption
        notionCaption: "第26-50集\nwwp-chapters:v1 26:0-120"
      },
      {
        label: "第51-75集",
        fileName: "测试剧_第51-75集.mp4",
        notionCaption: "第51-75集\nwwp-chapters:v1 51:0-120"
      }
    ]
  };

  const existingBlocks = [
    {
      id: "blk-1",
      type: "video",
      video: { caption: [{ plain_text: "第01-25集\nwwp-chapters:v1 1:0-120" }] }
    },
    {
      id: "blk-2",
      type: "video",
      video: { caption: [{ plain_text: "第26-50集\nwwp-chapters:v1 26:0-120" }] }
    },
    {
      id: "blk-tail-old",
      type: "video",
      video: { caption: [{ plain_text: "第51-54集\nwwp-chapters:v1 51:0-120" }] }
    }
  ];

  const plan = planShortDramaPublish(manifest, existingBlocks);
  assert.equal(plan.pageAction, "update");
  assert.equal(plan.segmentsToSkip.length, 2);
  assert.equal(plan.segmentsToSkip[0].reason, "already_published");
  assert.equal(plan.segmentsToSkip[1].reason, "matched_existing_block");
  assert.equal(plan.segmentsToSkip[1].notionBlockId, "blk-2");
  assert.equal(plan.segmentsToUpload.length, 1);
  assert.equal(plan.segmentsToUpload[0].label, "第51-75集");
  assert.equal(plan.blocksToDelete.length, 1);
  assert.equal(plan.blocksToDelete[0].notionBlockId, "blk-tail-old");
});

test("splitRichText chunks long text safely under Notion 2000-char limit", () => {
  const longText = "a".repeat(4200);
  const chunks = splitRichText(longText, 1900);
  assert.equal(chunks.length, 3);
  assert.equal(chunks[0].text.content.length, 1900);
  assert.equal(chunks[1].text.content.length, 1900);
  assert.equal(chunks[2].text.content.length, 400);
});
