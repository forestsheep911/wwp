import "./lib/project-env.mjs";
import { Client } from "@notionhq/client";
import { HttpsProxyAgent } from "https-proxy-agent";

import {
  compareExtrasSchema,
  createExtrasDatabase,
  EXTRAS_DATABASE_TITLE,
  extrasPropertySchema,
  inspectExtrasSchemaTarget,
  LEGACY_EXTRAS_REMOVED_PROPERTIES,
  LEGACY_EXTRAS_TITLE_PROPERTY
} from "../apps/api/src/notion-extras-schema.ts";
import { installNotionDnsOverride, notionProxyUrl } from "../apps/api/src/notion-network.ts";

const apply = process.argv.includes("--apply");
const migrateEmpty = process.argv.includes("--migrate-empty");
const workSourceId = required(process.env.NOTION_LIBRARY_DATA_SOURCE_ID || process.env.NOTION_DATA_SOURCE_ID, "NOTION_LIBRARY_DATA_SOURCE_ID or NOTION_DATA_SOURCE_ID");
const readToken = process.env.NOTION_READ_ONLY_TOKEN || process.env.NOTION_TOKEN;
const writeToken = process.env.NOTION_WRITE_TOKEN || process.env.NOTION_TOKEN;
installNotionDnsOverride();
const clientOptions = { auth: required(apply ? writeToken : readToken, apply ? "NOTION_WRITE_TOKEN or NOTION_TOKEN" : "NOTION_READ_ONLY_TOKEN or NOTION_TOKEN") };
const proxyUrl = notionProxyUrl();
const proxyAgent = proxyUrl ? new HttpsProxyAgent(proxyUrl, { keepAlive: false }) : undefined;
if (proxyAgent) clientOptions.agent = proxyAgent;
const notion = new Client(clientOptions);
const proposal = await inspectExtrasSchemaTarget(notion, workSourceId);
const configuredExtrasSourceId = process.env.NOTION_EXTRAS_DATA_SOURCE_ID?.trim();
const configuredExtrasDatabaseId = process.env.NOTION_EXTRAS_DATABASE_ID?.trim();

if (!apply) {
  if (configuredExtrasSourceId) {
    await sleep(1_000);
    const existing = await notion.dataSources.retrieve({ data_source_id: configuredExtrasSourceId });
    const properties = "properties" in existing ? existing.properties : {};
    process.stdout.write(`${JSON.stringify({
      mode: "readback",
      databaseId: configuredExtrasDatabaseId,
      dataSourceId: configuredExtrasSourceId,
      propertyCount: Object.keys(properties).length,
      schemaComparison: compareExtrasSchema(properties),
      siblingTargetMatches: "database_parent" in existing && existing.database_parent.type === "page_id" && existing.database_parent.page_id === proposal.parentPageId
    }, null, 2)}\n`);
  } else {
    process.stdout.write(`${JSON.stringify({ mode: "dry-run", proposal }, null, 2)}\n`);
  }
  process.exit(0);
}

if (configuredExtrasSourceId) {
  await sleep(1_000);
  const existing = await notion.dataSources.retrieve({ data_source_id: configuredExtrasSourceId });
  const properties = "properties" in existing ? existing.properties : {};
  const comparison = compareExtrasSchema(properties);
  const expected = extrasPropertySchema();

  if (migrateEmpty) {
    await sleep(1_000);
    const sampleRows = await notion.dataSources.query({ data_source_id: configuredExtrasSourceId, page_size: 1 });
    if (sampleRows.results.length > 0) {
      throw new Error("Refusing --migrate-empty because the Extras database already contains rows.");
    }
    if (configuredExtrasDatabaseId) {
      await sleep(1_000);
      await notion.databases.update({
        database_id: configuredExtrasDatabaseId,
        title: [{ type: "text", text: { content: EXTRAS_DATABASE_TITLE } }],
        description: [{
          type: "text",
          text: {
            content: "WWP 短剧专库。与主电影库隔离；推荐按 25 集左右无损拼接为分段视频并附带 wwp-chapters 说明文字实现单集精准跳转；「可见分组」留空表示拥有短剧入口权限的成员均可见，填入分组标签后仅授权账号及管理员可见。"
          }
        }]
      });
    }
    const patchProperties = {};
    if (properties[LEGACY_EXTRAS_TITLE_PROPERTY] && !properties["剧名"]) {
      patchProperties[LEGACY_EXTRAS_TITLE_PROPERTY] = { name: "剧名" };
    }
    for (const removed of LEGACY_EXTRAS_REMOVED_PROPERTIES) {
      if (properties[removed]) patchProperties[removed] = null;
    }
    for (const mismatch of comparison.typeMismatches) {
      if (properties[mismatch.name]) patchProperties[mismatch.name] = null;
    }
    if (Object.keys(patchProperties).length > 0) {
      await sleep(1_000);
      await notion.dataSources.update({
        data_source_id: configuredExtrasSourceId,
        properties: patchProperties
      });
    }
    await sleep(1_000);
    const afterCleanup = await notion.dataSources.retrieve({ data_source_id: configuredExtrasSourceId });
    const afterCleanupProps = "properties" in afterCleanup ? afterCleanup.properties : {};
    const remaining = compareExtrasSchema(afterCleanupProps);
    const addProperties = {};
    for (const name of remaining.missing) {
      addProperties[name] = expected[name];
    }
    for (const entry of remaining.missingOptions) {
      const actual = afterCleanupProps[entry.name];
      const fieldType = Object.keys(expected[entry.name])[0];
      const existingOpts = actual?.[fieldType]?.options ?? [];
      const expectedOpts = expected[entry.name][fieldType]?.options ?? [];
      const merged = [
        ...existingOpts.map((o) => ({ name: o.name, color: o.color })),
        ...expectedOpts.filter((o) => !existingOpts.some((e) => e.name === o.name))
      ];
      addProperties[entry.name] = { [fieldType]: { options: merged } };
    }
    if (Object.keys(addProperties).length > 0) {
      await sleep(1_000);
      await notion.dataSources.update({
        data_source_id: configuredExtrasSourceId,
        properties: addProperties
      });
    }
  } else {
    if (comparison.typeMismatches.length) throw new Error(`Extras schema has unsafe type drift: ${JSON.stringify(comparison.typeMismatches)}`);
    const patchNames = [...new Set([...comparison.missing])];
    if (patchNames.length) {
      await sleep(1_000);
      await notion.dataSources.update({
        data_source_id: configuredExtrasSourceId,
        properties: Object.fromEntries(patchNames.map((name) => [name, expected[name]]))
      });
    }
  }

  await sleep(1_000);
  const readback = await notion.dataSources.retrieve({ data_source_id: configuredExtrasSourceId });
  const readbackProperties = "properties" in readback ? readback.properties : {};
  const readbackComparison = compareExtrasSchema(readbackProperties);
  if (readbackComparison.missing.length || readbackComparison.typeMismatches.length) {
    throw new Error(`Extras schema readback failed: ${JSON.stringify(readbackComparison)}`);
  }
  process.stdout.write(`${JSON.stringify({
    mode: migrateEmpty ? "migrated-empty" : "schema-synced",
    title: EXTRAS_DATABASE_TITLE,
    databaseId: configuredExtrasDatabaseId,
    dataSourceId: configuredExtrasSourceId,
    propertyCount: Object.keys(readbackProperties).length,
    schemaComparison: readbackComparison
  }, null, 2)}\n`);
  process.exit(0);
}

if (configuredExtrasDatabaseId) {
  throw new Error("Extras database ID is configured without its data source ID; refusing to create another one.");
}
await sleep(1_000);
const created = await createExtrasDatabase(notion, proposal);
if (!("data_sources" in created) || !created.data_sources?.[0]?.id) throw new Error("Created database response did not include an initial data source ID.");
await sleep(1_000);
const readback = await notion.dataSources.retrieve({ data_source_id: created.data_sources[0].id });
const properties = "properties" in readback ? readback.properties : {};
const comparison = compareExtrasSchema(properties);
if (comparison.missing.length || comparison.typeMismatches.length) throw new Error(`Extras schema readback failed: ${JSON.stringify(comparison)}`);
process.stdout.write(`${JSON.stringify({
  mode: "applied",
  title: EXTRAS_DATABASE_TITLE,
  databaseId: created.id,
  dataSourceId: created.data_sources[0].id,
  url: "url" in created ? created.url : undefined,
  parentPageId: proposal.parentPageId,
  propertyCount: Object.keys(properties).length,
  schemaComparison: comparison,
  next: "Store the two IDs in NOTION_EXTRAS_DATABASE_ID and NOTION_EXTRAS_DATA_SOURCE_ID."
}, null, 2)}\n`);

function required(value, name) {
  if (!value?.trim()) throw new Error(`${name} is required.`);
  return value.trim();
}

function sleep(milliseconds) {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}
