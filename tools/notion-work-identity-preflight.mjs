import { config } from "./lib/project-secrets.mjs";
import fs from "node:fs";
import dns from "node:dns";
import https from "node:https";
import { pathToFileURL } from "node:url";
import { Client } from "@notionhq/client";
import fetch from "node-fetch";
import { findExistingWorkMatches } from "./lib/work-title-identity.mjs";

function parseArgs(args = process.argv.slice(2)) {
  const options = { aliases: [] };
  for (let index = 0; index < args.length; index += 1) {
    const name = args[index];
    const value = () => args[++index];
    if (name === "--title") options.title = value();
    else if (name === "--year") options.year = Number(value());
    else if (name === "--chinese-title") options.chineseTitle = value();
    else if (name === "--english-title") options.englishTitle = value();
    else if (name === "--original-title") options.originalTitle = value();
    else if (name === "--alias") options.aliases.push(value());
    else if (name === "--douban-id") options.doubanId = value();
    else if (name === "--imdb-id") options.imdbId = value();
    else if (name === "--tmdb-id") options.tmdbId = value();
    else if (name === "--resolve-ip") options.resolveIp = value();
    else if (name === "--local-address") options.localAddress = value();
    else if (name === "--snapshot") options.snapshot = value();
    else throw new Error(`Unknown argument: ${name}`);
  }
  if (!options.title && !options.chineseTitle && !options.englishTitle && !options.originalTitle) {
    throw new Error("Provide at least one proposed title.");
  }
  return options;
}

function readEnv() { config(); return { ...process.env }; }

function installDnsOverride(address) {
  if (!address) return;
  const original = dns.lookup.bind(dns);
  dns.lookup = (hostname, options, callback) => {
    if (hostname !== "api.notion.com") return original(hostname, options, callback);
    if (typeof options === "function") return options(null, address, 4);
    if (options?.all) return callback(null, [{ address, family: 4 }]);
    return callback(null, address, 4);
  };
}

export function createPacedFetch(fetchImpl, intervalMs = 1000) {
  let lastRequestStartedAt = 0;
  let requestQueue = Promise.resolve();
  return (...args) => {
    const request = requestQueue.then(async () => {
      const waitMs = Math.max(0, intervalMs - (Date.now() - lastRequestStartedAt));
      if (waitMs > 0) await new Promise((resolve) => setTimeout(resolve, waitMs));
      lastRequestStartedAt = Date.now();
      return fetchImpl(...args);
    });
    requestQueue = request.then(() => undefined, () => undefined);
    return request;
  };
}

function plain(items = []) {
  return items.map((item) => item.plain_text ?? "").join("").trim();
}

function propertyValue(property) {
  if (!property) return "";
  if (property.type === "title") return plain(property.title);
  if (property.type === "rich_text") return plain(property.rich_text);
  if (property.type === "number") return property.number;
  return "";
}

export function pageRow(page) {
  const properties = page.properties ?? {};
  const title = propertyValue(Object.values(properties).find((property) => property.type === "title"));
  return {
    pageId: page.id,
    title,
    year: propertyValue(properties["Release Year"]),
    chineseTitle: propertyValue(properties["Simplified Chinese Title"]),
    englishTitle: propertyValue(properties["English Title"]),
    originalTitle: propertyValue(properties["Original Title"]),
    traditionalTaiwanTitle: propertyValue(properties["Traditional Chinese Title (Taiwan)"]),
    traditionalHongKongTitle: propertyValue(properties["Traditional Chinese Title (Hong Kong)"]),
    doubanId: propertyValue(properties["Douban Subject ID"]),
    imdbId: propertyValue(properties["IMDb ID"]),
    tmdbId: propertyValue(properties["TMDB ID"]),
    wwWorkId: propertyValue(properties["WW Work ID"])
  };
}

export function searchTerms(options) {
  return [...new Set([
    options.title,
    options.chineseTitle,
    options.englishTitle,
    options.originalTitle,
    ...(options.aliases ?? []),
    options.doubanId,
    options.imdbId,
    options.tmdbId
  ].map((value) => String(value ?? "").trim()).filter(Boolean))].slice(0, 8);
}

async function loadLiveWorks(options) {
  const env = readEnv();
  const resolveIp = options.resolveIp || env.NOTION_API_RESOLVE_IP;
  const localAddress = options.localAddress || env.NOTION_API_LOCAL_ADDRESS;
  if (Boolean(resolveIp) !== Boolean(localAddress)) {
    throw new Error("--resolve-ip and --local-address must be supplied together (or both configured in the environment).");
  }
  installDnsOverride(resolveIp);
  const agent = localAddress ? new https.Agent({ keepAlive: true, localAddress }) : undefined;
  const notion = new Client({
    auth: env.NOTION_WRITE_TOKEN || env.NOTION_TOKEN,
    timeoutMs: 120000,
    fetch: createPacedFetch((url, init) => fetch(url, { ...init, agent }))
  });
  let dataSourceId = env.NOTION_LIBRARY_DATA_SOURCE_ID || env.NOTION_DATA_SOURCE_ID;
  if (!dataSourceId) {
    const database = await notion.databases.retrieve({ database_id: env.NOTION_LIBRARY_DATABASE_ID || env.NOTION_DATABASE_ID });
    dataSourceId = database.data_sources?.[0]?.id;
  }
  if (!dataSourceId) throw new Error("Set the Notion library data source or database ID.");
  const dataSource = await notion.dataSources.retrieve({ data_source_id: dataSourceId });
  const pageIds = new Set();
  const titleName = Object.entries(dataSource.properties ?? {}).find(([, property]) => property.type === "title")?.[0];
  if (titleName && options.title) {
    const response = await notion.dataSources.query({
      data_source_id: dataSourceId,
      page_size: 5,
      filter: { property: titleName, title: { equals: options.title } }
    });
    for (const page of response.results) pageIds.add(page.id);
  }
  for (const [property, value] of [
    ["Simplified Chinese Title", options.chineseTitle],
    ["English Title", options.englishTitle],
    ["Original Title", options.originalTitle],
    ["Traditional Chinese Title (Taiwan)", options.traditionalTaiwanTitle],
    ["Traditional Chinese Title (Hong Kong)", options.traditionalHongKongTitle],
    ["Douban Subject ID", options.doubanId],
    ["IMDb ID", options.imdbId],
    ["TMDB ID", options.tmdbId]
  ]) {
    if (!value || dataSource.properties?.[property]?.type !== "rich_text") continue;
    const response = await notion.dataSources.query({
      data_source_id: dataSourceId,
      page_size: 5,
      filter: { property, rich_text: { equals: value } }
    });
    for (const page of response.results) pageIds.add(page.id);
  }
  for (const query of searchTerms(options)) {
    const response = await notion.search({
      query,
      page_size: 20,
      filter: { property: "object", value: "page" }
    });
    for (const page of response.results) {
      if (page.parent?.type === "data_source_id" && page.parent.data_source_id === dataSourceId) pageIds.add(page.id);
    }
  }
  const pages = await Promise.all([...pageIds].map((pageId) => notion.pages.retrieve({ page_id: pageId })));
  return pages.map(pageRow);
}

export async function runPreflight(options) {
  const snapshot = options.snapshot ? JSON.parse(fs.readFileSync(options.snapshot, "utf8")) : undefined;
  const existingWorks = snapshot
    ? (snapshot.rows ?? snapshot).map((row) => ({ ...row, year: row.year ?? row.releaseYear }))
    : await loadLiveWorks(options);
  const candidate = { ...options };
  const matches = findExistingWorkMatches(candidate, existingWorks);
  return {
    safeToCreate: matches.length === 0,
    candidate,
    matches: matches.map(({ existing, evidence }) => ({ pageId: existing.pageId, title: existing.title, year: existing.year ?? existing.releaseYear, evidence }))
  };
}

async function main() {
  const result = await runPreflight(parseArgs());
  console.log(JSON.stringify(result, null, 2));
  if (!result.safeToCreate) process.exitCode = 2;
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
