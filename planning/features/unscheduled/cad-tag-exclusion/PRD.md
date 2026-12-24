# Excluded SketchUp tags: what it does

DATE: 2026-12-24
STATUS: Draft, from the CT-2 mockup. Waiting for the maintainer's review
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#949](https://github.com/ph-composer/ph-composer-skp/issues/949)

Decision ids are in [DECISIONS.md](DECISIONS.md). Scene names in `code` are PNGs in [mockups/](mockups/README.md).

## Setup

Setup has two bands: **This Model** ("Saved in *file name*") above **This computer** ("The same for every Model"). Agent
Access and Climate move under the second, unchanged. **Excluded SketchUp tags** is the first entry under This Model.

| State | Words | Scene |
| --- | --- | --- |
| No tag chosen | No tags excluded. If your CAD drawings have their own SketchUp tags, exclude those tags to keep PH-Composer fast. **Choose tags…** | `none` |
| Folder chosen | 1 folder excluded. 24 Groups are not read. Row: **00_CAD**, Tag folder. Covers PLANS and SECTIONS, and any tag added later. **Remove** | `folder` |
| Tag chosen | Row: **SECTIONS**, Tag in 00_CAD. **Remove** | `deleted` |
| Chosen, then deleted | Row: **OLD_CAD**, Missing. Deleted in SketchUp. It excludes nothing now. **Remove** | `deleted` |
| Only deleted ones left | Nothing is excluded now. | Journey 2, Delete the folder |
| Holds a Zone or shading | 1 folder excluded. 22 Groups are not read, 2 still are. Then the warning below | `kept` |
| No Model open | The panel's page of today, which covers Setup too: No Model is active. Click a SketchUp document window to show it here. | `no-model` |

**Info icon.** PH-Composer does not read the Groups and components on an excluded tag. Everything inside a Zone is
always read, and so is a Group that holds PH-Composer data. Loose Edges on the tag are still read.

**Warning.** 2 Groups on excluded tags are still read and exported. They hold PH-Composer data. To clear a line, move
the Zone or shading off the tag. One line each, with **Locate**: "Zone Living is inside the Group First floor plan, on
PLANS." or "Shading Neighbor house is on SECTIONS." Export lists the same lines under Worth checking, ending "The tag
is excluded, but this is still exported.", with **Locate** and **Open Setup** (`kept-export`).

## Choosing tags

**Exclude SketchUp tags** is a dialog: "PH-Composer does not read the Groups on the tags you choose. Choose a folder to
cover every tag in it, now and later." It has a **Filter tags** field and the Model's tags in their folders, each with
its count of Groups and components. Ticking a folder ticks and locks the tags in it ("Covered by 00_CAD"). The button
says what it will do: **Exclude 1 folder**, **Exclude 2 tags**, or **Exclude nothing** when the last one is unticked.
Until something changes it is a disabled **Exclude tags** beside "Nothing changed yet." (`tree`, `tree-folder`).

## The suggestion

It sits on the Export tab between the readiness line and the export buttons, and never holds up an export (`suggest`).

> **PH-Composer may not need these SketchUp tags.** PLANS 612,480 Edges. SECTIONS 367,904 Edges. They hold no
> PH-Composer data. Exports, edits and Make Zone are faster without them, and the exported model is the same.

- **Exclude 2 tags** excludes the tags it names, and confirms: PLANS and SECTIONS excluded. Change this in Setup.
- **Choose tags…** opens the dialog with those tags ticked.
- **Don't suggest again** confirms: Not suggested again in this Model. You can still exclude tags in Setup.

If CT-1 alone meets the export limit, the last sentence becomes "Edits and Make Zone are faster without
them, and the exported model is the same."
CT-1's measurement also sets how many Edges a tag needs before it is named.
