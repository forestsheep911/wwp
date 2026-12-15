import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

test("CinemaApp defers the authentication restore dialog before the login form", () => {
  const appSource = readFileSync(new URL("../src/App.tsx", import.meta.url), "utf8");
  const dialogSource = readFileSync(new URL("../src/cinema/components/ConnectionWait.tsx", import.meta.url), "utf8");
  const renderStart = appSource.indexOf("const serviceWakeDialog = (");
  const restoringGate = appSource.indexOf("if (authRestoring)", renderStart);
  const loginGate = appSource.indexOf("\n  if (!unlocked || passwordResetToken)", renderStart);

  assert.notEqual(renderStart, -1);
  assert.notEqual(restoringGate, -1);
  assert.notEqual(loginGate, -1);
  assert.ok(restoringGate < loginGate);
  assert.match(appSource.slice(restoringGate, loginGate), /<ConnectionWait/);
  assert.match(dialogSource, /setStage\("hint"\), 3000/);
  assert.match(dialogSource, /setStage\("dialog"\), 8000/);
  assert.match(dialogSource, /clearTimeout\(dialog\)/);
});

test("authentication restoration exits the wake dialog after a non-auth server failure", () => {
  const appSource = readFileSync(new URL("../src/App.tsx", import.meta.url), "utf8");
  const restoreEffect = appSource.match(
    /checkAccess\(\)([\s\S]*?)return \(\) => \{\s*cancelled = true;/,
  )?.[1];

  assert.ok(restoreEffect);
  assert.match(
    restoreEffect,
    /\.catch\(\(authError\) => \{[\s\S]*?setAuthRestoring\(false\);[\s\S]*?handleRequestError\(authError,/,
  );
});

test("readAccess loads public routes in parallel with /api/auth/check", () => {
  const apiSource = readFileSync(new URL("../src/api.ts", import.meta.url), "utf8");
  const start = apiSource.indexOf("async function readAccess(");
  const end = apiSource.indexOf("\nexport function checkAccess", start);
  const readAccessSource = apiSource.slice(start, end);

  const identitiesStart = readAccessSource.indexOf("fetchPublicIdentities()");
  const authCheckAwait = readAccessSource.indexOf('await request<AuthCheckResponse & { csrfToken?: string }>(apiUrl("/api/auth/check")');
  const identitiesAwait = readAccessSource.indexOf("await identitiesTask");

  assert.notEqual(identitiesStart, -1);
  assert.notEqual(authCheckAwait, -1);
  assert.notEqual(identitiesAwait, -1);
  assert.ok(identitiesStart < authCheckAwait, "public-routes request should start before awaiting /api/auth/check");
  assert.ok(authCheckAwait < identitiesAwait, "public-routes result should be awaited only after /api/auth/check");
  assert.match(readAccessSource, /currentRouteNeedsPublicIdentities\(\)/, "non-entity routes should install public routes in the background");
});
