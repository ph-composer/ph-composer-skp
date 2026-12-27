# Brand and public documentation: status

DATE: 2026-12-07
STATUS: In progress (Track 1 authorized; Track 2 complete; Track 3 deferred)
AUTHOR: Ed May, BLDGTYP
ISSUE: [#613](https://github.com/ph-composer/ph-composer-skp/issues/613) for Tracks 1 and 2, closed; [#1014](https://github.com/ph-composer/ph-composer-skp/issues/1014) for Track 3

## Current state

- Brand direction chosen on 2026-11-25 (`BR-D1` to `BR-D12`); plan restructured into three tracks
  and all Track 1 & Track 2 open gates resolved on 2026-11-28 (`BR-D13` to `BR-D19`) in
  [DECISIONS.md](DECISIONS.md).
- Track 1 authorized on 2026-11-28 under [#613](https://github.com/ph-composer/ph-composer-skp/issues/613):
  - `BR-01` pushed to [`ph-composer/brand`](https://github.com/ph-composer/brand) at `f8744ea`:
    `lift_mark.py` (with `--product` / `--product-color` CLI args), `export_kit.py`, SVGs,
    16-512 px PNGs (plain at 16/24 px), SketchUp SVG/PDF toolbar icons, lockups, web favicons,
    1200x630 social preview, `tokens/brand.css`, `BRAND_USAGE.md`, and static proof sheet `index.html`.
  - `BR-02` merged to `main` via [PR #615](https://github.com/ph-composer/ph-composer-skp/pull/615)
    (`a4e46878`; 2 Codex review cycles + post-cap fix `e83b7aaa` logged for pre-archive review):
    vendored compiled SketchUp icons (`lift-sketchup-plain.pdf`, `lift-sketchup-plain.svg`,
    `extension-icon-256.png`) from `ph-composer/brand@f8744ea`, added reusable `toolbar_item`
    contribution point in `Registry`/`Commands`, wired the `PH-Composer` toolbar (`Open PH-Composer`
    with platform vector icons and `TB_NEVER_SHOWN` persistence), placed the plain Lift mark in the
    panel no-model state and Support dialog, and added `tests/toolbar_commands_test.rb`.
  - `BR-03` merged to `main` via [PR #614](https://github.com/ph-composer/ph-composer-skp/pull/614)
    (`605ef7d4`; 2 Codex review cycles + post-cap contrast fix `4ac24967` logged for pre-archive
    review): retired teal literals and `--green`/`--green-dark`, applied SketchUp greys (`#f3f3f7`,
    `#e0e1e9`, `#c9cdd2`, `#4a4d57`, `#6a6e79`), espresso (`#33261d`) chrome, Chromium 88
    custom-painted green (`#7d9415`) checkboxes, retained red errors and amber warnings (`BR-D17`),
    added `tests/brand_tokens_test.js` and `tools/ui-preview/brand_theme_checks.cjs`.
  - **Track 1 macOS host sitting (2026-11-29)** passed on SketchUp `26.1.188` (`main@a4e46878`,
    RBZ `0e17e9d91ad06fcb20760648f81b75f5c2451b68e964ef4f57feeb3e8a65f912`): toolbar creation,
    macOS PDF icon, hide/show persistence across restarts, live `HtmlDialog` tokens/checkboxes/tabs,
    no-model and Support Lift SVG marks, and zero-warning normal-build restoration verified
    ([evidence](../../../native-acceptance/evidence/brand-track1-2026-11-29.md)).
- **Open Floorplan mark rollout (2026-12-07, `BR-D20`)**: replaced the Lift mark across
  `ph-composer/brand` (`42cc54c`, `floorplan_mark.py` + `mark*` kit), `ph-composer-skp`
  (`assets/extension-icon-256.png`, `src/ph_composer/icons/mark.{pdf,svg}`,
  `src/ph_composer/html/brand/mark.svg`), and `ph-composer.github.io`, while retaining the alpha
  crane imagery (`crane.svg`, `crane-construction.webp`). Closed `BR-O2` with `mark-mono`.
- Track 2 authorized and completed on 2026-11-30:
  - `BR-05`: Created [`ph-composer/ph-composer.github.io`](https://github.com/ph-composer/ph-composer.github.io)
    (`a3a5d48`), built standalone Astro 5 + `pnpm` landing site with self-hosted Figtree and DM Mono,
    vendored `ph-composer/brand` assets, verified zero external asset requests, `1280px` and `375px`
    Playwright layout, 14 outbound HTTP `200` links, independent 27-claim fact check, and live
    GitHub Pages Actions deploy.
  - `BR-06`: Purchased `ph-composer.com` at DreamHost (DNS Only, expires `2027-12-01`), configured
    4x apex `A` records (`185.199.108-111.153`), `www` and `docs` `CNAME` records to
    `ph-composer.github.io`, pushed `public/CNAME` and `https://ph-composer.com` site config
    (`5dfc4f8`), approved Let's Encrypt certificate for `ph-composer.com` and `www.ph-composer.com`,
    enabled Enforce HTTPS, and verified `https://ph-composer.com/` (`200`) and `https://www.ph-composer.com/`
    (`301` to apex).
  - `BR-07`: Added independent outbound PH-Composer cards linking to `https://ph-composer.com` on
    `PH-Tools/PH-Tools.github.io` (`d7e0ef5`, `passivehousetools.com`) and `PH-Tools/ph-docs`
    (`bcf0f39`, `docs.passivehousetools.com`).

## Next step

Ed's visual check of the brand proof sheet (`design-system/brand-proof.html` in `ph-composer/ph-composer-design-system`,
`BR-01`) and review of the `BR-04` sync ([ph-composer-design-system#1](https://github.com/ph-composer/ph-composer-design-system/pull/1)), plus pre-archive review of post-cap fixes `4ac24967` and `e83b7aaa`.

## Stages

| Track | Stage | Title | State | Depends on |
| --- | --- | --- | --- | --- |
| 1 · App re-skin | `BR-01` | Asset kit (`ph-composer/brand`) | Updated to Open Floorplan (`ph-composer/brand@42cc54c`, `BR-D20`) | None |
| 1 · App re-skin | `BR-02` | SketchUp toolbar, extension icons and in-app marks | Merged to main ([PR #615](https://github.com/ph-composer/ph-composer-skp/pull/615), `a4e46878`; macOS host sitting passed 2026-11-29) | `BR-01` |
| 1 · App re-skin | `BR-03` | Panel re-skin and component token update | Merged to main ([PR #614](https://github.com/ph-composer/ph-composer-skp/pull/614), `605ef7d4`; macOS host sitting passed 2026-11-29) | None |
| 1 · App re-skin | `BR-04` | Design System sync | Complete, merged 2026-12-07: [ph-composer-design-system#1](https://github.com/ph-composer/ph-composer-design-system/pull/1) syncs to `main@f5b59d7b` after `BR-03` (all eight bundled stylesheets and 46 `base.css` tokens match) and folds the brand kit into the design system (`BR-D21`) | `BR-01`, `BR-03` merged |
| 2 · Landing site | `BR-05` | Standalone landing page (`ph-composer/ph-composer.github.io`) | Complete (`ph-composer/ph-composer.github.io@a3a5d48`, live via GitHub Actions) | `BR-01` |
| 2 · Landing site | `BR-06` | Custom domain purchase, DNS and HTTPS cutover | Complete (`ph-composer.com`, DreamHost DNS Only, `5dfc4f8`, HTTPS enforced) | `BR-05` |
| 2 · Landing site | `BR-07` | Links from PH-Tools | Complete (`PH-Tools.github.io@d7e0ef5`, `ph-docs@bcf0f39`) | `BR-06` live |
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
