# WWP native historical output archive — 2026-12-21 UTC

NAS export: `192.168.1.16:/volume2/2`. Recheck current mount mapping and capacity before restore.
Relative archive: `wwp-working/native-app-archives/20261221-urgent-historical/native-ios-history.tar.zst`.
Compressed bytes: 3399940106; SHA-256: `b1c10943b2c090c9f86e368ecba889cac4b4b69e591ab21b06bcc7ce6b332eae`.
Accepted 16043 entries, 19209902659 logical payload bytes. Full uncached NAS readback checks every file SHA-256, mode and link; a native build449 Products/App/dSYM restore sample also passed byte/metadata and original/restored signature checks. Manifests retain exact paths, roles, bundle versions and per-file hashes.

## Scope

Historical iOS versions201–490, excluding physical baselines421/426: old Products (including App/dSYM), signed validation App bundles, and historical signed/delivery IPA copies. Exact selection is manifest.json -> plan.roots. Current >490, older <201, iOS531/530/511, Mac114/113, frozen sources, source ZIPs and local logs/results/screenshots remain outside this binary release. Caches were separately cleaned as regenerable data.

Archive members are relative to `/Users/darkwise/studio/.worktrees/wwp-native-app/.local-data`. The project and NAS both retain this restore index. Source versions remain local; a historical binary can be restored on demand. No current app, developer certificate/keychain, simulator user data, WWV work, Qdrant data or Notion sharing was removed.

## Restore on macOS

Use a new empty APFS staging directory with enough space. Verify the archive digest against manifest.json, then extract the exact member/subtree needed:

```sh
zstd --long=27 -dc '/CURRENT/NAS/MOUNT/wwp-working/native-app-archives/20261221-urgent-historical/native-ios-history.tar.zst' | tar -xpf - -C '/EMPTY/APFS/STAGING' 'apple/EXACT-MEMBER'
```

For an IPA choose its exact `delivery/...ipa` or `apple/signedN/...ipa` member. For a build and symbols choose the matching `apple/WWP-iOS-.../build/Build/Products` subtree. Compare SHA-256, bundle version and executable permissions against manifest before copying the missing item back; for dSYM check UUIDs against the matching executable. Do not overwrite a newer working set. Native App metadata/signature restore was tested on macOS; Windows restore was not live-tested.

Local audit: `/Users/darkwise/.codex/storage-audits/urgent-20261221T144143Z`. Authority: native-archive-receipt.json, exact group release receipts and final.json. A manifest with verified_pending_release means backup accepted; complete means the selected local binary copies have been released.

Completed local release: 2026-12-21T14:57:16.331064+00:00. Current, rollback, baselines, frozen sources and local validation records retained.

Restore sample clarification: build449 Products is intentionally unsigned (CODE_SIGNING_ALLOWED=NO). Source and recovered App share that unsigned state; per-file bytes, permissions and macOS xattrs match, including the captured symbol files. Signed IPA copies were preserved by exact source/destination content checks.
