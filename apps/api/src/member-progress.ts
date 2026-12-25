import { randomUUID } from "node:crypto";
import type { IncomingMessage, ServerResponse } from "node:http";
import { CollectionConflict, type CollectionDocumentStore } from "@wwpdw/cache-store";

interface Snapshot {
  revision: string;
  extraAssetKeys?: string[];
  entries: Record<string, unknown>[];
}

function text(value: unknown, max: number): value is string {
  return typeof value === "string" && value.trim().length > 0 && value.length <= max &&
    !/[\u0000-\u001f]/.test(value);
}

function reference(value: unknown) {
  return text(value, 1024) && !/[:][/][/]|[?#]/.test(value) && value !== "." && value !== "..";
}

function snapshot(value: unknown): value is Snapshot {
  if (!value || typeof value !== "object") return false;
  const { revision, entries, extraAssetKeys } = value as Snapshot;
  if (!text(revision, 64) || !Array.isArray(entries) || entries.length > 50) return false;
  const seen = new Set<string>();
  const fields = new Set(["assetKey", "publicId", "name", "id", "episode", "line", "seconds", "duration"]);
  for (const entry of entries) {
    if (!entry || typeof entry !== "object" || Object.keys(entry).some(key => !fields.has(key))) return false;
    const { assetKey, publicId, name, id, episode, line, seconds, duration } = entry;
    if (!reference(assetKey) || typeof id !== "string" || !reference(id) || seen.has(id)
      || (publicId != null && !reference(publicId)) || !text(name, 512)
      || (episode != null && !text(episode, 512))
      || (line !== "domestic" && line !== "international")
      || typeof seconds !== "number" || typeof duration !== "number"
      || !(seconds >= 1 && seconds < duration - 0.5 && duration < 1e10)) return false;
    seen.add(id);
  }
  if (extraAssetKeys !== undefined) {
    const assets = new Set(entries.map(entry => entry.assetKey));
    if (!Array.isArray(extraAssetKeys) || extraAssetKeys.length > entries.length ||
        new Set(extraAssetKeys).size !== extraAssetKeys.length ||
        extraAssetKeys.some(key => !assets.has(key))) return false;
  }
  return true;
}

// Called only after the normal session, Origin and CSRF checks in requireAccess.
export async function handleMemberProgress(
  request: IncomingMessage, response: ServerResponse,
  identity: { role: string; memberId?: string; canPlay?: boolean }, store: CollectionDocumentStore
) {
  function send(status: number, result: object) {
    response.writeHead(status, { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "private, no-store" });
    response.end(JSON.stringify(result));
  }
  if (identity.role !== "member" || !identity.memberId || identity.canPlay === false) return send(403, {});
  const key = "progress:v1:" + identity.memberId;
  try {
    if (request.method === "GET") {
      const saved = await store.read<Snapshot>(key);
      return send(200, saved?.value ?? { revision: "0", entries: [] });
    }
    if (request.method !== "POST") return send(405, {});
    const chunks: Buffer[] = [];
    let length = 0;
    for await (const chunk of request) {
      length += chunk.length;
      if (length > 512 * 1024) return send(413, {});
      chunks.push(chunk);
    }
    let body: unknown;
    try { body = JSON.parse(Buffer.concat(chunks).toString("utf8")); }
    catch { return send(400, {}); }
    if (!snapshot(body)) return send(400, {});
    const saved = await store.read<Snapshot>(key);
    if (body.revision !== (saved?.value.revision ?? "0")) return send(409, {});
    // Display metadata only. Preserve known channels across writes by legacy clients.
    const assets = new Set(body.entries.map(entry => entry.assetKey));
    const extraAssetKeys = [...new Set([...(saved?.value.extraAssetKeys ?? []),
      ...(body.extraAssetKeys ?? [])])].filter(key => assets.has(key));
    const updated: Snapshot = { revision: randomUUID(), entries: body.entries };
    if (extraAssetKeys.length) updated.extraAssetKeys = extraAssetKeys;
    await store.write(key, updated, saved?.etag);
    send(200, updated);
  } catch (error) {
    send(error instanceof CollectionConflict ? 409 : 503, {});
  }
}
