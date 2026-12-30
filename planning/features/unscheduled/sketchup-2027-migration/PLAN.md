# SketchUp 2027 migration: plan

DATE: 2026-12-10
STATUS: In progress. State and later decisions are in the [progress comment](https://github.com/ph-composer/ph-composer-skp/issues/735#issuecomment-8194004057)
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: [#735](https://github.com/ph-composer/ph-composer-skp/issues/735)

This plan moves PH-Composer from the SketchUp 2026 (`26.1.188`) macOS proving host to **SketchUp 2027 (`27.0.x`)** on both **macOS** and **Windows 11**, while dropping SketchUp 2023–2025 support (`Ruby 2.7.2` and `Chromium 88`).

The maintainer authorized `SU27-00` and `SU27-01` on 2026-12-29. Every other stage needs its own go, and `SU27-03` is explicitly gated on the `D-SU27-2` complexity checkpoint after `SU27-02`.

---

## Decisions

- **`D-SU27-1` (Ed, 2026-12-10):** Drop SketchUp 2023–2025 (`Ruby 2.7.2`, `Chromium 88`). Adopt **Option B** provisionally:
  - Raise the extension compatibility floor in `src/ph_composer/` to **SketchUp 2026 (`Ruby 3.2.2`, `CEF 137`)** and retain SketchUp 2026 + 2027 compatibility.
  - Move the proving host, CI primary verification and `tools/hostkit/` to **SketchUp 2027 (`Ruby 3.4.9`, `CEF 149`, Qt/MDI)** only.
- **`D-SU27-2` (Ed, 2026-12-10 — Complexity gate):** Measure and log every 2026-only compatibility branch, workaround and duplicate asset throughout `SU27-01` and `SU27-02`. Hold a mandatory **Option B vs. Option A (SketchUp 2027-only)** checkpoint before `SU27-03` begins. Revisit `D-SU27-1` and consider shifting to **SketchUp 2027-only** if any of these thresholds trip:
  1. **State-machine divergence:** Qt/MDI on SketchUp 2027 requires separate observer, edit-context, focus or `UI.savepanel` / `UI.inputbox` state machines from SketchUp 2026 Cocoa rather than thin one-line guards.
  2. **Branch/code budget:** Retaining 2026 compatibility requires more than ~5 small version-branch sites or >~50 lines of 2026-only Ruby/JS code outside the icon/cursor extension selector.
  3. **Toolchain/CI drag:** Keeping Ruby `3.2.2` alongside `3.4.9` forces pinning obsolete CI runners, Bundler or RuboCop versions that block `3.4.9` maintenance.
  4. **Compound Qt/CEF 149 divergence:** The `SU27-02` probe shows multiple Cocoa/2026 workarounds conflicting with SketchUp 2027 Qt/CEF 149 behavior.

- **`D-SU27-2` outcome (Ed, 2026-12-29): keep SketchUp 2026.** Support the current SketchUp version and the one before it, under five rules:
  1. Build and test in SketchUp 2027 day to day. The host kit defaults to 2027.
  2. SketchUp 2026 gets one short check before each release: load, build a Model, export, and compare with 2027.
  3. Every difference between versions lives in one file, and an automated check fails when one appears anywhere else.
  4. The thresholds above stay as the limit: past about 5 version-specific places or 50 lines of 2026-only code, decide again.
  5. SketchUp 2026 is dropped when SketchUp 2028 ships, or sooner if the limit is passed.
  Taken from the [first run](evidence/first-run-2026-12-29.md), where one build ran in both versions with no change, before the drawing tools and overlays were tried in 2027. Dropping 2026 later means deleting code; bringing it back would not be that easy. Both versions can be claimed only when the same Model exports the same results from each.
- **`D-SU27-3` (Ed, 2026-12-29):** Make `tools/hostkit/` safe with two SketchUp versions open before any other stage, as the new `SU27-00`. It was part of `SU27-03`. The bridge selected SketchUp by a process name every version shares and could force-quit the other version ([#1048](https://github.com/ph-composer/ph-composer-skp/issues/1048)).

---

## Complexity ledger (measured in `SU27-02`, settled in `SU27-03c`, 2026-12-29)

What each place needs now that both versions are [measured](evidence/host-checks-2026-12-29.md), and what was done. "2026-only" means code that could be deleted if SketchUp 2026 were dropped.

| Site | File | Measured in 27.0.300 | What the code does | Version-specific places | 2026-only lines |
| --- | --- | --- | --- | --- | --- |
| Dual `.pdf` / `.svg` icons and cursors | [commands.rb](../../../../src/ph_composer/shell/commands.rb), [classify_tool.rb](../../../../src/ph_composer/features/zones/faces/classify_tool.rb) | SVG and PDF both draw, in 2026 too | SVG only for PH-Composer's own mark and Classify cursor. `icon_mac` and `icon_win` stay for icons other extensions supply | 0 | 0 |
| Model-close fallback | [panel_presence.rb](../../../../src/ph_composer/shell/panel_presence.rb), [active_model_watch.rb](../../../../src/ph_composer/session/active_model_watch.rb) | Both versions can switch Models without a callback ([#1054](https://github.com/ph-composer/ph-composer-skp/issues/1054)) | The same check in both. Done in [#1057](https://github.com/ph-composer/ph-composer-skp/pull/1057); it runs with the panel closed too since [#1058](https://github.com/ph-composer/ph-composer-skp/issues/1058). `onCloseModel` is not used, see below | 0 | 0 |
| `UI.inputbox` prompt padding | [host_prompt.rb](../../../../src/ph_composer/shell/host_prompt.rb) | Not needed. The padded label is whole but sits to the left | Pads in 2026 only | 1 | 5 |
| `UI.savepanel` replace question | [native_approval.rb](../../../../src/ph_composer/shell/native_approval.rb), [workflow.rb](../../../../src/ph_composer/export/workflow.rb) | The panel asks, as in 2026 | Nothing | 0 | 0 |
| Panel hidden and restored | [panel_presentation.rb](../../../../src/ph_composer/shell/panel_presentation.rb) | Never reported | Acts on what the page reports, in every version | 0 | 0 |
| Line quiet period, navigation-only commits | [model_session.rb](../../../../src/ph_composer/session/model_session.rb), [panel_generations.rb](../../../../src/ph_composer/session/panel_generations.rb) | Both hold | One shared list of measured builds, in place of two tests | 1 | 1 |
| Which version is supported | [host_versions.rb](../../../../src/ph_composer/core/host_versions.rb) | | Two tests against the one list of versions: whether this one is in it, and whether it is older than a given year. The second is used at load and by Check for updates | 2 | 0 |
| Clipboard keys in the panel | [clipboard_keys.js](../../../../src/ph_composer/html/clipboard_keys.js) | Do nothing | The page acts only when no native event follows the key ([#1070](https://github.com/ph-composer/ph-composer-skp/pull/1070)) | 0 | 0 |
| Runtime window freed after an export | [kept_dialogs.rb](../../../../src/ph_composer/shell/kept_dialogs.rb) | Ends SketchUp | Closed windows are kept in both versions ([#1065](https://github.com/ph-composer/ph-composer-skp/pull/1065)) | 0 | 0 |
| Escape after the menu item of an open window | [window_raise.rb](../../../../src/ph_composer/shell/window_raise.rb) | Ends the window | The page is asked whether it has the keyboard, in both versions ([#1073](https://github.com/ph-composer/ph-composer-skp/pull/1073)) | 0 | 0 |
| Typed `sill=` and `offset=` | [tool_measurements.rb](../../../../src/ph_composer/features/windows/placement/tool_measurements.rb) | Cannot be typed | Values that begin with a digit are accepted in both versions ([#1069](https://github.com/ph-composer/ph-composer-skp/pull/1069)) | 0 | 0 |
| Replacing a secret the other version stored | [credential_store.rb](../../../../src/ph_composer/library/connection/credential_store.rb) | Cannot be read back, in either version | One keychain item per SketchUp version, named by the program's bundle identifier, so no version test ([#1064](https://github.com/ph-composer/ph-composer-skp/issues/1064)). Replacing stays one step, and the user connects once in each version | 0 | 0 |

**Count since `SU27-06`: 4 version-specific places and 6 lines of 2026-only code, against the limit of 5 and 50.** It was 3 and 7 after `SU27-03c`. All four are methods of [host_versions.rb](../../../../src/ph_composer/core/host_versions.rb). `make lint-versions` counts them and fails when a version test appears in another file. The estimate in `SU27-02` was 2 and 3. It left out the comparison in `support_report.rb`, and it did not count the lines of the method that the padding needs.

**`AppObserver#onCloseModel` is not used.** Nothing needs it. SketchUp 2026 does not have it, so the present way of noticing a closed Model has to stay: a closed Model is not `valid?`, every read of the sessions drops it, `ActiveModelWatch` looks every 0.25 s, and work queued for it is dropped when it runs ([#1059](https://github.com/ph-composer/ph-composer-skp/issues/1059)). The callback would add a second way for 2027 only, and it would not free a closed Model's memory, which is held for another reason ([#1066](https://github.com/ph-composer/ph-composer-skp/issues/1066)).

Outside the extension, and outside the limit: CI runs Ruby 3.2.2 beside 3.4.9, and the host kit has one class of about 60 lines for 2026 (`WindowPerModel` in [host_bridge.py](../../../../tools/hostkit/host_bridge.py)).

None of the four thresholds is met.

---

## Stages

### `SU27-00` — Host kit safe with two versions open

Tracked in [#1048](https://github.com/ph-composer/ph-composer-skp/issues/1048). Find SketchUp by the path of its executable and address it by process id, so a command for one version never reaches another. Refuse an open SketchUp 2027 without the discard flag until its tabs can be read (`SU27-03`).

### `SU27-01` — Offline Ruby `3.4.9` support

Tracked in [#1049](https://github.com/ph-composer/ph-composer-skp/issues/1049).

The floor bump to SketchUp 2026 that this stage first held (items 3, 5 and 6, and the Ruby `2.7.2` removals
in items 1 and 2) landed on its own in [#746](https://github.com/ph-composer/ph-composer-skp/issues/746), after Ed moved the floor as BV-55 of
[Building versions](../building-versions/DECISIONS.md). The floor is Ruby `3.2.2` and Chromium 137; CI runs
`["3.2.2"]`. What remains brings the offline suite up to Ruby `3.4.9`:

1. Bump `SUPPORTED_RUBY` in [tests/test_helper.rb](../../../../tests/test_helper.rb) to `3.2...3.5` (covering `3.2.2` and `3.4.9`).
2. Update [.github/workflows/ci.yml](../../../../.github/workflows/ci.yml) matrix to `["3.2.2", "3.4.9"]` and verify [Gemfile](../../../../Gemfile) (`rubocop` `1.91.0`) runs cleanly on `3.4.9`.
3. **Done in [#746](https://github.com/ph-composer/ph-composer-skp/issues/746):** `TargetRubyVersion: 3.2`, the `RUBY_FLOOR` rerun removed, ESLint at Chromium 137 (`ecmaVersion: 2025`), and `browser_check.py` on Chrome for Testing 137. A Chromium 149 run, if SU27-02 needs one, is new work.
4. Replace `require "base64"` in [exporter_output.rb](../../../../src/ph_composer/export/exporter_output.rb) and [inline_image.rb](../../../../src/ph_composer/shell/inline_image.rb) with built-in `pack("m0")` / `unpack1("m0")`, preserving strict-decode `ArgumentError` validation on malformed base64 so shipping Ruby has zero dependency on the extracted `base64` gem.
5. **Done in [#746](https://github.com/ph-composer/ph-composer-skp/issues/746):** [sketchup-2023-floor](../../../archive/sketchup-2023-floor/README.md) archived as superseded; its Climate cross-version preference check is carried by `SU27-02`.
6. **Done in [#746](https://github.com/ph-composer/ph-composer-skp/issues/746):** floor references in `AGENTS.md`, `TECH_STACK.md`, `CODING_STANDARDS.md`, `SKETCHUP_HOST_BEHAVIOR.md`, `REVIEW.md` and `DEVELOPMENT.md`.
- **Gate:** `make ci` green on both Ruby `3.2.2` and Ruby `3.4.9`.

### `SU27-02` — macOS SketchUp 2027 install, host probe and Complexity Checkpoint (`D-SU27-2`)

Tracked in [#1050](https://github.com/ph-composer/ph-composer-skp/issues/1050), whose checklist extends the one below. It is measured: the [first run](evidence/first-run-2026-12-29.md), [which switches of Model are announced](evidence/panel-follows-model-2026-12-29.md) and [the rest of the checks](evidence/host-checks-2026-12-29.md).

Measure real SketchUp 2027 behavior on macOS before changing host logic or `tools/hostkit/`:

1. Install the latest SketchUp 2027 (`27.0.x`, Apple Silicon) alongside SketchUp 2026 on macOS.
2. Run a read-and-observe host probe covering:
   - Ruby `3.4.9` stdlib (`fiddle`, `cgi`, `open3`, `Sketchup::Http::Request` + OpenSSL `3.5.6`).
   - `.pdf` vs. `.svg` toolbar icons and cursors, plus toolbar visibility/position persistence across restarts under Qt.
   - `UI.inputbox` padding, `UI.savepanel` overwrite prompt (confirming `SU-64319` is fixed), `UI::Notification`, menu `&` handling, and closing the last window quitting SketchUp.
   - Tabbed MDI (`onActivateModel`, new `AppObserver#onCloseModel`, hidden-model commit routing, active-tool switches across tabs).
   - CEF 149 (`Pyodide 0.24.1` loopback HTTP boot, HBJSON + METr export, `Cmd-Z` / `Escape` shortcuts, `document.visibilityState`).
   - The three `26.1.188`-gated behaviors (`visibility_changed`, Line-tool quiet window, navigation-only commit ordering).
   - Carried Climate cross-version check (`ComputerSettings` shared across SU 2026 and SU 2027; `Sketchup.write_default` scoping/migration across versions).
3. Record all measured results in [SKETCHUP_HOST_BEHAVIOR.md](../../../../context/SKETCHUP_HOST_BEHAVIOR.md) and packet `evidence/`.
4. Populate the complexity ledger above and hold the **`D-SU27-2` Option B vs. Option A checkpoint** with Ed before `SU27-03` starts.

### `SU27-03` — Extension adaptations and `tools/hostkit/` migration to SketchUp 2027

Tracked in [#1051](https://github.com/ph-composer/ph-composer-skp/issues/1051).

1. Implement host adaptations surfaced by `SU27-02`, starting with the four [defects](evidence/host-checks-2026-12-29.md#defects-found). The ledger above replaces the older list here (add `AppObserver#onCloseModel` in [host_observers.rb](../../../../src/ph_composer/session/host_observers.rb), update icons/cursors/prompts/savepanel per measured Qt behavior, widen the three `26.1.188` host gates to verified `27.0.x` builds — or remove 2026-only guards if `D-SU27-2` pivots to Option A).
2. Migrate `tools/hostkit/` ([host_bridge.py](../../../../tools/hostkit/host_bridge.py), [Makefile](../../../../Makefile) `SKETCHUP_VERSION ?= 2027`, [interaction_benchmark.py](../../../../tools/hostkit/interaction_benchmark.py) and `hostkit` tests) to target **SketchUp 2027 by default** (the 2026 release check keeps launch, evaluate, save and quit), replacing Cocoa separate-window `AXRaise` logic with Qt/MDI handling.
3. Run the macOS SketchUp 2027 native acceptance pass.

### `SU27-04` — Windows code preparation (offline)

Prepare Windows platform support prior to Windows host testing (converging with [windows-support/PRD.md](../windows-support/PRD.md)):

1. Implement Windows directory resolution, atomic replace and offline tests in [computer_settings.rb](../../../../src/ph_composer/shell/computer_settings.rb) (roaming application-data folder outside SketchUp's versioned folder, closing the Climate E3 carry-over).
2. Audit and unit-test Windows filesystem and platform edge cases ([artifact_pair.rb](../../../../src/ph_composer/export/artifact_pair.rb) and [exporter_output.rb](../../../../src/ph_composer/export/exporter_output.rb) NTFS rename-over-existing and file-locking semantics, [preferences.rb](../../../../src/ph_composer/shell/preferences.rb) `apple_locale` Windows path, `agent_access` loopback and client paths).
3. Settle `Q-SU27-2` (manual guided Windows pass vs. minimal cross-platform bridge transport). Recommended 2026-12-30: by hand, with [HOST_PASS.md](../windows-support/HOST_PASS.md).

### `SU27-05` — Windows 11 + SketchUp 2027 host acceptance pass

Verify PH-Composer on a Windows 11 + SketchUp 2027 host:

- RBZ install, Help & Diagnostics, and clean uninstall/reinstall.
- `ComputerSettings` persistence outside SketchUp's versioned folder + Climate folder cases (`CM03`, `CM04`, `CM08`).
- `CredentialStore` Windows Credential Manager `Fiddle` write/read/delete (`Advapi32`).
- CEF 149 + Pyodide `0.24.1` boot, HBJSON + METr export, and NTFS atomic pair commit/restart recovery.
- Overlays, HUD, `.svg` toolbar icons/cursors, `Ctrl-Z`/`Shift`-click/`Escape`, `UI.savepanel` overwrite behavior, and MDI tab switching.
- Fix any Windows defects and record measured host facts in [SKETCHUP_HOST_BEHAVIOR.md](../../../../context/SKETCHUP_HOST_BEHAVIOR.md).

### `SU27-06` — Release story, supported-host metadata, `docs-pass` and closeout

Tracked in [#1055](https://github.com/ph-composer/ph-composer-skp/issues/1055): one package for both versions, one list of supported versions, a check at load, an update check that knows the oldest supported SketchUp, and a release check in both. Ed confirmed this plan on 2026-12-29, including refusing to load below the oldest supported version. It follows `SU27-03`.

1. The code is in [#1080](https://github.com/ph-composer/ph-composer-skp/pull/1080), with its [host checks](evidence/supported-versions-2026-12-30.md). The list holds 2026 alone until the release, which adds 2027 as the [development guide](../../../../docs/DEVELOPMENT.md#supported-sketchup-versions) says. The site change waits as a draft, [ph-composer.github.io#20](https://github.com/ph-composer/ph-composer.github.io/pull/20).
2. Archive `windows-support` (once satisfied) and `sketchup-2027-migration` per `planning-conventions`.
