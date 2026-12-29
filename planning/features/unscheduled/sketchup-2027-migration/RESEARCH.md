# SketchUp 2027 developer research and codebase audit

DATE: 2026-12-10
STATUS: Research of 2026-12-10 on 27.0.264, with [corrections from the installed 27.0.300](#3-corrections-from-the-installed-build-2026-12-29)
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: [#735](https://github.com/ph-composer/ph-composer-skp/issues/735)

Initial technical assessment of **SketchUp 2027 (`27.0.264`)** against PH-Composer's Ruby, JavaScript, Python/Pyodide, native host-behavior assumptions and development tooling.

---

## 1. SketchUp 2027 platform changes and codebase impact

### 1.1 macOS Cocoa to Qt UI unification and trays

- **What changed:** SketchUp 2027 replaces the legacy macOS Cocoa UI layer with **Qt** to match Windows—introducing dockable trays, dockable toolbars, a dockable Ruby Console, Windows-style Materials/color picker, rearranged menus (*Settings* -> *Preferences*) and tabbed Multi-Document Interface (MDI).
- **Trays vs. `UI::HtmlDialog`:** SketchUp's Ruby API still exposes **no public API to embed or dock a `UI::HtmlDialog` inside a native tray**.
  - **Impact:** PH-Composer's main panel ([panel.rb](../../../../src/ph_composer/shell/panel.rb)), Help & Diagnostics dialog (`support_dialog.rb`) and Agent Access dialog (`agent_access/dialog.rb`) remain floating `UI::HtmlDialog` windows on both macOS and Windows. Dockable native trays do not break our panel architecture.

### 1.2 Ruby interpreter upgrade (3.2.2 -> 3.4.9) and OpenSSL 3.5.6

- **Compiled C extensions:** SketchUp 2027 upgrades embedded Ruby from `3.2.2` to **`3.4.9`** on both macOS and Windows, requiring native C extensions to recompile.
  - **Impact:** PH-Composer ships pure Ruby plus Pyodide WASM, so **no C-extension rebuild is needed**.
- **Extracted stdlib (`require "base64"`):** Ruby 3.4 moved `base64` from a default gem to a bundled gem.
  - **Impact:** [exporter_output.rb](../../../../src/ph_composer/export/exporter_output.rb) (`Base64.strict_decode64`) and [inline_image.rb](../../../../src/ph_composer/shell/inline_image.rb) (`Base64.strict_encode64`) call `require "base64"`, risking a `LoadError` if SketchUp 2027's embedded stdlib omits bundled gems. By contrast, [preferences.rb](../../../../src/ph_composer/shell/preferences.rb) already uses built-in `Array#pack("m0")` and `String#unpack1("m0")` with no gem dependency.
- **Other stdlib modules (`fiddle`, `cgi`):**
  - [credential_store.rb](../../../../src/ph_composer/library/connection/credential_store.rb) loads `fiddle` and `fiddle/import` (macOS `Security.framework` Keychain and Windows Credential Manager `Advapi32`).
  - [report_html.rb](../../../../src/ph_composer/export/report_html.rb) loads `cgi`.
  - Both remain in Ruby 3.4 stdlib, but `Fiddle` on both OSes—especially the unverified Windows Credential Manager backend—must be host-tested on Ruby `3.4.9`.
- **Frozen string literals:** Every Ruby file already starts with `# frozen_string_literal: true`, avoiding Ruby 3.4 chilled-string compatibility warnings.
- **CI matrix gap:** [ci.yml](../../../../.github/workflows/ci.yml) tests only Ruby `2.7.2` and `3.2.2` (on `ubuntu-24.04`), and [Gemfile](../../../../Gemfile) pins `rubocop` `1.91.0`. Ruby `3.4.9` needs to be added and verified against the linter and offline suite.

### 1.3 macOS Qt UI workarounds to re-verify

Trimble's 2027 developer release notes warn that macOS-specific UI workarounds for Cocoa must be re-tested under Qt:

- **`UI.inputbox` label padding:** [host_prompt.rb](../../../../src/ph_composer/shell/host_prompt.rb) appends 16 trailing spaces (`PADDING = " " * 16`) to every prompt because Cocoa wrapped the last word out of sight ([SKETCHUP_HOST_BEHAVIOR.md](../../../../context/SKETCHUP_HOST_BEHAVIOR.md)). Re-check alignment and clipping under Qt on macOS and Windows.
- **`UI.savepanel` overwrite confirmation:** [native_approval.rb](../../../../src/ph_composer/shell/native_approval.rb) and [workflow.rb](../../../../src/ph_composer/export/workflow.rb) skip `UI.messagebox` confirmation on `:platform_osx` assuming the native macOS save sheet already prompted. Verify Qt's macOS save dialog still prompts before overwriting (and test on a patched 27.0.x build given early forum reports of macOS Save As bug `SU-64319`).
- **Vector icons and cursors:** SketchUp 2027 adds `.svg` support for `UI::Command#small_icon=` and `large_icon=` on macOS (previously macOS required `.pdf`, Windows `.svg`).
  - [commands.rb](../../../../src/ph_composer/shell/commands.rb) and [classify_tool.rb](../../../../src/ph_composer/features/zones/faces/classify_tool.rb) currently branch `:platform_osx ? "pdf" : "svg"`.
  - Re-verify `.pdf` toolbar icons and cursors under Qt on macOS, or switch 2027+ to `.svg` everywhere. Also re-verify toolbar state persistence across restarts (`get_last_state` / `restore` in `commands.rb`), as users reported toolbar layout shifts in 27.0.
- **Notifications, menus and closing the last window:** Re-verify `UI::Notification` ([host_notice.rb](../../../../src/ph_composer/shell/host_notice.rb)), `&` stripping in menu titles, and the new macOS behavior where closing the main window quits SketchUp instead of leaving an open process with no document.

### 1.4 Cross-platform MDI (tabbed models) and observer changes

- **Observer API additions and deprecations:** SketchUp 2027 adds `Sketchup::AppObserver#onCloseModel` and deprecates `ModelObserver#onDeleteModel`, `ModelObserver#onEraseAll` and `UI.refresh_toolbars`.
  - PH-Composer uses none of the deprecated methods.
  - Currently [panel_presence.rb](../../../../src/ph_composer/shell/panel_presence.rb) catches up when a closed Model leaves `Sketchup.active_model` nil without firing a callback. On 2027+, [host_observers.rb](../../../../src/ph_composer/session/host_observers.rb) can implement `onCloseModel` to detach closed sessions immediately.
- **MDI on Windows as well as macOS:** With tabbed and floating document windows on both platforms, `onActivateModel` and multi-model switching are no longer macOS-only ([panel.rb](../../../../src/ph_composer/shell/panel.rb)). Re-verify:
  - Tab switches firing `onActivateModel` and refreshing the panel.
  - Cross-model observer delivery quirks recorded in [SKETCHUP_HOST_BEHAVIOR.md](../../../../context/SKETCHUP_HOST_BEHAVIOR.md) (where operations on a hidden Model delivered `onTransactionCommit` to the active Model's observer).
  - Tool state across model switches (2027 changed active-tool handling on model switch; re-verify `ModelSession::GESTURE_TOOLS` / `SELECTED_TOOLS` guards).

### 1.5 CEF 137 -> CEF 149 (`UI::HtmlDialog` and Pyodide)

- **Pyodide `0.24.1` on loopback HTTP:** [http.rb](../../../../src/ph_composer/runtime/http.rb) serves the runtime page on `http://127.0.0.1:<port>/<token>/...` with COOP/COEP/CORP and `X-Content-Type-Options: nosniff`. Because CEF 149 tightens Chromium Private Network Access, MIME and WASM policies, verify Pyodide cold boot, HBJSON translation and METr export on both macOS and Windows.
- **Shortcuts, focus and page visibility:** SketchUp 2027 fixed CEF keystrokes leaking to application shortcuts. Re-test `Cmd/Ctrl-Z` / `Cmd/Ctrl-Shift-Z` ([panel.js](../../../../src/ph_composer/html/panel.js)), `Escape` routing and `document.visibilityState` transitions under Qt + CEF 149.

### 1.6 Exact `26.1.188` version gates and support metadata

Three measured-host optimizations check `Sketchup.version == "26.1.188"` verbatim and will silently fall back on SketchUp 2027 until re-measured and widened:

1. [panel_presentation.rb](../../../../src/ph_composer/shell/panel_presentation.rb): `visibility_changed` pause/restore on minimize or occlusion.
2. [model_session.rb](../../../../src/ph_composer/session/model_session.rb): `record_line_commit` quiet window during sustained Line drawing.
3. [panel_generations.rb](../../../../src/ph_composer/session/panel_generations.rb): `measured_host?` navigation-only commit detection.

Hardcoded 2026 strings in support reporting and extension metadata:

- [support_report.rb](../../../../src/ph_composer/shell/support_report.rb) (`SUPPORTED_MACOS_MAJOR = 26`, `SUPPORTED_TEXT = "SketchUp 2026 on macOS"`)
- [ph_composer.rb](../../../../src/ph_composer.rb) (`EXTENSION.description`)
- [help/index.html](../../../../src/ph_composer/help/index.html)

### 1.7 Development tooling (`tools/hostkit/`)

- **Tabbed MDI breaks window-per-model automation:** [host_bridge.py](../../../../tools/hostkit/host_bridge.py) (`show-model`, `raise_document`) uses AppleScript System Events to list windows containing `" - SketchUp"` and calls `AXRaise` on the target window. When multiple models live as tabs in one Qt window, `AXRaise` cannot select a background tab.
- **Qt Accessibility / lifecycle:** `host_bridge.py` also relies on macOS Accessibility (`osascript` key code `53` for Escape dialog guard, `activate_sketchup_once`, `terminate:` shutdown, `recovery_copy` path) and [Makefile](../../../../Makefile) defaults `SKETCHUP_VERSION ?= 2026`. All of these need verification or redesign under Qt on 2027.
- **Windows gap:** `host_bridge.py` is currently macOS-only (`Path.home() / "Library/Application Support"`, `/Applications/...`, `osascript`, `pgrep`).

### 1.8 Existing Windows gaps and SketchUp 2027 OS floor

Tracked in [windows-support/PRD.md](../windows-support/PRD.md):

- [computer_settings.rb](../../../../src/ph_composer/shell/computer_settings.rb) returns `available? == false` outside `:platform_osx`, disabling Climate data folder settings on Windows.
- [credential_store.rb](../../../../src/ph_composer/library/connection/credential_store.rb) Windows Credential Manager backend has never been executed on a Windows host.
- NTFS `File.rename` overwrite semantics, file-locking/antivirus holds ([artifact_pair.rb](../../../../src/ph_composer/export/artifact_pair.rb), [exporter_output.rb](../../../../src/ph_composer/export/exporter_output.rb)), `Ctrl` vs. `Cmd` shortcuts and `UI.savepanel` overwrite behavior require real Windows verification.
- **OS/hardware floor:** SketchUp 2027 drops **Intel Macs** (Apple Silicon only), **macOS Sonoma**, and **Windows 10** (Windows 11 only).

---

## 2. Compatibility floor tradeoff (`Q-SU27-1`)

The key finding from auditing the codebase is that **most pre-2027 complexity is concentrated in `tools/hostkit/`, CI, and the SketchUp 2023 floor (`Ruby 2.7` + `Chromium 88`)**, rather than inside `src/ph_composer/` between SketchUp 2026 and 2027.

| Dimension | Option A: SU 2027-only floor | Option B: Proving host & `hostkit` on 2027; extension keeps 2026 + 2027 (drop 2023–2025) | Option C: Keep SU 2023–2027 span |
| --- | --- | --- | --- |
| **Ruby floor & CI** | `3.4.9` only; drop `2.7.2` and `3.2.2` legs, unpin `ubuntu-24.04` in `ci.yml`, drop `2.7` RuboCop target | `3.2.2` + `3.4.9`; drops `2.7.2` (oldest pain point) while testing both modern Rubies | `2.7.2` + `3.2.2` + `3.4.9`; keeps `ubuntu-24.04` pin and Ruby 2.7 workarounds (`server.rb`, etc.) |
| **JS / CSS floor** | Chromium 149; remove Chromium 88 restrictions in `eslint.config.mjs` and `base.css` workarounds | Chromium 137; still drops Chromium 88 restrictions in `eslint.config.mjs` and `base.css` | Chromium 88; keeps full `eslint.config.mjs` AST/property blocklist and CSS fallbacks |
| **`src/ph_composer/` branching** | Zero version branches; `.svg` icons/cursors on both OSes (drop `.pdf` duplicates), `onCloseModel` only, drop Cocoa workarounds | Small (~15–20 lines): keep `.pdf` icons/cursors on macOS < 27 (or both if `.pdf` still works on Qt), keep `PanelPresence` fallback alongside `onCloseModel`, widen `26.1.188` checks after 2027 re-measurement | Same small runtime guards plus `drawing_element_visible?` 2023–2025 branch and 2023 cursor hotspot constraints |
| **`tools/hostkit/`** | Single target (`2027`); update `host_bridge.py` for Qt/MDI once without supporting Cocoa dual-path | Single target (`2027`) for automated host acceptance; SU 2026 stays best-effort without re-running `hostkit` | Must maintain `hostkit` across Cocoa (`2023`/`2026`) and Qt/MDI (`2027`) |
| **Unrun host gates** | Supersedes `sketchup-2023-floor`; 2027 macOS + Windows are the only gates | Supersedes `sketchup-2023-floor`; 2027 macOS + Windows are the release gates | Leaves `sketchup-2023-floor` open as a release/support gate |
| **User / hardware impact** | Requires SU 2027 (drops SU 2026, Intel Macs, macOS Sonoma, Windows 10) | Runs on SU 2026 (last Intel Mac / Win 10 release) and SU 2027; only 2027 is host-verified | Runs on SU 2023–2027 |

### Preliminary engineering read

- Between **Option A** and **Option C**, there is little reason to keep the SU 2023–2025 floor (`Ruby 2.7.2`, `Chromium 88`, unrun `sketchup-2023-floor` gate) with no users on 2023.
- Between **Option A** and **Option B**, keeping `tools/hostkit/` single-target on **2027** eliminates the main dual-version automation burden either way. The real choice is whether to drop **2026** cleanly (`Option A` — single Ruby 3.4 target, single `.svg` icon set, single `onCloseModel` lifecycle, no Cocoa workarounds) or keep low-cost **2026** compatibility in `src/` (`Option B` — e.g. for alpha testers on Intel Macs or Windows 10 who cannot upgrade to SketchUp 2027).

---

## 3. Corrections from the installed build (2026-12-29)

Read from SketchUp 27.0.300 on macOS and from `main` at `9bc8941f`. Nothing here ran inside SketchUp 2027: PH-Composer has not been loaded there.

| Section | What we expected | What we found |
| --- | --- | --- |
| 1.2 | `base64` might be missing | 27.0.300 includes the gem, version 0.2.0. It loads in the embedded Ruby outside SketchUp. `SU27-01` removes the dependency anyway |
| 1.2 | Ruby 3.4.9 untested | The Ruby suite at `9bc8941f`, run on the app's own Ruby library through a small launcher: 5,003 runs, 0 failures, 4 skips, the same as on 3.2.2. Nine tests that start a second Ruby first failed because the app has no `bin/ruby`; they passed when pointed at the launcher |
| 1.2 | | Every shipping Ruby file compiles on 3.4.9 with warnings on, and gives none |
| 1.3 | `SU-64319` (Save As) needs a patched build | Unknown. No release notes for 27.0.300 were found |
| 1.5 | CEF 149 | Confirmed: 149.0.4 against 137.0.19 in 2026 |
| 1.7 | `AXRaise` cannot select a tab | Also, the open-document guard counts windows, so it cannot see a Model in a background tab |
| 1.7 | Host kit work can wait for `SU27-03` | No. It selected SketchUp by a name every version shares and could force-quit the other version ([#1048](https://github.com/ph-composer/ph-composer-skp/issues/1048)) |

SketchUp 2027 window titles still contain ` - SketchUp`, and System Events can address one process by its id.
