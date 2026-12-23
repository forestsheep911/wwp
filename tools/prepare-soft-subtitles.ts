import { readFile, writeFile } from "node:fs/promises";
import { checkVtt, subtitleBlock } from "../apps/api/src/playback-subtitles.js";

const [input, output, language, key] = process.argv.slice(2);
if (!input || !output?.endsWith(".vtt") || (language && !key)) {
  throw Error("Usage: node --import tsx tools/prepare-soft-subtitles.ts aligned.srt track.vtt [zh-Hans assetKey]");
}
const source = (await readFile(input, "utf8")).replace(/^\uFEFF/, "").replace(/\r\n?/g, "\n").trim();
const cues = source.split(/\n{2,}/).map((block, i) => {
  const [number, times, ...body] = block.split("\n");
  if (!/^\d+$/.test(number) || !times || body.some(line => /[<>\u0000\uFFFD]/.test(line))) throw Error(`Expected plain UTF-8 SRT at cue ${i+1}`);
  return [times.replaceAll(",", "."), ...body.map(line => line.replaceAll("&", "&amp;"))].join("\n");
});
const vtt = "WEBVTT\n\n" + cues.join("\n\n") + "\n";
checkVtt(vtt);
const block = language ? subtitleBlock(key, language, vtt) : undefined;
await writeFile(output, vtt, {flag:"wx"});
if (block) await writeFile(output + ".block.json", JSON.stringify(block), {flag:"wx"});
console.log({cues:cues.length, bytes:Buffer.byteLength(vtt), spans:block?.code.rich_text.length});
