# RV-05: installing a build over one that shipped an extra `.rb` file

DATE: 2026-12-07
STATUS: Measured; the guarded loader of `RV-05` rests on it

SketchUp 2026 (26.1.188) on macOS, through the development bridge. The probe archives, scripts and raw
results are in gitignored `_private/host/rv-05/`. This measurement ran on `main` at `171fab5f`, before
the guarded loader existed; host case `RV04` checks the guard itself on the pull request's head.

## Procedure

Two archives were built from `171fab5f` in a throwaway worktree:

- **A**: `main` plus one extra file, `ph_composer/core/rv05_probe_extra.rb`, which defines
  `PhComposer::RV05_PROBE_EXTRA_LOADED_AT`. Build `a2e70b3a0626`, 898 files.
- **B**: `main` unchanged. Build `e7aec5477766`, 897 files.

Each install used `Sketchup.install_from_archive`, the call Extension Manager's Install Extension
makes. It raised the same "Only install extensions from trusted sources" prompt, answered Yes.

## Results

| Step | On disk | After a restart |
| --- | --- | --- |
| Install A over the build then installed | `build.json` names A; the extra file is present | Build A runs; the extra file is loaded (`$LOADED_FEATURES` lists it) |
| Install B over A, with no uninstall | `build.json` names B; **the extra file is still present**, with A's bytes and date | **Build B reports itself, and the extra file is loaded** |
| Extension Manager > Manage > PH-Composer > Uninstall, confirmed | `ph_composer/` and `ph_composer.rb` are gone, the extra file with them | |
| `make install` of `main`, restart | `build.json` names `main`; no extra file | The extra constant is not defined |

Also seen:

- `install_from_archive` writes the files at once, but the running process keeps the old build until
  SketchUp restarts.
- Extension Manager's Manage tab shows PH-Composer's Update button disabled: an extension installed
  from a file gets no update offer.
- `SketchupExtension#uninstall` does not exist in the Ruby API (`respond_to?(:uninstall)` is false).
  Only Extension Manager's Uninstall button removes an installed extension.

## Consequence

Installing over an older build leaves every file the new build no longer ships. Before `RV-05`,
`extension.rb`'s foundation walk loaded any such `.rb` under `core`, `session`, `shell`, `runtime`,
`export`, `colour_by`, `line_groups`, `library` or `agent_access`. Uninstalling first, as Help and the
release notes say, removes them. `RV-05` makes a package load only the Ruby files its `build.json`
lists and report any others in Help & Diagnostics.
