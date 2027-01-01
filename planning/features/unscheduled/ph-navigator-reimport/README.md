# Repeat PH-Navigator imports

DATE: 2026-12-16
STATUS: Building. RI-01 to RI-04 merged (PRs #847, #849, #851, #853); RI-06 merged 2026-12-24 (PR #974); RI-05 is next. Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#791](https://github.com/ph-composer/ph-composer-skp/issues/791)

A saved PH-Navigator project becomes a library, like any other library file. Assemblies and Window Types join the
kinds a library can hold. A review compares the library with the Model, shows what changed on each side, and imports
the chosen records in one Undo step, as often as needed. The one-time Ruby Console script is retired.

## Read order

1. [PRD.md](PRD.md): the job, the screen, how records are matched and what each state offers.
2. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
3. [PLAN.md](PLAN.md): evidence, what is reused, contracts, stages, tests and SketchUp rows.

## Stages

| Stage | Scope | Needs SketchUp to merge | State |
| --- | --- | --- | --- |
| RI-01 | Export warning for an install depth of 0 | No | Merged, [PR #847](https://github.com/ph-composer/ph-composer-skp/pull/847): the Windows export preflight warns `window_type.install_depth_zero` once, counting exported Types at 0; blocks nothing |
| RI-02 | Assemblies and Window Types as library kinds | No | Merged, [PR #849](https://github.com/ph-composer/ph-composer-skp/pull/849): `assemblies` and `window_types` with their products as dependencies, local part ids worked out from the library's, replace through the owners' operations; plan changes RI-D18 to RI-D20 |
| RI-03 | Read a PH-Navigator project as a library file | No | Merged, [PR #851](https://github.com/ph-composer/ph-composer-skp/pull/851): `feature.library_file_format`, the `ph_composer.navigator_project` reader (library id from the hashed project number, untranslatable rows left out with notes) and `providers.replace_file`; plan changes RI-D21 to RI-D23. No SketchUp row owed |
| RI-04 | Compare a library with the Model, and import many records in one Undo step | No | Merged, [PR #853](https://github.com/ph-composer/ph-composer-skp/pull/853): `ph_composer.library.compare` (ten states, choices, uses, dependencies in library terms) and `ph_composer.library.import` (one Undo step, all or nothing, the refused row named); product replacements write only the fields a row gives; plan changes RI-D24 to RI-D27. No SketchUp row owed |
| RI-05 | Several placed Window Types resized in one import | Yes: RI01, RI02 | Plan rewritten 2026-12-17; RI-D28 answered (A); ready to build |
| RI-06 | The review dialog, the install depth mark and the user guide | No: RI03 to RI06 are owed | Merged, [PR #974](https://github.com/ph-composer/ph-composer-skp/pull/974): **Import from library** in the Library page header, kinds registered by their features (`registerImportKind`), the amber install depth mark, the [user guide](../../../../docs/PH_NAVIGATOR_IMPORT.md); the script, its test and its page removed (`03dc89ec` still has them); API 1.193; plan changes RI-D29 to RI-D34. RI03 to RI06 owed |

## Related

- [#624](https://github.com/ph-composer/ph-composer-skp/issues/624), the first handoff, which this replaces.
- [#786](https://github.com/ph-composer/ph-composer-skp/issues/786), [opaque wall elements](../../../archive/opaque-wall-elements/README.md):
  whichever lands second adds its element kind to the Window Type library row.
