# Brand and public documentation: status

DATE: 2026-11-28
STATUS: Scoped (Tracks 1 and 2 — ready for authorization); Requested / deferred (Track 3)
AUTHOR: Ed May, BLDGTYP
ISSUE: none (local planning draft; open one when Ed authorizes the first stage)

## Current state

- Brand direction chosen on 2026-11-25 (`BR-D1` to `BR-D12`); plan restructured into three tracks
  and all Track 1 & Track 2 open gates resolved on 2026-11-28 (`BR-D13` to `BR-D19`) in
  [DECISIONS.md](DECISIONS.md):
  - **Track 1** (`BR-01` to `BR-04`): `ph-composer/brand` asset kit and SketchUp app re-skin.
    Phase 7 is archived (`BR-O8` resolved), so panel stylesheets are clear.
  - **Track 2** (`BR-05` to `BR-07`): `ph-composer/ph-composer.github.io` Astro landing page on
    GitHub Pages, dedicated custom-domain purchase & DNS cutover (`BR-06`), and links from
    PH-Tools (`BR-07`).
  - **Track 3** (`BR-08`): Docs hub on `docs.<domain>`, docs framework & API auto-doc pipeline,
    Diátaxis suite, and video tutorial — held for its own dedicated planning session.
- The mark generator and canvas source are saved under [mockups/](mockups/README.md).
- Nothing is implemented. No shipped file has changed.

## Next step

Ed authorizes `BR-01` (asset kit in `ph-composer/brand`) and/or `BR-03` (panel re-skin, which has
no dependency on `BR-01`) and opens the tracking GitHub issue at intake.

## Stages

| Track | Stage | Title | State | Depends on |
| --- | --- | --- | --- | --- |
| 1 · App re-skin | `BR-01` | Asset kit (`ph-composer/brand`) | Scoped | Ready for authorization |
| 1 · App re-skin | `BR-02` | SketchUp toolbar, extension icons and in-app marks | Scoped | `BR-01` |
| 1 · App re-skin | `BR-03` | Panel re-skin and component token update | Scoped | Ready for authorization |
| 1 · App re-skin | `BR-04` | Design System sync | Scoped | `BR-01`, `BR-03` merged |
| 2 · Landing site | `BR-05` | Standalone landing page (`ph-composer/ph-composer.github.io`) | Scoped | `BR-01` |
| 2 · Landing site | `BR-06` | Custom domain purchase, DNS and HTTPS cutover | Scoped | `BR-05` |
| 2 · Landing site | `BR-07` | Links from PH-Tools | Scoped | `BR-06` live |
| 3 · Docs & tutorials | `BR-08` | Dedicated documentation planning pass (`docs.<domain>`, API autodoc, Diátaxis suite, video) | Requested | Separate planning session (`BR-O7`, `BR-O11`) |

## Verification so far

- `lift_mark.py` passes `ruff check` and `ruff format --check`, and its output was rendered and
  compared by eye with the boards.
- Confirmed all shipped teal literals (`#075360`, `#064550`, `#e3eff1`) and `--green` usages in
  `src/ph_composer/html/` are centralized in `base.css` (audited 2026-11-28).
- Checked `PH-Tools/PH-Tools.github.io` (`passivehousetools.com`) to align Track 2's Astro 5 +
  GitHub Pages + separate `docs.` hub architecture (`BR-D18`).
- The in-app boards are mock-ups. No colour or icon has been tried in SketchUp.

## Blockers

None for Track 1 or Track 2. Track 3 waits on its dedicated planning session (`BR-O7`, `BR-O11`).
