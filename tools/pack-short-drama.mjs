import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import {
  buildChaptersFromDurations,
  buildFfmetadataChapters,
  buildSegmentNotionCaption,
  canLosslessConcat,
  detectOrientationFromProbes,
  discoverEpisodeEntries,
  planShortDramaSegments
} from "./lib/short-drama-packer.mjs";

function printHelp() {
  console.log(`Usage:
  pnpm run short-drama:pack -- --input <episode-dir> --output <out-dir> [options]

Options:
  --input <dir>            Directory containing episode video files (01.mp4, 第01集.mp4, EP01.mp4...)
  --output <dir>           Output directory for packed segments and manifest
  --name <prefix>          Segment filename prefix (defaults to input directory name)
  --segment-size <n>       Episodes per full segment (default: 25)
  --manifest <path>        Existing manifest JSON to preserve prior full segments
  --tail-policy <policy>   append-if-large (default) | always-append | merge-tail
  --min-tail-keep <n>      Minimum episodes in a prior tail to keep instead of repacking (default: 10)
  --mode <mode>            auto (default: lossless when compatible) | copy | reencode
  --dry-run                Plan segments and probe durations without writing video files
  --help                   Show this help
`);
}

function parseArgs(argv) {
  const opts = {
    segmentSize: 25,
    minTailKeep: 10,
    tailPolicy: "append-if-large",
    mode: "auto",
    dryRun: false
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--help" || arg === "-h") { opts.help = true; continue; }
    if (arg === "--dry-run") { opts.dryRun = true; continue; }
    const [flag, inlineValue] = arg.split("=", 2);
    const val = inlineValue ?? argv[i + 1];
    if (inlineValue === undefined) i += 1;
    switch (flag) {
      case "--input": opts.input = val; break;
      case "--output": opts.output = val; break;
      case "--name": opts.name = val; break;
      case "--segment-size": opts.segmentSize = Number(val); break;
      case "--manifest": opts.manifest = val; break;
      case "--tail-policy": opts.tailPolicy = val; break;
      case "--min-tail-keep": opts.minTailKeep = Number(val); break;
      case "--mode": opts.mode = val; break;
      default: throw new Error(`Unknown option: ${arg}`);
    }
  }
  return opts;
}

function resolveBinary(envKey, fallback) {
  const candidate = process.env[envKey]?.trim();
  return candidate || fallback;
}

function probeVideo(ffprobeBin, filePath) {
  const raw = execFileSync(
    ffprobeBin,
    ["-v", "error", "-print_format", "json", "-show_format", "-show_streams", filePath],
    { encoding: "utf8", windowsHide: true }
  );
  const parsed = JSON.parse(raw);
  const video = (parsed.streams ?? []).find((s) => s.codec_type === "video");
  const audio = (parsed.streams ?? []).find((s) => s.codec_type === "audio");
  const durationSeconds = Number(parsed.format?.duration ?? video?.duration ?? 0);
  return {
    filePath,
    durationSeconds: Number.isFinite(durationSeconds) && durationSeconds > 0 ? durationSeconds : 0,
    videoCodec: video?.codec_name,
    width: Number(video?.width ?? 0),
    height: Number(video?.height ?? 0),
    pixFmt: video?.pix_fmt,
    audioCodec: audio?.codec_name,
    audioSampleRate: Number(audio?.sample_rate ?? 0),
    audioChannels: Number(audio?.channels ?? 0)
  };
}

function escapeConcatPath(filePath) {
  return path.resolve(filePath).replace(/\\/g, "/").replace(/'/g, "'\\''");
}

function packSegment(ffmpegBin, segment, probes, outputPath, mode) {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "wwp-short-pack-"));
  try {
    const lossless = mode === "copy" || (mode === "auto" && canLosslessConcat(probes));
    const { chapters, totalDurationSeconds } = buildChaptersFromDurations(
      segment.episodes.map((ep, idx) => ({
        episodeNumber: ep.episodeNumber,
        durationSeconds: probes[idx].durationSeconds
      }))
    );
    const metaPath = path.join(tmpDir, "chapters.ffmeta");
    fs.writeFileSync(metaPath, buildFfmetadataChapters(chapters), "utf8");

    let inputFiles = segment.episodes.map((ep) => ep.filePath);
    if (!lossless) {
      const targetWidth = probes[0]?.width || 1080;
      const targetHeight = probes[0]?.height || 1920;
      inputFiles = segment.episodes.map((ep, idx) => {
        const normalizedPath = path.join(tmpDir, `norm_${String(idx).padStart(4, "0")}.mp4`);
        execFileSync(
          ffmpegBin,
          [
            "-y",
            "-i", ep.filePath,
            "-vf", `scale=${targetWidth}:${targetHeight}:force_original_aspect_ratio=decrease,pad=${targetWidth}:${targetHeight}:(ow-iw)/2:(oh-ih)/2,setsar=1`,
            "-c:v", "libx264",
            "-preset", "veryfast",
            "-crf", "22",
            "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-ar", "48000",
            "-ac", "2",
            "-b:a", "128k",
            "-movflags", "+faststart",
            normalizedPath
          ],
          { stdio: "inherit", windowsHide: true }
        );
        return normalizedPath;
      });
    }

    const listPath = path.join(tmpDir, "concat.txt");
    fs.writeFileSync(
      listPath,
      inputFiles.map((f) => `file '${escapeConcatPath(f)}'`).join("\n") + "\n",
      "utf8"
    );

    execFileSync(
      ffmpegBin,
      [
        "-y",
        "-f", "concat",
        "-safe", "0",
        "-i", listPath,
        "-i", metaPath,
        "-map", "0:v",
        "-map", "0:a?",
        "-map_metadata", "1",
        "-map_chapters", "1",
        "-c", "copy",
        "-movflags", "+faststart",
        outputPath
      ],
      { stdio: "inherit", windowsHide: true }
    );

    const stat = fs.statSync(outputPath);
    return {
      modeUsed: lossless ? "lossless_copy" : "reencoded_concat",
      chapters,
      totalDurationSeconds,
      byteSize: stat.size,
      notionCaption: buildSegmentNotionCaption(segment.label, chapters)
    };
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.help || !opts.input || !opts.output) {
    printHelp();
    process.exit(opts.help ? 0 : 1);
  }

  const inputDir = path.resolve(opts.input);
  const outputDir = path.resolve(opts.output);
  if (!fs.existsSync(inputDir) || !fs.statSync(inputDir).isDirectory()) {
    throw new Error(`Input directory not found: ${inputDir}`);
  }

  const rawFiles = fs.readdirSync(inputDir, { withFileTypes: true })
    .filter((entry) => entry.isFile())
    .map((entry) => path.join(inputDir, entry.name));

  const discovered = discoverEpisodeEntries(rawFiles);
  if (discovered.episodes.length === 0) {
    throw new Error(`No parseable episode video files found in ${inputDir}`);
  }
  if (discovered.duplicates.length > 0) {
    console.warn(`[warn] Ignored ${discovered.duplicates.length} duplicate episode file(s):`, discovered.duplicates.map((d) => d.fileName));
  }
  if (discovered.missingEpisodes.length > 0) {
    console.warn(`[warn] Missing episode numbers in range:`, discovered.missingEpisodes);
  }

  const manifestPath = path.resolve(opts.manifest ?? path.join(outputDir, "short-drama-pack.json"));
  const previousManifest = fs.existsSync(manifestPath)
    ? JSON.parse(fs.readFileSync(manifestPath, "utf8"))
    : undefined;

  const prefix = opts.name || previousManifest?.name || path.basename(inputDir);
  const plan = planShortDramaSegments(discovered.episodes, {
    segmentSize: opts.segmentSize,
    minTailKeep: opts.minTailKeep,
    tailPolicy: opts.tailPolicy,
    previousSegments: previousManifest?.segments ?? [],
    prefix
  });

  const ffprobeBin = resolveBinary("FFPROBE_BIN", "ffprobe");
  const ffmpegBin = resolveBinary("FFMPEG_BIN", "ffmpeg");

  if (!opts.dryRun) {
    fs.mkdirSync(outputDir, { recursive: true });
  }

  const allProbes = [];
  const packedSegments = [];
  for (const seg of plan.createdSegments) {
    const probes = seg.episodes.map((ep) => probeVideo(ffprobeBin, ep.filePath));
    allProbes.push(...probes);
    const outputPath = path.join(outputDir, seg.fileName);
    if (opts.dryRun) {
      const { chapters, totalDurationSeconds } = buildChaptersFromDurations(
        seg.episodes.map((ep, idx) => ({
          episodeNumber: ep.episodeNumber,
          durationSeconds: probes[idx].durationSeconds
        }))
      );
      packedSegments.push({
        status: seg.status,
        action: "create",
        startEpisode: seg.startEpisode,
        endEpisode: seg.endEpisode,
        episodeCount: seg.episodeCount,
        label: seg.label,
        fileName: seg.fileName,
        outputPath,
        modePlanned: opts.mode === "copy" || (opts.mode === "auto" && canLosslessConcat(probes)) ? "lossless_copy" : "reencoded_concat",
        totalDurationSeconds,
        chapters,
        notionCaption: buildSegmentNotionCaption(seg.label, chapters)
      });
    } else {
      console.error(`[pack] ${seg.label} (${seg.episodeCount} episodes) -> ${seg.fileName}`);
      const packed = packSegment(ffmpegBin, seg, probes, outputPath, opts.mode);
      packedSegments.push({
        status: seg.status,
        action: "create",
        startEpisode: seg.startEpisode,
        endEpisode: seg.endEpisode,
        episodeCount: seg.episodeCount,
        label: seg.label,
        fileName: seg.fileName,
        outputPath,
        ...packed
      });
    }
  }

  const finalSegments = [
    ...plan.keptSegments.map((s) => ({ ...s, action: "keep" })),
    ...packedSegments
  ].sort((a, b) => a.startEpisode - b.startEpisode);

  const existingPendingDeletes = Array.isArray(previousManifest?.pendingBlockDeletes)
    ? previousManifest.pendingBlockDeletes
    : [];
  const newlyReplacedBlocks = plan.replacedSegments
    .filter((s) => typeof s.notionBlockId === "string" && s.notionBlockId.trim())
    .map((s) => ({
      notionBlockId: s.notionBlockId,
      label: s.label,
      fileName: s.fileName,
      startEpisode: s.startEpisode,
      endEpisode: s.endEpisode
    }));
  const seenDeleteIds = new Set(existingPendingDeletes.map((item) => item.notionBlockId));
  const pendingBlockDeletes = [
    ...existingPendingDeletes,
    ...newlyReplacedBlocks.filter((item) => !seenDeleteIds.has(item.notionBlockId))
  ];

  const manifest = {
    schemaVersion: 1,
    name: prefix,
    updatedAt: new Date().toISOString(),
    ...(previousManifest?.notionPageId ? { notionPageId: previousManifest.notionPageId } : {}),
    ...(previousManifest?.notionUrl ? { notionUrl: previousManifest.notionUrl } : {}),
    ...(previousManifest?.uploads ? { uploads: previousManifest.uploads } : {}),
    segmentSize: plan.segmentSize,
    tailPolicy: plan.tailPolicy,
    orientation: detectOrientationFromProbes(allProbes) ?? previousManifest?.orientation,
    totalEpisodesPacked: finalSegments.reduce((sum, s) => sum + (s.episodeCount ?? 0), 0),
    missingEpisodes: discovered.missingEpisodes,
    replacedSegments: plan.replacedSegments,
    ...(pendingBlockDeletes.length > 0 ? { pendingBlockDeletes } : {}),
    segments: finalSegments
  };

  if (!opts.dryRun) {
    fs.writeFileSync(manifestPath, `${JSON.stringify(manifest, null, 2)}\n`, "utf8");
  }

  console.log(JSON.stringify({
    mode: opts.dryRun ? "dry-run" : "packed",
    manifestPath: opts.dryRun ? undefined : manifestPath,
    orientation: manifest.orientation,
    keptCount: plan.keptSegments.length,
    replacedCount: plan.replacedSegments.length,
    createdCount: packedSegments.length,
    missingEpisodes: manifest.missingEpisodes,
    segments: finalSegments.map((s) => ({
      label: s.label,
      fileName: s.fileName,
      status: s.status,
      action: s.action,
      episodeCount: s.episodeCount,
      totalDurationSeconds: s.totalDurationSeconds,
      byteSize: s.byteSize,
      notionCaption: s.notionCaption
    }))
  }, null, 2));
}

main();
