param(
  [Parameter(Mandatory = $true)]
  [string]$JobDirectory,
  [Parameter(Mandatory = $true)]
  [string]$ProjectRoot
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-FreeBytes([string]$Path) {
  if (-not ('WwpDiskSpace' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WwpDiskSpace {
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  public static extern bool GetDiskFreeSpaceEx(string directory, out ulong freeBytesAvailable,
    out ulong totalBytes, out ulong totalFreeBytes);
}
'@
  }
  [UInt64]$available = 0
  [UInt64]$total = 0
  [UInt64]$totalFree = 0
  if (-not [WwpDiskSpace]::GetDiskFreeSpaceEx($Path, [ref]$available, [ref]$total, [ref]$totalFree)) {
    throw "Cannot read free space for $Path (Win32 $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))."
  }
  return $available
}

function Invoke-Logged([string]$Executable, [string[]]$Arguments, [string]$LogPath) {
  $parent = Split-Path -Parent $LogPath
  if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
  "EXECUTABLE: $Executable`r`nARGUMENTS: $($Arguments | ConvertTo-Json -Compress)`r`n" |
    Set-Content -LiteralPath $LogPath -Encoding utf8
  & $Executable @Arguments *>> $LogPath
  return $LASTEXITCODE
}

function Add-EncodeArguments([System.Collections.IDictionary]$Job, [string]$OutputPath, [string]$TempPath, [string]$Ffmpeg, [string]$Ffprobe) {
  $commandArgs = @(
    $Job.encoderScript,
    '--input', $Job.source.windowsPath,
    '--output', $OutputPath,
    '--temp-dir', $TempPath,
    '--video-stream', [string]$Job.streams.videoIndex,
    '--audio-stream', [string]$Job.streams.audioIndex,
    '--audio-channels', [string]$Job.streams.audioChannels,
    '--video-encoder', 'hevc_nvenc',
    '--video-bitrate', [string]$Job.encode.videoBitrate,
    '--scale', [string]$Job.encode.scale,
    '--video-frame-rate', [string]$Job.encode.frameRate,
    '--max-bytes', [string]$Job.output.maxBytes,
    '--ffmpeg', $Ffmpeg,
    '--ffprobe', $Ffprobe
  )
  if ($Job.color.operation -eq 'tone-map-sdr') { $commandArgs += '--tone-map-sdr' }
  if ($Job.color.operation -eq 'tone-map-sdr-libplacebo') { $commandArgs += '--tone-map-libplacebo' }
  switch ($Job.streams.subtitle.mode) {
    'none' { $commandArgs += @('--subtitle-stream', 'none') }
    'bitmap-stream' { $commandArgs += @('--subtitle-stream', [string]$Job.streams.subtitle.streamIndex) }
    'text-file' {
      $commandArgs += @('--subtitle-file', [string]$Job.streams.subtitle.filePath)
      if ($Job.streams.subtitle.characterEncoding) {
        $commandArgs += @('--subtitle-charenc', [string]$Job.streams.subtitle.characterEncoding)
      }
    }
    default { throw "Unsupported subtitle mode: $($Job.streams.subtitle.mode)" }
  }
  return ,$commandArgs
}

function Get-PlanDigest([System.Collections.IDictionary]$Job) {
  $sourcePlan = [ordered]@{
    windowsPath = $Job.source.windowsPath
    bytes = $Job.source.bytes
    lastWriteTime = $Job.source.lastWriteTime
    fingerprint = $Job.source.fingerprint
  }
  $subtitlePlan = [ordered]@{
    mode = $Job.streams.subtitle.mode
    streamIndex = $Job.streams.subtitle.streamIndex
    sha256 = $Job.streams.subtitle.sha256
    characterEncoding = $Job.streams.subtitle.characterEncoding
    language = $Job.streams.subtitle.language
    treatment = $Job.streams.subtitle.treatment
  }
  $streamsPlan = [ordered]@{
    videoIndex = $Job.streams.videoIndex
    audioIndex = $Job.streams.audioIndex
    audioChannels = $Job.streams.audioChannels
    subtitle = $subtitlePlan
  }
  $colorPlan = [ordered]@{
    sourceTransfer = $Job.color.sourceTransfer
    sourcePrimaries = $Job.color.sourcePrimaries
    sourceMatrix = $Job.color.sourceMatrix
    sourceRange = $Job.color.sourceRange
    operation = $Job.color.operation
    expectedTransfer = $Job.color.expectedTransfer
    expectedPrimaries = $Job.color.expectedPrimaries
    expectedMatrix = $Job.color.expectedMatrix
    expectedRange = $Job.color.expectedRange
  }
  $plan = [ordered]@{
    pluginCommit = $Job.pluginCommit
    encoderScript = $Job.encoderScript
    ledger = $Job.ledger
    source = $sourcePlan
    output = [ordered]@{
      windowsPath = $Job.output.windowsPath
      container = $Job.output.container
      maxBytes = $Job.output.maxBytes
      videoTag = $Job.output.videoTag
      faststart = $Job.output.faststart
    }
    streams = $streamsPlan
    encode = $Job.encode
    color = $colorPlan
    workerSmokeDurationSeconds = $Job.validation.workerSmokeDurationSeconds
    expectedDurationSeconds = $Job.validation.expectedDurationSeconds
    durationToleranceSeconds = $Job.validation.durationToleranceSeconds
  }
  $json = ConvertTo-Json -InputObject $plan -Depth 16 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $sha = [Security.Cryptography.SHA256]::Create()
  try { return ([Convert]::ToHexString($sha.ComputeHash($bytes))).ToLowerInvariant() }
  finally { $sha.Dispose() }
}

function Resolve-QueuedPackagePath([string]$Candidate, [string]$QueuedPackageRoot, [string]$RunningPackageRoot) {
  if ([string]::IsNullOrWhiteSpace($Candidate)) { return $Candidate }
  $candidatePath = [IO.Path]::GetFullPath($Candidate)
  $queuedRoot = [IO.Path]::GetFullPath($QueuedPackageRoot).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
  $prefix = $queuedRoot + [IO.Path]::DirectorySeparatorChar
  if ($candidatePath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
    $relative = $candidatePath.Substring($prefix.Length)
    return [IO.Path]::GetFullPath((Join-Path $RunningPackageRoot $relative))
  }
  return $candidatePath
}

$startedAt = [DateTimeOffset]::UtcNow
$jobPath = Join-Path (Resolve-Path -LiteralPath $JobDirectory).Path 'job.json'
$jobRoot = Split-Path -Parent $jobPath
$job = $null
$lockPath = Join-Path $jobRoot '.worker.lock'
$lockStream = $null
$ownsLock = $false
$sourceLock = $null
$subtitleLock = $null
$processExit = $null
$stage = 'load_job'
$errors = [System.Collections.Generic.List[string]]::new()
$warnings = [System.Collections.Generic.List[string]]::new()
$encoderArguments = @()
$outputBytes = 0
$outputWriteCompleted = $false
$outputHash = $null
$probe = @{ completed = $false; formatName = $null; durationSeconds = $null; streams = @(); rawArtifact = '' }
$decode = @{ strictDecodeCompleted = $false; strictDecodeExitCode = $null; decoderErrors = @() }
$fingerprintMatched = $false
$inputBytes = 0
$inputLastWriteTime = ''
$workerStatus = 'failed'
$pluginCommit = 'unknown'
$ffmpegVersion = 'unavailable'
$ffprobeVersion = 'unavailable'
$driverVersion = 'unavailable'
$resultPath = Join-Path $jobRoot 'worker-result.json'
$artifacts = @{ encodeLog = ''; probeJson = ''; decodeLog = ''; smokeEvidence = '' }
$outputPath = ''

try {
  if ($PSVersionTable.PSVersion -lt [version]'7.3') { throw 'PowerShell 7.3 or later is required for standard native argument passing.' }
  $PSNativeCommandArgumentPassing = 'Standard'
  if ((Split-Path -Leaf (Split-Path -Parent $jobRoot)) -ne 'running') {
    throw 'Worker accepts only a controller-claimed package inside the NAS running directory.'
  }
  $lockStream = [IO.File]::Open($lockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
  $ownsLock = $true
  $lockText = "host=$env:COMPUTERNAME`npid=$PID`nstarted=$($startedAt.ToString('o'))`n"
  $lockBytes = [Text.Encoding]::UTF8.GetBytes($lockText)
  $lockStream.Write($lockBytes, 0, $lockBytes.Length)
  $lockStream.Flush($true)

  $job = Get-Content -LiteralPath $jobPath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
  if ($job.schemaVersion -ne 1) { throw "Unsupported job schema version: $($job.schemaVersion)" }
  if ($job.jobId -ne (Split-Path -Leaf $jobRoot)) { throw 'Job ID does not match the package directory.' }
  $handoffRoot = Split-Path -Parent (Split-Path -Parent $jobRoot)
  $queuedPackageRoot = Join-Path (Join-Path $handoffRoot 'queued') $job.jobId
  foreach ($pathKey in @('probeArtifact')) {
    $job.source[$pathKey] = Resolve-QueuedPackagePath ([string]$job.source[$pathKey]) $queuedPackageRoot $jobRoot
  }
  foreach ($pathKey in @('windowsPath', 'workDirectory')) {
    $job.output[$pathKey] = Resolve-QueuedPackagePath ([string]$job.output[$pathKey]) $queuedPackageRoot $jobRoot
  }
  $job.color.sampleArtifact = Resolve-QueuedPackagePath ([string]$job.color.sampleArtifact) $queuedPackageRoot $jobRoot
  if ($job.streams.subtitle.mode -eq 'text-file') {
    $job.streams.subtitle.filePath = Resolve-QueuedPackagePath ([string]$job.streams.subtitle.filePath) $queuedPackageRoot $jobRoot
  }
  if (Test-Path -LiteralPath $resultPath) { throw 'worker-result.json already exists; refusing to overwrite evidence.' }
  if ($job.executionMode -notin @('smoke', 'full')) { throw "Unsupported executionMode: $($job.executionMode)" }
  if ($job.executionMode -eq 'smoke' -and $job.validation.workerSmokeApprovedByController -ne $false) {
    throw 'A smoke-only job must not claim controller approval.'
  }
  if ($job.executionMode -eq 'full' -and $job.validation.workerSmokeApprovedByController -ne $true) {
    throw 'A full job requires controller approval of a prior Windows smoke result.'
  }
  if ($job.output.container -ne 'mp4' -or $job.output.videoTag -ne 'hvc1' -or $job.output.faststart -ne $true -or
      [Int64]$job.output.maxBytes -lt 1 -or [Int64]$job.output.maxBytes -gt 5000000000) {
    throw 'Job output does not match WWP MP4/hvc1/faststart/5 GB delivery constraints.'
  }
  if ($job.encode.videoCodec -ne 'hevc' -or $job.encode.audioCodec -ne 'aac' -or
      $job.streams.videoIndex -lt 0 -or $job.streams.audioIndex -lt 0 -or
      $job.streams.audioChannels -notin @(1, 2, 6, 8)) {
    throw 'Job stream or codec fields are outside the worker-supported WWP profile.'
  }
  if ([string]$job.source.fingerprint -notmatch '^sha256:[A-Fa-f0-9]{64}$') {
    throw 'Job source fingerprint must be a full SHA-256 value.'
  }
  if ($job.encode.videoEncoder -ne 'hevc_nvenc' -or $job.encode.videoBitDepth -ne 8) {
    throw 'This worker supports only explicit 8-bit hevc_nvenc jobs accepted by the current WWP encoder.'
  }
  if ($job.color.operation -notin @('preserve-sdr', 'tone-map-sdr', 'tone-map-sdr-libplacebo')) {
    throw "Unsupported color operation: $($job.color.operation)"
  }
  $expectedAudioBitrate = if ($job.streams.audioChannels -ge 7) { '768k' } elseif ($job.streams.audioChannels -ge 3) { '512k' } else { '256k' }
  if ($job.encode.audioCodec -ne 'aac' -or $job.encode.audioBitrate -ne $expectedAudioBitrate) {
    throw "Audio plan is not representable by the WWP encoder: expected AAC $expectedAudioBitrate for $($job.streams.audioChannels) channel(s)."
  }
  $resultFields = @('workerStatus', 'pluginCommit', 'planDigest', 'ffmpegVersion', 'ffprobeVersion', 'driverVersion', 'argumentArray', 'exitCode', 'terminalStage', 'input', 'output', 'probe', 'decode', 'artifacts', 'errors', 'warnings')
  foreach ($field in $resultFields) {
    if ($field -notin $job.validation.requiredResultFields) { throw "Job validation.requiredResultFields omits $field." }
  }

  $project = (Resolve-Path -LiteralPath $ProjectRoot).Path
  $encoderScript = (Resolve-Path -LiteralPath $job.encoderScript).Path
  $projectPrefix = $project.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
  if (-not $encoderScript.StartsWith($projectPrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Encoder script must be inside the exact checked-out project revision.'
  }
  $git = (Get-Command git.exe -ErrorAction Stop).Source
  $pluginCommit = (& $git -C $project rev-parse HEAD).Trim()
  if ($LASTEXITCODE -ne 0 -or $pluginCommit -ne $job.pluginCommit) {
    throw "Worker checkout commit $pluginCommit does not match job commit $($job.pluginCommit)."
  }
  $gitChanges = & $git -C $project status --porcelain
  if ($LASTEXITCODE -ne 0 -or $gitChanges) { throw 'Worker project checkout is not clean; refusing to execute uncommitted encoder code.' }
  $node = (Get-Command node.exe -ErrorAction Stop).Source
  $ffmpeg = if ($env:WWP_FFMPEG) { (Resolve-Path -LiteralPath $env:WWP_FFMPEG).Path } else { (Get-Command ffmpeg.exe -ErrorAction Stop).Source }
  $ffprobe = if ($env:WWP_FFPROBE) { (Resolve-Path -LiteralPath $env:WWP_FFPROBE).Path } else { (Get-Command ffprobe.exe -ErrorAction Stop).Source }
  $ffmpegVersion = (& $ffmpeg -version | Select-Object -First 1).Trim()
  $ffprobeVersion = (& $ffprobe -version | Select-Object -First 1).Trim()
  $nvidiaSmi = Get-Command nvidia-smi.exe -ErrorAction Stop
  $driverVersion = (& $nvidiaSmi.Source '--query-gpu=driver_version' '--format=csv,noheader' | Select-Object -First 1).Trim()
  if ($LASTEXITCODE -ne 0 -or -not $driverVersion) { throw 'NVIDIA driver version could not be read.' }

  $stage = 'verify_source'
  $sourcePath = [IO.Path]::GetFullPath($job.source.windowsPath)
  $sourceInfo = Get-Item -LiteralPath $sourcePath -ErrorAction Stop
  if (-not $sourceInfo -or $sourceInfo.PSIsContainer) { throw "Source is not a file: $sourcePath" }
  $inputBytes = [Int64]$sourceInfo.Length
  $inputLastWriteTime = $sourceInfo.LastWriteTimeUtc.ToString('o')
  if ($inputBytes -ne [Int64]$job.source.bytes) { throw "Source byte count changed: $inputBytes != $($job.source.bytes)." }
  $expectedMtime = [DateTimeOffset]::Parse([string]$job.source.lastWriteTime).UtcDateTime
  if ([Math]::Abs(($sourceInfo.LastWriteTimeUtc - $expectedMtime).TotalSeconds) -gt 2) {
    throw "Source modification time changed: $inputLastWriteTime != $($job.source.lastWriteTime)."
  }
  $sourceLock = [IO.File]::Open($sourcePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
  $lockedSourceInfo = Get-Item -LiteralPath $sourcePath
  if ([Int64]$lockedSourceInfo.Length -ne [Int64]$job.source.bytes -or
      [Math]::Abs(($lockedSourceInfo.LastWriteTimeUtc - $expectedMtime).TotalSeconds) -gt 2) {
    throw 'Source identity changed while the worker was acquiring its read-only lock.'
  }
  $sha = [Security.Cryptography.SHA256]::Create()
  try { $actualFingerprint = 'sha256:' + ([Convert]::ToHexString($sha.ComputeHash($sourceLock))).ToLowerInvariant() }
  finally { $sha.Dispose(); $sourceLock.Position = 0 }
  if ($actualFingerprint -ne ([string]$job.source.fingerprint).ToLowerInvariant()) {
    throw 'Full source SHA-256 does not match the controller fingerprint.'
  }
  $fingerprintMatched = $true
  if (-not (Test-Path -LiteralPath $job.source.probeArtifact -PathType Leaf)) {
    throw "Controller source probe artifact is unavailable on the worker: $($job.source.probeArtifact)"
  }
  if (-not (Test-Path -LiteralPath $job.color.sampleArtifact -PathType Leaf)) {
    throw "Controller color/sample artifact is unavailable on the worker: $($job.color.sampleArtifact)"
  }
  if ($job.streams.subtitle.mode -eq 'text-file') {
    $subtitlePath = [IO.Path]::GetFullPath([string]$job.streams.subtitle.filePath)
    if (-not (Test-Path -LiteralPath $subtitlePath -PathType Leaf)) { throw "Text subtitle artifact is unavailable: $subtitlePath" }
    $subtitleLock = [IO.File]::Open($subtitlePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    $subtitleSha = [Security.Cryptography.SHA256]::Create()
    try { $subtitleHash = ([Convert]::ToHexString($subtitleSha.ComputeHash($subtitleLock))).ToLowerInvariant() }
    finally { $subtitleSha.Dispose(); $subtitleLock.Position = 0 }
    if ($subtitleHash -ne ([string]$job.streams.subtitle.sha256).ToLowerInvariant()) { throw 'Text subtitle SHA-256 does not match the controller job.' }
    $job.streams.subtitle.filePath = $subtitlePath
  }
  $job.encoderScript = $encoderScript
  $planDigest = Get-PlanDigest $job
  if ($job.executionMode -eq 'full') {
    $approved = $job.validation.approvedWorkerSmokeResult
    if (-not $approved) { throw 'Full job is missing the approved Windows smoke result reference.' }
    $approvedPath = [IO.Path]::GetFullPath([string]$approved.path)
    if (-not (Test-Path -LiteralPath $approvedPath -PathType Leaf)) { throw "Approved smoke result is unavailable: $approvedPath" }
    $actualSmokeResultHash = (Get-FileHash -LiteralPath $approvedPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualSmokeResultHash -ne ([string]$approved.sha256).ToLowerInvariant()) { throw 'Approved smoke result hash mismatch.' }
    $smokeResult = Get-Content -LiteralPath $approvedPath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
    if ($smokeResult.workerStatus -ne 'needs_review' -or $smokeResult.terminalStage -ne 'worker_smoke_waiting_for_controller_review') {
      throw 'Referenced result is not a successful Windows smoke awaiting controller review.'
    }
    if (-not $smokeResult.input.fingerprintMatched -or $smokeResult.input.fingerprint -ne $job.source.fingerprint -or $smokeResult.planDigest -ne $planDigest) {
      throw 'Approved smoke result does not match this source and exact encode plan.'
    }
  }

  $stage = 'check_storage'
  $outputPath = [IO.Path]::GetFullPath($job.output.windowsPath)
  $outputDirectory = Split-Path -Parent $outputPath
  $workDirectory = [IO.Path]::GetFullPath($job.output.workDirectory)
  $maxBytes = [Int64]$job.output.maxBytes
  $smokeReserve = [Math]::Min([double]$maxBytes, ([double]$job.validation.workerSmokeDurationSeconds * 33554432)) + 536870912
  if ($job.executionMode -eq 'smoke') {
    if ((Get-FreeBytes $jobRoot) -lt $smokeReserve) { throw "Insufficient handoff-volume free space for the smoke sample; need at least $smokeReserve bytes." }
  } else {
    if (Test-Path -LiteralPath $outputPath) { throw "Refusing to overwrite output: $outputPath" }
    New-Item -ItemType Directory -Force -Path $outputDirectory, $workDirectory | Out-Null
    $outputReserve = $maxBytes + 536870912
    $workReserve = ($maxBytes * 2) + 536870912
    if ((Get-FreeBytes $outputDirectory) -lt $outputReserve) { throw "Insufficient output-volume free space; need at least $outputReserve bytes." }
    if ((Get-FreeBytes $workDirectory) -lt $workReserve) { throw "Insufficient work-volume free space; need at least $workReserve bytes." }
  }
  $artifacts.encodeLog = Join-Path $workDirectory 'encode.log'
  $artifacts.decodeLog = Join-Path $workDirectory 'strict-decode.log'
  $artifacts.probeJson = Join-Path $workDirectory 'output-probe.json'
  $artifacts.smokeEvidence = Join-Path $workDirectory 'worker-smoke.json'

  $stage = 'nvenc_preflight'
  $preflightLog = Join-Path $workDirectory 'nvenc-preflight.log'
  $preflightArgs = @('-hide_banner', '-v', 'error', '-xerror', '-i', $sourcePath,
    '-map', "0:v:$($job.streams.videoIndex)", '-frames:v', '1', '-an', '-c:v', 'hevc_nvenc',
    '-pix_fmt', 'yuv420p', '-f', 'null', 'NUL')
  $preflightExit = Invoke-Logged $ffmpeg $preflightArgs $preflightLog
  if ($preflightExit -ne 0) { throw "Real-frame hevc_nvenc preflight failed with exit code $preflightExit." }

  $stage = 'worker_smoke'
  $smokeDirectory = Join-Path $jobRoot 'smoke'
  $smokeOutput = Join-Path $smokeDirectory 'worker-smoke.mp4'
  $smokeTemp = Join-Path $smokeDirectory 'temp'
  if (Test-Path -LiteralPath $smokeOutput) { throw "Smoke output already exists: $smokeOutput" }
  $smokeArguments = Add-EncodeArguments $job $smokeOutput $smokeTemp $ffmpeg $ffprobe
  $smokeArguments += @('--duration', [string]$job.validation.workerSmokeDurationSeconds)
  $encoderArguments = $smokeArguments
  $smokeLog = Join-Path $smokeDirectory 'encode.log'
  $smokeExit = Invoke-Logged $node ($smokeArguments) $smokeLog
  if ($smokeExit -ne 0) { throw "Worker smoke encode failed with exit code $smokeExit." }
  $smokeDecodeLog = Join-Path $smokeDirectory 'strict-decode.log'
  $smokeDecodeExit = Invoke-Logged $ffmpeg @('-hide_banner', '-v', 'error', '-xerror', '-i', $smokeOutput, '-map', '0', '-f', 'null', 'NUL') $smokeDecodeLog
  if ($smokeDecodeExit -ne 0) { throw "Worker smoke strict decode failed with exit code $smokeDecodeExit." }
  $smokeBytes = (Get-Item -LiteralPath $smokeOutput).Length
  $smokeHash = (Get-FileHash -LiteralPath $smokeOutput -Algorithm SHA256).Hash.ToLowerInvariant()
  @{ output = $smokeOutput; bytes = $smokeBytes; sha256 = $smokeHash; durationSeconds = $job.validation.workerSmokeDurationSeconds;
    strictDecodeExitCode = $smokeDecodeExit; encodeLog = $smokeLog; decodeLog = $smokeDecodeLog } |
    ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $artifacts.smokeEvidence -Encoding utf8

  if ($job.executionMode -eq 'smoke') {
    $outputPath = $smokeOutput
    $outputBytes = (Get-Item -LiteralPath $outputPath).Length
    if ($outputBytes -le 0 -or $outputBytes -gt [Int64]$job.output.maxBytes) { throw 'Windows smoke output violates the planned byte cap.' }
    $outputWriteCompleted = $true
    $processExit = 0
    $artifacts.encodeLog = $smokeLog
    $artifacts.decodeLog = $smokeDecodeLog
    $smokeProbeText = & $ffprobe -v error -show_streams -show_format -of json $outputPath
    if ($LASTEXITCODE -ne 0) { throw 'ffprobe failed on the Windows smoke output.' }
    $smokeProbeText | Set-Content -LiteralPath $artifacts.probeJson -Encoding utf8
    $smokeProbe = ($smokeProbeText -join [Environment]::NewLine) | ConvertFrom-Json -AsHashtable
    $probe = @{ completed = $true; formatName = [string]$smokeProbe.format.format_name; durationSeconds = [double]$smokeProbe.format.duration; streams = @($smokeProbe.streams); rawArtifact = $artifacts.probeJson }
    $outputHash = $smokeHash
    $decode = @{ strictDecodeCompleted = $true; strictDecodeExitCode = 0; decoderErrors = @() }
    $workerStatus = 'needs_review'
    $stage = 'worker_smoke_waiting_for_controller_review'
  } else {

    $stage = 'full_encode'
    $encoderArguments = Add-EncodeArguments $job $outputPath $workDirectory $ffmpeg $ffprobe
    $processExit = Invoke-Logged $node $encoderArguments $artifacts.encodeLog
    if ($processExit -ne 0) { throw "Full encode failed with exit code $processExit." }
    if (-not (Test-Path -LiteralPath $outputPath -PathType Leaf)) { throw 'Encoder exited successfully without the planned output file.' }
    $outputWriteCompleted = $true

    $stage = 'probe_output'
    $probeJsonText = & $ffprobe -v error -show_streams -show_format -of json $outputPath
    if ($LASTEXITCODE -ne 0) { throw 'ffprobe failed on the final output.' }
    $probeJsonText | Set-Content -LiteralPath $artifacts.probeJson -Encoding utf8
    $probeData = ($probeJsonText -join [Environment]::NewLine) | ConvertFrom-Json -AsHashtable
    $probe = @{ completed = $true; formatName = [string]$probeData.format.format_name; durationSeconds = [double]$probeData.format.duration; streams = @($probeData.streams); rawArtifact = $artifacts.probeJson }
    if ($probe.durationSeconds -lt ([double]$job.validation.expectedDurationSeconds - [double]$job.validation.durationToleranceSeconds) -or
        $probe.durationSeconds -gt ([double]$job.validation.expectedDurationSeconds + [double]$job.validation.durationToleranceSeconds)) {
      throw "Output duration $($probe.durationSeconds) is outside planned tolerance."
    }
    $video = @($probe.streams | Where-Object codec_type -eq 'video') | Select-Object -First 1
    $audio = @($probe.streams | Where-Object codec_type -eq 'audio') | Select-Object -First 1
    if (-not $video -or $video.codec_name -ne 'hevc' -or $video.codec_tag_string -ne 'hvc1') { throw 'Output video is not HEVC/hvc1.' }
    if ($video.pix_fmt -ne 'yuv420p') { throw "Output is not the planned 8-bit yuv420p format: $($video.pix_fmt)." }
    $scaleMatch = [regex]::Match([string]$job.encode.scale, '^(\d+)x(\d+)$')
    if (-not $scaleMatch.Success -or [int]$video.width -ne [int]$scaleMatch.Groups[1].Value -or [int]$video.height -ne [int]$scaleMatch.Groups[2].Value) {
      throw "Output dimensions $($video.width)x$($video.height) do not match the planned scale $($job.encode.scale)."
    }
    if ([string]$video.avg_frame_rate -ne [string]$job.encode.frameRate) { throw "Output frame rate $($video.avg_frame_rate) does not match the plan $($job.encode.frameRate)." }
    if (-not $audio -or $audio.codec_name -ne 'aac') { throw 'Output audio is not AAC.' }
    if ([int]$audio.channels -ne [int]$job.streams.audioChannels) { throw "Output audio channel count $($audio.channels) does not match the plan $($job.streams.audioChannels)." }
    foreach ($check in @(
      @{ key = 'color_transfer'; expected = $job.color.expectedTransfer },
      @{ key = 'color_primaries'; expected = $job.color.expectedPrimaries },
      @{ key = 'color_space'; expected = $job.color.expectedMatrix },
      @{ key = 'color_range'; expected = $job.color.expectedRange }
    )) {
      if ($check.expected -and $check.expected -ne 'unknown' -and [string]$video[$check.key] -ne [string]$check.expected) {
        throw "Output $($check.key) $($video[$check.key]) does not match planned value $($check.expected)."
      }
    }
    $outputBytes = (Get-Item -LiteralPath $outputPath).Length
    if ($outputBytes -le 0 -or $outputBytes -gt $maxBytes) { throw "Output size $outputBytes violates the $maxBytes-byte cap." }

    $stage = 'strict_decode'
    $decodeExit = Invoke-Logged $ffmpeg @('-hide_banner', '-v', 'error', '-xerror', '-i', $outputPath, '-map', '0', '-f', 'null', 'NUL') $artifacts.decodeLog
    $decode = @{ strictDecodeCompleted = ($decodeExit -eq 0); strictDecodeExitCode = $decodeExit; decoderErrors = @() }
    if ($decodeExit -ne 0) {
      $decode.decoderErrors = @(Get-Content -LiteralPath $artifacts.decodeLog | Select-Object -Last 50)
      throw "Final strict decode failed with exit code $decodeExit."
    }
    $stage = 'hash_output'
    $outputHash = (Get-FileHash -LiteralPath $outputPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $workerStatus = 'success'
    $stage = 'complete'
  }
}
catch {
  $errors.Add($_.Exception.Message)
  if ($job -and $stage -in @('probe_output', 'strict_decode', 'hash_output')) { $workerStatus = 'needs_review' }
}
finally {
  if ($sourceLock) { $sourceLock.Dispose() }
  if ($subtitleLock) { $subtitleLock.Dispose() }
}

if ($job) {
  if ($outputPath -and (Test-Path -LiteralPath $outputPath -PathType Leaf)) {
    $outputBytes = (Get-Item -LiteralPath $outputPath).Length
  }
  $result = [ordered]@{
    schemaVersion = 1
    jobId = [string]$job.jobId
    revision = [int]$job.revision
    workerHost = [string]$env:COMPUTERNAME
    startedAt = $startedAt.ToString('o')
    endedAt = [DateTimeOffset]::UtcNow.ToString('o')
    workerStatus = $workerStatus
    pluginCommit = $pluginCommit
    planDigest = if ($job) { Get-PlanDigest $job } else { '' }
    ffmpegVersion = $ffmpegVersion
    ffprobeVersion = $ffprobeVersion
    driverVersion = $driverVersion
    argumentArray = @($node) + @($encoderArguments)
    exitCode = $processExit
    terminalStage = $stage
    input = @{ path = [string]$job.source.windowsPath; bytes = $inputBytes; lastWriteTime = $inputLastWriteTime; fingerprint = [string]$job.source.fingerprint; fingerprintMatched = $fingerprintMatched }
    output = @{ path = $outputPath; bytes = $outputBytes; sha256 = $outputHash; writeCompleted = $outputWriteCompleted }
    probe = $probe
    decode = $decode
    artifacts = $artifacts
    errors = @($errors)
    warnings = @($warnings)
  }
  $tmpResult = "$resultPath.$PID.tmp"
  $result | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $tmpResult -Encoding utf8
  if (Test-Path -LiteralPath $resultPath) { throw 'worker-result.json appeared during execution; preserving the new report separately.' }
  Move-Item -LiteralPath $tmpResult -Destination $resultPath
  if ($lockStream) { $lockStream.Dispose() }
  if ($ownsLock -and (Test-Path -LiteralPath $lockPath)) { Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue }
  Write-Output ("{0}: {1} ({2})" -f $result.jobId, $result.workerStatus, $result.terminalStage)
  if ($workerStatus -eq 'failed') { exit 1 }
}
