# Window comfort and condensation checks

DATE: 2026-12-16
STATUS: Building. WC-01 and WC-02 merged 2026-12-24; WC-03 is next. Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#796](https://github.com/ph-composer/ph-composer-skp/issues/796)

PH-Composer checks every lite of every placed Window against Phius's comfort and condensation criteria. It shows
the U-value allowed at that lite's height, a pass or fail, a table that exports to CSV and two Colour-by modes. The
Phius tool remains the document that is submitted.

## Read order

1. [PRD.md](PRD.md): the job, what is published and what is typed, the rules, the screen.
2. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
3. [PLAN.md](PLAN.md): evidence, records, reads, stages, tests and SketchUp rows.

## Stages

| Stage | Scope | Needs SketchUp to merge | State |
| --- | --- | --- | --- |
| WC-01 | Reads: lites, Space floors and Zone floors; a temperature factor on the Frame | No | Merged ([#976](https://github.com/ph-composer/ph-composer-skp/pull/976)) |
| WC-02 | The criteria, the height rule, settings, exemptions, queries and the private comparison test | No | Merged ([#984](https://github.com/ph-composer/ph-composer-skp/pull/984)) |
| WC-03 | Two Colour-by modes | Yes: WC01 | Not started |
| WC-04 | The Phius checks tab, the CSV export and the user guide | Yes: WC02 to WC04 | Not started |

## Related

- [Window performance overlays](../../phase-08-post-mvp/window-performance-overlays/README.md), a post-MVP draft that
  colours Windows by solar radiation. This packet sits beside it: neither replaces or needs the other. Both register
  modes with the same Colour-by service (WC-D1).
- [#786](https://github.com/ph-composer/ph-composer-skp/issues/786), [opaque wall elements](../../../archive/opaque-wall-elements/README.md).
  Its doors are not checked here. A follow-up adds them once both have landed.
