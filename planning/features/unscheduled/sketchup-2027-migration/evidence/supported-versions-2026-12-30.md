# Supported versions: host checks, 2026-12-30

Stage `SU27-06`, [#1055](https://github.com/ph-composer/ph-composer-skp/issues/1055), [#1080](https://github.com/ph-composer/ph-composer-skp/pull/1080). SketchUp 26.1.188 (Ruby 3.2.2) and 27.0.300 (Ruby 3.4.9) on macOS, Apple silicon, synthetic Models.

## A normal start

Build `10f12f8ae152`, commit `16f1ccd9`, the head that was reviewed and merged.

| | 26.1.188 | 27.0.300 |
| --- | --- | --- |
| PH-Composer loads | Yes | Yes |
| Help & Diagnostics | Supported | Not tested. PH-Composer is tested on SketchUp 2026 on macOS. |
| Check for updates, the real request | You have the newest build, 0.2.0a5. | The same |

A made-up 0.2.0a6 that needs SketchUp 2027 was named and not offered in 2026, and offered in 2027 (commit `77227b4f`).

## An older SketchUp, simulated

A temporary file in the Plugins folder, `aa_simulate_older_sketchup.rb`, made `Sketchup.version` answer `23.1.340` to `core/host_versions.rb` alone, before the loader ran. The start, the message and the buttons were real. The Ruby was not 2.7: `make older-sketchup-check` and its CI job cover that on 2.7.2. **No real SketchUp 2023, 2024 or 2025 was used, so that check is still owed.**

- Only `ph_composer.rb`, `core/host_versions.rb` and `older_sketchup.rb` loaded, in both versions. Extension Manager's entry ended with "Not loaded: it needs SketchUp 2026 or newer."
- SketchUp's notification appeared once the Model was open. In 2026 it was on screen for about 11 seconds with SketchUp in front, then went by itself. It came back at the next start.
- "Open release 0.2.0a5" (2026) asked for the release's address, which answers 200. "Do not show again" was pressed in both versions. The next start showed no message in either.
- Commit `12dd2916` in 2026 and `77227b4f` in 2027. The message code did not change after either, except for a comment.

The file and the stored answer were removed afterwards.

## The release step, rehearsed

In a throwaway worktree the list became `[2026, 2027]` and `make supported-versions` ran. Four documents and the offline help changed, only in their years. The Ruby suite (5,097 runs), the JavaScript suite, the tests of release, package and documents, and the lint passed with no test edited. Nothing of it was committed.
