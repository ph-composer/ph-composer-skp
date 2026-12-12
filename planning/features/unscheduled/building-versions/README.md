# Building versions

DATE: 2026-12-11
STATUS: Requested. PRD, plan and mockup follow BV-01 to BV-54 (2026-12-11); BV-Q16 is answered as BV-55, the floor moves to SketchUp 2026; BV-Q17 is answered as BV-56, the limits are set and BV-S0 is done; Ed's click-through of the mockup is complete; BV-S1 is done and returns BV-24 and BV-37 to Ed; no implementation authorized.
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
