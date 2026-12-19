# Compatibility floor: SketchUp 2023 to SketchUp 2026

DATE: 2026-12-11
STATUS: In review ([PR #747](https://github.com/ph-composer/ph-composer-skp/pull/747))
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#746](https://github.com/ph-composer/ph-composer-skp/issues/746)

Ed moved the compatibility floor to SketchUp 2026 as BV-55 in the
[Building versions decisions](../features/unscheduled/building-versions/DECISIONS.md) ("Move the floor to SU 2026"). BV-S1
applied it to its own check 11 only. This writeup inventories every place the 2023 floor is stated or
enforced and proposes the change for each. Ed said go on 2026-12-11, D1 and D2 as recommended.

## Recommendation and the two decisions

Land the move as one PR that changes statements, the offline gate and the lint ceilings, and changes
no shipped file: the RBZ stays byte-identical. Two decisions shape it.

**D1. Take the floor half of SU27-01 now.** The [SketchUp 2027 migration](../features/unscheduled/sketchup-2027-migration/PLAN.md)
already decided the same floor (`D-SU27-1`, 2026-12-10) and listed most of these files in stage
`SU27-01`, held until the SketchUp 2027 upgrade is bought and bundled with Ruby 3.4.9 support. BV-55
un-holds only the floor. Recommended: this PR takes SU27-01 items 3, 5 and 6 and the 2.7.2 removals in
items 1 and 2. SU27-01 keeps the Ruby 3.4.9 CI leg, the `SUPPORTED_RUBY` upper bound, the `base64`
removal and the Chromium 149 checks. The 2027 packet's PLAN and STATUS say what was taken.

**D2. Move the lint ceilings with the floor.** A ceiling below the declared floor is a second,
undeclared floor that the next contributor has to discover. Recommended: raise RuboCop's target to 3.2
and the panel's ESLint ceiling to Chromium 137, and move `tools/runtime/browser_check.py` to Chromium
137 in the same PR, because the ESLint ceiling and the runtime browser check must name the same engine.
The alternative is statements only, with both ceilings left at 2.7 and 88 until SU27-01.

Raising a ceiling permits newer syntax; it adopts none. RuboCop with `TargetRubyVersion: 3.2` on the
current tree, run 2026-12-11 on a scratch config: **0 offenses**. No enabled cop starts demanding Ruby 3
syntax, so D2 forces no code change.

## The 2026 host, from the records

| Fact | Value | Source |
| --- | --- | --- |
| Build | SketchUp 26.1.188, macOS | [host spikes](../features/unscheduled/building-versions/evidence/host-spikes.md), SP-1 |
| Embedded Ruby | 3.2.2 | same; [measured host behavior](../../context/SKETCHUP_HOST_BEHAVIOR.md) line 4 |
| HtmlDialog engine | Chrome 137.0.7151.121 (`navigator.userAgent`) | [Phase 7 MS2 evidence](../native-acceptance/evidence/phase-07-ms2.md) |

## What the move requires

### Statements of the floor

| File | Today | Proposed |
| --- | --- | --- |
| `AGENTS.md` | "Target Ruby 2.7 and Chromium 88, the SketchUp 2023 compatibility floor" | "Target Ruby 3.2 and Chromium 137, the SketchUp 2026 compatibility floor" |
| `context/TECH_STACK.md` runtime compatibility | Target SketchUp 2023 (Overlay); Ruby 2.7, Chromium 88; gate on 2.7.2 and 3.2.2 | Target SketchUp 2026 (Ruby 3.2.2, Chromium 137); `Sketchup::Overlay` (2023.0) is below it; gate on 3.2.2 |
| `context/TECH_STACK.md` support scope | "SketchUp 2023 stays the implementation compatibility floor" | Delete the sentence: the verified scope and the floor are now the same version |
| `context/TECH_STACK.md` CSP paragraph | `'unsafe-eval'` for Pyodide "on the Chromium 88 floor" | "for Pyodide" (the CSP itself is unchanged; see permits) |
| `context/TECH_STACK.md` panel | "targets Chromium 88 and ES2020" | "targets Chromium 137" and the ES year chosen under D2 |
| `context/CODING_STANDARDS.md` Ruby | "Target Ruby 2.7"; offline suite on 2.7.2 and 3.2.2; keep pattern matching out | "Target Ruby 3.2. SketchUp 2026 embeds 3.2.2." Suite on 3.2.2. Replace the pattern-matching line with: syntax newer than Ruby 2.7 (endless methods, pattern matching, hash shorthand, `Data.define`) is adopted by separate decision; until then match the file |
| `context/CODING_STANDARDS.md` JavaScript | "Target Chromium 88 and ES2020"; ESLint checks methods after 88 | "Target Chromium 137"; ESLint checks syntax and globals |
| `context/SKETCHUP_HOST_BEHAVIOR.md` tolerance row | "pending SketchUp 2023 and Windows evidence" | "pending Windows evidence" |
| `context/SKETCHUP_HOST_BEHAVIOR.md` visibility row | 2023 to 2025 need a child element; "Branch on the host version" | Keep the fact; consequence: below the floor, no reader branches on it (no `src/` call site exists today) |
| `context/SKETCHUP_HOST_BEHAVIOR.md` Overlay row | "It is why SketchUp 2023 is the compatibility floor" | "It is below the SketchUp 2026 floor (BV-55)" |
| `context/SKETCHUP_HOST_BEHAVIOR.md` digest row | "SketchUp 2023 is the floor packet's to check" | Delete the clause: the row was measured on the floor host |
| `REVIEW.md` | Ruby 2.7.2 / Chromium 88 in P0/P1 breakage, the CI-enforced list, the floor check and the `html/` path check | Ruby 3.2.2 and Chromium 137 in each of the four places |
| `docs/DEVELOPMENT.md` | Install 3.2.2 and 2.7.2; second `make ci RUBY=…2.7.2` block; Actions runs both | Install 3.2.2; one `make ci`; Actions runs 3.2.2 |
| `docs/RHINO_HANDOFF.md` step 2 | "SketchUp 2023 or newer" | "SketchUp 2026 or newer" |
| `Gemfile` comment | One lock across 2.7.2 and 3.2.2 | One Ruby, 3.2.2; RuboCop 1.91.0 stays pinned (no lock change) |
| `.github/workflows/release.yml` comment | "CI on main runs both 2.7.2 and 3.2.2" | "CI on main runs 3.2.2" |
| `tools/ruby_syntax.rb` header | Runs on 2.7 (the 2023 floor) and 3.2+ | Runs on the floor's 3.2 |

### Enforcement in the offline gate

| File | Today | Proposed |
| --- | --- | --- |
| `.github/workflows/ci.yml` | Matrix `["2.7.2", "3.2.2"]`, comment names 2023 | Matrix `["3.2.2"]`, kept as a matrix for SU27-01's 3.4.9; the `ubuntu-24.04` pin stays (3.2.2 needs it). The only required check is `CI gate`, so dropping a leg breaks no branch rule |
| `tests/test_helper.rb` | `SUPPORTED_RUBY` 2.7...3.3; message cites a "Ruby versions" section `docs/DEVELOPMENT.md` does not have | 3.2...3.3; message cites "Set up the checkout" |
| `Makefile` `hostkit-test` | `RUBY_FLOOR` reruns generated-Ruby tests under 2.7.2 | Remove `RUBY_FLOOR` and the rerun: with one Ruby it is dead |
| `tools/hostkit/tests/test_host_wait.py` | `ReadBindingTest` docstring: stubs written for Ruby 2.7, no endless methods | Stubs written for the floor's Ruby 3.2 |
| `tests/support/dom_stub.js` | Dispatch models Chromium 88: a target's listeners run in the order added, capture or not ("later versions" put capture first) | Model the floor's engine: a target's capture listeners first. The panel's capture listeners sit on ancestors (`document`, `body`, an owner), where both engines agree, so no panel test should change; if one does, it shows code that behaves differently on the 2026 host today |

### Lint ceilings (D2)

| File | Today | Proposed |
| --- | --- | --- |
| `.rubocop.yml` | `TargetRubyVersion: 2.7` | `3.2` (0 offenses, measured) |
| `eslint.config.mjs` panel and dev-page blocks | `ecmaVersion: 2020`; `AFTER_CHROMIUM_88_STATICS` and `_METHODS` refuse `Object.hasOwn`, `toSorted` and others | `ecmaVersion`: the newest ES year whose syntax Chromium 137 parses, read at implementation from MDN browser-compat-data and confirmed supported by ESLint 9.15. Delete both lists: every entry shipped at or below 137. `no-undef` still refuses any global the config does not declare. Header comment names SketchUp 2026 |
| `eslint.config.mjs` Node tools block | `ecmaVersion: 2020` | Unchanged: Node 22 tooling, not the floor |
| `tools/runtime/browser_check.py` | Chromium 88 snapshot 827102 from the predecessor's cache; `REQUIRED_MAJOR = 88` | A Chrome for Testing 137 build for macOS, URL read from its published version list at implementation; `REQUIRED_MAJOR = 137`; a new cache folder. `Makefile` comment at the `runtime-browser-check` target follows. Not part of `make ci`; run once on the PR |

### Comments and labels in tools and tests (not shipped)

`tools/examples/foundation/editor.js` (its capture listener on an ancestor is cited to Chromium 88's
target order; the ancestor placement stays, the reason becomes the unit field swallowing Enter), `tools/ui-preview/gallery/gallery.cjs` (`supported_text`
"SketchUp 2023 or later on macOS"; `support_report.rb` says "SketchUp 2026 on macOS", so match it), and
the "not HtmlDialog or Chromium 88 evidence" label in `tools/ui-preview/support/browser_evidence.cjs`,
its assertion in `browser_evidence_checks.cjs`, `visual_atlas.cjs`, `spaces_checks.cjs`,
`outline_map_checks.cjs`, `brand_theme_checks.cjs`, `mockup/mockup.js` and `tools/ui-preview/.index.md`
become "not HtmlDialog evidence". A local Chrome run is still not host evidence; the engine number was
never the point.

### Planning

| File | Proposed |
| --- | --- |
| `features/unscheduled/sketchup-2023-floor/` | Status `Superseded` by BV-55, a closing ledger row, `git mv` to `archive/sketchup-2023-floor/`, a row in `archive/README.md`. Its six premises were all measured on 26.1.188 or are below the floor. Its carried Climate item (preferences and the settings file across two installed versions) already has a home in SU27-02 |
| `STATUS.md` | Remove the 2023 floor row; add and later close this item's row |
| `features/unscheduled/README.md` | Remove the `sketchup-2023-floor` row |
| `features/unscheduled/windows-support/` | README "Out" line drops the 2023 floor; PRD Q3 answered: the floor is 2026 (BV-55) |
| `features/unscheduled/sketchup-2027-migration/` | README, PLAN and STATUS: SU27-01 narrowed per D1, links to the archived 2023 packet |
| `features/unscheduled/building-versions/` | BV-55's "its own task" gets this PR's link; HOST-CHECKS' link to `sketchup-2023-floor/STATUS.md` repointed to the archive |
| `features/unscheduled/brand-and-docs/PLAN.md` | Landing-page item 3, "Windows/SketchUp 2023 floor", becomes "Windows/SketchUp 2026 floor" |

### Left as written

Evidence files, `native-acceptance/results.jsonl` and `cases.json`, everything under `planning/archive/`,
dated ledger rows and past-tense ROADMAP sentences are records of what was true then. Comments that
record a measurement (`tests/support/sketchup/host.rb`, "measured on Ruby 2.7.2") stay. The `tools/spikes/phx_pyodide/`
README records the B1 spike on Chromium 88 and stays. `tests/feedback_test.rb` uses `"23.0.0"` as an
arbitrary host string and stays.

## What needs no change

- `docs/SECURITY.md` "Scope and supported builds" names PH-Composer builds (the latest release), not
  SketchUp versions.
- The user-facing scope already says 2026: `support_report.rb` (`SUPPORTED_MACOS_MAJOR = 26`, "SketchUp 2026
  on macOS"), the loader's description, `docs/HELP.md`, `help/index.html` and `README.md`.
- The three exact `Sketchup.version == "26.1.188"` gates are measured build behaviors, not floor checks.
  SU27-03 owns them.
- The loader has no version check. A guard that refuses to load below 2026 would be new behavior; Help &
  Diagnostics already reports an unsupported host. Not proposed.

## What the move permits, not done here

Each is a separate change after the floor lands, with its own review.

| Item | Today | Permitted by |
| --- | --- | --- |
| `runtime/index.html` CSP allows `'unsafe-eval'` for Pyodide's WebAssembly | `'wasm-unsafe-eval'` would allow WebAssembly compilation without `eval`; a security tightening, needs a host run of the export runtime | Chromium 137 |
| `html/base.css` custom-paints checkboxes "so SketchUp 2023 (Chromium 88, before accent-color)" renders the green | CSS `accent-color` | Chromium 137 |
| `agent_access/server.rb` compares token digests with a hand XOR loop ("Ruby 2.7 has no `fixed_length_secure_compare`") | `OpenSSL.fixed_length_secure_compare` | Ruby 3.2 |
| `classify_tool.rb` keeps the cursor hotspot near the origin for a SketchUp 2023.1 macOS defect | A hotspot at the tool's point, after a host check on 2026 | SketchUp 2026 |
| `tests/support/sketchup/main_thread.rb` uses `ruby2_keywords` for delegation | `...` forwarding | Ruby 3.2 |
| `Struct.new(keyword_init: true)` convention | `Data.define`, hash shorthand, endless methods, pattern matching | Ruby 3.2 (a CODING_STANDARDS decision) |
| `hasOwnProperty` guards and ES2020-only style in panel code | `Object.hasOwn`, `Array#at`, `structuredClone`, `:has()`, container queries, CSS nesting | Chromium 137 |

`Array.prototype.forEach.call` stays: CODING_STANDARDS keeps it because the panel's own collections are
not all real `NodeList`s, not because of the floor.

Shipped files (`base.css`, `runtime/index.html`, `server.rb`, `classify_tool.rb`) are not touched by the
floor PR, so it needs no `make runtime-manifest` and the RBZ does not change.

## As implemented

- `ecmaVersion: 2025`. MDN browser-compat-data gives Chrome 125 for ES2025's two script-level syntax
  additions (regular-expression modifiers, duplicate named capture groups) and 112 for ES2024's `v` flag;
  ESLint 9.15 parses `/(?i:a)b/` at 2025 and refuses it at 2024.
- `browser_check.py` pins Chrome for Testing 137.0.7151.119 for `mac-arm64`, the nearest build to the
  host's 137.0.7151.121 in the published list, cached at `~/.cache/ph-composer/chrome-137`, unpacked with
  `unzip` so the app bundle keeps its symlinks. The check key `chromium_88` is now `floor_engine`.
- Chrome 111 and later refuse a DevTools websocket from an unnamed origin, so `browser_check.py` and the
  spike pass `--remote-allow-origins` for the one debug port. `uv run tools/runtime/browser_check.py
  --translation` on Chrome for Testing 137.0.7151.119, 2026-12-11: PASS, all twelve checks true
  (`floor_engine`, isolation, single-flight boot, both ceilings, export translation, METr export, HVAC
  seam), no console errors.
- The `tools/spikes/phx_pyodide/` README keeps its Chromium 88 record; its rerun instruction now names the
  browser `browser_check.py` pins, since the spike reuses it.

## Delivery

One PR through `pr-loop` (no `--merge`), DCO sign-off, gated with `make ci` on Ruby 3.2.2, plus one
`make runtime-browser-check` run on Chromium 137 under D2. After merge: the gate-traps note that Ruby
inside Python tests must parse on 2.7 is corrected to 3.2.
