import assert from "node:assert/strict";
import test from "node:test";
import type http from "node:http";

import { allowedOrigins, clearSessionCookie, publicAuthRequestAllowed, readCookie, sessionCookie } from "./auth-http.js";

test("session cookies decode once and ignore corrupt percent encodings", () => {
  const read = (cookie?: string) => readCookie({ headers: { cookie } } as http.IncomingMessage);
  assert.equal(read("other=1; wwpdw_session=abc%2Fdef%2520; more=2"), "abc/def%20");
  assert.equal(read("wwpdw_session_extra=abc"), undefined);
  assert.equal(read(), undefined);
  assert.equal(read("wwpdw_session="), "");
  for (const value of ["%", "%GG", "%E0%A4%A", "%FF"]) {
    assert.equal(read(`wwpdw_session=${value}`), undefined);
  }
});

test("only configured web origins are accepted for credentialed browser access", () => {
  const origins = allowedOrigins("https://family.example, https://second.example/");
  assert.equal(origins.has("https://family.example"), true);
  assert.equal(origins.has("https://second.example"), true);
  assert.equal(origins.has("https://attacker.example"), false);
});

test("production session cookie is HttpOnly, Secure, and cross-site compatible", () => {
  const prior = process.env.NODE_ENV;
  process.env.NODE_ENV = "production";
  try {
    const cookie = sessionCookie("session.secret", "2026-08-14T00:00:00.000Z");
    assert.match(cookie, /HttpOnly/);
    assert.match(cookie, /Secure/);
    assert.match(cookie, /SameSite=None/);
    assert.match(clearSessionCookie(), /Max-Age=0/);
  } finally {
    process.env.NODE_ENV = prior;
  }
});

test("development session cookie works on local HTTP origins", () => {
  const prior = process.env.NODE_ENV;
  process.env.NODE_ENV = "development";
  try {
    const cookie = sessionCookie("session.secret", "2026-08-14T00:00:00.000Z");
    assert.match(cookie, /HttpOnly/);
    assert.match(cookie, /SameSite=Lax/);
    assert.doesNotMatch(cookie, /Secure/);
    assert.match(clearSessionCookie(), /SameSite=Lax/);
  } finally {
    process.env.NODE_ENV = prior;
  }
});

test("public authentication distinguishes configured browser origins from CLI and cross-site requests", () => {
  const origins = allowedOrigins("https://web.example,http://localhost:43187,http://127.0.0.1:43187");
  const allowed = (headers: http.IncomingHttpHeaders) => publicAuthRequestAllowed({ headers } as http.IncomingMessage, origins);
  assert.equal(allowed({ origin: "https://web.example", "sec-fetch-site": "cross-site" }), true);
  assert.equal(allowed({ origin: "http://localhost:43187", "sec-fetch-site": "same-origin" }), true);
  assert.equal(allowed({ origin: "http://127.0.0.1:43187", "sec-fetch-site": "same-origin" }), true);
  assert.equal(allowed({}), true);
  assert.equal(allowed({ "sec-fetch-site": "same-origin" }), true);
  for (const headers of [
    { origin: "https://attacker.example", "sec-fetch-site": "same-origin" },
    { origin: "null" }, { origin: "" }, { "sec-fetch-site": "cross-site" },
    { "sec-fetch-site": "invalid" }, { "sec-fetch-site": "same-origin, cross-site" }
  ]) assert.equal(allowed(headers), false);
});
