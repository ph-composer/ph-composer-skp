# Repeat PH-Navigator imports: build plan

DATE: 2026-12-16
STATUS: Building. Stage states are in [README.md](README.md)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#791](https://github.com/ph-composer/ph-composer-skp/issues/791)

## What was checked

Run on 2026-12-16 against the offline SketchUp stub: two placed Window Types, each given a new height, as two
`TypeChangeStep`s built together. The first applied. The second refused with `target.changed`, "Window native state
changed after preview." Each step's guard covers every placed Window, so the first edit trips the second. An import
with two resized Types would fail. RI-05 fixes it.

Read in the code:

| Fact | Where |
| --- | --- |
| The handoff is a script in `tools/examples/authoring/`. It refuses unless all six lists are empty, and writes one Undo step per record | `ph_navigator_catalog_handoff.rb` |
| It stores where a record came from in `user_data`, not in `source`, so the Library cannot match it by source | Same file |
| The Library matches by source, then by name; reports `source_changed`; and replaces with `use_library`, keeping id and references | `library/resolver.rb`, `library/coordinator.rb` |
| It does not report an edit made here, or a record gone from the library. The last imported values are stored, in `source.snapshot` | `Coordinator.attribution` |
| A row can bring the records it names, in one Undo step | `library/dependencies.rb`, used by Programs |
| `psi_install_types` can already be made the Model's default in a copy | `windows/library_assignment.rb` |
| Each copy reads every local record again | `Coordinator.resolution` |
| `library_id` is written into exported library files | `library/export_projection.rb`, `record_origins` |
| The default install depth is 0.0, and an update saves every setting | `windows/settings.rb`, `core/model_settings.rb` |
| honeybee-ph's own default is 0.1016 m (4 in) | `honeybee_ph/properties/aperture.py`, 1.33.77, the pinned wheel |
| Lists of shared records are file-wide, and a Type change redraws its Windows in every version | `core/records/engine.rb`, `windows/units/type_change_step.rb` |

## Library kinds (RI-02)

| | `assemblies` | `window_types` |
| --- | --- | --- |
| Owner | `ph_composer.assemblies` | `ph_composer.windows` |
| Fields | name, type, orientation, exterior_condition, ventilated_cladding, layers, air_barrier, notes, datasheet_links | name, rows_m, columns_m, elements, install_depth_m, notes, datasheet_links |
| Left out | color, photo_collections | product_photos |
| Dependencies | `materials` | `frames`, `glazings`, `psi_install_types` |
| Create and replace | `Assembly::Operations.create`, and a new `replace` that takes whole layers | `Windows::Authoring.create_type` and `update_type`, so placed Windows follow |
| Assignment | none | none |

- Only `id` and `name` are required on a row, plus `layers` for an Assembly, and `rows_m`, `columns_m` and `elements`
  for a Window Type. Wire, fingerprint and contract versions are 1.
- Each layer, segment and element carries the library's own `id`. `map` keeps an id already in the local form and
  otherwise writes prefix + the first 12 hex digits of its SHA-256, which is the script's rule. `air_barrier.layer_id`
  follows.
- Rows carry no `user_data`. `Engine#propose_update` already keeps the map of each part whose id stays.
- `install_depth_m` absent from a row stays absent in the mapped values, and replace does not write it.
- `psi_install_types` rows gain an optional `is_default`, outside the mapped values and the fingerprint. Export writes
  false.
- `layout_problems` and `Installs.validate` run in `map`, so a bad layout costs its row, not the file.

## PH-Navigator reader (RI-03)

New registration `feature.library_file_format(name, contract_version: 1, label:, detect:, read:)`.

- `FileProvider` parses the JSON, asks each format's `detect.call(document)`, and passes a match to
  `read.call(document, modified_at:)`. It answers `{ "envelope", "notes" }`. The envelope then goes through
  `LibraryFile.parse`'s checks as a file does. Notes are reduced to `NOTE_FIELDS`, as every provider's are.
- With no match the file is read as today.

New feature `ph_composer.ph_navigator` in `features/ph_navigator/{install,project_file}.rb`. It requires the Library
only, and knows the wire kinds, not the features behind them. `project_file.rb` is the script's `Plan` class, changed
so that:

- every product row is written, used or not;
- a row it cannot translate is left out with `library.row_semantic_invalid` and its id, and the rest load;
- `library.id` is `ph-navigator.` and the first 16 hex digits of the SHA-256 of the project number. No number refuses
  as `library.format_invalid`. `library.name` is the project name;
- `apit_default` gets `is_default`;
- a draft refuses as `library.format_invalid`, and a schema other than 11 as `library.schema_unsupported`.

New setup command `ph_composer.library.providers.replace_file` (`provider_id`, approval `open_file`): the new file must
hold the same `library.id`, or it refuses as `library.identity_conflict`. The provider keeps its id and label.

## Compare and import (RI-04)

Both live in `library/` and name no kind.

`ImportPlan` (pure, over one local read per kind) takes kinds in dependency order. It keeps a map of library record to
local id as it goes, and compares each row with the ids that map gives. An Assembly from the script then compares as
equal once its Materials have matched by name.

| State | Test |
| --- | --- |
| `new` | Resolver answers `create` |
| `same` | One match, no difference left, source current |
| `link` | One match, no difference left, source missing or out of date |
| `library_changed` | Matched by source, fingerprint differs, here equals the snapshot |
| `local_changed` | Matched by source, fingerprint equal, here differs from the snapshot |
| `both_changed` | Matched by source, both differ, or the stored fingerprint version differs |
| `same_name` | Matched by name only, with differences |
| `ambiguous` | More than one match |
| `gone` | A record here whose source names this library and kind, with no row |
| `blocked` | A left-out row, or a dependency that is not in the catalog |

- "Here" and the snapshot are both put through the adapter's `map`. The snapshot names Materials and products by
  library id, so the same map turns them into local ids first. Without that, every imported Assembly reads as edited.
  A field the row does not supply is dropped from the comparison (RI-D14).
- `ph_composer.library.compare`: params `provider_id`, `generations` by kind, `compact`, `limit`, `cursor`. A row
  answers `kind`, `record_id`, `state`, `candidates`, `differences`, `choices`, `use_count`, `needed_by`,
  `removed_user_data` and `expected_digest`. `use_count` counts references in every Building
  Version, as `Engine#incoming_references` does, but in one pass for the whole page.
- `ph_composer.library.import`: params `provider_id`, `generations`, `items` (1 to 500). An item is `kind`,
  `library_id`, `record_id`, `choice` (`create`, `keep_local`, `use_library`), and where needed `local_id`,
  `expected_digest` and `assignment`. Undo name "Import from Library".
- Order: kinds by dependency, `keep_local` first. `Coordinator.copy` splits so both actions share the review, the use
  check and the owner callbacks. One local read per kind serves the whole call. The `copying` map starts with the
  items' results, so a dependency with its own item takes that item's record.
- A `link` is a `use_library` item with equal values: only `source` changes.
- A refusal carries the item's `kind` and `record_id` in its details beside the owner's own, such as `blocked_units`.
- Hosted libraries need nothing new: each item has its own use check.
- Until RI-05, the Windows replace callback refuses a second changed, placed Type when either is resized
  (`validation.failed`, "Import one resized Window Type at a time").

## Stages

Each is one PR through `pr-loop`. Every stage bumps the API minor version in `shell/api.rb`, updates `context/` and
runs `make fixtures`.

### RI-01: install depth warning

State: merged, [PR #847](https://github.com/ph-composer/ph-composer-skp/pull/847).

- `window_type.install_depth_zero` in `windows/codes.rb`, raised once per export by the Apertures preflight, with the
  number of exported Types at 0. It does not block.
- Tests: no Windows; a Model default above 0; a Type's own depth; a Type set to 0 under a default above 0; HBJSON and
  METr unchanged.

### RI-02: the two kinds

State: implemented in [PR #849](https://github.com/ph-composer/ph-composer-skp/pull/849). `map` checks a Window Type's
layout but not its edge installations (RI-D18), so RI-03's reader leaves out a row with a partly shared edge. A
library callback's projected engine now answers `identity`, which a Window Type replacement with placed Windows needs.

- New: `features/assemblies/assembly_library.rb`, `features/windows/type_library.rb`. Follow `ProgramLibrary`.
- Add both kinds to `tools/examples/library/materials.json` and to the file format page.
- Tests: map, reverse and fingerprint; ids kept and worked out; copy brings dependencies and reuses them; replace keeps
  ids, references and part maps; a resized Type moves its placed Windows; a bad layout loses its row; export and read
  back gives `same` on every row; a product file with no `is_default`.

### RI-03: the reader

State: implemented in [PR #851](https://github.com/ph-composer/ph-composer-skp/pull/851). The reader keeps a row
that names a product the file lacks, for RI-04 to show as `blocked` (RI-D22). `replace_file` reads the configured file
again for its library id, so a configured file that is gone, or a folder library, refuses (RI-D21). The feature is
`ph_composer.navigator_project` in `features/navigator_project/` (RI-D23). No runtime manifest change: the manifest pins
panel and Python assets only.

- New: the registration, its validation in `Declarations`, the feature, and `replace_file`.
- Edit: `extension.rb` and the runtime manifest.
- Tests: the script's synthetic project gives the same Assembly and Window Type values as the script; a full result and
  a plain download give one library id; two versions give one id; each left-out row; a draft; an old schema; a folder
  with both kinds of file; a newer file of another project refused; no project number in any public answer.

### RI-04: compare and import

State: implemented in [PR #853](https://github.com/ph-composer/ph-composer-skp/pull/853). Dependencies compare in
library terms (RI-D24); a refusal names its row as `detail.item` (RI-D25); product replacements write only the fields
a row gives (RI-D26); a stale review refuses as `library.comparison_changed` (RI-D27). Two placed Types change in one
import when neither is resized; with a resize the second refuses, as planned until RI-05 (measured offline: two
renames commit; a resize beside a rename, or two resizes, failed with `target.changed` before the refusal). The RI-02
note, that the engine for another Building Version does not see the import's staged records, does not touch RI-04: one
import that creates a Frame and resizes a Type naming it redraws its Windows in both versions. 300 Materials, offline,
every page read: first compare 0.03 s and import 3.4 s; after 300 changes, compare 0.47 s and import 6.7 s. The import
grows with the square of the row count ([#855](https://github.com/ph-composer/ph-composer-skp/issues/855)), which also
bounds a hosted import by its 5 s use window. [PR #861](https://github.com/ph-composer/ph-composer-skp/pull/861) makes it linear: owners check a name
through `Records::Engine#named`, which reads the stored records once per proposal; callback snapshots keep the frozen
writes; a kind's local read is indexed once (`Resolver::Locals`); a compare counts uses once. 300 Materials: import
0.16 s, replace 0.31 s; 1000 (cap lifted): 0.65 s and 1.18 s; 300 Assemblies: 0.73 s and 1.56 s; 300 Schedules:
0.40 s and 0.69 s. The Programs replacements write only the fields a row gives too
([#854](https://github.com/ph-composer/ph-composer-skp/issues/854), closed by this PR).

- New: `library/{import_plan,import}.rb` and schemas.
- Tests: each state, including an Assembly from the script; a rename on each side; a changed Material alone, and with
  its Assembly; `keep_local` on a Material under a new Assembly; two items naming one dependency; the Model default
  set with `create`, with `keep_local`, and refused when the settings changed; a stale digest and a stale generation;
  one Undo; a refusal in the last item writes nothing and names it; a fake hosted library; a record used in two
  Building Versions; 300 rows in one call, timed.
- Docs: `context/CONTRACTS.md` ("Library providers and catalogs"), `EXTENSIBILITY.md`, `AGENT_INTERFACE.md`,
  `docs/AGENT_GUIDE.md`.

### RI-05: several resized Types

State: rewritten 2026-12-17 after a spike on `main` at `9a6545b5` (nothing committed). Ed chose option A for RI-D28,
"Where the joint fit runs" below, on 2026-12-17. Ready to build. RI-06 does not depend on it and may go first: until RI-05 lands, an import with
two changed, placed Types where either is resized still refuses with "Import one resized Window Type at a time".

What the spike found, with RI-04's refusal removed:

| Case | Result | Why |
| --- | --- | --- |
| Two resized, placed Types in one import, as two `TypeChangeStep`s | `target.changed`, rolled back | A resize's guard covers every placed Window's definition, so the first rewrite trips the second step's guard |
| Every member's guard checked once, before the first rewrite | Both resize and commit | The guards were all captured against the same native state while the handler staged |
| The earlier step grown from the second library callback, as this section first said | `proposal.contribution_replaced` | `Contributions.preserved!` compares every earlier step by identity and descriptor. The first plan cannot work |
| Type A at 15.0 m going from 1.0 to 1.6 m wide, Type B at 16.2 m going from 1.0 to 0.6 m: they fit only with both new sizes | `window.overlap` from A's constructor | A's fit is checked against B's old outline before B's change exists. No guard change fixes this: fit must be decided after the last Type change |

The change, in three parts:

1. **Guards.** Each Type change stays its own step, and an earlier step is never changed. A step built while
   earlier `TypeChangeStep`s are in the proposal leaves out of its guard the definitions and Window paths those
   earlier steps will rewrite: their own guards, checked when they apply, first in proposal order, already cover that
   state. The first commit is a probe that `MutationScope` can express the exclusion. If it cannot, the fallback is
   a batch object shared by the steps, outside every descriptor; the first member to apply checks every member's
   guard through `slots`. That would change how an earlier step applies without changing its descriptor, so it
   needs its own decision row, saying why `preserved!` is not bypassed. After an earlier rewrite, a later step still
   runs its own `NativeUnit.unchanged!`, `verify_users!` and `HostGuard.verify!`. An earlier rewrite does not touch a
   later Type's records, users or host Faces: the offline stub shows this, and RI01 checks it in SketchUp.
2. **Fit, in a library replace only.** `TypeLibrary.replace` passes `together: true` through
   `Authoring.update_type` and `follow_type` to `Units::Changes.type`. A step built with it skips the fit check in its
   constructor. Instead it registers a commit check that fits its own glued rows against the outsiders, taking every
   other `TypeChangeStep` in the proposal at its planned outlines and leaving their old outlines out. Each member
   checks its own rows, so a refusal belongs to one Type. A Builder edit, `together: false`, keeps the
   constructor's check as it is today.
3. **Naming and preview, by RI-D28 (option A).** The commit check refuses with `blocked_units`, the record kind and
   the Type's id in its detail. `Library::Import` runs `proposal.run_commit_checks!` after its last
   item, inside its own rescue, and names the refusal through `named(error, item)` for the item whose record is that
   Type. Preview and invoke then refuse alike. Remove `TypeLibrary.one_resized_type!` only once RI01 passes.

Where the joint fit runs (RI-D28; Ed chose A on 2026-12-17):

| Option | Preview | Contract | Cost |
| --- | --- | --- | --- |
| **A, recommended.** Import runs the proposal's commit checks after its last item | Refuses as invoke does, naming the row | None. Library-level only | The one other commit check, the hosted library's `use.confirm!` (`Coordinator.hold_until_commit`), also runs in preview and runs twice in invoke. It is cheap and gives the same answer either way; a use expired by preview time refuses the preview, which is right |
| B. A closing hook on `Proposal`, run by dispatch after the handler in preview and invoke alike | Same as A, for every action, not only imports | A change to the core operation contract (`core/operations/proposal.rb`, `shell/dispatch.rb`, `context/CONTRACTS.md`). Write the case; do not build it in this stage | One hook any feature can use for a check that needs the whole proposal |
| C. A commit check only | Preview says the import fits, invoke refuses | None | Preview and invoke disagree on a batch that does not fit. Not acceptable for a review dialog |

- Tests:
  - the two-resize case above, now committing
  - A and B on one wall that fit only with both new sizes
  - a batch where one Type does not fit: preview and invoke both refuse it with the same `detail.item`, and nothing
    changes
  - a rename-only Type applied before a resize, and after one
  - three resized Types
  - two Building Versions, one Locked
  - a fake hosted library, its use check run in preview and in invoke
  - a single Builder edit, still refused in the constructor as today
  - the guard of a later Type going stale, refused as `target.changed` with nothing written
  - Undo and Redo
  - `preserved!` passing across every library callback
- SketchUp, before the refusal is removed: RI01 is two glued Types on one wall, so the host shows whether a later
  step's `HostGuard.verify!` holds after an earlier rewrite. If it does not, every member's checks move before the
  first rewrite (the fallback in part 1), and RI01 runs again.

### RI-06: the dialog

State: implemented on `feat/issue-791-ri-06`. The files are `html/library/import.dialog.js`, `import_rows.view.js`,
`import_session.js` and `import.pure.js`; features register their kinds (RI-D30). The panel has one theme, so the
preview checks run in light only. The dialog's tests and the preview read a comparison Ruby writes
(`tests/fixtures/library/import_review.json`), and what the old script wrote is kept in
`tests/support/ph_navigator_script_records.json`.

- New: `html/library/import.js`, opened from **Import from library** in the Library page header.
- An adapter in `library/adapters` may supply `compareRows(field, value)` for a table and `importOption(row, state)`
  for an extra line such as the default installation. The dialog names no kind. Assemblies and Windows supply theirs;
  Windows reads `is_default` from the catalog row's snapshot.
- The amber mark on **Default install depth** in `features/windows/inventory.js`.
- Remove the script, its test and `docs/PH_NAVIGATOR_CATALOG_HANDOFF.md`. Add `docs/PH_NAVIGATOR_IMPORT.md` with the
  fields that do not come across, and fix the links to the old page.
- JS tests: every state and its default; group ticks; the disabled reason; differences with units; the default
  installation ticked and unticked; a refused import marked on its row; a catalog reloaded while open; an edit in the
  Model while open; dispose while pending.
- UI preview checks in light and dark, imperial and SI, with 300 rows. `docs/PRODUCT.md`, "Reuse library definitions".

## SketchUp rows

Proposed ids; the stage adds them to `planning/native-acceptance/cases.json`. All need SketchUp.

| Id | Stage | Check | Needs |
| --- | --- | --- | --- |
| RI01 | RI-05 | Bridge: import two resized Types whose Windows are glued to one wall. Both resize, stay glued, one Undo, Redo, save and reopen | SketchUp, bridge only |
| RI02 | RI-05 | Bridge: the same where one no longer fits. Preview and invoke both refuse, naming that Type's row, and nothing changes | SketchUp, bridge only |
| RI03 | RI-06 | Add a synthetic project with the native picker, import only the Window group into a Model with Assemblies | SketchUp, panel |
| RI04 | RI-06 | Edit a Material here, pick a newer file, choose per record, import, one Undo | SketchUp, panel |
| RI05 | RI-06 | A Model made with the old script: equal records are linked, and the next import finds them by source | SketchUp, panel |
| RI06 | RI-06 | The default installation is set, and the depth warning shows on the Export tab and goes when a depth is typed | SketchUp, panel |

For RI05, make the Model with the script at `03dc89ec`, the last commit on `main` that has it, and keep it as a private
fixture. The steps are under "Host rows owed" in the
[issue sweep](../github-issue-sweep-2026-12.md#host-rows-owed).

## Done when

#791's four wants hold, RI01 to RI06 pass or are listed as owed, and `context/CONTRACTS.md` holds the contract.
