# Building versions

DATE: 2026-12-12
STATUS: In progress. PRD, plan and mockup follow BV-01 to BV-58; BV-S0 (BV-56), BV-S1 (#749, BV-55 floor moved to SketchUp 2026), and BV-S2 (#753–#756) are done; BV-24 (BV-57) and BV-37 (BV-58) are settled; awaiting Ed's go for BV-S3.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

Several versions of the building in one SketchUp file: an existing building and its retrofit, design
options, or the phases of a project. Each version is a full copy of the building. One is active at a
time, and the panel, the checks and the export read only that one.

## Read order

1. [PRD.md](PRD.md): who it is for, what a version is, what each feature must do, the screens.
2. [The mockup](mockups/README.md): the screens, clickable.
3. [DECISIONS.md](DECISIONS.md): what Ed has decided.
4. [PLAN.md](PLAN.md): where records live, what is read, Duplicate, and the stages.
5. [MEASUREMENT.md](MEASUREMENT.md): file size and speed.
6. [RESEARCH.md](RESEARCH.md): what the code does today that this feature must account for.
7. [SPIKES.md](SPIKES.md): the SketchUp checks the storage decision rested on, and their [results](evidence/host-spikes.md).
8. [HOST-CHECKS.md](HOST-CHECKS.md): BV-S1's scope, the SketchUp checks still open.
9. [STATUS.md](STATUS.md): where the packet stands.

## Related

- [Zones outside a Building Segment as shading](../zone-shading.md): an inactive version must never
  become shading, whatever that packet settles for a Zone in no Segment.
