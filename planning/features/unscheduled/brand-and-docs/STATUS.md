# Brand and public documentation: status

DATE: 2026-11-28
STATUS: In progress (Track 1 authorized; Track 2 scoped; Track 3 deferred)
AUTHOR: Ed May, BLDGTYP
ISSUE: [#613](https://github.com/ph-composer/ph-composer-skp/issues/613)

## Current state

- Brand direction chosen on 2026-11-25 (`BR-D1` to `BR-D12`); plan restructured into three tracks
  and all Track 1 & Track 2 open gates resolved on 2026-11-28 (`BR-D13` to `BR-D19`) in
  [DECISIONS.md](DECISIONS.md).
- Track 1 authorized on 2026-11-28 under [#613](https://github.com/ph-composer/ph-composer-skp/issues/613):
  - `BR-01` pushed to [`ph-composer/brand`](https://github.com/ph-composer/brand) at `f8744ea`:
    `lift_mark.py` (with `--product` / `--product-color` CLI args), `export_kit.py`, SVGs,
    16-512 px PNGs (plain at 16/24 px), SketchUp SVG/PDF toolbar icons, lockups, web favicons,
    1200x630 social preview, `tokens/brand.css`, `BRAND_USAGE.md`, and static proof sheet `index.html`.
  - `BR-02` implemented on branch `feature/brand-br-02-toolbar-and-marks`: vendored compiled
    SketchUp icons (`lift-sketchup-plain.pdf`, `lift-sketchup-plain.svg`, `extension-icon-256.png`)
    from `ph-composer/brand@f8744ea`, added reusable `toolbar_item` contribution point in
    `Registry`/`Commands`, wired the `PH-Composer` toolbar (`Open PH-Composer` with platform
    vector icons and `TB_NEVER_SHOWN` persistence), placed the plain Lift mark in the panel
    no-model state and Support dialog, and added `tests/toolbar_commands_test.rb`. Native SketchUp
    host check owed for the Track 1 sitting.
  - `BR-03` implemented on PR [#614](https://github.com/ph-composer/ph-composer-skp/pull/614)
    (auto-merge armed on green CI after 2 Codex review cycles; post-cap contrast fix `4ac24967`
    logged for pre-archive review): retired teal literals and `--green`/`--green-dark`, applied
    SketchUp greys (`#f3f3f7`, `#e0e1e9`, `#c9cdd2`, `#4a4d57`, `#6a6e79`), espresso (`#33261d`)
    chrome, Chromium 88 custom-painted green (`#7d9415`) checkboxes, retained red errors and amber
    warnings (`BR-D17`), added `tests/brand_tokens_test.js` and `tools/ui-preview/brand_theme_checks.cjs`.
    Native SketchUp host check owed for the Track 1 host sitting.

## Next step

Merge `BR-02`, sync the private Claude.ai Design System artifact (`BR-04`, requires Ed's Claude
Design access), and run the Track 1 native SketchUp host sitting on the merged `main` head.

## Stages

| Track | Stage | Title | State | Depends on |
| --- | --- | --- | --- | --- |
| 1 · App re-skin | `BR-01` | Asset kit (`ph-composer/brand`) | In review (`ph-composer/brand@f8744ea`; awaits Ed visual proof-sheet check on `index.html`) | None |
| 1 · App re-skin | `BR-02` | SketchUp toolbar, extension icons and in-app marks | Implemented on branch (`feature/brand-br-02-toolbar-and-marks`; native host check owed) | `BR-01` |
| 1 · App re-skin | `BR-03` | Panel re-skin and component token update | In review ([PR #614](https://github.com/ph-composer/ph-composer-skp/pull/614), auto-merge armed; native host check owed) | None |
| 1 · App re-skin | `BR-04` | Design System sync | Blocked on external Claude Design artifact access (local skill/patterns synced in `BR-03`) | `BR-01`, `BR-03` merged |
| 2 · Landing site | `BR-05` | Standalone landing page (`ph-composer/ph-composer.github.io`) | Scoped | `BR-01` |
| 2 · Landing site | `BR-06` | Custom domain purchase, DNS and HTTPS cutover | Scoped | `BR-05` |
| 2 · Landing site | `BR-07` | Links from PH-Tools | Scoped | `BR-06` live |
| 3 · Docs & tutorials | `BR-08` | Dedicated documentation planning pass (`docs.<domain>`, API autodoc, Diátaxis suite, video) | Requested | Separate planning session (`BR-O7`, `BR-O11`) |

## Verification so far

- `ph-composer/brand@f8744ea`: `generator/lift_mark.py` and `generator/export_kit.py` pass
  `ruff check` and `ruff format --check`; deterministic SVG regeneration verified via `diff -ru`.
- `BR-03` (`feature/brand-br-03-panel-reskin`): `tests/brand_tokens_test.js` guards all 20 shipped
  stylesheets under `src/ph_composer/html/` against retired teal/cool-slate literals and verifies
  WCAG AA contrast; all Playwright `make ui-checks` suites pass.
- Checked `PH-Tools/PH-Tools.github.io` (`passivehousetools.com`) to align Track 2's Astro 5 +
  GitHub Pages + separate `docs.` hub architecture (`BR-D18`).
- Native SketchUp host verification for `BR-03` is owed for the Track 1 host sitting.

## Blockers

None for Track 1 or Track 2. Track 3 waits on its dedicated planning session (`BR-O7`, `BR-O11`).
