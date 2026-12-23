// node --import tsx tools/notion-soft-subtitles.mjs track.vtt zh-Hans assetKey [--apply]
import { readFile } from "node:fs/promises";
import { Client } from "@notionhq/client";
import { createPacedFetch } from "./lib/notion-request-limiter.mjs";
import { projectEnv } from "./lib/project-secrets.mjs";
import { subtitleBlock, subtitlePage, readSubtitleBlocks } from "../apps/api/src/playback-subtitles.ts";

const [file, language, key, action, ...extra] = process.argv.slice(2);
if (!file || !key || (action && action !== "--apply") || extra.length) {
  throw Error("Expected track.vtt language assetKey [--apply]");
}
const vtt = await readFile(file, "utf8");
const block = subtitleBlock(key, language, vtt);
const pageId = key.split("-media-asset-")[1];
const auth = action ? projectEnv("NOTION_WRITE_TOKEN") || projectEnv("NOTION_TOKEN") : projectEnv("NOTION_READ_ONLY_TOKEN");
const db = projectEnv("NOTION_MEDIA_ASSETS_DATA_SOURCE_ID");
if (!auth || !db) throw Error("Media Assets configuration unavailable");
const notion = new Client({ auth, fetch: createPacedFetch(globalThis.fetch), logger: () => {} });
const plain = spans => spans?.map(item => item.plain_text).join("") ?? "";
const compact = id => id?.replaceAll("-", "").toLowerCase();

async function publish() {
  const page = await notion.pages.retrieve({page_id: pageId});
  const props = page.properties;
  const source = plain(props?.["Source Page ID"]?.rich_text);
  const title = plain(props?.["Display Label"]?.rich_text) || plain(Object.values(props ?? {}).find(p => p.type === "title")?.title);
  if (page.archived || page.in_trash || compact(page.parent?.data_source_id) !== compact(db)
    || !plain(props?.["Media Block ID"]?.rich_text) || !source
    || key !== `notion-page-${source}-media-asset-${compact(page.id)}`
    || subtitlePage(key, title) !== pageId) throw Error("Expected the exact soft-subtitle Media Assets row with a bound video");

  async function existing() {
    const list = await notion.blocks.children.list({block_id: pageId, page_size: 100});
    const matching = list.results.filter(item => item.type === "code" && plain(item.code.caption) === block.code.caption[0].text.content);
    if (list.has_more || matching.length > 1) throw Error("Ambiguous subtitle destination");
    if (matching.length && readSubtitleBlocks(key, [matching[0].code])?.[0]?.vtt !== vtt) {
      throw Error("Different track already exists. Preserve it for review.");
    }
    if (!matching.length && list.results.length === 100) throw Error("No room in first page of blocks");
    return matching.length === 1;
  }
  if (await existing()) return "Matching subtitle verified";
  if (!action) return "Dry run passed. No changes made.";
  await notion.blocks.children.append({block_id: pageId, children: [block]});
  if (!await existing()) throw Error("Subtitle readback failed");
  return "Subtitle written and verified";
}

try { console.log(await publish()); }
catch (error) {
  console.error(error.code ? `Notion request failed (${error.code})` : error.message);
  process.exitCode = 1;
}
