# Native client historical build archive — 2026-12-18

Historical generated packages and Windows self-contained build folders below version 0.70 were archived to NAS after a full per-file SHA-256 readback. All versions 0.70 and newer, including the 0.72 physical-device baseline, remain local. Source, SDKs, logs, Apple build folders, and files outside the explicit manifest were retained.

- NAS export: `192.168.1.16:/volume2/2`
- Relative archive: `wwp-working/native-app-archives/20261218-pre070/native-pre070.7z`
- Archive SHA-256: `095725b27ca76365415586b6ad78bfeb6ad5708f45aa951b5b81aeafd9e2fd25`
- Archive size: 2,451,117,495 bytes; original payload: 18,440,046,973 bytes; 37,500 entries.
- Complete paths and per-file SHA-256: `manifest.json` beside the archive.
- Local audit: `/Users/darkwise/.codex/storage-audits/current-20261218T133418Z`

## Restore

Mount the NAS and match its export to the current mount path with `mount`; do not assume a mount suffix. Verify the archive SHA-256, then extract into an empty staging directory on suitable storage using `7zz x /current/nas/mount/wwp-working/native-app-archives/20261218-pre070/native-pre070.7z -o/path/to/empty/staging`. The archive contains relative `windows/vN/...` and `delivery/...` paths. Restore only the versions needed; avoid overwriting current files.

## Local working set

Keep current and rollback client versions, the physical-device baseline, active Apple builds, source and validation/recovery records local. At a release checkpoint, consider older generated versions for a verified NAS archive and keep a restore index before releasing local copies. Do not treat version age alone as permission to delete.
