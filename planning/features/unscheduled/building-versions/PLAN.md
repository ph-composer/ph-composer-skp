# Building versions: plan

DATE: 2026-12-11
STATUS: Draft. No stage is authorized. Predates BV-13 and BV-15: the storage section, BV-S2 and BV-S3 assume a file without versions and Segments in the Model dictionary
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

## Storage options

| Route | For | Against |
| --- | --- | --- |
| **A Group per version** (chosen, BV-11) | One thing to hide, lock, copy and delete. A read skips a whole version by not entering one Group. Holds pipes, ducts and loose shading | Users work one Group deeper and can leave it by accident. Use versions changes every stored path |
| An id on each Zone | No extra depth, no path changes | Pipes and ducts must be outside Zones and loose shading can be, so they need ids too. Reads still visit every Zone to skip it. Nothing stops drawing in the wrong version |
| A Tag per version | Familiar | The user has to keep it right on every object. Renaming or deleting a Tag would break the model |
| Active version at the root, others packed away | Modeling unchanged | Every switch regroups geometry and changes every stored path |
| Inactive versions as components not placed in the model | Nothing to hide | SketchUp's Purge Unused would delete them |
| A file per version | Smallest files | Ruled out: one file is the point |

The version record is on the Group. The active version is one id in a Model dictionary. The record must
not claim its Group (RESEARCH, "Records that assume one building").

A copied Segment needs a `version_id`, so that name and export-id rules apply within a version. The
default Segment also becomes one per version.

## One rule for what is read

Features must not each learn what a version is. The proposed shape:

- **A versions feature** owns the records, the active id and the commands. It sits below Zones, and
  knows nothing of the features that read it.
- **One place to start a walk.** Today each scan starts at `model.entities`. It would start from a core
  helper that yields the root's children, leaving out inactive version Groups. Paths still start at the
  Model root, so references keep their meaning.
- **Two named scopes.** `active` is the default. `file` is for the reads the PRD lists. A read that
  wants the whole file has to say so, so a new feature gets the safe answer without knowing about versions.
- **A guard test** fails if a feature walks `model.entities` directly, with a list of allowed exceptions.

Reading another version by id, for extensions, is the same helper with a version named.

Duplicate extends the existing copy transition. The versions feature copies the Group and asks each
feature to give its records new ids and return old-to-new pairs. References are then rewritten from one
combined map, which is how adjacency pairs and recorded sources come through (BV-P2, BV-P3).

## Stages

Each is a pull request or a short run of them. BV-S0 and BV-S1 decide whether the rest goes ahead.

| Stage | Delivers | Done when |
| --- | --- | --- |
| **BV-S0** Baseline | [The first measurement](MEASUREMENT.md#first-run-todays-build), with no product change | The table is filled, Ed sets limits (BV-Q4), and anything already too slow is named |
| **BV-S1** Host checks | The eight checks in [RESEARCH](RESEARCH.md#to-check-in-sketchup), with a throwaway prototype in `tools/spikes/` | Each has an answer in `context/SKETCHUP_HOST_BEHAVIOR.md`. If check 1, 4 or 8 fails, the storage choice comes back to Ed |
| **BV-S2** Reading | Version records, the active id, the walk helper and its guard test. No commands yet | With a hand-made two-version file, every table, check and export reads one version. A file without versions gives the same output as before |
| **BV-S3** Copying | Use versions, Duplicate and Delete as operations, per-version Segments, new ids in every feature, kept pairs, recorded sources | Duplicating a version and exporting the copy gives HBJSON that differs from the original only in ids. Use versions on an existing file leaves its HBJSON unchanged. One Undo reverses the change to the Model |
| **BV-S4** Screens | Version bar, switcher, Manage versions, locks, the outside warning | The mockup's five journeys work in SketchUp |
| **BV-S5** Shared records | The "Used in" warning, Make a copy for this version, Replace Assembly | Editing a copied Assembly in one version leaves the other's export unchanged |
| **BV-S6** Extensions | Reads of the list and one version, export by id, agent operations | A test extension exports two versions without changing the user's view |
| **BV-S7** Comparison | Later, after its own interview | |

Measurement is repeated at the end of BV-S2, S3 and S4.

## Risks

| Risk | Response |
| --- | --- |
| Users lose track of which version they are in | The bar is on every tab, and BV-S4 is tested with a real project before release |
| Users draw outside the version | Amber bar and Return button; Make Zone refused at the root |
| A catalog edit silently changes the existing building | BV-10's warning. BV-S3 is not released without BV-S5 |
| Ten large versions make the panel slow | BV-S0 first; the walk helper skips whole Groups |
| A feature forgets the filter and double-counts | `active` is the default scope, and the guard test |
| Use versions damages an existing file | A preview before it runs, one Undo step, and BV-S1's check on real geometry |
