# WWP Project Instructions

## Production web source

- `main` is the canonical source for the production UI, shared runtime dependencies, and BFF. Commit and merge production changes from feature worktrees into `main` before deploying. A feature worktree or an ignored release directory must not be the only copy of deployed source.
- Before changing the production UI, identify the last successful deployment's source and assets. Preserve its build and BFF, and confirm that an unmodified rebuild reproduces the production asset bytes before applying a patch. A successful upload and agreement with a newly built local bundle alone do not establish that the correct UI was deployed.
- Build production web assets with an explicitly empty `VITE_API_BASE_URL`, as the deployment script does. Verify the intended commit, the public JS/CSS bytes, and the BFF version after publishing. Preserve unrelated worktree changes and exclude them from commits and release artifacts.
- The 2026-11-17 integration brings the deployed compact UI, Pencil compatibility, and the API baseline dependencies into `main`. Historical recovery evidence remains in `.audit/pencil-ui-recovery/`; normal builds must not require that directory or the adjacent feature worktree.

## Windows and macOS compatibility

- Consider both Windows and macOS for every workflow, script, tool choice, and change. Identify platform-specific dependencies and provide equivalent behavior on both platforms when applicable.
- Detect the host platform before choosing commands. Do not assume drive letters, PowerShell, Windows executable names, fixed mount points, or a particular hardware encoder are portable. Use platform-aware paths and arguments, configurable roots, and explicit capability checks.
- Cover resource ownership, background-process lifetime, failure/interruption cleanup, and verification on both platforms. For disc images, follow the film encoder skill's platform-specific ISO mount lifecycle.
- Validate on available platforms and state which platforms were actually tested. Documentation or mocked checks do not constitute a live macOS/Windows test; record unavailable-platform verification as pending.

## Film Workflow Plugin

- For WWP film or series production tasks, use the repo-local Codex plugin at `.codex/plugins/wwp-film-workflow/`.
- Treat the user command `开始制作影视库` as an explicit request to start the plugin's complete end-to-end workflow. Use enabled ledger input roots when available; ask for an input directory only when neither the request nor the ledger provides one.
- The plugin owns workflow routing, selection rules, encoding defaults, Notion publishing handoff, Media Assets backfill, source archive handling, and film metadata backfill.
- Review drafts under `.local-data/reviews/` are discussion artifacts only. Do not treat them as plugin source or ingest them into production docs unless the user explicitly asks.

## Notion attachment transport

- Use the global `notion-attachment-transfer` skill and implementation for attachment upload/download, route changes, probes and traffic evidence. Project tools are compatibility/business adapters. Do not add independent transport implementations. Film/spec/Media Assets/ledger and release gates stay in this project.

## Native build storage lifecycle

- For native client development, read `docs/native-storage.md` and the latest working-set entries in `docs/native-app.md` before starting substantial builds or downloads. A new build must not silently add another permanent full DerivedData tree.
- At successful build/test completion, release that invocation's regenerable intermediate/module/index caches through its owned build lifecycle. Preserve products, dSYM, logs and failure/recovery evidence. Never clean another live job's paths.
- At a successful delivery checkpoint, review historical generated App/IPA/installers against the current release, rollback, physical-device baseline and active validation/recovery set. Within authorized cleanup, archive cold outputs to verified external storage, record restore indexes, then release exact accepted local copies. Age, a build number, and a temporary-looking name alone do not establish disposability.
- Check whole-container free space before and after checkpoints. Under 50 GiB, review accumulated historical outputs; under 20 GiB, do not start new bulky local staging until placement and space have been resolved. Keep latency-sensitive active code/builds on APFS, and select checked external storage for suitable archives and source material.
