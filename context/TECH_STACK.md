# Technical architecture

Ruby owns the SketchUp Model and domain calculations. The JavaScript panel renders results and
calls registered operations. Python translates the detached export contract into canonical HBJSON.
Downstream exporters consume HBJSON. Model definitions use SketchUp attribute dictionaries and
the [record contract](CONTRACTS.md#records-and-extension-data).

Use the [contributor architecture](EXTENSIBILITY.md) to place code and register capabilities.
The [agent interface](AGENT_INTERFACE.md) defines the external adapter and access grants.
[Measured host behavior](SKETCHUP_HOST_BEHAVIOR.md) records the observations behind the host rules below.

## Runtime compatibility

- Target SketchUp 2026, which embeds Ruby 3.2.2 and runs the panel in Chromium 137. Use Ruby 3.2 source
  and the Chromium 137 panel baseline. Run the offline gate on Ruby 3.2.2. CI also runs it on Ruby 3.4.9, which
  SketchUp 2027 embeds. That is offline evidence only. PH-Composer is tested only on macOS with SketchUp 2026 and 2027.
  [Sketchup::Overlay](https://ruby.sketchup.com/Sketchup/Overlay.html) (2023.0) is below the floor.
- PH-Composer needs SketchUp 2026 or newer. In an older one the loader registers `older_sketchup.rb` in place of
  `extension.rb`: it loads nothing else and says once which SketchUp is needed. Those files and `core/host_versions.rb` run
  on Ruby 2.7.2, which SketchUp 2021 to 2023 embed. `make older-sketchup-check` runs them there, and CI has a job for it.
- The host evidence names the SketchUp version tested. The
  [native case ledger](../planning/native-acceptance/README.md) records host and build identity.
- The runtime manifest under `src/ph_composer/vendor/` pins Pyodide 0.24.1 and nine
  Python wheels: eight for HBJSON translation and PHX for METr conversion.

### SketchUp versions

The code is written to run in the current SketchUp version and the one before it. Which of them is called supported is a
separate statement (see [Help & Diagnostics](#help--diagnostics)). `src/ph_composer/core/host_versions.rb` holds
every difference between them, and is the only shipped file that tests the version. Prefer code that acts on what
SketchUp or the page does, as the [clipboard keys](#clipboard-keys) do. Where only the version can tell:

- Add a method to `HostVersions`, named for the behaviour and ending in `?`, with the measured build and the reason beside it. Add a build
  to a list only after measuring it there. Any layer may call the method.
- End each line that goes when SketchUp 2026 does with `# 2026 only`, in any file. On a `def` line the mark covers the
  whole method. The check refuses a mark on any other line that opens a block.
- `make lint-versions`, part of `make lint`, refuses a version test anywhere else in the shipped Ruby and the panel's
  JavaScript. It counts the methods as places and the marked lines, and fails above 5 places or 50 lines. The maintainer
  then decides again whether to keep SketchUp 2026, so do not raise the limits.
- Showing the version is not a test: `"sketchup" => Sketchup.version.to_s` and `"Ruby #{RUBY_VERSION}"` pass, and so
  does `"SketchUp " + host.sketchup` in the panel. The check cannot see a version worked out some other way, such as from a method only a later SketchUp has.

The host kit keeps its own differences in one section of
[`host_bridge.py`](../tools/hostkit/.index.md#sketchup-2026-and-2027), outside these limits.

## Namespace

Use `PhComposer` for the Ruby module, `ph_composer` for attribute dictionaries and operation
prefixes, and `ph_composer.rbz` for the package. Changes to stored names require a migration.

## SketchUp Model and transaction rules

`session/edit_context.rb` owns writes to `model.active_path`. `DeferredWork` coalesces queued jobs by
key. Spaces composes these mechanisms in
`features/spaces/context/`: `Protection` (a Volume's own lock, written in a transparent operation
that never aborts, and the EditContext boundary), `Reconciler` (the Volume last seen on the path, the
queued exit protection, and the save rules below) and `Navigation` (the edit-context commands and
Restore position). A Volume's own lock is protection, not a user's lock, so Spaces' own writes go
through it; a lock on the Space or above refuses. The reconciler does not rename Groups from their
records: a native rename of a Space Group stands until the next Spaces write to it.

### Observers report; deferred work mutates

SketchUp observers can fire more than once for one user action and can fire while the source
transaction is still being settled. An observer callback records the smallest useful fact, queues
one deferred reconciliation pass, and returns. It never changes hierarchy, attributes, selection or
lock state inside the callback.

Coalesce repeated callbacks for the same transaction. A deferred pass must be idempotent: no write,
no Undo entry, and no panel churn when current state already matches the contract.

`session/deferred_work.rb` is the coalesced pass: an observer queues a keyed job and returns, a
second job under the same key merges through the caller's block, and one zero-delay pass runs every
job. A feature keeps one in its state object and forwards `pending?`, `settle` and `detach`, so a
queued pass makes reads and writes wait (`ModelSession#busy_reason`) and a closing Model drops it.
A pass takes its session, and does not run if the Model closed first, since a closed Model answers nil.
Queue a job only for work that may write: a pass that would find nothing to do should not make the
session busy.
`session/host_observers.rb` only translates SketchUp callbacks into session host events (an opened
file is `model_opened`, reported even to a session created before the file loaded), and
`session/container_watch.rb` adds one: `container_added`, with the Group or ComponentInstance added to
any container, observed through one EntitiesObserver per container and found again after each commit,
Undo, Redo and activation. Zones' name preservation and copy watcher and the Spaces copy watcher all
hear additions through it, and each keeps its own `DeferredWork` pass and policy. It also reports
`instance_modified` for a ComponentInstance changed in place; Windows' `HostWatch` is its reader.
`record_added` follows an addition that brought a record into a Group or component: a native copy is
reported after its commit, so a read inside that commit may have passed the Group by
([CONTRACTS.md](CONTRACTS.md#geometry-records-and-occurrence-references), "Groups that hold no record").
Colour-by draws again on it.
Each feature subscribes in its `install`, subscribers run in install order, and a feature subscribes
once per process so a reloaded `install` does not subscribe twice.

### Per-Model state lives on the session

Every open Model has one `ModelSession`, created and dropped by the `Sessions` registry, which is
the only code that keys anything by `model.object_id`. The session carries a random session id, the
whole-Model revision, issued caller handles, retained mutation outcomes, the refresh timer and
observers, and names no feature. A session lasts while its Model is open; activating another Model
does not end it, and reopening a file creates a new one. A feature keeps its per-Model state
in one state object, `session.feature_state(:name) { ... }`. A module never holds a Model-keyed
hash. The session detaches and settles every state object that responds to `detach` or `settle`,
so a new feature adds no line to the session. A `detach` that raises is logged, and the others still run.

SketchUp keeps the overlays, observers and menu blocks it was given after their Model has closed
([measured](SKETCHUP_HOST_BEHAVIOR.md#models-that-have-closed)). An overlay or observer that refers to its state
object defines `release`, which clears that reference, and the state object's `detach` calls it; `make lint-architecture`
refuses one without it. A right-click entry needs nothing: the shell gives SketchUp a stand-in
(`shell/context_menu_entries.rb`) that is emptied when the session ends.

### Join the user's Undo step

Automatic work caused by a SketchUp action uses a transparent operation so it joins the source
Undo step. Direct panel or toolbar commits use named one-step Model operations. Confirm the active
editing path again immediately before commit, because the user can change context between the
event and the deferred work.

Transparent work never aborts: aborting it undoes the source step it joined (measured,
`SKETCHUP_HOST_BEHAVIOR.md`). Zone name restoration, which writes only a native name, commits
directly. Work that writes records runs through `HostFollowUp`, whose steps each answer `restore`:
on a failure they write back what they wrote and the operation commits. The copy watcher
(`features/zones/zone/copy_watch.rb`, which makes a fresh native copy of a Zone independent) is its
first user.

Zone names read from the native Group name, including export's detached snapshot. The stored
record name is the fallback when blank. Native valid renames cause no mirror transaction. Clearing
an observed Zone name restores its last valid name in deferred transparent work. The restoration
must commit rather than abort on failure: aborting a transparent operation can also abort the user's
source operation. Native clipboard copies are observed when their authored dictionary arrives;
Ruby `Group#copy` is not assumed to copy instance attributes. Evidence and current-host scope are in
`planning/archive/phase-01-ux-followups/README.md`.

Zones / Geometry settings are Model records, reached through registered reads and actions. Automatic
Suggest on Make defaults on, with roof/floor tilt thresholds of 60/130 degrees. Make and Suggest
share one proposal, transaction and Undo step. A settings edit has its own named Undo step.

Keep observer suppression active through commit, abort, Undo and Redo. Clear it on every exit,
including exceptions. Use the [transaction contract](CONTRACTS.md#revisions-transactions-and-host-execution)
for validation, rollback and revision updates.

`onPreSaveModel` is the bounded synchronous exception. SketchUp provides no cancellable save
boundary, and an autosave fires the same callbacks, so a save must leave the user where they are.
Inside that callback the host reports an empty `active_path` while the edit context is still open,
and restores the context after the save unless a Group on the path is locked. The reconciler settles
pending protection of Volumes already left, so the file holds them protected, and leaves the open
Volume unlocked and the path alone: a path set there makes SketchUp serialize the reopened context in
world coordinates. A file saved inside a Volume therefore stores it unlocked, and the reconciler
protects every unlocked Volume off the path when the Model's session is created or its file opened
(`model_opened`: the host can create the session before the file has loaded). The offline stub
refuses a path change inside `onPreSaveModel`. On exit, the host can deliver `onTransactionCommit` before `onActivePathChanged`
with the path already outside the Volume; either callback must queue the exit protection.

### Treat the active editing path as data

The active path carries authoring intent. Before switching directly from one Volume to another,
close and reconcile the current Volume using the previous path. Looking only at the new path
produces false `volume_moved` findings and leaves protection stale. One module is the only place
the extension assigns `model.active_path`, `session/edit_context.rb`; a test refuses any other
assignment. `EditContext.enter` runs every registered boundary with the path being left and the
path being entered before it changes the path, and `EditContext.close` runs them without a path
change, which is what a save needs. A feature registers its boundary by name in `install`; the
Spaces boundary protects the Volume being left. That boundary is what export, save and every
navigation command share.

Selecting another Volume or the Space from the panel closes and protects the current Volume
before selection, because SketchUp cannot select outside the open context. Derive open state from
the complete occurrence path, never from selection or table expansion. Row commands carry the
issuing Model session to reject delayed cross-Model clicks.

Transforms accumulate from Model root to the entity exactly once. This must remain true for direct
Groups, nested Groups and repeated component placements. A visually correct direct case does not
prove nested geometry.

SketchUp cut and paste can replace a `persistent_id`. PH-Composer's durable UUID therefore
survives the operation when the object is still logically the same, while placement references
remain path-qualified. Session `entityID` is never durable identity.

## Envelope geometry

The `zones` feature owns Zone geometry and Face classification. One Zone Group maps to one
Honeybee Room. A Space links to its Zone by record ID. See the
[geometry contracts](CONTRACTS.md#geometry-records-and-occurrence-references).

- One feature, `zones`, owns this whole lifecycle: Zone containment, Face identity, Zone stamps,
  Surface endpoints and the split and copy transitions between them. They change together, so a
  second feature reaching into any of them would need to learn all of them.
- Classification is a record on the face in PH-Composer's dictionary, carrying face type,
  boundary condition and the assigned assembly's record id. The face's geometry is SketchUp's.
- A face is identified by its persistent id plus its occurrence path, never by `entityID`.
  Repeated components expose one face through many occurrences, and a classification stored on
  the shared child is shared by every occurrence. Independent classification requires explicit
  parent uniqueness, and PH-Composer never makes a parent unique automatically.
- Back faces, coplanar overlaps and faces inside nested edit contexts are the cases a happy path
  at Model root does not cover. Test them before claiming face assignment works.
- A Space's Zone is the `zone_id` on its record, never a stamp or a parent, and a Space Group is
  never kept inside a Zone Group (`CONTRACTS.md`, "Space membership").
- Each Floor Segment carries a weighting factor and net area factor. See [Spaces terminology](UBIQUITOUS_LANGUAGE.md#spaces).
- Face occurrence resolution walks the Model. A read phase with no write before its last resolve
  (a query, target resolution before a proposal, `ClassifyStep`) shares one `Zones::Index`, which
  walks once and is valid only while the Model is unchanged. `Zones::Index.for(request)` shares it between
  the contributors of one export preflight (`CONTRACTS.md`, "Handler-side dependency reads"). A step that
  mutates and then reads its own result walks the live Model. Per-target walks measured
  O(targets x Model Faces) on the host
  ([gesture cost evidence](../planning/archive/phase-01-faces-and-zones/evidence/p1-d-gesture-cost.md)).
- A Classify gesture affects at most `GESTURE_FACE_LIMIT` (250) Face occurrences, reciprocal
  counterparts included and deduplicated; one over refuses the whole gesture as
  `gesture.too_large`. The ceiling bounds the blast radius, not elapsed time. Suggest
  classification for one Zone is a named batch and carries no ceiling.

### Edge-owned assignments

Thermal bridges were the first feature to store a record on a `Sketchup::Edge`; hot-water piping
and ERV ducting reuse these rules.

- The record is an attribute dictionary on the Edge, written through `Records::EntityStore`. No
  Model-level registry lists tagged Edges, so a copied Edge carries its record and an erased one
  takes it away. A feature whose records other records point at decides for itself whether it needs
  a registry.
- The record carries an id because the engine's reference scan requires one. Every split, copy and
  paste puts the whole dictionary on each piece (`SKETCHUP_HOST_BEHAVIOR.md`), so one id held by
  several Edges is routine: reads mark it copied, nothing re-issues it, and the resolver proves an
  occurrence by its path and the record id on that path, never by refusing the duplicate. A heal of
  two differently tagged halves keeps one record and drops the other silently; a rescan is the only
  reader of that loss.
- Zones decides which Zone holds an Edge. A feature reads `ph_composer.zones.containment` for native
  paths it holds (a selection, a pick), and its reference target's `locate:` calls
  `Zones::Occurrences.resolve_element`, the same resolution with Zones' `target.*` refusals, because a
  `locate:` runs at apply with no request. The feature never restates the nested-Zone, wrapper,
  stamped-container or cutting-instance rules.
- Writes refuse through shared storage, a locked Group and another Zone, as Face writes do. Every
  assign or clear is one command over explicit references, bounded by a limit the feature's schema
  owns (250 Edges for thermal bridges), refusing as a whole.
- No observer watches Edges. Reads scan the Model when asked. The thermal-bridge schedule is one such
  read and registers no snapshot section: at 5,000 assigned Edges in a Model of 50,000 it costs about
  two seconds, so the panel asks for it on opening the Schedule and on Refresh, never on every refresh
  (D3b-13, measured in P3b-04). Piping's schedule is read the same way. Its Systems read and the Pipe
  Types' used length share detached run inputs from one walk per active scope and Model generation.
  Ducting shares its inputs and linked group names on the same terms. A Type rename can reuse those
  facts and the Thermal Bridge Type inventory can reuse its tagged Edge counts. The schedules still
  read live geometry. The Piping snapshot sections skip the findings and Zones. Before sharing, at
  2,000 pipes in twenty groups in a stub Model of 50,000 Edges each cost about 55 ms
  on Ruby 3.2 and 70 ms on 2.7, offline (P4-13c); the host figure is owed to its host case, and over
  the 200 ms refresh target they leave the snapshot. For Ducting, the Ventilators' lengths and the
  Duct Types' used length were measured at 200 ducts in forty groups in a stub Model of 50,000
  Edges. Each cost about 12 ms on Ruby 3.2 and 15 ms on
  2.7, offline (P4-14d). Ducting's runs do not use the chain rule below: only a run's sum matters.
- Runs are derived, never stored. The chain rule is the foundation's, `core/edge_runs.rb` (`EdgeRuns`): it
  joins Edges of one caller's key where they share a vertex, keyed on the Edge's container path plus the
  vertex id, so two placements of one component never join; a run ends at a free end or a vertex where
  the count of joining Edges of its key is not two. It names no feature; each caller keys its facts,
  reads its own item back from each run, and names and identifies the runs. Thermal bridges key by Zone
  occurrence, type and quantity (`features/thermal_bridges/runs/chains.rb`), piping by group occurrence,
  role, Pipe Type and role values (`features/piping/runs/tree.rb`). The same function serves the live
  read and the export, which feeds it the snapshot's `edge` entries.
- Each Zone holds its own Edge at a junction two Zones share, so coincidence is resolved before Edges
  chain (`runs/coincidence.rb`), for whole Edges across Zone occurrences within the 0.0254 mm tolerance.
  Edges alike in Building-Segment, type and quantity are one bridge: the Zone with the smallest path
  keeps its Edge, reading the Faces of the Edges it stands for, and no finding is raised. Edges that
  differ in any of those raise the non-blocking `thermal_bridge.coincident_conflict`, and both count
  until the user clears one.
- Piping's Edges live directly in Piping groups at the Model root or in plain Groups, never inside a Zone, so Zones
  does not hold them and its resolver does not apply: piping's `locate:` walks the root-to-Edge path itself, and
  `ph_composer.zones.containment` is read only to refuse a Piping group a Zone holds. That walk, the two resolvers,
  the write steps, the selection rows, the schedule's paging and Locate are the foundation's line-group layer,
  `line_groups/` (`context/EXTENSIBILITY.md`, "Line groups"), which piping calls with its spec. A group is made by
  wrapping loose lines already drawn and selected (`groups.make`), never created empty: SketchUp deletes a Group left
  empty at commit (`context/SKETCHUP_HOST_BEHAVIOR.md`, "Making a line group").
- Ducting's Edges follow piping's rule: they live directly in Ducting groups at the Model root or in plain Groups,
  never inside a Zone, ducting calls the same layer with its own spec, and `ph_composer.zones.containment` is read
  only to refuse a Ducting group a Zone holds.
- An Edge carries at most one assignment of each kind; a thermal bridge Edge is envelope geometry
  and a pipe or duct is a loose line in its own Group, so the two never share an Edge.

## Pyodide and Export boundary

The embedded runtime is served from a token-qualified loopback HTTP origin. `file://` and an
unqualified loopback URL are not valid shortcuts. The manifest controls the allow-list, MIME type,
hash, source URL, version and installed size of every runtime asset. `make rbz-check` holds the installed
extension to the size gates the manifest's `tools/runtime/vendor.py` declares: a 32,000,000-byte ceiling and growth
of at most 2,500,000 bytes over the 29,999,694-byte baseline (growth allowance from Climate D4c-33, 2026-11-18;
ceiling raised and baseline reset at the Mechanical phase's close, D4-50, 2026-11-27, and again on 2026-12-17, #858). The runtime runs in its own
page, `html/runtime/`, which `runtime/runtime_host.rb` opens on that origin for one Model session;
the panel never loads Pyodide, and nothing starts the runtime when the extension loads or the panel
opens. The server's token authorizes loading runtime assets and nothing else; it is not an agent
credential.

The agent listener is a second loopback server (`agent_access/server.rb`), separate from the asset
server and never sharing its token: it binds a fixed, configurable port while an agent token is
live, answers MCP over `POST /mcp`, and runs tool calls on the main thread through a UI-timer pump,
as the asset server's pump lets its own workers run (AGENT_INTERFACE.md, "User-controlled local
access").

A feature adds export coverage with `feature.export_contributor(name, section_version:, result:,
report:, preflight:, requires:, projection:)` in its `install`, whose block returns the section's records, and a Python `Section` with
the same id listed in `python/ph_composer_translation/composition.py`. The block reads through
`Export::RecordReader`, which exports only declared values and named extension fields, passes
`user_data` through for records whose owner requests `user_data: true` and takes record part maps out
unless it requests `parts: true`. The
[metadata contract](EXTENSIBILITY.md#metadata-and-structured-extension-data) defines omissions
and blockers. When the translator adds result fields for the feature, the
contributor declares them in `result` and renders them in `report`; they arrive under the section's
id. A feature whose translated objects sit inside another feature's, as Apertures sit in Faces,
declares a Python `Attachment` instead of being imported by the host's section. The extraction
carries every section under `sections`; `export/` knows no feature. The development example
(`tools/examples/foundation/`, with `example_doors.py` for an attachment) is the working pattern.

Export preflight is a declared query owned by the same feature as its contributor. It returns
findings and optional registered repair actions, or refuses with a code it declares, which the aggregate
preflight lists as one blocking finding. The shell runs only selected repairs before the
read-only task and repeats preflight afterward. Sections may produce nonblocking findings through
the generic Python section hook; feature omission rules remain in their sections.

Collection resumes a detached geometry traversal in slices of at most 100 entities with an 8 ms
budget. One native Face capture and one contributor callback are indivisible. The task checks a
separate export content generation during collection, on translation return and before canonical
commit. Camera, selection and edit-path navigation do not invalidate it; content commits and
Undo/Redo do. SketchUp's navigation-only commit and the preceding content-commit ordering
are measured on 26.1.188 in [P1-E evidence](../planning/archive/phase-01-faces-and-zones/evidence/p1-e-export-workflow.md)
and hold on 27.0.300.

The HBJSON and its report are written as one pair or not at all (`export/artifact_pair.rb`). Both
are staged beside the destination and verified, a journal records the plan, the previous pair moves
aside and the new pair is renamed into place; the next run to the same destination rolls back an
interrupted one from the journal. The file system decides what is the same destination: where it ignores case,
`model.hbjson` and `MODEL.hbjson` are one. Blocking findings write no canonical files, HBJSON and report are
always selected together, and Export never saves the SKP (P1-Q4, confirmed 2026-09-29).

On export, the runtime installs the local wheels listed in the manifest. Feature contributors
supply authored Assembly constructions and Window Apertures. Missing or incomplete required
definitions block export.

The privacy allowlist is the shell's fields plus every contributor's declaration under its section
id, composed on each check, so a result field no declaration names fails the export at `checking`. The report embeds the translator's result document unchanged.

The canonical HBJSON is a string in that document, so the allowlist cannot see inside it. The
guard (`export/hbjson_metadata.rb`, called from `Export::Privacy.validate!`) parses a copy: under a
top-level `user_data` key that begins a declared key, only the dotted leaf keys export contributors
declare with `user_data_keys:` may appear (`zones` declares `ph_composer.level` and
`ph_composer.building_segment`, which its translation writes on each Room; empty maps are allowed);
any other top-level key is a user's own passed-through data (Ed, 2026-10-13); `extension_data`, usernames and path keys refuse at
any depth; every string passes the local-path check on its own. A refusal is
`export.privacy_undeclared`. The bytes written are always the translator's, never re-serialized
(Ed, R-D2, 2026-09-30).

Each translation section declares the
typed results it needs from other sections. The coordinator orders execution and supplies those
results without feature-specific logic. Missing or circular dependencies produce explicit errors.
If a required result fails, dependent output receives an explicit finding rather than a substitute.
Each section declares typed `Requirement`s. Missing, mistyped, duplicate and cyclic requirements stop the
run before any record is read, and a record whose required object did not translate gets a
`dependency.unavailable` finding and no object.

`Inputs.get(requirement, id)` reads one declared typed object; `Inputs.all(requirement)` reads
the declared section's translated objects as a detached mapping. Both reject undeclared
dependencies. Window export adds construction and Aperture sections through the same contract;
Apertures declare an attachment to their gross parent Faces, and the model assembly joins them, so
Zone translation names nothing attached to its Faces. Neither joins raw extraction dictionaries or
changes the coordinator for a specific feature.

A Window fits its host Face when its outline passes the Face's edges, and any hole's, by no more than
0.001 mm, the tolerance placement and the export preflight use (`Placement::Fit`). honeybee's own check has no
tolerance at the edge and refuses an Aperture that only touches it, as a door on the floor line does. The
translation therefore draws such an Aperture in by 0.00101 mm on every side, so the HBJSON passes
that check wherever it is read. Every other Aperture keeps its drawn coordinates, and one outside its Face is
refused. `tests/fixtures/windows/host_edge_cases.json` holds the cases both sides' tests read.

The translation package reads the extraction into typed records in `contract/`. Each section
receives only its own extraction records and its declared typed dependencies. An unreadable document
or section fails the export as `payload.contract`. Individual translation errors produce object
findings while independent records continue. A model-wide finalizer can refuse its section's input
as `payload.contract` during assembly and withhold the canonical model. honeybee and ladybug are
imported on first use through `stack.load`, so every module of the package imports without the stack.

After changing the shipped Python package or panel assets, refresh the manifest before CI:

```sh
uv run tools/runtime/vendor.py --refresh-manifest
make ci
```

The HBJSON artifact is carried unchanged into every downstream gate. SketchUp produces the
artifact; it does not decide where the artifact goes afterward.

The export task's watchdog bounds a silent runtime from Ruby, because a page that never answers
cannot report its own timeout (`export/task.rb`). Before `runtime.ready` it waits the manifest's
`boot_deadline_ms` plus 15 seconds, then fails with `runtime.boot_timeout`; once ready, a
translation that sends nothing for 300 seconds fails with `runtime.unresponsive`. Both stop the
runtime, write nothing and report effect `none`; a later answer applies nothing. Cancel stays
available while translating.

## The exporter seam

The exporter contract consumes canonical HBJSON and the user's export options inside the same
Pyodide runtime. Register the name, format, suffix, accepted options and `run(hbjson, options)`
in `python/ph_composer_translation/composition.py`, and declare the same name, format and suffix with its
label and Save title in `export/exporters.rb`, which the host needs before any runtime starts;
`tests/python/test_exporter_declarations.py` keeps the two lists equal. A name follows one rule at every
boundary (CONTRACTS.md, "Exporter names"). The callback returns output and findings
and receives a copy of its options. Import any wheel the exporter needs through `stack`, inside
`run`, so the package still imports without the stack.

An exporter that cannot write its file raises `ExporterFailure(stage, message, subject, detail)`:
the stage id it stopped in, one plain sentence, the Zone, Assembly or item it stopped at when known
(`{"kind", "name"}`, else null), and the full detail for the report. `run_exporter` returns that as a
failed `ExporterOutput`; any other exception, or a return that is not an `ExporterOutput`, becomes the
same with stage `unknown`, with the formatted traceback when there is one. An option the exporter does not accept, or
input that is not JSON, is the caller's defect and still raises before the exporter runs.

A `runtime.translate` payload may name a registered `exporter`. The page sends the translation
(`entry.export_report_json`) as `runtime.translation` first; when the result is publishable it then runs
that exporter on the canonical HBJSON in the same session (`entry.export_file_json`) and sends its answer as
its own `runtime.exported` message, so the host's export task shows the conversion as the `converting` stage:
`{name, format, suffix, state: "complete", content_base64, findings, software}` or
`{name, format, suffix, state: "failed", failure: {stage, message, subject, detail}}`. `software` names what
wrote the file (`PHX 2.1.117, honeybee-ph 2.0.27`). A name nothing registers is a failure at stage `unknown`,
and so is an answer that does not serialize or a runtime that fails around the exporter. Nothing the exporter
does changes or fails the result, so the canonical HBJSON/report pair stands. Unlike the
translation's own failure report, which carries class and frames only, `message` and `subject` can
name Model content and `detail` carries the exception text and traceback: they are meant for the
user's panel and export report, so the host must not log them.

Two exporters are registered, and both convert through PHX: METr (`metr_exporter.py`, name `metr`, suffix
`.metr.json`) and WUFI-Passive (`wufi_exporter.py`, name `wufi`, suffix `.wufi.xml`). `phx_exporter.py` holds what
they share: the stages `read_hbjson` (`read_HBJSON_file.convert_hbjson_dict_to_hb_model`) and `build_project`
(`create_project.convert_hb_model_to_PhxProject`, with each Building Segment shading the others), and the failure
report, so the two files describe the same building and fail alike. Each adds its own last stage: `write_metr`
(`metr_builder.generate_metr_json_text`), and `write_wufi`, which splits cooling of 200 kW or more over several
systems (`_bug_fixes.split_cooling_into_multiple_systems`), as PHX's own command does for WUFI-Passive, and writes
the XML (`xml_builder.generate_WUFI_XML_from_object`). The XML names no encoding, so it is read as the UTF-8 it is
written in. PHX 2.1.117 strips XML 1.0 forbidden control characters from names in `xml_builder`, and `write_wufi`
still guards the serialized XML with `ControlCharacterInName` so invalid XML is refused rather than written. The WUFI-Passive exporter needs no wheel the METr one does not. The failure subject is the innermost traceback frame's
honeybee or PHX Room, Zone, construction, Face or Aperture, by display name; it does not read the
exception's arguments, since PHX's `KeyError` names a missing field as often as an item. Its detail
opens with the PHX and honeybee-ph versions read from the unpacked wheels' metadata and is cut at
50,000 characters. A runtime without PHX fails at `read_hbjson` and says so.

The [METr export packet](../planning/archive/metr-export/README.md) records PHX integration and the
consumer acceptance of 2026-12-05. Use the [PHX runtime proof](../planning/archive/phase-00-foundation/evidence/spike-phx.md)
when evaluating wheel dependencies. Measure any added payload against the manifest budget.

## The library provider seam

The implemented library foundation supplies the file/folder provider, session catalogs, resolution
and guarded copy. The feature that owns a definition registers its kind adapter. The SKP owns
each editable copy. Users choose their providers and configure any connection address.

A registered provider factory is called with the published registry and returns configured
provider instances. Each
instance answers `id`, `provider_kind`, `label`, `kinds`, `list(kind)` and `freshness`. It receives
neither a Model nor a handler request. A list returns an immutable `Library::Provider::Batch` with
complete row snapshots, structured warnings and unavailable-kind identities. Provider metadata
contains configured ids and labels. Private paths stay in per-machine `Library::Setup`, stored as
one base64 JSON value in SketchUp defaults, and inside the provider that reads them. Provider
exceptions become code-only public failures; their text and causes do not enter results.

The file provider reads the neutral envelope in [LIBRARY_FILE_FORMAT.md](../docs/LIBRARY_FILE_FORMAT.md).
A registered file format (`feature.library_file_format`) reads another kind of file, such as a saved
PH-Navigator project, into that envelope in memory before the same checks.
It loads a single file or the immediate JSON files of a folder, with implemented bounds of 32 MiB
per file, 64 MiB aggregate and 20,000 rows. Offline tests cover each limit and one above it. Admission validates wire schemas and omits
undeclared fields before publishing a generation. Duplicate record ids withhold the affected
library and kind rather than selecting a winner.

Catalogs live only on the ModelSession, keyed by configured provider and wire kind. A successful
refresh publishes an immutable generation. Failure retains the prior generation with failure state
and age. Setup changes invalidate the affected provider ids across open sessions, including removal
and re-addition. Public reads never copy records or open a dialog. The providers query is
`ph_composer.library.providers`; its snapshot section has the distinct global id
`ph_composer.library.provider_catalogs`.

Kind owners register pure wire mapping, reverse mapping and versioned fingerprints, plus schema-
validated callbacks for local projection, create, replacement and optional assignment. The neutral
coordinator names no feature or assignment field. Local projection is read-only, but can see staged
records through its owner-bound projected engine. Mutation callbacks share the caller's proposal;
input, result or ownership failures poison that proposal even if contributor code rescues them.
Trusted Ruby callbacks still obey the normal host-write contract; this is not a Ruby sandbox.

Resolution checks exact source identity before canonical local names and mapped values. Reviewed
replacement retains the local id and references, preserves metadata and unavailable extension
payloads, and requires the reviewed raw authored fields as guards. Copy plus assignment commits as
one native transaction. Preview and invoke recheck session revision and catalog generation. Their
first gesture timestamp is stable within that revision and excluded from semantic fingerprints.
The owning feature supplies one source-attribution report line per copied record without changing
HBJSON. The [panel-closed example](../tools/examples/library/materials_walkthrough.rb) exercises
load, preview, copy, retry and read-back.

Hosted providers declare contract version 2 ([EXTENSIBILITY.md](EXTENSIBILITY.md), "Hosted library
providers"). Core owns when things happen and the extension owns how: core keeps one connection object
per declaration for the process (`library/connection/manager.rb`), polls version 2 loads on one-shot
host timers like an export task (`library/connection/load.rb`), so no Ruby thread touches a Model,
and runs the use check before a copy stages a write (`library/connection/use.rb`). Core does no HTTP
and knows no sign-in mode, address or vendor. The OS credential store
(`library/connection/credential_store.rb`) is Fiddle on `Security.framework` on macOS, with one item per
SketchUp version because macOS lets only the program that added an item read it, and Credential Manager on Windows, which CI's Windows job writes, reads and deletes but
which has not run in SketchUp. No
credential, credential-bearing address or provider body reaches the HtmlDialog or a public result.
The Windows calls keep the UTF-16LE target and binary credential buffers live through the native call.
Both backends copy successful read results into Ruby and release the native allocation even if
conversion raises. Keychain reads request password data alone. Mutations that retrieve an item
reference release it after use.

## Errors

Every extension exception descends from one `Error` and is either a `UserError`, whose message is
written for the user and may be shown verbatim, or an `InternalError`, whose message is for the
log while the user sees a generic line. Feature code raises the most specific class once and never
rescues one class to re-raise another. A `rescue StandardError` belongs only at a boundary that
turns an exception into a message or a verdict: the panel callback, the command and context-menu
dispatcher, an observer callback, a task tick, or the Export run. A boundary that runs contributed code, whether
a handler, a step, a menu test, `install`, a provider or a host follow-up, rescues `CONTRIBUTED_ERRORS`
(`core/errors.rb`) instead, because an unimplemented method or a failed `require` is not a `StandardError`; cleanup
that must follow any exception goes in an `ensure`. `make lint-architecture` refuses `rescue StandardError` around a
call to a declaration's callable, and anywhere in the files it lists as `CONTRIBUTED_BOUNDARIES`: add a file there
when it reaches contributed code through a `yield` or another object. Input coercion goes through
`Coerce`, which raises a `UserError` naming the field.

## Help & Diagnostics

`shell/support_dialog.rb` owns a small HtmlDialog of its own (`html/support/`), opened from
Extensions > PH-Composer > Help and Diagnostics… (SketchUp strips `&` from menu titles), from the
panel footer, or from Get help on a failure
notice that carries `detail.incident` (`panel.support`). It needs no Model, no panel and no Python.
If its page cannot be built or does not report ready within five seconds, a native message box gives
the version, build, log folder and help address. It reads build, manifest and log health when it
opens and never writes the Model.

Both the panel footer and the Help & Diagnostics identity line use `core/build_identity.rb` to
identify the running installation. Both show the recorded build ID, Development build, or
Build unavailable. A recorded commit ending in `-dirty` marks the displayed build as dirty source.
The commit is available in a tooltip when recorded.

Help & Diagnostics, the support report and feedback context call a host supported when its version is in the
[one list](../docs/DEVELOPMENT.md#supported-sketchup-versions) and it runs on macOS. On any other SketchUp that loads
PH-Composer, Help & Diagnostics says that the host is not tested and names the tested ones. The oldest version in the
list is the compatibility floor.

A package's `build.json` also lists its shipped Ruby files, and the composition root loads only those
from the foundation directories (`BuildIdentity.foundation_files`). Installing over an older build
leaves the files it no longer ships ([measured](SKETCHUP_HOST_BEHAVIOR.md#installing-a-build)); the walk
skips them and remembers them once, at load. Help & Diagnostics then shows a warning row, Files from an
older build, with the count, what to do (uninstall in Extension Manager, restart, install again) and
up to twenty plain relative paths, and the support report carries the same line. Nothing is shown when
none were skipped. A source checkout loads every file; a record without a valid list loads every file
and reports its build as unavailable.

`shell/support_report.rb` builds one plain-text capture: a header (report format 1, capture time,
version, build and commit, manifest, host, supported-host verdict, log health, the selected
incident, the included event range or the reason there is none, and what is never included),
then at most 256 KiB of the newest log lines, each rebuilt by `Diagnostics.sanitized` from the
fields and values the log accepts, each frame checked on its own. A read failure falls back to this
session's in-memory lines and says so; this session's lines that never reached the file are merged
in by time whatever the log's current health, and the merged history is bounded again. Lines that are not readable records are counted in the header,
never silently dropped. The capture is kept under its id: the page previews it, Copy copies the previewed text, and
Save writes the same capture's bytes through a temporary file renamed into place; a capture
replaced by Refresh is refused. Report a problem opens the public issue page only after the page
says the issue is public. Clear diagnostic history deletes the log and its archive and keeps saved
reports; a file it cannot delete is reported as not cleared and becomes the log's last storage
error, and clearing never reports a failing log as writing again. Any failed request whose outcome
carries `detail.incident` gets a notice with Get help unless its answer raised one of its own. Reopen panel closes and reopens the panel window; Reset display preferences writes each
display preference's default (`Preferences.reset_display`) and leaves libraries, approved
locations and agent tokens alone.

## Feedback

The header opens the form directly. The Extensions menu and Help & Diagnostics call
`Panel.open_feedback`, which queues a one-time `feedback.open` message if the panel needs to start.
Help & Diagnostics checks that the incident sent by its page still matches its current selection.
The panel uses that incident in a new or idle draft and keeps the user's fields. If a previously
previewed log uses an older incident, the form shows a fresh report before it can attach new bytes.

The feedback form uses shell messages independent of the Model session. `feedback.context` returns
allowlisted build and host details and, on request, a local `SupportReport` preview. `feedback.submit`
validates the draft and sends the previewed bytes only with consent and a current capture ID. Ruby
uses `Sketchup::Http::Request` for the HTTPS POST to `feedback.bldgtyp.com/v1/submit`, with separate
256 KiB report and 320 KiB encoded-body limits and a 15-second timeout. `feedback.cancel` detaches the
pending attempt. The relay can still deliver a request it has already accepted. The explicit
`feedback.mailto` fallback opens the email app from Ruby. The page keeps the draft in memory.

## Panel protocol

`shell/panel_messages.rb` declares every message
between the page and Ruby, with the payload keys each carries: `panel.ready`, `panel.diagnostic`,
`panel.support`, `panel.undo`, `panel.redo` (the platform Undo and Redo shortcuts in the panel, stepping
SketchUp's own Undo for the shown Model unless a text field being edited has focus), `panel.focus` (the
panel's window gained focus; since closing the active document fires no callback, the host then brings the
panel to the active Model, or to a snapshot of no Model, as it also does on any request once no Model is
active), `panel.visibility` (the page reports `state` as `hidden` or `visible`),
`panel.setup_entries` and `panel.setup_open` (the Setup view's entries, and running one by name:
`shell/setup_entries.rb`), `action.invoke`, `action.status`, `view.invoke`, `setup.invoke`, `query.invoke`, `file_export.invoke`, `preferences.set` and the shell's Export command (`export.start`,
`export.preflight`, `export.status`, `export.cancel`, `export.latest`) inbound, along with `panel.resync`
for a missed publication and the [feedback requests](#feedback). Ruby sends `panel.snapshot`, `panel.delta`,
`action.result`, `view.result`, `setup.result`, `query.result`, `file_export.result`,
`preferences.result`, `export.result`, `panel.notice`, `panel.setup`, `panel.navigate` (a native route's
request to show the page where an owner's operations are worked on, with an intent: `Panel.open_at`),
`panel.failure` and replies for feedback outbound. Ruby refuses an inbound type or payload key the table does not declare and answers with
`panel.failure`; it refuses to publish an undeclared outbound key. `tests/ruby/panel_messages_test.rb`
reads the page sources and fails when the page sends or handles a type the table does not declare.

SketchUp does not announce every change of the active Model ([measured cases](SKETCHUP_HOST_BEHAVIOR.md#observers-and-edit-contexts)).
While a Model is open, `session/active_model_watch.rb` compares the active Model with the last one reported, every
0.25 s, and reports a difference the way `AppObserver#onActivateModel` does (`Sessions.activated`). The panel and
every `model_activated` subscriber hear it, with the panel open or closed. A tick with no difference reads the
active Model and compares it; only when none is active does it ask the sessions whether a Model is still open.

Each dialog orders its snapshots and deltas with a presentation sequence. Model revision still
admits actions, and can stay the same across several selection updates. A delta names the Model
session, current revision, edit path, base sequence and replacement section outcomes. The page
merges it only into the matching publication, preserving omitted outcomes and current pane state.
A sliced background refresh after an edit or save assembles all sections at one verified Model
state. With a delivered base for the same Model, path, header and registrations, it can
send an authoritative delta. That delta carries new or changed section outcomes and one splice per
opted-in row list with equal surrounding rows and unchanged companion fields. The page restores
complete outcomes, using the current revision for the omitted and spliced outcomes. Outcomes with
a different revision stamp travel in full. The base is the last delivered set of detached outcomes
for this dialog, including ordinary context deltas. A discarded build sent nothing, so that set stays
the base and the next update skips the sequence reserved for the discarded one. A delivery that may
have failed ends the base, and so does a requested replacement as soon as it starts.
A forward gap requests one replacement snapshot while the page keeps displaying its last complete
state. A row splice that cannot be applied requests the same recovery and leaves the displayed state
intact. Recovery stays active until a replacement reaches the latest sequence observed during the
gap. After the request recovery interval, a later update or window focus can ask again.
Replacements serve startup, Model switches and resync. A delivery that raised, Save As or changed
registrations also require a complete replacement. A Model switch clears the previous Model's page
state and its waiting command results.

A completed view or setup command publishes the sections its generations invalidated, including
sections marked to read on every publication. An action or status request waits for an authoritative
publication. Its section reads run in background turns and use the same compact delivery as a native
edit when a compatible base exists. The result carries the sequence of the publication it follows.
That sequence also covers commands that leave the Model revision unchanged and a retained outcome
whose revision predates the current Model. If the page missed the publication, it holds the result
and requests a replacement through `panel.resync`. It applies the result after a usable publication
with that sequence or a later one for the same Model. The host and page each bound their waiting
results to 64. A new page or Model replacement clears obsolete replies.

A `run` request unanswered after 20 seconds (`html/request.js`) stays pending
and raises a warning. For an action the warning offers Check status, which sends `action.status`
with the original request id (a transport may add `expected_revision`; status ignores it).
`shell/panel_requests.rb` keeps the shown page's last 64 action request ids per session with their
sequence and forgets them all when a page reports ready, since a new page numbers its ids from the
start. After the current publication, Ruby answers that request's own `action.result`: its waiting
outcome if already known, or the retained outcome (CONTRACTS, "Retries");
`request.outcome_unavailable` with effect `unknown` once it has
expired, or for a missing id after any id was dropped to keep the map bounded; or
`request.not_received` with effect `none` for an id this page never sent while every id is held.
Page messages arrive in order, so such an id was never received. Nothing is sent again. Any other
request offers only Stop waiting: the channel answers it itself as failed with effect `unknown`
(`request.abandoned`, a page-only code), which its owner consumes like any result, so a form
settles; the host's late answer is ignored. These ways out sit in their own
bar, one row per unanswered request, apart from the single notice slot, so no other notice and no
dismissal removes them; each acts only on the request that raised it and goes when that request
settles. The bar and the notice show inside an open modal form, where the page behind cannot be
reached: both sit in one holder pinned under the form's footer, so they stay on screen while the
form scrolls (`messageHost` in `panel.js`).
The Export tab sends each `export.*` message on a channel of its own, so a lost reply there has the
same way out: Check again repeats a check that was not answered, and a start, status or cancel that
was not answered makes the tab read the latest task again. While one is unanswered the section renders
behind another tab (`renderWhenHidden`), only to settle it.

Features add no transport types. A feature's panel request is `action.invoke` naming a registered
action, a viewport-state request is `view.invoke` naming a registered view command, a session- or
machine-state request is `setup.invoke` naming a registered setup command, and its
panel data is a registered snapshot section ([CONTRACTS.md](CONTRACTS.md), "Registration" and "Public interface").

## Panel

The panel is one client of `PhComposer::API`, not the owner of any Model behavior ([CONTRACTS.md](CONTRACTS.md), "Public interface").
`shell/panel.rb` owns the dialog and nothing else a feature reaches:

- It shows the active Model. For each session it shows it connects once with its own caller
  handle and gives the panel's mutations their own sequence numbers ([Retries](CONTRACTS.md#retries)). The
  page's request ids only correlate a result with the view that asked.
- `action.invoke` carries the session the page showed and the revision it last rendered. An action
  for a session the panel no longer shows is refused as `session.inactive` with nothing written.
  The result is published after the authoritative snapshot ([Revisions and transactions](CONTRACTS.md#revisions-transactions-and-host-execution)).
- The page loads from the shipped file with `set_file`. Requests and their replies belong to
  that dialog, even if another dialog opens during a request. The panel refreshes the shown Model's
  snapshot after committed changes, Undo, Redo, an edit-path change and activation, through the
  session's coalesced timer.
- Both full panel snapshots carry the installation's `product`, `version` and `build` header fields,
  including when no Model is active. The `build` object holds the recorded `build` and `commit`
  values. The page formats them for display.
- Every shipped page (the panel, Agent Access, Help & Diagnostics, the runtime page and the offline
  help) declares a `Content-Security-Policy` meta, with `tests/js/page_csp_test.js` holding each page to its
  policy: no inline script or event handler, and only the extension's own files. The panel and its two
  dialogs reach no network. For Check for updates, Ruby sends one GET to the fixed address
  `https://ph-composer.com/latest.json` with no identifier, Model data, installed version or headers of
  its own, cancels it after 15 seconds, and opens only the addresses in `shell/update_check.rb`. Download and Release notes
  open the version that was checked, so a build published since is never fetched unchecked. The
  file's `oldest_sketchup` is the oldest version the published build supports. In an older SketchUp the check names
  that build and does not offer it. A missing or malformed value is ignored.
  [Feedback](#feedback) also sends through Ruby. The runtime page reaches only its own loopback asset
  server and allows `'unsafe-eval'` for Pyodide. The outline map
  (`html/outline_map.js`) loads no map tiles: its borders ship as a generated panel module
  (`html/map_borders.js`, public-domain Natural Earth data,
  built by `tools/map_data/`) and draw as SVG. A page starts from `html/boot.js`, which names the
  entry module on `<body data-phc-entry>`. Inline styles are allowed on the panel, because a blocked
  run's report shows in a `srcdoc` frame that inherits the panel's policy, and on the generated help
  page; nowhere else. The panel reports a blocked load as `panel_csp_violation`. Ruby's
  `execute_script` runs under the policy; a script element it creates is held to it like any other
  (host gate in [SKETCHUP_HOST_BEHAVIOR.md](SKETCHUP_HOST_BEHAVIOR.md)).
- A session notice reaches the open panel once it shows that session and otherwise waits in the
  bounded outbox. A native route waits for a usable snapshot of its current session and follows
  that session's waiting notices. The latest route can replace a pending one while notices are
  being delivered. Only a user command opens or raises the panel.
- A development composition entry may add a script the page runs after the kit starts
  (`Panel.add_development_script`). Shipping features declare their modules under
  `html/features/<feature>/` ([EXTENSIBILITY.md](EXTENSIBILITY.md), "Organization and dependencies").

The page:

1. `html/panel.js` keeps one state: the last snapshot, the active tab, the latest correlated action
   result and one notice. The display preferences the host has not yet confirmed are the page's own
   bookkeeping beside it, not shown state.
2. `receive(envelope)` folds each message into that state; a result or notice for another session
   is not painted, and a snapshot for another Model drops the previous Model's result and notice.
3. A message that changes the state or the display profile re-renders global sections and sections
   mounted in the active pane once with `render(root, state, send)`, after the notice, unit toggle and
   tabs; hidden-pane sections skip same-session updates until shown (except during unanswered-request
   recovery, and when an `action.result` must reach the pane that sent it). One that changes neither
   (a confirmed preference, a result for another session) renders nothing. A section that throws is
   logged and the others still paint. Tab changes only toggle panes and send nothing. The panel is the
   one owner of the repaint a display preference change needs: a section does not subscribe to the
   preference store to repaint the panel, and only components that patch their own nodes (record edits,
   unit fields) subscribe.
4. `panel.section(name, render, { pane })` registers a section. A section whose mount node is not in
   the page is created in its pane, so a feature adds one without editing `index.html`. A section
   owns its local drafts and resets them when `state.session` changes, and patches its nodes
   rather than re-parenting them: moving a focused input takes the user's focus. A unit field
   commits on blur only while its input is still in the page, and a disposed field never commits,
   so a repaint or a Model switch cannot send a half-typed draft.
   `panel.navigate(tab, intent)` opens another tab from a control: it goes through the same
   navigation guards as a tab click, then calls `onNavigate(root, intent)` on each section of that
   pane that passed one to `panel.section`, such as the Library opening at one kind.
5. A refusal or failure stays on screen as a warning or error notice until dismissed; information
   fades on the next interaction. Notices float over the panes and never reflow them.

Each panel file is one `PhComposerUI.define(name, dependencies, factory)` call, named by its path
under `html/`. `PhComposerUI.start()` builds the modules in dependency order and throws on a missing
or cyclic dependency. The script lists of `index.html` and the development preview are generated
from those declarations (`make panel-manifest`), and `make ci` fails while either is stale.

Every correlated panel action goes through `html/request.js`: `request.channel(session, send,
label)`; `run(action, params, { onDone, onFail })` is single flight and pending before the message
leaves, and `consume(state)` settles the action-result slot for that request once; `send` never
refuses, for views that keep several requests in flight. Record forms are `record_form.js` specs,
snapshot reads go through `snapshot.js`, and unit descriptors for stored fields are `fields.js`. The
record table and inventory controls (`table.js`, `table.css`, `view_controls.js`) are shared
panel components. The owning screen handles inline drafts.

The panel targets Chromium 137 and ES2025 syntax. ESLint checks the syntax and the declared globals
(stripping browser, DOM, timer, and `sketchup` globals on `*.pure.js`), while `make panel-manifest-check`
forbids `*.pure` modules from depending on DOM/UI/host modules.
`tsconfig.json` and `types/` (`types/panel-contracts.d.ts` and the manifest-generated
`types/panel-modules.d.ts`) provide dev-only `tsc --noEmit` checking (`make typecheck-js`) over
opted-in `// @ts-check` panel files and the Ruby-to-JS message boundary; nothing under `types/` or
`node_modules/` enters `dist/ph_composer.rbz`.
`tools/ui-preview/feature_map.json` maps every user-facing tab, subtab, and dialog to its owning JS
modules, Ruby operations, and Playwright checks (verified offline by `tests/ruby/feature_map_test.rb` and
`tests/js/feature_map_test.js` in `make ci`), and `make ui-fuzz` (`tools/ui-preview/fuzz_checks.cjs`)
exercises seeded random-walk UI interactions and Escape/blur teardown on `ui-preview` (separate from `make ci`).

### Clipboard keys

SketchUp 2027 does not pass Command-A, C, X and V to a page. `html/clipboard_keys.js` does their work in the panel,
Agent Access and Help & Diagnostics, and `shell/clipboard_keys.rb` reads the clipboard for a paste. These rules
hold together ([check in Chromium](../tools/ui-preview/clipboard_keys_checks.cjs)):

- A native event wins. The page waits 50 ms for one, and drops a native paste that comes after its own. There is no
  version test. Off macOS Ruby offers no callback, so the page does nothing.
- Ruby answers one window's callback, only within two seconds of a key press on the computer, with plain text of
  1 MB or less. It sends the text to `clipboard_keys` and nowhere else. `PhComposerUI` and its modules cannot be replaced.
- The module takes an answer only for a paste key it saw as a trusted event, within two seconds, while the same field
  has the focus and is unchanged. Any other key drops the paste. A script that calls the callback itself gets
  nothing. Ruby cannot tell which key was pressed, so this rule rests on the page, whose policy keeps other scripts out.
- A table cell at rest is read-only, and takes a paste when its grid would (`phcTakesPaste`). No other read-only
  field takes one.
- Copy and cut leave a password field alone, and any field marked `data-phc-secret`. Mark a new field that shows a
  secret.
- The page's `paste` listeners see the text first. What is left goes in as typed text, so it keeps the field's length
  limit, `input` events and undo.

A new window calls `ClipboardKeys.attach(dialog)` in Ruby and `clipboardKeys.listen()` when its page is ready.

### Panel interaction performance

SketchUp observers, UI timers and synchronous snapshot queries share the host's main
thread with native input. A zero-delay timer can run between the two clicks of a
double-click. It combines work already pending. Its callback still needs a small cost
even when the gesture produces a selection, a commit and an edit-path change. Keep
observer callbacks bounded, preserve native events and revision bookkeeping, and
limit the refresh they request to the data the event can affect. Use the existing
[revision and retry contracts](CONTRACTS.md#revisions-transactions-and-host-execution)
for mutation admission regardless of panel refresh timing.

A panel refresh has three costs to measure separately: querying and building the
Ruby snapshot, sending it to Chromium, and reducing state and rendering in the page.
Native selection and navigation should not need unchanged whole-Model inventories.
Review [query costs at registration](EXTENSIBILITY.md#snapshot-section-work), including
nested reads, before adding work to the interaction path. Repainting a pane also has
state consequences. Preserve correlated results, drafts, inspector choices and focus
when reducing render work.

In SketchUp 26.1.188 on macOS, `visibilitychange` reports native minimization and restoration. In 27.0.300
the page never reports hidden. The page also reports its initial state after `panel.ready` and repeats a
`visible` signal on focus while visible. Ordinary delivery applies until a dialog reports hidden, whatever
the build. A hidden dialog defers background publication before the
snapshot build. Model events, revision checks and explicit snapshots keep running. Results waiting
on a hidden panel's data can follow an explicit usable snapshot or its refresh on restore.

On restore, the page retries an unanswered resync before reporting it is visible, even if the
usual retry interval is still running. Focus and visibility share that transition, so either can
report it first. A usable full reply can cover the deferred work. Otherwise one coalesced callback
reads the active Model and folds in any refresh already queued. The same session uses its section
generations unless resync is still pending. Another active Model gets a replacement snapshot, and
a closed last Model gets the empty snapshot. Focus during delivery to the same Model uses the
in-progress publication. A detach during delivery waits to see whether the replacement succeeded.
A failed or busy catch-up remains pending for a later refresh or focus. Closing the dialog discards
its queued presentation callbacks. See [measured panel behavior](SKETCHUP_HOST_BEHAVIOR.md#the-panels-embedded-browser)
and [the development benchmark](../docs/DEVELOPMENT.md#profile-interaction-latency).

A background replacement for the displayed Model builds across main-thread timer turns.
Each pass shares a validated query cache. Each turn has a soft 40 ms target. Large inventory
reads check the elapsed time after native calls have returned. Nested dependency reads check
cancellation and return to the caller's stack before the next budget yield.

Ordinary selection and session refreshes can join the reserved publication while the Model
state is current. The build keeps the completed Model-only sections and rereads sections
whose declared inputs changed. Always-read and undeclared sections also run again during
this pass. The panel sends one coherent result after those reads pass the current-state check.

A pure record mutation advances per-kind generations. A proposal containing only scoped
`ModelSettings` steps advances dictionary tags in those same counters. Other steps advance
`:model`. The build observes section inputs through `SnapshotReads`, including cached nested
queries. With `:model` unchanged, a record or settings refresh rereads matching sections,
sections owned by changed record kinds unless explicitly opted out, and context-dirty sections.
Untracked calls, scope changes, incomplete outcomes and always-read or undeclared sections
retain the `:all` fallback. See [snapshot section work](EXTENSIBILITY.md#snapshot-section-work).

A queue of completed or refused actions with effect `none` at the current revision may carry
forward a compatible, current authoritative base. Always-read and untracked sections still run.
Both paths stamp carried outcomes with the current revision and deliver the authoritative
`panel.delta` and any `row_splices` before the action results.

A changed Model generation or revision, a hidden dialog or an explicit resync can discard
the build and its cached reads. The native navigation queue and waiting command results follow
the current reserved presentation. Initial publication, replacement on Model activation and
a requested resync still build synchronously.

Changes that arrive faster than a build completes would discard every build and hold back each
result with it. The wait has a limit (`PanelDiscardClock::LIMIT_SECONDS`). It starts when a build
is discarded while a command result is waiting, or after an action changed the Model, whichever
client sent it. The first replacement reserved past the limit reads every section in one main-thread
turn, so nothing can come between its reads. It waits while the session has deferred work, which
needs a timer to settle. A usable publication, a hidden dialog, another Model and that long turn
itself each end the wait. A build that nothing discards keeps its 40 ms turns however long it takes.
So do builds that native edits, and the repairs that follow them, discard while no result waits: a
person drawing in a large Model would meet the long turn during a gesture.

On the proving host, native Line commits while the tool is drawing keep the current
coherent panel state through a 300 ms quiet interval. Each new Line commit restarts that
interval. The scheduled background build uses the revision after the latest commit. Native
transactions and required request replies keep their existing paths.

Native autosave uses the host save callbacks. Post-save advances the panel's Model-data
generation and queues a background replacement. A pure gesture benchmark records that
save as a separate workload when the two overlap. See the
[native acceptance evidence](../planning/archive/panel-interaction-latency.md#p5-final-native-acceptance).

## Display units

- Use SI for stored domain quantities, library data and calculations. Convert for display and input.
- Stored fields stay in their canonical SI unit, named by the field. The SI/IP display preference
  changes presentation and the unit assumed for unsuffixed input only; it never dirties the SKP,
  adds an Undo step or touches `UnitsOptions`.
- Parse and format panel values through `html/units.js`. A native dialog such as `UI.inputbox`
  shows a value with `Units.format` and reads a
  number back with `Units.from_display` (`core/units.rb`); it accepts a plain number in the display unit.
- The first keystroke or paste fixes a draft's starting profile, so a switch never reinterprets
  text already typed.
- The preference lives in `Sketchup.write_default` (`shell/preferences.rb`), never in page storage.
  Each saved units write, from the panel or Reset display preferences, runs the
  `Preferences.on_units_change` subscribers; the Colour-by service uses it to repaint the viewports whose
  HUD formats quantities as it draws. A subscriber that raises is logged and the write stands.
  A dimension scope's formats are one base64 JSON value, because SketchUp 26.1 reads back a stored
  string containing a double quote as nil. A dimension scope is a dotted name under its feature's
  id; a scope never chosen takes the system default (mm in SI, decimal inches in IP).
- A preference write succeeds only when `write_default` returns true and the value reads back;
  otherwise the panel shows the refusal, never "saved". A stored map this version cannot read,
  damaged or written by a later version, refuses the change and is left as stored. Changing one
  scope keeps every other stored entry, recognized or not. Colour-by stays on when its choice
  cannot be remembered; the failure is logged.
- Ruby never formats a unit-bearing value for the panel. It sends message parts with canonical
  values and the panel formats them. The Export report captures the preference once when the run
  starts; HBJSON stays SI. Ruby report quantities include `volume` (canonical m³, displayed as
  ft³ in IP, two decimals) and `airflow` (canonical m³/h, displayed as cfm in IP, one decimal),
  agreeing with the panel through `tests/support/units_vectors.json`.

## Files on Windows

`core/host_files.rb` holds the rules every module that writes a file shares. They were measured with Ruby 3.4.9 on
Windows Server 2025 on 2026-12-30, and CI's [Windows job](../docs/DEVELOPMENT.md#the-windows-job) repeats the
checks. PH-Composer has not been run in SketchUp on Windows.

| Windows, as measured | Rule |
| --- | --- |
| A file opened for writing without `File::BINARY` gets CRLF for each line end, so a byte check of an HBJSON fails | Open a new file with `HostFiles::NEW_FILE` |
| Renaming over, renaming away or deleting a file another handle has open raises `Errno::EACCES`. Opening the reader with `File::SHARE_DELETE` does not make a rename over it work | Wrap the call in `HostFiles.wait_while_held`, which tries again for at most 1 s. SketchUp waits with it, so never raise the limit without a measurement. With a second process reading without pause, 810 replacements each succeeded within 0.23 s |
| A read can fail the same way while the file is being replaced: about 1 in 700 with a writer replacing it without pause, never more than 2 in a row | The settings file's read waits at most 0.1 s |
| A path of 260 characters or more raises `Errno::ENOENT` unless the computer and the program both opt in to long paths | The export names the reason after a failure. It does not refuse beforehand, because a computer set up for long paths takes them |
| `Dir.glob` reads `\` as an escape and finds nothing | Match names from `Dir.children` |
| `File.dirname("Z:/")` is `Z:/`, so a walk up from a drive that is gone never reaches `/` | Stop when a folder is its own parent |
| `File.realpath` keeps the case it was given, although `Phius` and `PHIUS` are one folder | Compare paths in one case |
| A command such as `/usr/bin/defaults` runs `\usr\bin\defaults.exe` from the current drive, where another user can put one | Never start a macOS command without a platform check |

Windows ignores the POSIX modes given to a new file or folder. Its access rules come from the folder it is in.
`fsync` on a file works. Nothing here calls it on a folder.

## This computer's settings file

- `shell/computer_settings.rb` keeps PH-Composer's own per-computer settings in one JSON file outside
  SketchUp's versioned folders, so every SketchUp version and every reinstall of the extension reads the
  same file. On macOS it is `~/Library/Application Support/PH-Composer/settings.json`. On Windows it is
  `PH-Composer\settings.json` in the user's roaming application data folder. `Sketchup.write_default`
  is not used for it: that store is named for the SketchUp version
  ([measured host behavior](SKETCHUP_HOST_BEHAVIOR.md#saving-dialogs-and-the-panel)). Display
  preferences, the Library's setup, approved locations and agent tokens stay where they are.
- The file holds one section per feature id (shape in [CONTRACTS](CONTRACTS.md#this-computers-settings-file)).
  A feature reads its section and changes it through `write(section) { |values| ... }`; the service
  names no feature, and the owning feature maps a `Refused` reason to its own code. Climate's climate
  data folders are the only section today.
- A write holds an exclusive lock on the sibling `settings.lock`, waiting at most two seconds, while it
  re-reads the file, changes one section, writes a sibling file and renames it into place. Two
  SketchUp processes writing different sections lose neither; a write cut short leaves the old file,
  and the next write clears the copy it left. On macOS the folder is owner-only and the file owner-readable;
  on Windows both take the access rules of the roaming folder.
- A file that cannot be read, is over 256 KiB, or was written by a later schema version is left as
  stored: reads report it and writes refuse. A read never creates the folder or the file.
- Windows names the roaming folder in `APPDATA`. A share is accepted, but a folder that an administrator
  redirected has not been tested. When the variable is missing or relative, or the folder is not there now, the service is unavailable and nothing is guessed: another folder
  would hide the user's settings or start a second file. The Windows branch is written and tested offline and
  has not run in SketchUp.

## Rules for later features

- **One folder.** `features/<name>/`, listed by hand in the composition root's `FEATURES`. Outside
  that registration, shared orchestration names no feature, and features name no other feature's
  internals. A capability the foundation itself provides and no feature owns (`RecordQueries`,
  `ColourBy`) registers through `FOUNDATION_FEATURES` with the same `install` interface.
- **One `install`.** Every registration happens there: record kinds, queries, actions, snapshot
  sections, host-event subscriptions, the export contributor. There are no feature flags and no
  inbound panel handlers: a feature that is not composed is absent, and the panel reaches a
  feature only through its registered actions and sections.
- **One namespace.** Every declared name starts with the feature's id (`<feature>.<verb>`),
  defined in `install` with its parameter and result schemas and confirmation policy.
- **Per-Model state** is one object from `session.feature_state(:name)`.
- **Host events** arrive by subscription from `install`; observers are for external geometry
  changes only. Plugin-owned data changes through direct Model operations.
- **`core/`** holds what more than one feature needs and no feature owns: the record engine,
  dictionaries, JSON and geometry primitives, units, model operations.
- **Value objects at the boundaries.** A record is normalized by its schema on the way in and
  projected to named keys on the way out.
- **Two languages, one contract.** Anything Ruby sends to the shipped Python is pinned by a
  fixture both sides read, so a key renamed on one side fails on the other.
- **The panel** is a module graph. A feature's section registers itself with `panel.section`,
  reads its snapshot section through `snapshot.js` and sends correlated actions through
  `request.js`. Cross-feature navigation is designed with the first feature that needs it.
- **Geometry first, then action.** The default interaction is: the user selects geometry, then
  chooses the action, which applies to that selection (a right-click item, a panel action). Each
  attribute (face type, boundary condition, Assembly, Zone fields) is set on its own. A modal
  action-first tool (paint, place) is a secondary route, and it becomes the primary one only when a
  feature's plan records the user workflow that calls for it.

## Durable delivery rules

- A mutation ends with `session.changed(:feature)`. Nothing else rebaselines the reconciler or
  refreshes the panel, and feature code never references `Panel`; background failures reach the
  user through `session.notice`.
- A notice never opens the panel: it shows in an open panel that shows its Model and otherwise
  waits for the panel to show that Model. State a user must act on belongs in the snapshot, where
  the panel shows it whenever it opens.
- A user-triggered operation is an action, defined in the feature's `install`. Toolbar, menu,
  context menu and panel buttons all run actions through `Actions.run`, which owns coercion,
  confirmation, error mapping and the post-action `session.changed`, and answers every run with one
  `Outcome`. Business methods contain no `UI` calls.
- Data the panel needs on demand rather than on every Model change is a read-only action the
  panel calls. Never `Panel.publish` from an action body: the message is lost when the panel is
  closed or reloads, and it puts transport in feature code.
- A validation rule is one row in a rules table with a severity, and the Export gate blocks on
  blocking findings only. Never add a second data scan for a new panel or report.
- Add a field as one line in the entity's schema, typed. Optional fields need no migration when an
  older Model can represent absence; introduce a migration only when a stored meaning changes.
- Test direct and nested placements, repeated definitions, Undo/Redo, save and reopen,
  active-path export, and error recovery. A happy path at Model root is not enough.

### A definition record, end to end

Attached zones are the implemented definition-record example
(`features/zones/faces/attached_zone.rb` and its declarations). Materials and Assemblies follow
this foundation when their feature lands.

- **Storage.** `Records::RecordKind` defaults to `DictionaryStore`, one Model dictionary named
  `ph_composer.records.<kind id>`, one JSON string per id. Registration adds the dictionary to
  the export attribute guard. Reads reject invalid JSON, unknown fields and a different exact
  `schema_version`; they never repair a record.
- **Schema.** `Records::Field` carries a JSON Schema, including nested object/array shapes, and
  whether the field is required. `Records::Reference` declares typed ids. Top-level references
  can be fields; nested references are supplied with `RecordKind`'s `references:` argument,
  using a dotted key and `[]` for array traversal. Registration checks the path against the
  values schema. Ids use a kind prefix and twelve random alphanumeric characters. There is no
  automatic common name/notes/source/timestamp field set or per-kind migration machinery.
- **Metadata.** `user_data` and `extension_data` are reserved engine fields. Ordinary edits
  preserve unrelated metadata and unavailable extension payloads. A nested object with its own map
  is a `Records::Part`; `ph_composer.records.update_metadata` is the one write route for a catalog
  record's or part's map, and each entity owner has one `update_metadata` action. The
  [user data guide](../docs/USER_DATA.md) maps every entity to its storage and export. Provenance is an optional
  feature-declared field, validated by that feature; the foundation does not interpret it.
- **Commands and Undo.** A registered action reads through its request's engine and proposes
  creates, updates or deletes into `Operations::Proposal`. Dispatch validates the proposal and
  opens its one native operation. Updates carry `expected_values` keyed by stored field name;
  a mismatch refuses the whole proposal. A definition owner calls
  `request.retarget_references(kind, from:, to:)` without naming its referrers. Registered
  referrers add steps to that same proposal and return typed final entity occurrences for the
  incoming-reference check. Any refusal poisons the whole proposal even if a caller rescues it.
- **Panel.** Shared table, view controls and anchored bubbles present detached snapshots.
  `record_edits` is configured with an action and field list, sends `values` and
  `expected_values`, and preserves refused drafts. It confirms an edit against both its
  correlated outcome and the authoritative snapshot. An owner opts into `cancelControl`, a visible
  Cancel on a draft that needs one, and `refusalText(outcome)`, its own words for a refusal.
  Peer subtabs share one navigation module.
- **Export.** A feature declares its versioned extraction contributor and the metadata keys it
  permits in HBJSON. Its Python section is explicitly composed with declared requirements.
  Export reads the authored records; it never repairs or substitutes for missing definitions.

### UI kit conventions

- `ui.pageHeader({ title, actions, primary, menu })` for the header every pane opens with: title, secondary
  actions, then the one filled primary action, with an overflow menu last, and no caption or count.
  `--page-gutter` in `base.css` is the one horizontal inset; a screen does not style its own heading
  or set its own page padding.
  `setTitle` renames it in place. A session that covers a work surface uses the same header, with
  Cancel as its action and Save as its primary.
- `Subtabs` reports a refused tab by name (`refused(reason, nextId)`) and a click on the shown tab
  (`reselected(id)`), so an owner whose surface is covered can leave that session the way its Cancel
  does. A focused field in the shown surface holds a switch while it holds an edit: never a search field,
  checkbox or radio, whose value already applies; while typed, for an owner that marks its field's entry
  (`field.typed`, which Enter, Escape and leaving end); otherwise while its value differs from the one it had
  when focus arrived or its last change applied.
- One floating notice, the panel's (`panel.notify`). A feature view does not build its own. An
  information notice fades on the next interaction and never blocks the control beneath it.
  `panel.notify(message, tone, action)` may carry `{ label, run }`, the way out on the notice itself
  (cancel the held draft); `panel.withdraw(message)` takes it down once it no longer holds, such as a
  refused tab change that has since gone through, and leaves a newer notice alone.
  `panel.outcomeText(translate, { owner })` lets a view restate a refused or failed outcome of its own
  request and returns a disposer; the host's message and code stay the contract. Each translator gets a detached copy and answers a string or null; one that throws or
  answers anything else is skipped and logged under its owner, so the result is always recorded and
  its requester settles.
- No refusal leaves a screen behind an invisible draft. A refused choice that wrote nothing returns
  to the Model's value and keeps its reason; a draft that is held (refused typed text, a conflict)
  shows a visible Cancel, and a guard notice blocked by it offers that Cancel too
  (`planning/archive/copied-zone-edit-refusal/`, D-4). A bulk change with any read-only target is
  refused whole, never narrowed to the writable part of the checked set (D-5).
- `RecordForm.required(label, control)` marks a field a record form waits for, and a disabled Create
  says why in the form's status line. New acts at once where the record draws something to work on;
  a record that is only numbers keeps a form.
- `panel.workedOn(prefix, tab)` and `panel.tabFor(owner)`, so a foundation screen such as Export can
  send the user to the tab a gap is looked into without naming a feature.
- A table action may start a group (`starts: true`), set apart by a hairline, for actions that act on
  something other than the row's record.
- One work surface per pane. A pane may place an inspector beside it for what the current tool or
  selection needs (`panel.section` with `region: "inspector"`), or carry those controls in a selection
  bar that floats over the bottom of the work surface (`selection_bar.js`), as Zones / Geometry does. Do
  not stack a second job under the work surface.
- A table column may declare header actions (`options.headerActions(field)`): a column menu
  (`column_menu.js`) for sort and value filters, and a Colour-by toggle (`sections/colour_by.js`
  `HeaderToggle`) bound to a mode or to a group modes declare. Header and row icons may show only on
  hover or focus; a state (a pressed toggle, an active filter, a checked box) stays visible at rest.
- `ui.ViewControls` for filtering, ordering (with a sort-direction toggle, or from column menus with
  `columnSort: true`) and grouping, with one Collapse all / Expand all icon toggle that collapses while
  anything is open and expands once everything is shut; filtering hides rows and never drops
  records, so drafts and expansion survive.
- `SourceCards` (the `source_cards` module's export) for a sidebar of subjects beside one pane, and
  `outlineMap` (`outline_map`'s) for a place on a map, which fetches nothing and leaves placing by keyboard to its owner's typed fields
  ([EXTENSIBILITY](EXTENSIBILITY.md#organization-and-dependencies)).
- `ui.Bubble` for non-modal editors anchored to a control: shared surface and pointer, viewport
  positioning, one active bubble, Escape, outside-click and scroll dismissal, focus return. A scroll event is
  delivered on the next frame, so a surface that closes on scroll calls `ui.openingFrame(control)` as it opens and
  re-places itself, instead of closing, while the test it returns is true (`late_scroll_checks.cjs`).
- `ui.focusKeeper(root, { isBusy, match, keyOf, find, fallback })` for surfaces that rebuild DOM (`replaceChildren`)
  or temporarily disable focused buttons while a host request runs (`dom.js`): captures focus inside `root` by live
  node or `data-focus-key`, holds the pending key across Chromium's deferred blur fixup while `isBusy()` is true,
  restores focus once enabled (or moves it to `fallback(key, node)` when the activated control intentionally
  disappears), and never steals focus if the user moved elsewhere or the surface is hidden.
- `ui.actionRow(cancel, primary, destructive)` for confirmation rows. Cancel on the left with an x;
  the primary action on the right with a check, or a trash icon and red treatment for deletion.
  Action-specific text (Apply, Create, Delete), never OK.
- App hover, focus and selection use the `--interaction-highlight` tokens. SVG drawing
  selection and drop targets use separate red `--drawing-highlight` tokens. Both token sets are
  defined once on `:root` in `base.css`; screen stylesheets use the tokens and never restate them.
- Reserve header action height before conditional buttons appear. Hover bubbles wait 450 ms and
  leaving cancels the pending open; clicks open immediately.
- Inline pending feedback stays out of row flow, because measured transient text changed row
  height and shifted layout.
- After installing frontend changes, reopen the HtmlDialog. Installation alone does not prove that
  an already open panel is running the new assets.

Before changing or reviewing an HtmlDialog screen, load the UI polish skill named in `AGENTS.md`.

## Fresh-process host loop

Loader metadata, Ruby constants, toolbar state, the panel document and the Pyodide worker can
survive a partial reload. For install and fresh-process verification, follow the
[development guide](../docs/DEVELOPMENT.md#test-in-sketchup) and the owning native case.
Record the exact host, build, fixture and edit path before testing. Keep private models and
raw captures under `_private/`.

## Common failure signatures

| Symptom | Likely cause | First action |
| --- | --- | --- |
| Old version, toolbar or behavior after `make install` | SketchUp retained the prior loader, constants, command objects or panel | Quit every SketchUp process and relaunch; confirm the version before retesting |
| `conformance_failed` after a Python change | Shipped Python changed without matching manifest hashes | Refresh the manifest, run the native Python tests and linters, then inspect the cause |
| `volume_moved` after switching editing context | The new active path was read before closing the previous Volume | Preserve the previous path and run the boundary reconciliation first |
| Nested output is translated or offset twice | Parent and child transforms were both applied at more than one layer | Trace one root-to-leaf path and prove each transform is accumulated once |
| The runtime refuses to start (`RuntimeManifest::Invalid` naming a file) or `make ci` fails `runtime-check` after an `html/` or `python/` edit | Manifest hashes no longer match the shipped assets | `make panel-manifest`, then `make runtime-manifest`, then `make ci` |
| Offline tests pass but the feature fails in SketchUp | Stub behavior, host lifecycle, CEF or Pyodide differs from the offline environment | Run the numbered real-host gate in a fresh process through the bridge |
| Every Volume reads `volume_moved` after reopening a saved file | The active path was changed inside `onPreSaveModel` | Never change the path or lock the open Volume during a save |
| A Volume stays unlocked after Escape | The commit callback arrived before the path-change callback and the baseline was rebaselined to nil | Queue the exit protection from the baseline in both callbacks |
| A panel row click does nothing from inside a Volume | SketchUp cannot select outside the open context | Close and protect the current Volume before selecting |
| The bridge `eval` returns but the deferred work has not run | UI timers cannot fire while the eval blocks the main thread | Read state in a later call |
| A Redo keystroke through System Events does nothing | The keystroke reached the panel dialog, which has no redo | Raise the document window by title, then send the keystroke; or `Sketchup.redo` |
