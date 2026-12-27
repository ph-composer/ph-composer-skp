# Brand and public documentation

DATE: 2026-11-28
STATUS: In progress (Track 1 authorized; Track 2 complete; Track 3 deferred).
AUTHOR: Ed May, BLDGTYP
ISSUE: [#613](https://github.com/ph-composer/ph-composer-skp/issues/613) for Tracks 1 and 2, closed; [#1014](https://github.com/ph-composer/ph-composer-skp/issues/1014) for Track 3

A brand for PH-Composer as a suite, its application to PH-Composer for SketchUp, a standalone
public landing page (mirroring `PH-Tools/PH-Tools.github.io` on GitHub Pages), and (later) a full
documentation and tutorial suite on `docs.<domain>`. The PH-Tools sites link to PH-Composer, but
PH-Composer is not presented as part of PH-Tools.

## Three tracks

The work splits into three independent tracks so the app re-skin and basic landing page can move
forward without blocking on long-form documentation and tutorial authoring:

| Track | Scope | State |
| --- | --- | --- |
| **Track 1: Brand assets & app re-skin** (`BR-01` to `BR-04`) | `ph-composer/brand` asset kit, SketchUp toolbar contribution point & icons, panel token/component re-skin, Design System sync | Scoped; all gates resolved |
| **Track 2: Public landing page, domain & links** (`BR-05` to `BR-07`) | Standalone Astro 5 landing page (`ph-composer/ph-composer.github.io` on GitHub Pages), custom domain purchase & DNS cutover, outbound links from PH-Tools | Complete (`https://ph-composer.com`, 2026-11-30) |
| **Track 3: Docs, API reference & tutorials** (`BR-08`) | Separate docs hub on `docs.<domain>`, docs framework & API auto-doc pipeline, Diátaxis guides, tutorials, and video walkthrough | Requested; held for its own dedicated planning pass |

## Read order

1. [DECISIONS.md](DECISIONS.md): brand and operational decisions (`BR-D1` to `BR-D21`), ruled-out directions, and Track 3 open questions.
2. [PLAN.md](PLAN.md): detailed stages for Track 1 and Track 2, verification requirements, and the Track 3 planning brief.
3. [STATUS.md](STATUS.md): current state, stage table, and next step.
4. [mockups/](mockups/README.md): the canvas source, the mark generator (`lift_mark.py`), and the generated marks.

## Scope

In scope:

- **Track 1**: `ph-composer/brand` asset kit (suite green `#b8d430`, SketchUp orange `#f2691e`,
  crane splash, lockups, `BRAND_USAGE.md` with trademark note); SketchUp toolbar contribution point
  (`Open Panel`), extension icons, panel empty states and Support dialog marks; panel stylesheet
  re-skin (SketchUp greys, espresso chrome, green checkboxes, red errors/amber warnings retained)
  and Design System sync.
- **Track 2**: Standalone `ph-composer/ph-composer.github.io` Astro landing page on GitHub Pages,
  custom domain purchase & DNS/HTTPS cutover, and outbound links from `passivehousetools.com` and
  `docs.passivehousetools.com`.
- **Track 3 (deferred)**: Dedicated planning pass, docs hub on `docs.<domain>`, docs engine and
  API auto-doc tooling, full Diátaxis documentation suite, and video walkthrough.

Out of scope:

- Any change to what the SketchUp extension models or exports.
- Additional toolbar commands beyond `Open Panel` (`zones-entry-points` E1 `Make Zone` stays in
  its own packet, unblocked by Track 1's reusable toolbar contribution point).
- The PH-Tools sites themselves, apart from adding links to PH-Composer.
- Branding for sibling products that do not exist yet (the system leaves room for them and stops
  there).

## Why this packet sits here

The brand belongs to the suite, and this repository is one product in it. The packet lives here
because this is the only PH-Composer repository with a `planning/` tree. Master brand assets
live in [`ph-composer/ph-composer-design-system`](https://github.com/ph-composer/ph-composer-design-system) under `design-system/` (`brand.md`, `assets/`, one `tokens.json`; `BR-D21`, which superseded `BR-D16`), and the landing site will live in
`ph-composer/ph-composer.github.io` in `BR-05` (`BR-D18`).
