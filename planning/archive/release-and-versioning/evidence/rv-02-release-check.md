# RV-02: 0.2.0a1 release check

DATE: 2026-12-07
STATUS: Pass (host cases `RV01` and `RV02`)

Raw evidence (screenshots, the exported HBJSON, the downloaded archives) is in gitignored
`_private/host/rv-02/`. This acceptance case was run without the bridge, so the
`acceptance_case.py` ledger, which reads the bridge, does not apply. The record follows the
`0.1.0` precedent: this note plus the release row in the [project status](../../../../STATUS.md#releases).

## Release run

| Item | Value |
| --- | --- |
| Tag | `v0.2.0a1` on `9e7951f6c3d4473b74ff13eda536b197a34454a0` ([#693](https://github.com/ph-composer/ph-composer-skp/pull/693) merge) |
| Workflow run | `47851398540`: "Check and build the archive" success, "Draft the release" success |
| Asset | `ph_composer.rbz`, 9645051 bytes, SHA-256 `4d2e68001466cffd3319b2ab135de0c6efb0a2dd14d15189a9bdeb077720319b` |
| `build.json` | `{"build": "cfc8db0755f4", "commit": "9e7951f6c3d4"}` |

The first run, `47849838102` on `b08c7fab`, stopped at the notes step: `release refused: build.json
records commit 'b08c7fab604a-dirty'`. `make ci` leaves Python bytecode under `src/`, and the build
reads any untracked file there as a dirty tree; a global gitignore hid it on the development
machine. No draft was created. [#693](https://github.com/ph-composer/ph-composer-skp/pull/693)
ignores bytecode in the repository, the unpublished tag was deleted and pushed again on the new
commit, as the runbook's failure table allows. Both tag pushes reported "Bypassed rule violations"
for the admin account, so ruleset `28937915` covers tag deletion and creation.

## RV01: the CI-built asset in SketchUp, bridge-free

SketchUp 2026 (26.1.188) on macOS.

1. `make bridge-uninstall`; the previous install (build `d2ca3fa311f7`, commit `a0c645c9ba38`) was
   moved out of `Plugins` with SketchUp closed. The draft asset was downloaded with
   `gh release download` and its SHA-256 and `build.json` matched the run.
2. Installed with `Sketchup.install_from_archive` from the Ruby Console (the call Extension Manager's
   Install Extension makes; it raised the same "Only install extensions from trusted sources"
   prompt). The installed `ph_composer/` and `ph_composer.rb` matched the archive file for file.
3. After a restart, with the bridge state file absent: `PhComposer::VERSION` and the extension
   version read `0.2.0a1`, the description "Phius passive building model authoring for SketchUp.
   Alpha build, tested only on macOS with SketchUp 2026.", `loaded?` true, `PhComposerHostBridge`
   undefined. No load error in the console.
4. Help & Diagnostics: "PH-Composer 0.2.0a1 · Build cfc8db0755f4", "SketchUp 26.1.188 on macOS:
   Supported". The panel opened on a synthetic two-Zone fixture; its footer shows the same build.
5. Export HBJSON (Ed chose the folder in the Save panel): "Last export: HBJSON and Export report
   created. 2 Rooms · 12 Faces · 1 Surface pair". The file is an HBJSON `Model` with 2 rooms.

The draft's "Tested on" line was then filled with build 26.1.188, and the bridge reinstalled with
`make bridge-install`.

## Publish and RV02: the permanent link

Before publishing: the tag still named `9e7951f6...`, the draft held one asset,
`ph_composer.rbz`, and a fresh download gave the same SHA-256. `gh release edit v0.2.0a1
--draft=false --latest` published it at 2026-12-07T15:23:18Z, not flagged pre-release, immutable.

`https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz` returned
200 and an archive with SHA-256 `4d2e6800...319b` and `build.json` build `cfc8db0755f4`, commit
`9e7951f6c3d4`. `GET /repos/ph-composer/ph-composer-skp/releases/latest` returns `v0.2.0a1`.
