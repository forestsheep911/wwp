import assert from "node:assert/strict";
import { Readable } from "node:stream";
import test from "node:test";
import type { BlockBlobClient } from "@azure/storage-blob";
import { AzurePublicIdentityStorage, PublicIdentityConflict } from "./public-identity-storage.js";

test("Azure identity storage reads ETag with the payload and uses conditional private writes", async () => {
  const writes: Parameters<BlockBlobClient["uploadData"]>[] = [];
  const blob = {
    download: async () => ({ etag: '"version-1"', readableStreamBody: Readable.from(['{"version":1,"entries":[]}']) }),
    uploadData: async (...args: Parameters<BlockBlobClient["uploadData"]>) => { writes.push(args); }
  } as unknown as BlockBlobClient;
  const storage = new AzurePublicIdentityStorage({ blob });
  const value = { version: 1 as const, entries: [] };
  assert.deepEqual(await storage.read(), { value, etag: '"version-1"' });
  await storage.write(value);
  await storage.write(value, '"version-1"');
  assert.deepEqual(writes[0][1]?.conditions, { ifNoneMatch: "*" });
  assert.deepEqual(writes[1][1]?.conditions, { ifMatch: '"version-1"' });
  assert.equal(writes[0][1]?.blobHTTPHeaders?.blobCacheControl, "private, no-store");
});

test("Azure identity storage distinguishes missing data, conflicts and outages", async () => {
  let statusCode = 404;
  let creates = 0;
  const blob = {
    download: async () => { throw Object.assign(new Error("azure failure"), { statusCode }); },
    uploadData: async () => { throw Object.assign(new Error("azure failure"), { statusCode }); }
  } as unknown as BlockBlobClient;
  const storage = new AzurePublicIdentityStorage({ blob, createContainer: async () => {
    if (++creates === 1) throw new Error("transient initialization failure");
  } });
  await assert.rejects(storage.write({ version: 1, entries: [] }), /transient initialization/);
  assert.equal(await storage.read(), undefined);
  statusCode = 503;
  await assert.rejects(storage.read(), /azure failure/);
  await assert.rejects(storage.write({ version: 1, entries: [] }), error => !(error instanceof PublicIdentityConflict));
  statusCode = 412;
  await assert.rejects(storage.write({ version: 1, entries: [] }), PublicIdentityConflict);
  assert.equal(creates, 2);
});
