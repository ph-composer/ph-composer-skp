# Contributor architecture

Use these contracts to add features, providers, tools and exporters. Keep each contribution
readable in isolation. The owning feature declares its public operations, storage and dependencies.
Built-in and third-party features use the same registration mechanisms.

[Core contracts](CONTRACTS.md) defines how declarations work. [Technical architecture](TECH_STACK.md)
owns host and runtime rules. [Coding standards](CODING_STANDARDS.md) covers source review. Consult
the generated [API reference](../docs/API_REFERENCE.md) for the installed composition.

## Organization and dependencies

Start with a modular application in one repository. Extract separately distributed packages when
a concrete adopter or independent release lifecycle justifies the additional maintenance.

Within the existing Ruby Model layer, separate pure domain records, calculations and validation
from SketchUp integration. Domain calculations accept explicit values and run without SketchUp.
Host adapters own geometry access, dictionaries, transactions and observers. Keep domain behavior
inside its owning feature unless several features need it and no feature owns it.

The foundation under `src/ph_composer/core/` keeps the split visible by file:

| Role | Files | Rule |
| --- | --- | --- |
| Pure values and rules | `json_value`, `json_walk`, `json_schema`, `canonical_json`, `deep_copy`, `vector3`, `face_geometry`, `schema_shapes`, record kinds, fields and validation (`records/record_kind`, `records/fields`, `records/authoring_fields`) | Explicit values in and out; no SketchUp constant. `tests/support/face_geometry_pure.rb` runs in a bare Ruby process and is the way to test a rule without the host |
| Application services | `records/engine`, `records/projected_engine`, `records/change_set`, `operations/proposal`, `operations/contributions` | Compose rules over records and proposals; reach the Model only through the adapters |
| Native adapters | `face_capture`, `records/dictionary_store`, `records/entity_store`, `operations/entity_scope`, `pick`, `view_framing`, `model_operation`; `diagnostics` asks the host only for its log folder; `support_dialog` drives the Save sheet, `UI.openURL` and the fallback message box | Every `core/` file that reads or writes SketchUp objects. `model_settings` and the services reach the Model through these |

The application shell supplies registration, commands and transport. Feature packages own their
operations and optional UI. The UI kit depends only on its published contracts, with no domain
calculation or honeybee dependency. Python translation consumes the authored snapshot; downstream
exporters consume HBJSON. Preserve the existing four-layer boundaries.

Zones, their Faces and the adjacency between them are one feature, `zones`
(`src/ph_composer/features/zones/`), because Zone containment, Face identity, stamps, Surface
endpoints and split and copy transitions are one authoring lifecycle. Its `install.rb` names the
layout: `zone/`, `faces/` and `adjacency/` hold each part's domain code and handlers, with pure
geometry and pair rules apart from the SketchUp write steps, and `declarations/` holds what each
part registers. Zone actions are `ph_composer.zones.*`; Face actions are `ph_composer.zones.faces.*`.
A feature that needs authored Face identity, such as window placement, depends on `zones` through
its queries, actions, reference targets and descriptors, never through its stores.

Features sit in three layers and depend only downward. The Ruby
feature dependencies, export contributors and translation sections all follow it: a contributor
reads another section only through `requires:`, which registration checks against the feature
dependencies, and a translation section joins an object another section built through a declared
attachment, so the section that builds Rooms names nothing attached to them (`context/CONTRACTS.md`,
"Translation sections and artifacts"):

1. **Definitions.** Materials, Assemblies, Frames, Glazings, Psi-Install Types, Window Types,
   Attached zones. A definition knows nothing about geometry or about what uses it.
2. **Geometry and assignment.** Zones and Faces. A Face names its Assembly, so `zones` requires
   the feature that owns Assemblies and reads them through its registered read.
3. **Things placed on geometry.** Window units, and later Spaces and thermal bridges. Each names
   a definition and sits on a host from the layer below.

A definition feature keeps one operations module per kind beside that kind's schema
(`Materials::Operations`, `Assembly::Operations`, `Types::Operations`; the three Window products
share `Products::Operations`, chosen by collection), with the reads and naming rules its kinds
share in the feature's `Definitions` module. Following one kind's create
never steps through another kind's branch. Declarations build params and results from
`SchemaShapes` (`core/schema_shapes.rb`), which each feature's `Shapes` module extends with only its
own constants.

A lower layer never names a higher one. When a definition is deleted with a replacement, the
references to it are rewritten by whoever declared them, through a foundation contract the
deleting feature calls without knowing who answers. When a higher layer has facts worth showing in
a lower layer's screen, such as how many Faces use an Assembly, its own panel module contributes
them. A feature that both requires another and is required by it is refused at registration.
`make lint-architecture` (`tools/lint_architecture.rb`, run under `make lint` and pre-commit)
enforces foundation-vs-feature isolation (`FOUNDATION_DIRECTORIES` may not name feature constants
outside the `BuildingVersions` core substrate), verifies that every cross-feature constant
reference in `features/<name>/` matches an explicit `:requires` entry in `features/<name>/install.rb`,
and enforces pure-vs-host path classifiers (`reads.rb`, `eligibility.rb`, `codes.rb`, `thermal.rb`,
`schema.rb`, `*_pure.rb`, `pure/`, and `DEFAULT_PURE_FEATURES` outside `host/` and
`*_host`/`*_tool`/`*_menu`/`menu.rb`).

Built-in features use the same public interfaces available to external contributors. A private
hook needed by a built-in feature exposes a missing public capability. Fix that contract before
presenting it as a supported extension point. Cross-feature access uses declared public contracts;
neither a global service locator nor an event bus should conceal business dependencies.

The handler-side dependency read and reference retargeter contracts are now implemented in the
foundation. Use `request.query` for a registered read of an explicitly required feature. A
reference owner registers `feature.reference_retargeter(name, target_kind:)`; a definition delete
calls `request.retarget_references` and gives its returned plan to `propose_delete`. The deletion
and all rewrites share one proposal and Undo entry. See [CONTRACTS.md](CONTRACTS.md), "Handler-side
dependency reads" and "Compound proposals", for schemas, refusals and final-state checks.

A feature's operations take their inputs as named arguments, beside the request that supplies the
engine, Model, session and revision. The declaration block unpacks `request.params` once and calls
the operation, for example
`Materials::Operations.update(request, proposal, id:, values:, expected_values:)`. Anything
else that needs the same change, such as a library kind's assignment, calls the same operation with
its own values. A handler request is frozen. The foundation derives one (`request.with`) for a
nested read, a retargeter or a library callback. Keep new feature code on named arguments.
Existing scope adaptations in Thermal Bridge assignment, Window Unit changes, repairs and type
retargeting, and Zone Face steps preserve the caller's request. Thermal Bridge Run Locate clears
params for its nested move. Architecture lint permits one such call per file with its documented key. Never read another declaration's
handler out of registration. Paged list queries are the
exception: they keep reading the request, because the shell's paging reads the cursor and the
filter from it.

Phase 2 built three features on these contracts. `assemblies` is a definition feature (layer 1)
and requires no geometry feature. `zones` requires `assemblies`, declares the Face's Assembly
reference and owns assignment, usage and retargeting. `windows` requires `zones` and spans two
layers inside one feature: Frames, Glazings, Psi-Install Types and Window Types are layer 1 and
call nothing in Zones; Window units and their placement are layer 3 and read Zones. Zones never
requires `windows`. The Assemblies inventory shows Face usage through a table contribution from
Zones' panel module, so the inventory names no Face.

Phase 7 added three more on the same contracts. `mechanical` holds the equipment records and requires Zones,
Spaces, Programs, Climate and Certification. What serves a Zone is its structured extension `ph_composer.mechanical.zone_serves` on
the Zone record, the second feature payload there after Programs' assignment, written through Zones' participant
`ph_composer.zones.stage_extension` so that Zones names no family ([CONTRACTS.md](CONTRACTS.md), "Mechanical
equipment"). `piping` and `ducting` each require `mechanical` and `zones`; `mechanical` names neither, and neither
names the other. What they share is the `line_groups/` foundation package and the panel's `html/line_groups/`
("Line groups", below). Their export sections are the first that add to objects another section must build:
each `requires` Mechanical's hot water or ventilation section and adds its elements to the systems that section
built, before the assembly attaches them to their Rooms ([CONTRACTS.md](CONTRACTS.md), "Translation sections and
artifacts"). `Inputs.group(requirement, key, value)` groups typed objects by a stable key function once
per section pass. Ducting and Piping use `equipment_id` to find every served Room pair in durable ID
order. Each pair still gets its own elements. A new translation starts with an empty index.

A definition feature whose definitions have placed users keeps one authoring coordinator above its
operations. In `windows` that is `Windows::Authoring` (`features/windows/authoring.rb`): every
public command, library callback and library assignment that changes a product, a Type or the
Window defaults goes through it, and it runs one order: the copied-identity repair the feature
advertises on every action, the definition's record proposal, then what the placed Units must do to
follow it (a Type change moves them; a Type delete without a replacement removes its generated
definition). `Products::Operations`, `Types::Operations` and `Settings.propose` propose records only
and name no Unit, so they are tested with record dictionaries alone. The coordinator owns the
host-dependent order because only it sees both layers; it sits at the feature's top, not in the
definition layer, so the rule above still holds. A compound command that is its own coordinator,
such as the Installs save, runs the repair once and calls the operations directly.

The panel's files follow the same layers. The UI kit sits at the top of `html/`; the foundation's
own screens are under `html/sections/` (shell, Colour-by, Export) and `html/library/` (the Library
pane, its provider sidebar and the library export); each feature's screens are under
`html/features/<feature>/`, matching the Ruby feature of the same name (using dot-classifiers such
as `*.pure.js`, `*.view.js`, `*.section.js`, `*.dialog.js`, `*.host.js` for new and migrated files;
e.g. `PhComposerUI.define("features/windows/editor_shared.pure", ...)`). A module outside
`features/` depends on no feature module and names no feature id (`tests/js/panel_layout_test.js`).

Drawing dimensions use the kit's `workspace` facade: `ui.dimensionRule` renders a graphic SVG
rule from `{ axis, from, to, at, extension, points, scale }` in drawing coordinates;
`ui.dimensionValue` renders an HTML button or an accessible SVG value from
`{ text, label, svg, activate, className }`. Omit `svg` for an HTML button. Owners format units,
validate drafts and invoke their existing resize operations. `drawing_dimensions.css` owns the
shared rule weight, dots, value typography and drawing feedback; `--phc-dimension-scale` keeps
SVG text legible when its owner scales the drawing.

`ui.inlineDimension({ trigger, editor, input, compact, active, begin })` places an HTML dimension
value and its owner-supplied unit-bearing input in one slot. A click runs `begin`; returning `false`
refuses activation. Otherwise it reveals, focuses and selects the input. It returns
`{ root, trigger, show(active, focusTrigger) }`; the owner restores active state on repaint and
closes after acceptance or cancellation. The kit owns presentation only. Owners retain UnitField
parsing, units, blur/Enter/Escape policy, pending/refused drafts and resize operations.

`unit_field.ValueBubble` wraps one `UnitField` in an anchored Bubble. Supply a trigger/title or an
existing Bubble, the field descriptor and SI value, an `apply(value, accepted)` callback, and the
owner's `busy`/`active` predicates. Enter, blur and outside close share one commit path. Invalid or
refused drafts stay open; `refuse(message, focus)` shows the owner's refusal, and `accept(value, focus)`
settles a snapshot-driven request. Acceptance callbacks are invalidated by retries and disposal.
Escape restores and closes; a pending request holds the surface until the owner settles it.

The `source_cards` module exports the `SourceCards` constructor itself: a sidebar of cards beside one pane, each a subject the pane shows with a
title, a few lines and a state chip; a card marked `planned` is shown read only and never selected, and
at narrow widths the cards give way to one select above the pane. The owner keeps the selected card in
its per-Model state and repaints a card with `paint(id, { lines, chip })`. The Climate tab is its first
owner. The `outline_map` module exports the `outlineMap` function, which draws the borders shipped in `map_borders.js` (Natural Earth, public domain) on the
projection in `map_projection.js`, with markers, rings and one pin; it fetches nothing and knows nothing
about what a marker stands for. The owner supplies `onSelect`, `onPlace` and `onHover` and a keyboard
route for placing and selecting (typed fields, a list), since the map has none. Set Location and the
station picker are its owners.
Persistent fields remain subscribed until `dispose`; `once: true` disposes after closing a one-use
editor. Owners retain exact mutation parameters, transaction rules and snapshot authority.

The library sidebar (`library/sidebar.js`) also sits beside an editor of one record at a time: a feature's
record page passes `onOpen(row)` and `active()`, so a local row opens that record in the editor and the shown
record's row is current, `markKnown` to end a library row already in this file in a check, and
`dependencyLoading(library)` to hold a copy while a catalog it depends on loads. A local-only placement keeps its
own + New. The Programs tab is its first owner (`html/features/programs/record_page.js`): one page per kind, whose
body (`root`, `render(row, context)`, and optionally `headerAction`, the record's primary action in the page
header, and `guard()` or `typing()` to hold the page) is the kind's editor. The page owns the record lifecycle
(New, rename in place, Duplicate, Delete with a replacement) through the kind's own operations.

For a drawing editor, `new ui.Bubble(trigger, title, { detachedTrigger: true })` leaves the
trigger in its original drawing parent. Mount `bubble.root` outside the drawing's scrollport
and any transformed ancestor. The Bubble retains trigger activation, focus, hover and dismissal;
use `ownTrigger: true` when an SVG value's owner already handles activation. This avoids a CSS
transform making a fixed editor use label-relative coordinates instead of viewport coordinates.

The panel has three contribution seams. `panel.section(name, render, { pane })` registers a
feature's section renderer in a pane ([TECH_STACK.md](TECH_STACK.md), "Panel"). The top-level tabs
and their panes are static markup in `index.html`, so a feature that needs a new top-level pane
edits `index.html`, which is a composition-root edit the rules permit; a section added to an
existing pane needs no markup.

A pane has three regions, and a section names one with `{ region }`: `main` (the default),
`inspector` or `tools`. Any other name is refused at registration.

`inspector` is one column beside the work surface that shows a single section. Each inspector
section names a `tier`, one of `tool`, `selection`, `record` or `ambient`, and may give
`when(state)`, which answers false, true or `"hold"`. The section shown is the first that holds,
or else the first that answers true, by tier in that order and then by `order`. A section holds
while it carries a draft the user must not lose sight of, so a tool started from the viewport
cannot hide it. With nothing to show the column is away, unless the pane keeps an always-wanted
`ambient` hint ranked last (`order: 1000`) so its work surface never changes width. A pane may
instead have no inspector and carry its selection's controls in the kit's floating selection bar
(`selection_bar.js`), as Zones / Geometry does. If the section that had the focus is
hidden, the focus moves to the one now shown. A control that would open another inspector
section asks `panel.inspectorHeld(pane)` first and says why it cannot.

The panel renders the active pane and routes results to their originating pane. Recovery and
session changes can also render hidden sections. A section that must respond to a viewport
command before its pane opens can register a cheap, side-effect-free `renderWhenHidden(state)`
predicate. Windows uses this for a pending Convert review, and Export while a request is
unanswered. A viewport tool that runs only while its tab shows it keeps its run in a `tool_run`
and registers a section of its own that paints nothing, to stop the tool when that tab is left
(`features/spaces/mark_paint.js`).
Consume results even when hidden, and defer table projections and painting until the surface is
visible. Inspector `when` runs after the render pass, so it may read what its section just worked
out.

`tools` holds view controls for the work surface's control row. The work surface places them
with `panel.region(pane, "tools")`, taking the pane from its own root. `actions` holds authoring
tools, the ones that change the Model, for the page header's toolbar; the work surface places them
with `panel.region(pane, "actions")`. A pane that offers either must place it; until it does it
leads the main region. A feature adds an inspector section, a tool or an action to a pane it does
not own without naming that pane's owner, which is how Classify faces (an
action, with its palette in the Zones / Geometry selection bar) shares that pane. CAD Underlays adds its dialog's
icon to the Zones page header the same way (`features/underlays/underlays.section.js`, `region: "actions"`); a
section there puts one `ui.iconButton` in its root, which `.phc-pane-actions` lays into the toolbar. A pane whose sections all
use `main` is laid out as before.

A feature that owns a tab says so once with `panel.workedOn(prefix, tab)`, where `prefix` is its
feature id, which every section it owns starts with. A foundation screen then asks
`panel.tabFor(owner)` for `{ tab, label }` and can send the user to the place a gap is looked into
without naming a feature: Export does this with the section of each group of findings. The longest
registered prefix that is the owner, or ends at one of its dots, wins; an owner no feature registered
returns null. Icon-only tab buttons (such as Setup) supply their label through `aria-label`. It is one tab per feature: a finding one feature reports about a record another tab
edits still opens the reporting feature's tab.

Two feature-agnostic registration seams let Model-scoped features contribute to the Setup and Export
screens without either foundation screen naming any feature:

- `panel.setupModelSection(id, render, options)` mounts a section under **Setup > This Model**
  (`sections/setup.js`), ordered by `options.order`. Pass `renderWhenHidden(state)` when the section
  must settle pending requests or dialogs while another tab is active.
- `panel.exportSuggestion(id, render, options)` mounts a non-blocking offer slot on the Export tab
  (`sections/export.js`) between the readiness/repair block and the export buttons, hidden while an
  export is active. `render(root, state, send, { active, visible })` leaves `root.hidden = true` and
  empty when there is nothing to offer so the surrounding layout stays unchanged. Pass
  `renderWhenHidden(state)` to settle in-flight suggestion queries or actions across tab changes.

A view may also restate a refused or failed outcome of its own request in its users' words with
`panel.outcomeText(translate, { owner })`, which returns a disposer. `translate` receives a detached
copy of `{ request_id, session, outcome }` and answers a string or declines with null; it must
check that the request is its own, as the Zones screen does. A translator that throws or answers
anything but a string is skipped and logged under its `owner`, and the result still reaches its
requester. The host's message, code and tone stay the contract; the first nonempty string replaces
only the notice's words.

A view that raises its own notice for a request that did not complete takes the words from
`snapshot.complaint(outcome, fallback)` and raises none when it answers null. The panel has then
already shown the failure with its incident reference and **Get help**, and a second notice would
replace that one.

Shared UI hints use `ui.tooltip(node, text)`: a nonempty string sets `data-tooltip`; an empty
string clears it. The helper removes native `title` attributes so browser hints cannot obscure
the panel's styled tooltip. Keep the control's accessible name in `aria-label`; the tooltip
layer supplies its description while shown. SVG hints follow the same contract instead of
adding a `title` child. The panel attaches one shared layer across features and modal dialogs;
a standalone surface can call `ui.attachTooltip(root)`, which reuses an ancestor's layer.

The other three seams add to a screen another module owns:

- `ui.contributeTable(tableId, contribution)`, below, adds columns and row actions to another
  module's named table. Zones' Face usage column in the Assemblies inventory
  (`html/features/zones/assembly_assignment.js`) is the built-in example.
- `library.registerSurface(spec)`, exported by `html/library/section.js`, adds a record inventory
  to the Library pane. The spec is `{ id, label, order, recordKind, createLabel, build }`;
  `build(root, state, send)` returns the surface's view with `records`, `guard()`,
  `render(state, shown)` and `dispose()`. Consume pending results on every render. Pass `shown` to
  the inventory and defer sidebar painting while hidden. A `recordKind` makes selected rows exportable
  through the view's `inventory`, which is an `html/inventory.js` `Inventory`; a `createLabel` puts
  a "+ New" button in the pane heading that calls the view's `create()` and is enabled by its
  `canCreate()`. The pane throws when a view lacks a member its spec needs. Surfaces appear by
  `order` (the built-ins use 10 to 32; an omitted order is 0), then by id. The `id` is also the
  sub-tab key the pane remembers for each Model session. Register when the module loads:
  the pane builds its surfaces once per Model session. A surface's tab-specific settings go in
  the `settings` option of its `Inventory` config, an array of nodes the feature owns, which the
  kit appends at the end of the action bar after the view controls; the Psi-Install Types tab's
  Model defaults (`html/features/windows/inventory.js`) are the built-in example. Every built-in
  inventory uses this seam: Materials (`html/features/assemblies/materials.js`), Attached zones
  (`html/features/zones/attached_zones.js`) and the Windows products, whose
  `html/features/windows/section.js` registers Frames, Glazings and Psi-Install Types from one
  definition table in a few lines. Shared inventory mechanics are in the kit:
  `html/inventory.js` (the table, view controls, cell and range edits) and `html/inventory_forms.js`
  (the color picker and Delete with a replacement).

- `adapters.registerImportKind(spec)`, exported by `html/library/adapters.js`, gives Import from library
  (`html/library/import.dialog.js`) the words for one library kind. The dialog names no kind: Ruby says how each row
  compares and what it may choose, and the spec supplies the label, the kind whose group it joins (`lead`), the
  fields with their units (`properties`), the names of the records that use it (`uses`) and, where a value needs a
  short table, `compareRows(field, value, context)`. `importOption(row, state)` offers an extra tick box whose
  `assignment` travels with the row's import item, `importNote(state)` shows a caution about the Model, and
  `locate(detail)` names the view command that shows what a refusal was for. A kind nobody registers still imports,
  under its wire name. Register when the module loads. `html/features/assemblies/library_import.js` and
  `html/features/windows/library_import.js` are the built-in examples; the file's header lists every member.

  A sidebar adapter may set `localSection` when one complete inventory supplies every local
  input to `library.in_file`, as for Materials and Window products. The store can reuse a
  completed page across revisions while those records and the provider generation stay unchanged.
  Leave it unset for kinds with dependencies, such as Programs. Cursors remain revision-bound.

`ui.contributeTable(tableId, contribution)` registers columns and row actions without retaining a
snapshot. The owner calls `ui.composeTable(tableId, options, state, send)` for each paint.
Callbacks receive the current row and snapshot; contributed actions invoke their own registered
operation. An action marked `detail: true` is also offered on the record's own page, where that page
composes the same table (Paint on the Assembly Builder). Duplicate column or action ids refuse composition. The returned registration disposer
removes the contribution. An absent contributor leaves the owner's table intact.

During one snapshot build, section reads and handler-side dependency reads can share a successful
plain query with the same name and canonical parameters. Each consumer receives a detached result.
The shell drops its query results when the build ends. Feature-owned caches may retain detached
geometry keyed by scope and Model generation. For example, the Face inventory runs before the
Zone overview so both reuse measured areas. Assembly usage reads the same panel section as the
Face table, while Window areas query the geometry projection.

### Snapshot section work

A snapshot section puts its query on the shared panel refresh path. Register the smallest
read needed for current panel feedback. Selection and edit-path affordances need bounded
reads of the current context. Whole-Model inventories and derived tables belong behind the
reads that consume them. Look through nested dependency reads when assessing cost. Separate
query handlers can each run the same expensive Model walk inside their own calculations.

For a new or widened snapshot section, check which native events can reach it, what grows
with Model size, and what work repeats when the panel gets several events for one gesture.
Exercise a fixed selection on a small and a larger Model. If a contribution needs both a
schedule and a selection affordance, keep the focused contextual read distinct from the
schedule. Keep those reads and their invalidation facts with their feature. The panel
shell coordinates refresh and rendering without knowing feature identities.

For a measured large, stably ordered inventory, `row_field` can name one top-level array property
of that section's query result. The panel can send a contiguous changed range from that array
on a full background refresh when its other fields match the previous delivery. The page still
receives the same complete query result. This option reduces serialized data and leaves the query,
its complete read and the public API intact. Zones and Faces use it for their Geometry inventories.
Built-in record inventories declare `row_field: "records"`. The shell sends the complete section
when other fields change or no prefix or suffix survives.

When two discovered names must keep the same outcome, declare `aliases: [old_name]`
on the source `snapshot_section`. The names share the query, owner and dependencies.
A full Ruby snapshot still answers both names. Panel delivery reads the source once and
lists its aliases in the replacement header. The reducer resolves them after replacements
and deltas, including row splices. Treat section outcomes as read-only. The Assembly usage
column uses the active Face inventory. File-wide usage stays an explicit query.

Declare `snapshot_section` dependencies as an array of `:model`, `:selection` and `:edit_path`
symbols. Include each source the query reads directly or through a dependency. For example,
`dependencies: %i[model selection edit_path]` describes a selection projection whose references
are relative to the active edit path and whose values come from the Model. Use `dependencies: :always`
when a query reads tool, session or machine state with no generation. A section that omits
`dependencies` also remains eligible on every refresh. Registration logs
`snapshot_section_dependencies_undeclared` for the omitted declaration.
An explicitly empty array describes data constant for the life of the displayed Model state.
Cross-feature record reads in `dependencies: [:model]` sections must go through `request.query` or
`request.engine` so record-scoped invalidation observes them. By default the shell also rereads
all sections owned by a feature whose records changed. A section can opt out with
`tracked_only: true` after auditing its own record reads, including nested queries, empty
inventories and cache hits. Use `request.snapshot_reads&.mark_untracked` if a path cannot report
its dependencies. Missing observations and untracked calls still trigger a reread.

A `ModelSettings` dictionary can opt into `panel_scoped: true` once its snapshot readers use
`read_for(request)` to observe the dictionary tag. Query caches must replay that dependency.
For example, Zone Faces cache measured tilt and ground position and apply the current thresholds
when building suggestions. A compound proposal with other writes retains whole-Model invalidation.
`ModelSession#request_refresh` schedules delivery. `ModelSession#changed` also invalidates Model
data by default, including changes from a deferred watcher. For a change to session state alone
such as opening a review handoff, pass `model_data: false` when publishing that notification.
See [panel interaction performance](TECH_STACK.md#panel-interaction-performance).

## Contribution contracts

Use several small contracts. A contributor implements only the capabilities their contribution
needs. One explicit registration entrypoint declares its dependencies and capabilities; class
names, monkey-patching and incidental load order must not discover behavior.

| Contribution | Owns |
| --- | --- |
| Record kind | Schema, identity and reference rules, validation and persistence behavior |
| Feature | Cohesive operations, optional UI and registrations |
| Importer | Source parsing and a proposed set of model changes |
| Library provider | Catalog definitions through the neutral library contract |
| Export contributor | Feature-owned data for canonical translation and its findings |
| Exporter | Conversion of HBJSON to another format |
| Colour-by mode | Values, colouring and legend information |
| View command | A change to what the host shows: selection, camera, the active Colour-by mode |
| Setup command | A change to session or machine state that never reaches the Model: library setup and loading |

An importer does not write raw model dictionaries. The application validates its proposed
changes and applies accepted changes through normal model operations and Undo. A model importer
and a library provider have distinct contracts even when both read JSON.

Feature action schemas register with the action interface. The shell owns common transport
envelopes; ordinary feature actions do not require new feature-specific message types in a central
table. Registries must diagnose duplicate registrations, missing dependencies and incompatible
contract versions. Keep supported public APIs distinguishable from implementation details.

Implemented registration checks: the JSON Schema subset's keyword values (counts, bounds, text,
an anchored `pattern` that compiles, non-empty enums whose values fit their type, no lower bound above its upper, a closed object requiring only what it declares); a description, a callable
handler and examples for every query, action, view command, setup command and file export, where an operation whose params
accept `{}` may omit examples and every example must validate; participants checked the same way,
with their `participants:` edges resolved against the caller's dependencies; callable menu items,
subscriptions and Colour-by projections; and a described `noun.condition` form for each
`feature.code`, declared once, under a noun no other feature declares and outside the foundation's
nouns. A test over the built-in registry
(`tests/ruby/api_reference_test.rb`) also requires a description on every top-level param, and an id
param carries the `pattern` of its prefix, such as `^asm_[A-Za-z0-9]{12}$`. Write each operation's
description, Undo name and side effects by hand at its declaration, not by interpolating its name. Every published declaration owns
deep-frozen copies of its values, and record kinds copy theirs when built, so a test or a
contributor registers a new declaration rather than editing one: editing a builder you kept after
install changes nothing. Store admission, the publish order and the ownership rule are in
[CONTRACTS.md](CONTRACTS.md), "Registration".

A feature names each condition it reports by one code under its own noun, built where the condition
is detected and never derived from message text, and declares it once with `feature.code`
(`features/windows/codes.rb` is the example). The same code reaches every read, refusal and export
preflight row; a finding that a single action repairs names that action and its params rather than
leaving the panel to derive it (`ph_composer.windows.units.list`). A condition that matters only to an exporter's
file is still reported by the feature that owns the record, through its own preflight query, never by a scan the
exporter runs: the row names the exporter in `blocks` (it blocks that exporter) or `exporters` (it is about that
exporter's file alone), and `blocks_export` stays about the HBJSON (CONTRACTS.md, "Translation sections and
artifacts"; `features/climate/export.rb` is the example). A feature that depends on another's
readiness reads a published field, such as `export_ready` and `export_blockers` on
`ph_composer.assemblies.assemblies.all` rows, rather than matching that feature's codes.

A preflight query that reads the live Model shares its walks with the other contributors. Read the Zones through
`Zones::Index.for(request)`, and the records on entities through `Export::MetadataCheck.record_carriers(request, skip:)`
and `entity_records(carriers, store)`. Read an export snapshot through `Export::GeometrySnapshot.shared(request)`,
with `keep:` when you need only part of the Model. It holds no Group or component without a record in it or above it
(CONTRACTS.md, "Groups that hold no record"), so mark what your contributor exports. A walk of your own that more than one read needs goes through
`request.shared_walk` (CONTRACTS.md, "Handler-side dependency reads"; `features/spaces/export.rb` is the example).

Every query, action, view command, setup command and file export declares `refuses:`, the codes it
can refuse with beyond the common sets of its kind (context/CONTRACTS.md, "Outcomes and codes").
A small operation lists them at its declaration:

```ruby
feature.action("ph_composer.zones.settings.update",
               :description => "...", :params => params, :result => result,
               :undo_name => "Change Zone Settings", :side_effects => "...",
               :refuses => %w[record.unreadable target.changed validation.failed]) { |request, proposal| ... }
```

Operations registered in a loop share one list, and a feature whose operations share paths keeps
named lists beside its `codes.rb` (`features/windows/refuses.rb`). A code reached through a dependency's query,
locator or participant counts, because it reaches the caller unchanged. Registration refuses an
operation without `refuses:`, a code nothing declares, another feature's code unless the operation's
feature requires it, a repeat, and a code its common sets already hold. The offline suite installs a `Refusals.audit` that fails any test whose operation refuses
with a code outside its list and common sets, so coverage keeps the lists complete: a missing code
is declared, never suppressed. A library kind's local callbacks declare their own `refuses:` lists.
The effective list for `ph_composer.library.copy` includes every installed kind's `local_read`,
`create`, `replace` and optional `assign` refusals; `ph_composer.library.in_file` includes only
`local_read` refusals. Discovery, generated references and the audit use the same projection.
The coordinator lists its own failures and names no receiving feature.

Add contributions through registration or the generated build inventory. Keep shell,
session, export orchestration and the UI kit independent of feature identities.

### Records inside a Zone occurrence

A feature whose records live inside Zone occurrences (Window Units and Spaces) follows the
Zone when an occurrence becomes independent by declaring a transition contributor for
`ph_composer.zones.occurrence_independent` ([CONTRACTS.md](CONTRACTS.md), "Compound proposals").
Zones names no child: its action lists the transition, and each child adds its own restorable step to
the same proposal, so the copy, the Zone repair and every child's repair are one Undo step. The child
owns its records and plans only inside `zone_path`. Make Unique replaces the entities inside the copy
before the child's step applies (measured, [SKETCHUP_HOST_BEHAVIOR.md](SKETCHUP_HOST_BEHAVIOR.md),
"Window Units inside a copied Zone"), so the step binds logically, by record id and pre-image,
re-enumerates at apply, refuses drift with `target.changed`, and restores what it wrote. Payload
references are remapped with the description's `mapping` and typed `references`. Windows is the
first example (`features/windows/units/zone_copy.rb`); Spaces the second (`features/spaces/zone_copy.rb`),
which reuses the plan and step of its own Make independent over the Zone's path, and rewrites `zone_id`
on Spaces outside the Zone that came in the same copy (`copy_added`). A test-only second child built from public contracts
alone is in `tests/support/zone_child_fixture.rb`. The accepted pattern and why containment and
implementation ownership stay separate are in
[ZONE_CHILD_PATTERN.md](../planning/archive/code-review-refactoring/ZONE_CHILD_PATTERN.md).

### Library providers and kind adapters

`feature.library_provider(name, contract_version: 1, kinds: [...], &factory)` registers a
factory that is called with the published registry and returns configured provider instances. Named wire kinds must already
have adapters in the registration batch. `kinds: ["*"]` explicitly serves all registered wire
kinds; the wildcard is exclusive and cannot mix with named ids. The file provider uses this
capability, so adding an adapter requires no edit to its declaration. A factory reads the registered
library kinds from the registry it is given, never `Registry.current`; a lambda factory must take that one argument. It receives no Model
or request; private configuration belongs to the provider and its setup store.

`feature.library_kind(name, contract_version: 1, record_kind:, adapter:)` registers the owner's
adapter for a catalog record kind it owns. Entity reference targets cannot be imported as catalog
kinds. A wire kind has one adapter. `Declarations::LibraryAdapter` declares `wire_kind`,
`wire_version`, `fingerprint_version`, `wire_schema`, `mapped_schema`, ordered `fingerprint_fields`,
`display_label`, `map`, `reverse`, `fingerprint`, `local_read`, `create`, `replace`, optional
`assign` and optional `dependencies`, a `Declarations::LibraryDependencies` (`kinds`, `list`, `remap`)
for a kind whose rows name records of other library kinds, which a copy brings along and an export
writes with them ([CONTRACTS.md](CONTRACTS.md), "Library dependencies"; Programs is the example). `remap`
substitutes whatever ids its table maps, whichever way: a copy names the local records, and a compare names the
local records a referrer holds by their library record ids. Resolution compares only the fields a row gives, so a
`replace` callback should write only those, the keys of the copied `source.snapshot`, and a default `map` fills in
never overwrites a local value; every shipped kind's callback does. Supported contract, wire and fingerprint versions are 1. The wire schema must declare `id`
as a required string. `display_label` is `->(mapped) { text }`: the shared library UI, admission
ordering and copy resolution read it, so a kind needs no `name` field. Admission skips a row whose
label is not nonblank text, or whose projection raises, with `library.row_label_invalid`; a local
record without a label is resolved by source only. The development example
`tools/examples/library_provider/` registers such a kind. Fingerprint fields are unique mapped-schema
property names in canonical order. Pure mapping and reverse mapping use detached values; the
fingerprint returns a lowercase SHA-256 hex string and excludes provenance and local identities.

`feature.library_file_format(name, contract_version: 1, label:, detect:, read:)` teaches the file provider
another file format, which it reads into the library envelope in memory. `detect` is
`->(document) { true or false }`, given the parsed JSON of each file; the first format that answers true
reads it with `read`, `->(document, modified_at:) { { "envelope" => envelope, "notes" => [note] } }`, where
`modified_at` is the file's modification time in ISO 8601, which the envelope may give as `exported_at`. The
envelope then passes every check a library file does, and the notes join the catalog's warnings reduced to
the note fields. Each row a note leaves out (`library.row_semantic_invalid` and the other skipped-row codes,
once per row) counts toward the catalog's row limit, as a skipped row of a library file does. A format refuses a file by raising a `Library::Error` with a `library.` code, such as
`library.format_invalid`; any other failure reads as `library.format_invalid` naming its `label`. With no
match, a file is read as a library file. A format never sees the file's path. The PH-Navigator reader,
`features/navigator_project/`, is the example: it requires only the Library and names wire kinds, never the
features behind them ([LIBRARY_FILE_FORMAT.md](../docs/LIBRARY_FILE_FORMAT.md), "Other file formats").

Local operations are `Declarations::LibraryCallback` values with `params`, `result` schemas,
`refuses:` and `handler(request, proposal)`. Use an empty refusal list when the callback has no
specific refusal. Registration validates these lists like operations: declared own-noun codes,
shared foundation codes, or another owner's codes with an explicit dependency. Do not repeat
the common codes all operation kinds share or dispatch-only codes. Published lists are detached
and frozen. The request's engine is projected through the caller's proposal
(`engine.projected`): every engine read sees the records the proposal has staged. Local reads
receive no mutable proposal and cannot stage writes. They return detached
projections with `id`, semantic `mapped` values, raw authored `expected_values` and optional
`source`. Create and replacement run under the adapter's owner and share the coordinator's
proposal. Their schemas describe the owner's normal values and guards. Replacement preserves
identity, references and metadata. Optional assignment accepts the generic wrapper
`{ "target" => owner_target, "local_id" => copied_id }`; only the kind owner translates the
wrapper, by calling the operation its assignment action calls. Copy and assignment refuse together.

A feature requiring `ph_composer.library` may join a library copy to its own proposal: its action
lists `participants: ["ph_composer.library.copy_into_proposal"]` and calls
`request.participate("ph_composer.library.copy_into_proposal", copy_params)`. It is the shipping
example of a proposal participant, whose declaration and invocation rules are in
[CONTRACTS.md](CONTRACTS.md), "Compound proposals"; the Windows Installs save is its caller. It uses
the public copy operation's closed parameter and result schemas and the same trusted catalog
resolution and owner callbacks, inside the caller's active proposal. Preview remains detached; the
enclosing action provides the only native transaction. Any participant refusal poisons the caller's
active proposal, even when the caller catches it. This supports staged imports without exposing a
nested action dispatcher.

Registration validates ownership, unique ids and supported versions, plus schema and callable
contracts. Any diagnostic refuses the whole batch. Published declaration metadata and schemas are
defensively frozen. Invocation validates detached inputs and results and enforces catalog write
ownership, with refusal retained on the shared proposal. These checks supplement the trusted Ruby
contributor contract; callbacks never write raw dictionaries or open their own Model operation.

Provider row admission and coordination live under `library/`. A record kind's adapter lives in
its owning feature; adding one requires no case in the neutral coordinator. Materials is the
implemented example at `features/assemblies/library_kind.rb`. Providers use the
[published file envelope](../docs/LIBRARY_FILE_FORMAT.md). The
[panel-closed walkthrough](../tools/examples/library/materials_walkthrough.rb) uses public reads
and actions after private per-machine setup. The separate synthetic provider extension at
`tools/examples/library_provider/` passes the shared provider contract, load-order diagnostics,
registration refusal and panel-closed public API copy/read-back on both Rubies. Its native
installation and standalone repository remain open.

### Hosted library providers

A library that signs in and loads over the network declares contract version 2. Core owns when things
happen; the extension owns how, including its transport, its sign-in, token refresh and how its
service's errors map to connection states. Core holds no address, sign-in mode or vendor name.

```ruby
feature.library_provider("example.library.hosted", contract_version: 2, kinds: %w[materials],
                         lifecycle: %i[connect disconnect reauthorize settings],
                         connection: ->(context) { ExampleConnection.new(context) },
                         refuses: { begin_load: [], poll_load: ["library.example_snapshot_gone"],
                                    cancel_load: [], authorize_use: ["library.example_entitlement_ended"],
                                    connect: [], disconnect: [], reauthorize: [], settings: [] }) do |_registry|
  [ExampleProvider.new]
end
```

- **Declaration.** `contract_version` is 1 or 2; version 1 declares none of `lifecycle:`,
  `connection:` or `refuses:`, and version 2 declares all three. `lifecycle:` lists the actions the user
  can start, from `connect`, `disconnect`, `reauthorize` and `settings`, and must include `disconnect`,
  which Remove calls. `refuses:` has one list per
  callback: the four provider callbacks below and each declared lifecycle action. Each code matches
  `library.[a-z0-9_.]+`. A provider failure keeps its code only when that callback declares it, and
  otherwise becomes `library.provider_failed`; its text never reaches an outcome. Discovery adds the
  declared codes to the refusals of `ph_composer.library.load` (`begin_load`), `copy` and
  `copy_into_proposal` (`authorize_use`) and the matching connection command.
- **Connection.** Core calls the `connection:` factory once per SketchUp process
  (`Library::Connection::Manager`), with a `Connection::Context` holding `provider_kind` (the
  declaration name), `credentials` (the credential store) and `changed`, which the extension calls on
  the main thread when its status changes outside a lifecycle action. The object answers `status`, a
  Hash of `state` (`disconnected`, `authorizing`, `connected`, `reauthorization_required` or
  `unavailable`), a nonblank `label`, an optional public `connection_id` and, while `authorizing`, an
  optional `pairing_display` (a short code such as `AB12-CD34` that the extension's sign-in page also
  shows; the Libraries dialog shows it beside "Signing in…" so the user can match the two), plus one
  method per declared lifecycle action. A status that does not read as one is `unavailable`; a malformed
  pairing display, or one in any other state, is left out. Each action except
  `settings`, and each new `connection_id`, starts a new connection generation: loads and use checks
  begun under an older one are dropped, and `disconnect` or a new connection id clears what the
  connection loaded. Local copies are never touched.
- **Provider.** The provider factory is still called per lookup and starts no sign-in, network or
  storage work. A version 2 instance answers `id`, `provider_kind`, `label`, `kinds`,
  `begin_load(kind, connection:, operation:)`, `poll_load(operation)`, `cancel_load(operation)` and
  `authorize_use(operation_id:, snapshot_id:, selection:)`. `operation` is a
  `Connection::Operation` with `id`, `kind` and `generation`. `poll_load` returns nil while the load runs
  and a `Library::Provider::RevisionedBatch` when it is done.
- **Snapshot.** `RevisionedBatch.new(batch:, snapshot:, source_revisions:)` carries a v1 `Batch`,
  unchanged, the snapshot `{ "id", "library_revision", "projection_schema_version" }` (a
  `library_revision` of 0 is a Library that never had a record; the schema version is positive) and one
  positive integer source revision per row, keyed `"<wire kind>/<library id>/<record id>"`. A missing,
  duplicate, zero, negative or foreign key refuses the whole snapshot with
  `library.source_revision_invalid`; the v1 admission rules then apply unchanged.
- **Use check.** `authorize_use` answers `allowed`, `reload_required`, `reauthorization_required` or
  `unavailable` for the selection `[{ "kind", "library_id", "record_id", "source_revision" }]`. Core
  asks it before a `create` or `use_library` copy stages any write, in preview and invoke alike, and
  refuses with no write when the answer is not `allowed`, takes longer than five seconds, or the
  connection generation, destination Model or loaded snapshot changed meanwhile. The proposal checks
  the same again immediately before the enclosing action commits (`Proposal#add_commit_check`), so an
  action importing several records through `copy_into_proposal` commits none once one has expired.
  `keep_local` takes nothing from the library and asks nothing.
- **Provenance.** A copy from a version 2 source keeps `source_revision` and
  `source_revision_schema_version` (1) in its `source`, in the same Undo step as the copy. Local edits and
  `keep_local` keep them; only `use_library` adopts a newer revision. A copy without them is a legacy
  copy whose revision is unknown; a matching fingerprint never fills one in.
- **Credentials.** `Library::Connection::CredentialStore.write(provider_id, connection_id, value)`,
  `read` and `delete` keep one OS item per declaration name and connection id, never keyed by a firm
  name or email. On macOS each SketchUp version has its own items: `read` answers nil for one another version
  stored, `delete` leaves it, and the user connects once in each version. Values are at most 2,560 bytes and never leave the process. A failed write raises
  `library.credential_store_failed`; the extension reports it as `reauthorization_required`. Remove erases the
  item under the `connection_id` of the last status core could read, even when `status` now raises or
  `disconnect` is refused. A status never readable since SketchUp started names nothing, so nothing is erased.

The fake hosted library in `tests/support/hosted_library_fixtures.rb` exercises the whole seam with no
network.

### Registered file exports

`feature.file_export(name, description:, params:, result:, refuses:, examples:, &handler)` declares a
synchronous file write under the owner's namespace and the explicit `export` grant. It runs
without a Model proposal, sequence or Undo operation. The handler receives the validated request;
the result is detached and validated against its declared schema. A destination only the user can
choose is declared, not asked for: `approval: Declarations::Approval.new(kind: "save_file", title:,
default_name:)`. The handler then reads `request.approval.path` and `.replace`, opens no dialog, and
refuses an existing destination the user did not agree to replace. A setup command takes the same
`approval:` with kind `open_file` or `open_folder`. A check that can refuse before any location is
chosen, such as a stale `expected_revision`, is declared as `precondition: ->(request) { }` raising a
coded error; dispatch runs it before a native dialog opens and again before the handler. The panel
and native menus obtain the answer through `NativeApproval`, a shell internal and not a supported
API.

Every other caller passes a location the user approved, and the declaration gets that for free:
registration adds the optional `location` param to its params (a feature schema that declares or
requires its own `location` is refused), dispatch resolves the id into the same `request.approval` and hands the
handler params without it, and a call with neither answer is refused with `access.user_required`
([AGENT_INTERFACE.md](AGENT_INTERFACE.md), "Locations only the user can choose"). From a location,
`request.approval.state` is the destination state the caller reviewed and `.location_id` is set;
from the native dialog both are nil. Dispatch refuses `replace` without `expected_destination`, so
a location's consent always names a reviewed state; a save handler that can replace a file compares `state` with
its own fingerprint of the destination, as `Library::ExportWorkflow` does with
`Library::FileWriter.state`, and its preview reports that fingerprint through
`ApprovedLocations.observe(id) { |path| ... }`. Test the location route offline by approving a
temporary path with `ApprovedLocations.approve(kind:, path:)` and calling the public API with its id
(`tests/ruby/approved_location_use_test.rb`). Ruby contributors remain trusted code and own safe writes.

The library exporter uses reverse mappings from each registered kind and checks semantic equality
after mapping the wire row back. Invalid or lossy reverse mappings refuse in `export_preview`, which
the panel reads before it offers the save dialog, and again in the export itself.
Local record ids remain the wire ids; attribution is informational and excluded from semantic
comparison. Only declared wire fields and sanitized origins reach the file.

### Colour-by modes

Implemented in P1-D. A feature declares a mode in its own `install`, through the same
`FeatureScope` its queries and actions use:

```ruby
feature.colour_mode("ph_composer.zones.by_zone", label: "Zone", entity_kind: "zone",
                    colours: ColourBy::Palette.ramp) do |read|
  Zones::Occurrences.zones(read.model).map do |zone|
    ColourBy::Entry.new(entity: zone.entity, transform: zone.transform, path: zone.path,
                        value: zone.record.fetch("id"), label: zone.record.fetch("name"))
  end
end
```

The mode owns a pure projection over its own feature's entities and a colour function over the
values that projection produces. The projection receives a read request, the shape a query handler
receives, with no params and no proposal: `read.model`, `read.engine` for its owner's records, and
`read.query` for a declared dependency's registered read. Zones' Assembly mode reads Assembly names
and colours that way. A projection never connects to the public API. `entity_kind` is open prose: the service tessellates whatever
entity an entry carries, so a later feature may colour a kind this one never anticipated. An
entry's `transform` maps that entity's own contents to world. A value of nil is unclassified, and
a projection that knows a record is only half filled in says `state: :incomplete`; the service
owns the appearance of both, so those two states look the same in every mode.

A mode that paints another feature's entities gives one entry per row of that feature's registered read, one row
per occurrence (two occurrences may share a record id), and resolves each row's occurrence path with the core `OccurrencePath.resolve`, whose last instance is the entity and whose
`transform` is its world transform; it names nothing of the owner's. A mode over Zones reads
`ph_composer.zones.occurrences`, which leaves Faces out so an unreadable Face record elsewhere does not turn the
mode off, and resolves `reference.zone_path`; it paints what Zones' own `by_zone` paints. Mechanical's
`by_ventilator` (`features/mechanical/colour_modes.rb`) is the example: a Zone its slot leaves empty gets no entry, so
it stays uncoloured rather than reading as unclassified (`tests/ruby/mechanical_balance_test.rb`). Resolving a path walks
from the Model root, once per row.

A legend row's state answers for the one field its mode paints. The Faces table's row state answers
for the whole record, and is stricter about two things a mode cannot see without a Model walk: a
dangling Attached zone reference and an adjacency that has gone stale. A Face can therefore read
complete in the viewport and incomplete in the table. Both call a Face with no record unclassified.
In the Face type and Boundary condition modes, a record missing the painted field is incomplete in
both. An Assembly is optional, so the Assembly mode shows a record with no `assembly_id` as
unclassified while the table can call it classified. Neither is the validation register, which owns
severities and finding codes.

An entry's `value` is the legend's key, a string, and the legend's select and isolate commands send
it back unchanged. When the colour is a property of the record a value names rather than a function
of the value (an Assembly's own colour), the entry supplies `colour: [r, g, b]` and the service uses
it ahead of the mode's colour function; Zones' Assembly mode does this, with a colour function that
answers nil. The ramp colours one value at a time, so two values can share a hue; a projection that
must tell every value apart supplies each entry's `colour` from `ColourBy::Palette.spread(values)`,
distinct up to the ramp's length, or passes its entries through `ColourBy::Palette.spread_entries`,
which colours those without a colour of their own. Every built-in ramp mode does one or the other.
An entry's `label` may be a list of parts, as a readout line is (plain text or `[quantity, si_value]`), so
a unit-bearing label ("2.5 m") follows the display units; and an entry may supply `figure`, one
`[quantity, si_value]` the legend sums per row and shows beside the count, or a list of them summed
position by position and shown joined ("60 m³/h / 40 m³/h"); Spaces' modes sum weighted area, airflows,
floor area or net volume. Labels and figures are formatted where they are shown, in the HUD and in
`colour_by.state`, never at rebuild, so a unit switch needs no rebuild: the service repaints each Model it
draws on every display units write (`Preferences.on_units_change`). A row sums the same quantities
throughout; an entry giving others, or a figure that is not quantity pairs, fails the mode.
An entry may also supply `hatch_outline: false` to retain its unclassified hatch while leaving
boundary edges to SketchUp. Omission preserves the solid unclassified boundary. This flag affects
only the unclassified rendering; classified fills keep their existing colour and geometry.
The Assembly mode uses it for Faces with no assigned Assembly so native selection edges remain visible.

An entry may supply `path`, the full root-to-entity array of persistent IDs. Supply it when
the entity belongs to an occurrence inside Groups or Components: the shared renderer then
checks hidden and tag visibility along that occurrence's entire path. A tag is hidden while it, or
any tag folder holding it, is hidden; a tag or tag folder change rebuilds the drawing. Supplied paths with missing
entities or mismatched endpoints draw nothing. Omitting `path` preserves the original entity-only
visibility contract.
Visibility affects the drawing; the legend continues to count the mode's complete projection.
The view command `ph_composer.colour_by.filter` accepts `paths: null` to colour all geometry,
`paths: []` to mute all geometry, or full persistent-ID occurrence paths to colour matching geometry
and mute the rest. Container projections partition their geometry at each Face, so a mask can match
part of a Group. Paths include descendants and distinguish repeated occurrences. A projection
without a path is muted under an explicit mask because its occurrence cannot be identified.
The mask is session state, retained through mode switches and while Colour by is off. This command
supersedes row isolation and writes no records, visibility flags or Undo entries.

A mode may also declare `group:`, a name several modes share, so a screen can offer them from one
place without naming a mode another feature owns: the Zones / Geometry Assembly column binds to
group `"construction"`, which Zones' Assembly mode and Windows' Window Type mode declare. A group
name is a public contract between the features that declare it; a feature that renames one changes
what other screens offer. In the panel, `sections/colour_by.js` `HeaderToggle({ mode })` or
`HeaderToggle({ group })` binds a column header to a mode or a group, and `modes(state)` lists every
registered mode for a screen's options menu. `colour(state, binding, value)` supplies an active
mode's swatch for a matching column's Show choices. `filter(state, paths)` coalesces a screen's
occurrence mask through the public view command. The panel has no legend strip; row selection
and isolation remain public view commands for scripts.

A mode may declare `stroke:`, the width in pixels of the lines its derived shapes draw ("Colour-by
derived geometry"). Thermal bridges' modes, which draw Edges, declare 5.

The shared service owns registration, the one `Sketchup::Overlay` a Model gets, the viewport HUD
legend and cache invalidation. It reads no record and knows no mode, and turning a mode on writes
nothing to the Model, so it is not a registered action: it is reached through the native Colour by
menu, which is built from whatever modes are registered, and read back through the registered
`ph_composer.colour_by.state` query. Nothing in `shell/` or `session/` names a mode or a feature.

### Colour-by derived geometry

Implemented in P3a-05. An `Entry` may carry `derived:`, world-space shapes the service draws in the
entry's colour and state, with or without a backing entity:

```ruby
ColourBy::Entry.new(path: volume.path, value: "2.50", label: "2.50 m",
                    derived: ColourBy::Derived.new(polygons: [floor, roof, *sides], segments: []))
```

- **Shapes.** A polygon is one planar outer loop of three or more points, convex or concave, with
  no holes; the service triangulates it in its own plane and outlines its loop. The projection owns
  planarity: a loop whose points are not coplanar is degenerate, as are collinear, repeated or
  non-finite points and a loop that crosses itself, and a degenerate polygon draws nothing rather than
  being fitted to a plane or drawn in part. A segment is two points, drawn as a line. Nothing raises
  inside `draw`; a malformed `derived` (not points, wrong arity) fails the mode through the existing
  route, so the viewport shows Off and a warning.
- **Coordinates.** Points are `Geom::Point3d` in world coordinates in SketchUp's inches, as every point
  the host hands a projection already is, whatever the Model's display units. The projection owns the
  conversion, from SI values or local coordinates, through the occurrence transform it already holds;
  the service converts nothing.
- **Appearance.** Polygons fill and outline in the entry's colour: translucent, lifted toward the eye
  and depth-tested like Face fills; an unclassified entry's polygons take the hatch and an incomplete
  one's the amber. Segments and outlines draw at the overlay's outline weight, or at the mode's
  `stroke:` when it declares one: a whole number of pixels from 1 to 10, checked at
  registration, set once before the mode's line batches are drawn. It widens every derived line the
  mode draws, polygon outlines included, and nothing else: unclassified outlines and the hatch keep
  their own weights. An entry with both an entity and shapes draws both.
- **Edges.** An Edge contributes no Face geometry, so an entry whose `entity` is an Edge draws only its
  shapes. Each Thermal bridge mode gives each assigned Edge occurrence one world segment, so the Edge
  still serves visibility along its path, select and Locate, and Show only this:

  ```ruby
  feature.colour_mode("ph_composer.thermal_bridges.by_type", label: "Thermal Bridge Type",
                      entity_kind: "edge", stroke: 5, colours: ->(_value) { nil }) do |read|
    Scan.walk(read.model).first.map do |edge|
      ends = [edge.edge.start, edge.edge.end].map { |vertex| vertex.position.transform(edge.transform) }
      ColourBy::Entry.new(entity: edge.edge, transform: edge.transform, path: edge.path,
                          value: type_id, label: type_name, colour: type_rgb,
                          derived: ColourBy::Derived.new(polygons: [], segments: [ends]),
                          figure: ["length", metres])
    end
  end
  ```
- **Visibility.** With `path`, shapes are drawn only while every entity along the path is visible
  (not hidden, tag visible), the same walk the service makes for an entity; with no entity the path
  still names the occurrence the shapes belong to, so the identity check against `entity` is
  skipped. Without `path`, shapes are drawn whenever the mode is, and are muted under an explicit
  occurrence mask, as an entity entry without a path is.
- **Mask and isolation.** The occurrence mask (`filter`) and Show only this apply to the entry's path
  as a whole; shapes are not partitioned. A muted or set-aside entry draws nothing: its Faces are left to SketchUp's
  own drawing.
- **Legend.** One entry counts once, whatever it carries. An entry with neither entity nor shapes
  draws nothing and still counts. Select and Locate act on entries with an entity; shapes alone frame
  the view but select nothing, so a row of shape-only entries is framed and answers that nothing was
  selected rather than refusing.
- **Cache.** Shapes are built at rebuild into the per-colour fill batches and one per-colour line
  batch; the drawing stays whole and keyed on the session revision, and `draw` computes nothing.
  Each readout follows the view state and the session revision by default. A readout that declares
  its record dependencies follows the Model and listed record generations instead. Only
  `selection: true` readouts follow the service's selection generation.
- **One line primitive.** Coloured lines are derived segments. The deferred geometry stage's
  `ColourBy::LineEntry` is not built: an Edge is drawn as an entry with the Edge as `entity` and its
  one world segment in `derived`, as above. A heavier line is the mode's `stroke:`; there is no
  per-entry weight.
- `group:` and the column-header toggles are unaffected: a shape belongs to its entry, an entry to its
  mode.
- **Worked example.** Spaces' four modes (`features/spaces/colour_modes.rb`: By Space, By ventilation,
  By weighting factor, By height) each carry the Volume preview prism (`features/spaces/prism.rb`, pure,
  in world metres, the same value the export writes) as their entries' `derived`, so the prisms show
  while one of those modes is on and never otherwise, with no preview switch of their own. Its two
  readouts (`features/spaces/readouts.rb`) are the readout example: Show Spaces outlines each Volume's prism and anchors each Space at its
  reference point, the plan centroid of its largest Floor Segment at that segment's mean height, with
  optional lines set per Model session by a view command and a native menu, which force a readout
  rebuild because the revision does not change; selection totals sum the Spaces a selection touches, each
  once.

### Colour-by readouts

Implemented in P3a-05. A readout is a separately registered pure projection that returns viewport
text and lines, shown with any mode and with none:

```ruby
feature.colour_readout("ph_composer.spaces.show", label: "Show Spaces", on_by_default: true) do |read|
  ColourBy::Readout.new(anchors: [ColourBy::Anchor.new(point: centre, parts: ["101 ", ["area", 12.4]])],
                        hud: [])
end
```

- **Input.** The read request a mode's projection receives. A readout declared `selection: true` also
  gets `read.selection`, the selected occurrences as full persistent-id paths, and is rebuilt when the
  selection changes (the `selection_changed` host event); other readouts and every mode are not. Like
  a mode's projection, a readout only reads: it never writes, connects to the public API, changes the
  selection or touches the panel.
- **Record dependencies.** Supply `record_kinds:` only when you can name every kind the projection
  reads, including nested queries. An empty array means geometry alone. Omitting the option keeps
  revision-based refresh. Unknown Model changes, Undo, Redo and forced visibility updates still
  rebuild the drawing. Session options that affect the drawing must force a refresh, as Space label
  options do. During one rebuild, readouts with declared kinds from the same feature share
  `read.memo`. Use a shared key only for inputs common to those projections. Show Spaces and selection
  totals share one occurrence scan, then apply label options and selection separately.
- **Output.** `anchors`, each a world point (inches) and one line of parts, drawn with
  `view.draw_text` at the point's screen position, not depth-tested; an anchor behind the camera is
  skipped. An anchor may carry `path`, under the same visibility and mask rules as derived shapes;
  without it, it is drawn whenever the readout is on. `hud` is lines of parts drawn under the legend,
  or at the legend's place when no mode is on. A part is plain text or `[quantity, si_value]`; the
  overlay formats quantities with `PhComposer::Units.format` in the session's display units
  (`context/TECH_STACK.md`, "Display units"), so a readout never formats a unit-bearing number. A third
  element, `{ precision:, group_from: }`, overrides the quantity's format for that part alone, as the Space
  label's whole numbers do. `outlines`,
  optional, are `ColourBy::Outline`s: `points` holds two world points (inches) per line, drawn thin in the one
  readout colour and depth-tested, under the mode's fills and lines; `path` hides and mutes them as on an
  anchor, and section planes cut them.
- **State.** Readouts are on or off per Model session, independently of the active mode, and are not
  remembered across sessions as the last mode is. A readout registered with `on_by_default: true` starts
  on in every Model session, drawn when the session is created and again when its file has loaded. When
  its extension installs while Models are open, it starts on in each of them too. It starts once per
  session, so one the user turned off stays off when its feature is installed again. The overlay is
  attached while a mode is on or a readout has something to draw. `ph_composer.colour_by.state` lists
  the registered readouts and which are on; the view command `ph_composer.colour_by.readout` turns one on or off; the
  native Colour by menu lists them under the modes. A readout that raises is turned off with a notice,
  as a mode is.
- **Menu.** The native Colour by menu lists every registered mode, then Off, then every readout. SketchUp
  adds only at a menu's end, so modes and readouts from an extension that installs after PH-Composer has
  started follow those, in the order they install, with a separator wherever modes and readouts meet. An
  item stays, under its first label, until SketchUp restarts: installing its feature again adds no second one.
- **Registration.** `colour_readout` takes the same diagnostics as `colour_mode`: a duplicate name or
  an owner that is not installed refuses the install.

**The example and the contributor tasks.** `tools/examples/colour_by/example_colour_by.rb` is the
example to copy: an outside feature with a prism mode and a selection-reading readout, tested by
`tests/ruby/example_colour_by_test.rb`, with no line under `colour_by/` naming it. "Add the By height mode
with its prism" (Spaces, P3a-09) changes only
`features/spaces/`: a `colour_mode` whose projection makes one entry per Volume, with the Volume's
path, no entity and a prism (the floor loop, a roof at the Volume's height and its sides) in
`derived`. "Add operation marks to By type" (Windows, P3a-05 slice B) changes only
`features/windows/colour_modes.rb`: each Unit entry keeps its entity and gains segments for its
elements' operations, from the pane plan the Unit's definition is built from, placed by the Unit's
transform. A thermal-bridge mode (Phase 3b) carries each Edge as `entity` and its segment in
`derived`. None of the three adds a line under `colour_by/`.

### Zone views

Implemented in P3a-06. The Zones tab is one table of Zones read through views (D3a-16). A view is a
panel contribution registered with the kit part `table_views` under a host id, as
`table_contributions` keys tables by name. `table_views.js` is a kit module and names no feature. A
screen declares itself a host (`table_views.host(id)`); Zones' screen (`features/zones/overview.js`)
is the host for `"ph_composer.zones"`, may name Zones, and reads the views registered there without
naming any. Faces (`features/zones/faces_view.js`) registers through the same contract as any other.

```js
PhComposerUI.get("table_views").register("ph_composer.zones", {
  id: "example.zones.areas", label: "Areas", order: 90,
  sections: ["ph_composer.zones.overview"],     // listed only while the snapshot publishes these
  zoneFields: [],                                // the Zone cells it shows; both when omitted
  columns: function (vs, profile) { return [["gross_m2", "Gross area"]]; }, // after the Zone cells
  value: function (vs, row, field, profile) {}   // a cell's text, for Zone rows and the view's own rows
});
```

Every hook receives the view's own state first: what `create(host)` returned, or `{}` without one.
`host` is the view's only reach into the screen: `session`, `send`, `snapshot`, `revision`, `edits`
and `look` (the screen's request channels), `gated` (the read-only Zone occurrences by path),
`draftReason()`, `refuse(reason)`, `disposed`, `activeView()` (the id shown now), `show(id)` (shows
a view through the tab's and the view row's guards, and answers whether it did) and `segmentMove(zones)` (the
Building Segment choice for the view's selection bar: `{ root, paint() }`, moving the Zone records `zones()`
answers). A hook a view leaves out takes the host's default,
so `tools/examples/zones/example_zone_view.js`, two columns and `value`, is a complete view.

| Hooks | What the host asks |
| --- | --- |
| `attach({ surface, mount, toolbar, hiddenColumns })`, `prepare(rows, state)`, `painted()` | Once, the view's own surface, table mount and tools slot in the controls row (Spaces binds its range-edit grid there; `help` puts a help button first); each paint, its rows before the table paints (to refresh cell drafts), and a call after every paint, a row opened from its chevron included |
| `create`, `dispose`, `consume(state, send)` | The view's state for one Model, and what it reads from each snapshot before rows are built. Every listed view consumes, shown or not, so work that arrives for a hidden view (a native handoff, a tool that turned on late) still reaches it |
| `zoneRecord(record)`, `children(row)`, `initiallyOpen(row)`, `extraRows()`, `tiers` | What a Zone row carries for the view, the rows beneath it (none by default), whether a row the view adds opens by default (`null`: the host's rule), top-level group rows after the Zones (records outside every Zone; `record.zone` is null; they follow the Zones in any sort, count as no Zone, and show while the text filter and the view's filters pass them), and how many tree levels open (2 by default; Spaces, four deep, gives 3) |
| `columns`, `leadingColumns`, `value`, `cell(td, row, field)`, `decorate`, `rowFlagged(row)`, `zoneMarker(row)` (asked of every row, the host's Zone states first), `widths`, `hiddenColumns`, `optionalColumns` | The view's columns (`leadingColumns` sit before Name), their text or in-place control, a cell's flag, a row amber across, its Actions and Hierarchy cells too (Spaces: No Spaces), the Zone row's marker after the host's own, default widths, the columns hidden at first, and the `[field, label]` pairs the Columns menu shows or hides |
| `menus` | The view's own icon-button menus in the control row, after the host's Columns and Colour by: each `{ label, icon, unavailable(vs), fill(vs, toggle) }`. `label` is the tooltip, accessible name and menu heading; `icon` a registered icon. `fill` runs each time the menu opens and adds its choices through `toggle(text, pressed, run)`; `unavailable`, asked on every paint, answers why the menu cannot open now, or null, and the host keeps the button on screen with that reason as its tooltip. Spaces declares Labels (its label lines, unavailable while Show Spaces is off) and "Spaces view settings" (Show Spaces and Selection totals); `sections/colour_by.js` `readouts(state)` and `showReadout(state, name, on)` reach any feature's readouts without naming one |
| `colourBy`, `sorted`, `filteredFields`, `filterValues`, `filterLabel`, `headerAction`, `headerHelp(field)`, `menuValueAction`, `menuExtra` | The view's columns' Colour-by bindings, sort and value filters, and anything its column header and menu add (Faces adds the Classify paint, Spaces the Mark floor paint); the host closes the menu once a value action has run. `headerHelp` answers a column header's tooltip, or null for its label (Spaces: Transfer reaches PHPP only) |
| `zoneMatch`, `rowMatch`, `search`, `queryMatch(row, query, zone)`, `sortValue(record, field)`, `sort(list, field, direction)`, `viewportPaths` | How the view's filters and sort reach Zone rows (`sortValue` gives a Zone row's value in the view's sorted columns), its own rows and the viewport mask (by default each Zone that passes `zoneMatch`, whole). When the text filter matches a Zone only through the view's `search` text, `queryMatch` says which of the view's rows still show (by default all) |
| `actions(row)`, `zoneActions(row)`, `action(row, item, control)`, `inspect`, `locate(row)`, `clearLocate`, `selected(row)` | Row actions (`control` is the pressed button, to anchor what it opens), the Zone row's actions after Make independent, Locate (`clearLocate` answers whether it cleared anything), and which rows paint as selected (Spaces: the row open in the edit context) |
| `checkedZones()`, `checkZones(keys)` | The Zone rows every row beneath which this view has checked, and checking everything beneath Zones another view handed over |
| `segmentSums(group, profile)` | The text of the view's columns on a Segment heading row, by field: `group` is `{ key, segment, rows }`, its key as the Zones and Spaces reads key their `building_segments` sums (the Segment's id, or `""` for none), the Segment record (null for none or one not adopted) and its Zone rows. Geometry shows the Segment's gross area, Spaces its areas, volume and airflows. A view reads published sums and adds none of its own |
| `segmentCell(td, group, field, profile)` | A Segment heading cell the view draws itself, answering true when it did, after the host's Name cell: Programs puts a single dwelling's bedrooms, occupants and Equipment Set there as inputs, and an amber "?" on a sum some Zone lacks |
| `check(context)`, `selectionBar(overview)`, `settings`, `navigate(intent)`, `count`, `placeholder` | Checkboxes for the rows it checks, a selection bar, a settings control for the page header, a navigation intent's `check`, what the control row's count adds after the Zones ("4 Spaces"), and the text filter's placeholder |
| `retainRows(previous, state)` | Optional. After `consume`, answer true for a delta that leaves the view's row projection and ordinary cells valid. The host checks its own Zone data, draft state and display profile. The table still paints headings, row actions, selection and new cells. Set `retainOnActionResult: true` to allow the same check for an action result that keeps the same sections. Other request results, local repaints, view switches and replacements take the full path. |
| `draftReason`, `cancelDrafts`, `canCancelDrafts`, `leaveReason`, `leave`, `escape` | Work a filter, a switch or shutting a row must not hide, and how the guard's notice cancels it (offered only while `canCancelDrafts` answers, never for an edit already sent); what holds a switch; what stops on a switch away; Escape, true when the view used it |

- **Listing.** A view is listed while the snapshot publishes every section it names, so a build
  without a feature shows none of its views, with no line in the composition root. With one view
  listed the view row is hidden; with none the host shows the Zone rows alone.
- **The host keeps** the Zone rows and their Name column, the Zone row's in-place cells
  (`zone_cells.js`: Level, Ground depth), Make independent, the text filter, the Zone filter (Level),
  the Segment heading rows and New Building Segment, which rows are expanded (the control row's one Collapse all / Expand all
  toggle reaches every row with rows beneath it), the control row's Columns and Colour by menus, and the panel hooks (`navigationGuard`, `outcomeText`, `workedOn`).
- **A view owns** its rows, its columns, their header Colour-by toggles and value filters, its sort,
  its checked rows, its selection bar, its settings and its tools. Checked Zones are shared: on a
  switch the host asks the old view which Zone rows are fully checked (`checkedZones`) and, when there
  are any, hands those Zones to the new view (`checkZones`), which checks everything beneath them in
  place of what it had checked. A view otherwise keeps its own checks through a switch away and back. Each view has its own surface and
  table mount, so its column widths, hidden columns and column menus are its own. The host keeps one
  controls row and moves the view's column filters and sort out of it and back on a switch; a Zone
  filter stays while the next view shows its column and otherwise leaves with the view that does, so
  no filter applies without a column to clear it from; hiding a column through the Columns menu drops its
  filter for the same reason, and showing a Zone column again drops the older copy a view kept. The
  Columns menu changes nothing while a Zone edit is held. A column has a menu when it sorts (`sorted`) or
  filters (`filteredFields`), and offers only those. All of it survives a switch away and back.
- **Switching** is a host action that sends nothing to the Model and never changes the SketchUp
  selection. It is refused while `draftReason` or `leaveReason` answers; otherwise it calls the old
  view's `leave` (Faces stops its paint tool and hides its bar), restores
  the new view's filters and sort, repaints the page header's settings slot from the new view, and
  remembers the choice on this computer (the `table_view` display preference, keyed by host id), as
  the last Colour-by mode is remembered. A view state is never written to the Model, which would
  dirty it and add an Undo entry. A session opens on the remembered view while it is listed, else the
  first. A shown view that stops being listed leaves the same way, unless `draftReason` or
  `leaveReason` answers: it stays listed until that work is done. The Colour by menu lists every
  registered mode, whatever columns are shown, and is pressed while a mode is on.
- **Gestures.** The host owns the gestures that clear Locate (a pointer press elsewhere, Escape). A
  Locate outline outlasts a switch, so they reach every view's `clearLocate`. Escape unwinds one layer
  at a time: an open bubble or column menu, then the shown view's `escape` (Faces: the Classify
  palette, then the checked set, then its Locate outline), then an outline another view left. A
  press on the view row does not clear it. A navigation intent names its view
  (`panel.navigate("overview", { view, check, locate })`); the host switches to it, guards included,
  sets `intent.viewShown`, and applies `check` only when the view is shown.
- **The view row** is the shared subtabs nav (`subtabs.js`, `aria-label` "Zone views") above the
  "Zones" heading, as Window Types places its row, with one surface per view.
- **Registration** refuses a view without an id or label and a duplicate id under one host when it
  registers. A view registered before its host declares itself is held and listed once it does; the
  panel reports one whose host never declares when it is ready.

- **Segment heading rows** (`features/zones/segment_rows.js`, P4a-02). In every view the host puts
  each Zone under its Building Segment's heading row: the Model's Segments by name, each shown even
  while empty (under a text or column filter, only while one of its Zones shows), then Zones whose
  Segment this Model has not adopted (with an Adopt action), then No Building Segment, muted, last and
  only while it holds a Zone. A view's own `extraRows` follow under no heading. A heading is the kit's
  heading row (`row.heading`: no chevron, no checkbox, no select target, `data-heading-key` in place of
  `data-row-key`), never passed to a view's hooks except `segmentSums`. Its Name cell shows the name
  (cut, whole in its tooltip) and a findings flag, then the tags of every heading contribution;
  Settings and Delete sit in its Actions cell. New Building Segment
  (`ph_composer.zones.create_segment`) opens the new name in place; Delete names the Zones'
  destination and the settings that go; each is one request and one Undo step.
- **Heading contributions.** Any feature adds tags and findings to every Segment heading in every
  view, without the host naming it, through the kit's heading registry:

  ```js
  PhComposerUI.get("table_views").heading("ph_composer.zones", {
    id: "example.single_dwelling", order: 20,     // its own under the host; Zones' Default tag is 10
    segmentHeading: function (segment, state) {   // the Segment record and the panel state
      return { tags: [{ text: "Single dwelling", tooltip: "..." }], findings: [{ message: "..." }] };
    }                                             // or null for nothing on this Segment
  });
  ```

  A tag with `open(anchor)` is a button (its accessible name `label`, else its text) that hands itself to `open` as
  the anchor for what it shows: the Single dwelling tag opens the lock bubble. Another tab or a view opens one
  Segment's settings dialog with `panel.navigate("overview", { segmentSettings: id })`, as the heading's Settings
  does, the lock bubble's Open settings among them.

**Contributor tasks traced.** "Add the Spaces view" (P3a-07) adds one module under
`html/features/spaces/` registering under `"ph_composer.zones"`: Space, Volume and Floor Segment rows
three deep through `children`, sums on the Zone row through `value`; no Zones file changes. "Add an
Occupancy view" registers `columns` and `value` with no `children`, as the example does, and
`segmentSums` for its heading sums. "Tag the Segments that are single dwellings" (Programs, P4a-08)
registers one heading contribution; no Zones file changes. "Add the Programs view" (P4a-09) registers one view
under `html/features/programs/` with `columns`, `value`, `cell`, `check`, `selectionBar`, `segmentSums` and
`segmentCell`; the host gained `segmentCell`, a tag's `open` and the `segmentSettings` intent, each generic.

### Source cards

A feature adds a card, with its pane, to a page that another feature builds on the `source_cards` kit part. The page
lists `SourceCards.contributed(page)` and names no contributor. Climate is the one page that does, after its Site
location card; Project details (`html/features/project/details.js`) is the example.

```js
PhComposerUI.get("source_cards").contribute("climate", {
  id: "example", title: "Example",
  create: function (context) {              // { session, send, repaint }, once per Model session
    return {
      root: node,                           // the pane, shown while the card is selected
      primary: button,                      // the page header's primary action then, or null
      render: function (state) {            // each paint; answers the card's lines and chip
        return { lines: [], chip: { text: "Not set" } };
      },
      dispose: function () {}
    };
  }
});
```

An id can be used once per page. The pane reads its own snapshot sections from `state` and writes through its own
operations, so the two features share nothing but the page.

### Building Segment settings

Implemented in P4a-02. One dialog per Building Segment, opened from its heading row in any Zone view,
edits the Segment's General values (Zones' own section: name, colour, "New Zones join this Segment")
and one section per settings namespace another feature registers. Each section's data is a structured
extension on the Segment record (`ph_composer.zones.building_segment`), under a namespace its feature
registers with `feature.extension` ("Metadata and structured extension data", below). The dialog
frame, the General section and Save are Zones'; the frame names no section.

```js
PhComposerUI.get("panel").segmentSettingsSection("example.segment.note", {
  title: "Note", order: 90,                 // after General, by order
  readOnly: false,                          // true: renders, collects nothing, needs no collect
  render: function (segment, draft, context) { return node; },   // draft: a copy of the stored payload, or {}
  validate: function (draft) { return []; },                      // problems; any holds Save
  collect: function (draft) { return payload; },                  // what Save sends for this namespace
  receive: function (state, draft, context) {}                    // optional: each snapshot while open
});
```

`render` returns the section's content and calls `context.changed()` after editing the draft: that marks the
section changed and the dialog validates again. Rows use the dialog module's own parts, which every section shares:
`SegmentSettings.row(label, control)` (`phc-segment-settings-row`, a label beside its control) and
`SegmentSettings.number(label, text, unit, disabled, changed)`, a text field with its unit after it on one line,
which calls `changed(text)` on each keystroke (`PhComposerUI.get("features/zones/segment_settings")`; a feature that
uses them requires `ph_composer.zones`, which owns the dialog).

A section that shows something worked out from the Model asks for it while the dialog is open, never on a panel
refresh. `context.query(label)` gives it a read-only channel for `query.invoke` (`request.channel`), which the dialog
resets whenever it closes, so a late answer is ignored and no unanswered read
outlives the dialog. The section declares `receive(state, draft, context)`, which the dialog calls with every
snapshot while it is open, and settles its read there with the channel's `consume(state)`. `receive` may repaint
what the section shows; it never edits the draft or calls `context.changed()`, so a value the Model fills stays
blank in the payload. Foundation (`html/features/foundation_interface/segment_section.js`) asks
`ph_composer.foundation_interface.segment.suggest` when the dialog opens and whenever its list of types changes,
resetting the channel first so an answer to the earlier list is never shown. Only a changed
section is validated and sent, so a section the user leaves alone keeps its stored payload.
`context.state` is the panel state the dialog opened on. A section that depends on another reads that section's
draft as it stands with `context.draft(namespace)` (a copy, or null) and declares `refresh(draft, context)`, which
the dialog calls after every edit; it never writes another's draft (Occupancy reads the certification category
this way). Save sends one
`ph_composer.zones.save_segment_settings`: the General values, the default, each changed section's
payload by namespace, and the Segment's `extension_data` as read. Zones
checks each payload with that namespace's installed validator (`Records::Extension#problems`), so a
payload it refuses refuses the whole save and nothing is written, and stages it with
`engine.propose_metadata_update` in the same proposal as the General values: one Undo step, and no
section owner writes the Segment record. A Zone keeps only its Segment's values as evidence, so a
settings save touches the Segment alone and a locked member Zone never blocks it; a rename or a new
default still rewrites each member Zone. Cancel, the close icon and Escape write nothing.

A section's owner adds its own side effects to the same Undo step by declaring a transition
contributor for `ph_composer.zones.segment_settings_saved` ("Transition contributors" in
[CONTRACTS.md](CONTRACTS.md)). Its description is `building_segment_id` and `namespaces`, the
namespaces whose payload changed. An owner whose payload names a record of its own that must exist first (a default
it stores only on first use) answers `ph_composer.zones.segment_settings_saving` as well, which every Save emits
before Zones stages the payloads; its description is `building_segment_id` and `extension_payloads`, the payloads
by namespace as sent. Either way the owner requires `ph_composer.zones`, writes only its own kinds
and leaves the Segment record to Zones; it may not change what Save staged. To write its own payload on the
Segment's Zones, or a payload from its own action, it calls Zones' participant `ph_composer.zones.stage_extension`
(CONTRACTS.md, "Occupancy"), which `save_segment_settings` names for its transition's contributors.

A setting that reaches the HBJSON is exported by its owner, not by Zones. The owner's export contributor
claims its namespace on the Building Segment kind (`entity_projections: [{"namespace", "target_kind" =>
"ph_composer.zones.building_segment", "source_section" => "ph_composer.zones.export.zones", "fields"}]`),
and Zones' section hands it the declared fields of each Segment an exported Zone names, as
`{"id", "path" => nil, "payload"}` rows ("Exporting a payload on another feature's entity" in
[CONTRACTS.md](CONTRACTS.md)). The Zones section's projection (`reader.section(...)`) gives each Zone
occurrence's `building_segment_id` and `building_segment_export_identifier`, so the owner can write one
record per exported Segment, defaults included. Its Python section attaches at the `SEGMENT` host, keyed by
that export identifier, and changes the draft of the shared honeybee-ph `BldgSegment` it is handed, which the assembly
then shares read-only between the Segment's Rooms. A namespace declared
`export_relevance: "required"` with no claim blocks every export of a Segment that carries it;
`"local_only"` stays in the Model with a finding.

The development example is `tools/examples/zones/example_segment_note.rb` (the namespace and its
validator) and `example_segment_note.js` (its section), loaded together by
`example_segment_note_load.rb`; `tests/ruby/segment_settings_test.rb` runs the Ruby contract and the
browser preview loads the section. The first shipped section is Phius certification
(`features/certification/`, `html/features/certification/section.js` and
`python/ph_composer_translation/certification_sections.py`), which also exports;
`tests/ruby/segment_certification_test.rb` runs a development namespace through the same claim.
Occupancy (`features/programs/single_dwelling.rb`, `html/features/programs/occupancy.js`) is the section with a
transition contributor and a `segmentHeading` contribution. Airtightness (`features/programs/`,
`html/features/programs/airtightness.js` and
`airtightness_sections.py`) shows the other shape: its Python section attaches at `ROOM`, one record per
exported Zone of a Segment with settings, and its finalizer sets the shared `BldgSegment` once per Segment
(`building_segments.edit`).

### Native menu items

Implemented in P1-D. Some things a user asks for change no record and open no operation: starting a
viewport tool, choosing its palette, turning a Colour-by mode on. They are not actions, because an
action is a validated Model change, and registering them as one would manufacture an Undo entry for
something that changed nothing. A feature declares them as menu items instead:

```ruby
feature.menu_item("ph_composer.zones.faces.classify_face_type_wall",
                  label: "Wall", menu: "Set Face Type", extensions_menu: true,
                  state: ->(session) { ... MF_CHECKED or MF_UNCHECKED }) do |session|
  Zones::Faces.classify_tool(session).choose("face_type", "Wall")
end
```

`menu` is the submenu's label and is open prose; items are grouped under it in registration order,
and `separator_after` closes a group. A `menu` equal to `EXTENSION_NAME` makes no submenu: its items sit
directly in the extension's own menu. The handler receives the current `ModelSession`. `state` is
optional and is what makes an item show whether its choice is the current one.

`shell/` builds the Extensions submenu and the viewport context menu from whatever is registered,
so an outside feature reaches both without a line added to it. On a right-click everything sits under
one PH-Composer submenu, which appears only when something in it applies.

The Extensions menu cannot ask `available`, so it shows an item whatever is selected.
An item is therefore on the right-click menu only, unless it declares `extensions_menu`: `true` also
places it in the Extensions menu under its `menu` name, and `:setup` places it in that menu's Setup
submenu, one separated group per `menu` name. Opt in only for an item that does something useful with
nothing selected: a viewport tool, a paint palette, an entry point or machine setup. A selection action
stays on the right-click menu. `menu_entries` providers are right-click only and take no placement. Nothing in `shell/` or `session/`
names a menu item, a mode or a feature, and no feature's words appear there: a label comes from the
declaring feature, which is also where `context/UBIQUITOUS_LANGUAGE.md`'s glossary words live.

An extension that installs after PH-Composer has started gets its `extensions_menu` items too. SketchUp adds
only at a menu's end, so each one ends the submenu it names. A new submenu, and an item in the extension's own
menu, goes below Send Feedback, after a separator. A `:setup` item starts a new group at the end of Setup,
unless its group is already the last one there. An item stays as first installed until SketchUp restarts:
installing its feature again adds no second one.

A menu item is the native-menu route to those things. The same state has to be reachable from the
panel and from a client, and that is a view command.

Native menu handlers also serve as entry points to registered Model actions. They obtain explicit
references and the read revision, then invoke the same public action used by the panel and agents;
they never write Model records directly. A selected-Face choice applies one attribute immediately.
Without selected Faces, the same choice loads the paint tool through its view command.

`available: ->(read) { ... }` controls context-menu visibility. An optional
`feature.menu_entries(name, menu: ..., available: ...) { |read| [Declarations::MenuEntry.new(label: ..., handler: ...)] }`
supplies current record-dependent items, such as Attached zones. Both receive the same read request
as a Colour-by projection, under the declaring feature's owner, with `read.session` for
session-owned state. Menu handlers and `state:` tests still receive the session; a handler that
reads or invokes is a client and keeps one long-lived context per session, as the Zones selection
client and the Windows menu do. A test or provider that raises is logged and its item left out;
the rest of the context menu is still built. Providers run only while building a context menu,
never for the Extensions menu. The shell validates the supplied entry shapes and remains
independent of contributor vocabulary and record kinds.

A feature whose Groups or Faces must not be turned into something else constructs their
`Records::EntityStore` with `claims_entity: true`. `Records::EntityStore.claimed?(entities)` and
`selection_claimed?(model)`, which also counts the open contexts, are the one check another feature
reads, so its menu rule and its action refuse without naming the claimant. `claimed_within?(entities)`
also reads everything inside the Groups and components among them, at any depth: a feature that would turn
a container into something of its own reads it, since the container's contents go with it. A record that
cannot be parsed still claims. Spaces claims its Space, Volume and Floor Segment records; Zones and Windows
read the check. Make Zone refuses a Group holding a claimed object at any depth (`target.wrong_hierarchy`),
and Restore, which regroups stamped Faces, refuses a claimed member (`target.wrong_kind`). A Zone does not
claim: it hosts other features' objects on purpose, by their records, never by taking their Groups into its
own. A Zone record already on or inside a claimed Group, from a Model made before that refusal, reads the
`zone.ownership_conflict` finding, which does not block export, and nothing repairs it automatically.

A feature whose record takes Faces out of a Zone's envelope without making them its own constructs its
store with `excludes_from_envelope: true`. `Records::EntityStore.envelope_excluded?(inside)` and its
detached twin `envelope_excluded_entries?(entries)` are the one check Zones reads, so the envelope never
names the feature that excludes. A claim wins: a Face inside a claimed entity is never excluded through a
container above it. Shading's mark is the only excluding store (context/CONTRACTS.md, "The shading mark").
Zones applies the check to Face leaves at its four funnels, and an explicit reference to an excluded Face
refuses `face.outside_envelope` (context/CONTRACTS.md, "Zones geometry rules", "Envelope exclusion"). A
feature that walks a Zone's Faces itself, as Spaces' candidate Faces do, reads the same check.

### Toolbar items

A feature that wants a button on the `PH-Composer` SketchUp toolbar declares `toolbar_item` in its
own `install`, using the same namespaced registration contract as `menu_item`:

```ruby
feature.toolbar_item("ph_composer.zones.make_toolbar",
                     label: "Make Zone",
                     tooltip: "Turn the selected Group into a Zone",
                     icon_mac: File.join(ICONS_DIR, "make-zone.pdf"),
                     icon_win: File.join(ICONS_DIR, "make-zone.svg")) do |session|
  # Check selection eligibility in the click handler rather than greying out in `state:`.
  Zones::ZoneMenu::Client.new(session).make
end
```

`Commands.install_toolbar` places `Open PH-Composer` first, then appends every declared
`toolbar_item` in registration order without feature-specific branching in `shell/commands.rb`.
Third-party extensions that call `Registry.install` after PH-Composer starts have their toolbar
items appended automatically to the live toolbar without recreating it.
`icon_mac` (PDF or SVG) and `icon_win` (SVG) supply SketchUp's platform vector icons. One SVG can serve both. By default
`requires_session` is `true`, the handler receives the current `ModelSession`, and the button is
greyed (`MF_GRAYED`) when no Model is active; setting `requires_session: false` runs the handler
even when no Model is active and passes `nil` to `state` when no Model is active. Because SketchUp
on macOS does not reliably re-poll toolbar `set_validation_proc` on selection changes, reserve
`state:` for active-tool or mode toggles rather than selection-dependent greying, and check
selection eligibility inside the click handler. A raising `state` proc is logged and returns
`MF_UNCHECKED` so it cannot disrupt SketchUp's toolbar redraw loop. `separator_after: true` closes
a button group. On startup, the toolbar calls `show` when `get_last_state == TB_NEVER_SHOWN` and
`restore` thereafter so user hide/show preferences persist across restarts.

### Setup entries

Implemented in WT-12 (#343). Setup for this computer that belongs to no page, such as agent access,
has one place in the panel: the Setup view, behind the gear at the right end of the tab row. An entry
there is a native menu item its feature marks `in_setup`, with an optional `summary`, one line of
current state:

```ruby
feature.menu_item("ph_composer.agent_access.open", label: "Agent Access…", menu: "Agent Access",
                  available: ->(_read) { false }, in_setup: true, extensions_menu: :setup,
                  summary: ->(_session) { AgentAccess.setup_summary }) { |_session| Dialog.show }
```

The view lists the entries under their `menu` name in registration order, each with its summary and a
button labelled as the item, and the button runs the item's handler with the current session, exactly
as the Extensions menu does (`shell/setup_entries.rb`, through the panel's `panel.setup_entries` and
`panel.setup_open`). The panel asks for the entries each time the view opens and when its window
regains focus, so a summary can be stale while another window is in front. A summary that raises or
answers no text is logged and left out; the entry still shows. An entry is a static item with no
`state`: an entries provider cannot be one, and a check mark or greyed state has no button to carry it.

An entry whose window is a dialog in the panel opens it through the panel: its handler calls
`session.open_in_panel(owner, intent)`, where `owner` is the feature id (or an operation name) the page
registered with `panel.workedOn` and `intent` is a JSON object that page's `onNavigate` reads. The shell
shows the panel, or brings it forward, and hands the page the intent once it shows that Model, so the same
handler serves the Setup view and the Extensions menu with the panel closed. Ruby names no tab. Climate's
entry is the example:

```ruby
feature.menu_item("ph_composer.climate.data.open", label: "Climate Data on This Computer…", menu: "Climate",
                  available: ->(_read) { false }, in_setup: true, extensions_menu: :setup,
                  summary: ->(_session) { Folders::Operations.setup_summary }) do |session|
  session.open_in_panel("ph_composer.climate", "open" => "climate_data")
end
```

Only a user command opens the panel, so only a handler calls `open_in_panel`.

It is not an operation. A menu item is already the user's own route, so the panel reaching it gives
no one more, and nothing here is registered with `PhComposer::API`: no client can list or run a Setup
entry. Setup a client should reach is a setup command.

### View commands

Implemented in P1-D. A view command changes what the host shows and nothing else: the selection, the
camera, the active Colour-by mode, a running tool's palette. It is the write channel for viewport
state, and it is a third verb beside `query` and `action` because neither one fits. A query cannot
do it: `context/AGENT_INTERFACE.md` says a read never changes the camera or the selection. An action
cannot do it either: an action's contract is a named native operation the user can undo, and there is
nothing here to undo.

```ruby
feature.view_command("ph_composer.zones.faces.locate",
                     description: "Bring an explicit set of Faces into view and outline them, " \
                                  "leaving the selection alone.",
                     params: LOCATE_PARAMS, result: LOCATE_RESULT, refuses: []) do |request|
  Zones::Faces.locate(request)
end
```

The handler takes the same `request` a query's does and returns a JSON value against its declared
result schema. What it must not do is write a record, open a `ModelOperation` or advance the session
revision; a handler that needs to wants `action`.

A view command that fails part-way leaves viewport state unspecified. Its outcome reports `effect`
`none`, which is a statement about the Model: the SKP is untouched, because nothing here opens an
operation. A client that needs to know what the viewport now shows re-reads it rather than assuming.

Every client reaches one the same way: `API.view(context:, name:, params:)` with no sequence number
and no expected revision, because there is nothing to retry and nothing for a stale revision to
protect. It refuses while the session is busy, as a read does, so it cannot move the camera out from
under an operation that is still running. Access is the `view` capability, separate from `read`
because a read never moves either, and separate from `model_write` because nothing it does reaches
the SKP. The panel sends `view.invoke` and settles the answer in its own result slot.

### Setup commands

A setup command changes session or machine state and never the Model or the viewport: reading a
configured library into session memory (`ph_composer.library.load`), adding a library file or folder
on this machine (`.providers.add_file`, `.providers.add_folder`), removing one
(`.providers.remove`) and clearing a stored setup that can no longer be read (`.providers.reset`).
Hosted libraries add `.connections.connect`, `.disconnect`, `.reauthorize`, `.settings` and `.remove`
(sign out and erase the stored credential), each taking a `provider_kind`, and
`ph_composer.library.cancel_load`; `ph_composer.library.connections` lists each connection's label,
state and actions.
Climate adds the climate data folder commands, `ph_composer.climate.folders.add`, `.locate`,
`.rename`, `.remove` and `.remember_dataset`; `add` and `locate` take the folder the user chooses
through `approval:`.
It is a fourth verb because none of the other three fits: a read never
changes state, an action is an undoable Model operation, and a view command changes only what the
host shows.

```ruby
feature.setup_command("ph_composer.library.providers.remove",
                      description: "Remove a configured library from this machine.",
                      params: REMOVE_PARAMS, result: PROVIDERS,
                      refuses: %w[library.setup_unavailable library.setup_unreadable]) do |request|
  Library::Setup.remove(request.params.fetch("provider_id"))
end
```

The handler takes the same `request` a query's does. It must not write a record, open a
`ModelOperation` or advance the revision. Every client calls `API.setup(context:, name:, params:)`
with no sequence and no expected revision; it refuses while the session is busy. Access is the
`setup` capability, which `API.connect` never grants by default: changing what is configured on the
user's machine is granted explicitly, as `export` is. The panel sends `setup.invoke` and settles
the answer in its own result slot. A setup command takes the same optional `approval:` and
`precondition:` a file export does (see "Registered file exports").

### Per-computer settings

A setting that belongs to this computer rather than to a Model, and that every SketchUp version must
read, goes in PH-Composer's own settings file, `shell/computer_settings.rb`, not in
`Sketchup.write_default` (which is per SketchUp version). A feature owns one section under its own id:
`ComputerSettings.read(feature_id)` answers the section or `{}`, and
`ComputerSettings.write(feature_id) { |section| new_section }` changes it under the file's lock. The
feature validates the section on every read and before every write, and maps
`ComputerSettings::Refused#reason` to its own codes. Climate's climate data folders are the model
(`features/climate/folders/store.rb`). Writes go through setup commands, never a Model operation.
Placement and write rules are in [TECH_STACK.md](TECH_STACK.md), "This computer's settings file", and
the contract in [CONTRACTS.md](CONTRACTS.md), "This computer's settings file".

### Viewport tools

Classify, Window Place, Spaces' Mark floor (`features/spaces/mark_tool.rb`, started by the
`ph_composer.spaces.mark_tool.start` view command with a weighting factor), Spaces' Set Height
(`features/spaces/set_height_tool.rb`, started from its menu item with the selection's Volume already picked; a
Volume's prism is drawn, not modelled, so it tests the pointer ray against the prisms it read for the revision, `PrismPick`, instead of `Pick`) and the
thermal-bridge edge tool (`features/thermal_bridges/edge_tool.rb`, armed by
`ph_composer.thermal_bridges.edge_tool.choose` with a type and quantity; it picks with `Pick.edge_path` and asks
`zones.containment` per hovered path) and the underlay point tool (`features/underlays/point_tool.rb`, started by
`ph_composer.underlays.point_tool.start`; it writes nothing and hands two points to the panel through its snapshot
section, each run numbered so a client never takes an earlier run's points) use this contract. A feature that authors by pointing writes a `Sketchup::Tool` and starts it from a menu item or a
registered view command. The rules below come from Classify's host gate
([evidence](../planning/archive/phase-01-faces-and-zones/evidence/p1-d-classify-tool.md)).

- **Pick, never walk.** `Pick.face_path(view, x, y)` answers what is under the pointer as a
  root-to-leaf instance path. `Pick.face_point` adds the world-space camera-ray intersection
  with that same Face from one pick. A feature turns the path into an occurrence without touching the
  Model. A pointer move happens tens of times a second; a Model walk per move costs what P1-D
  measured a walk to cost. `core/pick.rb` and `core/drag_set.rb` name no feature.
- **The tool owns the gesture, not the change.** It calls a registered action through `API.invoke`
  with its own caller handle and sequence numbers, exactly as any other client does. It opens no
  `ModelOperation` itself, so an abandoned gesture writes nothing and leaves no Undo entry, and one
  completed gesture is one Undo step however many entities the pointer crossed.
- **Freeze intent and revision at button-down.** Both belong to the gesture, not to the tool. A
  palette changed mid-drag must not change what the drag in progress writes, and a gesture applied
  against the revision it began at refuses as `revision.stale` rather than writing through a change
  someone else committed underneath it.
- **Bound the collection one past the limit** so the operation that owns the limit refuses, rather
  than the tool silently applying the first N of what the pointer crossed. The Classify limit is
  `GESTURE_FACE_LIMIT`, owned by the Face schema, and Mark floor's `FLOOR_GESTURE_LIMIT`, owned by the
  Floor Segment schema; see [TECH_STACK.md](TECH_STACK.md#envelope-geometry).
- **Talk to the status bar, not only the session.** The panel is the only subscriber to a session
  notice, and a viewport tool is used with the panel closed, so a refusal delivered only that way
  is silent exactly where it matters. Results and refusals reach both `Sketchup.status_text=`
  and the session notice. Routine activation guidance uses the status bar alone so it does not
  cover the panel controls; see [D7 F8](../planning/archive/phase-01-faces-and-zones/evidence/p1-d-overview.md).
- **Cancel on every route, and leave nothing behind.** Escape, deactivation, a suspended context
  and a callback that raised all abandon the pending gesture. Track whether the button is actually
  down: a press whose release the host never delivered must not leave later hovers collecting. The
  tool is session feature state, so `detach` must take it, and anything it forced on, with a
  closing Model.
- **Give the Colour-by mode back.** A tool that turns a mode on holds it through a
  `ColourBy::Lease` (`colour_by/lease.rb`): `take` turns it on without remembering it, and `release` on
  deactivation puts back the mode from before the first take, or none, unless the user picked another
  meanwhile.
- **Do not reach for gestures the host reserves.** A custom tool receives no
  double-click-to-enter-group; that belongs to the Select tool, as it does for every native drawing
  tool. Reach geometry inside a container through the picked path instead.

## Metadata and structured extension data

Every authored entity supports a JSON-compatible `user_data` mapping: the Model, definitions,
geometry records, assignments, managed options and nested parts. The
[user data guide](../docs/USER_DATA.md) is the coverage table, one row per entity, and a script's
entry point is step 9 of the [API quickstart](../docs/API_QUICKSTART.md#9-attach-your-own-data-to-a-face-and-a-material).
Contributors use namespaced keys, for example:

```json
{"user_data": {"example_org": {"review_status": "needs_site_check"}}}
```

Ordinary edits and supported persistence round trips preserve this metadata. Public operations
read and update it without requiring raw dictionary access; updates participate in Undo. Catalog
records of every kind take it through `ph_composer.records.update_metadata`
(`engine.propose_metadata_update`); built-in update actions edit values only. A kind whose nested
objects carry their own map declares them as `parts:` (`Records::Part`, such as an Assembly's
`layers[]`), and the same action writes a part's map by `part_ids`. A kind whose owner keeps
copies of its records, as Zones copy their Level, declares `metadata_follow_up:`
so the same action rewrites the copies in the same step. Zones, Faces, Window Units and Thermal
Bridge Edges use their owner's `update_metadata` action, as do Spaces, Volumes, Floor Segments and
Space Floors (`spaces.update_metadata`); the Model's own maps use `ph_composer.model.update_metadata`.
All follow the same rules ([CONTRACTS.md](CONTRACTS.md), "Records and extension data"). Core
calculations do not silently interpret arbitrary metadata. Absence in an older record is valid.

A contribution that adds an authored entity, including the future mechanical entities,
meets the same obligation before it is accepted:

- Give it a `user_data` map: a catalog kind gets one from the engine; a nested object is declared as a
  `Records::Part`; an entity-owned record keeps one through `Records::Metadata`.
- Read it in the entity's ordinary reads, with `extension_data` and `extension_status`.
- Write it through one guarded route: `ph_composer.records.update_metadata` for a catalog kind and its
  parts, or one owner `update_metadata` action that follows `Records::Metadata` for an entity-owned
  record. The kind's own update action edits values only.
- Follow the lifecycle policy for its edits, copies, splits and merges, and test it.
- Carry the map to the entity's own HBJSON object, or leave it out with an `export.metadata_omitted`
  finding, and state which in the coverage table.
- Add the entity's row to the [user data guide](../docs/USER_DATA.md).

Export inclusion is deliberate. A record's `user_data` passes through to the HBJSON object Honeybee
gives it, uninterpreted, where the owner opts in (`reader.entity_record(..., user_data: true)` or
`reader.records(kind, user_data: true)`). The [agent export guide](../docs/AGENT_GUIDE.md#export)
lists the current kinds. The translation writes it beside PH-Composer's
own reserved `ph_composer` key; a user key named `ph_composer`, or after any namespace an export
contributor declares in `user_data_keys:`, blocks the export; every string and
key still passes the local-path check, and the report counts the HBJSON objects that carry it. Elsewhere `user_data`
is left out with a finding. A record part's map (`Records::Part`) is left out with a finding unless the
contributor reads the parts itself (`reader.records(kind, parts: true)`) and passes each member through
`reader.entity_record(..., part:)`, carrying it only where the part has an HBJSON object of its own.
`part:` is the part's `{kind, id, part_ids}`; pass it on every part read, so a finding that leaves the
map out names the record and path a user writes it by. An export
contributor whose translation writes its own HBJSON `user_data` declares those keys at registration (`user_data_keys:`); under a declared namespace the
artifact guard refuses any key no contributor declared. Do not promise lossless round trips through
formats that cannot preserve it.

A feature whose extension lives on another feature's entities (a review on Zones' Faces) exports it
by claiming it, never by the entity owner naming it: its export contributor declares
`entity_projections:` and reads the declared fields with `reader.entity_projection`; its Python
section attaches to the HBJSON object (`Attachment(FACE, ...)`) and writes under the `user_data` keys
it declares ([CONTRACTS.md](CONTRACTS.md), "Records and extension data"). The development example
(`tools/examples/foundation/`, step 7 of its README) is the walkthrough.

Maintained extensions can register structured extension data with a namespace, schema version,
validator and migrations. Preserve payloads belonging to unavailable extensions during ordinary
edits and save/reopen. Preserved data is not necessarily understood or validated: even at the
installed version, an envelope is understood only when its payload passes the installed validator
and it declares the installed references. Otherwise it is invalid, kept as stored for unrelated
edits and refused for copy, migration and export until valid data replaces it. Report the
missing capability explicitly when it affects export correctness. An unsupported schema must
not be silently rewritten or dropped.

Apply these rules when copying records.

- Duplicating a distinct authored object creates a new identity and an independent copy of its
  `user_data`. References to shared definitions continue to name those definitions.
- When an operation duplicates a collection, declared references between objects included in the
  copy point to their new counterparts. References to definitions outside the copy remain shared.
- Arbitrary metadata values remain unchanged. Never infer that a string in `user_data` is an
  object reference.
- Structured extension data declares its references and copy rules. If an unavailable extension
  prevents safe duplication, report the limitation instead of silently changing or dropping data.
- Another placement of a shared component follows the owning feature's identity rules. It is not
  automatically a new authored definition.

Apply these rules to unavailable extensions and unsupported schemas.

- Preserve the unrecognized payload unchanged through save/reopen. Allow unrelated edits only
  when they can safely leave it untouched.
- Refuse operations that require interpreting or rewriting that payload, with a clear explanation
  of the missing capability. A copy requiring unavailable reference rules is refused without a
  partial copy.
- A failed migration preserves the original data and rolls back the affected operation.
- Block export when unknown data affects export correctness, following the existing export rules.
  Merely preserving data does not establish that it can be exported correctly.

The reference declaration API (`Records::Reference`, `Records::ReferenceTarget`,
`Records::Descriptor`, `Records::ReferencePlan`, below) and the explicit export mapping for
`user_data` (`user_data_keys:` on an export contributor) are implemented. A new storage use still
states how its operations depend on extension data so the confirmed refusal policy is enforced,
as the copied-Zone and split repairs do by refusing unsafe payloads before any write. Test the relevant round trips
and actual references. Arbitrary metadata is not a substitute for a typed core domain field.

### Entity-owned reference targets

A feature registers read-only entity identities through `feature.reference_target` rather than
exposing its entity store as catalog CRUD. The declaration is a `Records::ReferenceTarget` with
an `id`, `label`, `records:` provider and pure `validate:` callback. `home:` (`:version` by default,
or `:model` for Model-level targets such as settings) declares where the entity lives; `scoped:`
(`false` by default) selects the argument contract for `records:`, `locate:` and `locate_index:`.
Existing providers omitting `scoped:` (and any `home: :model` target) continue to receive a
`Sketchup::Model`; a `home: :version` provider passing `scoped: true` receives a `PhComposer::Scope`
matching the requested version or file scope instead of walking `model.entities` directly. The
provider returns detached `Records::ReferenceEntry` values with `kind`, an occurrence `key`, and the
stored `record`. The key identifies the storage occurrence, not the UUID. Repeated placements and
orphan records must be included when they could make a UUID ambiguous. The callback returns
validation findings.

A reference target also describes its kind: `schema_version:`, `values:` (the values JSON Schema),
`occurrence:` (the schema of the reference naming one occurrence) and `references:` (its outgoing
core references, as `Records::Reference` fields). These form a `Records::Descriptor`, the same
shape a catalog `RecordKind` publishes, so discovery, validation and the reference scan read one
description whoever stores the kind. The engine's incoming-reference scan reads core references
from every kind's descriptor: an entity record naming a catalog record blocks that record's
deletion exactly as a catalog record does. A proposal that rewrites those entity records before
the delete passes them to `propose_delete` as a `reference_plan`. Describing a kind grants the
engine no authority to create or delete what stores it.

An extension's `target_kind` may name a catalog kind or a registered reference target. The
built-in targets are `ph_composer.zones.zone` and `ph_composer.zones.faces.face`; a Face's
`attached_zone_id` is a declared core reference to `ph_composer.zones.faces.attached_zone`.
`Records::Engine#resolve_reference(kind, id)` returns exactly one validated, detached entry;
missing or ambiguous identities refuse without repairing storage. The owning feature continues
to control all writes through its normal public actions.

A target may also declare `locate:`, the owner's resolver from an occurrence reference to the live
entity: `->(scope_or_model, reference, mutable:, index:) { Records::LocatedEntity }`, raising the owner's
`target.*` refusals. A feature that requires the owner reaches it through
`request.locate(kind, reference)`, or keeps `request.locator(kind)` for a step to call at apply.
A target may also declare `locate_index:`, `->(scope_or_model) { index }`, the owner's read-phase index. A
caller that locates many references while planning, before anything is written, builds it once
with `request.locate_index(kind)` and passes it as `index:` to each `locate`, so the owner walks
its scoped storage once for the batch rather than once per reference. When `scoped: true`,
`records:`, `locate:` and `locate_index:` all receive the same `Scope` contract; otherwise they receive
`Sketchup::Model`. The index is opaque to the caller
and valid only until the next write: a step never keeps it for apply, where it locates on the
live Model. `index:` is nil when the caller has none or the owner declares no index. The owner stays the one authority on
what a valid target is, so a rule it adds reaches every caller. The permitted use is to read the
entity's geometry and glue to it. Writes to its records stay with the owner, through its actions.
Ruby cannot enforce that limit; it is a rule of this contract and is checked in review. The Face
target `ph_composer.zones.faces.face` and the Zone target `ph_composer.zones.zone` are locatable (a
located Zone's `transform` is its parent-to-world transform, so its contents map through
`transform * entity.transformation`); Window placement locates its host Face this way
(`features/windows/placement/host.rb`). Zones' frame-and-outline view command,
`ph_composer.zones.faces.locate`, is a different thing with the same verb; its sibling
`ph_composer.zones.faces.select` replaces the selection.

Identity-changing proposals use a typed `Records::ReferencePlan` of the exact occurrences they
will replace. This establishes the final identity set, including the untouched original or
retaining split piece, before copied payloads are accepted. A remap applies only to the declared
target kind and objects included in that copy. A list of newly allocated UUID strings alone is
not evidence that their reference targets exist.

A `records:` provider, or any walk that reads only records, calls `scope.record_free?(entity)` before it enters a
Group or component and passes by one that answers true: a drawing of 100,000 Edges is then read once, not on every
commit ([CONTRACTS.md](CONTRACTS.md#geometry-records-and-occurrence-references), "Groups that hold no record"). A walk
that reads geometry without a record, as Shading does below a marked Group, does not ask there; the export snapshot
asks only while no container above carries a record. Write records through
`Records::EntityStore`, never with `set_attribute`: SketchUp reports no dictionary write, and the store does. Its
`read` answers a Hash, or nil for an entity with no record, and refuses `record.unreadable` for anything else stored
there, JSON that is not an object (`null` included) among it.

A feature whose Group no other walk may enter, whatever it holds, builds its store with `skips_walks: true`, as
Underlays does. `record_free?` then answers true for it, with or without a session, and a walk that reads geometry
without a record, or descends by its own queue, asks `Records::EntityStore.skips_walk?(entity)` before it enters a
Group or component. A new walk asks one of the two; the underlay skip test, which runs every query, preflight,
Colour-by mode, Make Zone and export beside a Group whose contents refuse every read, fails a walk that forgets
([CONTRACTS.md](CONTRACTS.md#geometry-records-and-occurrence-references), "Groups every walk passes by").

A feature that erases or explodes one of its own Groups calls
`Records::EntityStore.check_subtree_removal!(entity, path, owned:)` first, naming its own stores: a record of
any other `Records::EntityStore` on that Group or below it, valid or not (a Zone record on a component
counts), refuses `target.foreign_records`, naming the dictionaries and up to 20 paths. Every entity store
registers itself when constructed, so the check names no feature. Incoming references to the caller's own
identities stay with `check_identity_removal!`.

Incoming references outside a copied collection remain unchanged. After explicit split repair
they name the piece retaining the old UUID. If a solver cut retains no original native Face,
removing its authored identity must not leave incoming references dangling: the operation refuses
and rolls back instead of choosing a replacement by geometry. Incoming checks cover catalog and
entity-owned records, including declared references in readable unavailable envelopes. An
unreadable envelope cannot establish safe identity removal and causes conservative refusal.
When this is learned during a native cut, the failed result retains the rollback-certainty code
and effect and includes the declared domain reason in its message and `detail.cause`.
Unexpected exceptions retain the generic message; their internal details are not exposed.

### Line groups

A line group is a SketchUp Group outside every Zone that holds loose drawn lines and carries one record linking it
to one record of its feature; an Edge directly in it may carry the feature's assignment record. Piping groups are
one, and Ducting groups another. Both features need the same mechanics and neither owns the other, so they sit in a
foundation package, `src/ph_composer/line_groups/` (`LineGroups`), loaded with the other foundation directories. It
calls the shell and session (`Pages`, `EditContext`, `ph_composer.context.open`), which is why it is not in `core/`, and it names
no feature (`tests/ruby/line_groups_test.rb`).

A feature describes its line group once as a `LineGroups::Spec`: the label its messages use ("Piping group") and the
noun for an assigned Edge ("pipe"), the two reference target ids, their `Records::EntityStore`s and
`Records::RecordKind`s, the group record's linked-record key, its codes for an Edge outside a group, a nested group,
a group a Zone holds and a hidden Edge, and a factory for the one-read child index the steps resolve with at apply
(piping passes `Zones::ChildLookup`); for the operations, the linked record's kind and label, the type an assigned
Edge names (its kind, field and label) and the query answering which Zone holds a Group path
(`ph_composer.zones.containment`). Each call takes the spec:

| Part | What it does |
| --- | --- |
| `GroupTarget` | Every group occurrence by root-to-Group path, through Groups and components, once per placement; `along!`, the strict `locate` and the nested and write refusals |
| `EdgeTarget` | Edge records directly in a group by root-to-Edge path; refuses an Edge outside one with the feature's code |
| `MakeStep`, `GroupWriteStep`, `EdgeWriteStep` | Wrap loose lines in a new, named group with its record where they are drawn, erasing first the Faces they alone close, leaving the edit path (SketchUp deletes a Group left empty at commit, so none starts empty); rewrite group records; write and clear Edge records, each one operation |
| `Make` | The rule `make` and the selection read share: the paths' Edges in one collection, then what wrapping them meets, as `{ code, message }` or nil (a non-Edge, an Edge of a Face that has an Edge outside the lines, lines outside the open context, inside a group of its kind, a Group another feature claims or a Zone, or behind a write refusal) |
| `GroupOperations` | `make` (loose lines by root-to-Edge path, up to the feature's gesture limit, named the first free "<label> N"), `link` and unlink, the retarget a linked record's delete runs and `names_by_link`, the groups that delete would move and those it refuses over, from one `Scan.walk`, the Zone containment read, and the occurrence rows with their placement findings and the `write_refusal` link meets |
| `EdgeOperations` | `clear`, checking every removed id against its referrers; `delete_type` with the rewrite of every Edge naming the type, a stale type refusing first; and the `resolve`, `update` and `propose` a feature's own assign builds on |
| `Scan.walk`, `Scan.edges` | Each readable occurrence's path, record, name, direct assigned Edges, transform and `shared`, the unreadable groups as rows, and among them each one whose record fails its schema as an `Invalid`; `edges` detaches each readable assignment with its group, world points in metres and vertex ids, an unreadable one a row, and asks the containment query which groups a Zone holds |
| `Selection` | The native selection under the active path as Edge references, with ignored entities counted and `make_refusal`, what `make` over it meets; the caller passes its gesture limit and Zones' containment |
| `SchedulePages` | A schedule a bounded page at a time; the feature supplies its query names, detail lists, count keys, name fields and its whole-schedule read |
| `Locate` | Select a run's Edges and frame them, opening the group through `ph_composer.context.open` |
| `ScheduleShapes` | The schemas a schedule's run rows share (the Edge paths, findings, compact counts), the unreadable row, Make's result, and the members query, the panel's whole `schedule.all` read (`install_all`) and `runs.locate` registrations, worded by the spec's Edge noun |
| `ColourModes` | One Colour-by entry per readable assigned Edge occurrence with its type, the Edge as entity and its world segment as derived geometry at the shared 5 px stroke, its legend figure the length times the count the feature gives; shared storage withheld while a repeated parent's context is open |
| `ExportScan` | The export's read of the snapshot: each assigned Edge directly in a group occurrence as `Scan.edges` gives it, with `in_zone` from the Zones section's paths, `shared` from the paths the snapshot reaches, claims captured per occurrence and an unreadable record refusing the export; and the preflight's unreadable, Locate and metadata rows |

The feature keeps its schemas and record shapes, its assign (the values an Edge takes are its own), its type
operations, its declarations, its reference targets' declared descriptors, its runs, findings, schedule rows and
export records, its Colour-by modes' values and colours, and any tool. Its declarations call the operations with its
spec (`features/piping/line_group.rb`, `features/ducting/line_group.rb`), as thermal bridges and piping call the chain
rule in `core/edge_runs.rb`.

The panel has the same layer, `html/line_groups/`, which names no feature either. A feature's screens describe it
once as a plain spec (its prefix, its group and Edge words, its type label, its selection section and the linked
record's key, label and section; `line_groups/shared.js`), and `line_groups/pill.js` builds the pill from it: the
one read of `schedule.all` and `groups.all`, the groups with their linked record chosen in place and Make <group>, and
the schedule with Locate, findings, totals and "Not in the schedule" (`line_groups/schedule.js`), given the feature's
columns, words and totals. The feature's assign bar inherits `line_groups/assign_bar.js`'s frame (the selection
count, the type, Assign with its reason, Clear and Make <group> with the selection read's `make_refusal` beside it)
and adds its own values (`features/piping/` and `features/ducting/`).

## Scripting as an entry point

[AGENT_INTERFACE.md](AGENT_INTERFACE.md) extends this interface to users' external agents,
including discovery, focused reads, visual context and reliable writes across host lifecycle changes.

Provide a small public interface for finding and reading entities, inspecting fields and
references, running validated operations, updating metadata, and requesting validation or export.
Reads return safe views or values. Writes use named operations with the same validation,
reference checks and transactions as the UI. Reading must not mutate or repair the model.

A script can become a reusable operation, then acquire a button or editor, then become a
maintained feature. Each stage uses the same business operation. A contributor should not need
to learn the UI framework to automate a model task.

## Verify a contribution

Use a synthetic example to exercise the entry point and public operations:

- [Foundation feature and editor](../tools/examples/foundation/README.md) demonstrates
  record kinds, metadata, a panel section and translation.
- [Library provider extension](../docs/LIBRARY_PROVIDER_EXAMPLE.md) demonstrates registration
  outside core composition and a guarded copy with read-back.
- [Colour-by walkthrough](../tools/examples/authoring/colour_by_walkthrough.rb) exercises registered
  overlay modes.
- [Exporter contract tests](../tests/python/test_exporters.py) check that a callback receives HBJSON
  and a copy of its options, and that whatever it raises becomes a failed output. The
  [METr exporter tests](../tests/python/test_metr_exporter.py) show a registered exporter with
  named stages, and that the WUFI-Passive one shares the stages that build the PHX project.

Verify persistence through Undo/Redo and save/reopen when the contribution writes records or
references. Use the owning native case for host behavior. See the
[versioning contract](CONTRACTS.md#registration) for changes to public declarations.

## Development review

Use the repository-local
[architecture review skill](../.agents/skills/ph-composer-architecture-review/SKILL.md)
when designing an affected boundary and as the rubric for the existing coherent-diff review.
Review findings cite the rule, source evidence and contributor consequence. Readability concerns
need a concrete explanation; metric scores do not replace judgment.
