# Excluded SketchUp tags

DATE: 2026-12-24
STATUS: Mockup and brief approved 2026-12-24. No panel or Ruby code yet
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#949](https://github.com/ph-composer/ph-composer-skp/issues/949)

The user names the SketchUp tags or tag folders that hold CAD, and PH-Composer does not read the Groups and
components on them. A Model with large drawings then opens, edits, makes Zones and exports about as fast as one
without. The choice is saved in the Model.

## Read order

1. [The mockup](mockups/README.md): the screens, clickable.
2. [PRD.md](PRD.md): what it does, the exact words and the states.
3. [DECISIONS.md](DECISIONS.md): what is decided and why.

## Stages

The [plan comment](https://github.com/ph-composer/ph-composer-skp/issues/949#issuecomment-8038358977) on the issue
owns the stages and their state. This packet is CT-2, approved 2026-12-24. CT-3 (the rule, the stored setting and the
reads) and CT-4 (the panel) build from it.

## Related

- [CAD underlays](../../../archive/cad-underlays/README.md): marking one drawing, placing it and checking it
  against the grid. This feature revises two of its [decisions](../../../archive/cad-underlays/DECISIONS.md):
  CU-D9, which rejected tags because a tag can be renamed, and CU-D17, which kept Setup for this computer only.
