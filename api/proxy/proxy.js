const { createHash } = require("node:crypto");
const { readFileSync } = require("node:fs");
const proxyBuildId = createHash("sha256").update(readFileSync(__filename)).digest("hex").slice(0, 16);
const allowedMethods = new Set(["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"]);
const requestHeaders = ["content-type", "cookie", "if-modified-since", "if-none-match", "range", "user-agent", "x-wwpdw-device", "x-wwpdw-model", "x-request-id", "x-wwpdw-csrf-token"];
const responseHeaders = ["accept-ranges", "allow", "cache-control", "content-range", "content-type", "etag", "last-modified", "location", "retry-after", "x-request-id", "x-wwpdw-session-end"];
const healthProxyTimeoutMs = 25_000;
const maxAbortSignalTimeoutMs = 2_147_483_647;

function urlUsesAllowedProtocol(parsed) {
  const isLocalHttp = parsed.protocol === "http:" && (parsed.hostname === "127.0.0.1" || parsed.hostname === "localhost");
  return parsed.protocol === "https:" || isLocalHttp;
}

function normalizedBaseUrl(value) {
  const parsed = new URL(value);
  if (!urlUsesAllowedProtocol(parsed)) {
    throw new Error("Proxy upstream must use HTTPS");
  }
  parsed.pathname = parsed.pathname.replace(/\/$/, "");
  parsed.search = "";
  parsed.hash = "";
  return parsed.toString().replace(/\/$/, "");
}

function normalizedPublicOrigin(value) {
  const parsed = new URL(value);
  if (!urlUsesAllowedProtocol(parsed)) {
    throw new Error("Public web origin must use HTTPS");
  }
  return parsed.origin;
}

function normalizedTimeoutMs(value) {
  const timeoutMs = value == null ? 90_000 : Number(value);
  if (!Number.isSafeInteger(timeoutMs) || timeoutMs <= 0 || timeoutMs > maxAbortSignalTimeoutMs) {
    throw new Error("BFF timeout must be a safe positive integer within the AbortSignal timeout range");
  }
  return timeoutMs;
}

function normalizedConfiguration(env) {
  if (!env.WWPDW_ORIGIN_API_BASE_URL || !env.WWPDW_PUBLIC_WEB_ORIGIN) {
    throw new Error("BFF configuration is incomplete");
  }
  const publicOrigin = normalizedPublicOrigin(env.WWPDW_PUBLIC_WEB_ORIGIN);
  const additionalOrigins = (env.WWPDW_ADDITIONAL_WEB_ORIGINS ?? "").split(",")
    .map(value => value.trim()).filter(Boolean).map(normalizedPublicOrigin);
  return {
    upstreamBaseUrl: normalizedBaseUrl(env.WWPDW_ORIGIN_API_BASE_URL),
    publicOrigin,
    publicOrigins: new Set([publicOrigin, ...additionalOrigins]),
    timeoutMs: normalizedTimeoutMs(env.WWPDW_BFF_TIMEOUT_MS)
  };
}

function normalizedProxyPath(value) {
  const path = String(value || "").replace(/^\/+/, "");
  const segments = path.split("/");
  if (!path || segments.some((part) => !part || decodeURIComponent(part) === "." || decodeURIComponent(part) === "..")) {
    throw new Error("Invalid proxy path");
  }
  return path;
}

function buildUpstreamUrl(baseUrl, pathValue, search = "") {
  const path = normalizedProxyPath(pathValue);
  const upstreamPath = path === "health" ? "/health" : `/api/${path}`;
  return `${normalizedBaseUrl(baseUrl)}${upstreamPath}${search}`;
}

function proxyTimeoutMsForPath(path, configuredTimeoutMs) {
  return path === "health" ? Math.min(configuredTimeoutMs, healthProxyTimeoutMs) : configuredTimeoutMs;
}

function rewriteSessionCookie(value) {
  return String(value).replace(/;\s*SameSite=None/gi, "; SameSite=Lax");
}

function requestBody(req, method) {
  if (method === "GET" || method === "HEAD") return undefined;
  if (Buffer.isBuffer(req.rawBody) || typeof req.rawBody === "string") return req.rawBody;
  if (Buffer.isBuffer(req.body) || typeof req.body === "string") return req.body;
  return req.body == null ? undefined : JSON.stringify(req.body);
}

function browserRequestAllowed(req, publicOrigins) {
  try {
    const headers = new Headers(req.headers || {});
    const site = headers.get("sec-fetch-site");
    const origin = headers.get("origin");
    if (origin !== null) {
      const parsed = new URL(origin);
      return (publicOrigins.size === 1 || site !== "cross-site") &&
        publicOrigins.has(parsed.origin) && !parsed.username && !parsed.password && parsed.pathname === "/" && !parsed.search && !parsed.hash;
    }
    return site === null || site === "same-origin" || site === "same-site" || site === "none";
  } catch {
    return false;
  }
}

function selectedHeaders(source, names) {
  return Object.fromEntries(names.flatMap((name) => source?.[name] == null ? [] : [[name, source[name]] ]));
}

function jsonError(status, error, requestId) {
  return {
    status,
    headers: { "Content-Type": "application/json", "x-request-id": requestId },
    body: JSON.stringify({ error, requestId })
  };
}

function createProxyHandler({ fetchImpl = fetch, env = process.env } = {}) {
  return async function proxy(context, req) {
    const startedAt = Date.now();
    const method = String(req.method || "GET").toUpperCase();
    const requestId = String(req.headers?.["x-request-id"] || `bff_${Date.now()}`);
    let path;
    try {
      try {
        path = normalizedProxyPath(context.bindingData?.path);
      } catch {
        context.res = jsonError(400, "Invalid proxy path", requestId);
        return;
      }
      if (!allowedMethods.has(method)) {
        context.res = jsonError(405, "Method not allowed", requestId);
        return;
      }
      let config;
      try {
        config = normalizedConfiguration(env);
      } catch {
        context.log.error(`${method} ${path} 503 ${Date.now() - startedAt}ms ${requestId}`);
        context.res = jsonError(503, "API proxy is not configured", requestId);
        return;
      }
      if (!browserRequestAllowed(req, config.publicOrigins)) {
        context.res = jsonError(403, "Origin is not allowed", requestId);
        return;
      }
      const search = new URL(req.url).search;
      const headers = selectedHeaders(req.headers, requestHeaders);
      headers.origin = config.publicOrigin;
      headers["x-request-id"] = requestId;
      const upstream = await fetchImpl(buildUpstreamUrl(config.upstreamBaseUrl, path, search), {
        method,
        headers,
        body: requestBody(req, method),
        redirect: "manual",
        signal: AbortSignal.timeout(proxyTimeoutMsForPath(path, config.timeoutMs))
      });
      const resultHeaders = selectedHeaders(Object.fromEntries(upstream.headers.entries()), responseHeaders);
      // Keep a diagnostic copy so deployments can detect a hosting layer that
      // drops the standard header after this handler has returned.
      if (upstream.status === 405 && resultHeaders.allow) {
        resultHeaders["x-wwpdw-upstream-allow"] = resultHeaders.allow;
      }
      const setCookie = upstream.headers.get("set-cookie");
      if (setCookie) resultHeaders["Set-Cookie"] = rewriteSessionCookie(setCookie);
      context.res = {
        status: upstream.status,
        headers: resultHeaders,
        body: method === "HEAD" ? undefined : Buffer.from(await upstream.arrayBuffer())
      };
      context.log(`${method} ${path} ${upstream.status} ${Date.now() - startedAt}ms ${requestId}`);
    } catch (error) {
      const timedOut = error?.name === "TimeoutError" || error?.name === "AbortError";
      context.log.error(`${method} ${path || "invalid"} ${timedOut ? 504 : 502} ${Date.now() - startedAt}ms ${requestId}`);
      context.res = jsonError(timedOut ? 504 : 502, timedOut ? "Upstream API timed out" : "Upstream API unavailable", requestId);
    } finally {
      if (context.res) {
        context.res.headers ??= {};
        context.res.headers["x-wwpdw-proxy-build"] = proxyBuildId;
      }
    }
  };
}

module.exports = {
  buildUpstreamUrl,
  createProxyHandler,
  healthProxyTimeoutMs,
  maxAbortSignalTimeoutMs,
  proxyBuildId,
  proxyTimeoutMsForPath,
  rewriteSessionCookie
};
