# Windows GPU Encode Handoff

This contract lets the Mac workflow controller assign one exact encode to the
Windows RTX workstation. Windows is an execution worker. The Mac remains the
single owner of the WWP ledger, QC decision, Notion publication, Media Assets,
and website release.

## Responsibilities

The Mac controller:

- selects and records the exact source, work, variant, and prepared destination;
- probes the source and selects subtitle/audio streams and color treatment;
- creates an immutable `job.json` with the exact encode plan and writes it to
  the shared NAS handoff root;
- verifies the worker result, independently checks the returned file, applies
  QC, records ledger state, and handles publication.

The Windows worker is `../../scripts/windows-encode-worker.ps1`. It is a
single-package executor: the controller must first place the immutable package
under `running/<job-id>`, then the operator invokes the script against that
exact package. It does not watch or claim queued jobs. The worker:

- executes only a job package explicitly placed in `running` by the controller;
- verifies that the exact source and destination directories are reachable and
  that source identity and available space match the job;
- runs the specified WWP encoder with `hevc_nvenc` explicitly selected; it must
  fail if that encoder, required filter, audio encoder, subtitle input, or
  color path is unavailable. It must not silently use CPU or choose different
  streams, bitrate, size tier, or color handling;
- writes only under that job's work/output directories and reports the exact
  command argument array, tool versions, process exit, logs, output probe,
  measured bytes, and SHA-256;
- never changes source files, writes the Mac ledger, contacts Notion, or claims
  QC/publication success.

The job's source fingerprint is `sha256:<64 lowercase hex digits>`. The worker
checks the full source hash, byte count, and modification time, then holds a
read-only Windows file handle that denies writes/deletes through the encode.
Text subtitle artifacts receive the same hash check and read-only handle. The
current shared encoder emits 8-bit video and derives AAC bitrate from output
channels (256k for mono/stereo, 512k for 3–6 channels, 768k for 7–8). The job
schema rejects other bit depths and the worker rejects audio plans the encoder
cannot represent. HDR preservation is not a supported worker plan; use an
explicit approved SDR tone-map plan or leave that job on the Mac.
Dolby Vision Profile 5 requires the explicit `tone-map-sdr-libplacebo`
operation; the worker passes it as `--tone-map-libplacebo` and fails if the
Windows FFmpeg/Vulkan path is unavailable.

## Transport choice

Use a dedicated NAS SMB folder as the pilot transport. Do not build a LAN web
service or API for the single-worker pilot. The job JSON and result JSON are
the interface; the Mac controller writes each immutable job package, and the
Windows worker reads it and returns its evidence into that package. This keeps
the queue durable and inspectable without adding a service to administer.

Reconsider an API only if the workflow needs multiple simultaneous workers,
remote dispatch, leases/heartbeats, cancellation, or authenticated per-worker
access. Those needs require a separate design and must not be improvised as
part of the first encode pilot.

## NAS layout and state flow

The controller discovers and records the current NAS SMB/UNC paths on each
machine. Do not infer a share path from the Mac `/Volumes` suffix or reuse a
stale Windows mapping. Keep the handoff root separate from enabled download
roots and source files, for example:

The pilot directory has been created on the NAS volume 2 export at
`/Volumes/192.168.1.16/wwp-handoff` on the Mac. The current mount is
`192.168.1.16:/volume2/2` and the latest check showed about 1.4 TiB free. The
`queued`, `running`, `finished`, and `failed` subdirectories exist. This is the
Mac's verified NFS path only; it does not establish the Windows SMB share name
or UNC path. Discover and verify the SMB mapping from both machines before
creating a job. The handoff root must remain outside enabled download roots.

```text
<NAS handoff root>/queued/<job-id>/job.json
<NAS handoff root>/running/<job-id>/job.json
<NAS handoff root>/running/<job-id>/worker-result.json
<NAS handoff root>/finished/<job-id>/worker-result.json
<NAS handoff root>/failed/<job-id>/worker-result.json
```

The Mac package builder is `node tools/prepare-windows-encode-package.mjs`.
It reads the ledger without opening it for writes, requires the exact variant
to be `selected` and its work/spec Notion structure to be verified, hashes the
source in bounded memory, validates the final job against
`windows-encode-job.schema.json`, copies the source probe, color sample and any
explicitly authorized text subtitle, and
atomically creates one directory under `queued/<job-id>`. It refuses to
overwrite a package or place one under an enabled input root. It does not
select work or infer Windows paths.

The plan JSON has these controller fields plus a complete `job` object that
conforms to the job schema:

```json
{
  "variantId": 123,
  "localHandoffMount": "/Volumes/<verified-SMB-mount>",
  "localHandoffRoot": "/Volumes/<verified-SMB-share>/wwp-handoff",
  "windowsHandoffRoot": "\\\\Scorpius\\wwp-handoff",
  "sourceLocalPath": "/Volumes/<verified-source-share>/downloads/source.mkv",
  "probeLocalPath": ".local-data/probes/source.json",
  "colorSampleLocalPath": ".local-data/qc/source-color-sample.png",
  "repoRoot": "/Users/darkwise/studio/wwp",
  "job": { "...": "complete schema-v1 smoke job" }
}
```

The plan's `sourceLocalPath` must exactly equal the ledger source path. The
job's source Windows path, output path, work directory and encoder script path
must be absolute Windows paths. The controller supplies stream indexes, frame
rate, scale, bitrate, color operation and expected duration from the reviewed
probe and accepted encode plan; the builder does not guess them. Use
`--dry-run` before creating a package. For text subtitles, the plan must include
the exact authorized local subtitle path and a user decision reference; the
builder copies the subtitle into the private NAS job package, verifies its hash,
and records the authorization reference in `controller-package.json`. Subtitle
files are never sent to Notion. Embedded bitmap subtitles remain an explicit
stream selection.

```sh
node tools/prepare-windows-encode-package.mjs --plan <reviewed-plan.json> --dry-run
node tools/prepare-windows-encode-package.mjs --plan <reviewed-plan.json>
```

The controller reviews the package summary and then claims the package into
`running` with an atomic same-share rename. Package-local evidence paths in
`job.json` use the queued package root; the worker resolves those references
under its actual running package without modifying `job.json`. This includes
the probe, color sample, and any text subtitle copied into the package. The
worker cannot claim queue items.

Only the controller moves a job from `queued` to `running`; only the worker
writes `worker-result.json`; the controller moves the completed package to
`finished` or `failed` after reading it. A job is never inferred complete from
file size alone. Use one worker and one active job for the pilot. Before a
second worker is enabled, add and validate an atomic claim/lease mechanism on
the actual NAS protocol. Never let two processes write one output path.

The result is an execution report, not acceptance. The controller independently
re-probes the final MP4, performs full decode and visual/audio/subtitle QC,
verifies exact output size and hash, and then decides whether to accept it.
Keep the work file, result, logs, and QC artifacts until that decision and the
normal publication acceptance are durable.

## Job contents

Each `job.json` must contain:

- schema version, unique job ID, creation time, immutable revision,
  controller-generated idempotency key, exact WWP plugin Git commit, and
  encoder script path expected on the worker plus `executionMode` (`smoke` or
  `full`);
- ledger work/source/variant IDs, canonical work title, exact display spec,
  and exact prepared Notion target IDs (worker must not use them);
- source locator on Windows, source byte size, last-write time, and the
  controller's source fingerprint/probe artifact reference;
- explicit video stream, optional subtitle stream or text subtitle artifact,
  audio stream, channel layout, and any verified subtitle timing/encoding;
- output and private work paths, container, video codec/encoder, bitrate or
  quality mode, max bytes, dimensions, frame-rate rule, audio codec/bitrate,
  `hvc1` tag, and faststart requirement;
- color evidence and exact tone-map/HDR-preservation plan, including transfer,
  primaries, matrix, range, and bit depth expectations;
- exact FFmpeg/ffprobe tool requirements, the bounded Windows smoke duration,
  its approval handoff, and the required result fields. The shared encoder's
  per-process no-progress timeouts remain in force.

All paths must be absolute Windows paths or UNC paths resolved on the worker.
Copy the controller's source probe into the immutable job package and point
`source.probeArtifact` to that exact worker-readable copy.
Video, audio, and bitmap subtitle stream indexes are zero-based ordinals within
their respective stream types, matching the shared WWP encoder CLI.
Never put credentials in job files. Text subtitles are copied into that job's
input folder with their measured hash and encoding. PGS remains a verified
source stream selection. An unauthorized subtitle must never be included.

## Worker command mapping

The worker uses the WWP encoder from the exact code revision named in the job,
not a similarly named global FFmpeg wrapper. It builds a process argument array,
never a shell-concatenated command:

| Job field | Encoder argument |
| --- | --- |
| `source.windowsPath` | `--input` |
| `output.windowsPath` | `--output` |
| `output.workDirectory` | `--temp-dir` |
| `streams.videoIndex` | `--video-stream` |
| subtitle mode `none` | `--subtitle-stream none` |
| subtitle mode `bitmap-stream` | `--subtitle-stream <streamIndex>` |
| subtitle mode `text-file` | `--subtitle-file <filePath>` and optional `--subtitle-charenc <characterEncoding>` |
| `streams.audioIndex` | `--audio-stream` |
| `streams.audioChannels` | `--audio-channels` |
| `encode.videoEncoder` | `--video-encoder hevc_nvenc` |
| `encode.videoBitrate` | `--video-bitrate` |
| `encode.scale` | `--scale` |
| `output.maxBytes` | `--max-bytes` |
| `color.operation=tone-map-sdr` | `--tone-map-sdr` |
| `color.operation=tone-map-sdr-libplacebo` | `--tone-map-libplacebo` |
| non-default `encode.frameRate` | `--video-frame-rate` |

The pilot is a two-job gate using distinct job IDs for sample and full work.
First dispatch `executionMode=smoke` with
`workerSmokeApprovedByController=false`. The worker returns a short encoded
sample and a `worker-result.json` whose status is `needs_review` and terminal
stage is `worker_smoke_waiting_for_controller_review`; that is the expected
sample handoff. The Mac inspects the actual sample's picture, sound, subtitle,
size, color, codec, and decode. Only after those checks pass does the controller
create a distinct `executionMode=full` package with controller approval and a
path/hash reference to the accepted smoke result. The worker verifies that
result's SHA-256 and the exact source/plan digest before it can start a full
encode. A worker cannot approve its own sample.

Invoke the worker from the exact clean WWP checkout named by the job:

```powershell
pwsh.exe -NoProfile -File .\scripts\windows-encode-worker.ps1 `
  -JobDirectory \\Scorpius\wwp-handoff\running\<job-id> `
  -ProjectRoot C:\wwp\studio
```

PowerShell 7.3 or later is required. The script verifies the checked-out commit
and rejects dirty code, takes an exclusive package lock, and emits a result
even when a valid job fails. A stale lock is never removed automatically.

Before the full run, verify NVENC with a real frame and run the bounded strict
smoke specified by the approved evidence (`workerSmokeDurationSeconds` is
30–300 seconds). Smoke writes only inside the job package and checks only its
bounded handoff-volume reserve; it does not require the final output/work-volume
reserve or touch the planned final output path. The full job checks the complete
output and work-volume budgets. An explicit NVENC job stops on any unsupported
encoder or filter; there is no silent CPU fallback. Never use
`--resume` across hosts. For a same-host retry, the controller must confirm the
exact input, plan, code revision, and storage identity and that the checkpoint
is intact; otherwise the controller creates a new revision and output path.

## Result and acceptance gates

`worker-result.json` records the job ID/revision, worker host, start/end time,
FFmpeg and driver versions, exact argument array, exit code, terminal stage,
input identity observations, final file path, bytes, SHA-256, complete ffprobe
summary, strict decode outcome, log paths, and all errors/warnings. Missing or
conflicting fields make the result `needs_review`; the worker cannot self-mark
`qc_passed`.

Controller acceptance requires all standard encoder gates: source identity
matches; output is under the 5,000,000,000-byte cap and matches the planned size
tier; MP4 video tag is `hvc1`; duration and packet timestamps pass; expected
audio/subtitle and color metadata are present; full strict decode succeeds;
beginning, middle, and end samples have correct picture, sound, and visible
subtitle treatment; there are no unexpected decoder errors or size/color
mismatches. Then record the exact output and QC evidence in the ledger and
continue through the normal Notion upload, Media Assets, and live readback
gates.

On any error, the worker preserves all job artifacts, emits a failure result,
and does not retry with changed settings. The controller reviews the cause,
creates a new revision/output path when the plan changes, and owns the retry.

## Pilot sequence

1. Finish and QC the current Mac encode; do not migrate a live encode between
   hosts.
2. Verify Windows NAS access, FFmpeg/ffprobe build, 8-bit NVENC HEVC support,
   subtitle filters/fonts, required audio support, and actual free space.
3. The controller prepares one bounded `executionMode=smoke` job using the
   same source/streams/color treatment as a planned variant. Compare NVENC
   speed, frame quality, subtitle rendering, audio, output size, and metadata
   against the Mac smoke evidence.
4. After the Mac accepts the returned Windows sample, prepare a new full job
   referencing that exact smoke result. Keep the Mac available for
   independent acceptance and preserve a resumable recovery plan.
5. Expand to a queue only after the full job passes QC and the output is
   successfully accepted by the normal WWP publication workflow.

Windows GPU performance, NAS disconnect recovery, and cross-host resumability
remain unverified until this pilot records live evidence. Never start an
important full encode based on a mocked check or a short sample alone.

## Current validation state

The worker is implemented as a PowerShell 7 single-job executor and has been
syntax-checked on macOS PowerShell Core. This is not Windows validation. Windows
execution, SMB/NAS file-lock semantics, NVIDIA driver/NVENC support, colour and
subtitle rendering, and the representative end-to-end sample remain pending.
Do not dispatch a production job until those checks pass on the actual Windows
machine.
