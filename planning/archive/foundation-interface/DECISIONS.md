# Foundation interface: decisions

DATE: 2026-12-19
STATUS: Complete and archived; PHX 1.61.29 vendored after FI05 Run 1 ([evidence](../../native-acceptance/evidence/foundation-interface-2026-12-19.md)).
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#782](https://github.com/ph-composer/ph-composer-skp/issues/782)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| FI-D1 | The interfaces belong to the Building Segment | The Zone | Phius allows three per case, and PHX makes one case per Segment. On a Zone, a 20-Zone basement would need one entry repeated 20 times. honeybee-ph keeps them on a Room; PHX collects them from every Room of the Segment, so the export puts them on one Room |
| FI-D2 | A new feature, `ph_composer.foundation_interface`, with its own extension on the Segment record | Adding them to Certification or Zones | The settings dialog already takes a section from any feature. Zones stays free of energy-model values |
| FI-D3 | A blank value follows the Model at every export; a typed value stays as typed | Filling the numbers in once | The Model changes after the interface is added. The heat pump share (#769) already works this way |
| FI-D4 | Three types: Heated basement, Slab on grade, Suspended floor | Also the unheated basement | Phius says never to use it (1.4.4.4) |
| FI-D5 | Which floors an interface covers is worked out from Ground Walls, over floors that join at one level. Nothing is stored about Faces or Zones | A list of Zones on each interface | No file format carries it, and a stored list goes stale when a Zone is copied, split or added |
| FI-D6 | The Model is taken as drawn to the outside of the envelope. Heated basement area and perimeter move in by the wall thickness | Exporting the outside numbers; asking the user which they drew | Phius asks for the inside there (1.4.4.4). The screen states the thickness it used, so a wrong assumption is visible |
| FI-D7 | Mean depth is Ground Wall area divided by exposed perimeter | Ground elevation less slab elevation; the Zone's Ground depth | It gives the average Phius wants for a walk-out, because an open side adds perimeter and no Ground Wall. #792 will cut walls into Ground and Outdoors pieces, so the same sum gets better with no new contract, and a wall on an areaway stays Outdoors and counts as zero. Ground depth is a hint for the Classify tool and is 0 on most Zones |
| FI-D8 | U-values export as numbers, never as "detect automatically" | Detect when one Assembly is assigned | PHX writes "detect" only for a slab on grade. Phius gives the same result either way (1.4.4.4), and one rule is easier to check |
| FI-D9 | Perimeter insulation exports as undefined, with zeros | Fields for slab-edge insulation | Phius lists no such input for these types, and says to leave the heated basement's blank (1.4.4.4). 1.4.4.7 uses undefined when a neutral perimeter bridge is calculated. Edge losses go in as thermal bridges |
| FI-D10 | An edge to an Attached zone counts as exposed | Leaving it out | Phius leaves out only conditioned space; an Attached zone is unconditioned or partly heated |
| FI-D11 | A missing value leaves that interface out with a warning | Blocking the export; exporting a default | A default would look like a real number in METr. Blocking would stop work on everything else |
| FI-D12 | A Segment with Ground Faces gets a warning, not an interface it did not ask for | Adding one automatically | The type is the consultant's call: a shallow conditioned crawlspace may be either type (I-3.6) |
| FI-D13 | The suggestions are read when the dialog opens, not on every panel refresh | A snapshot section | It reads every Ground floor and its Walls. Panel refresh is already too slow on large Models (#750) |
| FI-D14 | PHX writes foundations on the heated zone only (FI-U1) | Leaving the copy on each attached zone | PHX writes the whole list again on every attached zone, linked to that zone. What METr does with the copy is not known; a ground interface for the case belongs on the heated zone |
| FI-D15 | The feature is named `foundation_interface` in ids, codes and folders | `foundations` | "Foundation" already means the core layer in this repository's contracts, codes and loader |
| FI-D16 | The settings row and the number field with its unit move from Mechanical's section file to Zones' dialog module | Copying them; requiring Mechanical | Every settings section needs them, and Zones owns the dialog |

## Changes while building

FI-01, 2026-12-16. None changes a decision above; each is the nearest working form of PLAN.md.

- The export record also carries `building_segment` and `sources`, so the report can name the Segment and say where
  each value came from.
- The export section requires the Zones and Faces sections. FI-02 adds the constructions, which only it reads.
- The preflight reads Ground Faces from a snapshot through `Zones::Faces::ExportProjection.segment_envelope`: Zones'
  Face storage is private to Zones, and a test refuses any other feature naming it. If the snapshot is refused, the
  missing-value warning still shows and the two Ground warnings are left out; the check that owns the refusal names it.
- PHX stays at 1.61.22, which already writes foundations on the heated zone only.

## Changes in FI-02

| Id | Change | Why |
| --- | --- | --- |
| FI-C1 | Assemblies' export section already registered a projection, each Assembly's thickness by id, which Zones reads for `wall_thickness_m`. FI-02 widens that one to `{assembly_id, r_construction_m2k_w, thickness_m}`, and Zones maps it to the thickness | A section registers one projection, and a second reader of the same records would read them twice |
| FI-C2 | `segment.get` does not read the Model. Its `interfaces` give the entered values and defaults, and its description points to `segment.suggest`; the checks and the export do read the Model, through the same `Segment.resolve` | Reading the Model captures a snapshot of the whole Model, which a settings read should not (FI-D13) |
| FI-C3 | Where the floors cannot be shared out (two interfaces other than a Heated basement and one more, or three), every value from the Model is left unfound, the depth and wall U-value included | The plan named the floor values only. Two Heated basements would otherwise each get the same depth and wall U-value |
| FI-C4 | FI-02b: `segment.suggest` and the foundation export preflight read a partial snapshot of every Zone and what is inside it, through a new `keep:` on `Export::GeometrySnapshot.capture` (`Zones::ExportProjection.zone_container?`). `unreadable` names a refusal inside a Zone only; one elsewhere, which the export preflight already names, leaves the values. The walk also no longer reads the dictionaries of Faces and Edges it does not capture | Caching the whole snapshot per revision; reading only the Segment's Zones and their neighbours | The whole-Model walk was the cost: about 1 s on a 27-Zone multifamily model on the host. A cache leaves the first call, on opening the dialog, at that cost. Every Zone, not only the Segment's neighbours, keeps the Faces the suggestion reads exactly those the export reads, so another Segment's floor along a party line still counts, with no neighbour search to get wrong. Offline, the native reads fall from 65,828 to 1,155 on a 27-Zone model with windows and a CAD underlay |

## Changes in FI-03

| Id | Change | Why |
| --- | --- | --- |
| FI-C5 | `segment.suggest` also answers `ground`: the Segment's Ground Face, floor and Wall counts and its Ground floor area at the outside, with any list of types, an empty one included. A public shape, so the API minor version moves | With no interface, the section names the Ground floor area, and the first interface's type depends on a Ground Wall. With no types the query answered nothing, and reading a reason sentence to find a Ground Wall would be brittle |
| FI-C6 | A section asks through `context.query(label)`, a `query.invoke` channel the dialog makes and resets when it closes, rather than a channel the section makes from a session and transport the dialog does not give it | The dialog told a section nothing when it closed. An unanswered read would keep its 20 s recovery timer and warn after the dialog had gone |
| FI-C7 | Each foundation warning carries a `locate` that runs a new view command, `ph_composer.foundation_interface.locate`, which opens the Zones tab and that Segment's settings dialog. The messages say "under Foundation in the Segment's settings" | The warning's Open Zones only opened the tab. The Programs checks open a Segment's settings the same way (`programs.locate`) |
| FI-C8 | The dark captures show the section unchanged under a dark colour scheme; nothing is themed | The panel has no dark theme (Design System, "Source and limits"); the plan asked for light and dark checks |

## Settled at acceptance (2026-12-19)

- FI05 Run 1 on PHX 1.61.28 confirmed that METr v1.98/2.75 rejected legacy `{sel, val, iV}` dicts and `idZrel: 1` (11 foundation errors, `Heated basement` marked `Detected`). Vendoring PHX 1.61.29 (`PH-Tools/PHX#250`, `typFoundSel: 6`, `idZrel: -1`, native ArDF `[[[val, 1, 0, 0]], 0]`) passed FI05 Run 2 with 0 errors and no foundation tab on `Unheated Garage`.
