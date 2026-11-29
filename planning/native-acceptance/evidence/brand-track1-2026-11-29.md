# Brand Track 1 Native SketchUp Host Sitting (2026-11-29)

DATE: 2026-11-29
STATUS: Observed on macOS SketchUp 26.1.188 (`main@a4e46878`)
AUTHOR: Ed May, BLDGTYP
ISSUE: [#613](https://github.com/ph-composer/ph-composer-skp/issues/613)

## Host and build identity

- **SketchUp**: `26.1.188` (macOS, Ruby `3.2.2`)
- **Commit**: `a4e46878330ef2013ae5ccd344b3b73e40b1d7c3` (`main`, after [PR #614](https://github.com/ph-composer/ph-composer-skp/pull/614) `BR-03` and [PR #615](https://github.com/ph-composer/ph-composer-skp/pull/615) `BR-02`)
- **Build**: `0.1.0-dev`, build `ae02cb33b9f1`, manifest `dd7aad119a07`
- **Installed RBZ SHA-256**: `0e17e9d91ad06fcb20760648f81b75f5c2451b68e964ef4f57feeb3e8a65f912` (`881` entries, `0` mismatches, `0` extras against `~/Library/Application Support/SketchUp 2026/SketchUp/Plugins`)
- **Fixture**: fresh copy of synthetic `_private/host/p1d-acceptance.skp` (`SHA-256: f50d5d65924ff70427f036fbb36e2bc722546b3794f4d00954c807d5927cfcbc`)
- **Control route**: `bridge` (`tools/hostkit/host_bridge.py`) + tools-only DOM readback probe (`_private/host/brand-track1-2026-11-29/probe_panel.rb`, raw JSON in `_private/host/brand-track1-2026-11-29/dom_probe.json`), followed by fresh-process normal-build restoration.

## Observed results

| Stage | Check | Result | Observed evidence |
| --- | --- | --- | --- |
| `BR-02` | `PH-Composer` toolbar created on startup | Pass | `toolbar_name: "PH-Composer"`, `visible: true`, `last_state: 1` (`TB_VISIBLE`), `item_count: 1`, zero Ruby Console errors on load. |
| `BR-02` | macOS PDF vector icon wired and present | Pass | `Commands.open_panel.small_icon` and `large_icon` both point to `.../Plugins/ph_composer/icons/lift-sketchup-plain.pdf` (`icon_exists: true`, `1662` bytes). |
| `BR-02` | Toolbar hide persistence across restart | Pass | `toolbar.hide` -> `visible: false`, `last_state: 0`; after clean quit + fresh launch, `visible: false`, `last_state: 0`. |
| `BR-02` | Toolbar show persistence across restart | Pass | `toolbar.show` -> `visible: true`, `last_state: 1`; after clean quit + fresh launch, `visible: true`, `last_state: 1`. |
| `BR-02` | Panel no-model Lift mark in `HtmlDialog` | Pass | `.phc-no-model::before` resolves to `file:///.../Plugins/ph_composer/html/brand/lift-sketchup-plain.svg`; image loaded under real `HtmlDialog` CSP (`24x24`). |
| `BR-02` | Support dialog Lift mark in `HtmlDialog` | Pass | `.support-brand` present; `::before` resolves to `.../html/brand/lift-sketchup-plain.svg`; image loaded under Support dialog CSP (`24x24`). |
| `BR-03` | Live `HtmlDialog` `:root` tokens | Pass | All 15 tokens verified in SketchUp Chromium `HtmlDialog`: `--interaction-highlight: #33261d`, `--interaction-highlight-hover: #241a13`, `--chosen-accent: #7d9415`, `--chosen-accent-dark: #6b8010`, `--surface-alt: #f3f3f7`, `--line: #e0e1e9`, `--line-strong: #c9cdd2`, `--muted-strong: #4a4d57`, `--muted: #6a6e79`, `--ink: #2a211b`, `--red: #a43a2d`, `--amber: #a45d05`, `--warning-surface: #fff0c2`, `--error-surface: #fff0ed`, `--font-sans` system stack. |
| `BR-03` | Live checked row & custom checkbox | Pass | Zones table checked row background `rgb(243, 243, 247)` (`#f3f3f7`); checkbox `appearance: "none"`, `backgroundColor: "rgb(125, 148, 21)"` (`#7d9415`), SVG checkmark data-URI present. |
| `BR-03` | All 9 panel tabs + Support dialog | Pass | Walked `Climate`, `Zones`, `Programs`, `Assemblies`, `Window Types`, `Thermal Bridges`, `Mechanical`, `Library`, `Export`: all activated with espresso fill `rgb(51, 38, 29)` and `overflow_x: false`. Support dialog primary button `rgb(51, 38, 29)`, `--surface-alt: #f3f3f7`. |
| Restoration | Fresh process, normal installed build | Pass | After quitting and relaunching cleanly with no probe loaded: `toolbar_visible: true`, `panel_ready: true`, `support_ready: true`, `model_modified: false`, `diagnostics --severity warning` returned `matched: 0` (`events: []`). |

## Residual limits

- This sitting verified toolbar API state, persistence across restarts, and live `HtmlDialog` rendered CSS/SVG under SketchUp `26.1.188` on macOS via bridge + DOM readback.
- Physical mouse click on the native SketchUp toolbar button and Ed's by-eye visual inspection of the toolbar icon pixel rendering and `ph-composer/brand/index.html` proof sheet remain human visual checks.
- Windows SVG toolbar icon rendering and SketchUp 2023 (Chromium 88) host verification remain separate platform gates.
