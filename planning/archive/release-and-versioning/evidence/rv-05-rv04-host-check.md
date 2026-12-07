# RV04: a build installed over one with an extra file

DATE: 2026-12-07
STATUS: Pass

SketchUp 2026 (26.1.188) on macOS, development bridge. Both archives were built in throwaway
worktrees at [#695](https://github.com/ph-composer/ph-composer-skp/pull/695) head `85141ad8`:

| Archive | Build | Commit | Ruby files listed | Lists `core/rv05_probe_extra.rb` |
| --- | --- | --- | --- | --- |
| A: the head plus one extra file in `core/` (a local commit, never pushed) | `4033f9a4cade` | `e91b8ebfd2f4` | 631 | yes |
| B: the head | `cfbaf049c43d` | `85141ad80b74` | 630 | no |

Each archive was installed with `Sketchup.install_from_archive` (the trusted-source prompt answered
Yes) and SketchUp restarted through the bridge. Raw reads are in gitignored `_private/host/rv-05/rv04/`.

| Step | Read |
| --- | --- |
| Control: A installed, restarted | Build `4033f9a4cade`; the extra file's constant defined and the file in `$LOADED_FEATURES`; `BuildIdentity.leftover_files` empty |
| B installed over A, no uninstall | `ph_composer/core/rv05_probe_extra.rb` still on disk (A's bytes) |
| Restarted | Build `cfbaf049c43d`; the constant not defined; nothing matching in `$LOADED_FEATURES`; `leftover_files` `["core/rv05_probe_extra.rb"]` |
| Diagnostic log, warnings this launch | One `extension_leftover_files_skipped`, severity warning |
| Help & Diagnostics, page text read through the dialog's callback | "Files from an older build", "1 not loaded", "These files are left from an older build and were not loaded. To remove them, uninstall PH-Composer in Extension Manager, restart SketchUp and install it again.", `core/rv05_probe_extra.rb` |
| Support report | "Files from an older build: 1 not loaded (core/rv05_probe_extra.rb)." followed by the same sentence |

Afterwards SketchUp was quit and the installed `ph_composer/` and `ph_composer.rb` were moved out of
`Plugins`; the merged build is installed after the merge.
