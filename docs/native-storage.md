# Native client local storage lifecycle

The project owns build-storage housekeeping as part of normal development. The
2026-12-21 urgent audit found roughly 101 GiB in this native worktree, compared
with roughly 9 GiB in the earlier audit. Many frozen releases, signed copies,
validation applications and intermediate caches had accumulated. Some older
builds already had NAS backups but their local copies had not been released.

## Triggers

1. Before a substantial build/download, check internal APFS-container free
   space and choose the working/staging/archive locations explicitly.
2. After each successful build/test, close its workers and clean only its own
   regenerable compiler/module/index caches. The isolated build lifecycle in
   `apps/apple/snapshot-ios.py` is the preferred route; preserve products,
   symbols, logs, and diagnostic/recovery evidence.
3. After a successful delivery, reconcile the local working set and accumulated
   older generated outputs. Within an authorized cleanup, archive accepted cold
   versions to NAS and release exact local copies only after destination
   acceptance and a durable restore index. Do not stop at backup completion
   while leaving every historical binary on the SSD.
4. Below 50 GiB free, review cold outputs before adding more local staging.
   Below 20 GiB, resolve capacity and placement before starting another bulky
   local build/download. Do not kill other builds or encoders to reclaim space.

These are project execution checkpoints. This document does not install a
timer or guarantee unattended execution. No new scheduler, plugin or hook was
enabled by this cleanup.

## Working set and retention

Resolve the current release, rollback, installed-device baseline, and active
validation/recovery references from the latest `docs/native-app.md` entries.
Keep those on suitable local APFS when execution speed requires it. Retain
source, signing/configuration material and their original secret references.
Old delivery artifacts and dSYM are recoverable assets, not generic caches.

At this audit the current iOS release is 531, rollback 530, and physical-device
baseline 511. Legacy physical baselines 421 and 426 remain protected. Current
Mac delivery/rollback are build 114/113. The urgent archival batch conservatively
keeps all iOS versions above 490, all versions below 201, frozen sources/source
ZIPs, and local validation logs/results/screenshots. These version numbers are
an audit snapshot, not a permanent deletion threshold.

## Safe cross-job cleanup

- Prefer native lifecycle cleanup of only the job's own temporary DerivedData.
  For older persistent compiler/module/index caches, inspect visible owner
  file descriptors, executable/cwd references and current source identities.
  Skip busy or changed paths. Keep Products, dSYM, xcresult and logs.
- For historical binary outputs, record exact paths, roles, bundle versions,
  hashes, modes, links and important macOS metadata. Check NAS export-to-mount
  mapping and free space. Use a new batch directory; preserve existing NAS data.
- Read back and verify the destination, with a native restore check for App
  bundles. Save the restore index on NAS and locally before release. Bind each
  removal to the accepted source identity; preserve changed files.
- Record actual container free space after cleanup. Directory `du` counts and
  APFS shared blocks do not equal exclusive bytes reclaimed. Concurrent builds
  and downloads may offset cleanup gains.

Historical source and recovery documentation:

- [Earlier native archive](storage-archive-20261218.md)
- [41-build archive](storage-archive-20261221.md)
- Urgent batch audit: `/Users/darkwise/.codex/storage-audits/urgent-20261221T144143Z`.
  Its archive/release receipt is authoritative; a pending archive is not
  permission to remove local copies.

## Frozen upgrade test caches, 2026-12-21

Current iOS working builds are 538 and 537, with 511 on devices. Mac builds are
117 and 116. The ten retired validation roots in FROZEN_TESTS are matched to
their recorded Xcode workspace paths, including upgrade438-build which used
source 446. On macOS run python3 apps/apple/clean-build-caches.py to preview.
During authorized cleanup --apply checks for compiler processes, skips roots
with visible open files for the current user and rechecks each cache directory
and info.plist identity. Run only while these validation jobs are idle.
This utility does not clean Windows builds.

The 58 regenerable cache folders were removed. All 249 retained files matched
the pre-cleanup inventory. APFS free space increased from 60719157248 to
62226538496 bytes. See .local-data/apple/retired-cache-review.log,
retired-cache-applied.log and retired-cache-preserved.json. No release
artifacts were moved. Four tests in apps/apple/test_build_caches.py and a
live open-file check passed on macOS.
