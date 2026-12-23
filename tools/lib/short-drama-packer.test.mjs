import assert from "node:assert/strict";
import test from "node:test";
import { parseChaptersFromText } from "../../packages/shared/src/chapters.ts";
import {
  buildChaptersFromDurations,
  buildFfmetadataChapters,
  buildSegmentNotionCaption,
  canLosslessConcat,
  detectOrientationFromProbes,
  discoverEpisodeEntries,
  parseEpisodeNumberFromFilename,
  planShortDramaSegments
} from "./short-drama-packer.mjs";

test("discoverEpisodeEntries naturally sorts Chinese/English/numeric episode filenames and reports gaps", () => {
  assert.equal(parseEpisodeNumberFromFilename("第10集.mp4"), 10);
  assert.equal(parseEpisodeNumberFromFilename("EP03_1080p.mp4"), 3);
  assert.equal(parseEpisodeNumberFromFilename("01.mp4"), 1);
  assert.equal(parseEpisodeNumberFromFilename("短剧名_25.mp4"), 25);

  const discovered = discoverEpisodeEntries([
    "drama/10.mp4",
    "drama/2.mp4",
    "drama/1.mp4",
    "drama/._1.mp4",
    "drama/._8.mp4",
    "drama/4.mp4",
    "drama/readme.txt"
  ]);
  assert.deepEqual(discovered.episodes.map((e) => e.episodeNumber), [1, 2, 4, 10]);
  assert.deepEqual(discovered.missingEpisodes, [3, 5, 6, 7, 8, 9]);
  assert.deepEqual(discovered.duplicates, []);
});

test("planShortDramaSegments handles 66 episodes then incremental refill to 80 without touching sealed segments", () => {
  const makeEps = (count) => Array.from({ length: count }, (_, i) => ({
    episodeNumber: i + 1,
    filePath: `/src/${String(i + 1).padStart(2, "0")}.mp4`,
    fileName: `${String(i + 1).padStart(2, "0")}.mp4`
  }));

  // First batch: 66 episodes with segmentSize=25 -> [1-25 full, 26-50 full, 51-66 tail]
  const batch1 = planShortDramaSegments(makeEps(66), { segmentSize: 25, prefix: "my_drama" });
  assert.equal(batch1.createdSegments.length, 3);
  assert.deepEqual(
    batch1.createdSegments.map((s) => [s.startEpisode, s.endEpisode, s.status]),
    [[1, 25, "full"], [26, 50, "full"], [51, 66, "tail"]]
  );

  // Second batch: arrives up to 80 episodes. Default append-if-large (minTailKeep=10) keeps 51-66 (16 eps) untouched!
  const batch2Append = planShortDramaSegments(makeEps(80), {
    segmentSize: 25,
    minTailKeep: 10,
    tailPolicy: "append-if-large",
    previousSegments: batch1.createdSegments,
    prefix: "my_drama"
  });
  assert.equal(batch2Append.keptSegments.length, 3);
  assert.equal(batch2Append.replacedSegments.length, 0);
  assert.deepEqual(
    batch2Append.createdSegments.map((s) => [s.startEpisode, s.endEpisode, s.status]),
    [[67, 80, "tail"]]
  );

  // If tail-policy is merge-tail (or prior tail was tiny like 51-53), sealed 1-25 and 26-50 stay untouched while tail is repacked!
  const tinyTailPrior = [
    { startEpisode: 1, endEpisode: 25, episodeCount: 25, status: "full", label: "第01-25集", fileName: "d_ep01-25.mp4" },
    { startEpisode: 26, endEpisode: 50, episodeCount: 25, status: "full", label: "第26-50集", fileName: "d_ep26-50.mp4" },
    { startEpisode: 51, endEpisode: 53, episodeCount: 3, status: "tail", label: "第51-53集", fileName: "d_ep51-53.mp4" }
  ];
  const batch2MergeTiny = planShortDramaSegments(makeEps(80), {
    segmentSize: 25,
    minTailKeep: 10,
    tailPolicy: "append-if-large",
    previousSegments: tinyTailPrior,
    prefix: "d"
  });
  assert.deepEqual(batch2MergeTiny.keptSegments.map((s) => [s.startEpisode, s.endEpisode]), [[1, 25], [26, 50]]);
  assert.deepEqual(batch2MergeTiny.replacedSegments.map((s) => [s.startEpisode, s.endEpisode]), [[51, 53]]);
  assert.deepEqual(
    batch2MergeTiny.createdSegments.map((s) => [s.startEpisode, s.endEpisode, s.status]),
    [[51, 75, "full"], [76, 80, "tail"]]
  );
});

test("buildChaptersFromDurations produces exact timestamps, FFMETADATA, and round-trip Notion caption", () => {
  const { chapters, totalDurationSeconds } = buildChaptersFromDurations([
    { episodeNumber: 51, durationSeconds: 132.5 },
    { episodeNumber: 52, durationSeconds: 145.0 },
    { episodeNumber: 53, durationSeconds: 120.2 }
  ]);
  assert.equal(totalDurationSeconds, 397.7);
  assert.deepEqual(chapters, [
    { episodeNumber: 51, startSeconds: 0, endSeconds: 132.5 },
    { episodeNumber: 52, startSeconds: 132.5, endSeconds: 277.5 },
    { episodeNumber: 53, startSeconds: 277.5, endSeconds: 397.7 }
  ]);

  const caption = buildSegmentNotionCaption("第51-53集", chapters);
  assert.deepEqual(parseChaptersFromText(caption), chapters);

  const ffmeta = buildFfmetadataChapters(chapters);
  assert.match(ffmeta, /START=0\nEND=132500\ntitle=第51集/);
  assert.match(ffmeta, /START=132500\nEND=277500\ntitle=第52集/);
});

test("canLosslessConcat and detectOrientationFromProbes check stream compatibility and portrait aspect", () => {
  const portraitProbes = [
    { videoCodec: "h264", width: 1080, height: 1920, pixFmt: "yuv420p", audioCodec: "aac", audioSampleRate: 48000, audioChannels: 2 },
    { videoCodec: "h264", width: 1080, height: 1920, pixFmt: "yuv420p", audioCodec: "aac", audioSampleRate: 48000, audioChannels: 2 }
  ];
  assert.equal(canLosslessConcat(portraitProbes), true);
  assert.equal(detectOrientationFromProbes(portraitProbes), "portrait");

  const mismatched = [
    portraitProbes[0],
    { ...portraitProbes[0], width: 720, height: 1280 }
  ];
  assert.equal(canLosslessConcat(mismatched), false);
});
