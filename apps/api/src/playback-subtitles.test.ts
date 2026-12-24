import test from "node:test";
import assert from "node:assert/strict";
import { checkVtt, playbackSubtitles, readSubtitleBlocks, subtitleBlock } from "./playback-subtitles.js";

const page = "2".repeat(32);
const key = "notion-page-" + "1".repeat(32) + "-media-asset-" + page;
const vtt = "WEBVTT\n\n00:00:02.725 --> 00:00:05.127\n" + "字幕".repeat(500) + "\n";
function code(lang: string) {
  const spans = (list: {text: {content: string}}[]) => list.map(span => ({plain_text: span.text.content}));
  const {code} = subtitleBlock(key, lang, vtt);
  return {caption: spans(code.caption), rich_text: spans(code.rich_text)};
}

test("only the exact Media Assets variant receives subtitle tracks in block order", async () => {
  const blocks = [code("zh-Hans"), code("en"), code("en")];
  assert.equal(blocks[0].rich_text.length, 2);
  assert.equal(readSubtitleBlocks(key.replace(page, "3".repeat(32)), blocks), undefined);
  const source = { async subtitles(id: string, assetKey: string) {
    assert.equal(id, page);
    return readSubtitleBlocks(assetKey, blocks);
  }};
  assert.deepEqual(await playbackSubtitles(source, key, "日语原声 简体软字幕"), [
    {language:"zh-Hans", vtt}, {language:"en", vtt}
  ]);
});

test("legacy playback skips Notion and read errors preserve video playback", async () => {
  let calls = 0;
  const source = {async subtitles() { calls++; throw Error("offline"); }};
  assert.equal(await playbackSubtitles(source, key, "日语原声 简体烧录"), undefined);
  assert.equal(await playbackSubtitles(source, "mock", "软字幕"), undefined);
  assert.equal(calls, 0);
  assert.equal(await playbackSubtitles(source, key, "软字幕"), undefined);
  assert.equal(calls, 1);
});

test("invalid cues, wrong headers and unsupported languages fail closed", () => {
  assert.throws(() => checkVtt(vtt.replace("05.127", "01.127")));
  assert.throws(() => checkVtt(vtt.replace("WEBVTT", "STYLE")));
  assert.throws(() => subtitleBlock(key, "<img>", vtt));
  const broken = {...code("en"), rich_text: [{plain_text:"not vtt"}]};
  assert.deepEqual(readSubtitleBlocks(key, [broken, code("ja")]), [{language:"ja", vtt}]);
});

test("bilingual and monolingual tracks coexist in default order", () => {
  const languages = ["zh-Hans", "zh-Hant", "en", "zh-Hans-x-en", "zh-Hant-x-en"];
  assert.deepEqual(readSubtitleBlocks(key, languages.map(code))?.map(t => t.language), languages);
});
