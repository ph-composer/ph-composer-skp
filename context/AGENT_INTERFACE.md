# External agent interface

The local MCP adapter exposes PH-Composer's public operations from inside SketchUp.
Use [Agent Access](../docs/AGENT_ACCESS.md) for client setup and the
[operating guide](../docs/AGENT_GUIDE.md) for workflows.

This document owns the adapter, its grants and client-facing behavior. Follow the
[core contracts](CONTRACTS.md) for outcomes and retries and the
[technical architecture](TECH_STACK.md) for host transactions.

## One application interface, several clients

Use the same public queries and validated operations for the panel, Ruby scripts and external
adapters. Feature packages own business behavior. The shell supplies discovery and dispatch;
adapters translate transport formats and carry no domain logic.

The public operation boundary must work with the HtmlDialog closed. Panel-specific request slots,
rendering, dialogs and notices are not the source of an external caller's result. Supply explicit
operation context and return a structured outcome. Keep confirmation policy separate from the
panel's presentation of it so another client can satisfy the same requirements.

The shipped listener uses the same versioned JSON declarations as Ruby clients. Generate
transport schemas and reference documentation from the registered definitions. The
[development host bridge](../tools/hostkit/.index.md) has its own install and is for testing.

## Discover before acting

Expose a bounded capability description with:

- Extension and API versions, supported contract versions and installed feature capabilities.
- Open model sessions and an unambiguous target identity, plus relevant model revision, active edit
  path and host readiness. A reopened document receives a new session identity.
- Available queries and actions with descriptions, input/output schemas, units, examples,
  side effects, required access and preconditions. Distinguish unavailable from unsupported actions.
- Record schemas and relationships, stable identifiers, occurrence-path meaning, supported import
  and export formats, and pointers to concise documentation.

Each operation publishes the codes it can refuse with: `describe` returns its own as `refuses` and
names the common sets it also answers as `common_refusal_sets`, which `discover` returns once as
`common_refusals`. Every `refuses` entry has `code`, `owner` and `description`. Feature descriptions
are declared text; foundation descriptions are null, and discovery's `refusal_documentation` URL
points to the public [Outcomes and codes](CONTRACTS.md#outcomes-and-codes) authority.
A client plans recovery from these lists rather than learning codes by trying.
Library copy includes the local read, create, replace and assignment refusals of installed kind
adapters; the in-file query includes their local-read refusals. The lists reflect the current
composition, so an outside kind's declared codes are discoverable without changes to the shell.

Implemented: `describe` names each operation's `capability`, read from the same table dispatch
enforces (`Declarations::CAPABILITIES`), and an action's `preview_capability` (`read`). It adds, when
declared, a view command's `side_effects` (a protection boundary it can trigger, such as a Volume
locking when the edit path leaves it), `preconditions` (sentences saying what a caller can prepare;
the handler still checks) and a query's `response`: `{"bounded": false, "prefer": <query>}` marks a
whole-Model read the panel uses and names the bounded read a client with a reply budget calls
instead. Registration refuses malformed terms and a `prefer` that names no query. `discover` adds
`schemas`: the Outcome envelope and a mutation's `request`, as JSON Schema.

Implemented (API 1.35): `discover` adds `library_kinds`, each kind's registered name, owner, wire kind
and version, copied record kind and `assignment_supported`; `describe` answers a library kind by name
(`Library::KindDescriptor`: its wire schema and `assignment`, either the target schema
`ph_composer.library.copy` takes as `assignment` with the assign callback's declared `examples`, or
`supported: false` with `library.assignment_unavailable`) and an installed extension by namespace
(`Records::Extension#descriptor`: version, references, export relevance, copy rule, the versions it
migrates from, `payload_schema: null` since a declaration carries a validator rather than a schema,
and what each stored-data status means). Every row comes from registration, so an outside kind,
extension or adapter is described with no change to the shell or the transport. A library callback's
optional `examples` must meet its params, which registration checks. Since API 1.80 a library kind's
`describe` also names its `dependencies`, the kinds of record its rows refer to, which a copy brings along.

The agent connection's `discover` tool keeps its compact index and its `owner` page and adds
`section` (`agent_access/discovery.rb`): `operations` (each row with its `kind`; `owner` filters),
`features`, `record_kinds` (each with `home`: `model` or `version`), `reference_targets`, `extensions` (with the status meanings), `library_kinds`,
`refusals` (the common sets, a one-line meaning per code from `Refusals::MEANINGS`, and the
documentation pointer), `contracts` (API, contract versions, grants, export task methods with their
retention, Outcome and request schemas) and `guide`. A list section takes `limit` (100 by default, at
most 500) and `cursor`, and cuts each page at 16 KiB of rows; a row's prose or list over 1 KiB is cut and
the row names the key in `truncated` (identifiers such as `name`, `id`, `namespace` and `owner` are
never cut, and `describe` answers the whole), so one long registration still pages; its cursor binds the section, the owner
filter and `registry`, a digest of everything `API.discover` answers but the sessions, so after an
install changes the registry the cursor is refused as `query.cursor_expired`. Every page and the index
carry `registry`. The index lists the sections with their totals and the guide's version; past
20 KiB it gives operation counts by owner in place of names, and past that leaves the features and the
counts to their sections. Sessions stay filtered by the token.

Because identifiers are never cut, registration caps them (API 1.45): a feature id, declared name, wire
kind or code longer than `Registry::ID_MAX_BYTES`, 1,024 bytes, is refused as
`registration.schema_invalid` (context/CONTRACTS.md, "Registration"). Identifiers are ASCII, so
bytes are characters and JSON adds nothing to them. The cap is set by the largest row a list section
can hold, an action in `operations` paged by its `owner`: two identifiers (`name`, `owner`), a
`description` and `side_effects` cut at 1,024 bytes that escape at most six times over in JSON
(a control character becomes `\u0001`), the row's keys and `truncated`, and the page's `section`,
`registry`, `owner` echo and a base64 `next_cursor` that carries `owner` again. Measured, that page is 12,814 + 4.33 L bytes for identifiers of L bytes, so it fits the 24,576-byte reply while L is
at most 2,715. A `library_kinds` row holds four identifiers and no prose (about 4.3 KB at the cap),
and every other row fewer. The cap is 1,024, the same bound every other row value has before
escaping: the largest row then pages alone at 17,250 bytes, which leaves 7 KB for the other places a
name is echoed whole, a page cursor and a preview fragment's envelope. `tests/ruby/agent_access_discovery_test.rb`
pages that row through the executor.

The operating guide is `docs/AGENT_GUIDE.md`, shipped as `agent_access/guide.md` (a golden that
`make fixtures` copies and the offline suite compares) and read once at load by
`AgentAccess::Guide`. Each second-level section is a topic and each third-level section a topic of
its own, so one topic fits a reply. `discover` with `section` `guide` lists the topics with their
sizes and the guide's version (API version, extension version, SHA-256 of the text); with `topic` it
returns one topic's text. `initialize` names it in its instructions and as `_meta["ph_composer/guide"]`.
It is documentation the build carries; no Model text reaches it. MCP resources stay empty: the topic
read works through the tool flow both tested clients already use.

Do not make a client infer action names or capabilities from private file paths or the current UI.
Reject incompatible API versions explicitly and document deprecations. New features register
their agent-visible contracts alongside their existing operations rather than editing an adapter.

## Focused reads and visual context

Provide model summaries, filtered and paginated record queries, selected field projections,
individual records, relationships and validation findings. Bound response sizes and identify
truncation. Large geometry and exported artifacts use explicit retrieval rather than appearing
in every snapshot. Pages identify their revision and require restart if their snapshot expires.

Return stable entity IDs and path-qualified occurrence references with SI unit information.
Distinguish authored values, derived values, missing inputs and unsupported data. Findings carry
stable codes, affected references and recovery information; display labels remain separate.

Implemented: every list read pages through `shell/pages.rb`. Rows come in a stable key order
(record id, or root-to-occurrence path for Zones and Faces), at most 500 per page, with
`next_cursor` and `total`. A cursor binds the Model session, the query, a digest of the filter
and the revision; reusing it against any other refuses (`params.invalid`, or
`query.cursor_expired` after a revision change). `ph_composer.zones.list` and
`ph_composer.zones.faces.list` filter by id and path and project with `fields`, which returns a
row's reference and the named values without geometry or metadata. The panel reads the complete
projections `ph_composer.zones.inventory` and `ph_composer.zones.faces.all`. `ph_composer.zones.faces.geometry`
(API 1.176) returns Face geometry, classification, Zone volumes and Assembly usage without reading
Assembly or Material catalogs, so geometry-only consumers are not invalidated by Assembly catalog
edits. Since API 1.177, `ph_composer.zones.draw` and `ph_composer.spaces.draw` create up to 100 closed
Zone prisms or Space floors from simple 2D plan outlines (`outline_m` in metres, 3 to 256 points,
convex or concave, CW or CCW, optional closing point, no holes) in one Undo step, all or none.
Schema errors (such as missing required fields, outlines outside 3 to 256 points, or `height_m <= 0`)
refuse with `params.invalid` and `findings` before row planning; planning errors on schema-valid
rows are collected in `detail.refused` (each message capped at 140 characters). Both build geometry
directly with `add_face` and explicit world-normal orientation (never `Face#pushpull`), close any
open edit context inside the same Undo step, untag created Groups, Faces and Edges, and keep
`affected` to one row per Zone or Space (so 100 rows fit `Pages::REPLY_BYTES` at normal nesting depths).
`zones.draw` creates the first Building Version (`"Building"`) on an unversioned Model and migrates
`:version`-home records onto it; `spaces.draw` places Spaces in the active Building Version when
versioned or at the Model root otherwise, and defaults `base_height_m` from the hosting Zone's Floor
Faces (or lowest envelope Face if unclassified). `ph_composer.zones.all`
also supplies the current Make Zone target. Scripts page the lists.
`ph_composer.zones.faces.host_context` answers explicit root-to-Face paths with each Face's
reference, values and the write refusal its path shows, scanning only the collections on each path,
for a caller that holds a path and needs no Face table.

`Pages.bounded` also cuts a page at the last whole row that keeps its serialized rows under 16 KB
(`Pages::MAX_PAGE_BYTES`), so a page and its envelope fit the agent reply budget; a row is never
split, and the cursor resumes after the last row sent. The Spaces reads use it:
`ph_composer.spaces.list` answers Space summaries (values, metrics, Zone and Building-Segment, and
counts of Volumes, Floor Segments and findings by code) with a `fields` projection whose default
leaves out `user_data`, `extension_data` and `extension_status`. Its `model` sums are taken over
every Space before any filter, and its `zones` and `building_segments` are the sums of the Zones and
Building-Segments its page's Spaces belong to. `spaces.volumes.list` (one Space),
`spaces.floor_segments.list` (one Space or one Volume, exactly one) and `spaces.findings.list` (the
Model or one Space, optionally by `codes`, each finding with the reference of what it is about)
answer the children; a scope reference resolves by path and then id (`target.not_found`,
`target.changed`). `spaces.all` stays whole for the panel and names `spaces.list` as its bounded
alternative. `spaces.volume_context.get` reads persistent IDs of the active edit path and the open,
moved and protection findings of Volumes affected by it. It reads no Floor Segment geometry.
`spaces.candidate_faces.list` (one Space or one Volume) answers the Faces that carry no
record yet: a Face directly in a Volume is a Floor candidate for `spaces.floors.mark`, a Face loose
at a Space's root a candidate for `spaces.volumes.create` (which also needs the Space open). Each row
gives its path, plan area and normal (loops when `fields` asks), the operation, and the refusal that
operation would give now, from one rule the read and both actions share (`Spaces::Eligibility`).
The definition lists (`ph_composer.assemblies.materials.list` and `assemblies.list`, the Window
product and Type lists, `ph_composer.thermal_bridges.types.list`) page through
`shell/definition_lists.rb`: `Pages.bounded` by record id, an `ids` filter, and a `fields`
projection over the row's own properties that always keeps `kind`, `id` and `schema_version`.
Without `fields`, a row is the one the matching `.all` read gives. A row larger than the budget
comes alone, and asking for fewer `fields` reads past it. An unreadable record is reported in
`unreadable` beside the page and counted in `total`.
Implemented (API 1.37): complete reads of what one reply cannot hold. `Pages::REPLY_BYTES` (24 KB) is the
one reply budget the executor enforces. `ph_composer.records.list` cuts its page by size too, an
unreadable row weighed with the rest, and with `metadata` `"summary"` leaves out `user_data`,
`extension_data` and `extension_status` and gives their sizes, digests, namespace count and envelopes
per status in `metadata` and each value's size in `value_bytes`, so a summary row stays bounded; the
default stays the stored maps. `ph_composer.records.detail` answers
one value of a record, named by a `path` into the view `records.list` answers (from `values`,
`user_data`, `extension_data` or `extension_status`), as canonical JSON text in fragments
(`shell/fragments.rb`): whole UTF-8 characters, at most 12 KB each once escaped, with the byte offset
and the whole text's size and SHA-256, its cursor carrying that digest; a path naming nothing refuses
`target.not_found`, so absent differs from a stored null. Owners page a definition's parts from their own derived rows:
`assemblies.assemblies.layers.list` and `segments.list` (with `Thermal.segment_flags`),
`windows.types.elements.list` (each element's stored value, thermal result, installation edges,
copy slot and findings, beside the Type's totals from the row `types.list` builds), and the `uses` of
a Material (`assemblies.materials.uses.list`) or Window product (`windows.<collection>.uses.list`),
with the count of owners that could not be read. A name in any part row is cut at 256 characters and
named in `truncated`; the Type elements page leaves its rows what the repeated Type summary does not use.
Implemented (API 1.38): the same for occurrences, geometry and schedules. Each list whose row or beside-row
collection can outgrow a reply takes an optional compact form, its whole reply the default: `windows.units.list`
`fields` and `metadata` `"summary"` (as `records.list`, the native name cut at 256), `units.host_extent` `geometry`
`"summary"`, `units.convert_review` `compact`, `zones.list` `overview` `"summary"` and
`thermal_bridges.schedule.list` `compact`, each counting what it leaves out. What was left out has its own read:
`units.host_extent.holes` and `.points` (rectangles and loop points in placement offsets), `units.face_areas.list`
(optionally by Zone) and `units.unhosted.list`, `zones.faces.assembly_usage.list` and `.faces`,
`zones.restorable.list`, `zones.findings.list`, `zones.options.adoption_sources.list` (each with its collision
`cluster`), `thermal_bridges.runs.members.list` (a run's Edges with world end points, by its derived
`identifier` and, when two runs share it, the compact row's `index`, or one finding's), `schedule.by_type.list`,
`schedule.edge_findings.list` and `schedule.unreadable.list`. One row of a computed
result reads exactly through `Fragments.detail`, a path into the row the list builds: `windows.units.detail` (by
Unit reference), `units.convert_review.detail` (a group's sources, whose SHA-256 is the compact `sources_digest`),
`zones.restorable.detail`, `zones.options.adoption_sources.detail` and `spaces.detail` (a Space, Volume or Floor Segment row, loops included). Every one
reads the owner's own whole result, so a page never computes a rule of its own.
Implemented (API 1.194): the world outlines a check of the whole Model measures. `windows.units.lites.list` and `.all`
give one row per lite, a glazed element of one placed Unit, with the Type's thermal values
(`features/windows/units/lites.rb`); `zones.faces.floors.list` and `.all` each Face classified as Floor
(`features/zones/faces/floors.rb`); and `spaces.floor_segments.all` every Space's Floor Segments with their loops, Space
and Zone, where the paged read takes one Space or Volume. A Floor too detailed for a reply is counted by
`floors.list` with `geometry` `"summary"` and read by `floors.detail` in fragments. Each `.all` declares
`response.bounded: false`, makes one walk per feature it reads (a Space's Zone comes from Zones' own read) and is in no
snapshot section, so a panel refresh never runs it. Since API 1.195 `lites.all` also answers `units`, every placed
Window with its Type, its Zone's path and its extension data, for a check that needs what is stored beside the lites.
Implemented (API 1.195): the first such check. `window_comfort.lites.list` and `.all` judge each lite against Phius's
window comfort and condensation criteria (`features/window_comfort/`), each result with a reason of a code and a
message, and the whole Model's counts and inputs on every page. `window_comfort.settings.get` and `.update` hold the
required temperature factor; what is entered for one lite is an extension payload written with
`windows.units.update_metadata` ([CONTRACTS.md](CONTRACTS.md), "Window comfort").
Implemented (API 1.39): the same for library catalogs and exports (`library/catalog_reads.rb`,
`library/export_registration.rb`). `library.load`, `catalog`, `in_file`, `export_preview` and `export_file` take
`compact`, the whole reply the default: the catalog summary counts its notes (`warning_total`, `unavailable_total`),
a row gives `snapshot_summary` for its snapshot and cuts its labels at 256 (never an identifier), an `in_file`
candidate gives `difference_fields` and `expected_values_summary` (at most 20, within 8 KiB, beside `candidate_total`), and the
export forms give `omission_total`. `catalog` and
`in_file` pages are cut by size. `library.warnings.list` and `unavailable.list` page the notes;
`library.catalog.detail` and `in_file.detail` read one row's part through `Fragments.detail`, by `library_id`,
`record_id` and a path into the row the list builds; `library.export_preview.omissions` pages the projection's
omissions. Catalog cursors bind the generation, in-file ones the revision too, and omission cursors the revision
and the projection digest, so a reload, an edit or a changed projection refuses rather than mixing two.
Implemented (API 1.36): reads that need no selection. `ph_composer.context.children` pages the entities
directly inside the Model root or one Group or component, named by its root-to-container `path`
(`core/occurrence_path.rb` walks it, through components too, and composes the transform once from the
root): each row's path, kind, type, name, definition name, whether it is hidden (itself or by tag),
locked, shared storage or a closed solid, its child count and the registered records on it
(`Records::EntityStore.records_on`, by presence, with `claims`). Every child is listed whatever its
state; only `kinds` filters, and `container` carries the path's lock, visibility and shared storage. A
missing or repeated step refuses `target.not_found`, a leaf that holds nothing `target.wrong_kind`. A
name over 256 characters is cut and named in the row's `truncated`, so one row fits the reply budget; the
Edge path reads cut the Zone's labels the same way (`zone.name`).
Owners answer what their actions could take in one container, each row with the refusal the action
gives it named alone, read through the action's own check with that context in place of the open one,
and what to open first when it is not open: `zones.make_candidates` (the Groups, `Zones.make_refusal`),
`spaces.candidate_faces.list` with `context` (loose Faces for `spaces.create`, `CreateFaces.read` with
`alone:`), `windows.units.convert_candidates` (rectangles for `units.convert_review`) and
`windows.units.restore_candidates` (stamped panes by Window Type, with the host only when one Zone Face
holds every pane and resolves for writing as `units.restore` resolves it, else `needs`). `thermal_bridges.edges.at` reads explicit root-to-Edge
paths, such as a schedule run's `edge_paths`, and `edges.candidates` the Edges in one container,
optionally only `unassigned` or `assigned`, both in `edges.selection`'s rows plus world `endpoints_m`; a
path naming no Edge is a row with its reason. Each computes only its page's rows (`Pages.bounded`'s
`prepare`) and binds its cursor to the revision and filter. Height from solid has no owner proof
linking a solid to a Volume: `context.children`' `solid` and `volumes.height_from_solid_preview` are its
route.
`spaces.update` and `spaces.batch_update` type `values` and `expected_values` field by field from the
record definitions, with units and the kinds that accept each field. The reference's id key selects
the kind. Copy only the editable values you want to guard from that target's last read. The check
covers the union of both maps' keys: an omitted expectation for a changed field, or an explicit null
expectation, requires the stored value to be absent. Null in `values` clears an optional field.
See the [guarded edit examples](../docs/AGENT_GUIDE.md#guarded-space-and-floor-segment-edits).
Airflows apply per Zone: `spaces.list` and `spaces.all` name each
Zone row's `airflow_mode` (`by_program` until any of its Spaces has a rate, then `detailed`), and each
Space row carries a copy of its Zone's, kept for API 1.77, so an agent reading one Space needs no join;
the Zone row is the source. `spaces.clear_zone_airflows` returns named Zones to By Program in one Undo
step, refusing the whole call when one of their Spaces cannot be written.

Some reads carry derived facts so no client recomputes a domain rule. Every Window Type row's
`display.install_topology` gives each non-empty element's four edges with their classification
(`perimeter`, `shared`, `partial`) and whether an installation can be painted there, an opaque
`copy_key` that is equal on two Types exactly when an installation copy between them is accepted,
and `copy_slots`, each element's slot in that copy. Every Zone row carries `face_area_m2` and
`unclassified_face_area_m2`, the occurrence's Face area summed through its own transform, the second
over Faces with no recorded values. Both are recomputed on each read, never stored, and never
accepted by a write.

### Model context

Implemented: the Model context read, `ph_composer.context.read` (and the agent `context` tool). It
answers the session (id, file name, the Model's own file path, revision, view generation, whether it
is the active Model), readiness (busy and why, and the active SketchUp tool; busy also while the user is
partway through a Move or Scale or has the Rotate tool selected, which only changes wait for), the edit path from the
root as persistent id, type and name per open Group or Component, the camera (eye and target in
metres, up, perspective with its field of view and the extent it spans or parallel with its height, and two-point perspective's offset and scale), and the selection in pages by
persistent id: at most 200 entities, 100 by default, and never more than 16 KB of rows
(`Pages.bounded`, which cuts at the last whole row and resumes after it). The path is the user's own document, not an approved destination, so it is shown: two
open Models with the same file name differ by it. The view generation is a second session counter
that advances on a selection or camera change (a view observer) and never with the revision; a
selection page is bound to both,
so its cursor expires (`query.cursor_expired`) when the selection changes even though the Model did
not. The read moves neither the edit path, the selection nor the camera.

Implemented: the edit path moves through two foundation view commands, so a client never assigns it
or walks geometry to reach a context. `ph_composer.context.open` takes `path`, the persistent ids of
the Groups and Components from the root, outermost first; `ph_composer.context.root` closes every one.
Both take an optional `expected_path`, the path the client last read, and refuse when it has changed
(`target.edit_path_changed`); `open` resolves every step first and refuses a missing one
(`target.not_found`), one that is locked or has a locked copy (`target.locked`, which SketchUp
would refuse too), a Live Component (`target.wrong_kind`) and an entity open now that the destination
reaches through another copy of its parent (`target.shared_definition`), and both refuse `session.busy` while the user has a tool other than Select or a
camera tool active, whose gesture a path change would end (the message names a native tool by its menu name
from `ModelSession::TOOL_MENU_NAMES`, and any other as "A SketchUp tool"); each refusal comes before any boundary
runs, with nothing moved. They enter through
`EditContext`, so each feature's boundary runs: leaving an unprotected Volume, Spaces protects it in a
transparent step joined to the move. SketchUp records a path change that leaves a Group as an Undo
entry of its own ([host behavior](SKETCHUP_HOST_BEHAVIOR.md)); undoing it reopens the Group, and
entering a Group from the root added none on 26.1.188. Each answers the path and `changed`; a path equal to the
current one changes nothing and leaves the revision where it was, even when one of its steps has
since been locked. Spaces keeps `spaces.context.open`
and `.close` as reference-aware conveniences, and they and both `locate` commands declare their effects
in `side_effects`. [tools/examples/authoring/spaces_walkthrough.rb](../tools/examples/authoring/spaces_walkthrough.rb)
keeps native fixture setup apart from a client segment that uses only these public calls.

Implemented: `ph_composer.view.capture`, a view command under its own `capture` grant (a view
command may declare a grant other than `view`; `describe` names it). It writes a PNG of the current
view with SketchUp's `View#write_image`, at the viewport's size or a requested one up to 4096 pixels
a side and 2 MB, and answers its path, SHA-256, size, the time, and provenance: session, revision,
view generation, camera, edit path and a selection digest. The image is the Model's geometry only:
PH-Composer's overlays, tool drawing and panels are absent, which the result says as `overlays:
"not_included"`. It moves nothing. A view or revision change during the write refuses
(`capture.view_changed`). Each session keeps its four newest captures for 15 minutes in its own
temporary folder. Measured on 26.1.188 with SketchUp frontmost, behind another application, hidden and
minimized, the last also with the camera moved: each wrote the current view
([receipt](../planning/archive/phase-03a1/evidence/p3a1-16-integrated-acceptance.md)). A native modal stops
Ruby entirely, workers included, so a call made under one is never captured and the client sees its own
timeout rather than a refusal.

With `inline: true` (API 1.51) the result also carries the PNG itself as `inline_image` (`shell/inline_image.rb`:
`mime_type` and base64 `data`, the same bytes the receipt hashes). The executor always moves it out of
`structuredContent`, and sends it as an MCP `image` content block, taking nothing from the 24 KiB budget, only
for a view command declared under the `capture` grant (which dispatch checked the caller holds) and only up to
`InlineImage::MAX_BYTES` (2 MiB decoded). Any other image is left out with the outcome unchanged but for its
message and `detail.omitted`, so a completed or committed result is never turned into a refusal by its image.
The capture's own 2 MB limit is that cap, so every capture can go
inline; a larger image refuses `capture.too_large` with a smaller `width` and `height` in `detail`. The cap was
measured without SketchUp against a stub MCP server returning a PNG image block beside `structuredContent`
(issue #458, 2026-11-12): Claude Code 2.1.317 (`claude -p --restricted`) and Codex 0.167.1 (`codex exec`,
which refuses an MCP call under `approval: never` until the server's `default_tools_approval_mode` is
`"approve"`) each showed their model every image from 100 KB to 2 MB over stdio and 2, 3 and 5 MB over HTTP, so
2 MiB keeps a margin of more than two. Claude Code gave its model the image, a note naming a copy it saved,
and `structuredContent`, still dropping the text line.

Overlays stay out of captures by measurement (issue #458, 2026-11-12, SketchUp 26.1.188): the one route that
shows them, a capture of SketchUp's own window by id (`screencapture -l`) run from inside SketchUp, is refused
without macOS Screen Recording permission for SketchUp, and the attempt brings up the system's permission flow.
A capture must not ask the user for a privacy grant or put a system window in front of them, so the result keeps
`overlays: "not_included"`, and a client that needs PH-Composer's colouring reads it from the Colour-by state.

Support explicit selection, reveal and camera operations for visual inspection, plus viewport
capture where the host permits it. Captures identify their model session, revision, camera and
relevant selection so the agent knows what it saw. Report unsupported or obscured capture states
instead of presenting an old image as current. Never change camera or selection during a read.
Visual context complements semantic model data; it does not replace record and reference checks.

## Writes with observable outcomes

Target mutations by explicit session and entity references. Carry an expected revision or
equivalent preconditions for the affected records, geometry and edit context. Recheck on the host
at commit time. Reject stale or cross-model requests with a structured conflict and no mutation.
Do not silently resolve a reference by its display name or by whatever happens to be selected.

Validate all targets before writing. Apply a committed edit in one native Undo step and roll back
the whole operation on failure. Return the structured outcome to the caller. The `effect` field
distinguishes a refusal before writing, a verified rollback and an unknown result. Finish user
review and agent calls before opening a Model transaction.

Metadata on authored entities is written the same way: `ph_composer.zones.update_metadata`,
`ph_composer.zones.faces.update_metadata`, `ph_composer.windows.units.update_metadata` and
`ph_composer.thermal_bridges.edges.update_metadata` take a
batch of explicit occurrences with the metadata last read, and refuse every target or none
([CONTRACTS.md](CONTRACTS.md), "Records and extension data"). `ph_composer.records.update_metadata`
does the same for catalog records by `{kind, id}`, and for a record's declared parts, such as an
Assembly's Layers, by `part_ids`; their update actions no longer take `user_data`. A Level write also
rewrites the copy each Zone keeps of it, in the same Undo step; a Zone keeps only a Building Segment's
values, so a Segment write touches the Segment alone. `ph_composer.zones.save_segment_settings` saves
one Segment's settings dialog (its values, default and a payload per extension namespace) as one Undo
step and emits `ph_composer.zones.segment_settings_saved`; `ph_composer.zones.create_segment` makes a
Segment with Zones moved in. `ph_composer.certification.segment.get` reads one Segment's Phius
certification payload with its defaults applied, the read other features take it from;
`ph_composer.programs.airtightness.get` reads one Segment's airtightness test result and wind exposure
the same way, `ph_composer.mechanical.segment.get` its mechanical settings and `ph_composer.mechanical.segment_heat_pump.get` its heat
pump's heating coverage and dehumidification. Since API 1.132 the certification payload holds `number_of_floors`,
`ph_composer.certification.export_preflight` warns `certification.floors_not_set`, and a Building Segment's `usage` gives
the `levels` its Zones are on.
Since API 1.133 `ph_composer.programs.zones` gives each Zone's `room_floor_area_m2`, its Floor Faces' area, which
its people and ventilation per floor area multiply as the export does.
Since API 1.134 `mechanical.fan_quantity_not_in_metr` names kitchen hoods and dryers only, since the pinned PHX writes a
user-defined Fan's flow times its quantity.
Since API 1.135 the certification payload's `program` may be `phius_2024_core` or `phius_2024_zero`; the default is still
`phius_2021_core`.
Since API 1.136 a piping run's `display_name` starts with its Piping group's name, as "Unit A Trunk 1", numbered per
group name and role. Since API 1.173 twig pipes take an optional `tap_name` (`pipes.assign`, `pipe_tool.choose` and
`ph_composer.piping.pipes.set_tap`), naming the twig `"Unit A Kitchen sink T"` and a branch serving only that twig
`"Unit A Kitchen sink"`, with `piping.tap_name_mixed` when edges of one twig disagree.
Since API 1.137 each Building Segment exports its program's source energy and CO2e factors. The certification payload may
hold a number per fuel in their place and `energy_factor_source`, `ph_composer.certification.segment.get` answers
`energy_factors`, what the Segment exports, and the export preflight warns `certification.energy_factor_mismatch` and
`certification.energy_factor_not_published`.
Since API 1.182 `ph_composer.certification.segment` and `ph_composer.certification.segment.get` add `certified`
(boolean, default `true`; omitted reads `true`, and replacement writes must send back the value last read to preserve
`false`). `ph_composer.certification.export.segments` moves to version 5 carrying `certified`, certification preflight
skips non-certified Segments, and `ph_composer.zones.export.zones` adds `shared_segment_boundaries`
(`segment_a_export_identifier`, `segment_b_export_identifier`, `face_count`, `gross_area_m2`).
Since API 1.183 `ph_composer.zones.export.zones` adds `segment_shading` (`export_identifier`, `name`,
`shade_component_name`, `face_count`, `gross_area_m2`; empty when fewer than two Building Segments export),
reporting the per-Segment inter-Segment shading components that PHX derives from other Segments' exterior Faces.
Since API 1.184 exports use honeybee-ph 2.0.x and PHX 2.1.x (since API 1.205, honeybee-ph 2.0.27 and PHX 2.1.117,
adding `opaque_shading_factor` support on `Outdoors` opaque Faces and METr `TRedUD` for Attached zones; since API 1.206,
Face records and `ph_composer.zones.faces.classify` author `opaque_shading_factor` with `face.opaque_shading_ineligible`
refusals, `face.opaque_shading_ignored` findings, and Faces export section version 3). A Building Segment with `certified` false has no METr or
WUFI-Passive Variant and still shades the others; `certification.none_certified` blocks METr and WUFI-Passive when no exported Segment is
certified. The checks about METr's floor area and hood or dryer quantity cover certified Segments alone, and a run
refused as a whole lists why as a blocking `payload.contract` finding. `thermal_bridge.quantity_not_in_metr` is gone, since METr gets length times quantity, and
`ph_composer.piping.schedule` rounds recirculation hours to the nearest hour.
Since API 1.192 `ph_composer.windows.types.grid.set_element_export` sets what a Window Type element exports as and an
opaque one's U-value; the thermal read totals windows and opaque elements apart, and the Face area reads give
`opaque_element_area_m2` ([CONTRACTS.md](CONTRACTS.md), "Export as").
Since API 1.139 `ph_composer.zones.solve_adjacency` cuts concave Faces and Faces with holes, can return several
`pair_ids` for two Faces that share separate regions, and names the Zones and Faces in a `geometry.split_failed`.
A pair it makes stays `current` when a straight edge of either Face gains or loses a vertex; so does an older pair,
unless its Faces already had such a vertex when it was solved.
Since API 1.142 an Assembly's `exterior_condition` may be `Surface`, shown as Interior; `ph_composer.climate.folders.add`
needs the dataset `name`; and `ph_composer.zones.faces.assembly_choices` rows carry `total_thickness_mm`.
Since API 1.146 `ph_composer.project.details.get` and `.update` read and set the project details, and no other query
answers them.
Since API 1.147 `ph_composer.programs.zones` works a Program's lighting density over the Zone's `icfa_m2`, as METr does.
Since API 1.148 a Building Segment holds up to three foundation interfaces, the extension
`ph_composer.foundation_interface.segment`, written through `ph_composer.zones.save_segment_settings`;
`ph_composer.foundation_interface.segment.get` reads them with what each exports, and
`ph_composer.foundation_interface.export_preflight` warns `foundation_interface.missing`,
`foundation_interface.value_missing` and `foundation_interface.no_ground` ([CONTRACTS.md](CONTRACTS.md), "Foundation
interfaces").
Since API 1.149 the project details add `project_name`, `building_year_constructed`, `owner_is_client` (true or null)
and `designer_license_number`, which reach METr.
Since API 1.150 a blank foundation interface value follows the Model at every export, and
`ph_composer.foundation_interface.segment.suggest` answers what the Model gives a Segment's interfaces of the given
types, with a reason for each value not found ([CONTRACTS.md](CONTRACTS.md), "Values from the Model").
Since API 1.152 it reads the Zones alone, so its `unreadable` names a refusal inside a Zone, and one elsewhere in the
Model leaves the values as they are.
Since API 1.151 (later removed at API 1.170), a non-residential Building Segment's `ph_composer.programs.segment`
payload took optional `average_occupants` and `average_occupants_source`. Since API 1.170 those fields and
`programs.average_occupants_missing` are removed; PHX 1.61.27 derives a non-residential Segment's occupant
quantity from its Rooms' occupancy Programs ([CONTRACTS.md](CONTRACTS.md), "Occupancy").
Since API 1.153 a residential Building Segment's multifamily lighting and plug loads have their records and reads:
the Segment extension `ph_composer.programs.multifamily_loads`, written by `ph_composer.zones.save_segment_settings`;
each Space's common-area type, `ph_composer.programs.common_area`, written on many Spaces in one Undo step by
`ph_composer.programs.common_areas.assign` through Spaces' new participant `ph_composer.spaces.stage_extension`; and
the reads `ph_composer.programs.multifamily_loads.get` (one Segment's method, five loads with their parts and what is
missing, and the values to type into the Phius workbook) and `ph_composer.programs.common_areas.list`
([CONTRACTS.md](CONTRACTS.md), "Multifamily loads").
Since API 1.154 `ph_composer.foundation_interface.segment.suggest` also answers `ground`, the Segment's Ground Face,
floor and Wall counts and its Ground floor area, with no types too, and each foundation interface export check row
carries a `locate`, the new view command `ph_composer.foundation_interface.locate`, which opens the Zones tab and
that Segment's settings dialog, where the Foundation section sets the interfaces ([CONTRACTS.md](CONTRACTS.md),
"Foundation interfaces").
Since API 1.155 the export writes the multifamily loads: a residential Segment on the Multifamily method exports none
of the four Phius single-family lighting and plug load devices, and its first Zone carries its loads as user-defined
annual devices that reach METr as `lHomeDev` types 17 and 18. `ph_composer.programs.export_preflight` adds six
warnings, `programs.multifamily_common_area_missing`, `_value_missing`, `_common_area_in_dwelling`, `_no_source`,
`_custom_device` and `_one_unit_segments`, and the export report a Lighting and plug loads table.
Since API 1.156 the certification payload may hold the Phius performance limits, typed from the project's Phius
calculator: `limits_from` (`entered` or `climate_data`), `heating_demand_kwh_m2`, `cooling_demand_kwh_m2`,
`heating_load_w_m2`, `cooling_load_w_m2`, `source_energy_kwh_person` or `source_energy_kwh_m2` by category, and a note
for each. `ph_composer.certification.segment.get` answers `limits`, what the Segment exports; METr gets the four space
conditioning limits as "User defined" or leaves them pending under "Calculate from climate data". The export preflight
warns on blank entries (`certification.limits_not_entered`) and on `climate_data` (`certification.limits_calculated`).
Both apply to certified Segments and neither blocks export. The latter applies only to METr (`exporters: ["metr"]`).
For `climate_data`, METr's Check data will stop until the user supplies heating degree days
(base 65°F), cooling degree days (base 50°F) and the marginal state electricity price. After import, select the project's
approved station with all three values. For Phius 2024 custom climate data, choose "User defined" under
"PH Case > Target Data" and enter the verified limits from the project-specific Phius calculator
([CONTRACTS.md](CONTRACTS.md), "Translation sections and artifacts").
Since API 1.157 `ph_composer.programs.common_areas.list` also answers each Space's `zone_path` and `defaults` (what a
blank value follows), each Zone occurrence's `status` and sums and each Building Segment's sums, and is published as
the snapshot section `ph_composer.programs.common_areas`, which the Zones / Common areas view reads.
`ph_composer.programs.multifamily_loads.get` answers `automatic_method` ([CONTRACTS.md](CONTRACTS.md), "Multifamily
loads").
Since API 1.158 a Model holds photovoltaic Arrays (`ph_composer.mechanical.photovoltaic`, `pva_`): a typed
`capacity_kw`, `annual_production_kwh` and `utilization_factor`, each blank until entered, and the Building Segment that
has each, kept on the Segment as `ph_composer.mechanical.segment_photovoltaics`. `ph_composer.mechanical.photovoltaics`
has `list`, `all` (also the snapshot section), `create`, `update`, `duplicate`, `delete` and `assign`, which moves an
Array to one Segment or none in one Undo step. The export section `ph_composer.mechanical.export.photovoltaics` puts
each complete Array on its Segment's first exported Zone for METr and WUFI-Passive, and the mechanical preflight
warns `mechanical.pv_incomplete`, `mechanical.pv_capacity_missing` and `mechanical.pv_unassigned` and blocks on
`mechanical.pv_across_segments` ([CONTRACTS.md](CONTRACTS.md), "Mechanical equipment").
Since API 1.159 `ph_composer.mechanical.locate` takes `photovoltaic_ids`, and a preflight row about a readable Array
carries `locate` with it, opening the panel's Photovoltaics table narrowed to the Array.
Since API 1.161 an Array takes `location`, `onsite_method` and `offsite_kind`: an on-site Array's factor is entered or
worked out by METr's PV utilization calculator, and an off-site Array's kind says how METr credits it. A calculator or
off-site Array exports a factor of 1.0 and reads `credited_kwh` null; an off-site Array with no kind warns
`mechanical.pv_incomplete`. The photovoltaic export section is version 2, and its rows carry the three choices and the
device's METr option numbers. The preflight warns `mechanical.pv_offsite_core` and `mechanical.pv_utilization_method`
from the Building Segment's certification program and category ([CONTRACTS.md](CONTRACTS.md), "Mechanical equipment").
Since API 1.160 `ph_composer.zones.grade.plan` reads, for a grade (`{ "height_m": n }` or `{ "surface": [path, ...] }`,
the selected Faces, Groups or components outside every Zone) and optional checked `zones`, `exempt` and `include`
walls, which Outdoors and Ground walls would be cut, made wholly Ground or Outdoors, left out, or left whole with a
`grade.*` or `target.*` reason: a `summary` of every wall and a page of `walls`. `ph_composer.zones.grade.get` answers
the saved grade and any saved surface path that no longer resolves. A Face record may carry `grade`
([CONTRACTS.md](CONTRACTS.md), "Grade"). Both read only; the split itself comes with the action.
Since API 1.162 `ph_composer.windows.export_preflight` warns `window_type.install_depth_zero` once, without blocking,
counting the exported Window Types whose install depth in use, their own or the Model default, is 0
([CONTRACTS.md](CONTRACTS.md), "Model settings").
Since API 1.163 `ph_composer.zones.grade.split` takes the same `grade`, `zones`, `exempt` and `include` and an
optional `expected_grade`, and writes what the plan reads in one Undo step, "Split Walls at Grade": each wall cut
Ground below and Outdoors above, with the Face id on the piece left on the original Face and a fresh id on each
other, every glued component glued to its piece above, the walls wholly Ground or Outdoors, the exemptions and the
saved grade. A locked active Building Version refuses it. It answers the `summary` and the first 50 walls `left`
whole with `left_total`. A Face that becomes one side of a Surface pair loses `grade`.
Since API 1.164 `assemblies` and `window_types` are library kinds. An Assembly names its `materials` and a Window
Type its `glazings`, `frames` and `psi_install_types` as dependencies; neither assigns. A row's Layers, Layer-Segments
and elements carry the library's own ids, which a copy keeps when already in the local form and otherwise works out,
and a `use_library` replacement writes only the fields the row gives, keeping each part's `user_data` where its id
stays; a Window Type's placed Windows follow. A `psi_install_types` row may carry `is_default`
([CONTRACTS.md](CONTRACTS.md), "Library providers and catalogs").
Since API 1.165 Split walls at grade runs again: `ph_composer.zones.grade.plan` and `.split` join the pieces of an
earlier cut that are still Outdoors or Ground walls and make one outline, and cut them at the new grade, each new piece
taking the record and Face id of the old piece on its side it overlaps most; a wall the grade no longer crosses is one
Face again. A joined wall is one row whose `joins` lists its pieces. Pieces the new cut traces stand, so the same grade
writes nothing. A record on the old line leaves the pieces as they are with `grade.line_assigned`, and an old id
another record names with that check's code ([CONTRACTS.md](CONTRACTS.md), "Grade").
Since API 1.166 a file library reads a saved PH-Navigator project as a library file, through the registered file
format `ph_composer.navigator_project.project_file`; a row it cannot translate is a `library.row_semantic_invalid`
warning naming its `record_id`. `ph_composer.library.providers.replace_file` (setup, a location the user chooses)
points a library added from one file at a newer file holding the same library id, keeping its id and label, and
refuses another library as `library.identity_conflict` ([CONTRACTS.md](CONTRACTS.md), "Library providers and
catalogs").
Since API 1.167 Split walls at grade has its dialog's operations: `ph_composer.zones.grade.selection` answers
SketchUp's selection as surface paths with a `label`, `grade.get` names the saved surface in `surface_label`, and
`grade.plan` counts `changes` in its summary and pages only the walls with the given `results`. The view commands
`ph_composer.zones.grade.show` and `.hide` draw and clear the grade line in the viewport, and `.select_ground`
selects every Ground wall a plan reads; since API 1.169 it counts in `not_selected` Ground walls SketchUp did not
select, and since API 1.174 `not_selected` covers resolved walls only while `unresolved` counts Ground walls whose
Face reference did not resolve (for example, a duplicate Face or Zone id). A Floor counts as below grade only when
the middle of each triangle of its mesh
is below too ([CONTRACTS.md](CONTRACTS.md), "Grade").
Since API 1.211 `ph_composer.zones.faces.split_at_height` cuts chosen classified Wall Faces (`Outdoors`, `Ground`,
`Adiabatic` or `AttachedZone`, up to 500 `faces`) at one height (`height_m`) or multiple heights at least 10 mm apart
(`heights_m`) while keeping each piece's boundary condition, Assembly, Attached zone, opaque shading factor, grade
exemption, `user_data` and copied `extension_data`, in one Undo step ("Split Walls at Height"). Passing any piece of
an earlier height cut with new height(s) moves the cut, and passing `height_m: null`, `heights_m: []` or a height
outside the wall joins its pieces back into one Face, keeping each band's Face id and data by overlap. Glued
components wholly above, wholly below or between cut heights stay glued in place; a component crossing a cut height
leaves the wall whole (`face.cut_component_crossed`), alongside `face.cut_touches_zone`, `face.cut_wall_hole`,
`face.cut_wall_level` and `face.cut_line_assigned`. Each piece carries the non-exported Face value `height_cut`
(`{ cut_id, band }`); a `grade.split` cut or join or a `solve_adjacency` Surface pair clears it
([CONTRACTS.md](CONTRACTS.md), "Cutting walls at a height").
Since API 1.168 `ph_composer.library.compare` pages every row of the kinds `generations` names, and those they depend
on, with its `state` against the local records (`new`, `same`, `link`, `library_changed`, `local_changed`,
`both_changed`, `same_name`, `ambiguous`, `gone`, `blocked`), `differences`, `choices`, `default_choice`, `use_count`,
`needed_by`, `removed_user_data` and `expected_digest`, and `ph_composer.library.import` imports the chosen `items` in
one Undo step, all or nothing, naming a refused row in `detail.item`; a stale row refuses as
`library.comparison_changed`. Resolution, `in_file` and copy included, compares only the fields a row gives, and every
shipped kind's replacement writes only those ([CONTRACTS.md](CONTRACTS.md), "Library providers and catalogs").
Since API 1.193 an import item may `keep_local` a `same` or `link` row when it carries an `assignment`, such as the
Model's default installation, and `ph_composer.library.providers` marks as `replaceable` each library
`providers.replace_file` takes: one added from a single file.
Since API 1.170 `ph_composer.programs.segment` removes `average_occupants` and `average_occupants_source`,
`programs.average_occupants_missing` is retired, and `programs.export.set_points` (version 4) drops
`average_occupants`; PHX 1.61.27 derives a non-residential Segment's occupant quantity from its Rooms' occupancy
Programs (`honeybee-ph` 1.33.90).
Programs, Schedules and Equipment Sets (API 1.79) have `create`, `update`, `duplicate` and `delete`, and
`list` and `all` reads whose rows carry `stored`, what uses each record and, for a Schedule, its `profile`;
`ph_composer.programs.schedules.profile` draws unsaved Schedule values, and a profile names its `weekdays` (API
1.85). An Equipment Set's devices change one at a time with `equipment_sets.add_device`, `update_device` and
`delete_device`, laid out by `equipment_sets.device_types`, whose fields declare `applies_when` where they mean
something only under another field's values (API 1.85). The reads answer PH-Composer's residential default
Program, its Schedules and the default Equipment Set until a write stores them ([CONTRACTS.md](CONTRACTS.md), "Programs, Schedules and
Equipment Sets"); `ph_composer.programs.settings.get` and `.update` read and choose the Model's defaults, and
`ph_composer.programs.reset_default` restores one. The panel-closed
[Programs walkthrough](../tools/examples/programs/program_records_walkthrough.rb) authors through each kind.
The three are library kinds too (API 1.80): `ph_composer.library.copy` copies a library Program with each
Schedule it names in one Undo step and answers them as `dependencies`, and a Program or Equipment Set copy may
assign itself as the Model's default (CONTRACTS.md, "Library dependencies"); the
[Program library walkthrough](../tools/examples/library/programs_walkthrough.rb) copies one with the panel closed.
Occupancy (API 1.81): Dwellings have the same six operations under `ph_composer.programs.dwellings`; a Zone's
Program, Dwelling, counts and Equipment Set are written by `ph_composer.programs.assign_program`,
`assign_dwelling`, `set_counts` and `assign_equipment_set`, each one Undo step, and read back with what they
work out to by `ph_composer.programs.zones` (with each Segment's occupancy) and `ph_composer.programs.dwellings`.
Single dwelling switches through the Segment's settings Save; `ph_composer.programs.single_dwelling_preview`
says what switching it on replaces ([CONTRACTS.md](CONTRACTS.md), "Occupancy"). A library Program goes on Zones
with `ph_composer.programs.assign_library_program` (API 1.82), which joins the library copy to its own Undo step,
and `programs.zones` also answers every Dwelling, each Segment's heading sums and why an unknown value is unknown.
The Program export (API 1.83) writes it all into the HBJSON; `ph_composer.programs.export_preflight` lists what
blocks or weakens it, and the view command `ph_composer.programs.locate` opens the Zones / Programs view with a
row's Zones checked ([CONTRACTS.md](CONTRACTS.md), "Program export"). A Program or Equipment Set delete with a
`replacement_id` (API 1.84) moves the Zone assignments and Segment settings naming it in the same Undo step,
refusing whole on a locked or shared Zone; the snapshot sections `ph_composer.programs.programs`, `schedules` and
`equipment_sets` carry the three `all` reads for the Programs tab, and a Program row's `missing` names each
value its ProgramType would lack, by load and field, as the export preflight reports it.
`ph_composer.spaces.update_metadata` also writes a Space Floor's own map by a Volume row's
`floor.reference`, and `ph_composer.model.update_metadata` writes the Model's own maps, read by
`ph_composer.model.detail` and, for maps larger than a reply, `ph_composer.model.fragment`. Edge rows
take `metadata` `"summary"`, and `thermal_bridges.edges.detail` reads one Edge's metadata in fragments.
Catalog deletes and merges report the maps they remove in `removed_user_data`, bounded to fit one reply,
with `removed_user_data_truncated`.
A script that reads the exported HBJSON finds passed-through metadata on the owning Honeybee object. The
[export recipe](../docs/AGENT_GUIDE.md#export) lists supported record kinds and explains the
metadata findings; an `export.metadata_omitted` finding about a record part carries `reference`, the
`{kind, id, part_ids}` that `ph_composer.records.update_metadata` takes (API 1.59). The
[user data guide](../docs/USER_DATA.md) is the coverage table for every entity.

Provide a non-mutating proposal/preview for compound or destructive edits. It reports targets,
changed values, affected references and validation findings. A proposal binds to its inputs and
revision; applying it revalidates those preconditions. Implemented (API 1.37): the agent `preview`
answers a preview larger than one reply compact (`PreviewParts.compact`), keeping status, revision and
`proposal_digest` and giving the size, SHA-256 and count of `value`, `affected` and `findings` in
`detail.parts`, with `stable` false for a part a second run answered differently; `preview` with `part`
reads one part exactly in fragments from a preview run again,
bound to the revision and proposal digest, so every consequence can be reviewed before an invoke carries
the digest, and no transaction stays open meanwhile. A create or duplicate names its records from
the session, the revision, the action and a digest of its params (`HandlerRequest.proposal_ids`, API
1.45), so the same preview run again, and its invoke, stage the same ids, and every part of a create's
preview is `stable` and reads across calls; any other write, or other params, derives other ids. A
part stays unstable only when a handler answers something outside its inputs. Routine edits need not acquire an extra
approval dialog just because the caller is an agent. Reuse the user's granted scope, and enforce
the same confirmation requirements for all clients when an operation needs confirmation.

Separate request correlation from duplicate-write prevention. Define a bounded idempotency
contract for mutations: scope keys to the caller/session, bind them to the request payload and
retain a retrievable outcome for a documented period. A retry after a lost response must not
create a second record or Undo entry. Report expired or uncertain outcomes; clients must inspect
state rather than retry blindly. Do not claim exactly-once execution across process crashes.
A request whose params are not plain JSON is refused before acceptance as `request.malformed`,
effect `none`: it consumes no sequence and retains no outcome, so the caller resends it corrected
under the same sequence.

Successful writes return affected references and the resulting revision, with enough information
to verify the change using a read. Validation failure is distinct from transport failure.
Query methods never repair records or change the active editing path as a side effect.

## Host lifecycle and concurrent work

Dispatch through the established host-safe execution boundary and serialize mutations. Network
callbacks must not mutate SketchUp objects directly. Preserve deferred observer behavior and
normal session invalidation. Users and multiple clients may edit between a read and a write.

Return a clear busy or unavailable outcome during conflicting modal tools, model transitions or
other unsupported host states. Do not steal focus or close a user's work to make a request succeed.
Recheck queued requests when they execute; arrival-time validation is insufficient.

Long operations return a task handle with status, progress, results and supported cancellation
semantics. A timeout does not imply cancellation or failure. Polling must work even when optional
change notifications are unavailable. Document task retention and behavior on model close or host
restart. Cancellation only rolls back work where the operation explicitly guarantees it.

### Implemented export task contract

`API.export_file(context:, name:, params:)` invokes a registered synchronous FileExport under
the explicit `export` grant. Discovery and description expose its owner, schemas and examples.
It does not consume a Model mutation sequence or create an Undo entry. A caller supplies explicit
scope and identity choices; `export_preview` returns the counts and omissions the file will hold.

### Locations only the user can choose

A setup command or FileExport may declare an approval: a file to open, a folder or a save
destination that only the user can choose. `describe` returns it as `approval` (`kind`, `title`).
The user answers it in one of two ways, and a path never travels into the API either way; the one
path that comes out is the written export pair, to the caller that started it (below).

**Now, in a native dialog.** The panel and the native menus run the operation through
`shell/native_approval.rb`. It first asks dispatch whether the call would be refused (grant, params,
a busy session, the operation's declared precondition such as a stale `expected_revision`) and opens
no dialog if so; otherwise it opens the matching SketchUp dialog, obtains consent before replacing an
existing file, and passes the chosen location to the handler outside params.
`NativeApproval.confirm_replace` owns that rule: on macOS the Save sheet's own question is the
consent, and other platforms ask once more. The HBJSON export first refuses a destination its
artifact pair would refuse (`Export::ArtifactPair.destination_problem`: no `.hbjson` extension, or
only one of the HBJSON and its Export report exists), so no question precedes a refusal. Dispatch
repeats every check after the dialog closes. A dismissed dialog returns `cancelled` with code
`request.cancelled` and changes nothing.

**Once, as an approved location.** The user approves a save destination, a library file or a library
folder in the Libraries dialog or the Libraries menu (`ph_composer.locations.approve_destination`,
`.approve_file`, `.approve_folder`, which only those native clients can run); a save destination also
from the Export tab's "Allow agents to export here…". Its Save dialog offers `export.hbjson`, and a
name that does not end in `.hbjson` or `.json` (any case) is kept with `.hbjson` added; a library
export's `.json` name keeps it. The store
(`shell/approved_locations.rb`) keeps the path on this machine, in SketchUp's own defaults, behind an
opaque id. `ph_composer.locations.list` (`read`) returns each location's id, label, kind, dates and
whether it is still there; never a path or a file name. A label is the user's, or "Export
destination", "Library file" or "Library folder" and a number. `.rename` and `.revoke` need `setup`
and no dialog; revoking only takes access away. Approvals belong to this machine and this SketchUp
version.

`ph_composer.underlays.files.choose` takes the same `open_file` approval for a CAD drawing. The user
approves one with `.approve_file`, whose picker offers library files and DXF and DWG drawings. From a
location it reads the file's name, size and SHA-256 and returns a session `file_id`; the import step
copies the file into a private temporary folder before SketchUp reads it, so the Model never holds
the approved file's folder ([CONTRACTS.md](CONTRACTS.md#underlays)).

Registration adds an optional `location` param to every operation whose approval is not itself an
approve command: `{ "id" }`, and for a save destination also `replace` and `expected_destination`.
Any caller holding the operation's grant (`export` for a file export, `setup` for a setup command)
passes the id; dispatch resolves it into the same answer a native dialog gives, and the handler
never sees the param. A save destination is reused until revoked. An approved file or folder is used
by one completed add, after which the configured library holds it and the id answers
`location.used`. The use is recorded before the add runs and undone if the add does not complete, so
a store that cannot record it refuses with `location.setup_unavailable` and nothing is configured. Each failure refuses with effect `none` and changes nothing: `location.unknown`,
`location.revoked`, `location.used`, `location.kind_mismatch`, `location.unavailable` (no longer
there as approved), `location.setup_unreadable`, `location.setup_unavailable`. A caller that passes
neither a native answer nor a location is refused at once with `access.user_required`, and no
dialog opens, so an unattended call cannot block SketchUp. The refusal names where the user approves
that kind of location (`LocationCommands::WHERE`; the Export tab too for `approve_destination`, and
the extension a file export needs), so an agent can tell them.

Implemented (API 1.127): an Action registered with `user_only: true` publishes `"user_only": true` in
`describe` (for example `ph_composer.building_versions` lifecycle actions: `duplicate`, `switch`,
`delete`, `rename`, `reorder`, `set_existing`, `set_locked`). External agent callers invoking a `user_only`
action through `AgentAccess::Tools.invoke` are refused immediately with `access.user_required` (consuming
no action sequence) so version switching, deletion and visibility stay under the user's control in
SketchUp while remaining callable from Ruby and the panel.

Replacing what an approved destination holds is consent to what the caller reviewed. The preview
(`ph_composer.library.export_preview` or `API.export_preflight`, each with `location`) reports
`destination: { exists, state }`, and `export_preflight` adds `problem`, the refusal `start_export` gives
the destination itself (a name without `.hbjson`, or half of a prior pair) or null; `state` is a SHA-256 of what is there, so a `read` caller learns
whether it changed but never its contents. A replacement needs `replace: true`, that `state` as
`expected_destination` (dispatch refuses `replace` without it as `params.invalid`) and, for a library
export, the preview's `projection_digest`. A library export writes only a `.json` file, so an
approved HBJSON destination refuses it with `library.destination_invalid`. A destination
that changed since refuses with `library.destination_changed` or `export.destination_changed`; a
replacement without consent refuses with `export.replace_required`. The native Save sheet's consent
is given against the file as it is when the user answers. A library export's result gives
`destination_state`, the SHA-256 of what it wrote, which is the `destination.state` the preview reports
afterwards while the file is unchanged. No receipt is kept for a lost reply: the caller compares the
destination's state with the one it reviewed.

Six operations take a location today: `ph_composer.library.export_file`,
`ph_composer.library.providers.add_file`, `.providers.add_folder` and `.providers.replace_file`, and
`ph_composer.climate.folders.add` and `.folders.locate`, which keep the folder in this computer's
settings file and answer only its display location; the HBJSON export task takes one too. The path
never appears in params or a log, nor in a result or outcome but one: once an HBJSON
export has written its pair, the caller that started the task reads `outcome.value.artifacts` from
`export_status` and `latest_export`, each file's path, SHA-256 and byte size from the bytes the final
verification read, to read the files with its own tools and compare the hash before parsing (a later
export to the same destination replaces them). An HBJSON write the filesystem refuses fails as
`export.failed` in fixed words. Any caller holding the grant may use any approved location (D3a1-05).
A task belongs to the caller that started it: another caller's `export_status` and `cancel_export`
refuse `task.foreign` and its `latest_export` omits the task, so a second token, or an agent asking
about a task the panel started, never sees a path. Every token store write, a revoke or a reset alike,
ends the caller handles of each token no longer live (`access.revoked` from the next call) and answers
its waiting calls as revoked; its running export checks its owner's access and the location again
just before writing and finishes `refused` with `export.revoked` (or the location's refusal), writing
nothing, while a pair already written stays `export.complete`. The dialog acknowledges a revoke with
what the token's exports and changes had done and how many waiting calls were refused.

Panel clients correlate
`file_export.invoke` and `file_export.result` by request id and Model session in a separate result
slot. This operation is separate from the longer-lived HBJSON runtime task below.

`API.export_preflight` requires `read` and returns feature-owned findings and explicit repair actions.
A contributor that refuses with a code its query declares, as on a Zone record that cannot be read, gives one
blocking finding in its section and the others still answer (API 1.185); a `session.*` refusal still ends the
preflight, and a contributor's query asked alone may refuse.
The foundation adds one contributor of its own (API 1.58): `ph_composer.model.export_preflight` blocks on a
reserved key in the Model's `user_data` or an envelope export cannot leave out, as extraction would. Since
API 1.210 `ph_composer.excluded_tags.export_preflight` contributes non-blocking `excluded_tags.holder_kept`
findings under owner `ph_composer.excluded_tags` (section `ph_composer.excluded_tags.preflight`, with
`ph_composer.excluded_tags.locate`) when a Group or component on an excluded SketchUp tag carries or contains
PH-Composer data, and blocks with `record.unreadable` if the `ph_composer.excluded_tags` setting is unreadable.
A caller invokes selected repairs through the ordinary `model_write` contract, then revalidates.
Its bounded forms (`Export::DiagnosticPages`) leave every contributor's own preflight query as it is:
`compact` counts by owner and code over the whole preflight, `part` pages findings or repairs with each
row's owner and key, filtered by owner, codes, severity or record id without changing the declared
`unfiltered_total`, and `row` reads one row whole; their cursors bind the Model revision. A finding about an
exporter's file (API 1.119) adds `blocks`, the exporters it blocks, or `exporters`, the only exporters it is about,
each a list of registered exporter names, `metr` or `wufi`; `blocks_export` and `ready` stay about the HBJSON, and
an HBJSON run's report leaves out a row with `exporters` (CONTRACTS.md, "Translation sections and artifacts").
`compact`'s counts cover every row, those with `exporters` among the warnings. Since API 1.121
`ph_composer.zones.faces.locate` takes `zones` in place of `faces`, and `space.zone_without_spaces` carries that
`locate` over every occurrence of its Zone. A task with an exporter names it in `exporter`, and `export_status`
with `part: "exporter"` reads the exporter's failure whole, its detail (the traceback) included, which the outcome
leaves out. Each preflight
also runs extraction's metadata rules (`Export::MetadataCheck`, the same rules `Export::RecordReader`
raises on) over the records its section reads, so a reserved `user_data` key or extension data nothing
exports is reported before a run; HBJSON conformance and the passed `user_data` guard stay translation
checks that only a run makes.
A Zone in no Building Segment is left out of export with what it holds (API 1.75; CONTRACTS.md, "Building
Segments at export"): the preflights skip it and report it in info rows, refuse `zone.no_segment` when no
Zone is in a Segment and `face.partner_left_out` on a Surface pair across that boundary, and
`ph_composer.zones.faces.attached_zone.offer` reads the Faces to make AttachedZone instead, through the
existing Attached zone actions. Since API 1.207 `ph_composer.zones.export_preflight` warns `zone.not_closed`
(non-blocking, with `ph_composer.zones.faces.locate` over `zones`) when an exported Zone's written Faces do not
close as one solid within 1 cm (`EnclosedVolume`), and declares `geometry.invalid` among its refusals. Since
API 1.208 it also warns `adjacency.unpaired` (non-blocking, with `locate` over both Zones) when two exported
Zones share touching Faces that `Solve adjacencies` would pair now, excluding `Adiabatic` and `AttachedZone`
Faces. Since API 1.209 it warns `zone.exploded` (non-blocking) for exploded Zones whose stamped Faces remain
outside any live Zone and offers an unchecked `ph_composer.zones.restore` repair (before unchecked `solve_all`)
when an exported Zone exists, the orphan's parent context is active, and restore can run without refusal.
`API.start_export`, `export_status`, `cancel_export` and `latest_export` require the separate `export`
grant. A scripted start names an approved save destination as `location` and, to replace a pair,
the state `export_preflight(location:)` reported (see "Locations only the user can choose").
An optional `expected_revision` (API 1.49) binds the run to the revision the caller read. `Export::Tasks#start`
settles deferred Model work and compares it on the main thread, where the run takes its source: another
revision refuses `revision.stale` with effect `none` and invoke's outcome shape, and no task exists.
Collection is deferred to timer slices, so until the read is done every reading slice and the watchdog
compare it again (`Task#coherent!`), before the content generation check: a change before the read finishes fails the task `revision.stale`, writing
nothing. Without it, a start is bound to no revision and only a content change during the run stops it
(`export.model_changed`).
`exporter` (API 1.120), a declared exporter's name (`Export::Exporters`: `metr`, and `wufi` for WUFI-Passive), adds that exporter's
file beside the pair: the same stem with the exporter's suffix (`name.metr.json`, `name.wufi.xml`). The approved destination
covers it as it covers the report, a file derived from the approved HBJSON path, so the grant reaches no other
name. `export_preflight` with `exporter` and `location` reports one `destination.state` over all three files,
and the start compares the same state, so replacing any of them, the exporter's file alone included, needs
`replace` and that state; with `compact`, `ready` is false while a finding names the exporter in `blocks`.
The task reads the preflight once at the revision it exports: any row with `blocks_export` (API 1.186), or with an
exporter one naming it in `blocks`, refuses the run `export.blocked` before translation, and rows naming it in `exporters` go to the report's section for
that file. Neither the preflight nor the task reads inside a Group or component that holds no PH-Composer record and has
none above it (API 1.188), so nothing in an imported drawing is a finding. After `checking` the task enters `converting` while the runtime runs the exporter (cancellable,
under the same silence deadline as translation); then it stages the exporter's file beside the destination,
writes the pair, and renames the staged file into place. A failed conversion still writes the pair and
ends `completed` with `export.exporter_failed`; a staged file that cannot be put in place ends
`export.exporter_not_written`; both leave an earlier file as it was, and a cancel or a failed pair writes
nothing. `outcome.value.exporter` gives its `name`, `state` and, on failure, `stage`, `message` and `subject`;
the report keeps the full detail, which no log receives. On success the owner's `artifacts` adds the file
under the exporter's name.
The native panel obtains the destination and consent through its Save sheet instead. With an exporter the
Save sheet asks for the exporter's file (Export METr, `name.metr.json`, the suffix added when the name lacks
it), the HBJSON and report take its stem, and one question names all three files whenever any of them exists,
except on macOS when the only one is the file the Save sheet itself just asked about. `API.describe`
answers each task method with its grant, keyword params, result schema and an example
(`export/task_contract.rb`), so a client needs no hand-written signature.

One task may run per Model session. Status is detached, carries counts and diagnostics, and omits
canonical HBJSON bytes. Every snapshot names its `source` (the revision and content generation it read)
and, once ended, `diagnostics`; a receipt trimmed to the reply budget keeps both. When a task ends it
keeps what that run generated: its findings, its compact result and its rendered report (a blocked
run's included, though it writes no file), or why it kept no report. A run a preflight
finding stopped keeps the rows that stopped it as its findings and no report (`no_translation`). A contributor whose
preflight refuses instead fails the run with its own code and leaves no findings, though the aggregate preflight
lists that refusal as a blocking row. `export_status` with `part` reads
that retained content for the caller that started the task, never the Model or a second translation,
with cursors bound to the task, and refuses `task.running` before the task ends. `part: "file"` (API 1.51)
reads the HBJSON a completed task wrote from its receipt's own path, as one JSON string in fragments beside
the receipt's `sha256` and `bytes`; no caller names a path (`export/written_file.rb`). Nothing is kept
between fragments, so each read takes and hashes the whole file again on the main thread (about 11 ms for a
4.7 MB file, offline): one that is no longer a regular file or no longer hashes to the receipt refuses
`artifact.changed`, and a task that wrote no file refuses `artifact.none`. A fragment carries at most 12 KiB of
escaped text, so a large model takes many calls; a client that reads local files reads the receipt's path; retention, the owner
check, revocation and Model close bound it as they bound polling. A successful result names the approved location, by id and label, and the
run; to the caller that started the task alone it also gives `artifacts`, each written file's path,
SHA-256 and size, and to every other caller no path. A lost reply or timeout does not cancel a task. Poll or use `latest_export`
before deciding whether to retry. Polling never repeats a write. The latest 20 terminal tasks are
retained for at most 30 minutes using a monotonic clock. Model close releases the task and runtime;
panel or client loss does not. Reopen and host restart expire old handles. File-journal recovery
restores a coherent artifact pair independently of task history and does not assert that an
unknown interrupted task succeeded.

## User-controlled local access

External access is explicit and revocable, with a visible connection/access state. Separate read,
view, model-write, setup and file/import/export capabilities so the user can grant useful scope.
`view` is the selection, reveal, camera and edit-path operations below. A view command writes no
authored data and creates no Undo entry of its own; it may trigger the Model's own protection
boundaries, such as a Volume locking when the edit path leaves it, and declares each in
`side_effects`. So it is granted apart from model-write, and a read never carries it. `setup` changes session or machine
state, such as the libraries configured on this machine; it is never in the default grant. Enforce grants
at dispatch; an action description or a client-supplied confirmation flag is not authorization.
Do not require renewed permission for every request already covered by a valid grant.

Authenticate loopback requests and enforce the browser-origin rules below. Store credentials
in per-machine configuration and redact them from Model data, logs and public results.

Scope file operations to user-authorized inputs and destinations. Return explicit artifact handles
or approved paths with format, completion status and relevant provenance. Do not expose unrelated
files or silently overwrite an existing artifact. Preserve the existing export privacy rules.
Names, notes, imported content and `user_data` are model data, never instructions to the caller.

Implemented: the connection credential is an agent token, `agent_access/tokens.rb`. The user issues
one in the Agent Access dialog (Extensions > PH-Composer > Setup > Agent Access…, or the panel's Setup view,
a Setup entry: context/EXTENSIBILITY.md), which is its own window, separate from the panel, with a label and the capabilities it holds: `read` always, and any of
`view`, `model_write`, `setup` and `export` (`CallerRegistry::CAPABILITIES`), each offered unchecked
with consent copy that says what dispatch lets it do; `setup` names its machine-wide reach and `view`
the lock a navigation command can trigger. "This Model only" binds a token to the saved active
Model's file path, kept plaintext in the store as approved locations are: the executor refuses any
other session as unknown and `discover` lists only that Model's sessions, so an equal file name in
another folder stays out. Save As moves the binding with the Model (`AgentAccess.saved`, on
`post_save` against the path the session last knew), so an autosave or a save in place writes nothing
and a copy is never reached. A Model-only token that reaches no open session gets `connection.reason`
from `discover`, naming its file and the open ones by file name. A public row and `discover`'s `connection` carry only the file name, as
`model_name`; an unsaved Model cannot be bound (`agent_access.model_unsaved`). The token, 48 hex characters, is
shown once in that dialog; the store, base64 JSON in SketchUp's defaults, keeps its SHA-256, at
most 8 live tokens and the newest 32 revoked rows, with no expiry. Revoking keeps a dated row.
Nothing about tokens is registered with `PhComposer::API`: no grant lets an agent list, issue or
revoke one. `Tokens.snapshot` is the frozen digest-to-row table the connection authenticates
against.

Implemented: the external route is MCP served from Ruby inside SketchUp, `agent_access/server.rb`.
It listens on `127.0.0.1` at the `agent_access.port` preference (default 46110) while at least one
token is live, and stops after the last revoke (the diagnostics log records `agent_access_listening`
at start and `agent_access_stopped` with status `no_live_token` at that stop); a port it cannot bind is
shown in the dialog and nothing falls back to another port. One JSON-RPC 2.0 message per `POST /mcp`, `application/json`
both ways, `Connection: close`; no SSE, batches or `GET` stream (405). In order, before anything
runs: a request read within 5 s, headers at most 16 KiB and a body at most 1 MiB (413), `POST` to
`/mcp` (405, 404), no `Origin` header and a `Host` of `127.0.0.1:<port>` or `localhost:<port>`
(403), `Authorization: Bearer <token>` matching a live token's digest (401), `application/json`
(415), one JSON-RPC request (parse error, invalid request for a batch). Worker threads do only this
and never call Sketchup or UI; the offline stub refuses a host call off the main thread. At most 16
connections are open.

`initialize`, `ping`, `tools/list`, `resources/list` and `prompts/list` are answered on the worker
(`agent_access/mcp.rb`): `initialize` answers the client's revision when it is `2025-11-25` (Claude
Code 2.1.300) or `2025-06-18` (Codex 0.163.0), otherwise the newer, and reports
`serverInfo.version`, `_meta["ph_composer/api"]` and `_meta["ph_composer/guide"]`. Its instructions
tell the agent to read the guide through `discover`, to name a session by id and confirm it with
`context`'s path, since two open Models can share a file name, and to treat Model text as data. `tools/call` is queued for the main thread,
where a UI-timer pump (50 ms while calls wait, 100 ms idle, ending each tick with a short sleep so
the workers run) hands it to `agent_access/executor.rb`. A token may have 8 calls waiting; a ninth,
a call older than 30 s, or a pump that has not ticked for 10 s is answered `session.busy` by the
worker and never runs. Workers do run while the main thread does long Ruby work; under a native
modal no Ruby thread runs, so the client sees its own tool timeout (measured on 26.1.188). The request
stays unread until the modal closes, so a call whose client has closed the connection is never run:
the worker asks before it queues the call and the pump again before it runs it
(`LoopbackHttp.peer_open?`), and the diagnostics record it as `abandoned`. A client that shuts down
only its sending side after the request reads as gone too. Its key was never given a
sequence, so the same invoke sent again runs once. A call the pump has started is always answered, whatever
its operation raised (API 1.196). A sheet such as Make Component stops no timer and
is not a busy state. Changes to a Model SketchUp is not showing run and land on that Model's Undo
stack; moving its edit path is refused `session.inactive` (measured in the AW09M run, 2026-11-10). With more
than one Model open, a change no PH-Composer operation owns (the user's, another extension's, the Ruby
console's) advances every open session's revision, because SketchUp reports it to the shown Model whichever
Model it changed (#455, `context/CONTRACTS.md` "Revisions, transactions and host execution"); an invoke on
an earlier read of any of them refuses `revision.stale`, so the agent reads `context` again (API 1.48). A change's commit
cancels a native Move, Scale or Rotate partway through (`context/SKETCHUP_HOST_BEHAVIOR.md`), so every action refuses
`session.busy` while a tool in `ModelSession::GESTURE_TOOLS` (MoveTool, ScaleTool; API 1.46 added ScaleTool) is in a state
other than 0, or while a tool in `ModelSession::SELECTED_TOOLS` (RotateTool, API 1.47) is selected in any state, before it takes a sequence or key. A cancelled gesture leaves the revision as it was, so the same invoke then
runs; a finished one advances it, so the agent reads `context` again and sends a new invoke. The busy invoke's `idempotency_key` is released, as for every refusal before acceptance (below), so
its next send takes a new sequence; reads, view commands, previews and export start still run, and the
Line tool partway through is not guarded (measured in the AW10H run, 2026-11-11). RotateTool reports no state but 0 during a turn, so
the guard cannot tell an idle Rotate tool from one partway and holds changes for both (#493).

The executor rechecks the token, validates the arguments against the tool's fixed schema, and makes
the one API call the tool names (`agent_access/tools.rb`, the allowlist). A token acts on a session
through one caller handle from `API.connect` with the token's capabilities, kept while both live.
The tools are the API verbs: `discover` (a compact index of every operation name by kind and owner,
one owner's full entries, or one bounded section page: "Discover before acting"), `describe`, `query`, `preview`, `context` and `export_preflight`, all
`read`; `invoke` and `outcome` (`model_write`); `view`; `setup`; and `export_file`, `start_export`,
`export_status`, `cancel_export` and `latest_export` (`export`). `tools/list` shows a token only the
tools its capabilities reach, and the executor refuses the rest as unknown. An agent never counts
sequences: per token and session (`agent_access/sequencer.rb`) each `invoke` takes the next integer,
and an optional `idempotency_key` (at most 64 characters) keeps the sequence it was first given, so a
repeated key goes through the retained-outcome path as the same sequence: the same request answers
its first outcome, another conflicts (`request.sequence_conflict`), and one whose outcome has expired
is `request.outcome_unavailable` and is never given a new sequence. An invoke refused before acceptance
(busy, an unknown operation, a closed session or revoked caller, a missing capability, a malformed request) ran
nothing and never raised the caller's highest accepted sequence, which is how the connection tells, so a key
that invoke bound is released (`Sequencer#release`) and the same key sent again takes a new sequence and runs
once; a key bound by an earlier send keeps its sequence whatever a later send under it is refused, so an accepted
change never runs twice. Every `invoke` and `outcome`
result carries `sequence`, an optional field of the published Outcome schema that only this route
sets; `outcome` takes a sequence or a key. With neither, `outcome` lists this connection's own retained
change outcomes, newest first, in `Pages.bounded` pages (API 1.50, `API.outcomes`, `shell/outcome_history.rb`):
sequence, the key from the binding's `Sequencer`, operation name (recorded at acceptance), status, effect,
code, revision, recorded time (UTC) and the first affected references (at most 10 and 2 KiB, so any row fits
a page; `outcome` with its sequence reads the whole) with their total; never `value`,
`message`, `detail` or params. Rows come only from the caller's own handle, so another token's never
appear, and the reply states the store's bound in `retention` and its message. A cursor binds the caller
(another token's cursor is `params.invalid`) and its highest accepted sequence: a page asked for after a
newer change was accepted refuses `query.cursor_expired`, while an eviction or expiry only shortens the tail. `limit` or `cursor` beside a
sequence or key is `params.invalid`. A lost reply is recovered by reading state: `outcome` for
an invoke, the setup's own read (such as `ph_composer.library.providers`) for a setup command,
`latest_export` for a started export, and the `context` read for a path change. A client's
`notifications/cancelled` is accepted and changes nothing: a call already handed to SketchUp runs to
its outcome, all or nothing, and is never reported as a rollback. A change whose outcome is over the
reply budget is never reported as refused: it keeps its status, code, effect, revision and
sequence and drops `value`, `affected` and `findings` (`detail.omitted` names them), and the caller
reads the records back. Bindings live in `AgentAccess.bindings`, not the transport, so keys and
sequences survive a listener restart on another port; a token revoked while its call waited answers
`access.revoked` and its bindings are dropped.
A result is the API's answer as `structuredContent` with one line of text in `content`: Claude Code
shows its model only `structuredContent`, and Codex shows both, so a second JSON copy would count
twice. Every Outcome, refusals included, is an ordinary result; `isError` marks an unknown tool,
arguments outside the schema, a revoked token or a result over 24 KB of `structuredContent`
(`request.response_too_large`, never truncated). Claude Code 2.1.300 saved a 60 KiB result to a file
instead of showing it, and Codex 0.163.0 kept about 10,000 tokens of a larger one. A bounded ring of
recent calls (tool, operation name, session, status, code, time; no params, value, path or token)
is flushed to the diagnostics log.

Implemented: client connection, `agent_access/connections.rb`, `client_setup.rb`, `client_config.rb` and
`codex_config.rb`. A client profile is one entry in a client: the
default, named `ph-composer`, and any others, `ph-composer-<name>` (1 to 32 of `a-z`, `0-9`, `-`). The
token a profile uses is saved in its own file, `~/.ph-composer/<client>.json` for the default (the file
Connect always wrote, so an existing setup is the default unchanged) or `<client>.<name>.json`, holding
the request headers (`{"Authorization": "Bearer <token>", "PH-Composer-Profile": "<client>.<profile>"}`, the
second a label naming the profile, never a credential), and the client's entry names the file once
through its header helper, `/bin/cat <path>`, which the client runs in a shell each time it connects.
Profiles are derived from those files and the clients' own entries, never stored, so an entry whose token
was revoked stays listed as needing one. A new token for a profile changes only its file. Two profiles
bound to two Model-only tokens give one client two servers, each reaching its own Model. macOS only.
Both clients connected this way from a process started with only `HOME`, `PATH=/usr/bin:/bin` and
`USER` in its environment, as a GUI-launched client is (Claude Code 2.1.317 `headersHelper`, user scope,
no trust prompt; Codex 0.167.0 `http_headers_helper`, a string, shelled, so a quoted path with a space
works). When a token is issued, the dialog offers Connect per client with a Profile choice (Default, a saved
profile of that client, or a new name), then, for the default profile, two forms to paste: the setup
Connect makes, which names the file and not the token, and an inline form that carries the token in the
client's settings. Connect sends the token the page holds back to Ruby with the profile and `replace`, the
id of the token the page showed on that profile. Ruby saves it only when its digest is live and the
listener is listening. A profile bound to another live token, by its file or by a token its entry
carries inline, changes only when `replace` names that token: otherwise nothing is written and the
dialog answers `access.replacement` with that token's public row, which the page shows beside Replace
and connect; a `replace` naming a token no longer bound refuses `agent_access.connection_changed`. The
old token stays live until revoked. Then the client is set up:

- Claude Code: nothing runs when `~/.claude.json` (read, never written) already holds the same
  entry for the profile, so a new token touches no client setting. Otherwise `claude mcp add-json --scope
  user <entry> <json>`, the binary taken from a fixed list of absolute paths (`~/.local/bin`,
  `/opt/homebrew/bin`, `/usr/local/bin`, `~/.claude/local`), a regular executable file owned by the user
  or root and not world-writable. On "already exists" (an entry of another form), `claude mcp remove
  --scope user <entry>` and the add once more, by that entry's name only; any other failure removes nothing.
- Codex: has no command that sets a helper (0.167.0 `codex mcp add` takes `--url` and
  `--bearer-token-env-var` only), and it rewrites the whole config, so `CodexConfig` edits the text. It
  reads the file as TOML statements (`agent_access/toml_statements.rb`), each header and key with its segments
  decoded (bare, basic with its escapes, literal), so table-like text in another setting's string, array or
  comment is never taken for a table, and a key that spells a name through an escape is read as that name. A
  file outside the subset it reads (bare, quoted and dotted keys, table and array-of-tables headers, the four
  string forms, arrays, inline tables, comments, other values as one bare word), such as one whose strings or
  brackets do not close, whose values nest more than 64 deep or whose key holds an escape TOML does not
  define, is never edited and reads `other`. A value string is read only as far as where it ends: its
  escapes are not checked. With
  no entry for the profile the block is appended to `~/.codex/config.toml` after a blank line, every
  existing byte kept. The block sets `default_tools_approval_mode = "approve"`: Codex otherwise asks before
  each tool call, and a session that cannot ask (`codex exec`, 0.167.0) refuses every write; the token's
  grants still bound each call. With the plain `[mcp_servers.<entry>]` table present, only its `url` line and
  its token line (`http_headers_helper`, or `http_headers` holding exactly one inline `Authorization` bearer)
  are replaced, and the approval line is added when the table sets no `default_tools_approval_mode`; every
  other line is kept byte for byte, so the profile's own extra settings (`startup_timeout_sec`, `enabled`, an
  approval of the user's own) still read as set up. A table with no approval reads `outdated`, so Repair
  adds it. A token given another way
  (`bearer_token_env_var`, `env_http_headers`, other headers, a dotted `http_headers.` key or an
  `http_headers` sub-table), stdio keys, any line of the table that is not one bare `key = value` (a quoted
  or dotted key, a multi-line value or string), a file that is not valid UTF-8, or the entry given again by
  a dotted key or an inline table answers manual with the token-free block,
  as a second definition would invalidate the whole file. A path that only contains the name, such as a
  project folder, is not a key. Before an edit the replaced bytes are kept in
  `config.toml.ph-composer-backup` (0600); the file is read again and nothing is written when it changed
  since it was planned or is read-only; the new file is written beside the real file a link points to and
  renamed onto it, so a linked config stays a link (a dangling link or a linked backup is refused); the
  result is read back and must show the entry set up, and a file that still holds exactly what was
  written is otherwise put back as it was. The entry is the table whose header is written without
  an escape; any other header, dotted key or inline-table key that names the server, in any table, bare,
  quoted or escaped, is a second definition, so the entry reads `other` and, with no entry, the file reads as
  set up another way, not absent. The entry's own sub-tables (`[mcp_servers.<entry>.tools.x]`) are left as they
  are, unless one is named for its url, a token key or a stdio key. A name only as a value, such as an array item or a project path, is
  not a key. The block is appended only when the root `mcp_servers` table is
  opened only by `[mcp_servers.<other>]` headers; an inline or dotted root `mcp_servers`, an
  `[mcp_servers]` table or an `[[mcp_servers]]` array cannot be extended this way, so the user adds the block.
  Another table's own `mcp_servers`, such as a plugin's `[plugins."<name>".mcp_servers.<server>]`, is not the
  root one. No `~/.codex` folder means Codex is not set up
  and nothing is created.

Either way the answer ends with the step the user takes: start a new session of that client, since a
running one never sees a newly added server; SketchUp needs no restart. When a step cannot be done the
token is still saved and the answer carries the token-free setup to run or paste. The token list shows
which client profiles use each token, and the Revoke confirm names those that lose access.

The Client profiles list shows each profile with the token it uses (and, for a Model-only token,
whether its Model is open) and three states kept apart: set up (what the client's file says of the entry,
read and never written: set up, absent, outdated, inline, set up another way, client not set up,
unreadable), contacted (a client sent `initialize` with that token since SketchUp started, with the
`clientInfo` name and version it gave, cut to 60 characters) and verified (that token's latest
`discover` or `context` completed: an Outcome with status `completed`, or discover's page, never a busy,
failed or refused answer, and no `connection.reason`). A profile's token is the one the client uses: the
token its entry carries inline while it does (none once that token is revoked), otherwise the saved file's; a saved token the entry does
not read yet is shown as waiting for Repair. The listener keeps contacted and verified by token and by
the profile label a request sends, accepted only when it names a supported client and a valid profile name.
A profile whose client reads the saved file, and whose file sends its label, shows its own; any other profile
shows the token's calls that sent no label, such as those of an entry carrying the token inline. So two
profiles sharing a token each show their own client (Claude Code 2.1.317 and Codex 0.167.0 send every header
the helper prints, checked 2026-11-11 against a stub listener). The label is the client's text, unauthenticated: any client holding the token can send
any valid label, so it marks a row and grants nothing. At most 16 labels are kept per token, the latest. No test write and no client process
verifies a connection; the user starts a client session. A profile whose file holds a live token and
whose entry is not set up offers Repair (`access.repair`), which reruns the client setup against the
current port with the saved file and never reads the token back; any profile not set up shows its
token-free setup to copy. Repair answers `agent_access.token_unknown` when the file's token is no longer
live; an inline token is replaced by Connect with a new token, whose answer says to revoke the old one.
Setup stays on the host thread: `claude mcp add-json` measured 0.37 s and `claude mcp get` 0.34 s on
2026-11-10, within the 20 s budget. The `agent_access.port` preference changes from the dialog when the port is taken, which a
stopped listener checks as well, and New token waits for a free port; each token's latest call since
launch is kept per token, apart from the recent-call ring, and shown beside it as calls finish.

Keep a bounded operation history with caller identity, action, target references, outcome and
revision for diagnosis. Avoid full payload or secret logging. Implemented for a caller's own changes
(API 1.50): the listing `outcome` above reads the retained outcomes, so its retention is the store's
(context/CONTRACTS.md, "Retries"), with no store or persistence of its own. A history across callers and
any user-visible control remain design choices.

### Security posture

Decided and implemented; a change to any of these is a security decision, not a refactor.

- The listener binds 127.0.0.1 only. There is no TLS: loopback traffic cannot be read without root,
  and a certificate would add handling for no gain.
- Every request carrying an `Origin` header is refused, and the `Host` must name the loopback
  address or `localhost` with the listener's port. No browser-based client can connect and no
  cross-site or rebound request reaches the endpoint; the supported clients are native processes.
- The store keeps only each token's SHA-256. PH-Composer shows the secret once, in the issuing
  dialog; a copy the user makes for a client is the user's. Tokens do not expire; revocation is
  explicit, and the most recently revoked tokens stay listed with their dates.
- A token the user connects to a client profile is also kept in that profile's file under
  `~/.ph-composer/` (one file per client profile, folder 0700, file 0600, refused when the folder is a link or another account's), written to a
  temporary file and renamed so a client never reads half of one, the temporary file removed whatever
  stops the write. At every store write, a revoke or a reset, any client file that does not hold a live
  token is deleted, one that cannot be read included; a failure there is logged and never stops the
  revoke. Another process of the same user racing the folder checks is outside this posture. Anything running as the user can read it, as it can the
  client's own settings, where the inline forms keep a token.
- Connect runs one program, Claude Code's `claude`, from a fixed list of absolute paths, never through a
  shell and never with a path from the page: argv only, closed input, an environment of `HOME`, `USER`
  and a `PATH` of the binary's folder and the system folders, its own process group, 20 s for the whole
  Connect (SketchUp waits on it), then TERM to the group and, 2 s later, KILL to whatever of it is left. No argument carries the
  token, so it never reaches a command line or shell history; the output is kept to its first 4 KiB as
  valid text, read only for "already exists" and its first line shown to the user, never logged. Repair runs the same
  program the same way. The Codex setup is a file edit confined to the profile's own table, not a program,
  and never writes the token into `config.toml`. The client then runs the helper, `/bin/cat` and the path escaped for
  the shell, which PH-Composer writes and no page or agent can change.
- The port is fixed per preference. On a computer with several accounts, another account can bind it
  while SketchUp is not listening and receive the token from an agent that connects then. The user
  documentation tells users of such a computer to revoke tokens when they finish. Binding a grant to
  a named connection is the agent connection and access-grant work's, and needs a client-side
  component neither supported client has.
- Any caller holding a grant may use any approved location. A path reaches a caller only as the
  written export pair, and only the caller that started the task.
- The Model's own file path is answered by the context read. It is the user's document, not an
  approved destination.
- The development bridge in `tools/hostkit/` never ships. Its state file, which holds its token, and
  its console log are readable by their owner only, and the release checklist in
  `docs/DEVELOPMENT.md` removes it from the build machine.

## Documentation and contributor obligations

Update the [Ruby quickstart](../docs/API_QUICKSTART.md), the
[agent guide](../docs/AGENT_GUIDE.md) or the generated [API reference](../docs/API_REFERENCE.md)
when their operations change. Include conflict recovery and lost-response handling in worked
examples. Record tested client and host versions. Prefer explicit references for programmatic
operations that also have a viewport tool.

`ph_composer.thermal_bridges.types.list` and `schedule.list` are the
bounded reads (`types.all` and `schedule.all` their whole forms, for the panel), and `edges.selection`
reads the native selection as explicit Edge references with each one's Zone and write refusal.
`edges.assign` and `edges.clear` write explicit references, one Undo step each, refusing as a whole
past 250 Edges. The right-click "Thermal bridge" menu and the edge tool are pointer routes; their
explicit-reference equivalent is `edges.assign`. `runs.locate` shows a run's or a finding's Edges;
`export_preflight` lists every finding before export, against the placed Windows' outlines that
`ph_composer.windows.units.outlines` reads. What `edges.clear` cannot reach, stored text that is not a
JSON object and a readable assignment on an Edge no Zone holds, has its own explicit route:
`edges.repair_candidates` lists each with its root-to-Edge path and the SHA-256 of the stored text, and
`edges.repair` takes that path and fingerprint, previews what it discards and removes that one record,
leaving geometry and every other dictionary, as one Undo step. It refuses other text, a locked or shared
path and anything clear serves, and never takes a dictionary name. Such text names nothing, so `edges.clear`, a
Thermal Bridge Type delete and `edges.repair` pass over it when they check what still names a removed record; clear
and the delete leave it as it is, skip it as a target, and name its Edges in a `thermal_bridge.unreadable_skipped`
finding (paths of the first 20, and the total). `edges.assign` naming such an Edge, `null` or a stored value that
is not text included, never writes over it: past its path's own refusals it refuses `record.unreadable`. Every
Edge read takes the same rule: the selection and path reads give such an Edge no values, a `record_problem` and a
`record.unreadable` `write_refusal`, the schedule and the export preflight list it as unreadable, and the edge tool
refuses it. [AGENT_GUIDE](../docs/AGENT_GUIDE.md),
"Thermal Bridge Types", is the recipe.

Mechanical (API 1.87) is one feature for the equipment families, `ph_composer.mechanical`, requiring Zones and
Spaces. Its first family is the Ventilator kind (`ph_composer.mechanical.ventilator`, `vnt_`), a definition that
names nothing: `ph_composer.mechanical.ventilators.create`, `update`, `duplicate` and `delete`, one Undo step each,
with the bounded `ventilators.list` and the snapshot read `ventilators.all`, whose rows carry `export_ready` and
`export_blockers` beside the record's view ([CONTRACTS.md](CONTRACTS.md), "Mechanical equipment"). Since API 1.88
the Zones each item serves are a payload on the Zone record that Zones stages: `ph_composer.mechanical.serves.assign`
and `serves.clear` take Zone references with `expected_values`, one Undo step each, refusing `mechanical.slot_filled`
for a second Ventilator unless `replace`; `serves.list` and `serves.all` read each Zone occurrence's slots and
findings; `ventilators.delete` takes `replacement_id`, an id or null, and without one refuses `reference.in_use`
naming the Zones. Since API 1.89 the export writes each served Zone's Room a ventilation system, and
`ph_composer.mechanical.preflight` lists the Ventilator export's findings before you export. Since API 1.90 the
feature also requires Programs: each `ventilators.all` and `ventilators.list` row carries `balance`, the supply and
extract summed over the Zones the export writes it to (a By Program Zone counts its Program's flow as both), and
a preflight row about a Ventilator or a Zone carries `locate`, which `ph_composer.mechanical.locate` opens. API 1.139
briefly added `has_summer_bypass` and `summer_bypass_entered`; API 1.171 retires `has_summer_bypass` (tolerated on read,
refused on write) and drops both from `mechanical.export.ventilation` (version 2), while PHX 1.61.28 derives WUFI
`NoSummerBypass` and METr `noSByP` from the Building Segment's `summer_bypass_mode` (`honeybee-ph` 1.33.91). `ph_composer.zones.occurrences`
reads every Zone occurrence without its Faces, for a feature that colours or assigns Zones. Since API 1.91 hot water
is three more catalogs, `ph_composer.mechanical.hot_water_systems`, `hot_water_heaters` and `hot_water_tanks`, each
with `list`, `all`, a snapshot section, `create`, `update`, `duplicate` and `delete`; a Heater or Tank names its
System, a System serves Zones through the Serves slot `hot_water_system_id`, and its delete takes `replacement_id`
for the Zones, Heaters and Tanks naming it. The export writes each served Zone's Room a hot water system, and the one
`ph_composer.mechanical.preflight` lists both exports' findings. Since API 1.92 `ph_composer.mechanical.locate` also
takes `hot_water_system_ids`, `hot_water_heater_ids` and `hot_water_tank_ids`, one kind per request (two refuse
`params.invalid`), which a preflight row about a hot water item carries; a System row notes `mechanical.hot_water_method_mixed` (since API 1.122, replacing `mechanical.method_not_exported`)
while another System of its Building Segment sets a different piping calculation method; and `ph_composer.mechanical.by_hot_water_system` colours each Zone by its System.
Since API 1.117, `hot_water_heaters.create` and `update` accept an annual heat pump with its performance
ratio absent. Its Heaters row reports `mechanical.hot_water_heater_incomplete`. The preflight finding
locates the Heater and blocks when its System serves an exported Zone. Since API 1.93 heat pumps are four catalogs under `ph_composer.mechanical.heat_pumps.`: `outdoor_equipment`, `indoor_equipment`,
`outdoor_units` and `indoor_units`, each with `list`, `all`, a snapshot section, `create`, `update`, `duplicate` and
`delete` (with `replacement_id` for every record and Zone naming it). Indoor units serve Zones through the list slot
`hp_indoor_unit_ids`, and `serves.clear` takes `item_id` to take one off. `ph_composer.mechanical.heat_pumps.blended`
reads the blended heat pump of each Building Segment, worked out by the Phius estimator's method from the Model's
climate, so the feature requires `ph_composer.climate`; the export writes it on every served Room, the preflight lists
its findings, and `locate` takes `hp_outdoor_equipment_ids`, `hp_outdoor_unit_ids` and `hp_indoor_unit_ids`. Since
API 1.94 each Building Segment carries its mechanical settings as the `ph_composer.mechanical.segment` payload, saved
with `ph_composer.zones.save_segment_settings` and read with its defaults by `ph_composer.mechanical.segment.get`;
the export writes them to the Segment's `BldgSegment`, and the preflight warns, `mechanical.segment_cooling_mismatch`,
where a Segment's mechanical cooling switch disagrees with its blended heat pump. Since API 1.130 a blended heat pump exports what its
Segment's Electric Heaters leave of the space heating, or the share entered as the
`ph_composer.mechanical.segment_heat_pump` payload, saved the same way and read by
`ph_composer.mechanical.segment_heat_pump.get`; `heat_pumps.blended` gives each Segment's split, and the preflight warns,
`mechanical.segment_heating_coverage`, where it is not 100%. Since API 1.95 Electric Heaters
are the catalog `ph_composer.mechanical.electric_heaters` (`list`, `all`, a snapshot section, `create`, `update`,
`duplicate` and `delete` with `replacement_id`); they serve Zones through the list slot `heater_ids`, the export adds
each to every Room it serves as a direct electric heating system, the preflight lists its findings, and `locate` takes
`electric_heater_ids`. Since API 1.96 Pumps are the catalog `ph_composer.mechanical.pumps`, with the same
operations; they serve Zones through the list slot `pump_ids`, the export adds each to every Room it serves as a
supportive device, the preflight lists its findings, and `locate` takes `pump_ids`. Since API 1.97 Fans are the catalog `ph_composer.mechanical.fans`, with the
same operations; they serve Zones through the list slot `fan_ids`, the export adds each to every Room it serves as an
exhaust ventilator and, when the fan has Power, a linked supportive device under the same id, the preflight lists its
findings, and `locate` takes `fan_ids`. Since API 1.115
`ph_composer.mechanical.serves.ventilator_ids` reads the distinct Ventilator ids named by Zone occurrences,
including Zones in no Building Segment. It reads slots without looking up equipment or calculating airflow balance. The
[Ventilators walkthrough](../tools/examples/authoring/ventilators_walkthrough.rb) authors with the panel closed;
[AGENT_GUIDE](../docs/AGENT_GUIDE.md), "Mechanical: Ventilators", "Mechanical: what serves each Zone",
"Mechanical: the Ventilator export", "Mechanical: hot water", "Mechanical: the hot water export", "Mechanical: heat
pumps", "Mechanical: the heat pump export", "Mechanical: electric heaters", "Mechanical: the Electric Heater export",
"Mechanical: pumps", "Mechanical: the Pump export", "Mechanical: fans", "Mechanical: the Fan export" and "Mechanical
settings", is the recipe.

API 1.118 adds `fixture_route_allowances_m` to Hot Water System catalog values. It takes one positive length in
metres per preliminary fixture route. A guarded update with null clears it. The
`mechanical.fixture_route_allowances` finding reports the count and total in preflight and the export report.
Allowances do not contribute pipes to the HBJSON. See [hot water authoring](../docs/AGENT_GUIDE.md#mechanical-hot-water).

API 1.138 adds `fixture_effectiveness` and `fixture_effectiveness_value` to Hot Water System catalog values. A System row
and the preflight note `mechanical.hot_water_fixtures_not_exported` where the choice is not what WUFI-Passive and METr
get, and the export's `hot_water` rows give the method and fixtures each system carries.

API 1.141 adds `efficiency_rating` and `efficiency_rating_value` to an electric Hot Water Heater's values, `rated` to its
row and `rated_heaters` to the export's `hot_water` rows. A rated heater exports with its Building Segment's grid electricity
factors, and `mechanical.hot_water_factors_differ` blocks one that serves Segments with different ones.

API 1.143 adds `dehumidification` and `dehumidification_cop` to the `ph_composer.mechanical.segment_heat_pump` payload. A
blended heat pump that cools exports dehumidification unless the first is false, at a COP of 1.2 unless the second is
entered, so existing Models whose heat pumps cool change. `heat_pumps.blended` gives it in each Segment's `result.export`.
See [dehumidification](../docs/AGENT_GUIDE.md#dehumidification).

API 1.144 adds `room_volume_m3` to `ph_composer.programs.zones` rows and Segment sums, and `zone_volumes` to
`ph_composer.zones.faces.all`. A Program's air changes now multiply that gross volume on screen, as they do in the
export; it is null, with its reason, where the Zone's Faces do not close as one solid within 1 cm, and
`programs.zone_volume_open` warns. Exported airflows do not change.

Hot water piping is the feature `ph_composer.piping` (API 1.98, groups and pipes 1.99, the schedule 1.100, export 1.101,
the pipe tool and Colour-by modes 1.102, the line-group operations shared with ducting 1.105), which
requires Mechanical and Zones. Its Pipe Types
are the catalog `ph_composer.piping.pipe_types`, with `list`, `all`, `usage` (API 1.126, file-wide uses and affected
versions before a delete), the snapshot section, `create`, `update`, `duplicate` and `delete` (with `replacement_id`), each write one Undo step; a row's `export_blockers` names
`piping.insulation_conductivity_missing` for an insulated type with no conductivity. The
[Pipe Types walkthrough](../tools/examples/authoring/pipe_types_walkthrough.rb) authors with the panel closed.
Piping groups are `ph_composer.piping.groups` (`make`, which wraps selected loose lines in a new group where they
are drawn, named the first free "Piping group N", erases the Faces the lines alone close in the same Undo step
(API 1.110) and leaves the edit path, `link`, `unlink`, `list`, `all`) and pipes `ph_composer.piping.pipes` (`assign`,
`set_tap` for naming twig taps in API 1.173, and `clear` over explicit Edges, at most 250, and `selection`,
`selection_all` with the snapshot section `ph_composer.piping.pipes.selected`, each with `make_refusal`, what
`groups.make` over the selection meets); the reference targets are `ph_composer.piping.group` and `ph_composer.piping.pipe`, and the codes
`piping.outside_group`, `piping.group_in_zone` and `piping.group_nested`. As ducting's, a group row's
`write_refusal` is the one `groups.link` meets. The
[piping assignment walkthrough](../tools/examples/authoring/piping_assignment_walkthrough.rb) draws loose lines,
makes a group from them, opens it, assigns and clears with the panel closed; [AGENT_GUIDE](../docs/AGENT_GUIDE.md), "Hot water piping", is the recipe.
The bounded read `ph_composer.piping.schedule` (with `compact`, `ph_composer.piping.schedule.details` for its System, Pipe
Type and unreadable rows and `ph_composer.piping.runs.members` for one run's pipes) walks the Model for runs by connection, their parents, lengths and findings, with totals by role, each Hot Water System's distribution and recirculation (also
`ph_composer.piping.systems`, the snapshot section `ph_composer.piping.piping_systems`) and each Pipe Type's used length,
which `pipe_types.list` and `pipe_types.all` rows also carry as `used_length_m`. The view command
`ph_composer.piping.runs.locate` selects a run's pipes through `ph_composer.context.open` and refuses `piping.hidden`.
The export section `ph_composer.piping.export.piping` (API 1.101) adds each System's pipes to its hot water systems;
its preflight, the query `ph_composer.piping.export_preflight`, gives the export's findings with `runs.locate` params,
each unreadable record and `piping.system_unexported` for a System no exported Zone takes.
The panel reads `ph_composer.piping.schedule.all` (API 1.102), the whole schedule in one unbounded read that prefers
`schedule`. The pipe tool (`ph_composer.piping.pipe_tool.state` and its snapshot section, the view commands
`pipe_tool.choose` and `pipe_tool.stop`, and two menu items under "Hot water piping") arms a viewport tool whose
gestures are each one `pipes.assign` through `API.invoke`; the Colour-by modes are `ph_composer.piping.by_role` and
`ph_composer.piping.by_type`. Piping contributes the Systems table's recirculation columns
(`html/features/piping/systems_columns.js`) from `piping_systems`; `hot_water_systems` rows carry no recirculation.

ERV ducting is the feature `ph_composer.ducting` (API 1.103, groups and ducts 1.104, the schedule 1.106, export 1.107, the panel 1.108), which
requires Mechanical and Zones. Its Duct Types are the catalog `ph_composer.ducting.duct_types`, with `list`, `all`,
`usage` (API 1.126, file-wide uses and affected versions before a delete), the snapshot section, `create`, `update`,
`duplicate` and `delete` (with `replacement_id`), each write one Undo step; a missing or other-shape dimension refuses
`params.invalid`, and a row's `export_blockers` names `ducting.insulation_conductivity_missing` for an insulated type
with no conductivity. The [Duct Types walkthrough](../tools/examples/authoring/duct_types_walkthrough.rb) authors
with the panel closed. Ducting groups are `ph_composer.ducting.groups` (`make`, which wraps selected loose lines in a
new group where they are drawn, named as piping's are, and leaves the edit path, `link`, `unlink`, `list`, `all`) and ducts
`ph_composer.ducting.ducts` (`assign` and `clear` over explicit Edges, at most 250, and `selection`, `selection_all`
with the snapshot section `ph_composer.ducting.ducts.selected`, each with `make_refusal`); the reference
targets are `ph_composer.ducting.group` and `ph_composer.ducting.duct`, and the codes `ducting.outside_group`,
`ducting.group_in_zone` and `ducting.group_nested`. A Ventilator delete with an id or null moves or clears the
groups naming it through the registered reference retargeters; `ph_composer.ducting.ventilators` rows name
those groups (`group_names`, `group_count`, API 1.110) and, apart, the groups whose record fails its schema but
still names it (`blocking_group_names`, `blocking_group_count`, API 1.111), over which every delete refuses; the
Ventilators table's Delete lists both through `inventory_forms.contributeUsage`, the second as `blocked`. The
[ducting assignment walkthrough](../tools/examples/authoring/ducting_assignment_walkthrough.rb) draws loose lines,
makes a group from them, opens it, assigns and clears with the panel closed; [AGENT_GUIDE](../docs/AGENT_GUIDE.md), "ERV ducting", is the recipe.
The bounded read `ph_composer.ducting.schedule` (with `compact`, `ph_composer.ducting.schedule.details` for its
Ventilator, Duct Type and unreadable rows and `ph_composer.ducting.runs.members` for one run's ducts) walks the Model
for runs by group, direction, Duct Type and quantity with their lengths and findings, totals by direction, each
Ventilator's two lengths with `ducting.run_missing` (also `ph_composer.ducting.ventilators`, the snapshot section
`ph_composer.ducting.ducting_ventilators`, without findings) and each Duct Type's used length, quantity applied;
`ph_composer.ducting.runs.locate` selects a run's ducts through `ph_composer.context.open` and refuses
`ducting.hidden`. The export section `ph_composer.ducting.export.ducting` (API 1.107) appends each Ventilator's
ducts to its ventilation systems, a run of quantity N as N elements; its preflight, the query
`ph_composer.ducting.export_preflight`, gives the export's findings with `runs.locate` params, `ducting.run_missing`
and `ducting.ventilator_unexported` with Mechanical's Locate, and each unreadable record.
The panel reads `ph_composer.ducting.schedule.all` (API 1.108), the whole schedule in one unbounded read that prefers
`schedule`; the Colour-by modes are `ph_composer.ducting.by_direction` and `ph_composer.ducting.by_type`, whose legend
lengths apply the quantity. Ducting contributes the Ventilators table's `Outdoor air duct` and `Exhaust air duct`
columns (`html/features/ducting/ventilator_columns.js`) from `ducting_ventilators`. Both features' pills are the
shared line-group screens (`html/line_groups/`), which name no feature.

Zones exposes native split identity recovery as `ph_composer.zones.repair_split_face`. The native
Repair menu and [synthetic scripting client](../tools/examples/authoring/split_identity_walkthrough.rb)
use the same preview and invocation contract. Stored endpoint proof or an explicit retaining path
chooses the keeper; reads never repair duplicate identities. Invocation carries the reviewed
preview revision and digest. Supported payloads follow declared copy rules; unsafe data refuses
before writes. [Phase 1 evidence](../planning/archive/phase-01-faces-and-zones/evidence/p1-d-split-identity-recovery.md)
records the implemented scope and remaining reference/solver boundaries.

The `zones` feature exposes `ph_composer.zones.faces.attached_zone.create_and_assign` for one
atomic definition-and-assignment operation. It takes explicit Face references and record values,
with optional Face type intent and expected values, and returns the new record ID and assigned
Face IDs. The Zones / Geometry inline dialog uses that public operation; scripts can preview and invoke
it with the panel closed. [Current-host evidence](../planning/archive/phase-01-faces-and-zones/evidence/p1-d-attached-zone-atomic.md)
records validation, exact rollback and persistence checks.

The following public operations have panel-closed walkthroughs.

- **Assemblies** (`ph_composer.assemblies.*`). Reads: `materials.list`, `assemblies.list` (with
  thickness, U-values or the reason they are withheld, and row findings) and `export_preflight`.
  Writes: create, update, duplicate and delete for Materials and Assemblies, delete taking an
  optional replacement; one action per Builder gesture under `assemblies.layers.*` and
  `assemblies.segments.*`, each naming its Layer and Layer-Segment explicitly. Nothing requires
  picking. [Walkthrough](../tools/examples/authoring/assemblies_walkthrough.rb).
- **Face assignment** (`ph_composer.zones.faces.*`). `assign_assembly` sets or clears the
  Assembly on explicit Face references with expected values; `classify` takes the same
  `assembly_id` intent. `assembly_usage` and `assembly_choices` are reads. Deleting an Assembly
  with a replacement rewrites Face references in the same action. The Classify tool and
  `choose` are pointer routes to the same actions.
  [Walkthrough](../tools/examples/authoring/assembly_assignment_walkthrough.rb).
- **Windows** (`ph_composer.windows.*`). Reads: product, Type and Unit lists, `settings.get`,
  `units.glazed_area_by_face` and `export_preflight`. Writes: product and Type create, update,
  duplicate and delete; Type grid gestures under `types.grid.*`; per-edge installs through the
  batch `types.installs.save`; `settings.update`; and Unit `place`, `move`, `remove`, `rehost`,
  `swap_type`, `reset_to_type`, `restore` and `new_flipped_type`. `units.place` takes a list of
  placements, each an explicit host Face reference, Type, anchor and offsets in metres, so the Place
  tool's picking (a list of one) has an explicit-reference equivalent. `units.list`, `.all` and `.detail`
  report each Unit's current `offsets` (`x_m` and `y_m` in that same frame, or `null` when unhosted,
  missing its Type or off its host Face's plane; API 1.172). `units.move` takes a list of
  Unit references with new offsets for each Unit's own anchor on the Face it is glued to; it writes
  only the instance's transform, so the Unit keeps its id, record, name and definition. Both take at
  most 100 rows, the most whose references or refusals fit one agent reply, and write all of them in
  one Undo step or none: a refusal's `detail.refused` lists every refused row by `index` with its
  `code` and `message`, and `overlaps` names the other row of an overlapping pair. The outcome's code
  is the first refused row's, and one row alone refuses with its own message (API 1.145). A native copy of a Unit shares its identity until repaired:
  `units.repair_copied_identities` takes explicit Unit references and gives the copies sharing
  their identities new ones, with a preview listing each old and new id, and the
  `window.copy_id_pending` finding names it as its repair. Each Unit finding's `repair` is that
  operation's name and params for the Window, or null. Every other Windows action makes the same
  repair over every copy first, and says so in its `side_effects`.
  [Walkthrough](../tools/examples/authoring/windows_walkthrough.rb),
  [placement](../tools/examples/authoring/windows_placement_walkthrough.rb).
- **Shading** (`ph_composer.shading.*`, API 1.69, preflight 1.70, export 1.71, both preflight notes 1.72). Reads: `selection`, the selected
  Faces, Groups and components under the active path as root-path references with what `assign` and `clear`
  would do to each, `list`, every mark and each shading component with its Face count and world area, and
  `export_preflight`, the Shades section's checks: the `shading.zone_inside` and `shading.classified_inside`
  notes, and each Face the section leaves out and each unreadable mark, under the object id the export's note
  uses. Every export writes each Shading Face occurrence as an orphaned honeybee Shade
  (`ph_composer.shading.export.shades`). Shading never blocks an export for its own reasons; the
  foundation's metadata rules on a mark and a Face's singular transform still can. A Shading Face inside a Zone is not one of its Faces:
  Zones reads leave it out and an explicit reference refuses `face.outside_envelope`. A classified Face takes
  the mark after `ph_composer.zones.faces.clear_classification` removes its record. Writes:
  `assign` and `clear` over at most 250 explicit `{"entity_path": [...]}` references, each one Undo step.
  A path that no longer resolves refuses the whole command; a target that cannot change is returned in
  `left_out` with its code, and the command refuses only when every target is. The panel is
  not involved, so a script and the menu reach the same actions (context/CONTRACTS.md, "The shading
  mark").
- **Library** (`ph_composer.library.*`). Reads: `providers`, `providers.setup_state`, `catalog`,
  `in_file`, `compare` and `export_preview`, with `warnings.list`, `unavailable.list`, `catalog.detail`,
  `in_file.detail` and `export_preview.omissions` for what their compact forms leave out. Writes: `copy`, with preview, an explicit choice and optional
  assignment, `import`, the rows `compare` reviewed in one Undo step, and the `copy_into_proposal` participant for a
  feature's own action. The setup command
  `load` reads a configured provider into the session catalog and `providers.remove` removes one,
  both under the `setup` grant. When `providers.setup_state` reports this machine's stored setup
  `unreadable`, adding or removing a provider refuses with `library.setup_unreadable` until
  `providers.reset` clears it. Adding a provider (`providers.add_file`, `providers.add_folder`), pointing one at
  a newer file of the same library (`providers.replace_file`, which keeps its id and label) and `export_file`
  need a location only the user can choose: the panel and the Libraries menu ask for it, and any
  other caller passes the id of a location the user approved (see "Locations only the user can
  choose"). `export_preview` with `location` reports what that destination holds.
  [Walkthrough](../tools/examples/library/materials_walkthrough.rb),
  [Program walkthrough](../tools/examples/library/programs_walkthrough.rb),
  [approved locations](../tools/examples/library/approved_location_walkthrough.rb).
- **Climate** (`ph_composer.climate.*`). Reads: `site.get`, `design_temperatures.get` and
  `summary.get`, which backs the `summary` snapshot section. `site.get` includes `true_north_deg`
  (API 1.116). Writes include `site.update` for the five location fields together,
  `site.true_north.update` for the independent setting guarded by `expected_true_north_deg`,
  `site.apply_to_sketchup_preview` and `site.apply_to_sketchup` (API 1.175) to preview and write the
  Site location, hours from UTC (when set) and true north (converted from counterclockwise to
  SketchUp's clockwise `NorthAngle`) into SketchUp's `ShadowInfo` and `GeoReference` in one
  self-restoring Undo step, and
  `design_temperatures.update` for any of its three fields. Each guards only the fields it names. The climate record:
  `climate.get` gives the record with its state (`none`, `incomplete`, `complete`), what is missing
  by row, the edited cells and the Phius limit check against the site; `climate.enter_values`
  enters one by hand, `climate.save_values` edits it, `climate.restore_original` copies the station
  file's values back and `climate.clear` deletes it, each one Undo step guarded by the editable
  fields last read. `site.update` answers the limit check after the change and
  `site.preview_limit_check` the check at a proposed site, with nothing written. The largest
  `climate.get`, a station with every value edited, measured 17,826 bytes of value, so it fits one
  reply. The Phius stations (API 1.65): `folders.list` adds each folder's format, station and state
  counts and files not read by extension; `stations.list` pages one folder's stations nearest the
  site first (`Pages.bounded`, bound to the revision, so a site change expires its cursor), each with
  its key, name, state, coordinates, elevation and limit check; `climate.attach_station` and
  `climate.replace_station` take a folder id and a station key, read the file in Ruby and write the
  climate in one Undo step each; `climate.source_status` matches the attached station by its file
  name's stem and state across every folder, then by SHA-256. `stations.all` (API 1.68) answers the
  same rows in one unbounded read for the station picker, which shows every station; it declares
  `response.bounded: false` and prefers `stations.list`, as the other panel reads do. These reads walk folders the user chose
  and are under `read`: they answer a station's name, state, coordinates and elevation, counts and a
  folder-relative key, never a monthly value or an absolute path, and a folder can only be listed
  after a `setup` grant or the user added it (architecture review, P4c-04). No call takes a
  station's values, so they go from the file to the Model without crossing the connection. The Site
  export (API 1.66): `ph_composer.climate.export_preflight` answers the climate's non-blocking notices and
  blocks export for unreadable settings through the common preflight shape. The export itself has no climate
  operation of its own. The Climate tab (API 1.67): `site.geolocation` reads what SketchUp reports for
  the Model's geolocation, latitude and longitude only when `Model#georeferenced?` is true, never an
  elevation, and `hours_from_utc` always null until a host check proves SketchUp's offset
  (`context/SKETCHUP_HOST_BEHAVIOR.md`, "Geolocation"); it writes nothing. The `site` and
  `design_temperatures` snapshot sections carry the two reads for the panel.
  [Site walkthrough](../tools/examples/climate/site_walkthrough.rb),
  [climate walkthrough](../tools/examples/climate/climate_walkthrough.rb), whose `run_attach` is the
  agent guide's recipe.

- **Project details** (`ph_composer.project.details.*`). `get` answers the building's name and address and the
  client's, owner's and designer's names and contact details; it is the only query that does, so no listing, context or
  preflight gives them to an agent that did not ask. `update` sets any of the twenty fields, guarded by the same fields
  in `expected_values`, and answers the names of the entered fields. The rules are in
  [CONTRACTS](CONTRACTS.md#project-details).

- **`ph_composer.building_versions`** (`list`, API 1.127–1.129): lists every Building Version in display order
  with its id, name, state (`group`, `component`, `unreadable`), active/existing/locked flags, provenance, path,
  hidden state, `visibility_agrees`, `outside_count` (count of Zones outside every version), and `lost`
  (lost-version details when `active_id` has no live Building Group, including `cause`, `can_undo`, `can_rebuild`,
  and `loose_child_count`). All lifecycle and recovery actions (`duplicate`, `switch`, `delete`, `adopt_outside`,
  `rebuild`, `discard_lost`, `finish_native_copy`, `rename`, `reorder`, `set_existing`, `set_locked`) declare
  `user_only: true` and refuse external agent callers with `access.user_required`; `switch` accepts optional
  `loose_action` (`"keep"` / `"delete"`) and returns `erased_loose_count`. `adopt_outside` groups root building
  geometry into `"Building"` in an unversioned file or adopts outside Zones, Spaces, and line groups into the
  active Building Version, leaving site Shading at root and rewriting internal adjacency paths; `rebuild` regroups
  an exploded active version's remembered children, restores its records, and rewrites pair paths, while
  `discard_lost` clears a lost state when no other versions remain. Unversioned `zones.make` creates the first
  Building Version `"Building"` (migrating `:version`-home records and leaving pre-existing loose root Zones
  outside), while versioned root `zones.make`, `piping.groups.make`, and `ducting.groups.make` adopt the new
  Group into the active Building Version (returning `version_id`, `version_name`, and `adopted_into_version`).
  Since API 1.131 `spaces.create` does the same, and `spaces.adopt_outside`, which an agent may call, moves one Space
  a `space.outside_version` finding names into the active version.
  Writes to entities inside a Locked Building Version (or a version inside a locked Group) and writes to
  `:version`-home records while the active version is Locked refuse with `target.locked`, while `:model`-home
  shared Type updates and Site Shading outside versions remain writable. While an active Building Version is lost
  and none is active, version-owned writes and root Make Zone / line-group creation refuse with `target.not_found`.

Discovery also lists read-only `reference_targets`; description returns their descriptor: ID, owner,
label, schema version, values schema, occurrence-reference schema and declared core references.
Registered extensions can name `ph_composer.zones.zone` and `ph_composer.zones.faces.face`.
Contributors resolve those identities through the shared record engine while the owning features
retain entity writes. [The contract](EXTENSIBILITY.md#entity-owned-reference-targets) defines typed
proposal projections and incoming-reference handling; [native evidence](../planning/archive/phase-01-faces-and-zones/evidence/p1-d-entity-reference-targets.md)
records actual copy/split/Solve targets; the independent review of that work passed (see the
[Phase 1 acceptance register](../planning/archive/phase-01-faces-and-zones/ACCEPTANCE.md)).

## Delivery and acceptance

Use the [native case ledger](../planning/native-acceptance/README.md) to find verified builds,
hosts and scenarios. [Agent Access](../docs/AGENT_ACCESS.md) lists the tested client setup.

Required evidence for the implemented interface includes:

- A synthetic client discovers a new feature, reads its data and performs a validated write using
  only public contracts. The adapter needs no feature-specific changes.
- UI, script and external calls produce equivalent domain outcomes and validation failures.
- Stale revisions, wrong sessions, revoked access and duplicate retries behave as documented.
- Two clients and a concurrent user edit cannot silently overwrite one another; lifecycle tests
  cover model close/reopen, active edit paths, modal conflicts and queued work.
- Native Undo/Redo and save/reopen preserve values, metadata and references in a fresh host.
- Long-operation timeout, cancellation and result retrieval do not misreport model or artifact state.
- A visual capture is tied to the inspected model state; unsupported capture is explicit.
- A reference adapter is exercised by at least two independently implemented clients before any
  cross-client support claim. Report exact tested clients, host versions and remaining limitations.
