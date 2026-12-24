# Deciduous shading: the marker and the export choice

DATE: 2026-12-16
STATUS: Scoped. First half of the issue only. Two stages; none started. On hold: Ed decided on 2026-12-24 to wait for Phius and then design both halves together. Every choice is below for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#797](https://github.com/ph-composer/ph-composer-skp/issues/797)

A shading Group, component or Face is either permanent or deciduous. Deciduous shading is in an export or left out of it,
by one choice on the Export tab. The seasonal method is not here: which METr input carries it needs an answer from Phius.

## What it does

- **Right-click.** **Set as Shading** stays, and marks as permanent. **Set as Deciduous Shading** marks a new selection or
  changes a permanent mark. **Set as Permanent Shading** shows only where a deciduous mark is selected. Each is one Undo step.
- **Colour by > Shading.** A deciduous component has its own legend row, "Trees (deciduous)".
- **Export tab.** A checkbox above the export buttons, shown only when the Model has deciduous shading: **Include deciduous
  shading**, with "12 Faces, 84.20 m². Exported as shade all year." It is on by default, as today.
- **Report.** When included, the Shading section says "Deciduous shading included all year: 12 Faces, 84.20 m²." When left out,
  a finding on the Export tab and in the report says "Deciduous shading left out of this export: 12 Faces, 84.20 m²."

## Decisions

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| DS-D1 | One optional value on the shading mark, `"foliage": "deciduous"`. Absent means permanent | A tag name; a new record | Every mark saved so far reads as permanent with no migration, and a hidden or renamed tag changes nothing |
| DS-D2 | The nearest mark decides: a Face's own, else its closest marked Group's | The outermost | It is how a Face finds that it is shading at all |
| DS-D3 | The choice is a setting in the Model, changed from the Export tab, with its own Undo step | An option on each export call | The checks, the report, the METr file and an agent then all read one value from the Model. An option would have to pass through every export call and message |
| DS-D4 | On by default | Off; asking each time | #797 says Phius allows deciduous trees as permanent shade, and today's exports do that |
| DS-D5 | Leaving it out gives a finding on every export | Only the checkbox | The choice is saved, so a later export must say it is still in force |
| DS-D6 | Faces are left out one by one, not by component name | By name | A name can cover a permanent Group and a deciduous one |
| DS-D7 | Shading registers the checkbox; the Export tab takes any feature's | Naming Shading in the Export tab | The Export tab names no feature |

## Build

**Records.** `foliage` on the mark, schema 1. A mark that cannot be read counts as permanent shading, as now. Writing it keeps
`user_data` and `extension_data`. Setting: dictionary `ph_composer.shading_settings`, `{ "include_deciduous": true }`, through
`ModelSettings`. Export reads it from the snapshot's Model dictionaries, never the live Model.

**Agent operations.**

| Name | Change |
| --- | --- |
| `ph_composer.shading.assign` | Optional `foliage`, `permanent` or `deciduous`. Given, it also changes an existing mark; omitted, an existing mark is `unchanged` as now. Asked to change a mark that cannot be read, it leaves it out as `record.unreadable` |
| `ph_composer.shading.selection`, `.list` | `foliage` on each marked row; `deciduous_face_count` and `deciduous_area_m2` on each component |
| `ph_composer.shading.settings.get`, `.update` | New. An agent sets this before `start_export`, whose params do not change |
| `ph_composer.shading.export_preflight` | New note `shading.deciduous_left_out`, not blocking, with the count and area |

| Stage | Scope | Needs SketchUp to merge | State |
| --- | --- | --- | --- |
| DS-01 | Mark, operations, setting, export, report, legend and agent guide | No | Not started |
| DS-02 | Right-click items, the Export tab's checkbox and `docs/SHADING.md` | Yes: DS01, DS02 | Not started; needs DS-01 |

**DS-01.** Edit `features/shading/`: `mark/schema.rb`, `mark/steps.rb`, `eligibility.rb`, `reads.rb`, `targets.rb`, `inventory.rb`,
`colour_modes.rb`, `preflight.rb`, `export.rb`; and `shade_sections.py`, whose records gain `foliage` (section version 2) so the
report can count them. Print the report line even when the export has no other Shade. Tests: an old mark; a deciduous Group inside
a permanent one, and the reverse; one name over both kinds; a Face inside a Zone; a component placed twice; left out, the HBJSON
equals one made with those Groups unmarked and outside every Zone; a Face inside a Zone that is left out does not return to the
envelope; Undo; a damaged mark.

**DS-02.** The Export tab gets `registerChoice({ id, order, shown, render })`, documented in `context/EXTENSIBILITY.md`. The checkbox is
disabled while an export runs, and the checks run again after a change. Tests: shown and hidden, on and off, a refused change.

## SketchUp rows

| Id | Stage | Check | Needs |
| --- | --- | --- | --- |
| DS01 | DS-02 | Right-click a new, a permanent and a deciduous Group: the right items, one Undo each; save and reopen | SketchUp, viewport |
| DS02 | DS-02 | Export with and without; the report and the Shade count differ by those Faces; import both METr files | SketchUp, panel, METr |

## Out of scope

The seasonal method, transmittance by month, and any METr input for it. They wait for Phius. The marker is what they will read.
