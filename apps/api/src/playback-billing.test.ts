import { playbackSubtitles } from "./playback-subtitles.js";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";

// Exercise the real route handler without booting the API or its cloud clients.
const source = ts.createSourceFile(
  "server.ts",
  readFileSync(new URL("./server.ts", import.meta.url), "utf8"),
  ts.ScriptTarget.Latest,
  true
);
const declaration = source.statements.find((node): node is ts.FunctionDeclaration => (
  ts.isFunctionDeclaration(node) && node.name?.text === "handlePlayback"
));
assert.ok(declaration);
const handlerCode = ts.transpile(declaration.getText(source), { target: ts.ScriptTarget.ES2022 });

const readyAsset = {
  assetKey: "film",
  title: "Film",
  status: "ready",
  jobId: "job",
  playbackUrl: "azure://cached-videos/film.mp4",
  media: { contentLength: 1024 }
};
const readyPlayback = {
  assetKey: "film",
  title: "Film",
  playbackUrl: "https://storage.example/film.mp4?signature=local-test",
  media: readyAsset.media
};

function fixture() {
  const events: string[] = [];
  const charges: unknown[] = [];
  const response: { status?: number; body?: Record<string, any> } = {};
  const state = {
    Date,
    playbackRequiresLocalAdmission: () => false,
    localPlaybackAdmissionEnabled: false,
    store: {
      getAsset: async () => readyAsset,
      getPlayback: async (): Promise<typeof readyPlayback | undefined> => {
        events.push("media");
        return readyPlayback;
      }
    },
    creditBillingEnabled: true,
    playbackCreditCost: () => 1,
    creditPolicyPayload: () => ({}),
    accessStore: {
      chargeMemberPlayback: async (_id: string, input: unknown): Promise<any> => {
        events.push("charge");
        charges.push(input);
        return { ok: true, charged: true, charge: { credits: 1 }, code: { credits: 99 } };
      }
    },
    isFreshReady: (asset: typeof readyAsset) => asset.status === "ready",
    logWarn: () => undefined,
    logInfo: () => undefined,
    durationMs: () => 0,
    sendJson: (_response: unknown, status: number, body: Record<string, any>) => {
      response.status = status;
      response.body = body;
    },
    playbackSubtitles, searchSource: {},
    canIdentityAccessAssetKey: async () => true,
    playbackVideoCodec: async (): Promise<string | undefined> => "hevc",
    errorLogFields: () => ({}),
    creditLimitErrorMessage: () => "Insufficient credits",
    playbackReplayFreeHours: 24
  };
  const handler = runInNewContext(`${handlerCode}; handlePlayback`, state) as (
    assetKey: string,
    ticket: null,
    line: string,
    response: unknown,
    context: unknown,
    identity: unknown
  ) => Promise<void>;
  const run = (identity = { role: "member", memberId: "member" }) => handler(
    "film", null, "international", response,
    { requestId: "local-test", session: { id: "session" } }, identity
  );
  return { state, events, charges, response, run };
}

test("international playback becoming unavailable after its asset lookup does not charge", async () => {
  const { state, charges, response, run } = fixture();
  state.store.getPlayback = async () => undefined;
  await run();
  assert.equal(response.status, 409);
  assert.equal(charges.length, 0);
  assert.equal(response.body?.playbackUrl, undefined);
});

test("storage or signing failure while resolving playback does not charge", async () => {
  const { state, charges, response, run } = fixture();
  state.store.getPlayback = async () => { throw new Error("Storage unavailable"); };
  await assert.rejects(run(), /Storage unavailable/);
  assert.equal(charges.length, 0);
  assert.equal(response.body, undefined);
});

test("successful international playback resolves its URL before recording exactly one charge", async () => {
  const { events, charges, response, run } = fixture();
  await run();
  assert.deepEqual(events, ["media", "charge"]);
  assert.equal(charges.length, 1);
  assert.equal(response.status, 200);
  assert.equal(response.body?.playbackUrl, readyPlayback.playbackUrl);
  assert.equal(response.body?.memberCredits, 99);
});

test("a resolved media URL is withheld when the member cannot pay", async () => {
  const { state, response, run } = fixture();
  state.accessStore.chargeMemberPlayback = async () => ({ ok: false, reason: "insufficient_credits", code: { credits: 0 } });
  await run();
  assert.equal(response.status, 429);
  assert.equal(response.body?.playbackUrl, undefined);
});

test("a resolved media URL is withheld when the member no longer exists", async () => {
  const { state, response, run } = fixture();
  state.accessStore.chargeMemberPlayback = async () => undefined;
  await run();
  assert.equal(response.status, 403);
  assert.equal(response.body?.playbackUrl, undefined);
});

test("admin playback still resolves normally without a member charge", async () => {
  const { charges, response, run } = fixture();
  await run({ role: "admin", memberId: "" });
  assert.equal(response.status, 200);
  assert.equal(charges.length, 0);
});

test("optional codec lookup failure cannot fail an already charged playback response", async () => {
  const { state, charges, response, run } = fixture();
  state.playbackVideoCodec = async () => { throw new Error("Catalog unavailable"); };
  await run();
  assert.equal(charges.length, 1);
  assert.equal(response.status, 200);
  assert.equal(response.body?.playbackUrl, readyPlayback.playbackUrl);
});


test("denied playback never requests subtitles or charges the member", async () => {
  const { state, events, response, run } = fixture();
  state.canIdentityAccessAssetKey = async () => false;
  state.playbackSubtitles = async () => { events.push("subtitles"); return undefined; };
  await run();
  assert.equal(response.status, 403);
  assert.deepEqual(events, []);
  assert.equal(response.body?.subtitles, undefined);
});

test("authorized playback returns subtitles after billing without an extra charge", async () => {
  const { state, events, response, run } = fixture();
  const tracks = [{ language: "zh-Hans", vtt: "WEBVTT\n\n00:00:00.000 --> 00:00:02.000\n字幕" }];
  state.playbackSubtitles = async () => { events.push("subtitles"); return tracks; };
  await run();
  assert.equal(response.status, 200);
  assert.deepEqual(events, ["media", "charge", "subtitles"]);
  assert.deepEqual(response.body?.subtitles, tracks);
});
