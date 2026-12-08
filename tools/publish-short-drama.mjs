import dns from "node:dns";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { Client } from "@notionhq/client";
import { HttpsProxyAgent } from "https-proxy-agent";
import nodeFetch from "node-fetch";

import { config as loadProjectSecrets, projectEnv } from "./lib/project-secrets.mjs";
import { createCoordinatedNotionFetch, uploadPosterAttachment, uploadProjectAttachment } from "./lib/notion-attachment-transport.mjs";
import {
  buildShortDramaProperties,
  planShortDramaPublish,
  splitRichText
} from "./lib/short-drama-publisher.mjs";

function printHelp() {
  console.log(`Usage:
  pnpm run short-drama:publish -- --manifest <short-drama-pack.json> [options]

Default mode is dry-run. Pass --apply to create/update the Notion page and upload new segments.

Options:
  --manifest <path>       Path to short-drama-pack.json created by short-drama:pack (required)
  --page-id <id>          Existing Notion page ID (overrides manifest.notionPageId)
  --title <text>          剧名 (defaults to manifest.name)
  --aliases <text>        别名 / 原名
  --cast <text>           主演 (comma or slash separated)
  --region <text>         地区 (大陆|泰国|日本|韩国|港台|欧美|其他)
  --genres <list>         题材 (comma-separated, e.g. BL,甜宠,校园)
  --orientation <val>     画幅 (竖屏|横屏|portrait|landscape; defaults to manifest.orientation)
  --languages <list>      字幕 / 语言 (comma-separated, e.g. 国语,简中)
  --status <text>         状态 (已完结|连载中|待补全)
  --total-episodes <n>    总集数 (defaults to manifest.totalEpisodesPacked)
  --episode-length <txt>  单集时长 (1-3分钟|3-10分钟|10-30分钟|30分钟以上)
  --packaging <txt>       封装形态 (分段合集|整部合集|逐集单文件)
  --edition <list>        版本 (comma-separated, e.g. 未删减,去水印)
  --year <n>              年份
  --summary <text>        简介
  --access-groups <list>  可见分组 (comma-separated, e.g. BL,成人向; omit for all extras members)
  --source-note <text>    来源备注 (internal only; never shown on website)
  --poster <file>         Local poster image path (.jpg/.png/.webp) to upload to 海报
  --hide                  Set Hide from Website = true
  --show                  Set Hide from Website = false
  --part-mib <n>          Multipart upload chunk size in MiB (default: 20)
  --no-proxy              Disable proxy for Notion API requests
  --apply                 Execute writes and uploads against Notion
  --help                  Show this help
`);
}

function parseArgs(argv) {
  const opts = {
    manifest: "",
    pageId: "",
    partMiB: 20,
    noProxy: false,
    apply: false,
    metadata: {}
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--help" || arg === "-h") { opts.help = true; continue; }
    if (arg === "--apply") { opts.apply = true; continue; }
    if (arg === "--no-proxy") { opts.noProxy = true; continue; }
    if (arg === "--hide") { opts.metadata.hideFromWebsite = true; continue; }
    if (arg === "--show") { opts.metadata.hideFromWebsite = false; continue; }
    const [flag, inlineValue] = arg.split(/=(.*)/s);
    const val = inlineValue ?? argv[++i];
    switch (flag) {
      case "--manifest": opts.manifest = val; break;
      case "--page-id": opts.pageId = val; break;
      case "--title": opts.metadata.title = val; break;
      case "--aliases": opts.metadata.aliases = val; break;
      case "--cast": opts.metadata.cast = val; break;
      case "--region": opts.metadata.region = val; break;
      case "--genres": opts.metadata.genres = val; break;
      case "--orientation": opts.metadata.orientation = val; break;
      case "--languages": opts.metadata.languages = val; break;
      case "--status": opts.metadata.status = val; break;
      case "--total-episodes": opts.metadata.totalEpisodes = Number(val); break;
      case "--episode-length": opts.metadata.episodeLength = val; break;
      case "--packaging": opts.metadata.packagingMode = val; break;
      case "--edition": opts.metadata.edition = val; break;
      case "--year": opts.metadata.year = Number(val); break;
      case "--summary": opts.metadata.summary = val; break;
      case "--access-groups": opts.metadata.accessGroups = val; break;
      case "--source-note": opts.metadata.sourceNote = val; break;
      case "--poster": opts.poster = val; break;
      case "--part-mib": opts.partMiB = Number(val); break;
      default: throw new Error(`Unknown option: ${arg}`);
    }
  }
  return opts;
}

function installDnsOverride() {
  if (projectEnv("NOTION_API_DISABLE_DNS_OVERRIDE") === "1") return;
  const address = projectEnv("NOTION_API_RESOLVE_IP");
  if (!address) return;
  const original = dns.lookup.bind(dns);
  dns.lookup = (hostname, options, callback) => {
    if (hostname !== "api.notion.com") return original(hostname, options, callback);
    if (typeof options === "function") return options(null, address, 4);
    if (options?.all) return callback(null, [{ address, family: 4 }]);
    return callback(null, address, 4);
  };
}

async function createNotionClient(token, noProxy = false) {
  const proxyUrl = noProxy
    ? ""
    : projectEnv("NOTION_PROXY_URL") || projectEnv("HTTPS_PROXY") || projectEnv("HTTP_PROXY");
  const options = {
    auth: token,
    timeoutMs: Number(projectEnv("NOTION_REQUEST_TIMEOUT_MS") || 30000)
  };
  const coordinated = await createCoordinatedNotionFetch(nodeFetch);
  options.fetch = coordinated.fetch;
  if (proxyUrl) {
    options.agent = new HttpsProxyAgent(proxyUrl, { keepAlive: false });
  }
  return { notion: new Client(options), close: coordinated.close };
}

async function listPageChildren(notion, pageId) {
  const blocks = [];
  let cursor;
  do {
    const page = await notion.blocks.children.list({
      block_id: pageId,
      page_size: 100,
      ...(cursor ? { start_cursor: cursor } : {})
    });
    blocks.push(...(page.results ?? []));
    cursor = page.has_more ? page.next_cursor : undefined;
  } while (cursor);
  return blocks;
}

export async function refreshPublishedPage(notion, pageId, expectedTitle) {
  const page = await notion.pages.retrieve({ page_id: pageId });
  const title = page.properties?.["剧名"]?.title
    ?.map((part) => part.plain_text ?? part.text?.content ?? "").join("");
  if (title !== expectedTitle) throw new Error("Short drama title changed during publication; parent refresh stopped.");
  // Child media edits may not advance the timestamp used by incremental indexing.
  return notion.pages.update({
    page_id: pageId,
    properties: { 剧名: { title: splitRichText(expectedTitle) } }
  });
}

function posterContentType(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  if (ext === ".png") return "image/png";
  if (ext === ".webp") return "image/webp";
  if (ext === ".gif") return "image/gif";
  return "image/jpeg";
}

function saveManifest(manifestPath, manifest) {
  manifest.updatedAt = new Date().toISOString();
  fs.writeFileSync(manifestPath, `${JSON.stringify(manifest, null, 2)}\n`, "utf8");
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.help || !opts.manifest) {
    printHelp();
    process.exit(opts.help ? 0 : 1);
  }

  const manifestPath = path.resolve(opts.manifest);
  if (!fs.existsSync(manifestPath)) {
    throw new Error(`Manifest not found: ${manifestPath}`);
  }
  loadProjectSecrets();
  const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
  if (!Array.isArray(manifest.segments) || manifest.segments.length === 0) {
    throw new Error(`Manifest contains no packed segments: ${manifestPath}`);
  }
  if (opts.pageId) {
    manifest.notionPageId = opts.pageId.trim();
  }

  const extrasDataSourceId = projectEnv("NOTION_EXTRAS_DATA_SOURCE_ID")?.trim();
  const extrasDatabaseId = projectEnv("NOTION_EXTRAS_DATABASE_ID")?.trim();
  if (!extrasDataSourceId && !extrasDatabaseId && !manifest.notionPageId) {
    throw new Error("NOTION_EXTRAS_DATA_SOURCE_ID or NOTION_EXTRAS_DATABASE_ID is required.");
  }

  const token = opts.apply
    ? (projectEnv("NOTION_WRITE_TOKEN") || projectEnv("NOTION_TOKEN"))
    : (projectEnv("NOTION_READ_ONLY_TOKEN") || projectEnv("NOTION_WRITE_TOKEN") || projectEnv("NOTION_TOKEN"));

  installDnsOverride();
  const client = token ? await createNotionClient(token, opts.noProxy) : null;
  const notion = client?.notion;
  try {

    const title = String(opts.metadata.title ?? manifest.name ?? "").trim();
    if (!manifest.notionPageId && notion && extrasDataSourceId && title) {
      const existing = await notion.dataSources.query({
        data_source_id: extrasDataSourceId,
        page_size: 5,
        filter: { property: "剧名", title: { equals: title } }
      });
      if ((existing.results?.length ?? 0) > 1) {
        throw new Error(`Multiple Short Dramas pages match ${title}; pass --page-id to choose the intended page.`);
      }
      if (existing.results?.[0]) {
        manifest.notionPageId = existing.results[0].id;
        if (existing.results[0].url) manifest.notionUrl = existing.results[0].url;
      }
    }

    const existingBlocks = manifest.notionPageId && notion
      ? await listPageChildren(notion, manifest.notionPageId)
      : [];

    const plan = planShortDramaPublish(manifest, existingBlocks);

    for (const segment of plan.segmentsToUpload) {
      const filePath = path.resolve(segment.outputPath ?? path.join(path.dirname(manifestPath), segment.fileName));
      if (!fs.existsSync(filePath)) {
        throw new Error(`Segment file missing on disk: ${filePath}`);
      }
    }

    const previewProperties = buildShortDramaProperties(manifest, opts.metadata, {
      isCreate: plan.pageAction === "create"
    });

    if (!opts.apply) {
      console.log(JSON.stringify({
        mode: "dry-run",
        manifestPath,
        pageAction: plan.pageAction,
        notionPageId: plan.notionPageId,
        properties: previewProperties,
        poster: opts.poster ? path.resolve(opts.poster) : null,
        segmentsToSkip: plan.segmentsToSkip.map((item) => ({
          label: item.segment.label,
          reason: item.reason,
          notionBlockId: item.notionBlockId
        })),
        segmentsToUpload: plan.segmentsToUpload.map((seg) => ({
          label: seg.label,
          fileName: seg.fileName,
          byteSize: seg.byteSize,
          episodeCount: seg.episodeCount
        })),
        blocksToDeleteAfterUpload: plan.blocksToDelete
      }, null, 2));
      return;
    }

    if (!token || !notion) {
      throw new Error("NOTION_WRITE_TOKEN or NOTION_TOKEN is required for --apply.");
    }

    // Reconcile any skipped segments that matched an existing block on Notion.
    for (const skipped of plan.segmentsToSkip) {
      if (!skipped.segment.notionBlockId && skipped.notionBlockId) {
        skipped.segment.notionBlockId = skipped.notionBlockId;
      }
    }

    let posterUploadId;
    let posterFilename;
    if (opts.poster) {
      const posterPath = path.resolve(opts.poster);
      if (!fs.existsSync(posterPath)) {
        throw new Error(`Poster file not found: ${posterPath}`);
      }
      posterFilename = path.basename(posterPath);
      const posterResult = await uploadPosterAttachment({
        bytes: fs.readFileSync(posterPath),
        filename: posterFilename,
        contentType: posterContentType(posterPath)
      });
      posterUploadId = posterResult.id;
    }

    const properties = buildShortDramaProperties(manifest, opts.metadata, {
      isCreate: plan.pageAction === "create",
      posterUploadId,
      posterFilename
    });

    if (!manifest.notionPageId) {
      let createdPage;
      try {
        if (!extrasDataSourceId) throw new Error("No data_source_id configured");
        createdPage = await notion.pages.create({
          parent: { data_source_id: extrasDataSourceId },
          properties
        });
      } catch (error) {
        if (!extrasDatabaseId || (extrasDataSourceId && error.code !== "validation_error")) throw error;
        console.error(`[publish] data_source parent failed (${error.message}); retrying with database_id`);
        createdPage = await notion.pages.create({
          parent: { database_id: extrasDatabaseId },
          properties
        });
      }
      manifest.notionPageId = createdPage.id;
      if (createdPage.url) manifest.notionUrl = createdPage.url;
      saveManifest(manifestPath, manifest);
    } else {
      const updatedPage = await notion.pages.update({
        page_id: manifest.notionPageId,
        properties
      });
      if (updatedPage.url) manifest.notionUrl = updatedPage.url;
      saveManifest(manifestPath, manifest);
    }

    if (!manifest.uploads || typeof manifest.uploads !== "object") {
      manifest.uploads = {};
    }

    const uploadedSummary = [];
    for (const segment of plan.segmentsToUpload) {
      const filePath = path.resolve(segment.outputPath ?? path.join(path.dirname(manifestPath), segment.fileName));
      const stat = fs.statSync(filePath);
      console.error(`[publish] uploading ${segment.label} (${segment.fileName}, ${(stat.size / (1024 * 1024)).toFixed(1)} MiB)...`);
      const fileUploadId = await uploadProjectAttachment({
        file: {
          name: segment.fileName,
          path: filePath,
          size: stat.size
        },
        options: { partMiB: opts.partMiB },
        manifest,
        manifestPath,
        token,
        contentType: "video/mp4"
      });

      const captionText = segment.notionCaption || segment.label || segment.fileName;
      const appended = await notion.blocks.children.append({
        block_id: manifest.notionPageId,
        children: [
          {
            type: "video",
            video: {
              type: "file_upload",
              file_upload: { id: fileUploadId },
              caption: splitRichText(captionText)
            }
          }
        ]
      });
      const createdBlock = appended.results?.find((block) => block.type === "video");
      // Shared transport reloads the manifest while resuming, replacing segment objects.
      const savedSegment = manifest.segments.find((item) => item.fileName === segment.fileName);
      if (!savedSegment) throw new Error(`Uploaded segment is missing from manifest: ${segment.fileName}`);
      savedSegment.fileUploadId = fileUploadId;
      if (createdBlock?.id) {
        savedSegment.notionBlockId = createdBlock.id;
      }
      savedSegment.publishedAt = new Date().toISOString();
      saveManifest(manifestPath, manifest);
      uploadedSummary.push({
        label: segment.label,
        fileName: segment.fileName,
        fileUploadId,
        notionBlockId: savedSegment.notionBlockId ?? null
      });
    }

    const deletedBlocks = [];
    const remainingPendingDeletes = [];
    for (const item of plan.blocksToDelete) {
      try {
        console.error(`[publish] deleting replaced tail block ${item.notionBlockId} (${item.label ?? item.fileName ?? ""})...`);
        await notion.blocks.delete({ block_id: item.notionBlockId });
        deletedBlocks.push(item);
      } catch (error) {
        console.error(`[publish] failed to delete replaced block ${item.notionBlockId}: ${error.message}`);
        remainingPendingDeletes.push(item);
      }
    }
    if (remainingPendingDeletes.length > 0) {
      manifest.pendingBlockDeletes = remainingPendingDeletes;
    } else {
      delete manifest.pendingBlockDeletes;
    }
    if (uploadedSummary.length > 0 || deletedBlocks.length > 0) {
      await refreshPublishedPage(notion, manifest.notionPageId, title);
    }
    saveManifest(manifestPath, manifest);

    console.log(JSON.stringify({
      mode: "applied",
      manifestPath,
      notionPageId: manifest.notionPageId,
      notionUrl: manifest.notionUrl ?? null,
      skippedCount: plan.segmentsToSkip.length,
      uploadedCount: uploadedSummary.length,
      deletedReplacedCount: deletedBlocks.length,
      uploaded: uploadedSummary,
      deletedBlocks,
      nextSyncCommand: "pnpm --filter @wwpdw/api run sync:meta -- --section=extras"
    }, null, 2));
  } finally {
    client?.close();
  }
}

if (process.argv[1] && pathToFileURL(fs.realpathSync(process.argv[1])).href.toLowerCase() === import.meta.url.toLowerCase()) {
  main().catch((error) => {
    console.error(error?.stack || error?.message || String(error));
    process.exitCode = 1;
  });
}
