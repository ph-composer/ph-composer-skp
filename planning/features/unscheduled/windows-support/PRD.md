# Windows support verification

DATE: 2026-09-30
STATUS: In progress. State is in [STATUS.md](STATUS.md)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1007](https://github.com/ph-composer/ph-composer-skp/issues/1007)

## Problem

All host evidence is from macOS. `context/TECH_STACK.md` states the first release candidate is
macOS-only and Windows support is a separate gate. Several Phase 1 behaviors depend on the
platform, not only on SketchUp.

## Platform-sensitive areas

| Area | Why it can differ on Windows |
| --- | --- |
| Canonical pair commit, rename and restart recovery | File locking, rename-over-existing semantics, antivirus holds, path length and separators |
| Native Save dialog and destination cancel | Different native dialog |
| HtmlDialog panel and runtime page | Different CEF build and GPU path; focus and Escape routing |
| Keyboard and modifier gestures | Ctrl versus Cmd, Shift-click plane selection, layered Escape |
| Overlay drawing, occlusion and HUD text | Different GPU drivers and font rendering |
| Installed footprint and extension paths | Plugins folder location, user-profile paths with non-ASCII names |
| Measured tolerances and observer ordering | Should match, but are host claims until measured |

## Carried from later phases

Windows work that a later phase left out on purpose. Each is built and tested here, not in the
phase that named it.

| Item | From | What is owed |
| --- | --- | --- |
| The per-computer settings file on Windows | [Climate](../../../archive/phase-04-climate/PLAN.md#deferred-out-of-this-packet), E3, 2026-11-17 | The Climate phase builds `shell/computer_settings.rb` for macOS only; on Windows the service is unavailable and the climate data folder commands refuse. Owed: choose the Windows folder (the user's roaming application-data folder is the candidate, unverified), write the rule and its tests (**done 2026-12-30**: that folder, resolved from `APPDATA`), and confirm on a host that the file is created, survives a restart and sits outside SketchUp's versioned folder. Then the Climate packet's folder cases CM03, CM04 and CM08 on Windows |

## Acceptance shape

[HOST_PASS.md](HOST_PASS.md) is the exact checklist. In outline, on a named SketchUp 2027 build on Windows 11: install the RBZ; rerun the P1-A native probe; rerun
the P1-F integrated case including injected pair-commit failure and restart recovery; exercise
Classify gestures and layered Escape; confirm Pyodide boot and translation; record host, OS and
CEF versions. Divergences become host-behavior entries and fixes with regression tests. The
offline gate should gain whatever Windows-path unit coverage the run exposes as missing.

## Open questions

| # | Question |
| --- | --- |
| Q1 | **Answered 2026-12-29 (`D-SU27-6`):** Windows 11 and SketchUp 2027 |
| Q2 | Who has the test machine? It must be a PC that SketchUp supports, with its own graphics card. Trimble supports neither ARM nor Parallels |
| Q3 | **Answered 2026-12-29 (`D-SU27-6`):** once, on SketchUp 2027, through [#735](https://github.com/ph-composer/ph-composer-skp/issues/735) |
