#!/usr/bin/env node
import { createHash, randomUUID } from "node:crypto";
import { closeSync, copyFileSync, existsSync, mkdirSync, openSync, readFileSync, readSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { DatabaseSync } from "node:sqlite";

function parse(argv) {
  const options = { db: ".local-data/wwp-film-workflow.sqlite", dryRun: false };
  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    if (arg === "--dry-run") options.dryRun = true;
    else if (["--plan", "--db"].includes(arg)) {
      if (!argv[index + 1] || argv[index + 1].startsWith("--")) throw new Error(`${arg} requires a value`);
      options[arg.slice(2).replaceAll("-", "")] = argv[++index];
    } else throw new Error(`unknown argument: ${arg}`);
  }
  if (!options.plan) throw new Error("--plan is required");
  return options;
}

function required(value, name) {
  if (typeof value !== "string" || !value.trim()) throw new Error(`${name} must be a non-empty string`);
  return value.trim();
}

function windowsAbsolute(value, name) {
  const result = required(value, name);
  if (!/^(?:[A-Za-z]:\\|\\\\)/.test(result)) throw new Error(`${name} must be an absolute Windows path or UNC path`);
  return result;
}

function inside(parent, candidate) {
  const relative = path.relative(path.resolve(parent), path.resolve(candidate));
  return relative === "" || (!relative.startsWith(`..${path.sep}`) && relative !== ".." && !path.isAbsolute(relative));
}

function hashFile(filePath) {
  const hash = createHash("sha256");
  const descriptor = openSync(filePath, "r");
  const buffer = Buffer.allocUnsafe(8 * 1024 * 1024);
  try {
    while (true) {
      const bytesRead = readSync(descriptor, buffer, 0, buffer.length, null);
      if (bytesRead === 0) break;
      hash.update(buffer.subarray(0, bytesRead));
    }
    return hash.digest("hex");
  } finally {
    closeSync(descriptor);
  }
}

function validateSchema(value, schema, location = "$") {
  if (schema.const !== undefined && value !== schema.const) throw new Error(`${location} must equal ${JSON.stringify(schema.const)}`);
  if (schema.enum && !schema.enum.some((item) => item === value)) throw new Error(`${location} is not one of the allowed values`);
  if (schema.type) {
    const types = Array.isArray(schema.type) ? schema.type : [schema.type];
    const valid = types.some((type) => type === "null" ? value === null
      : type === "array" ? Array.isArray(value)
        : type === "object" ? value !== null && typeof value === "object" && !Array.isArray(value)
          : type === "integer" ? Number.isInteger(value)
            : type === "number" ? typeof value === "number" && Number.isFinite(value)
              : type === "string" ? typeof value === "string"
                : type === "boolean" ? typeof value === "boolean" : false);
    if (!valid) throw new Error(`${location} has the wrong type`);
  }
  if (typeof value === "string") {
    if (schema.minLength !== undefined && value.length < schema.minLength) throw new Error(`${location} is too short`);
    if (schema.pattern && !new RegExp(schema.pattern).test(value)) throw new Error(`${location} does not match its required pattern`);
    if (schema.format === "date-time" && !/^\d{4}-\d\d-\d\dT/.test(value)) throw new Error(`${location} must be an ISO date-time`);
    if (schema.format === "uuid" && !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value)) throw new Error(`${location} must be a UUID`);
  }
  if (typeof value === "number") {
    if (schema.minimum !== undefined && value < schema.minimum) throw new Error(`${location} is below its minimum`);
    if (schema.maximum !== undefined && value > schema.maximum) throw new Error(`${location} is above its maximum`);
    if (schema.exclusiveMinimum !== undefined && value <= schema.exclusiveMinimum) throw new Error(`${location} is not above its exclusive minimum`);
  }
  if (Array.isArray(value)) {
    if (schema.uniqueItems && new Set(value.map((item) => JSON.stringify(item))).size !== value.length) throw new Error(`${location} must contain unique values`);
    if (schema.items) value.forEach((item, index) => validateSchema(item, schema.items, `${location}[${index}]`));
  }
  if (value !== null && typeof value === "object" && !Array.isArray(value)) {
    for (const field of schema.required ?? []) if (!(field in value)) throw new Error(`${location}.${field} is required`);
    for (const [field, child] of Object.entries(schema.properties ?? {})) {
      if (field in value) validateSchema(value[field], child, `${location}.${field}`);
    }
    if (schema.additionalProperties === false) {
      for (const field of Object.keys(value)) if (!(field in (schema.properties ?? {}))) throw new Error(`${location}.${field} is not allowed`);
    }
  }
  for (const rule of schema.allOf ?? []) validateSchema(value, rule, location);
  if (schema.if) {
    let conditionMatches = true;
    try { validateSchema(value, schema.if, location); }
    catch { conditionMatches = false; }
    if (conditionMatches && schema.then) validateSchema(value, schema.then, location);
  }
}

function copyEvidence(sourcePath, destinationPath) {
  if (!existsSync(sourcePath) || !statSync(sourcePath).isFile()) throw new Error(`Evidence file is unavailable: ${sourcePath}`);
  mkdirSync(path.dirname(destinationPath), { recursive: true });
  copyFileSync(sourcePath, destinationPath);
  if (hashFile(sourcePath) !== hashFile(destinationPath)) throw new Error(`Evidence copy hash mismatch: ${sourcePath}`);
}

function validateJob(job) {
  if (!job || typeof job !== "object" || Array.isArray(job)) throw new Error("plan.job must be an object");
  const requiredFields = ["schemaVersion", "jobId", "revision", "executionMode", "idempotencyKey", "createdAt", "pluginCommit", "encoderScript", "ledger", "source", "output", "streams", "encode", "color", "validation"];
  for (const field of requiredFields) if (!(field in job)) throw new Error(`plan.job is missing ${field}`);
  if (job.schemaVersion !== 1 || job.executionMode !== "smoke") throw new Error("Only schema v1 smoke packages may be prepared by this controller");
  if (!/^[a-z0-9][a-z0-9-]{5,79}$/.test(job.jobId)) throw new Error("jobId must be 6-80 lowercase letters, digits, or hyphens");
  if (!Number.isInteger(job.revision) || job.revision < 1) throw new Error("job.revision must be a positive integer");
  if (job.validation?.workerSmokeApprovedByController !== false) throw new Error("A smoke job cannot carry controller approval");
  if (job.output?.container !== "mp4" || job.output?.videoTag !== "hvc1" || job.output?.faststart !== true) throw new Error("Output plan must be MP4/hvc1/faststart");
  if (!Number.isInteger(job.output?.maxBytes) || job.output.maxBytes < 1 || job.output.maxBytes > 5_000_000_000) throw new Error("output.maxBytes must be within the 5,000,000,000 byte cap");
  if (job.encode?.videoEncoder !== "hevc_nvenc" || job.encode.videoCodec !== "hevc" || job.encode.videoBitDepth !== 8) throw new Error("Worker accepts only explicit 8-bit hevc_nvenc");
  if (!["none", "bitmap-stream", "text-file"].includes(job.streams?.subtitle?.mode)) throw new Error("Unsupported subtitle mode");
  if (!["preserve-sdr", "tone-map-sdr", "tone-map-sdr-libplacebo"].includes(job.color?.operation)) throw new Error("Unsupported color operation");
  if (!Number.isInteger(job.validation?.workerSmokeDurationSeconds) || job.validation.workerSmokeDurationSeconds < 30 || job.validation.workerSmokeDurationSeconds > 300) throw new Error("Smoke duration must be 30-300 seconds");
  windowsAbsolute(job.source?.windowsPath, "job.source.windowsPath");
  windowsAbsolute(job.output?.windowsPath, "job.output.windowsPath");
  windowsAbsolute(job.output?.workDirectory, "job.output.workDirectory");
  windowsAbsolute(job.encoderScript, "job.encoderScript");
}

function main() {
  const options = parse(process.argv.slice(2));
  const planPath = path.resolve(options.plan);
  const plan = JSON.parse(readFileSync(planPath, "utf8"));
  validateJob(plan.job);
  const variantId = Number(plan.variantId);
  if (!Number.isInteger(variantId) || variantId < 1) throw new Error("plan.variantId must be a positive integer");
  const localHandoffRoot = path.resolve(required(plan.localHandoffRoot, "plan.localHandoffRoot"));
  const localHandoffMount = path.resolve(required(plan.localHandoffMount, "plan.localHandoffMount"));
  const windowsHandoffRoot = windowsAbsolute(plan.windowsHandoffRoot, "plan.windowsHandoffRoot");
  if (!windowsHandoffRoot.startsWith("\\\\")) throw new Error("windowsHandoffRoot must be a UNC share path");
  const sourceLocalPath = path.resolve(required(plan.sourceLocalPath, "plan.sourceLocalPath"));
  const probeLocalPath = path.resolve(required(plan.probeLocalPath, "plan.probeLocalPath"));
  const colorSampleLocalPath = path.resolve(required(plan.colorSampleLocalPath, "plan.colorSampleLocalPath"));
  const repoRoot = path.resolve(plan.repoRoot ?? process.cwd());
  const textSubtitle = plan.job.streams.subtitle.mode === "text-file";
  let subtitleLocalPath = null;
  let subtitleSha256 = null;
  if (textSubtitle) {
    subtitleLocalPath = path.resolve(required(plan.subtitleLocalPath, "plan.subtitleLocalPath"));
    const authorization = plan.subtitleAuthorization;
    if (authorization?.authorizedForLocalUse !== true || typeof authorization.decisionReference !== "string" || !authorization.decisionReference.trim()) {
      throw new Error("Text subtitle package requires an exact user authorization reference for local use");
    }
    if (![".srt", ".ass", ".ssa"].includes(path.extname(subtitleLocalPath).toLowerCase())) throw new Error("Text subtitle artifact must be SRT, ASS or SSA");
  }

  if (process.platform !== "darwin") throw new Error("The Mac controller package builder must run on macOS");
  if (!inside(localHandoffMount, localHandoffRoot)) throw new Error("localHandoffRoot must be below localHandoffMount");
  const mountResult = spawnSync("mount", [], { encoding: "utf8" });
  if (mountResult.status !== 0) throw new Error(`Cannot verify current SMB mounts: ${mountResult.stderr.trim()}`);
  const mountedSmb = mountResult.stdout.split(/\r?\n/).some((line) => {
    const separator = line.lastIndexOf(" on ");
    if (separator < 0) return false;
    const mountInfo = line.slice(separator + 4);
    const optionsStart = mountInfo.indexOf(" (");
    return optionsStart >= 0 && path.resolve(mountInfo.slice(0, optionsStart)) === localHandoffMount && mountInfo.slice(optionsStart).startsWith(" (smbfs,");
  });
  if (!mountedSmb) throw new Error(`The exact handoff mount is not an active macOS SMB mount: ${localHandoffMount}`);
  if (!existsSync(localHandoffRoot) || !statSync(localHandoffRoot).isDirectory()) throw new Error(`Mounted handoff root is unavailable: ${localHandoffRoot}`);

  const db = new DatabaseSync(path.resolve(options.db), { readOnly: true });
  try {
    db.exec("PRAGMA query_only=ON");
    const row = db.prepare(`SELECT v.*, w.canonical_title, w.notion_work_page_id,
        s.absolute_path AS source_path, s.missing AS source_missing,
        n.work_page_id, n.spec_page_id, n.episode_page_id, n.expected_filename,
        n.media_block_id, n.structure_verified_at
      FROM variants v
      JOIN works w ON w.id=v.work_id
      JOIN sources s ON s.id=v.source_id
      LEFT JOIN notion_targets n ON n.variant_id=v.id
      WHERE v.id=?`).get(variantId);
    if (!row) throw new Error(`Ledger variant not found or has no source: ${variantId}`);
    if (row.production_state !== "selected") throw new Error(`Variant ${variantId} must be selected; current state is ${row.production_state}`);
    if (row.source_missing) throw new Error(`Source ${row.source_id} is marked missing in the ledger`);
    if (path.resolve(row.source_path) !== sourceLocalPath) throw new Error("plan.sourceLocalPath does not exactly match the ledger source path");
    if (!row.work_page_id || !row.spec_page_id || !row.structure_verified_at) throw new Error("Exact Notion work/spec structure must already be verified in the ledger");
    if (row.work_page_id !== row.notion_work_page_id) throw new Error("Variant's verified work target does not match the work's canonical Notion page");
    if (!row.expected_filename || row.expected_filename !== path.win32.basename(plan.job.output.windowsPath)) throw new Error("The output filename must exactly match the prepared Notion target filename");
    if (row.media_block_id) throw new Error("The exact Notion target already has a media block; inspect/reconcile it before encoding another file");
    if (!existsSync(sourceLocalPath) || !statSync(sourceLocalPath).isFile()) throw new Error(`Source is unavailable: ${sourceLocalPath}`);
    const before = statSync(sourceLocalPath);
    const sourceSha256 = hashFile(sourceLocalPath);
    const after = statSync(sourceLocalPath);
    if (before.size !== after.size || before.mtimeMs !== after.mtimeMs) throw new Error("Source changed while hashing; refusing to package");
    if (!existsSync(probeLocalPath) || !statSync(probeLocalPath).isFile()) throw new Error(`Probe artifact is unavailable: ${probeLocalPath}`);
    JSON.parse(readFileSync(probeLocalPath, "utf8"));
    if (!existsSync(colorSampleLocalPath) || !statSync(colorSampleLocalPath).isFile()) throw new Error(`Color/sample evidence is unavailable: ${colorSampleLocalPath}`);
    if (textSubtitle && (!existsSync(subtitleLocalPath) || !statSync(subtitleLocalPath).isFile())) throw new Error(`Authorized text subtitle is unavailable: ${subtitleLocalPath}`);

    const git = spawnSync("git", ["-C", repoRoot, "rev-parse", "HEAD"], { encoding: "utf8" });
    if (git.status !== 0) throw new Error(`Cannot read controller Git commit: ${git.stderr.trim()}`);
    const dirty = spawnSync("git", ["-C", repoRoot, "status", "--porcelain"], { encoding: "utf8" });
    if (dirty.status !== 0 || dirty.stdout.trim()) throw new Error("Controller checkout must be clean before preparing a worker job");

    const job = structuredClone(plan.job);
    const targets = [...new Set([row.work_page_id, row.spec_page_id, row.episode_page_id].filter(Boolean))];
    job.pluginCommit = git.stdout.trim();
    job.ledger = { workId: row.work_id, sourceId: row.source_id, variantId: row.id, canonicalTitle: row.canonical_title,
      displaySpec: row.display_title, targetPageIds: targets };
    const packageLocal = path.join(localHandoffRoot, "queued", job.jobId);
    const packageWindows = path.win32.join(windowsHandoffRoot, "queued", job.jobId);
    if (!inside(localHandoffRoot, packageLocal)) throw new Error("Package path escaped the local handoff root");
    for (const root of db.prepare("SELECT path FROM input_roots WHERE enabled=1").all()) {
      if (inside(root.path, packageLocal)) throw new Error("Handoff package must not be inside an enabled download root");
    }
    if (existsSync(packageLocal)) throw new Error(`Package already exists; refusing overwrite: ${packageLocal}`);
    job.source.bytes = after.size;
    job.source.lastWriteTime = after.mtime.toISOString();
    job.source.fingerprint = `sha256:${sourceSha256}`;
    job.source.probeArtifact = path.win32.join(packageWindows, "input", "source-probe.json");
    const sampleName = `color-sample${path.extname(colorSampleLocalPath) || ".bin"}`;
    job.color.sampleArtifact = path.win32.join(packageWindows, "input", sampleName);
    if (textSubtitle) {
      subtitleSha256 = hashFile(subtitleLocalPath);
      const subtitleName = `subtitle${path.extname(subtitleLocalPath).toLowerCase()}`;
      job.streams.subtitle.filePath = path.win32.join(packageWindows, "input", subtitleName);
      job.streams.subtitle.sha256 = subtitleSha256;
    }
    job.validation.expectedDurationSeconds = Number(job.validation.expectedDurationSeconds);
    job.validation.requiredResultFields = ["workerStatus", "pluginCommit", "planDigest", "ffmpegVersion", "ffprobeVersion", "driverVersion", "argumentArray", "exitCode", "terminalStage", "input", "output", "probe", "decode", "artifacts", "errors", "warnings"];
    if (!Number.isFinite(job.validation.expectedDurationSeconds) || job.validation.expectedDurationSeconds <= 0) throw new Error("A probed expectedDurationSeconds is required");
    const schemaPath = path.join(repoRoot, ".codex/plugins/wwp-film-workflow/references/windows-encode-job.schema.json");
    validateSchema(job, JSON.parse(readFileSync(schemaPath, "utf8")));

    const summary = { jobId: job.jobId, variantId: row.id, title: row.canonical_title, displaySpec: row.display_title,
      sourceBytes: after.size, sourceFingerprint: `sha256:${sourceSha256}`, localPackage: packageLocal, workerPackage: packageWindows,
      pluginCommit: job.pluginCommit, mode: job.executionMode, subtitleAuthorizationIncluded: textSubtitle };
    if (options.dryRun) {
      process.stdout.write(`${JSON.stringify({ dryRun: true, ...summary }, null, 2)}\n`);
      return;
    }

    const staging = `${packageLocal}.tmp-${randomUUID()}`;
    mkdirSync(path.join(staging, "input"), { recursive: true });
    try {
      copyEvidence(probeLocalPath, path.join(staging, "input", "source-probe.json"));
      copyEvidence(colorSampleLocalPath, path.join(staging, "input", sampleName));
      if (textSubtitle) copyEvidence(subtitleLocalPath, path.join(staging, "input", `subtitle${path.extname(subtitleLocalPath).toLowerCase()}`));
      writeFileSync(path.join(staging, "job.json"), `${JSON.stringify(job, null, 2)}\n`, { flag: "wx" });
      writeFileSync(path.join(staging, "controller-package.json"), `${JSON.stringify({ createdAt: new Date().toISOString(), variantId: row.id,
        sourceId: row.source_id, workId: row.work_id, packageState: "queued", probeSha256: hashFile(probeLocalPath), colorSampleSha256: hashFile(colorSampleLocalPath),
        subtitleSha256, subtitleAuthorization: textSubtitle ? plan.subtitleAuthorization : null }, null, 2)}\n`, { flag: "wx" });
      renameSync(staging, packageLocal);
    } catch (error) {
      rmSync(staging, { recursive: true, force: true });
      throw error;
    }
    process.stdout.write(`${JSON.stringify({ ...summary, packageCreated: true }, null, 2)}\n`);
  } finally {
    db.close();
  }
}

try { main(); }
catch (error) { console.error(error.message); process.exitCode = 1; }
