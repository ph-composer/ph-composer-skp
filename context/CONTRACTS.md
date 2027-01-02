# Core contracts

These contracts govern registration, public operations and Model persistence. Code and tests
cite the owning section by name.

For contributor boundaries, see [Contributor architecture](EXTENSIBILITY.md). For the MCP
adapter, see [Agent interface](AGENT_INTERFACE.md). For the runtime and host behavior, see
[Technical architecture](TECH_STACK.md).

## Registration

One feature entrypoint, `install(registry)`, supplies versioned declarations. The composition
root (`extension.rb`) lists features explicitly; there is no dynamic loader.

| Declaration | Required shape |
| --- | --- |
| Feature | Stable namespaced id, contract version, declared feature dependencies, install entrypoint |
| Record kind | Kind id, schema version, validator, SI field descriptors, declared references, persistence adapter, `home` (`:model` or `:version`) |
| Query, action, view command, setup command, FileExport | Namespaced id, description, input and result schemas, examples, refusal codes (`refuses`), handler |
| Action additions | Side effects, confirmation policy (only `none` today), Undo name, `transitions:` (the transitions of its own feature it emits through `request.contribute_transition`) |
| Optional terms | `preconditions:` on actions and commands, sentences a caller reads; `side_effects:` on a view command that can trigger a protection boundary; `response:` on a query that answers the whole Model, naming its bounded alternative |
| Menu item | Label, menu, availability test supplied by the owning feature, handler; or a per-session entries provider. Right-click only unless `extensions_menu:` is `true` or `:setup` ([EXTENSIBILITY](EXTENSIBILITY.md#native-menu-items)). `in_setup:` and `summary:` also list it in the Setup view ([EXTENSIBILITY](EXTENSIBILITY.md#setup-entries)) |
| Snapshot section | Owner id, query-backed projection |
| Export contributor | Owner, section name and version, `contract` callback, optional `preflight` query, result fields, `report` callback, `user_data_keys`, `requires` (sections it reads), optional `projection`, `entity_projections` (claims on another feature's entity payloads) |
| Proposal participant | Namespaced id, description, params and result schemas, examples, refusal codes, the participants it calls, handler; called only through `request.participate` by a declaration that lists it |
| Participant edges | `participants:` on a query, action or participant names each participant its handler calls |
| Reference retargeter | Name, target kind and handler; the owner requires the target owner or owns the target itself |
| Transition contributor | Name, transition, refusal codes and handler; the owner requires the feature that emits the transition, and every step it adds answers `restore` |
| Structured extension | Namespace and version, payload validator, reference and copy declarations, migrations, export relevance |
| Code | A `noun.condition` code under a noun the feature owns, and its description (see "Outcomes and codes") |

The capability an operation needs follows from its kind: a query and a preview need `read`, a view
command `view`, a setup command `setup`, an action and an outcome lookup `model_write`, and a
FileExport or export task `export`. Library loading and provider setup require `setup`.

Prefix a declaration with its feature ID. Prefix a refusal code with a noun its feature owns. A feature id, declared name, wire kind or code is at most `Registry::ID_MAX_BYTES`
(1,024 bytes, ASCII) and a longer one is `registration.schema_invalid`, so a discover row, which never
cuts an identifier, fits one agent reply (the arithmetic is in context/AGENT_INTERFACE.md, "Discover
before acting"). Registrations are staged and validated together:
duplicate ids, missing dependencies, cycles, incompatible contract majors, invalid schemas and
invalid examples each produce a `registration.*` diagnostic naming the owner and, where one is
missing, the dependency. Any diagnostic refuses the whole batch and publishes nothing; the last
registration never silently wins. Repeated install adds no duplicate observers.

A record kind's store is admitted during validation. It must answer the five methods the engine
calls, `dictionary`, `ids`, `read`, `write` and `delete`, which are checked by presence; only the
`dictionary` getter is called, once, and its answer must be a String starting with `ph_composer.`
followed by a name; that admitted answer is the name publishing registers. A getter that raises is a diagnostic. The default `ph_composer.records.<kind
id>` is not required, so a kind may keep a legacy name.

**Record homes and scopes.** A `RecordKind` declares `home:` (`:model` by default, or `:version`) and
publishes it in its descriptor and `discover`. A `:model` kind is stored on the Model; a `:version`
kind is stored on the Building Group (`ph_composer.building_version`, which never claims its Group)
when the Model holds Building Versions, or on the Model when the file has none yet. A
`ReferenceTarget` declares `home:` (`:version` by default, or `:model` for Model-level targets such
as settings and Model metadata). A `:model` kind or target may not declare or write a reference to a
`:version` kind or target (`registration.schema_invalid` at registration, `reference.invalid` at
runtime). `Records::Engine` and `Scope` (`active`, named `version`, `file`, `outside`) resolve each
kind's holder, enforce read-only (`component` state) and missing-version refusals on `:version` writes,
and scan every version for incoming references when deleting a `:model` record while scanning one
version when deleting a `:version` record. Building Segments, Levels, Zone option settings, Attached
zones, Dwellings and installed mechanical equipment (`vnt_`, `hws_`, `hwh_`, `hwt_`, `hou_`, `hiu_`,
`ehr_`, `fan_`, `pmp_`) declare `home: :version`; heat pump equipment models (`hpo_`, `hpi_`) and
shared catalog definitions stay `:model`.

Publishing cannot leave a batch half published. It prepares everything that could fail first,
writing nothing live, and then commits by assigning into the registry's maps and appending
dictionary names and host subscriptions, none of which can refuse once validation has admitted
them. A failure while preparing is an `InternalError` with nothing published. `Registry.install`
called while another install is staging or publishing, from an `install` or a store getter, raises
`InternalError` and leaves the registry as it was.

A published declaration owns its values. Publishing replaces each value member (names, owners,
descriptions, schemas, examples, refusal lists, Undo names, side effects, snapshot params, export
result fields, `user_data_keys`, `requires`, library adapter schemas and callback schemas, and the
strings of Colour-by modes, menu items, codes, retargeters, participants and subscriptions) with a
deep-frozen copy and freezes the declaration; the owner index `owner_of` reads is built from frozen
copies too. Record kinds, descriptors, extensions and reference
targets keep frozen copies of their ids, labels, prefixes, fields, references and schemas from the
moment they are built. Behaviour (handlers, validators, stores, factories, projections, callbacks
and migrations) is kept by identity and never copied or frozen. A contributor who edits a builder it
kept after install changes nothing published. Reads that hand out schemas (`view_schema`,
`patch_schema`, `to_h`, `API.describe`) return editable detached copies. The registry's maps stay
live Hashes, so readers see an additive install on their next lookup.

The guarantee covers what the registry owns. An `install` that raises is a diagnostic and publishes
nothing, but side effects it caused outside the registry before raising are not undone.

During installation, `registry.record_descriptor(kind_id)` resolves a same-batch catalog kind or
entity target, then an already installed kind or target, returning its descriptor or nil. A feature
may copy a dependency's public occurrence schema into its declarations without reaching through
the dependency's implementation constants. This grants no storage access and does not replace the
declared dependency requirement or batch validation.

Contract versions use exact major compatibility. Until the first public release the public API
changes freely under major 1: every shape change, additive or not, bumps `API::MINOR` once and adds
one row to `API::CHANGES`, which the generated reference lists under "API changes"; `discover` and
the agent connection's `initialize` report the minor. The release gate freezes shapes; after it a
reshape is a major bump. Unknown fields in operation envelopes are rejected; record `user_data` remains intentionally extensible. Declarative schemas drive Ruby
validation, discovery and the generated `docs/API_REFERENCE.md`; there is no second hand-maintained
catalog. The shell renders declared menu placements and never branches on a feature's entities.

Translation sections are not declared through `install(registry)`. The Python translation package
lists them explicitly in `composition.py`; see "Translation sections and artifacts".

## Public interface

`PhComposer::API` is the one application interface. The panel, native menus, scripts and agents
are clients of it.

- `discover`: versions, open Model sessions, every operation's name, owner and description, and the
  common refusal sets (see "Outcomes and codes").
- `describe(name:)`: one operation's schemas, examples and refusal codes, as a detached copy.
  Schemas come only from here.
- `connect(session_id:, capabilities:)`: an explicit context for one Model session. Capabilities
  default to `read`, `view` and `model_write`; `setup` and `export` are granted explicitly.
- `query(context:, name:, params:)`: a bounded read returning values, never live SketchUp objects.
- `preview(context:, name:, params:, within: nil)`: builds and validates an action's proposal without
  writing, and returns its `proposal_digest`. With `within`, a byte budget, a larger completed preview
  answers compact: status, revision and `proposal_digest` kept, `value`, `affected` and `findings` left
  out and each one's size and SHA-256 (and count) in `detail.parts` (`shell/preview_parts.rb`).
- `preview_part(context:, name:, part:, params:, cursor:)`: one of those parts as canonical JSON text in
  fragments, the preview run again for each; the cursor binds the action, params, part, revision and
  proposal digest. Nothing is retained or held open between fragments.
- `view(context:, name:, params:)`: a view command that changes what the host shows. It writes no
  authored data and leaves no Undo entry of its own, so it takes no request; it may trigger the
  Model's own protection boundaries, which the command declares in `side_effects`.
- `setup(context:, name:, params:)`: a setup command that changes session or machine state, such
  as the libraries configured on this machine, and never the Model. No request, no Undo entry.
- `invoke(context:, name:, params:, request:)`: a validated synchronous mutation.
- `outcome(context:, request:)`: a retained mutation outcome, without rerunning it.
- `outcomes(context:, limit:, cursor:, keys:)`: this caller's own retained outcomes, newest first, one
  bounded page, each row a summary without value or params (`shell/outcome_history.rb`). `keys`, the
  caller's own names for its sequences, come back on their rows. Needs `model_write`, as `outcome` does.
- `export_file(context:, name:, params:)`: a registered synchronous FileExport, with an explicit
  `export` grant. It has no mutation sequence and opens no Model operation. Its owner performs the
  guarded file write. A FileExport or setup command that declares an `approval` needs a location
  only the user can choose. Through this interface the caller passes `location`, the id of a
  location the user approved (`ph_composer.locations.list`), or is refused with
  `access.user_required`; the panel and native menus ask the user instead.
- The export task methods (`export_preflight`, `start_export`, `export_status`, `cancel_export`,
  `latest_export`) are specified in AGENT_INTERFACE.md, "Implemented export task contract".

The context is a typed value: API major, Model session id, caller handle and capabilities.
Serialized input cannot grant capabilities. The session keeps its own frozen copy of the granted
capabilities, and the session id and caller handle are frozen when minted, so editing the Array
passed to `connect` or a returned value changes no grant or lookup. Nothing defaults to
`Sketchup.active_model` or the selection: a client that acts on the selection reads it through a
query first and then sends explicit references.

The external route is the agent listener (AGENT_INTERFACE.md, "User-controlled local access"): a
loopback MCP server whose tools each make one of these calls on the main thread, through a caller
handle `connect` issued with the token's capabilities. It adds no operation and no authority of its
own; dispatch enforces the grants as for any caller.

The `request` envelope holds exactly `sequence`, `expected_revision` and an optional
`proposal_digest` from a preview. Mutations also carry explicit targets and any feature-specific
expected values.

List queries filter by id and path, project `fields`, order by a stable key and page: default 100,
maximum 500, otherwise `query.limit_invalid`. A cursor answers only the same session, query, filter
and revision: an expired one is `query.cursor_expired`, one this query did not issue is
`params.invalid`. A value larger than a reply is read exactly in fragments (`shell/fragments.rb`): its
canonical JSON text cut into whole UTF-8 characters, each fragment with its byte offset and the whole
text's size and SHA-256, behind the same cursor binding, so a changed value refuses instead of joining two
versions. Every detail read names its value by a path into one public view (`Fragments.detail`), never an
arbitrary dictionary. Discovery and descriptions are detached copies. A query or preview that fails
unexpectedly answers `failed`, code `operation.failed`, effect `none`.

An unexpected failure is any `StandardError`, `ScriptError` (an unimplemented method, a failed `require`) or
`SystemStackError` a handler or step raises (`CONTRIBUTED_ERRORS`, `core/errors.rb`). Any other exception, such as
`Interrupt`, reaches the caller once the operation is aborted and the request has its outcome.

Dispatch presents nothing: it returns the outcome, and the calling client shows the message.
Internal diagnostic details go to the log; an unexpected exception's message is never returned.
An unexpected failure's outcome carries `detail.incident`, a short reference (`PHC-` and six hex
digits) naming its log record, and `detail.error_class`, the error's class name. It identifies
evidence and grants nothing. A declared refusal's own
code and structured detail are never replaced by it.

## Diagnostic log

`core/diagnostics.rb` writes one JSON line per event to the extension's log folder: 512 KiB plus
one archive, events older than seven days pruned from both at load by their timestamps. Every line carries `timestamp`,
`schema` (1, raised when a field's meaning changes), `event`, `extension_version` and `build`
(`core/build_identity.rb`: the package digest from the RBZ's `build.json`, `development` in a
source checkout, `unavailable` when the record cannot be trusted, which includes a record without its
list of shipped Ruby files). The load record
`extension_loaded` adds the runtime `manifest` digest; `extension_load_failed` records a load or
composition failure before SketchUp reports it, and composition does not continue.
`extension_leftover_files_skipped` (a warning, no other field) records that the foundation walk skipped
Ruby files the build record does not list; their names appear only in Help & Diagnostics. When the logger
itself fails to load, `PhComposer.bootstrap_record` writes that line with the error class alone.

| Field | Accepts |
| --- | --- |
| `event`, `operation`, `stage`, `code`, `effect`, `status` | A declared name (`a-z`, digits, `_`, dotted, at most 96 characters), never request text or a record label |
| `severity` | `info`, `warning`, `error` |
| `error_class` | An exception class name; never its message |
| `frames` | At most 20 `{file, line, method}`; the file is one the extension ships, named from the folder holding the loader (`ph_composer/shell/panel.rb`, `html/panel.js`, `ph_composer_translation/entry.py`); another plugin's file or a traversal is never a frame; every dotted part of the method is a whole word in that file or a runtime marker such as `<anonymous>`, else the method is `?`; a frame in a file it does not own is left out |
| `incident`, `session`, `request`, `run_id`, `build`, `manifest` | Each in the exact form the extension generates: `PHC-` and six hex digits, a session UUID, `<session>:<label>:<n>` with the panel view's code label, `export_` and 24 hex digits, 12 hex digits (or `development`, `unavailable`) |
| `sketchup_version`, `extension_version` | A version string of at most 32 `[A-Za-z0-9_.+-]` |
| `duration_ms` | A finite number |

An unknown key or an unaccepted value raises in strict mode (the offline suite) and is dropped or
replaced by `[INVALID]` otherwise; a dropped key is echoed only when it looks like a field name. No
field takes free text, so every line fits in 8 KiB; a line that somehow would not loses its frames,
then every field but its identity. Values from a page or the runtime pass `Diagnostics.accepted`,
which keeps only accepted values; names a client supplies are kept only when declared (an agent's
tool and operation; a panel section as the registered feature that owns it; a page error class only
as one of the language's own error types, else `Error` or `NotAnError`). Panel messages log
under the session and request they served (`Diagnostics.with_context`); an export carries that
context and its `run_id` into every later timer and runtime callback. The panel reports a section
that failed to render, an uncaught error, a rejected promise and a load its Content-Security-Policy
blocked (class `SecurityPolicyViolation`, no frames) as `panel.diagnostic`, at most 20
per page load, with frames read only from stack lines after the error's own message. A runtime
failure is described by the translation package from the exception's class and traceback
(`entry.failure_report`), never its message, and keeps its stage, code, class and package frames in
`export_runtime_failed`; the outcome keeps a declared runtime
code and a fixed message. A write failure is kept as the log's health (`Diagnostics.health`) and
every line also enters a 256 KiB in-memory tail (`Diagnostics.tail`); neither is logged through the
logger. `Diagnostics.tail_window` is the tail with the number of its first line: lines remembered in a
process are numbered from 0 and never renumbered, so a reader resuming after a line can tell when the lines
after it were evicted or cleared. Developer tools read the same file or this projection, through
`Diagnostics.sanitized`, and never the logger's instance variables.

## Outcomes and codes

Every query, preview and operation answers with one envelope:

```json
{ "status": "completed", "code": "ok", "message": "...", "effect": "committed", "revision": 7,
  "value": {}, "affected": [{ "kind": "...", "id": "...", "change": "updated" }],
  "findings": [], "detail": null, "proposal_digest": null }
```

Fields are nested and named; a handler's value never merges into the envelope.

| `status` | Meaning | Allowed `effect` |
| --- | --- | --- |
| `completed` | The operation ran; a no-change edit completes with no Undo entry. Code `ok` | `committed`, `none` |
| `refused` | Rejected before any transaction: validation, stale state, wrong session, missing capability | `none` |
| `failed` | An unexpected error. `none` when it came before any operation opened | `rolled_back` (verified), `unknown`, `none` |
| `busy` | Host state prevents safe execution now; inspect state before retrying | `none` |
| `pending` | A retry of a request that is still running | `none` |
| `cancelled` | The user or caller cancelled before anything was written | `none` |

A refused mutation's message ends with "Nothing was written." exactly once. Queries and action
previews omit that sentence even when they share a handler with a mutation. A verified
rollback says that no changes were retained. `effect: unknown` means the unchanged-data check after an
abort failed or could not run, or an exception such as `Interrupt` ended the request before it, so the message
cannot confirm that nothing changed.

Codes are stable `noun.condition` strings, one per outcome:

| Area | Codes |
| --- | --- |
| Envelope | `request.malformed`, `request.unknown_operation`, `request.api_version`, `request.capability_denied`, `request.response_too_large` (an agent tool result over the reply budget, refused rather than cut) |
| Access | `access.user_required` (the operation needs a location only the user can choose), `access.revoked` (the caller's access was revoked; nothing ran), `request.cancelled` (the user dismissed that dialog) |
| Approved locations | `location.unknown`, `location.revoked`, `location.used` (a single-use location already added its library), `location.kind_mismatch`, `location.unavailable` (no longer there as approved), `location.setup_unreadable`, `location.setup_unavailable` |
| Retry | `request.pending`, `request.sequence_conflict`, `request.outcome_unavailable`, `request.not_received` (the panel's Check status named a request the host never received; nothing ran) |
| Session | `session.unknown` (closed, reopened or never issued), `session.busy`, `session.closed`, `session.changed` (a native menu built for another Model), `session.inactive` (the panel's Model is no longer shown, or a view command asked to move the edit path of a Model SketchUp is not showing) |
| Preconditions | `revision.stale`, `proposal.changed`, `record.unreadable` |
| Proposal contributions | `proposal.foreign_write` (a participant or library callback staged a write to a kind its owner does not own, or into another change set), `proposal.contribution_replaced` (it removed or changed what an earlier contributor proposed) |
| Targets | `target.not_found`, `target.changed`, `target.ambiguous`, `target.locked`, `target.wrong_kind`, `target.wrong_hierarchy`, `target.wrong_zone`, `target.same_zone`, `target.shared_definition`, `target.edit_path_changed`, `target.foreign_records` (erasing or exploding the target would take another owner's records with it) |
| Validation | `params.invalid`, `validation.failed`, `reference.invalid`, `reference.in_use`, `geometry.invalid`, `geometry.failed`, `geometry.split_failed` |
| Extension data | `extension.unavailable`, `extension.schema_unsupported`, `extension.migration_required`, `extension.migration_failed`, `extension.invalid`, `copy.rule_missing` |
| Query | `query.limit_invalid`, `query.cursor_expired` |
| Operation | `operation.failed`, `operation.rollback_unverified`, `operation.participant_missing`, `operation.proposal_required`, `operation.query_missing`, `operation.dependency_missing`, `operation.query_cycle`, `operation.locate_missing`, `operation.participant_cycle` |
| Identity and scope | `identity.conflict`, `identity.choice_required`, `identity.choice_conflicts`, `scope.incomplete`, `selection.invalid` |
| Registration | `registration.duplicate_id`, `registration.missing_dependency`, `registration.cycle`, `registration.contract_major`, `registration.schema_invalid` |
| Translation | `payload.contract`, `section.missing_dependency`, `section.cycle`, `section.duplicate`, `section.version_unsupported`, `object.unavailable`, `dependency.unavailable` |
| Export | `export.blocked`, `export.busy`, `export.cancelled`, `export.failed`, `export.refused`, `export.model_changed`, `export.destination_changed`, `export.replace_required`, `export.privacy_undeclared`, `export.relevance_unknown`, `export.metadata_omitted` (a finding), `export.user_data_passed` (a finding: how many HBJSON objects of each type carry a user's user_data), `export.revoked` (the access that started the task was revoked before it wrote anything), `task.expired`, `task.foreign` (another caller started that task), `task.running` (a part read of a task that has not ended), `artifact.none` (a file part of a task that wrote no file), `artifact.changed` (a file part whose file no longer hashes to its receipt) |
| Library | `library.adapter_invalid`, `library.assignment_unavailable`, `library.callback_invalid`, `library.catalog_budget`, `library.catalog_stale`, `library.catalog_too_large`, `library.catalog_too_many_rows`, `library.comparison_changed`, `library.connection_changed`, `library.connection_required`, `library.credential_store_failed`, `library.credential_store_unavailable`, `library.dependency_missing`, `library.destination_changed`, `library.destination_invalid`, `library.export_write_failed`, `library.file_malformed`, `library.file_too_large`, `library.file_unreadable`, `library.format_invalid`, `library.identity_conflict`, `library.kind_unavailable`, `library.lifecycle_unavailable`, `library.load_timeout`, `library.local_choice_required`, `library.model_changed`, `library.provider_ambiguous`, `library.provider_failed`, `library.provider_invalid`, `library.provider_unavailable`, `library.reauthorization_required`, `library.reload_required`, `library.review_required`, `library.row_semantic_invalid`, `library.row_unavailable`, `library.schema_unsupported`, `library.selection_changed`, `library.setup_invalid`, `library.setup_too_large`, `library.setup_unavailable`, `library.setup_unreadable`, `library.source_revision_invalid`, `library.update_destination_invalid`, `library.update_destination_required`, `library.use_expired`. Catalog notes are listed in "Library providers and catalogs" |
| Runtime | `runtime.asset_refused`, `runtime.boot_timeout`, `runtime.boot_failed`, `runtime.translation_failed`, `runtime.stopped`, `runtime.closed`, `runtime.unresponsive` (a ready runtime sent nothing within the export task's silence deadline), `runtime.conformance_failed` (the canonical HBJSON did not reconcile with the result) |

Shared nouns (`request`, `session`, `revision`, `proposal`, `target`, `params`, `validation`,
`reference`, `geometry`, `query`, `operation`, `selection`, `scope`, `identity`) mean the same
thing wherever they appear; a feature uses them for those conditions. A condition only one feature
can have takes that feature's noun (for example `zone.*`, `face.*`, `adjacency.*`, `gesture.*`,
`window.*`). This table lists foundation codes, the codes of the `ph_composer.library`
foundation feature, and shared-noun codes a feature raises. A feature declares each code under its
own nouns with `feature.code(code, description:)`; registration refuses a malformed code, a repeat,
a noun another feature owns and a noun this table uses (`Declarations::FOUNDATION_CODE_NOUNS`), and `docs/API_REFERENCE.md` lists them by feature under "Feature
codes". One condition has one code from every read, refusal and preflight that reports it. Add a
foundation code here before a caller relies on it; `tests/ruby/outcome_codes_test.rb` fails when feature,
library or translation source names a code that is neither listed here nor declared.

Every operation declares `refuses:`, the codes its handler and the dependencies it calls can
answer with an outcome that is not `completed`: reads, locators, participants and retargeters
included, since their codes reach the caller unchanged. Codes a caller sees as findings on a
completed outcome are not refusals, and neither is a domain cause a step raises while the operation
applies: that answers `operation.failed` or `operation.rollback_unverified`, with the cause in
`detail.cause`. Codes dispatch answers for every operation of a kind are not
repeated: `Refusals::COMMON` (`shell/refusals.rb`) holds one set per kind (`query`, `action`,
`view_command`, `setup_command`, `file_export`) and an `approval` set that an operation declaring an
approval also answers. `refuses: []` says the operation answers nothing beyond its common sets.
Registration refuses an entry that is neither listed here nor declared by the operation's feature or
one it requires, a repeat, a common code, and a code only dispatch gives (`request.unknown_operation`
and the `approval` set). Refusal metadata always has `code`, `owner` and `description`;
foundation descriptions are null. `discover.refusal_documentation` links to this section instead
of duplicating foundation descriptions in code. `Declarations::FOUNDATION_CODES` is the checked
mirror of this table, and
`tests/ruby/outcome_codes_test.rb` keeps the two equal. `discover` publishes the common sets once as
`common_refusals`; `describe` returns an operation's own codes as `refuses` with that uniform metadata,
and the sets it answers as `common_refusal_sets`. A refusal
outside an operation's declared and common codes is a defect: dispatch reports every refusal to
`Refusals.audit`, which production leaves unset and the offline suite fails on.
Library kind local callbacks declare validated `refuses:` lists under their own owner's vocabulary.
The effective list for `ph_composer.library.copy` includes installed kinds' local read, create,
replace and assignment callbacks; `ph_composer.library.in_file` includes local read only. Discovery,
the generated reference and the offline audit share this projection, excluding duplicate and
caller-common codes. The foundation coordinates the calls without naming a receiving feature.

## Revisions, transactions and host execution

Each open Model session has a random session id and one integer revision, 1 at creation and
compared for equality only. It advances on a committed mutation, an external commit, native Undo
and Redo, and an edit-path change. Display preferences do not advance it. A whole-Model revision is
deliberately conservative: an unrelated edit may invalidate a proposal. Commit-time reference,
edit-path and value checks still run when the revision matches.

SketchUp reports an outside script's operation on a Model it is not showing, and that Model's edit-path
changes, to the shown Model's observers and never to the Model changed (`context/SKETCHUP_HOST_BEHAVIOR.md`).
A commit callback that arrives while a session is inside its own operation is that session's; no
PH-Composer operation owns any other. With one Model open, an unowned commit is that Model's. With more than
one open, it advances every open session's revision: an agent then meets a spurious `revision.stale`, never
a write on a stale read. A session whose own change's commit callback is still to come takes the first
unowned commit as that callback instead, so a late callback leaves no count behind to swallow a later
change. Only the session of the Model SketchUp names hears the commit as a host event, with its export
generation, deferred work and panel refresh; the others get the revision alone. So an edit of the shown
Model does not abort another Model's export, and an outside change to a Model during its own export is not
detected by the export. Zone names, container watching and a Colour-by drawing on the others catch up when
SketchUp next shows them (`model_activated`). Undo and Redo callbacks outside an
own operation stay with the named Model: native Undo and Redo act on the shown Model only, and their
subscribers rebaseline state that a Model which did not revert must keep.

Dispatch runs only on the host-safe execution boundary and serializes mutations. A modal tool,
Model transition or unsettled session refuses at once as `busy`; there is no durable queue of
edits, and a scheduled callback revalidates when it runs. A native gesture a commit would cancel, measured
for Move (click-move and held drag) and Scale (click-move) partway through, refuses changes alone as `busy` (`ModelSession#gesture_reason`); reads still run.
Rotate reports no state while partway, so the Rotate tool selected at all refuses changes the same way.

Validate the whole change set before opening the transaction. One operation owns one native Undo
step. Feature helpers join the caller's operation; they never open nested independent operations
or publish intermediate snapshots. On failure, abort, restore observer suppression and verify the
declared scope against its pre-image (see "Compound proposals"). No-change edits add no Undo entry.
A preview is read-only and bound to its inputs and revision; applying it repeats validation and
the same confirmation for every caller. No transaction stays open while waiting for a dialog, a
person or an agent.

## Retries

UI correlation ids are separate from mutation identity. Each client gets a caller handle per
session; its mutations carry strictly increasing integer sequence numbers, with gaps allowed. Two
clients have separate handles.

| Item | Value |
| --- | --- |
| Caller handle | Opaque random string issued per session; invalid after the session ends or a restart |
| Sequence | A sequence at or below the caller's highest accepted one is a retry, never new work |
| Retained outcomes | Up to 256 per session across all handles, oldest evicted first, each for at most 15 minutes |
| Payload binding | Canonical JSON of operation name, params, expected revision and preview digest |
| Acceptance | Refusals before acceptance (malformed envelope, unknown session or caller, revoked caller, unknown operation, missing capability, busy) consume no sequence and are not retained. Everything after acceptance, including `params.invalid` and `revision.stale`, is retained |

The same sequence and payload returns the retained outcome without another transaction; the same
sequence with a different payload is `request.sequence_conflict`, whether the first is running or
complete. A retry of a running request with the same payload answers `pending`. Every accepted request ends
with a retained outcome, whatever its handler or step raised. An expired outcome
is `request.outcome_unavailable` and never becomes new work. The store returns detached copies, so a
caller editing a returned outcome cannot change a later lookup. `outcome()` needs `model_write`.
There is no exactly-once claim across a process failure: a lost handle requires fresh discovery
and state inspection. The panel reconciles a lost reply through this same lookup under its original
sequence and never resends the action (TECH_STACK, "Panel protocol").

## Records and extension data

The record engine owns identity and validated persistence. Kind adapters declare reference fields
and target kinds and return proposed edits; they never write raw dictionaries. `user_data` is
JSON-compatible and string-keyed, values are finite, and the API boundary deep-copies. An absent
legacy mapping reads as empty without repairing the stored record.

| Operation | Identity and references | Metadata and extension payload |
| --- | --- | --- |
| Ordinary edit | Preserve identity; validate changed references | Preserve unrelated payload exactly |
| Delete | `after: nil`, reported as `deleted`; every incoming reference is checked first | Removed with the record |
| Duplicate object | New id; shared definitions stay shared | Independent metadata copy, no inferred references |
| Duplicate collection | Allocate all new ids first; remap declared internal references | Apply registered copy rules; an unknown required rule refuses the whole copy |
| Save and reopen | Preserve durable ids and path-qualified reference meaning | Retain unavailable or newer payloads without normalization |
| Read | No repair, allocation or mutation | Report understood, invalid, outdated, unsupported or unavailable separately |
| Migrate | Explicit version path; validate the result before writing | One atomic operation; failure keeps the original |
| Export | Only declared supported fields and references | Claimed payload fields only; `user_data` passes through only where its owner opts in; unknown correctness-relevant payload blocks |

A new id is a kind prefix and twelve characters. A handler's engine derives each id it stages from
the session, the revision, the declaration and a digest of the params, in staging order, skipping any
id already stored or staged (`HandlerRequest.proposal_ids`), so a preview and its invoke at one
revision stage the same ids and the next write's revision derives others. An engine built outside a
handler request, for a read or a repair check, mints random ids.

`propose_duplicate` may receive a block that transforms a detached copy of the authored values
after identity and extension-reference remapping. The returned object replaces authored values
only; reserved identity and metadata keys refuse. The engine validates the transformed schema and
references before the proposal can write. This supports regenerated nested value identities without
letting a feature replace the engine-owned record identity or metadata. Callback exceptions poison the whole proposal, including when the handler rescues them.

`extension_data` is keyed by namespace. Each value carries `schema_version`, `payload`,
`references` (JSON path, target kind, cardinality) and `export_relevance` (`required`,
`local_only` or `unknown`; absent means unknown). A current-version envelope whose payload fails
the installed validator, or whose references differ from the installed declaration, is
`invalid`: kept on unrelated edits, replaceable by valid data, and refused for copy, migration and
export as `extension.invalid`. A payload without a usable declaration blocks operations that could
invalidate its references and blocks export when its relevance is unknown. Never guess from a
payload's text. Native SketchUp copy semantics are feature-owned.

**User data shape and replacement.** Every authored object has one optional `user_data` map: the
Model, every definition, geometry record, assignment and managed option, and every declared record
part. The [user data guide](../docs/USER_DATA.md) is the one coverage table: each object's address,
read, write route, copy behavior, HBJSON mapping and library boundary. A write replaces the whole map:
an update without `user_data` leaves it, `{}` clears it and a map replaces it; nothing merges maps.
Params that are not plain JSON (a non-finite number, a key that is not a string, a Ruby object) never
reach a handler over the public API: the dispatcher refuses them as `request.malformed` before
acceptance, so the sequence stays free. A map that is JSON but not an object fails the operation's
schema as `params.invalid`. The engine's own `params.invalid` for a map that is not plain JSON
(`Records::Metadata.checked_user_data`) answers only a Ruby caller staging through the engine directly.
Creators of Zones, Faces, Spaces and Edge assignments take no `user_data`; the owner's metadata action
follows the create.

**Lifecycle policy.** One policy holds for every object and part. An edit that rebuilds an object
keeps each surviving part's map at every depth. Duplicate makes independent deep copies under the
owner's new ids and never reads a string in a map as a reference. A split copies the source's map into
every piece. A merge, or a delete that names a replacement, keeps the survivor's map, never combines
maps, and returns `removed_user_data`, each removed object or part whose map was not empty with its
top-level keys, `removed_user_data_total` and `removed_user_data_truncated`; Undo restores the removed
map. `Records::Metadata.discard_report` builds every such report, so it fits one agent reply: it lists
at most 50 entries, each with its address and `user_data_key_total`, then fills in their first 50 keys
in order while the rows stay within `REPORT_BYTES` (8 KiB); the flag is true when an entry or a key was
left out. Every catalog delete (Materials,
Assemblies, Frames, Glazings, Psi-Install Types, Window Types, Thermal Bridge Types and Attached zones)
returns the two fields whether or not it names a replacement, empty when nothing was annotated:
`Engine#propose_delete` answers them through `Records::Metadata.removed_user_data`, the record first,
then each part by `id` and `part_ids`. A new part starts without one. A restore
or conversion that cannot recover a map starts it empty. Zone restore lists `user_data` as
unrecoverable in its offer, and Edge repair reports the keys it discards; a Window Unit restored from
orphaned panes, or converted from a plain component, has no record to copy and starts empty without a
notice of its own, which the user data guide states. Deleting an object removes its map, and Undo
restores it.

**Catalog record metadata.** `ph_composer.records.update_metadata` is the one write route for the
`user_data` and extension payloads of an existing catalog record of any kind `records.list` reads
(`Engine#propose_metadata_update`); a kind's own update action edits values only, and create actions
still take `user_data`. Its batch, `expected_metadata`, refusal, one-step Undo and no-op rules are the
entity owners' below, and each target is `{kind, id}`: an unknown kind refuses `params.invalid`, a
missing record `target.not_found`. An internal kind that declares `owner_writes_metadata` (Zone
option settings) refuses `target.wrong_kind`. A kind whose owner keeps copies of its records declares
`metadata_follow_up`, a callable taking the request and the proposal: once every entry is staged, the
action calls each distinct follow-up of the kinds the batch changed, once, under the kind's owner, and
the follow-up adds the owner's dependent steps or refuses the batch. Levels declare one, which
rewrites the choice evidence of every adopted Zone and member stamp in the same Undo step (a locked
one refuses `target.locked`); a Zone awaiting adoption is left as it is. A Building Segment's evidence
carries its values only, so a write of its maps or settings changes the Segment alone and declares
no follow-up. Removing or merging
options keeps the survivor's map and reports each removed option whose map was not empty with its
top-level keys, as merging parts does. Clearing the map of a record stored without one writes nothing.

**Record parts.** A `RecordKind` may declare `parts:`, each a `Records::Part` with a label and a path
of array fields (`layers[]`, `layers[].segments[]`) whose members are objects with a required string
`id`, unique in their parent, and an optional object `user_data`; every shorter path is itself a part,
and registration refuses any other shape. The kind refuses repeated part ids within a parent and validates part maps as it
does the record's, and `describe` lists the parts. A target's `part_ids` names one part by the id path from the record down; an id path no part
matches refuses `target.not_found`. A part takes `user_data` only: its `expected_metadata` reads
`extension_data` as `{}` and `extension_payloads` refuses `params.invalid`. Entries for one record and
its parts in one batch stage as one write. Owners keep a surviving part's map through every edit, copy
it with the part, and start a new part without one. `Engine#propose_update` enforces it for any value
edit that rebuilds parts, such as `windows.types.update` with the whole `elements` array: a part that keeps
its id path keeps its stored map whether or not the values send it, a new part has none, and a sent map
that differs from the stored one refuses `params.invalid` naming this action. Only a gesture that derives
each part's map from the stored record itself (a Window grid split) passes `derived_part_maps: true`. Splitting a part copies its map into every piece;
merging parts keeps the survivor's map only, never combines maps, and reports each removed part whose map
was not empty with its top-level keys (`Records::Metadata.discarded_keys`). Assembly Layers and
Layer-Segments and Window Elements (`elements[]`) are parts. Export leaves a part's map out unless the
owner carries it to an HBJSON object of the part's own; the `export.metadata_omitted` finding names the
part in `object_id` and carries `reference`, the `{kind, id, part_ids}` this action takes
(`RecordReader#records`, or `entity_record(..., part:)` for an owner that reads its parts itself).

**Entity-owned records.** Zones, Faces, Window Units and Thermal Bridge Edge assignments store their
records on SketchUp entities, and the same rules hold for them (`Records::Metadata`, shared with the
engine). Their reads (`ph_composer.zones.list` and `.all`, `ph_composer.zones.faces.list` and
`.all`, `ph_composer.windows.units.list`, and the Edge rows of
`ph_composer.thermal_bridges.edges.selection`, `.selection_all`, `.at` and `.candidates`) report
`extension_status` beside `extension_data`, in the words a catalog read uses; a Face or Edge with no
record reports `{}`. A Unit or Edge read with `metadata` `"summary"` gives the maps' sizes in their place
(`RecordQueries.summarize`), and `windows.units.detail` and `thermal_bridges.edges.detail` read one part
of one row in fragments, so a map larger than a reply never blocks an inventory read. Each owner has one metadata action: `ph_composer.zones.update_metadata`,
`ph_composer.zones.faces.update_metadata`, `ph_composer.windows.units.update_metadata` and
`ph_composer.thermal_bridges.edges.update_metadata`. It takes a batch of occurrences, each with the
whole `user_data` map to write, payloads for installed extensions, or both, and `expected_metadata`,
the two maps as last read; any difference refuses `target.changed`. Identical entries collapse; two
entries for one occurrence that differ, or an entry naming nothing to write, refuse
`params.invalid`. Each target resolves through its owner's writable resolver and refuses with the
owner's `target.*` code; a payload follows the engine's rules (`extension.unavailable`,
`.migration_required`, `.schema_unsupported`, a failed validator as `validation.failed`) and every
record it names must resolve (`reference.invalid`) in the proposal as it stands, so a record staged earlier in
the same proposal counts; the owner then validates the whole record. Every
target is checked before any step is built, the batch writes in one step and one Undo entry, and a
batch that writes what is stored adds no step; clearing a map the record never stored is such a batch
(`Records::Metadata.updated` leaves it absent). The Window action runs the copied-identity repair
first, as every Windows action does. A Face must already have a record, and an Edge an assignment.
An Edge is named by its occurrence path, since a split or copy leaves one `tbe_` id on several
Edges; the others keep their maps. An invalid assignment takes no metadata until it is cleared or
reassigned: with a valid `tbe_` id it refuses `validation.failed`, and without one its reference's
`entity_id` is null, which the action's params refuse. Its batch takes at most 250 entries, the bound
of every Edge write.

**Model root and Space Floor.** Neither has a record of its own. The Model's maps live in the
`ph_composer.model` settings dictionary (below), read by `ph_composer.model.detail` (with `metadata`
`"summary"`, only their sizes) and `ph_composer.model.fragment` (one part by `path`, in fragments), and
written by `ph_composer.model.update_metadata`, one target with no reference under the same pre-image,
payload, Undo and no-op rules, which answers `extension_status` only. The foundation registers the
Model's maps as the reference target `ph_composer.model.metadata`, one occurrence with id `Model`, so
`Engine#incoming_references` scans its envelopes as it scans a record's, and a record a Model payload
names, installed or unavailable, refuses deletion as `reference.in_use`. As with an unreadable record, an
unreadable Model map (`record.unreadable`) or a Model envelope whose references cannot be established
(`copy.rule_missing`) refuses every identity removal until it is repaired. A Space Floor's `user_data` is its Volume's optional `floor_user_data`: reads
never report it as a Volume value but as the Volume row's `floor` (`reference` `{floor_id, entity_path}`
and `user_data`), and `ph_composer.spaces.update_metadata` writes it by that reference under the
Volume's write refusals. A Floor takes `user_data` only, as a part does; entries for a Volume and its
Floor stage as one write. Copies and Make independent keep it with the Volume. Export carries the Model's
map to the HBJSON Model's `user_data` (the foundation's `ph_composer.model.export.model` section) and the
Floor's to its honeybee-ph `SpaceFloor` (translation sections, below).

**Exporting a payload on another feature's entity.** The feature that owns an extension claims it on
an entity kind in its export contributor: `entity_projections: [{"namespace", "target_kind",
"source_section", "fields"}]`. Registration refuses a namespace the feature does not declare, a
target kind it neither owns nor requires, a source section missing from its `requires:`, an empty
field list, a key that is not a string, and a second claim on the same namespace and kind; export
sections that require each other refuse as `registration.cycle`. The entity owner's reads pass the
target kind (`entity_record(..., target_kind:)`), so a claimed envelope is validated rather than left
out: understood, its declared fields are kept; invalid, outdated, unsupported or unavailable, it blocks
with its code as an unclaimed envelope would. Only the claim's source section captures rows, once per
occurrence (`entity_record(..., path:)`, or `capture_entity` where the owner's shared reads run
elsewhere); a capture from any other section is an internal error. The claimant reads
`reader.entity_projection(namespace, target_kind)`, `{"id", "path", "payload"}` rows, and Collection
runs every section after the sections it requires. A claimed row the claimant has not read when
collection ends blocks with `export.blocked`: installing an extension does not export it. Zones
(Zone, Face) and Windows (Unit, captured in the Apertures section) are the owners today; the
development example's `example.foundation.export.face_reviews` is the worked case.

A claim's target kind may also be a catalog record kind, which is how a Building Segment setting exports
(context/EXTENSIBILITY.md, "Building Segment settings"). The Zones section reads every valid Building
Segment through `entity_record(..., target_kind:)`, and its preflight the same way, so a claimed envelope
is validated rather than left out; it captures the claimed fields only of the Segments an exported Zone
names (`capture_record`), once each in id order, and a catalog record has no occurrence, so each row's
`path` is null. A settings namespace with `export_relevance: "required"` and no claim still blocks every
export with a Segment that carries it.

## Model settings

`PhComposer::ModelSettings` provides one feature-owned dictionary, schema, effective defaults and a
proposal step for settings stored on the Model. Reads do not persist defaults. A proposal guards
the complete authored preimage, including absence, and writes the validated merged values in the
same Model operation as its other changes. Undo restores the original dictionary state. Validation
receives effective values; the authored baseline remains distinct from inherited defaults.
`read_snapshot` reads the same dictionary from a detached export snapshot under the same non-text,
JSON and validation rules as `read`.

A feature declares its settings fields and validation, labels, affected references and step name.
Reference targets and retarget operations remain with the feature. Zones retains its existing
`ph_composer.zones_settings` dictionary and public settings declarations; Windows uses its own
dictionary and target, so introducing the primitive does not migrate saved Zone settings. The
Windows dictionary is `ph_composer.windows_settings`, holding `default_psi_install_id` (a core
reference to `ph_composer.windows.psi_install_type`, or null), `default_psi_install_w_mk` and
`default_install_depth_m`. An edge with no assignment takes the default Type when one is chosen and
otherwise `default_psi_install_w_mk`; a default Type no longer in the Model resolves to nothing, never
to that value. A field the stored dictionary does not hold reads its default, without a write.
`default_install_depth_m` starts at 0, and a saved settings record may hold a 0 nobody typed, so the
Windows export preflight warns `window_type.install_depth_zero` once, without blocking, counting the
exported Window Types whose depth in use, their own or the default, is 0.

Climate keeps three dictionaries so each update guards its own fields. `ph_composer.climate_site` holds `latitude_deg`, `longitude_deg`,
`elevation_m`, `climate_zone` (the WUFI-Passive code) and `hours_from_utc`; latitude, longitude and
elevation are present together or all null. `ph_composer.climate_true_north` holds `true_north_deg` from
−180 to 180, positive counterclockwise from world +Y seen from above, default 0. `ph_composer.climate_sketchup_sync`
holds the latest Apply Site to SketchUp token and `ShadowInfo` snapshot so Undo and Redo restore SketchUp's
`ShadowInfo` alongside `GeoReference` (SketchUp does not undo `ShadowInfo` directly). `ph_composer.climate_design_temperatures`
holds `heating_99_c`, `cooling_1_c` and `design_temperature_source`. The location and design temperatures default to null.

The Model's climate is a record, not a setting: kind `ph_composer.climate.climate`, prefix `clm`,
held under the one fixed id `clm_AAAAAAAAAAAA`, so no record means no climate and Clear is a delete
(`features/climate/climate/schema.rb`). It holds the name, `origin` (`station` or `hand`), the
station's coordinates and elevation, the daily temperature swing, the wind speed, `monthly` (eight
rows of twelve) and `peak_loads` (`heat_1`, `heat_2`, `cool_1`), `as_read` (the station file's own
values, null for a climate typed by hand) and `provenance` in the shape of honeybee-ph's
`ClimateProvenance`, without `source_uri`. Every object in it is closed, so no file location can be
stored. Each write stages the whole record with its provenance rewritten from the values
(`Climate::Record`), so the source type (`phius_approved` until a value differs from the file,
otherwise `user_defined`) and the edited values in `assumptions` never disagree with them. The
record is staged whole rather than through `Engine#propose_update`, which would drop a key set to
null. Completeness, edited cells and the Phius limit check are derived on every read and never
stored.

`ph_composer.climate.climate.get` answers the record with `state` (`none`, `incomplete`,
`complete`), `missing`, `edited_cells` and `limit_check`, and leaves `user_data` to
`ph_composer.records.detail`. The writes are each one Undo step: `enter_values` (refused
`target.changed` when a climate exists), `save_values`, `restore_original` (refused
`climate.no_original` for a climate typed by hand), `clear`, `attach_station` (refused
`target.changed` when a climate exists) and `replace_station`, which keeps the record's `user_data`.
`save_values`, `restore_original` and `clear` guard with `expected_values`, the eight editable fields
as read, and the request's expected revision guards the rest; the station writes refuse
`climate.site_not_set` with no site. Wind speed is never an edited
cell. Climate's three snapshot sections are `ph_composer.climate.site`, `ph_composer.climate.design_temperatures`
and `ph_composer.climate.summary` (the Climate tab's cards). The codes are published in [API_REFERENCE](../docs/API_REFERENCE.md).

### Project details

`ph_composer.project` (`features/project/`) keeps the project's name, the building's name, address and year of
construction, the client's, owner's and designer's names and contact details, Owner = Client and the designer's license
number in one dictionary, `ph_composer.project_details`, each field null until entered. Twenty-two are free text such as
`client_post_code`, at most 200 characters; `building_year_constructed` is a whole number from 1000 to 9999, and
`owner_is_client` is true or null, never false, so a field that holds a value is one the user entered. `ph_composer.project.details.get` answers them,
and it alone; `details.update` sets any of them in one Undo step, guards each with `expected_values` and answers only
the names of the entered fields. A blank text, a control character and a text that reads as a file location are refused,
since the last would stop every export at the artifact guard. Refusals and findings name the field and never repeat its
value.

These are personal details. They leave in the HBJSON, on honeybee-ph's project team, and in the files made from it. The
result document carries the names of the fields written (`fields_written`), never a value, and the Export report's
text shows only those names; the report file still embeds the canonical HBJSON in its result element, as for every run,
so it holds the values as the HBJSON beside it does. Nothing puts one in the log, a support report, feedback or another
query's answer (`tests/ruby/project_details_test.rb` reads every query and preview a read-only agent can run without
arguments). The export section `ph_composer.project.export.details`
(Python `project_sections.py`, attached at `MODEL`) writes one record with the entered fields, or none.

The fields are the ones the pinned PHX writes to METr's `projD` and WUFI-Passive's `ProjectData`
(`tests/python/test_project_phx_round_trip.py`). Neither format has a phone or an email for the building or its owner.
The project name, year of construction and Owner = Client go on honeybee-ph's `ProjectTeam` itself (`project_name`,
`year_constructed`, `owner_is_client`), the rest on its four members. The project name reaches METr's `pN` only;
WUFI-Passive has no field for it, and with none entered PHX writes no `pN` and METr shows Project. The SKP's file name
is never exported in place of a name.

The foundation's `ph_composer.model` dictionary holds the Model's own `user_data` and `extension_data`
(`shell/model_metadata.rb`), both `{}` by default; it is building metadata, not a feature's
configuration, and no feature settings dictionary carries either map.

## Programs, Schedules and Equipment Sets

`ph_composer.programs` owns three catalog kinds (`features/programs/`), each with the shared name, notes,
datasheet links and source fields, whose source kind may also be `ph_composer_default`:

- **Program** (`ph_composer.programs.program`, `pgm_`): eight required load objects, `people`, `lighting`,
  `electric_equipment`, `gas_equipment`, `service_hot_water`, `infiltration`, `ventilation` and `setpoint`,
  each closed and each with an optional `source`, the base program a library value came from. Values are in the
  unit the honeybee HBJSON field uses (people/m², W/m², L/h·m², m³/s per person, per m² and per Zone, m³/s per m²
  of exterior area, 1/h, °C, %), each with its `x-unit`; a null value is still missing. People, Lighting and
  Service hot water carry `rule` (`phius_residential`, `phius_interior`, `building_america`, or null for the
  fixed value), and setting it to null and back keeps the value and the rule's inputs. A set point is a constant
  or a Schedule, never both, and two constants put heating no higher than cooling; a pair that names a
  Schedule is a cross-record check left to the export preflight's set point findings. Each Schedule reference is a core reference
  (`people.occupancy_schedule_id` and so on), and its Schedule must be of the type the slot reads: fractional,
  activity for People activity, ventilation for Ventilation, temperature for the set points
  (`Program::SLOTS`); a wrong type refuses `validation.failed`.
- **Schedule** (`ph_composer.programs.schedule`, `sch_`): `type` (`fractional`, `activity`, `temperature`,
  `ventilation`), `days_per_week` (1 to 7), `weeks_per_year` (1 to 52) and the type's form only: `start_h`
  (0 to 23), `end_h` (0 to 24) and `fraction_on` and `fraction_off`, or `watts_on` and `watts_off` (W per person)
  for activity; `value_c`; or `periods`, high, standard, basic and minimum in that order, whole hours totalling 24
  and a fraction each. An end before the start runs past midnight. A type change on update drops the old form's
  fields and fills the new form's defaults. `ScheduleProfile` draws the 24-hour profile and, for fractional and
  ventilation, the daily full-load hours and the annual ones over days_per_week × weeks_per_year operating days,
  and names the `weekdays` the operating day applies on: the first days_per_week from Monday, or every day for a
  temperature Schedule, as the export writes them (API 1.85).
- **Equipment Set** (`ph_composer.programs.equipment_set`, `eqs_`): `devices`, each a part (`devices[]`,
  `dev_` ids, its own `user_data`) of one of the fourteen honeybee-ph `PhEquipment` types. `EquipmentTypes`
  names each type's fields, the reference quantity codes and energy norms it allows and a new device's values
  (honeybee-ph's PHIUS defaults); a field the type does not carry, or a missing one, refuses. A field that means
  something only under another field's values declares `applies_when` (a clothes dryer's `gas_consumption` and
  `gas_efficiency_factor`, under `dryer_type` `gas_exhaust_air`); the device still stores it, and
  `equipment_sets.device_types` names the condition so a form can show the field only then (API 1.85). A
  device's type is fixed; add, update and delete are each one Undo step, and delete reports the device's removed map. The Set's
  own update takes no `devices`: devices change only through the device actions (`params.invalid`).

**PH-Composer's defaults.** The residential default Program (`pgm_PHCDEFAULT01`) with its six Schedules
(`sch_PHCDEFAULT01` to `06`) is one bundle, and the default Equipment Set (`eqs_PHCDEFAULT01`, eight devices)
another (`features/programs/default_program.rb`). A bundle is unwritten while its settings field is null and its
head record is not stored: the Programs reads answer its frozen records under the reserved ids with `stored`
false, and nothing is written. The first write that touches it (an edit, duplicate or delete of one of its
records, a record that comes to refer to one of its Schedules, a device change, or a settings update that makes
another record the default) writes the whole bundle in the same Undo step; from then on its records are
ordinary. The generic `ph_composer.records.*` routes see stored records only, so they answer `target.not_found`
for an unwritten default. `ph_composer.programs.reset_default` rewrites the residential Program or the default
Set from its definition, writing it under its reserved id if the Model holds none and writing back any default
Schedule the Program names that is gone; an edited Schedule stays, since others may share it, and `user_data`
stays. A reset refuses `validation.failed` when another record holds the name it would write.

**The Model's defaults.** The `ph_composer.programs.settings` dictionary holds `default_program_id` and
`default_equipment_set_id`, null for PH-Composer's own; the reserved ids are never stored, and
`ph_composer.programs.settings.get` answers the effective ids. One dictionary holds both: an update guards only
the fields it names and takes the other as it reads, so one never stales the other. A record that is the Model's
default refuses a delete without a replacement as `programs.default_in_use`; with one, the default moves to it
in the same step. An unwritten default deleted with a replacement leaves nothing to delete: the default moves and
the bundle is no longer read. The stored fields are the reference target `ph_composer.programs.settings_record`
with a retargeter per kind.

**Deletes.** A Schedule a Program names refuses a plain delete as `reference.in_use`; with a replacement of the
same type every Program slot naming it takes the replacement first. A Zone assignment or a Segment's occupancy
naming a Program or Equipment Set refuses a plain delete as `reference.in_use`; with a replacement, each payload
naming it (a Zone's `program_id` and `equipment_set_id`, a Segment's `default_program_id` and
`equipment_set_id`) takes the replacement through `ph_composer.zones.stage_extension` in the same step, and a
locked or shared Zone refuses the whole delete as any Zone write does. A Dwelling naming an Equipment Set moves
to the replacement; a Dwelling a Zone names refuses its delete as `reference.in_use`.

**Missing values.** A `programs.list` or `programs.all` row carries `missing`, a list of `{load, field}`: each
value its ProgramType would lack, worked out by the export preflight's own rule (`ExportPlan.missing_fields`), so
the Programs tab's flags and the preflight's `programs.value_missing` rows never disagree. Duplicate keeps a Program's Schedules shared and gives an Equipment Set's devices new ids, each
keeping its map.

**Library kinds.** `programs`, `schedules` and `equipment_sets` (`features/programs/library_kinds.rb`; wire rows
in [LIBRARY_FILE_FORMAT.md](../docs/LIBRARY_FILE_FORMAT.md)). Each callback calls the Programs operation its
action does, and a local read sees PH-Composer's unwritten defaults as the reads do. A Program names its
Schedules as library dependencies (below, "Library dependencies"), so a copy brings them; its source snapshot
keeps the library's record ids. A library row's missing load or value takes a new Program's, a Schedule's missing
form values its type's, and a device's missing fields its type's. An Equipment Set copy allocates device ids; a
`use_library` replacement keeps the id and `user_data` of each local device whose place the incoming device of the
same type takes, and refuses `validation.failed` rather than drop a device holding `user_data`. A Program or
Equipment Set copy may assign itself as the Model's default (`{"mode": "model_default", "expected_settings"}`,
through `update_settings`); a Schedule copies without assignment. Copying a library Program onto Zones is
`ph_composer.programs.assign_library_program` ("Occupancy", below), which joins the copy to the assignment.

## Occupancy

`ph_composer.programs` owns Dwellings, each Zone's assignment and Single dwelling per Building Segment
(`features/programs/occupancy.rb`, `assignments.rb`, `single_dwelling.rb`, `derive/occupancy.rb`).

- **Dwelling** (`ph_composer.programs.dwelling`, `dwl_`): the shared fields, `units` (integer, at least 1), and
  optional `bedrooms` and `occupants` (its own counts) and `equipment_set_id` (a core reference; absent for the
  Model's default Set). An edit to null removes one. Its own counts are set when Single dwelling is switched off; otherwise its Zones' counts sum.
- **Zone assignment**, the structured extension `ph_composer.programs.zone_assignment` on each Zone: `program_id`,
  `dwelling_id`, `equipment_set_id` (declared references, each null for none) and `bedrooms`, `occupants`. Absent,
  or every field null, the Zone is unassigned. It travels with a copied Zone, which keeps its Dwelling.
- **Segment occupancy**, `ph_composer.programs.segment` on each Building Segment: `single_dwelling` (absent reads
  true), `default_program_id`, and the house's `bedrooms`, `occupants` and `equipment_set_id` while single. Single
  dwelling applies on a residential Segment only (the certification category); then every Zone uses the Model's
  default Program and is in the house, which is no record, and its Zone assignments are ignored. Stored schema-1
  payloads carrying retired `average_occupants` or `average_occupants_source` keys stay understood and ignore those
  keys on read (new writes reject them). A non-residential Segment has no separate occupant-quantity setting: when
  explicit Dwelling/Room occupant counts sum to 0, PHX 1.61.27 derives its 24-hour occupant quantity from its Rooms'
  occupancy Programs while keeping each Room's design occupancy; if a Dwelling with non-zero occupants remains on a
  non-residential Segment, that explicit count takes precedence (clear Dwellings/counts to obtain the Program-derived
  quantity).

Both extensions are `required` since API 1.83: the Program export's rooms section claims them ("Program export",
below), so a payload on an exported Zone or Segment is read, and one this version does not understand blocks.
Zones never reads them. Programs writes them through Zones' proposal participant
`ph_composer.zones.stage_extension` (a namespace and whole payloads for named Zone occurrences and Segments, each
checked by the installed validator, a Zone as one Zone update step chained after any earlier write of it in the
proposal); its result gives each changed Zone as a reference entry, so an action that deletes a Dwelling its Zones
stop naming plans the delete over them. `assign_program`, `assign_dwelling` (`shared`, `each`, `none`,
`existing`; a Dwelling no Zone names afterwards is deleted, and its map reported as `removed_user_data`), `set_counts` (a Zone in a Dwelling) and
`assign_equipment_set` (Dwellings, or Zones in none) are each one Undo step, store an unwritten default they name
first, and refuse `programs.single_dwelling` for a Zone a single dwelling decides and
`programs.dwelling_across_segments` for a Dwelling whose Zones would lie in two Segments (no Segment counts as
one). The generic metadata routes may store either; the reads report it as a finding.

**A Zone payload that names records.** A feature that keeps a payload on Zone records declares each id field as a
reference: `one` for an id or null, `many` for a list of ids. The engine scans both alike, so a record any Zone's
payload names, in either form, refuses a plain delete as `reference.in_use`, and a native copy of the Zone keeps the
payload and so names the same records. A delete with a replacement is the owning feature's code, as Programs' is:
it reads the Zones through `ph_composer.zones.all`, stages each changed payload through
`ph_composer.zones.stage_extension` in the delete's proposal, and passes the returned `zone_entries` to
`propose_delete` as a `Records::ReferencePlan`, so the incoming check reads the moved payloads. It moves only a
payload whose status is `understood`; any other stays as stored. The incoming check then refuses the delete as
`copy.rule_missing` for an envelope it cannot read or an `invalid` payload. Any other (outdated, a version no
migration reaches, a newer version, or a namespace not installed) it scans through the payload's stored reference declarations, so the delete refuses as
`reference.in_use` only while that payload still names the record. A list that already
holds the replacement keeps it once. A locked Zone refuses the whole delete. `tests/ruby/zone_payload_references_test.rb`
runs each of these over a test-only feature, `tests/support/zone_payload_probe.rb`.

**A library Program on Zones.** `ph_composer.programs.assign_library_program` takes the Zones and the library row
with the choice its resolution allows (`create`, `keep_local` with the local id, `use_library` with its expected
values), as `ph_composer.library.copy` takes them without an assignment. It joins the copy to its own proposal
through `ph_composer.library.copy_into_proposal`, which copies the Program with its Schedules or reuses the local
copy, then assigns the local Program as `assign_program` does, so both are one Undo step and refuse together. The
coordinator's own assignment callback cannot write Zones: `ph_composer.library.copy` names no Zones participant,
and the library does not depend on Programs, so the feature's action joins the copy instead, as the Windows
Installs save does. A Zone of a single dwelling refuses `programs.single_dwelling` and the copy with it.

**A Segment naming an unwritten default.** Occupancy settings may name the residential default Program or the
default Equipment Set while it is unwritten. Programs' contributor to `ph_composer.zones.segment_settings_saving`
stores that bundle before Zones stages the payload, in the same Undo step, as the assign actions do; an id that names
no record is left to Zones, which refuses `reference.invalid` and writes nothing.

**Switching Single dwelling.** Zones' settings Save stages the payload; Programs' contributor to
`ph_composer.zones.segment_settings_saved` adds the side effects when `single_dwelling` itself changes on a
residential Segment. On: every Zone's assignment is cleared and each Dwelling no Zone then names is deleted;
the Save carries the house's counts, which the Occupancy section fills from the preview's summed bedrooms. Off: a
Dwelling named for the Segment takes the counts and Set the Save carries (a null stays null), every Zone joins it
with no Program of its own (the Model's default where the Segment names another), and a Dwelling only an
overridden Zone named is deleted. A house's counts come from its Segment alone; the preview sums each Dwelling's
own count, else its Zones'. A category change alone writes nothing. A contributor
may not change what Save staged (`proposal.contribution_replaced`), so the house's values live on the Segment
payload, not on a Dwelling the switch would have to link.

**Reads.** `ph_composer.programs.zones` answers one row per Zone (its assignment; effective Program, Dwelling and
Equipment Set; its Floor Faces' area, `room_floor_area_m2`; the volume its Faces enclose, `room_volume_m3`; floor area and iCFA from Spaces; peak people, interior lighting W and ventilation m³/h with its
source; findings), one row per Segment (category, settings, whether Single dwelling applies, the house, set
points and whether its Zones' Programs agree, the switch-on preview, findings) and the Program and Equipment Set
choices; the panel reads it as the snapshot section `ph_composer.programs.occupancy`. Since API 1.82 it also
answers every Dwelling as `programs.dwellings` does (each with its Zones' floor area and iCFA), each Zone's
`dwelling_units` and `missing`, a sentence for each null gross volume, people, lighting or ventilation naming what it waits for
(a Program value, the Dwelling's bedrooms, a Schedule, a Floor Face, a closed Zone, Spaces), and each Segment's `sums` for its heading row: the
bedrooms and occupants of the Dwellings its Zones are in, its areas, and its gross volume, people, lighting and
ventilation summed over the Zones that have one, with `incomplete` naming each of these some Zone lacks.
`ph_composer.programs.dwellings` lists every Dwelling, the houses among them with a null id. The derivations are
pure functions in `features/programs/derive/occupancy.rb`: people from the Dwelling's occupants over the presence Schedule's
mean (its daily full-load hours over 24, as honeybee-ph's `annual_average_operating_fraction`), shared by Floor
Face area; lighting from honeybee-ph `phius_residential.lighting_interior` over the Dwelling's iCFA and units, as
peak watts over the lighting Schedule's mean × 8,760 h, shared by iCFA, or a density over the Zone's iCFA;
ventilation from the Program's four terms, or the larger of a detailed Zone's Spaces' supply and
extract.

**One area per floor area.** Since API 1.133 a Program's people and ventilation per floor area multiply one area in
the reads, the export and its report: the Zone's Floor Faces that the Faces section writes (`RoomGeometry` live,
`Zones::Faces::ExportProjection.floor_area_m2` from the snapshot). honeybee defines the values against
`Room.floor_area`, which sums those Faces, and PHX multiplies a ventilation rate by it and shares the flow over
the Room's Spaces by their unweighted floor (`PHX/from_HBJSON/create_rooms.py`), so the Zone's total follows
neither its Spaces' floor area nor iCFA. A value per floor area over no Floor Face is null with its reason, and so
is the ventilation of a Zone with no Space, which PHX gives none.

**Lighting over iCFA.** Since API 1.147 a Program's lighting density multiplies the Zone's iCFA in the reads, the area
Phius applies it to (2024 Guidebook, 1.4.4.9: each space type's density over its fraction of iCFA). The export writes
the density as entered; PHX passes it to METr as each Space's `instLP` with the Space's share of its Segment's iCFA
(`frFloorA`), and METr multiplies the two by that iCFA, so each Space's watts are its density over its own iCFA
(`tests/python/test_program_phx_round_trip.py`). honeybee multiplies the same density by `Room.floor_area`, so an
EnergyPlus run of the HBJSON gives the Zone's Floor Faces' worth: writing a density scaled to make the two agree
would put a value Phius does not review into METr. The Export report says which area each tool uses
([#807](https://github.com/ph-composer/ph-composer-skp/issues/807)).

**One volume per air change.** Since API 1.144 a Program's `air_changes_per_hour` multiplies the Zone's gross volume in the reads, the
export and its report: what the Faces the Faces section writes enclose (`RoomGeometry` live,
`Zones::Faces::ExportProjection.volume_m3` from the snapshot, both through `EnclosedVolume`). honeybee defines the value
for the entire zone and works it over `Room.volume` (`honeybee_energy/load/ventilation.py`), honeybee-ph does the same
(`honeybee_ph_utils/ventilation.py`, `hb_room_vent_flowrates`), and PHX shares that flow over the Room's Spaces into
each METr room's `dVFrSup` and `dVFrEx`. The Spaces' net volume plays no part. Phius states only a recommendation on net
volume, 0.3 air changes at the system's highest setting (2024 Certification Guidebook, I-2.3, p. 191); what it requires
is airflow per person and per exhaust room (1.3.4.2, pp. 34-36).

`EnclosedVolume` gives a Zone a volume when its Faces form one solid that closes within 1 cm, whichever way each is
drawn: every stretch of Edge, cut at the corners that stand on it, has exactly two Faces, and all the Faces connect.
PHX reads the HBJSON with `Model.from_dict`, which closes each Room at the file's tolerance, 1 cm, and turns its Faces
outward, so a wall split on one side or a Face drawn inside out changes nothing. Anything else has no volume: a gap, a
step under 1 cm in a wall, several solids, or one inside or through another. honeybee still sums those Faces and the
export writes them, so the gross volume and the air changes are null with their reason and `programs.zone_volume_open`
warns. The Export report states each Room's volume as read back (`read_back_volume`, which conformance holds to the
reloaded model) and names a Zone where it is more than 0.5% from the Programs view's, or where that view has none. A
gap within the tolerance does that on a Zone some hundred metres from the origin, since honeybee measures from there.

Findings: `programs.dwelling_across_segments`, `programs.single_dwelling_no_effect` (a stored true on a
non-residential Segment), `programs.residential_without_dwelling`, `programs.non_residential_dwellings`,
`programs.unassigned_zone`, `programs.equipment_watts_residential`, `programs.single_dwelling_overrides` (a
Zone of a single dwelling that keeps an assignment, which the setting overrides) and `programs.set_points_disagree`,
each a warning. A Segment row also carries its Zones' findings, one per code, for its heading. A per-person
ventilation term over people still unknown leaves the Zone's ventilation unknown. Programs' own
actions refuse a Dwelling across Segments only for the Dwelling they join, so one already across never blocks the
repair.

### Multifamily loads

A residential Building Segment with more than one dwelling unit takes its lighting and plug loads under Phius's
multifamily rules (2024 Certification Guidebook v25.1.0, 1.4.2.6, 1.4.4.8 and N-7): five annual loads, interior
lighting, exterior lighting, garage lighting, plug loads and plug loads outside the envelope, each a whole kWh a year.
`ph_composer.programs` owns them (`features/programs/multifamily/`). Since API 1.153 the records, the calculation and
the reads exist; since API 1.155 the Program export writes the loads in place of the single-family devices.

- **Segment settings**, the structured extension `ph_composer.programs.multifamily_loads` (schema 1, `required`) on
  each Building Segment, written by Zones' `save_segment_settings` like every settings section: `method` (null for
  Automatic, `multifamily` or `single_family`), `interior_high_efficacy` (a fraction, or null to follow each
  Dwelling's Programs), `exterior_high_efficacy`, `garage_lighting` (boolean) and `garage_high_efficacy`, `elevators`
  (null for none, else `stories_served`, a whole number of at least 1 or null for the Segment's number of floors, and
  `annual_kwh`, null for the ENERGY STAR value), `areas` (elevator cabs and outdoor areas with no Space: `type`
  `elevator_cab`, `outdoor_stairs`, `outdoor_walkway` or `open_parking`, `name`, `area_m2` above 0), `other_loads`
  (`name`, `annual_kwh`, `in_conditioned_space`, `source`), `typed_kwh` (one per load, null to follow the
  calculation), `typed_source` and `workbook_version`. A payload is whole and checked against its JSON Schema
  (`Multifamily::Settings::SCHEMA`); none reads as the defaults.
- **Common area**, `ph_composer.programs.common_area` (schema 1, `required`) on each Space: `type` (one of N-7's nine
  room types, `other`, or null for none), `occupancy_sensor`, and `hours_per_day`, `days_per_year`, `lighting_w_m2`
  and `plug_loads_kwh_m2`, each null to follow N-7 and 365 days. `other` follows nothing: its hours and lighting
  power must be typed, and its plug loads read 0 unless typed. A null type reads as no payload. A native copy of the
  Space or its Zone keeps it.

**Method.** Automatic is Multifamily when the Segment's Dwellings hold more than one unit, a single dwelling's house
counting as one. A non-residential Segment has none.

**The calculation** is pure (`Multifamily::Loads`), called by the reads and by the export. Each Dwelling in the
Segment counts with its units, total bedrooms and total iCFA, in N-7's summed form as honeybee-ph's
`phius_residential` writes it (`Derive.misc_electrical_kwh`, `lighting_interior_kwh`, `lighting_exterior_kwh`,
`lighting_garage_kwh`). Its interior share of high-efficacy fixtures is the typed one, else its Zones' Programs'
shares weighted by iCFA. A Space with a type in a Zone in no Dwelling lights hours × days × W/ft² × ft² / 1000,
10% less with a sensor, and adds its plug loads; a type on a Space in a Dwelling's Zone does not count. Areas with
no Space light at N-7's outdoor rows, a cab at the Elevator row. Elevators take the ENERGY STAR Multifamily New
Construction Simulation Guidelines' table (v1 Rev. 01, 3.11.3) by the Segment's units and stories served, for all
of them together; where it gives no value the user types it. A part that cannot be worked out (a Dwelling with no
bedrooms, a Dwelling across Segments, Other with no hours or lighting power, elevators with no stories or a cell with
no value) leaves its result null with every reason; a typed number replaces the result either way. Each result
rounds to a whole kWh; its parts do not.

**Writes.** `ph_composer.programs.common_areas.assign` writes the given values over each named Space's (a null type
clears them all) in one Undo step, through Spaces' proposal participant `ph_composer.spaces.stage_extension`: a
namespace and whole payloads for named Space occurrences, each checked by the installed validator and refused as any
Space write is (a copy sharing its identity, shared storage, a lock), a Space written earlier in the proposal staged
from that write. No other feature writes a Space record.

**Reads.** `ph_composer.programs.multifamily_loads.get` answers one Segment's settings, the method that applies and
why, the method Automatic would give its units (`automatic_method`, which the settings section shows when the draft
goes back to Automatic), its Dwellings, and on Multifamily the five results (each `kwh`, `calculated_kwh`, `typed_kwh`, `source`, its
`parts` and `missing`), the one interior share the workbook takes (the Dwellings' shares weighted by 455 × units +
0.8 × iCFA, which reproduces the total), the elevator energy, and the workbook list: the values to type into the Phius
Multifamily Lighting & Misc Load Calculator, in its tabs and order, in ft², with a tab-separated `text`. Dwellings
with the same bedrooms and iCFA per unit, to 1 ft², are one unit type; a Space is always its own room. The Custom
Common Areas tab replaces the Default one when any Space is Other or holds a typed number.
`ph_composer.programs.common_areas.list` answers every Space in a Zone of a Segment with its values, what each blank
value follows (`defaults`: N-7's row and 365 days, in SI; null where nothing does), its Zone occurrence (`zone_path`),
whether it counts and its lighting and plug loads; then each Zone occurrence's `status` (`counted`, `in_dwelling`,
`single_family` or `not_residential`) with its Spaces' iCFA and counted loads, and each Segment's method with the sums
over the Spaces of its Zones in no Dwelling. The list works out no Segment's results. Published as the snapshot section
`ph_composer.programs.common_areas` (dependencies `model`), which the Zones / Common areas view reads; it shares
`ph_composer.spaces.all` with Spaces' own section in one refresh.

**Export** (`Multifamily::ExportLoads`, pure, over `ExportPlan`'s rows; the preflight reads the same inputs live).
The Program export's rooms section claims both extensions (`entity_projections`, the Segment's from the Zones section
and the Space's from the Spaces section, the first Space claim), and the Spaces section's projection lists each
exported Zone's Spaces (`id`, `path`, `name`, `number`, `weighted_area_m2`), so the export works the loads out from
the snapshot as `multifamily_loads.get` does live. In a Segment on the Multifamily method:

- No Zone exports a `phius_mel`, `phius_lighting_interior`, `phius_lighting_exterior` or `phius_lighting_garage`
  device, from its Equipment Set or as its Phius interior lighting rule's device on the ProgramType's Lighting.
  Appliances and custom devices stay, the Program's lighting watts stay for EnergyPlus, and no Set changes, so
  Single-family restores the export as it was.
- The Segment's first exported Zone by id carries each load whose whole kWh is above 0 as a user-defined annual
  device of quantity 1 (`EquipmentTypes.hbph`): interior, exterior and garage lighting as `PhCustomAnnualLighting`,
  plug loads and plug loads outside as `PhCustomAnnualMEL`, with the comment `Interior`, `Exterior`, `Garage`,
  `Plug loads` or `Plug loads outside` and in conditioned space for interior lighting and plug loads only. Its
  identifier is `<Segment export identifier>-multifamily-<load>`, so PHX, which adds up quantities by identifier
  across a Segment's Rooms, never adds it to another Segment's. The device record carries `load` and `watts` 0: the
  Process is 0 W for EnergyPlus. A load that cannot be worked out exports none, with a warning. PHX 1.61.26 writes
  each as a METr `lHomeDev` row, `tHdev` 17 or 18, `quantity` 1, the kWh in `enDrU1` and its `inCondSp`, and the
  same five WUFI-Passive devices (`tests/python/test_multifamily_phx_round_trip.py`).
- Each Room is marked `multifamily`, and takes `plug_load_w`, a plain `Process` with no device, for its Dwelling's
  plug loads on the Dwelling's largest Room or its own Spaces' common-area plug loads, over 8,760 h. PHX reads no
  plain load in a residential Segment, so METr counts the plug loads once, as the device.
- The set points record carries `multifamily` for the report: each load's whole kWh (null when it cannot be worked
  out) and whether it was calculated or typed, the typed results' source and the workbook version.

Conformance refuses a Room marked `multifamily` that holds one of the four single-family types, and a load reported
on one Room found on any other or with other kWh. The export report's Programs part adds **Lighting and plug loads**:
each Segment on Multifamily with its five loads, the typed ones marked, the building's total, and each one's typed
source and workbook version.

| Code | Blocks | When |
| --- | --- | --- |
| `programs.multifamily_common_area_missing` | no | A Space with iCFA in a Zone in no Dwelling, in a Segment on Multifamily, has no common-area type: it exports no lighting or plug loads |
| `programs.multifamily_value_missing` | no | A load cannot be worked out; the row gives every reason, and the load is left out of the export |
| `programs.multifamily_common_area_in_dwelling` | no | A Space with a type is in a Dwelling's Zone, so it counts as part of the Dwelling |
| `programs.multifamily_no_source` | no | A typed result has no `typed_source` |
| `programs.multifamily_custom_device` | no | An Equipment Set a Zone there exports holds a `custom_annual_lighting` or `custom_annual_mel` device, which may count a load twice |
| `programs.multifamily_one_unit_segments` | no | Two or more exported residential Segments hold one unit each with Method on Automatic: if they are one building, each needs Multifamily |

## Program export

Since API 1.83, `ph_composer.programs` writes everything Programs owns into the HBJSON
(`features/programs/program_export.rb`). One pure plan (`ExportPlan`, plain records in, SI values out) is worked
out once per export from the snapshot, and the preflight reads the same findings live. Four sections carry it to
the Python sections in `python/ph_composer_translation/program_sections.py`, which build honeybee objects from the
records and compute nothing beyond honeybee's and honeybee-ph's own conversions:

| Section | Records | Python |
| --- | --- | --- |
| `programs.export.rooms` | Version 4. One per exported Zone: its ProgramType id, its name and Floor Face area (`floor_area_m2`, which the report states and conformance checks against honeybee's `Room.floor_area`; and the volume the Programs view shows (`volume_m3`, or null; the result row gives the read-back Room's volume under that name and this one as `panel_volume_m3`), its People extension's `number_bedrooms` and `number_people`, its Dwelling (`identifier`, `num_dwellings`) or null, and its devices; in a Segment on the Multifamily method `multifamily` and any `plug_load_w` ("Multifamily loads"). Claims `programs.zone_assignment`, `programs.segment`, `programs.multifamily_loads` and `programs.common_area`; requires Zones, Faces, Spaces and Certification; its projection is the plan | `RoomProgramSection`, at `ROOM`: the ProgramType, the Room's own copy of its People, a `Process` per device |
| `programs.export.schedules` | Each Schedule a ProgramType names, and a constant one per set point given as a number (`<program>-heating_setpoint`) | `ScheduleSection`: a `ScheduleRuleset` with honeybee-ph's operating days, weeks and periods |
| `programs.export.program_types` | One per Program, or per Program and Dwelling where a Phius rule applies | `ProgramTypeSection`: a `ProgramType` |
| `programs.export.set_points` | Version 4. One per exported Building Segment: `winter_c`, `summer_c`, and for the report its Dwellings' counts and, on the Multifamily method, its `multifamily` loads | `SetPointSection`, at `SEGMENT`: `BldgSegment.set_points` (`honeybee-ph` 1.33.90); when explicit `number_people` across a non-residential Segment's Rooms sums to 0, PHX 1.61.27 derives its 24-hour occupant quantity from its Rooms' occupancy Programs and writes it, rounded half up, as METr's `loadsZ.nOcc` and WUFI-Passive's `OccupantQuantityUserDef`, keeping each Room's design occupancy (`tests/python/test_program_phx_round_trip.py`) |

**ProgramTypes.** A Program whose People, Lighting or Service hot water names a Phius rule exports once per
Dwelling, as honeybee-ph's Set Residential Program builds one per dwelling group, under the id
`<program>-<dwelling>` (a single dwelling's house is named by its Segment id): people per m² of the Rooms' Floor
Face area from the Dwelling's occupants over the presence Schedule's mean; lighting per m² from honeybee-ph
`phius_residential.lighting_interior` over its iCFA and units, as peak watts over the lighting Schedule's mean ×
8,760 h, with a `PhPhiusLightingInterior` device on the Lighting (none in a Segment on the Multifamily method,
"Multifamily loads"), which PHX 1.59.2 and later keeps when it merges a Segment's Rooms, whichever Room comes first
(`tests/python/test_program_phx_round_trip.py`); hot water per m² from
Building America gallons a day by units and bedrooms, as Set Residential Program codes it. A Zone in no Dwelling on
such a Program is a group of its own, one unit and no occupants, as honeybee-ph works its rules over an
untagged Room. Any other Program
exports once under its own id. Ventilation is the Program's, its empty terms 0; Infiltration is the Program's,
which the airtightness section replaces on a Segment with a test result. Every load id is the ProgramType's with
the load's name.

**Schedules.** `RulesetExport` writes a Schedule's PH form: its 24-hour profile is the operating day, applied on
`days_per_week` days from Monday over the year less `52 - weeks_per_year` weeks off, one block centred on 1 August
and moved inside the year where it would run past it; every other day is the off day, at `fraction_off`,
`watts_off` or, for ventilation, the minimum period's fraction. A Schedule of every day and every week is its
operating day alone. A temperature Schedule is one constant. Every ruleset carries honeybee-ph's
`operating_days_wk` and `operating_weeks_year`; a ventilation Schedule also carries its four periods, high,
standard, basic and minimum end to end from midnight, which PHX reads as the ventilation pattern. Occupancy and
lighting Schedules carry no periods until honeybee-ph's `annual_average_operating_fraction` and PHX's use of it
are fixed, so PHX reads their hourly values.

**Rooms.** Each Room takes its own copy of its ProgramType's People, with honeybee-ph's counts and a `PhDwellings`
its Dwelling's Rooms share (`num_dwellings` its units; a Zone in no Dwelling an untagged one of 0). A Dwelling's
counts sum over its Rooms: each Zone's own while the Dwelling's count is its Zones' sum, else the Dwelling's own
count or the Phius rule's, all on its largest Room by Floor area. Its Equipment Set, or the Model's default, goes
once on that Room, each device's `quantity` its own times the units, under the identifier `<set>-<device>`: PHX
merges devices across a Segment's Rooms by identifier and sums their quantities. A Zone in no Dwelling carries
its own Set's devices. Each device is a `Process` whose watts are honeybee-ph's `annual_avg_wattage` from the
Dwelling's counts and iCFA, over honeybee's Always On (PHX reads the device in a residential Segment). A Set in a
non-residential Segment is left out: PHX takes such a Room's equipment from its Program's watts and its Process
loads' watts, so its devices would count twice. In a Segment on the Multifamily method the Phius single-family
lighting and plug load devices are left out and the Segment's loads take their place ("Multifamily loads"). Every
identifier is Ruby's, so the HBJSON is the same each run.

**Set points.** Each Segment's winter and summer set points are its Zones' Programs' heating and cooling, each a
constant or its temperature Schedule's value. Where the Zones' Programs disagree, the Segment carries its first
Zone's by id.

**Findings** (`programs.export_preflight`, the same rows the export notes or stops on; each row's `locate` runs
the view command `programs.locate`, which opens the Zones tab on the Zones / Programs view with the row's Zones
checked and scrolled into view, and opens nothing else; a row with no Zones to check, a single dwelling's or a
Segment-level occupancy finding, opens that Building Segment's settings instead):

| Code | Blocks | When |
| --- | --- | --- |
| `programs.value_missing` | yes | A Program an exported Zone uses lacks a value its ProgramType needs (a per-area value, a rule's Schedule, a ventilation rate, a set point), or a Program or Equipment Set it names is gone |
| `programs.set_points_inverted` | yes | A Program's heating set point is above its cooling one, read through its temperature Schedules |
| `programs.no_floor_area` | no | A Dwelling on a Phius rule Program has no Floor Face area, so its rule loads export at 0 per m² (honeybee-ph's Set Residential Program refuses such Rooms) |
| `programs.floor_area_short` | no | A Program sets a value per floor area on Zones with no Floor Face, where it exports as nothing, or with Spaces of more floor than their Floor Faces (a Zone of several storeys), where it counts only the Floor Faces. One row per Program and set of loads; lighting is left out, and ventilation for a detailed Zone |
| `programs.zone_volume_open` | no | A Program sets air changes on Zones with Spaces whose written Faces do not close as one solid, so honeybee's Room volume and the airflow can be wrong there. One row per Program; a detailed Zone is left out |
| `programs.set_points_disagree` | no | A Segment's Zones' Programs give different set points; the row names the pair exported |
| `programs.counts_missing` | no | A Dwelling on a Phius rule has no bedrooms or occupants, so it exports with none |
| `programs.rule_without_dwelling` | no | A Zone of a Segment record in no Dwelling uses a rule Program |
| `programs.equipment_set_non_residential` | no | A Zone carries an Equipment Set in a non-residential Segment; its devices are left out, the Program's equipment watts standing for them |
| `programs.text_left_out` | no | A Program, Schedule, Dwelling or Segment name, or a device name or comment, the export would write reads as a local file path: it stays in the Model and its id, type or nothing takes its place |
| `programs.multifamily_*` | no | The multifamily loads' six checks ("Multifamily loads") |

The occupancy reads' findings on exported Zones and Segments join the preflight as warnings. A message that would
carry a name reading as a local file path says so in its place, in the preflight and in the export's notes. Program, Schedule,
Equipment Set and Dwelling `user_data` stays in the Model with a finding; the report's Programs part lists each
Segment's set points, its Dwellings' units and counts and its multifamily loads from the Python result.

## Mechanical equipment

`ph_composer.mechanical` (`features/mechanical/`) requires Zones, Spaces, Programs, Climate and Certification, and no other feature
names it but Piping and Ducting, which require it (`tests/ruby/mechanical_dependency_test.rb` reads that from the registry). Each
equipment family is a folder of catalog kinds that name nothing they are used by; a test holds that no family folder
names Zones, Spaces, Programs, the Zone record or `serves/` (`tests/ruby/mechanical_dependency_test.rb`). Serves
(`features/mechanical/serves/`) sits above the families and names them.

- **Ventilator** (`ph_composer.mechanical.ventilator`, `vnt_`, `schema_version` 1): the shared name, notes, datasheet
  links and source; `manufacturer` and `model` (text or null, absent by default); `quantity` (integer, at least 1,
  default 1); `sensible_heat_recovery` and `latent_heat_recovery` (0 to 1, default 0); `electric_efficiency_wh_m3`
  (at least 0, Wh/m³, default 0.55); `frost_protection_reqd` (default true); `temperature_below_defrost_used_c`
  (°C, default -5); `in_conditioned_space` (default true); and two optional
  fields absent by default, `subsoil_heat_exchange_efficiency` (0 to 1 or null) and `preheated_intake_temperature_c`
  (°C or null). Previously stored `has_summer_bypass` (API 1.139–1.170) is retired on read and refused on write. It
  stores no system type and no rated flow.

`ph_composer.mechanical.ventilators.create`, `update`, `duplicate` and `delete` are one Undo step each. Names are
unique; `update` is guarded by `expected_values` and a null removes an optional value; `duplicate` gives a new id,
the source `derived` and a copy of the `user_data`; `delete` is the engine's guarded delete. `ventilators.list` and
`ventilators.all` (also the snapshot section `ph_composer.mechanical.ventilators`) answer each record's view with
`export_ready` and `export_blockers`, empty for a Ventilator. Its `user_data` and extension payloads are written with
`ph_composer.records.update_metadata`; the export carries the `user_data` to the honeybee-ph `Ventilator`.

- **Hot water** is three flat kinds (`features/mechanical/hot_water/`), each with the shared name, notes, datasheet
  links and source, `manufacturer` and `model`, `schema_version` 1. A **Hot Water System**
  (`ph_composer.mechanical.hot_water_system`, `hws_`) adds `number_tap_points` (integer, at least 1, or absent:
  honeybee-ph reads 0 as unset and counts the piping instead), `piping_calc_method` (1 to 4, or absent),
  `fixture_effectiveness` (`standard_flow`, `low_flow` or `user_defined`, or absent for no choice),
  `fixture_effectiveness_value` (above 0 and up to 1, required by `user_defined` and refused with any other choice) and
  `fixture_route_allowances_m` (optional array of 1 to 250 positive lengths in metres, one per preliminary route).
  The array preserves order and repeats. A null update clears it. Tap points remain independent.
  honeybee-ph derives recirculation temperature and hours from recirculation piping.
  A **Hot Water Heater** (`hot_water_heater`, `hwh_`) and a **Hot Water Tank**
  (`hot_water_tank`, `hwt_`) each name their System in `hot_water_system_id`, a required declared `one` reference.
  A Heater adds `variant` (`electric` by default, `heat_pump_annual`, `heat_pump_monthly`, `heat_pump_inside`),
  `percent_coverage` (0 to 1, default 1.0), `in_conditioned_space` (default true) and its variant's efficiency
  values. The annual variant can store a draft with `total_system_perf_ratio` absent and requires a
  positive ratio for export. The monthly variant requires `cop_1`, `ambient_temp_1_c`, `cop_2`, and
  `ambient_temp_2_c` (a new monthly heat pump takes honeybee-ph's 2.5 at -8.333 °C and 8.333 °C).
  The inside variant requires `annual_energy_factor`. The electric variant takes an optional `efficiency_rating` (`ef`,
  `uef_tank` or `uef_tankless`) with its `efficiency_rating_value` (above 0 and up to 1), each refused without the other;
  a Heater row gives what they export in `rated` (`energy_factor`, `performance_ratio`), null with none. Variant-specific fields belong to their owning
  variant. A Tank adds `role` (`storage` by default, `buffer`, `solar`) and honeybee-ph's
  tank values under their units and defaults: `tank_type` (`2-DHW ONLY`), `quantity` 1, `in_conditioned_space`
  true, `solar_connection` false, `solar_losses_w` 0, `storage_loss_rate_w_k` 0, `storage_capacity_l` 300,
  `standby_losses_w_k` 4.0, `standby_fraction` 0.3, `room_temp_c` 20 and `water_temp_c` 60.

Each hot water kind has `ph_composer.mechanical.hot_water_systems`, `hot_water_heaters` or `hot_water_tanks`
`.list`, `.all` (also its snapshot section), `create`, `update`, `duplicate` and `delete`, one Undo step each, with
the Ventilator's rules for names, guards and copies. **Tank slots** are worked out by the pure `HotWater::Slotting`
over one System's Tanks: storage Tanks fill `tank_1` then `tank_2`, a buffer Tank `tank_buffer`, a solar Tank
`tank_solar`, each role's Tanks taken by name ignoring case, then id; a Tank with no free slot of its role is unslotted. A Tank
row carries its `slot` (null when unslotted, with `mechanical.tank_unslotted`); a System row carries the Zones it
serves, `heater_count`, `tank_count` and `findings` (its recirculation is piping's `piping_systems` read, which the
Systems table shows through piping's contributed columns): `mechanical.item_unserved`,
`mechanical.zone_left_out` and `mechanical.hot_water_pooled` (info, two served Systems in one Building Segment).
`hot_water_systems.delete` without `replacement_id` refuses `reference.in_use` while a Zone, Heater or Tank names the
System; with an id, the Zones' slots move through Serves and each Heater and Tank is a guarded edit to the
replacement, in one proposal; with null the Zones' slots empty, and a Heater or Tank still naming the System refuses.
With an id or null, every other feature's record naming the System (a Piping group's `hot_water_system_id`) moves or
clears through the registered reference retargeters (`request.retarget_references`, "A definition delete handler"),
whose plan joins Serves' in the same proposal; Mechanical names none of them.

- **Heat pumps** are four flat kinds (`features/mechanical/heat_pumps/`), each with the shared name, notes, datasheet
  links and source, `manufacturer` and `model`, `schema_version` 1. An **outdoor model**
  (`ph_composer.mechanical.hp_outdoor_equipment`, `hpo_`) holds the Phius Heat Pump Performance Estimator's inputs:
  `heating_cap_17f_kw`, `heating_cap_47f_kw` and `cooling_cap_95f_kw` (kW, at least 0, absent until given);
  `heating_rating_mode` (`cop_pair` by default, or `hspf`) with `cop_17f` and `cop_47f` (default 2.5 each) or
  `hspf_value`, and `hspf_version` (`hspf2` by default, or `hspf`); `cooling_rating_mode` (`eer_seer`, `ieer` or
  null, absent by default) with `eer` and `seer` or `ieer`, and `seer_version` (`seer2` by default, or `seer`);
  every rating above 0. Each mode reads only its own values and the other's stay stored. It may name its paired
  indoor model in `paired_indoor_equipment_id`, an optional `one` reference. An **indoor model**
  (`hp_indoor_equipment`, `hpi_`) is identity only. An **outdoor unit** (`hp_outdoor_unit`, `hou_`) names its outdoor
  model in `outdoor_equipment_id` (required), with `quantity` (default 1) and `in_conditioned_space` (default false).
  An **indoor unit** (`hp_indoor_unit`, `hiu_`) names its indoor model and its outdoor unit (`indoor_equipment_id`,
  `outdoor_unit_id`, both required), with `quantity` (default 1) and `in_conditioned_space` (default true).

Each heat pump kind has `ph_composer.mechanical.heat_pumps.outdoor_equipment`, `indoor_equipment`, `outdoor_units` or
`indoor_units` `.list`, `.all` (also its snapshot section), `create`, `update`, `duplicate` and `delete`, one Undo step
each, with the Ventilator's rules for names, guards and copies; create and duplicate go through the shared
`CatalogOperations` (`features/mechanical/catalog_operations.rb`), as hot water's do. A delete without
`replacement_id` refuses `reference.in_use` while a record or a Zone names the record; with an id, every record
naming it (a unit's model, an indoor unit's outdoor unit, an outdoor model's pairing) is a guarded edit to the
replacement and every Zone's list takes it in place of the deleted one, in one proposal; with null the pairing
empties and the Zones' lists drop it, and a unit still naming the record refuses. An outdoor model's row is
`export_ready` false, with `mechanical.hp_equipment_incomplete` in `export_blockers`, while it lacks a value the blend
needs (`OutdoorEquipment.missing_inputs`: both heating capacities above 0, its heating mode's ratings and, when it
cools, its cooling capacity and ratings); rows add `unit_count` (models) or `indoor_unit_count` (outdoor units), an
indoor unit's served `zones`, and the heat pump plan's `findings` about the record.

- **Electric heaters** are one flat kind (`features/mechanical/electric_heaters/`), the **Electric Heater**
  (`ph_composer.mechanical.electric_heater`, `ehr_`, `schema_version` 1): the shared name, notes, datasheet links and
  source, `manufacturer` and `model`, and `percent_coverage`, the share of the heating load it covers (a fraction from
  0 to 1, default 1.0, honeybee-ph's). It has `ph_composer.mechanical.electric_heaters.list`, `.all` (also its
  snapshot section), `create`, `update`, `duplicate` and `delete` through `CatalogOperations`, one Undo step each, with
  the Ventilator's rules for names, guards and copies. A delete without `replacement_id` refuses `reference.in_use`
  while a Zone's `heater_ids` names it; with an id every Zone's list takes the replacement in its place (once, where
  the list holds it already), and with null the lists drop it. Rows add the served `zones` and `findings`
  (`mechanical.item_unserved`, `mechanical.zone_left_out`). Each Building Segment's coverages are added up beside its
  heat pump's ("Heating coverage", below).

- **Pumps** are one flat kind (`features/mechanical/pumps/`), the **Pump** (`ph_composer.mechanical.pump`, `pmp_`,
  `schema_version` 1), honeybee-ph's `PhSupportiveDevice`: the shared name, notes, datasheet links and source,
  `manufacturer` and `model`, `device_type` (4 heating circulation, 6 hot water circulation, 7 hot water storage load,
  10 other; default 6), `quantity` (1), `in_conditioned_space` (true), `norm_energy_demand_w` (W, default 0, the
  Grasshopper component's), `annual_period_operation_khrs` (kilohours a year, default 8.76), `ihg_utilization_factor`
  (0 to 1, default 1.0) and `ihg_usage_profile` (1 all year, 2 winter, 3 summer, 4 none; absent by default). An absent
  profile follows the type, as honeybee-ph re-seeds it and its Grasshopper component reads a blank one:
  `Pumps.ihg_usage_profile` gives the stored profile or the type's (`DEFAULT_IHG_USAGE_PROFILE`: 4 gives 2, 6 and 7
  give 4, 10 gives 1), and rows add the type's as `ihg_usage_profile_default`. Its operations are
  `ph_composer.mechanical.pumps.*`, as the Electric Heater's over `pump_ids`.

- **Fans** are one flat kind (`features/mechanical/fans/`), the **Fan** (`ph_composer.mechanical.fan`, `fan_`,
  `schema_version` 1), honeybee-ph's exhaust ventilator with an optional electric block: the shared name, notes,
  datasheet links and source, `manufacturer` and `model`, `exhaust_type` (`kitchen_hood`, `dryer`, `user_defined`;
  default `user_defined`), `quantity` (1), `exhaust_flow_rate_m3h` (m3/h, default 0), `annual_runtime_minutes`
  (minutes a year, default 0), `norm_energy_demand_w` (W; absent by default, and absent means no supportive device),
  `in_conditioned_space` (true) and `annual_period_operation_khrs` (kilohours a year; absent by default). An absent
  operation follows the runtime: `Fans.annual_period_operation_khrs` gives the stored one or
  `annual_runtime_minutes / 60,000`, and rows add the runtime's as `annual_period_operation_khrs_default`. Its
  operations are `ph_composer.mechanical.fans.*`, as the Pump's over `fan_ids`.
- **Photovoltaics** are one flat kind (`features/mechanical/photovoltaics/`), the photovoltaic **Array**
  (`ph_composer.mechanical.photovoltaic`, `pva_`, `schema_version` 1), honeybee-ph's `PhPhotovoltaicDevice`: the shared
  name, notes, datasheet links and source, `manufacturer` and `model`, and three values absent by default, each typed
  and never taken from the Model: `capacity_kw` (above 0, the nameplate rating), `annual_production_kwh` (0 or more,
  the yearly total before any factor) and `utilization_factor` (0 to 1, the share credited; a blank never stands for
  100%); and three choices: `location` (`on_site` or `off_site`), `onsite_method` (`entered` or `calculator`, METr's PV
  utilization calculator) and `offsite_kind` (`owned`, `community`, `virtual_ppa`, `recs`, or null until chosen). A new
  Array is on site with an entered factor, and a record with no `location` or `onsite_method`, as one stored before
  they existed, reads so (`Photovoltaics.location`, `.onsite_method`); the schema version stays 1. The choice that does
  not apply, and a factor METr works out, stay stored and are not read, so switching back keeps them.
  `Photovoltaics.export_name` gives the name it exports under, its name with its capacity and maker as Phius
  asks for the device's name (2024 Certification Guidebook, 1.4.4.14), "Roof south (8.4 kW, Maker)", or the name as
  typed when it holds "kW". An Array serves a Building Segment, not a Zone, and names none. Which Segment has it is
  the structured extension `ph_composer.mechanical.segment_photovoltaics` (schema version 1, required) on the Segment
  record (`features/mechanical/segment/photovoltaics.rb`): `{"array_ids": [...]}`, each a declared `many` reference to
  the Array kind, none twice; no payload is none. Only `SegmentPhotovoltaics.place` writes it, through
  `ph_composer.zones.stage_extension` in the action's own proposal, and it moves an Array: out of every other Segment
  whose list it understands, into the target, so the operations never put one Array in two Segments. A target Segment
  whose list this version does not understand refuses with that payload's code (`extension.invalid`,
  `extension.migration_required`, `extension.schema_unsupported`, `extension.unavailable`) and nothing is written. The
  operations are `ph_composer.mechanical.photovoltaics.list`, `.all` (also the snapshot section), `.create`, `.update`,
  `.duplicate`, `.delete` and `.assign`, each one Undo step. Create takes an optional `building_segment_id`: absent,
  the Model's default Segment (`ph_composer.zones.options.all`), or none while the Model has no Zone yet; null, none.
  Duplicate puts the copy in the original's Segment. Assign takes the Array and a Segment, or null for none. Delete
  takes it out of its Segment and deletes it in one proposal, so its declared reference never refuses. Deleting a
  Segment takes its list along and leaves its Arrays in none. A read row adds `export_name`, `credited_kwh`
  (production times an entered factor, null while either is blank and where METr works out the share credited), `building_segment_id` and `building_segment` (null for
  none), and the export plan's `findings` about the Array with `export_ready` and `export_blockers`. A Segment
  adopted from another Model brings its list, and its Arrays' ids resolve only where those Arrays exist.

**The blend.** `HeatPumps::Blend` (`features/mechanical/heat_pumps/blend.rb`) is the Phius Heat Pump Performance
Estimator's air-source arithmetic (v25.1.2), pure Ruby in its IP units: one row per outdoor model, its quantity the
sum of its outdoor units'; each row's share of cooling capacity at 95 °F and of heating capacity at 17 °F and 47 °F;
a COP pair weighted by the heating shares; an HSPF (an HSPF2 times 1.1236, to one decimal) derated for the 99%
heating design temperature and weighted by the cooling share, as the estimator does, giving one value to both COPs;
EER and SEER (EER2 times 1.0432 less 0.0018 and SEER2 times 1.047 less 0.0004, each to one decimal) weighted by the
cooling share, the weighted SEER derated for the 1% cooling design temperature by the branch the entered SEER picks;
an IEER weighted and not derated; each row's cooling COP the mean of its EER and derated SEER, or its IEER, over 3.412;
the blend's COPs the sums. The estimator's own expressions are kept, including its linear temperature terms. Fans
and pumps are left out, so the monthly mean temperatures give only the Climate Information (heating months and their
shares at or below 17 °F and 47 °F). `export` gives honeybee-ph's values: COPs at -8.333 °C and 8.333 °C, the heating coverage it is given (1.0 unless split, below),
and recirculation cooling, used when the blend cools, with the whole capacity in kW, airflow at 300 cfm per ton of
12 kBtu/h in m³/h, the weighted COP, `min_coil_temp` 12.0 °C, `single_speed` false and `flow_rate_variable` true, and the dehumidification
it is given (below).
`HeatPumpPlan` (`features/mechanical/heat_pump_plan.rb`) picks, for each exported Building Segment, the complete
outdoor models whose outdoor units have indoor units serving its Zones, blends them, and gives one pair per served
Zone the blend reaches, under the Segment's identifier `ph_composer_heat_pump_<12 hex of SHA-256 of its name>`. It
reads the climate as twelve monthly mean air temperatures and both design temperatures; without them every blend is
left out with `mechanical.hp_climate_missing`. Its findings: `mechanical.item_missing` (a Zone naming an indoor unit
not stored, blocking), `mechanical.hp_unit_unpaired` (an indoor unit serving no Zone, an outdoor unit with no indoor
unit serving one), `mechanical.zone_left_out`, `mechanical.item_across_segments` (on the outdoor unit),
`mechanical.hp_equipment_incomplete` (an outdoor model lacking a value, once; or a Segment whose models blend to no
heating COP) and `mechanical.hp_cooling_over_200kw` (cooling above 682 kBtu/h: exported as one system, which PHX
splits for WUFI-Passive). Each blend in the Blended result carries its `building_segment_id` and `heating_coverage`. `ph_composer.mechanical.heat_pumps.blended` (also the snapshot section
`ph_composer.mechanical.heat_pumps_blended`) answers the climate's state, each Segment's blend and every finding with
its `object_id`. The live reads take the climate from `ph_composer.climate.climate.get` and
`ph_composer.climate.design_temperatures.get`; the export from the Site export's projection.

**Heating coverage.** METr sums the space heating coverage of a Building Segment's devices and gives no results unless
it is 1. `HeatingCoverage` (`features/mechanical/heating_coverage.rb`, pure Ruby) works out one row per exported Segment
with a blend or an Electric Heater: the heaters' summed coverage, each heater once in each Segment it serves as PHX
keys one device; `automatic`, 1 less that sum and never below 0; `entered`; the heat pump's share, the entered one else
the automatic one, null when no blend exports; and the total. Shares are summed as the decimals entered and kept to
fifteen places, so 0.1 and 0.2 leave 0.7. PHX 1.61.9 to 1.61.25 write each share to METr unrounded, so the sum METr reads
is 1 to within a double's last place. Cooling coverage stays 1.0 whatever heaters serve the Segment. The entered share
is the structured extension `ph_composer.mechanical.segment_heat_pump` (schema version 1, required) on the Segment
record (`features/mechanical/segment/heat_pump.rb`): `heating_coverage`, 0 to 1 or null, beside the two dehumidification
fields (below) and nothing else, staged by
Zones' settings Save and read by `ph_composer.mechanical.segment_heat_pump.get`, null with none. It is apart from
`ph_composer.mechanical.segment` because the heat pump export claims it, and the Segment settings export, which claims
that one, requires the heat pump export. `mechanical.segment_heating_coverage`, which never blocks, names each Segment
whose total is not 1, and each whose heaters leave its heat pump nothing with no share entered. The Segment settings
export notes it, the preflight gives the same rows under that section, and the Blended result lists those of the
Segments it blends. A Segment with no heating device has no row.

**Dehumidification.** The same extension holds `dehumidification` (true or false) and `dehumidification_cop` (above 0 and at
most 20, METr's own limit, or null). Either may be left out of a payload and then reads its default, true and null, so a
payload stored before they existed stays understood; `heating_coverage` may not. Null exports 1.2, the COP Phius gives
latent cooling that comes with sensible cooling (Certification Guidebook v25.1.0, 1.4.2.5 and 1.4.4.13, and v3.2,
6.10.3). `HeatPumps::Dehumidification` (`features/mechanical/heat_pumps/dehumidification.rb`, pure Ruby) works out what a
blend exports: `used`, only where the blend cools and the switch is on; `annual_cop`, written even where it is off;
`cop_entered`; and `useful_heat_loss`, always false, since the heat pump rejects that heat outdoors. A blend that does not
cool never dehumidifies, because PHX reads a heat pump with any cooling part used as a cooling device. No finding is
raised for it or for a switch turned off.

PHX 1.61.25 writes the three to METr as `dehumC`, `dcopC` and `udhlC`, and to WUFI-Passive as `Dehumidification`,
`DehumdificationCOP` and `UsefullDehumidificationHeatLoss`. Neither format has a capacity or a coverage for it: each
mechanical system has one switch and one COP. A heat pump's own dehumidification usage (`uHWCVHD`, `UsedFor_Dehumidification`)
stays false, as it does in files WUFI-Passive saves with dehumidification on. PH-Composer has no other device that
dehumidifies, so no coverage is divided. Where PHX splits cooling of 200 kW and over for WUFI-Passive, each part
dehumidifies only if the original does, at its COP; METr is not split.

**Serves.** What serves a Zone is the structured extension `ph_composer.mechanical.zone_serves` (schema version 6)
on the Zone record, as Programs keeps a Zone's assignment ("Occupancy"): no record, id or reference target of its
own. Its payload holds one slot per family, `ventilator_id` (a `vnt_` id or null, a declared `one` reference to the
Ventilator kind) and, since schema version 2, `hot_water_system_id` (an `hws_` id or null, `one`), and since schema
version 3 `hp_indoor_unit_ids` (a list of `hiu_` ids, each once, `many`), and since schema version 4 `heater_ids` (a
list of `ehr_` ids, each once, `many`), and since schema version 5 `pump_ids` (a list of `pmp_` ids, each once,
`many`), and since schema version 6 `fan_ids` (a list of `fan_` ids, each once, `many`); a later family adds its slot and moves the version.
The validator takes a whole payload: every slot present, each id of its slot's kind or null, no other key. It is
`required`: the Ventilator export claims it (below), so a payload this version does not understand blocks the export.
A Zone served by nothing stores no payload or one whose every slot is empty; the reads answer both alike.

`ph_composer.mechanical.serves.assign` (targets `{reference, expected_values}`, `slot`, `item_id`, `replace`) and
`serves.clear` (targets and a `slot`, or every slot) read the Zones once through `ph_composer.zones.all`, check every
target before anything is staged (a changed slot refuses `target.changed`; an item that is not stored refuses
before staging) and hand each Zone's whole new payload to Zones' participant `ph_composer.zones.stage_extension`, so
each is one Undo step, Zones' write refusals pass through unchanged, and no mechanical code writes a Zone. A single
slot naming another item refuses `mechanical.slot_filled`, naming it, unless `replace`. Clear writes only a Zone
that stores a payload, and stages the emptied one; with `item_id` (and its `slot`) it takes only that item out of the
slot, which a list slot needs. Assign on a list slot adds the item beside those it holds and never refuses
`mechanical.slot_filled`. The payload travels with a copied Zone because it is part of the
record; the feature declares no transition contributor.

The declared references put each named item in the engine's incoming-reference scan. `ventilators.delete` without
`replacement_id` refuses `reference.in_use`, its message naming the Zones; with an id, every slot naming the item
takes the replacement, and with null each is emptied, staged through `stage_extension` in the delete's proposal and
handed to `propose_delete` as a `Records::ReferencePlan`, one Undo step. Only an understood payload is moved; any
other stays as stored, and the incoming check then reads it as "A Zone payload that names records" above says. A Zone this feature staged earlier in the same proposal
reads as staged, so the move builds from that write, and the plan projects every Zone the proposal rewrote. A Zone whose two occurrences share an id, a copy not yet
made independent, refuses the move as `target.ambiguous`. With an id or null, `ventilators.delete` also moves or
clears every other feature's record naming the Ventilator (a Ducting group's `ventilator_id`) through the registered
reference retargeters (`request.retarget_references`, "A definition delete handler"), whose plan joins Serves' in the
same proposal, as `hot_water_systems.delete` does; Mechanical names none of them. Every route through the engine, the
generic metadata routes included, refuses a slot naming no stored item as `reference.invalid`.

`serves.all` (the snapshot section `ph_composer.mechanical.serves`) and the bounded `serves.list` answer each Zone
occurrence with its `slots`, the `items` they name with their names, the stored payload's status and `findings`
(`{code, severity, message, blocks_export}`): `mechanical.zone_unventilated` (a Zone in a Building Segment with no
Ventilator, a warning), `mechanical.zone_no_hot_water` (one with no Hot Water System, a warning), `mechanical.zone_left_out` (a served Zone in no Building Segment, info; such a Zone is never
unventilated) and `mechanical.item_missing` (a slot naming an item not in the Model, which only a Zone record written
outside the engine, such as one pasted from another Model, can carry; an error that blocks export).
`ventilators.all` and `ventilators.list` rows gain `zones`, each Zone occurrence the item serves, and `findings`:
`mechanical.item_unserved` (a warning) and `mechanical.zone_left_out`. Each of these reads reads the Zones once
through `ph_composer.zones.all`. Serves rows also carry `building_segment`, the Segment's name or the name a Zone not
yet adopted carries.

`serves.ventilator_ids` reads the distinct `ventilator_id` slots in id order from the same Zone occurrences.
It includes shared occurrences and Zones in no Building Segment. The read uses the slots alone, so the result can
include ids missing from the Ventilator inventory.

**Airflow balance.** Each `ventilators.all` and `ventilators.list` row carries `balance`: `supply_m3h`,
`extract_m3h`, `imbalanced` and `missing`, worked out by the pure `Serves::Balance`
(`features/mechanical/serves/balance.rb`) over the Zones the export writes the Ventilator to: each served Zone once,
its first occurrence by path, none in no Building Segment. A Zone in Detailed airflows gives its Spaces' supply and extract sums from
`ph_composer.spaces.all`; a By Program Zone gives its Program's flow, `ventilation_m3h` on its
`ph_composer.programs.zones` row, as both supply and extract, which is what PHX writes for it; a Zone with no Spaces
exports no ventilation and adds nothing. `imbalanced` is supply and extract differing by more than a tenth of the
larger (the rule Spaces once applied per Zone, now per ventilator), compared to 6 decimal places of m³/h so a tenth
exactly is not. Both sums are null, with the reason in `missing`, while a By Program Zone's Program cannot work its
flow out, and while the Ventilator serves no Zone the export writes. Each read takes one Spaces read and one Programs
read for all its rows. A Spaces read that refuses leaves every balance null, and a Programs read that refuses leaves
null only a balance that needs a By Program flow, each with the refusal in `missing`; the Ventilators still read.

**By ventilator.** The Colour-by mode `ph_composer.mechanical.by_ventilator` (`features/mechanical/colour_modes.rb`,
`entity_kind` `zone`) gives one entry per row of `ph_composer.zones.occurrences`, which leaves Faces out, so an
unreadable Face record does not turn it off: each Zone occurrence whose slot names a Ventilator, coloured by it from
the spread ramp and labelled with its name; an unserved Zone gets no entry and stays uncoloured; a slot naming no
stored Ventilator is incomplete. The legend counts Zone occurrences. `ph_composer.mechanical.by_hot_water_system` is
the same mode over the `hot_water_system_id` slot.

**Locate.** A `ph_composer.mechanical.preflight` row about a stored item or a Zone carries `locate`, naming the view
command `ph_composer.mechanical.locate` (`features/mechanical/locate.rb`), which maps each item kind's id prefix to its
param: a Ventilator's `ventilator_ids`, a Hot Water System's `hot_water_system_ids`, a Heater's
`hot_water_heater_ids`, a Tank's `hot_water_tank_ids`, the heat pump outdoor models', outdoor units' and indoor units'
`hp_outdoor_equipment_ids`, `hp_outdoor_unit_ids` and `hp_indoor_unit_ids`, an Electric Heater's
`electric_heater_ids`, a Pump's `pump_ids`, a Fan's `fan_ids` and a photovoltaic Array's `photovoltaic_ids` open the
Mechanical tab on that table, narrowed to them, one
kind per request (two refuse `params.invalid`, since one table shows at a time); a Zone's `zones` open the Zones tab
with them checked. Rows for an unreadable record, a metadata problem and a refused
read carry none. The panel table that shows a kind accepts its param.

**The Mechanical tab** (`html/features/mechanical/`). One page header over a subtab per system and a pill row
(`html/pill_row.js`) picking one table of it; each family registers its system and tables in
`features/mechanical/systems.js`, and the system and table last shown are remembered as the `table_view` display
preference, never in the Model. Ventilation › Ventilators is the kit `Inventory`: Tag, the exported values, Serves
(chips opening the Zone picker, `features/mechanical/serves.js`, which assigns the newly checked Zones and then
clears those left unchecked, each one Undo step, and resends with `replace` after `mechanical.slot_filled`), supply
and extract from `balance`, then Manufacturer, Model and Notes, which its Columns menu hides; the two optional values
sit behind each row's disclosure (`features/mechanical/optional_values.js`). Electric efficiency is the
`electric_efficiency` quantity, Wh/m³ stored and W/cfm under IP, in both unit registries; the export report shows it
in its display units.

Every equipment table is one `EquipmentTable` (`features/mechanical/equipment_table.js`): the kit `Inventory` with Tag
pinned first, the family's columns, then Manufacturer, Model and Notes behind the Columns menu; New in the page header
(a form asking for the Tag and, for a kind that names a parent record, that record); Duplicate and Delete as row
actions in the shared form dialog; and Locate's narrowing by Tag. Hot Water › Systems, Heaters and Tanks
(`hot_water.js`, `hot_water_heaters.js`, `hot_water_tanks.js`) are three of them. A System row shows its Serves
chips, tap points, the Tags of the Heaters and Tanks naming it, its `piping_calc_method` with an info badge carrying
`mechanical.hot_water_method_mixed`, its fixtures (a choice applied in place, **User defined** through the form that asks
for its number, with a badge carrying `mechanical.hot_water_fixtures_not_exported`) and their effectiveness (editable
under **User defined** only), then any columns another feature contributes to the table's section through
`table_contributions` (piping's `Recirc.` temperature and hours, read only and muted at honeybee-ph's defaults), and
beneath the table each Building Segment's `mechanical.hot_water_pooled` note once. A System's delete offers clearing
only while no Heater or Tank names it (`ReplacementForm`'s `allowClear` as a function of the record). A Heater's
System is chosen in place, one guarded update; its Type is changed in the shared form dialog, which asks for the new
Type's efficiency values and sends one update with them, nulls for the old Type's and both guarded; the other
efficiency cells stay drawn but read only (the kit `Inventory`'s `readOnly`), so a typed edit or a paste across them
is refused whole. Coverage is stored as a fraction and shown and entered as a percentage through the panel's
`percent` quantity (a `scale` of 100 in either unit system), so its drafts, guards and readback stay in the stored
fraction. A Type change refused after the Type changed elsewhere keeps its typed values and the refusal and holds
Change Type until the user cancels. A Locate that reaches a table whose catalog is read empty answers at once that the
records are gone. A Tank's export slot is the row's `slot`, read only, amber with
the `mechanical.tank_unslotted` finding when null. A Tank's capacity is the `volume_l` quantity, litres stored and US
gallons under IP, in both unit registries.

Electric Heating › Heaters (`electric_heaters.js`) is another: Tag, coverage in percent through the same `percent`
quantity, the Serves chips with the Zone picker over the `heater_ids` list (a heater is added beside a Zone's others
and nothing is replaced; an unchecked Zone loses only this heater), then Manufacturer, Model and Notes; its delete
offers a replacement or clearing for the Zones it serves.

Pumps › Pumps (`pumps.js`) is another: Tag, Type (a choice of the four), Quantity, Power and Operation through the
`electric_power` (W) and `kilohours` (kh/yr) quantities, the same unit in SI and IP and read in the regional number
format (both unit registries carry them), In conditioned space, the Serves chips with the Zone picker over the `pump_ids` list, then
Manufacturer, Model and Notes. The utilization factor and usage profile sit behind each row's disclosure
(`optional_values.js`, which takes a choice field and a per-field default: the row action is pressed while a value
differs from its default); the profile's first choice, "From type (...)", is null and names the type's profile.

Fans › Fans (`fans.js`) is another: Tag, Type (a choice of the three), Quantity, Flow (the `airflow` quantity), Runtime
(the `annual_minutes` quantity, min/yr, the same in SI and IP), Power (`electric_power`, blank allowed and sent as
null), the Serves chips with the Zone picker over the `fan_ids` list, then Manufacturer, Model and Notes. In
conditioned space (a choice of Yes and No) and Operation (`kilohours`, blank allowed) sit behind each row's disclosure;
the Operation field's placeholder names the value the runtime gives (`optional_values.js` takes a unit field's
`placeholder(record)`).

Photovoltaics › Arrays (`photovoltaics.js`) is another: Tag, Building Segment, Capacity (the `electric_capacity`
quantity, kW in SI and IP), Annual production (`annual_energy`, kWh/yr in both), Location (On-site, Off-site),
Utilization, Utilization factor (`percent`), the three numbers blank allowed and sent as null, and Credited, the read
row's `credited_kwh`, read only; then Manufacturer, Model and Notes. Location and Utilization are each chosen in place
through one guarded update (`EquipmentTable.choose`): Utilization is the `onsite_method` on site (Enter a factor, PV
utilization calculator) and the `offsite_kind` off site (Owned by the project, Community, Virtual power purchase
agreement, Renewable energy certificates, with "Choose a kind" while it is null). A factor METr works out is muted and
read only, its typed value kept. Building Segment is a choice of the Model's Segments by name, and None, applied at once through
`photovoltaics.assign` with no guard; a refusal is a warning notice and the cell shows the Model's Segment again. A
production that is blank or 0, a blank entered factor and a blank capacity are amber with the row's finding, as is the
Segment cell for `pv_unassigned` and `pv_across_segments`, the Utilization cell for a missing off-site kind and for
`pv_utilization_method`, and the Location cell for `pv_offsite_core`. Delete is a plain confirmation: it names no replacement,
since the Array leaves its Segment in the same step. The header help on Annual production, Utilization factor and
Credited reaches the kit table through the Inventory's `header(th, field)`.

**Ventilator export.** `ph_composer.mechanical.export.ventilation` (section version 2, `features/mechanical/export.rb`)
requires the Zones section and claims `ph_composer.mechanical.zone_serves` on the Zone record (`entity_projections`),
as Programs claims its assignment. A payload is claimed once, so this section claims it for the whole feature: its
`projection` is every Zone once with its slots (`ExportZones`, `features/mechanical/export_zones.rb`), which each
other mechanical section requires this one to read. `VentilationPlan` (`features/mechanical/ventilation_plan.rb`) works the export out
in pure Ruby over each Zone once (its first occurrence by path) and the stored Ventilators: one record per
(Ventilator, exported Zone) pair, with id `<vnt id>_<zon id>`, the Ventilator's values and `user_data`, and the
identifiers derived from its id, `system_identifier` the Ventilator id and `unit_identifier` that id with `_unit`, so
every pair of one Ventilator carries equal values. The Python section
(`python/ph_composer_translation/mechanical_sections.py`, required for export) builds each pair's own
`PhVentilationSystem`, `sys_type` 1 and no ducts, holding a `Ventilator` with the record's values and `user_data`, and
attaches it to the Zone's Room with `set_ventilation_system`; honeybee-ph reloads one system for the shared
identifiers and PHX keys one device, deriving WUFI `<NoSummerBypass>` and METr `noSByP` from the Building Segment's
`summer_bypass_mode == always`. Its result rows (`ventilation`: the pair's ids, the Zone's name and the unit's
values) are what `conformance` reads back: each row's Room holds its system with those identifiers, `sys_type` 1 and
the unit's values, one Ventilator carries one identifier on every Room, and no Room holds a system the run did not
report. A record value out of range is a `RecordError`, so `object.unavailable` blocks the pair. The same plan answers
`ph_composer.mechanical.preflight`, after a blocking row for each unreadable Ventilator (`record.unreadable`), each
Ventilator metadata problem extraction refuses (`Export::MetadataCheck`, `user_data` passed through) and each
exported Zone whose Serves payload this version does not understand (the claim's `extension.*` code), each finding
with the code and object the export uses:
`mechanical.item_missing` blocks (the export refuses with it), `mechanical.item_unserved` and
`mechanical.zone_left_out` name a Ventilator the export leaves out or a Room it leaves out with its Zone,
`mechanical.item_across_segments` a Ventilator written to Zones in two Building Segments, each Segment's model
carrying the whole item, and `mechanical.zone_unventilated` a Zone written with no system. The export notes all but
the last, which the preflight alone reports and the run carries into the result. The report's
"Mechanical: Ventilators" section lists each exported Ventilator with the Zones it serves, its quantity,
efficiencies and summer bypass, "(not entered)" where the default stands, from the Python result, and one line of the `mechanical.item_unserved` findings.

**Hot water export.** `ph_composer.mechanical.export.hot_water` (section version 1,
`features/mechanical/hot_water_export.rb`) requires the Zones section and the Ventilator export, whose projection
gives the Zones. `HotWaterPlan` (`features/mechanical/hot_water_plan.rb`) works it out in pure Ruby: one record per
(Hot Water System, exported Zone) pair, id `<hws id>_<zon id>`, with `system_identifier` the System id, its name, tap
points, `piping_calc_method`, `fixture_effectiveness` and its value, each slot's Tank (or null) and the System's Heaters in name order, each Tank and
Heater under its own record's id with its values and `user_data`. A System's `user_data` is read without passing it
through, so the reader notes `export.metadata_omitted`. The Python section (`HotWaterSection`, required for export)
builds each pair's own `PhHotWaterSystem` with fresh tanks and heaters (the heater class by variant), sets
`number_tap_points`, writes no piping, and attaches it with `set_hot_water_system`. A `piping_calc_method` becomes
honeybee-ph's `piping_method`, the object `PhHwPipingMethodBuilder.from_calc_method` gives for it with honeybee-ph's
defaults for the method's own inputs, except the System's fixtures; a System with none writes no `piping_method`. PHX reads one method per Variant
and ignores Systems with none; when the rest disagree it falls back to its default, the floor method (4), which METr
gets as 3, so `HotWaterPlan` notes `mechanical.hot_water_method_mixed` on each served System of such a Building
Segment that sets a method, not blocking.

Fixtures (`HotWater::Fixtures`, `features/mechanical/hot_water/fixtures.rb`) are carried by methods 3 and 4 alone
(`PhHwPipingMethodCalculator`). PHX writes one setting per Variant: 1.0 for standard flow, 0.95 for low flow or the
user's number, and low flow where no method carries one or the Systems' methods differ in anything, their fixtures
included. So Systems of one method with different fixtures get `mechanical.hot_water_method_mixed` too, and each served
System whose choice is not what its Segment is written with gets `mechanical.hot_water_fixtures_not_exported`, not
blocking, naming what is written. A System with no choice exports as low flow, as every System did before the field
existed, and gets no finding; the report's "Mechanical: Hot water fixtures" section (`HotWaterReport`) lists each
Segment's setting from the Python result and says when it is the default, not a choice.

An electric Heater with an EF or UEF (`HotWater::EfficiencyRating`, `features/mechanical/hot_water/efficiency_rating.rb`)
is written as variant `user_defined`, honeybee-ph's `PhHvacHotWaterHeaterUserDefined`, as Phius asks (Certification
Guidebook v25.1.0, section 1.4.4.14): its `performance_ratio` is 1 over the EF, a tankless heater's UEF stands for its EF,
and an electric tank's EF is `2.4029 * UEF - 1.2844`, at most 0.96. Its `source_energy_factor` and `co2e_factor` are its
Building Segment's for grid electricity, as the certification export gives them (`ph_composer.certification.export.segments`,
which this section requires), since WUFI-Passive and METr store a user-defined heater's own. `rating` carries what was
entered. With no rating the Heater is written as `electric`, as before. Every Room of one System carries an equal system,
so a rated Heater whose System serves Segments with different electricity factors blocks,
`mechanical.hot_water_factors_differ`; the preflight leaves out of that comparison a Segment it cannot read, which Zones reports. The report's "Mechanical: Rated electric water heaters" section lists each one's
rating, EF, ratio and factors from the result's `rated_heaters`.

METr offers methods 1 and 3 only, and PHX writes it 3 for 2 and 4. Its result rows (`hot_water`) carry the pair's
ids, the Zone's name and Segment, the identifier, tap points as stored, the piping method and fixtures the system
carries, the System's own `fixture_choice`, the heater identifiers, its `rated_heaters`, each slot's tank identifier
and capacity, and `digest`, the SHA-256 of the system's `to_dict()` as translated, keys sorted. `conformance`
compares each reloaded Room's system with its own row, digest included, since honeybee-ph reloads two systems
sharing an identifier as the last one and would hide a difference; and no Room may hold a hot water system the run
did not report.

`ph_composer.mechanical.preflight` (`features/mechanical/preflight.rb`) is the one preflight the Ventilator export
names for the feature. It reads the Zones once and gives a blocking row for each exported Zone whose Serves payload
this version does not understand, then each family's rows from its own plan, under that family's `section`: for hot
water, a blocking row per unreadable System, Heater or Tank and per metadata problem extraction refuses (Heaters' and
Tanks' `user_data` passed through), then `mechanical.item_missing` (blocks), `mechanical.zone_no_hot_water`
(preflight only), `mechanical.item_unserved`, `mechanical.zone_left_out`, `mechanical.item_across_segments`,
`mechanical.tank_unslotted`, `mechanical.hot_water_factors_differ` (blocks) and `mechanical.hot_water_pooled`. The pooling message names at most five Systems.
An annual Heater with no performance ratio adds one `mechanical.hot_water_heater_incomplete` finding with a
Heater Locate target. The finding blocks preflight and extraction when its System serves an exported Zone.
The Heaters table reports the same incomplete equipment even while the System is unserved. The Python section
requires a positive ratio for every annual Heater it receives. A family's own read refusal gives one blocking
row under its section and leaves the other family's rows available.

The preflight and export report include one nonblocking `mechanical.fixture_route_allowances` finding per
System with recorded allowances. It gives the count and total length regardless of whether that System serves
exported Zones or has connected pipes. The Hot Water System pairs and Piping translation records exclude the
allowances. This keeps the authored pipe lengths as the sole contribution to HBJSON distribution piping.

**Heat pump export.** `ph_composer.mechanical.export.heat_pumps` (section version 2,
`features/mechanical/heat_pump_export.rb`) requires the Zones section, the Ventilator export (for the Zones), the
Electric Heater export (for the heaters' coverage) and Climate's `ph_composer.climate.export.site`, whose `projection` gives the monthly mean air temperatures and both
design temperatures (the Site section, below). It claims `ph_composer.mechanical.segment_heat_pump` on the Building
Segment kind. Its records are `HeatPumpPlan`'s
pairs: id `<identifier>_<zon id>`, `segment`, `system_identifier`, `display_name` `Heat pumps: <segment>` and the
blend's `export` values. It reads the outdoor models and units without passing `user_data` through, so each map is
left out with `export.metadata_omitted`. The Python section (`HeatPumpSection`, required for export) builds each
pair's own `PhHeatPumpRatedMonthly` with the blend's values, recirculation cooling and dehumidification, gives its four cooling
parameter sets identifiers `<identifier>_<name>`, and adds it with `add_heat_pump_system`. Its result rows
(`heat_pumps`) carry the pair's ids, the Zone's name, the Segment, the identifier, `percent_coverage`, the COPs, `cooling_used`,
`capacity_kw`, `flow_rate_m3_hr`, `annual_cop`, `dehumidification_used`, `dehumidification_cop`,
`dehumidification_cop_entered` and `digest`; `conformance` compares each reloaded Room's one heat pump
with its own row, digest included, and no Room may hold a heat pump the run did not report. The preflight adds the
heat pump rows under this section: a blocking row per unreadable outdoor model or unit and per metadata problem, then
the plan's findings; an outdoor model's, an outdoor unit's or an indoor unit's row carries `locate` with
`hp_outdoor_equipment_ids`, `hp_outdoor_unit_ids` or `hp_indoor_unit_ids`. Its `projection` is whether
each exported blend cools, by its Segment's name, and the heating coverage rows, which the Segment settings export
reads; the records and the projection come from one plan per export. Its report sections come from the Python result:
Mechanical: Space heating gives each Segment's heat pump, electric heater and total coverage, and Mechanical:
Dehumidification whether its heat pump dehumidifies and its COP, marked where it is Phius's default.

**Electric Heater export.** `ph_composer.mechanical.export.electric_heaters` (section version 1,
`features/mechanical/electric_heater_export.rb`) requires the Zones section and the Ventilator export (for the Zones).
Its records are `ElectricHeaterPlan`'s pairs, pure Ruby: one per (Electric Heater, exported Zone) whose `heater_ids`
names it, id `<ehr id>_<zon id>`, `identifier` the heater's id, `segment` the Zone's Building Segment, `display_name`
its Tag, `percent_coverage` and `user_data`; a Zone holding two heaters gives two pairs, and the pairs are its
`projection`. An exported Zone naming a heater that is not stored blocks with
`mechanical.item_missing`; a heater serving no Zone, a served Zone in no Building Segment and a heater on two Segments
are notes (`mechanical.item_unserved`, `zone_left_out`, `item_across_segments`). A served Zone with no Spaces needs no
finding: the pinned PHX reads a Room's heating systems, supportive devices and exhaust ventilators whether or not it has
Spaces. The Python section (`ElectricHeaterSection`, required for export) builds each pair's own
`PhHeatingDirectElectric` and adds every heater serving a Room with `add_heating_system`. Its result rows
(`electric_heaters`) carry the pair's ids, the Zone's name, the Segment, the identifier, the coverage and `digest`; honeybee-ph
reloads heating systems sharing an identifier by keeping the last, so `conformance` compares each reloaded Room's heater
with its own row's digest, and no Room may hold a heating system the run did not report. The preflight adds the heater
rows under this section: a blocking row per unreadable heater and per metadata problem, then the plan's findings, a
heater's carrying `locate` with `electric_heater_ids`.

**Pump export.** `ph_composer.mechanical.export.pumps` (section version 1, `features/mechanical/pump_export.rb`)
requires the Zones section and the Ventilator export (for the Zones). Its records are `PumpPlan`'s pairs, pure Ruby: one
per (Pump, exported Zone) whose `pump_ids` names it, id `<pmp id>_<zon id>`, `identifier` the pump's id, `display_name`
its Tag, its values under the record's names with the usage profile resolved, and `user_data`. It notes and blocks as
the Electric Heater export does. The Python section (`PumpSection`, required for export) builds each pair's own
`PhSupportiveDevice`, setting the usage profile after the type (honeybee-ph's type setter re-seeds it), and adds every
pump serving a Room with `add_supportive_device`. Its result rows (`pumps`) carry the pair's ids, the Zone's name, the
identifier, the values and `digest`; `conformance` compares each reloaded Room's pump with its own row's digest, and no
Room may hold a supportive device under a Pump id the run did not report (another section's supportive devices are not
its to check). The preflight adds the pump rows under this section, a pump's carrying `locate` with `pump_ids`.

**Fan export.** `ph_composer.mechanical.export.fans` (section version 1, `features/mechanical/fan_export.rb`) requires
the same sections as the Pump export. Its records are `FanPlan`'s pairs: one per (Fan, exported Zone) whose `fan_ids`
names it, id `<fan id>_<zon id>`, `identifier` the fan's id, `display_name` its Tag, its values under the record's
names, `norm_energy_demand_w` null when it has none, the operation resolved, and `user_data`. It notes and blocks as the
Pump export. The Python section (`FanSection`, required for export) builds each pair's own exhaust ventilator of the
class its type names (`ExhaustVentKitchenHood`, `ExhaustVentDryer`, `ExhaustVentUserDefined`), the flow divided by 3600
into m3/s, and, when the pair has power, a `PhSupportiveDevice` of type 10 under the same identifier with the quantity,
power, operation and in conditioned space (its utilization factor and usage profile the class's); it adds them with
`add_exhaust_vent_device` and `add_supportive_device`. honeybee-ph and PHX keep the two in separate collections, so the
shared identifier does not collide. Its result rows (`fans`) carry the pair's ids, the Zone's name, the identifier, the
exhaust values (flow in m3/s), the supportive device's (null without power), `digest` and `supportive_device_digest`;
`conformance` compares each reloaded Room's fan objects with its own row, a Room may hold a supportive device under a
Fan id only where its row has power, and no Room may hold a Fan-id object the run did not report. WUFI-Passive and METr
have no quantity on an exhaust device, so PHX writes a user-defined Fan's flow times its quantity. It writes one kitchen
hood and one dryer per Building Segment, each at the average flow of one unit weighted by quantity, named
`<name> (<quantity>)` when it stands for more than one; the target takes the yearly exhaust from its own usage pattern.

**Photovoltaic export.** `ph_composer.mechanical.export.photovoltaics` (section version 2,
`features/mechanical/photovoltaic_export.rb`) requires the Zones section and the Certification section, and claims
`ph_composer.mechanical.segment_photovoltaics` on the Building Segment kind, so Zones' section hands it the lists of
the Segments an exported Zone names. Its records are `PhotovoltaicPlan`'s (`features/mechanical/photovoltaic_plan.rb`,
pure Ruby, which the preflight and the reads share): one per Array that exactly one such Segment has, with a production
above 0 and its entered factor or off-site kind, id and `identifier` the Array's id, `zone_id` the Segment's exported
Zone with the lowest id, `building_segment_id`, `segment` (its name), `display_name` the export name, `capacity_kw` (0
when blank), `annual_production_kwh`, `utilization_factor` (the entered one, or 1.0 where METr works out the share
credited: the calculator, or off site), `location`, `onsite_method` (null off site), `offsite_kind` (null on site) and
`user_data`. PV serves the case and PHX makes one case per certified Segment, reading every Room's renewable devices with or
without Spaces, so one Room carries each Array. It notes `mechanical.pv_incomplete` (no production above 0, no factor
where it is entered, or no kind off site; left out), `mechanical.pv_capacity_missing` (still exported; METr gets no
array size) and `mechanical.pv_unassigned` (in no Segment with an exported Zone; left out), none blocking, and blocks on
`mechanical.pv_across_segments` (two such Segments name one Array, which would count twice) and
`mechanical.item_missing` (a Segment's list names an id that is not a stored Array). Two program checks read the
Segment's `category` and its program's `level` (`Certification::Program`; at export from the Certification section's
records, live from `Certification::Segment.read`, none where they cannot be read) and keep the Array in the export
(Phius Certification Guidebook v25.1.0, 1.4.4.14 and N-4.2): `mechanical.pv_offsite_core`, an off-site Array on a
CORE program, which credits on-site renewables only; and `mechanical.pv_utilization_method`, an on-site Array whose
method is not the calculator on CORE residential, or not an entered factor on CORE non-residential or ZERO. A program
of neither level asks for nothing. The preflight gives the same rows under this section from the live Model, each
about an Array carrying its `locate`. The Python section (`PhotovoltaicSection`, required for export) builds one
`PhPhotovoltaicDevice` per record, `array_size` the capacity in kW, `photovoltaic_renewable_energy` the production,
`utilization_factor` the factor, and `location_type`, `onsite_utilization_type` and `offsite_utilization_type` METr's
option numbers (location 1 on-site, 2 off-site; method 1 entered, 2 calculator; kind 1 owned, 2 community, 3 virtual
PPA, 4 RECs), the one of the last two that does not apply set to 1, because PHX writes an unset one differently to METr
and to WUFI-Passive. It adds it with `add_renewable_device`. Its result rows (`photovoltaics`) carry the record's ids,
the Zone's name, the Segment, the values, the three choices, the device's three option numbers and `digest`;
`conformance` compares each reloaded Room's device with its row, and no Room may hold an Array's device the run did not
report for that Room. PHX (1.61.23 or later) writes each as one METr Photovoltaic / RES device (`typeDev` 10) in its
Segment's case: `aSizePV`, `renEnPV`, `sUtilPV` and `sUtilPVro` from the three values (a blank capacity as `NaN`), and
`sitePV`, `suPV` and `ouPV` from the three option numbers; WUFI-Passive gets the same numbers as `SelectionLocation`,
`SelectionOnSiteUtilization` and `SelectionUtilization` with `OnsiteUtilization` the factor
(`tests/python/test_photovoltaics_phx_round_trip.py`, each location and method). The export report's Photovoltaics
section lists each Array by Segment with its capacity, production, location, utilization, factor and credited
production ("Worked out in METr" where METr credits it), and each Segment's production and, where every factor is
entered, credited totals.

**Building Segment mechanical settings.** Each Building Segment's mechanical settings are the structured extension
`ph_composer.mechanical.segment` (schema version 1, required) on the Segment record, staged by Zones' settings Save
like every settings section (`features/mechanical/segment/settings.rb`; EXTENSIBILITY, "Building Segment
settings"): `mechanical_cooling`, `mech_room_temp_c`, `summer_bypass_mode` (`none`, `temperature_controlled`,
`enthalpy_controlled`, `always`), `ventilation_system_ach` (0 or more, or null), `daytime_window_ach` and
`nighttime_window_ach` (0 or more), all six and nothing else. `summer_bypass_mode` keeps honeybee-ph's name; it is the
summer heat recovery mode, `always` meaning never bypassed (PHX 1.61.28 derives WUFI `NoSummerBypass` and METr
`noSByP` as true for `always` and false otherwise), and the panel labels it **Summer heat recovery**. A Segment with none, or one this version does not
understand, reads honeybee-ph's defaults (`false`, 20.0, `always`, null, 0.0, 0.0), which
`ph_composer.mechanical.segment.get` answers. The switch is entered, never worked out from the heat pumps.
`ph_composer.mechanical.export.segments` (section version 1, `features/mechanical/segment_export.rb`) claims the
namespace on the Building Segment kind and requires the Zones section and the heat pump export: one record per
exported Segment record in export identifier order, `{id, export_identifier, name}` and the six values, defaults
written out. Where a Segment's switch is on and its exported blend has no recirculation cooling (no blend counts as
none), or off and its blend cools, it notes `mechanical.segment_cooling_mismatch`, which never blocks, and it notes
`mechanical.segment_heating_coverage` ("Heating coverage", above); the preflight
gives the same rows under this section from the live plan. The Python section (`MechanicalSegmentSection`,
`mechanical_segment_sections.py`, required for export) attaches at `SEGMENT` and sets
`set_points.mechanical_cooling`, `mech_room_temp` and the four `summer_ventilation` values on the shared
`BldgSegment` in place; it never sets `set_points.winter` or `.summer`, which Programs writes, nor honeybee-ph's
other seven summer ventilation values, which keep their defaults. Its result rows (`building_segments`) carry the
export identifier and the six values as honeybee-ph holds them, and `conformance` reads them back from every reloaded
Building Segment. PHX 1.59.4 copies all of them to the Variant's building data; its WUFI XML and METr writers carry
the room temperature and the bypass mode and not mechanical cooling
(`tests/python/test_mechanical_segment_phx_round_trip.py`).

## Hot water piping

`ph_composer.piping` (`features/piping/`) requires Mechanical, which owns the Hot Water System its pipes export into,
and Zones, and installs after Mechanical. Nothing under `features/mechanical/` or `html/features/mechanical/` names it
(`tests/ruby/piping_dependency_test.rb`); Mechanical's own words for piping, such as `piping_calc_method`, stay. Codes are
under the noun `piping` (`features/piping/codes.rb`).

- **Pipe Type** (`ph_composer.piping.pipe_type`, `ppt_`, `schema_version` 1, `features/piping/type/`), a Model-owned
  definition stored by `DictionaryStore` in the Model dictionary `ph_composer.records.ph_composer.piping.pipe_type`:
  the shared name (shown as Tag), notes, datasheet links and source; `material` (honeybee-ph's 1 to 8: Copper M,
  Copper L, Copper K, CPVC CTS SDR, CPVC Sch 40, PEX, PE, PEX CTS SDR; default 2); `diameter_mm` (one of the eight
  nominal sizes stored as the inch size times 25.4: 9.525, 12.7, 15.875, 19.05, 25.4, 31.75, 38.1, 50.8; default
  12.7, the 1/2 in size); `insulation_thickness_mm` (at least 0, default 12.7); `insulation_conductivity_w_mk`
  (W/(m K), above 0, or absent; default 0.04); `insulation_reflective` (default true); `insulation_quality` (1 None, 2
  Moderate, 3 Good; default 1); and `color`, stored only once authored, read as a ramp colour by id until then, as a
  Thermal Bridge Type's. A pipe's role, water temperature and daily hours are not on the type. It names no Edge, group
  or run, and it is not a library kind.

`ph_composer.piping.pipe_types.create`, `update`, `duplicate` and `delete` are one Undo step each, through
Mechanical's `CatalogOperations`, as a flat equipment catalog's are: names are unique, `update` is guarded by
`expected_values` and a null removes an optional value, `duplicate` gives a new id, the source `derived` and a copy of
the `user_data`, and `delete` is the engine's guarded delete. `delete` takes `replacement_id`, another existing type
or null, which refuses `params.invalid` when it names the type itself. `pipe_types.list` and `pipe_types.all` (also
the snapshot section `ph_composer.piping.pipe_types`) answer each record's view with `display.color` (its `color`,
else its `assigned_color`: the first colour of `ColourBy::Palette::RAMP`, the shared categorical ramp, that no Pipe
Type draws in or would return to, set by `create` and `duplicate`; a null `color` returns to it),
`export_ready` and `export_blockers`: `piping.insulation_conductivity_missing` for a type with insulation above 0 mm
and no conductivity, which blocks the export only of a pipe that uses it; a bare pipe needs no conductivity. Its
`user_data` is written with `ph_composer.records.update_metadata`; the export leaves a Pipe Type's map out, since each
pipe segment carries its pipe's.

- **Piping group** (reference target `ph_composer.piping.group`, `features/piping/group/`): the record in the
  storage table on a SketchUp Group, its occurrence reference `{group_id, group_path}` (root-to-Group persistent ids).
  Membership is the direct parent: an Edge is a pipe only when its parent Group carries this record, so an Edge in a
  plain Group inside a Piping group is not one. A Piping group sits at the Model root or in plain Groups (Q13):
  `groups.link`, `groups.unlink`, `pipes.assign` and `pipes.clear` refuse `piping.group_in_zone` where
  `ph_composer.zones.containment` says a Zone holds the group, and `piping.group_nested` inside another Piping group.
  A Pipe Type or Hot Water System delete still rewrites a group a Zone holds, so no reference is left dangling.
  `groups.make` (`LineGroups::GroupOperations.make`) takes `edge_paths`, root-to-Edge paths of loose lines, and an
  existing System, and wraps the lines in a new Group in their own collection with a new record, in one Undo step;
  the lines keep their persistent ids and dictionaries and the edit path stays. The Group is named the first free
  "Piping group N" among the Piping groups (`Records::Names.numbered`). Each Face whose Edges, every loop's, are all
  among the lines (`LineGroups::Make.closed_faces`) is erased in the same step; the result gives `group_id`, `name`
  and `removed_faces`. It refuses, writing nothing:
  `target.wrong_kind` for a path naming no Edge or an Edge bounding a Face with an Edge outside the lines, `target.wrong_hierarchy` for lines in
  two collections or in a Group another feature claims, `target.edit_path_changed` for lines outside the open
  context, `piping.group_nested` inside a Piping group, `piping.group_in_zone` where a Zone holds an Edge's own path,
  the path's write refusal (a component, a locked or shared Group) and `gesture.too_large` above the pipe gesture
  limit. SketchUp deletes a Group left empty at commit, so no operation makes an empty one
  (context/SKETCHUP_HOST_BEHAVIOR.md, "Making a line group"). `pipes.selection` and `pipes.selection_all` give
  `make_refusal`, the same rule over the selection, null when every selected line's path can be made. `groups.all` and the bounded `groups.list` give every occurrence
  in path order with `values`, `pipe_count` (Edges directly inside with a pipe record), `copied`, `findings` (the two
  placement codes) and `write_refusal`, the refusal `groups.link` meets in its order: nested, the path's own (a
  component, a locked or shared step), then in a Zone. No Model-level registry lists groups or pipes (Q1).
- **Pipe** (reference target `ph_composer.piping.pipe`, `features/piping/assignment/`): the assignment on an Edge,
  occurrence reference `{group_path, entity_path, entity_id}` with `entity_path` root-to-Edge. `role` is `trunk`,
  `branch`, `twig` or `recirculation`; a trunk carries `multiplier` (integer at least 1, default 1) and
  `demand_recirculation` (default false), a recirculation pipe `water_temp_c` (0 to 100 from P4-13c, default 60) and `daily_period` (hours,
  0 to 24, default 24), a branch neither, and a twig optional `tap_name` (absent when unset; whitespace-collapsed and
  never blank when stored; null or blank clears it on write). Required role values (`ROLE_VALUES`) are required for
  that role and absent for the others; a value another role does not take refuses `params.invalid`, and reassigning a
  role drops the old role's values. `pipes.assign` and `pipes.clear` take at most 250 explicit Edges and refuse as a
  whole for a stale target, an Edge outside a Piping group (`piping.outside_group`), a misplaced group, a locked or
  shared step or one Edge too many (`gesture.too_large`), one Undo step each. `pipes.set_tap` sets or clears `tap_name`
  on up to 250 explicit twig `edge_paths` in one Undo step without changing their Pipe Type, id or metadata, refusing
  `target.wrong_kind` for an unassigned or non-twig Edge. `pipes.clear` refuses `reference.in_use` while a record names
  a removed `ppe_` id no Edge the command leaves keeps, a record of another schema version included. `pipes.selection`
  (bounded), `pipes.selection_all` and its snapshot section `ph_composer.piping.pipes.selected` read the native
  selection under the active path, each Edge with its group and System, values, `copied` and `write_refusal`;
  anything not an Edge is listed as ignored. `pipe_types.delete` with `replacement_id` rewrites every pipe naming the
  type, with null nulls its `pipe_type_id`, in the delete's proposal; a stale `expected_values` refuses
  `target.changed` before any pipe is planned, and a pipe the rewrite cannot reach (outside a Piping group, locked or
  shared) refuses the whole delete as `reference.in_use`. A Hot Water System delete with an id or null moves or
  clears the Piping groups naming it through piping's retargeter
  `ph_composer.piping.groups.retarget_hot_water_system`.
- **Runs and the tree** (`features/piping/runs/`, pure Ruby over detached facts; the live walk in
  `features/piping/scan/`). Runs are derived, never stored. The core chain rule (`core/edge_runs.rb`) joins pipes of
  one group occurrence, role, Pipe Type and structural role values (excluding optional `tap_name`, so naming a twig
  never splits a run or changes its identifier) where they share a vertex (a whole float compared as its integer); a run
  ends at a free end or a vertex where its own pipes do not number two, so a branch passing a trunk tee is one branch
  and a trunk changing type or multiplier is two. A branch's parent is the trunk run of its group occurrence sharing a
  vertex with it, a twig's the branch run; of two, the one whose identifier sorts first. A tree lives in one Piping
  group. A run's `identifier` is `pipe_` and 16 hex digits of the digest of its container path, role, type, structural
  role values and micrometre-rounded points; a pipe's segment identifier is `pipe_seg_` and 16 hex digits of its Edge
  path and sorted endpoints, so a split Edge, which shares its assignment id, is two segments. When a twig run's pipes
  carry one non-blank `tap_name`, the run takes it silently; when two or more distinct non-blank names appear, the run
  takes the first in canonical run order and raises the warning `piping.tap_name_mixed`. `display_name` is the Piping
  group's name (runs of white space as one space), followed for a named twig by `<tap_name> T`, for a branch whose sole
  served twig (`child.parent == branch.identifier`) is named by `<tap_name>`, and otherwise by the role word and a
  number, as "Unit A Trunk 1" (or "Trunk 1" in a group with no name). Counters per group name and role or tap name,
  compared by `Records::Names.key`, ensure no two runs in the Model share a `display_name` (duplicates take `2`, as
  "Unit A Kitchen sink 2 T" and "Unit A Kitchen sink 2"). The pinned PHX writes it whole as METr's `n` and
  WUFI-Passive's `Name`, and lists trunks in its order. Schedule order
  is System, group path, role, smallest point. Lengths are drawn length; a trunk's multiplier is never applied.
- **Recirculation per Hot Water System** (`runs/recirculation.rb`): honeybee-ph's `recirc_temp` and `recirc_hours`
  copied step for step, so the values equal the export's after reload: each recirculation run is one element, its
  temperature and hours the length-weighted means of its pipes'; the System's are the length-weighted means of its
  runs', the hours rounded to the nearest whole hour with a half up, after rounding to six decimals, 60.0 and 24 with no
  recirculation pipe (`from_piping` false). Segment lengths are ladybug-geometry's magnitude and every sum is exact and
  rounded once, as Python's `math.fsum`, so neither the order nor the grouping of runs changes the hours: 24 h pipes
  give 24 however they are split.
- **The schedule** `ph_composer.piping.schedule` (bounded, `limit`, `cursor` and `compact`; refuses `record.unreadable` and
  `validation.failed` for an unreadable Pipe Type or Hot Water System) walks the Model once, with no snapshot section,
  and answers one page of runs, each with `hot_water_system_id` and name, `group`, `role`, `parent` and `parent_name`,
  `pipe_type_id` and name, `length_m`, `line_count`, `values`, `closed`, `edge_paths`, `shared` and `findings`; beside
  lines and findings; beside them `totals` (`by_role`, run and line counts, distribution and recirculation length),
  `systems` (every Hot Water System's `distribution_length_m` by role and its recirculation sum), `types` (every Pipe
  Type's `used_length_m` and line count) and the first 50 `unreadable` records with `unreadable_total`. Names from a
  user's text (`display_name`, `group.name`, `values.tap_name`, etc.) and finding messages are cut and named in
  `truncated`. With `compact`, a run leaves out `edge_paths` and each finding its `locate`, giving `edge_count` and the
  run's `index`, the `systems`, `types` and `unreadable` rows are left out with `system_count` and `type_count`, and
  every page fits one agent reply; `ph_composer.piping.schedule.details` pages those rows (`part`) and
  `ph_composer.piping.runs.members` one run's pipes, or one finding's. A pipe or group record that cannot be read, or
  fails its schema (a `water_temp_c` outside 0 to 100 or a blank `tap_name` included), is an `unreadable` row
  (`record.unreadable`), never a raise, and blocks export. `ph_composer.piping.systems` answers the `systems` rows
  alone and is the snapshot section `ph_composer.piping.piping_systems`; `pipe_types.list` and `pipe_types.all` add
  `used_length_m`. Both walk without Zones' containment, so an unreadable Zone record does not refuse them.
- **Findings** on a run, each `{code, message, blocks_export, locate: {edge_paths}}`: blocking
  `piping.type_missing` (no or a deleted Pipe Type), `piping.group_unlinked` (no or a deleted System),
  `piping.group_in_zone`, `piping.insulation_conductivity_missing`, `piping.branch_unconnected` and
  `piping.twig_unconnected` (a twig touching only a trunk included); warnings `piping.trunk_without_branches`,
  `piping.parent_ambiguous`, `piping.tap_name_mixed` and `piping.shared_definition`.
- **`ph_composer.piping.runs.locate`** (view command) takes one run's or finding's `edge_paths` (at most 10,000, one
  group occurrence, else `params.invalid`; a path not ending at a pipe in a Piping group refuses `target.wrong_kind`),
  refuses `piping.hidden` for a hidden pipe, Group or tag, opens the group
  through `ph_composer.context.open`, selects the pipes and frames them by world points.
- **The panel's read** `ph_composer.piping.schedule.all` answers the whole schedule unbounded (`prefer` names
  `schedule`): every run, the totals, the `systems` and `types` rows and every unreadable record, uncut.
- **Colour-by modes** (`features/piping/colour_modes.rb`) `ph_composer.piping.by_role` ("Pipe role", fixed colours per
  role in role order) and `ph_composer.piping.by_type` ("Pipe Type", each type's `display.color`; a missing type is
  `Missing type`, incomplete): `entity_kind` `edge`, stroke 5 px as thermal bridges', one entry per readable pipe
  occurrence with the Edge as `entity` and its world segment in `derived`; the `figure` is the drawn length, so a
  role's legend row equals the schedule's `totals.by_role` length. A line with no assignment, or one whose record
  cannot be read, draws nothing.
- **The pipe tool** (`features/piping/pipe_tool.rb`, the thermal-bridge edge tool's shape, P3b-07's rules):
  `pipe_tool.choose` (view command) takes `pipe_type_id`, `role` and the role's values as `pipes.assign` does (another
  role's value refuses `params.invalid`; a missing type `target.not_found`), arms the tool and leases Colour by pipe
  role; `pipe_tool.stop` ends it; `pipe_tool.state` and the snapshot section `ph_composer.piping.pipe_tool` read
  `{active, pipe_type_id, role, values, gesture_limit}`. A pick reads the Edge's path by the selection's rule (an Edge
  outside a Piping group or behind a write refusal refuses the gesture with its reason); type, role, values and
  revision freeze at button-down; collection stops one past the limit; release sends one `pipes.assign` through
  `API.invoke`, one Undo step; Escape, deactivation, suspension, a lost release and an edit-path change cancel and
  write nothing. Menu items `pipe_tool.arm_menu` (re-arms with the last choice) and `pipe_tool.stop_menu` sit under
  "Hot water piping".

## ERV ducting

`ph_composer.ducting` (`features/ducting/`) requires Mechanical, which owns the Ventilator its ducts export into, and
Zones, and installs last. Nothing under Mechanical's or Piping's folders, Ruby or panel, names it, and nothing under
its own names Piping (`tests/ruby/ducting_dependency_test.rb`). Codes are under the noun `ducting`
(`features/ducting/codes.rb`).

- **Duct Type** (`ph_composer.ducting.duct_type`, `dct_`, `schema_version` 1, `features/ducting/type/`), a Model-owned
  definition stored by `DictionaryStore` in the Model dictionary `ph_composer.records.ph_composer.ducting.duct_type`:
  the shared name (shown as Tag), notes, datasheet links and source; `shape`, `round` (the default) or `rectangular`;
  the shape's dimensions in mm, above 0: `diameter_mm` for a round type (default 160) or `width_mm` and `height_mm`
  for a rectangular one (no default); `insulation_thickness_mm` (at least 0, default 25.4);
  `insulation_conductivity_w_mk` (W/(m K), above 0, or absent; default 0.04); `insulation_reflective` (default
  true); and `color`, stored only once authored, read as a ramp colour by id until then. The defaults are
  honeybee-ph's duct segment's. A shape's dimensions are required and the other shape's absent: the kind refuses
  any other stored record, and `create` and `update` refuse such values `params.invalid` before writing. An
  `update` that changes `shape` removes the old shape's dimensions in the same write and must give the new
  shape's. A duct's direction and length are not on the type. It names no Edge, group or run, and it is not a
  library kind.

`ph_composer.ducting.duct_types.create`, `update`, `duplicate` and `delete` are one Undo step each, through
Mechanical's `CatalogOperations`, with Mechanical's catalog param shapes: names are unique, `update` is guarded by
`expected_values` (a stale value refuses `target.changed` before the shape is checked) and a null removes an optional
value, `duplicate` gives a new id, the source `derived` and a copy of the `user_data`, and `delete` is the engine's
guarded delete. `delete` takes `replacement_id`, another existing type or null, which refuses `params.invalid` when
it names the type itself. `duct_types.list` and `duct_types.all` (also the snapshot section
`ph_composer.ducting.duct_types`) answer each record's view with `display.color` (as a Pipe Type's, from `color` or
`assigned_color`), `export_ready` and
`export_blockers`: `ducting.insulation_conductivity_missing` for a type with insulation above 0 mm and no
conductivity, which blocks the export only of a duct that uses it; a bare duct needs no conductivity. Its
`user_data` is written with `ph_composer.records.update_metadata` and kept in the Model.

Ducting groups and ducts stand on the foundation's line-group layer (`context/EXTENSIBILITY.md`, "Line groups") with
ducting's spec (`features/ducting/line_group.rb`), so their targets, writes, group operations, clear, type rewrite,
walk and selection rows follow Piping groups' and pipes' rules (see "Hot water piping") with these differences.

- **Ducting group** (reference target `ph_composer.ducting.group`, `features/ducting/group/`): the record in the
  storage table on a SketchUp Group, occurrence reference `{group_id, group_path}`. Membership is the direct parent;
  a Ducting group sits at the Model root or in plain Groups (Q5): `groups.link`, `groups.unlink`, `ducts.assign` and
  `ducts.clear` refuse `ducting.group_in_zone` where `ph_composer.zones.containment` says a Zone holds it, and
  `ducting.group_nested` inside another Ducting group; a Duct Type delete still rewrites a duct, and a Ventilator
  delete a group, that a Zone holds. `groups.make` takes `edge_paths` and an existing Ventilator and wraps the loose
  lines in a new group where they are drawn, in one Undo step, by piping's rule and refusals with the `ducting`
  codes; `ducts.selection` and `ducts.selection_all` give `make_refusal`. A pasted copy keeps its Ventilator. `groups.all` and the bounded `groups.list` give
  every occurrence in path order with `values` (`ventilator_id`), `duct_count`, `copied`, `findings` and
  `write_refusal`.
- **Duct** (reference target `ph_composer.ducting.duct`, `features/ducting/assignment/`): the assignment on an Edge,
  occurrence reference `{group_path, entity_path, entity_id}`. `direction` is `outdoor_air` or `exhaust_air` and
  `quantity` an integer at least 1. `ducts.assign` takes any of `duct_type_id`, `direction` and `quantity`: an Edge
  already assigned keeps what it is not given, and an Edge with none needs a type and a direction, refusing
  `params.invalid` otherwise, and takes quantity 1, so a stored duct always has a direction. `ducts.assign` and
  `ducts.clear` take at most 250 explicit Edges and refuse as a whole for a stale target, an Edge outside a Ducting
  group (`ducting.outside_group`), a misplaced group, a locked or shared step or one Edge too many
  (`gesture.too_large`), one Undo step each. `ducts.selection` (bounded), `ducts.selection_all` and its snapshot
  section `ph_composer.ducting.ducts.selected` read the native selection under the active path, each Edge with its
  group and Ventilator, values, `copied` and `write_refusal`. `duct_types.delete` with `replacement_id` rewrites
  every duct naming the type, with null nulls its `duct_type_id`, in the delete's proposal; a duct the rewrite cannot
  reach refuses the whole delete as `reference.in_use`. A Ventilator delete with an id or null moves or clears the
  Ducting groups naming it through ducting's retargeter `ph_composer.ducting.groups.retarget_ventilator`; a group
  whose record fails its schema but still names it, in its link or in a readable extension envelope, strands every
  delete as `reference.in_use` (where the retargeter, which a delete with a replacement or null runs, cannot rewrite
  a group because its record fails its schema, its refusal says to repair the record; a group it does not match, one
  naming the id only in a malformed link or an envelope, refuses through the engine's reference scan), so
  `ph_composer.ducting.ventilators` lists such groups apart from the linked ones (`blocking_group_names`), from the
  same one walk as its lengths, and the Delete offers no choice while any remains. A duct's
  `quantity` is at most 10,000 (P4-14d), so a length times it stays finite; a stored record above it is unreadable.
- **Runs** (`features/ducting/runs.rb`, `findings.rb`, `schedule.rb`, pure Ruby over detached facts; the live read in
  `scan.rb` over the layer's `Scan.edges`). Runs are derived, never stored. A run is every duct of one Ducting group
  occurrence with one direction, Duct Type and quantity, whether they touch or not: the chain rule is not used, since
  only the sum matters. Its `identifier` is `duct_` and 16 hex digits of the digest of its container path, direction,
  type, quantity and each duct's sorted micrometre endpoints; a duct's segment identifier is `duct_seg_` and 16 hex
  digits of its Edge path and sorted endpoints, so a split Edge is two segments. `display_name` is the direction word
  and a counter per Ventilator and direction ("Outdoor air 1"); schedule order is Ventilator id, group path,
  direction, smallest point. A run row's `length_m` is drawn length beside its `quantity`; every total, a
  Ventilator's two lengths and a Duct Type's used length apply the quantity, as the export writes a run of quantity N
  as N elements.
- **The schedule** `ph_composer.ducting.schedule` (bounded, `limit`, `cursor` and `compact`; it refuses
  `record.unreadable` and `validation.failed` for an unreadable Duct Type or Ventilator, and Mechanical's Serves
  refusals) walks the Model once, with no snapshot section, and answers one page of runs, each with `direction`,
  `ventilator_id` and name, `group`, `duct_type_id` and name, `length_m`, `quantity`, `line_count`, `edge_paths`,
  `shared` and `findings`; beside them `totals` (`by_direction`, run and line counts, length), `ventilators` (every
  Ventilator's `outdoor_air_length_m` and `exhaust_air_length_m` and its `findings`), `types` (every Duct Type's
  `used_length_m` and line count) and the first 50 `unreadable` records with `unreadable_total`, as piping's: names
  and messages cut, `compact` leaving out the paths and lists, `ph_composer.ducting.schedule.details` paging the
  `ventilators`, `types` and `unreadable` rows and `ph_composer.ducting.runs.members` one run's ducts. A duct or group
  record that cannot be read, or fails its schema, a duct with no direction included, is an `unreadable` row
  (`record.unreadable`), never a raise, and blocks export. A stored Ventilator counts as served if any Zone
  occurrence names it in `ph_composer.mechanical.serves.ventilator_ids`, including shared occurrences and Zones in
  no Building Segment. `ph_composer.ducting.ventilators` answers the `ventilators` rows without findings and is
  the snapshot section `ph_composer.ducting.ducting_ventilators`; `duct_types.list` and
  `duct_types.all` add `used_length_m`. Both walk without Zones' containment or Mechanical's read.
- **Findings.** On a run, each `{code, message, blocks_export, locate: {edge_paths}}`: blocking
  `ducting.type_missing` (no or a deleted Duct Type), `ducting.group_unlinked` (no or a deleted Ventilator),
  `ducting.group_in_zone` and `ducting.insulation_conductivity_missing`; the warning `ducting.shared_definition`. On
  a `ventilators` row, the warning `ducting.run_missing` for a Ventilator that serves a Zone and has no Outdoor air or
  no Exhaust air run, its `locate` `{name: "ph_composer.mechanical.locate", params: {ventilator_ids}}`; a Ventilator
  serving no Zone has Mechanical's `mechanical.item_unserved` instead.
- **`ph_composer.ducting.runs.locate`** (view command), as piping's: one run's or finding's `edge_paths` in one group
  occurrence, refusing `ducting.hidden` for a hidden duct, Group or tag.
- **The panel's read** `ph_composer.ducting.schedule.all` answers the whole schedule unbounded (`prefer` names
  `schedule`): every run, the totals, the `ventilators` and `types` rows and every unreadable record, uncut.
- **Colour-by modes** (`features/ducting/colour_modes.rb`) `ph_composer.ducting.by_direction` ("Duct direction",
  fixed colours, Outdoor air then Exhaust air) and `ph_composer.ducting.by_type` ("Duct Type", each type's
  `display.color`; a missing or unset type is `Missing type`, incomplete), as piping's on the shared
  `LineGroups::ColourModes`, except that the `figure` is each duct's length times its quantity, so a direction's
  legend row equals `totals.by_direction` and a type's its `used_length_m`.
- **The Ventilators columns.** Ducting contributes `Outdoor air duct` and `Exhaust air duct` to Mechanical's
  Ventilators table through `table_contributions` (`html/features/ducting/ventilator_columns.js`), read only, from
  `ducting_ventilators`; a length of 0 shows a dash.
- **Export** `ph_composer.ducting.export.ducting` (`export.rb`, the pure `extraction.rb`; see "Translation sections and
  artifacts") and its preflight `ph_composer.ducting.export_preflight`: the export's findings, a run's with
  `runs.locate` params and a Ventilator's (`ducting.run_missing`, `ducting.ventilator_unexported`) with Mechanical's
  Locate, each unreadable record and each metadata refusal. `ducting.ventilator_unexported`, a warning, names a
  Ventilator whose Ducting groups hold ducts and which no exported Zone names, so its ducts go nowhere.

## This computer's settings file

Settings that belong to the computer and not to a Model, and that every SketchUp version must read,
live in one JSON file kept by `shell/computer_settings.rb` (placement and write rules in
[TECH_STACK](TECH_STACK.md#this-computers-settings-file)):

```
{ "schema_version": 1, "sections": { "<feature id>": { ... } } }
```

A feature owns the section under its own id and validates it on every read. `ComputerSettings.read`
answers `{}` for an absent section or file. It raises `ComputerSettings::Refused` with a `reason`:
`unavailable` (Windows names no usable roaming application data folder), `unreadable`, `later_version`, `too_large` or `unwritable`. Its message
never holds a path. A file that is unreadable or from a later version is left as stored: reads and
writes both refuse. The owning feature maps the reason to its own code.

Climate's section, `ph_composer.climate`, is `{ "folders": [ { "id", "name", "location" } ],
"last_dataset_id": string or null }`. `id` is `climate_folder_` and twelve alphanumerics, `name` the
dataset name (1 to 120 characters), `location` the folder's absolute path. A `last_dataset_id` naming
no listed folder reads as null. A section that fails validation reads as
`climate.settings_unreadable` and is never replaced. `location` never leaves the section: the
`ph_composer.climate.folders.*` operations answer `display_location` instead, `~/` and the rest under
the home folder, the volume's name and the rest under `/Volumes/`, and otherwise `…/` and the last
two names, without a Windows drive letter. A Windows `location` is a drive and folder or a network share, with
forward slashes. The Windows branches are tested offline and have not run in SketchUp. The reasons map to `climate.settings_unreadable` (`unreadable`, `later_version`) and
`climate.settings_unavailable` (the rest).

## The Phius station reader

`features/climate/stations/` reads Phius station files in place, in the climate data folders this
computer's settings file lists; nothing is copied or indexed (D4c-11: a 1,007-file folder walks and
reads its headers in under 0.1 s in SketchUp 2026's Ruby, so the read is synchronous with no cache).

- **Reader** (`PhiusStationFile`, pure): bytes in, at most 64 KiB, read as Windows-1252 into UTF-8
  with an undefined byte replaced. Rows are tab-delimited and matched by their first cell, compared
  without its unit and case. Label normalization consumes each unit annotation once, retaining any
  unfinished annotation as label text. The header row is the first whose cells include `Latitude`; its first
  cell is the station's name (1 to 120 characters) and `Latitude`, `Longitude`, `Height a.s.l.` and
  `Daily temperature variation summer` each take the next non-empty cell. The series rows are
  `Temperature outdoor`, `North`, `East`, `South`, `West`, `Global`, `Dewpoint` and `Sky
  temperature`, in any order, the first occurrence winning: cells 1 to 12 are the months into
  `monthly` (`air_c`, the `rad_*_kwh_m2` rows, `dewpoint_c`, `sky_c`), and cells 13 to 15 of the
  temperature and five radiation rows are Heating 1, Heating 2 and Cooling into `peak_loads`
  (`air_c`, `rad_*_w_m2`). The dewpoint and sky design cells are notes, so those peak values are
  null. The row holding `Wind speed` gives the cell immediately after each of `Jan` and `Jul`. A
  blank or absent cell reads null. A number is plain
  decimal with an optional exponent; a comma is not a decimal separator. Name, latitude (within 90),
  longitude (within 180), height and every month and numeric design cell are needed: a missing row,
  a short row or a non-number raises `Unreadable` naming the row (`header`, the series label, `Wind
  speed` or `file`) and no value. The swing and the two winds read null when absent. Nothing is
  guessed: no default swing, wind or offset.
- **Walk** (`FolderScan`): every visible file under the folder; hidden names are skipped and links are
  not followed. A station is a `-mon.txt` file with a name before the suffix whose header reads: the
  list is read from headers, and a file whose series rows do not read is refused at attach. The series
  and wind rows are looked for after the header row only. Its `key` is its path relative to
  the folder, its `state` the name of the folder it sits in, and its matching name the file name's
  stem (C4c-2: unique in a state folder, where header names may repeat). Everything else is counted
  by lower-case extension. Past 20,000 entries (hidden ones counted as
  they are read) or 16 folders deep, or at a folder that cannot be listed, the walk stops there and
  reports `complete: false`. An extension is cut at 16 characters before counting.
- **Attach** reads only a key the walk lists, never a key joined onto the folder. The record's `name`
  is the header's name; `provenance.station_name` is the stem, `provenance.state` the state and
  `source_checksum` the SHA-256 of the bytes read. Attach and Replace are two actions because an
  action has one Undo name; both are guarded by the request's `expected_revision`, so no station
  value travels in params. The record's wind speed is the mean when both months have values, the
  supplied value when only one has a value, and null when neither has a value.
- **Station picker** reads one folder whole with `stations.all`, `stations.list`'s rows unpaged
  (`response.bounded: false`): a 1,007-station folder is 19 bounded pages, and the picker shows them
  all on one map. It holds no rule: the order, the limit check and the verdict are the host's.
- **Source status** walks every folder found, matches stem and state (a `-mon.txt` whose header no
  longer reads still matches, and reads `changed`), then compares SHA-256: `found`,
  else `changed`, else `not_on_this_computer`; `not_applicable` for a hand-entered climate or none.

### Reading the site and climate from another feature

A feature that needs the Model's climate requires `ph_composer.climate` and reads it through its
registered queries, never Climate's settings dictionaries or record store. Mechanical's blended heat
pump reads `ph_composer.climate.climate.get` for the twelve monthly mean air temperatures and
`ph_composer.climate.design_temperatures.get` for the two design temperatures and their state; a
heat pump left out for want of them is Mechanical's finding. A sun-path view or a window overlay, when built,
reads the site and the monthly radiation the same way. These reads were confirmed on SketchUp 2026
in Climate's integrated host run.

## Geometry records and occurrence references

Records are canonical JSON under registered `ph_composer.*` dictionaries. A read never creates a
dictionary. Unknown keys outside `user_data` and `extension_data` make a record unreadable at its
declared version. An entity store refuses `record.unreadable` for a stored value that is not a JSON object, `null`
included (API 1.187); only Model settings read a stored `null` as absent. Entity stores resolve an explicit occurrence reference to an entity before any
access and never fall back to selection, display name, proximity or the active Model.

| Owner | Dictionary | Entity | Durable identity |
| --- | --- | --- | --- |
| Zone | `ph_composer.zone` | Zone Group | `zon_` id |
| Zone membership stamp | `ph_composer.zone_stamp` | Classified Face | Zone id plus Building-Segment and Level, as recovery data. Only Zones writes it; it is never read as Space membership |
| Face assignment | `ph_composer.face_assignment` | Face | `fac_` id; optional `grade` (see "Grade") and `height_cut` (see "Cutting walls at a height") |
| Attached zone | `ph_composer.records.ph_composer.face_assignment.attached_zone` (a legacy name, kept so saved Models still read) | Model | `atz_` id through the record engine |
| Thermal bridge assignment | `ph_composer.thermal_bridge` | The `Sketchup::Edge`, inside a Zone | `tbe_` id; values `thermal_bridge_type_id` (a required core reference to `ph_composer.thermal_bridges.type`) and `quantity` (above 0, default 1). A split or copy carries the id, which reads mark `copied` and nothing re-issues |
| Window unit | `ph_composer.window_unit` | The Unit's ComponentInstance | `wun_` id; values `window_type_id` (a core reference to `ph_composer.windows.window_type`) and `anchor` |
| Window definition mark | `ph_composer.window_definition` | The generated ComponentDefinition | `window_type_id`, plus optional derived `generated_size_m` (`width_m`, `height_m`) used only to repair a Unit whose Type is gone |
| Pane stamp | `ph_composer.window_pane` | Each pane Face inside the definition | None; `window_type_id` and `element_id` as recovery data for Restore |
| Space | `ph_composer.space` | The Space Group | `spc_` id; `name`, `number`, `default_height_m`, `next_volume_sequence`, and the optional airflows `v_sup_m3h`, `v_eta_m3h`, `v_tran_m3h` (absent is unset, distinct from 0) |
| Volume | `ph_composer.space_volume` | A Volume Group directly inside a Space | `vol_` id; `number`, `display_name`, optional `avg_ceiling_height_m`, `floor_id` (the logical Space Floor, `flr_`), optional `home_transform`, optional `floor_user_data` (the Space Floor's own map) |
| Floor Segment | `ph_composer.floor_segment` | A Face directly inside a Volume | `fsg_` id; `display_name`, `weighting_factor` and `net_area_factor`, each 0 to 1 |
| Spaces settings | `ph_composer.spaces_settings` | Model | None; `last_height_m`, the height new Spaces take, null until entered |
| Primary definition index | `ph_composer.window_definitions`, key `index` | Model | None; `{ "schema_version": 1, "definitions": { "wnt_...": persistent_id } }` |
| Piping group | `ph_composer.piping.group` | A Group at the Model root or in plain Groups, outside every Zone and Piping group | `ppg_` id; `hot_water_system_id` (a core reference to `ph_composer.mechanical.hot_water_system`, null while unlinked). Claims its Group. A paste carries the id, which reads mark `copied` (see "Hot water piping") |
| Pipe assignment | `ph_composer.piping` | A `Sketchup::Edge` directly inside a Piping group | `ppe_` id; `pipe_type_id` (a core reference to `ph_composer.piping.pipe_type`, null after a type delete with null), `role` and the role's values. A split or copy carries the id, which reads mark `copied` |
| Ducting group | `ph_composer.ducting.group` | A Group at the Model root or in plain Groups, outside every Zone and Ducting group | `dcg_` id; `ventilator_id` (a core reference to `ph_composer.mechanical.ventilator`, null while unlinked). Claims its Group. A paste carries the id and the Ventilator, which reads mark `copied` (see "ERV ducting") |
| Duct assignment | `ph_composer.ducting` | A `Sketchup::Edge` directly inside a Ducting group | `dce_` id; `duct_type_id` (a core reference to `ph_composer.ducting.duct_type`, null after a type delete with null), `direction` (`outdoor_air` or `exhaust_air`) and `quantity` (integer, at least 1). A split or copy carries the id, which reads mark `copied` |
| Shading mark | `ph_composer.shading` | A Face, Group or ComponentInstance, inside a Zone or not | None; `{ "schema_version": 1 }` with optional `user_data` and `extension_data`. Claims nothing; excludes from the envelope (see "The shading mark") |
| Underlay | `ph_composer.underlay` | A Group at the Model root | `und_` id. Claims its Group, does not end the Building Versions walk, and every walk passes it by unread (see "Underlays") |

**Groups that hold no record.** A walk that reads only records passes by a Group or component that carries no
`ph_composer.*` dictionary and holds none at any depth, such as an imported drawing (`Scope#record_free?`,
`Records::RecordFree`). The Building Versions index, Zone, Space, Window Unit, line group, stamp, Face record and
shading reads and the export's metadata check all ask it. These never do: a Zone's own Faces, a resolver following a
path, the claim and removal checks and identity repair. The export snapshot reads geometry too, so it asks only where no
container above carries a record: a plain Group inside a Zone or inside a marked shading Group is always read, and one
outside both is passed by when it holds no record (API 1.188). Any `ph_composer.*` dictionary above counts, registered or
not, except a Building Version's own on its container (`BuildingVersions.only_version_records?`): its record and the
catalog records it keeps, which are on the Model until there is a version and say nothing about geometry. So a drawing
inside a Building Group and outside its Zones is passed by. What is kept is local to one collection: its length, its
Groups and components, and whether a loose entity in it carries a record. The record on each Group and the definition
it places are read live. A reading is dropped when something is added to the collection, when its length changes,
when PH-Composer writes or deletes a record on anything in it, and, for the whole Model, on Undo, Redo, an aborted
operation, opening or showing the Model, and before an export or its preflight, one contributor's own preflight query included. After an Undo, a Redo or an open,
nothing is passed by until the container watch's next pass has found every collection again. A feature writes its records through a
`Records::EntityStore`, which reports the write. A script that writes a `ph_composer.*` dictionary straight onto
a loose Face or Edge is not heard, and that record is first read after one of those events.

**Groups every walk passes by.** A Group or component carrying the record of a store built with `skips_walks: true`
(`Records::EntityStore.skips_walk?`), an underlay's, is never entered, whatever it holds, by any walk: the record
walks above, `RecordFree#skip?` with or without a session, the export snapshot and the metadata check, the container
watch (which neither observes nor enters it), the copy watches, Building Versions' index, adoption and Duplicate
walks, the claim and removal checks (`claimed_within?`, `check_subtree_removal!`, which still report its own
record), the identity counts in Solve and split repair, a Zone's own Faces and the Faces Create Space reads, the Colour-by
fill, Shading's targets and preflight, and Scope's site and export walks. A grade
surface refuses it (`grade.surface_invalid`) and passes one by inside a selected Group. A rollback check
(`Operations::EntityScope`) fingerprints it by its own row and the count of what is directly in it unless the step
names it as a member. `ph_composer.context.children` lists it with its records, its child count and `solid` false,
without measuring it. A Group wrapping one is not an adoptable wrapper: adoption offers the Zones inside it and
leaves the drawing. By presence, so a damaged record still skips. A resolver following an explicit path still
reaches it; its owner reads it through its record.

### Excluded SketchUp tags

`ph_composer.excluded_tags` (`core/excluded_tags.rb`, `shell/excluded_tags.rb`, API 1.210) lets a user exclude
named SketchUp tags and tag folders in one Model so CAD drawings and other reference Groups on those tags are
never entered or observed by PH-Composer, without marking each Group as an underlay. The setting lives on the
Model (`ph_composer.excluded_tags`, key `"record"` via `ModelSettings`) and is shared across Building Versions;
it never copies onto Building Groups or geometry.

- **Stored shape**: `schema_version` (1), `entries` (array of `{ "kind": "tag" | "folder", "persistent_id": Integer,
  "name": String }`, storing the SketchUp `persistent_id` and the `name` when chosen), and `suggestion_dismissed`
  (boolean, default `false`). Untagged (`model.layers[0]`), duplicate entries and unknown ids are refused on write;
  choosing a live folder normalizes out any live tag or subfolder already covered by that folder while keeping any
  retained entries and their originally chosen names. A corrupted stored record (including JSON `null`) skips nothing,
  refuses `record.unreadable` on reads and writes, and emits a blocking `record.unreadable` finding in export preflight.
- **Identity across SketchUp edits**: Because entries key on SketchUp `persistent_id`, renaming a tag or folder
  keeps the exclusion active and shows the live name without rewriting the Model; adding tags or nested folders
  under an excluded folder covers them automatically; deleting a tag or folder stops excluding its former Groups
  and marks the row `missing: true` with its stored name until removed or restored by SketchUp Undo.
- **Safety and Zone scope**: Nothing inside a Zone or marked Shading container is ever excluded, regardless of its
  SketchUp tag. Outside Zones, a Group or component on an excluded tag (or inside an excluded folder) is passed by
  (`ExcludedTags.skip?`) only when neither it nor any descendant carries a PH-Composer record (excluding Building
  Version containers and marked Underlays, which remain independent). To decide this without enumerating Edges inside
  clean excluded Groups, `ExcludedTags::Safety` walks upward from recorded containers discovered through
  `model.definitions` -> `instances` -> `parent`, and conservatively verifies excluded containers for loose Face/Edge
  records against a persisted `verified_clean_definitions` signature (`[entity_count, guid, child_def_ids]`, written
  on `set`, unverified on non-container `EntityStore#write`, re-verified when any listed child id is missing, and
  treated as empty if malformed). To keep export zero-read on excluded CAD, a script that writes a `ph_composer.*`
  dictionary straight onto an existing Face or Edge inside a verified-clean excluded Group without going through
  `Records::EntityStore` or changing its entity count or definition GUID is not heard until the signature changes or
  the tag is re-applied. Any container on an
  excluded tag that holds or wraps PH-Composer data stays read and exported, is reported in `kept` on
  `ph_composer.excluded_tags.get`, and raises a non-blocking `excluded_tags.holder_kept` finding with a
  `ph_composer.excluded_tags.locate` target in its own preflight contributor `ph_composer.excluded_tags.export_preflight`
  under owner `ph_composer.excluded_tags` (section `ph_composer.excluded_tags.preflight`).
- **Walks, observers and cache**: `ExcludedTags.passed_by?` returns true for both `Records::EntityStore.skips_walk?`
  and `ExcludedTags.skip?`. `RecordFree`, `EntityStore.claimed_within?`, `ContainerWatch` (which re-discovers on
  `:tags_changed` and skips observing excluded containers outside Zones), `Scope`, `Operations::EntityScope`,
  `BuildingVersions`, `ContextChildren`, `Shading`, `Zones::CopyWatch`, `Spaces::CopyWatch` and `Spaces::Occurrences`
  all honor it. The resolved exclusion state is cached per `ModelSession` and invalidated on mutations, container
  rereads, host events and record writes.
- **Public interface**: `ph_composer.excluded_tags.get` (snapshot section `ph_composer.excluded_tags.summary`),
  `.tags` (live tag/folder tree excluding Untagged, with outside-Zone Group counts), `.suggest` (unexcluded tags
  whose record-free outside-Zone Groups hold at least 50,000 unique Edges, empty when dismissed), `.set` (one Undo
  step, optional `expected_entries` concurrency guard), `.dismiss_suggestion` (its own Undo step), and view command
  `.locate` (`path`, framing the kept holder and selecting it only when in active edit context).

The Face values include an optional `assembly_id` reference to
`ph_composer.assemblies.assembly`. An absent assignment and a dangling reference are distinct read
states. Assembly-only assignment preserves Face type, boundary condition and reciprocal Surface
pair data. Explicit targets carry their complete `expected_values`; the compound gesture refuses
all writes if any target is stale or unreachable. Assembly delete may omit replacement (ordinary
in-use refusal), name a replacement, or explicitly pass null to clear all references through the
registered referrer handlers. Definitions never name Zones or Faces.

The Face Boundary condition controls its exposure at export. Assembly Builder uses the Assembly's
Exterior condition to choose the outer film resistance for its effective U-value: Outdoors where it is
absent, and the indoor film again where it is `Surface`, shown as Interior. Classify can also use it to
fill a missing Face boundary when assigning an Assembly, except `Surface`, which only Solve sets. The
exterior-condition warning names both values for review when an Assembly is reused. On a Surface pair, the
hint check applies to the authored side.

**Interior pair Assembly.** A Surface pair is one interior element. Its two sides name no Assembly,
or both name one Assembly and exactly one side stores `assembly_reversed: true`; that side exports
the construction with its layers reversed (`ph_composer_<assembly id>_reversed`), so honeybee's
reversed-layer check passes. The Face a gesture names for its Assembly (`assign_assembly`, or
`classify` with an `assembly_id` intent) is the authored side and its counterpart is written in the
same proposal; when a gesture names both, the first is authored. Solve adjacencies settles a new pair
whose sides share one Assembly, or where only one side has one. A Face leaving its pair drops
`assembly_reversed` with `adjacency`. An Assembly is required on a Surface Face only when its
counterpart's Zone is in another Building-Segment; within one, the pair may export with no
construction, honeybee's default interior construction applies and PHX drops the pair. A pair that
breaks this rule blocks export (`face.assembly_pair_mismatch`).

A Face target uses this reference shape; a Zone target carries only `zone_id` and `zone_path`:

```json
{ "zone_id": "zon_...", "zone_path": [4812, 4820], "entity_path": [4901], "entity_id": "fac_..." }
```

`zone_path` is the root-to-Zone persistent-id path, including plain wrapper Groups. `entity_path`
starts inside the Zone and ends at the target. Persistent ids locate candidates; durable ids prove
identity. Resolution verifies every parent-child step and the Zone record and never searches by
name or geometry to repair a stale path. Mutation accepts only a unique, writable target: a path
through shared component storage, a locked Group (above the Zone or inside it) or another Zone
refuses with its `target.*` code.

Zones is the only owner of that resolution. The Face reference target declares it as its `locate:`,
and a feature that requires Zones reaches the live Face through `request.locate`, with these same
refusals (see "Handler-side dependency reads"). A reference with no `entity_id` refuses a Face that
has since gained a record (`target.changed`). A feature that holds a native path rather than a
reference, a pick or a glued instance, reads `ph_composer.zones.faces.host_context`: each path
naming a Zone Face answers its reference, its values and its `write_refusal`: the `target.*` refusal
a write to it meets from its path alone (a shared, nested or locked Zone, or locked or shared
storage on the path), or null. It scans only the collections along each path, never the whole
Model, so a viewport tool may call it on a pointer move. A duplicated Zone or Face id needs a walk,
so `write_refusal` cannot show it and the write still resolves strictly. Zone state needs every
Zone occurrence. `ph_composer.zones.inventory` gives the whole Zone overview, including each
Building Segment's Face-area sums. `ph_composer.zones.all` keeps its existing Make Zone target for
the current selection in addition to that overview.

### The shading mark

Shading (`ph_composer.shading`, requiring Zones) keeps one record with no identity on a Face, Group or
ComponentInstance. A **Shading Face** is a Face carrying the mark, or one whose root path passes through a
marked Group or ComponentInstance with no Zone Group between that container and the Face. A claimed entity
anywhere on the Face's path, the Face included, means it is never one, however near the mark. Its target reference starts at the Model root:

```json
{ "entity_path": [4812, 4901] }
```

Resolution verifies every step by persistent id and never searches; a step that is missing, repeated or
not a container refuses the whole command (`target.not_found`, `target.ambiguous`). `shading.assign` and
`shading.clear` take up to 250 references and answer `assigned` (or `cleared`), `unchanged` and
`left_out`, each `left_out` row with its code and message. What can change is written in one step, one
Undo entry; nothing else is touched. The command refuses whole only when every target is left out, with
the first row's code and the whole result as `detail`; with only `unchanged` targets it completes with
effect `none`. Assign leaves out, in this order: an entity that is not a Face, Group or component, or is
claimed or inside a claimed entity (`target.wrong_kind`); a cutting component or anything inside one,
Window Units and their panes included (`shading.cutting_component`); a Zone Group or a container holding
one (`shading.zone_target`); a container holding a claimed entity (`target.wrong_kind`); a Zone Face with a
Face record, whatever its values (`shading.face_classified`); then a write through storage another
placement shares (`target.shared_definition`: a component placed more than once or a copied Group above
the target; a component placed once is not shared) or through a lock (`target.locked`). Clear leaves out
only an entity that is not a Face, Group or component (`target.wrong_kind`), a marked entity whose path
refuses the write (`target.shared_definition`, `target.locked`) and an unmarked entity shading through a
marked container above it (`shading.inherited`, naming that container); an unmarked Zone Group, cutting
component or claimed entity, or anything inside one, is `unchanged`, since no mark above reaches it. Reads go by presence, so an unreadable mark still marks:
assign leaves it unchanged and clear removes it. `shading.selection` answers the selected Faces, Groups and
components under the active path with what each action would do, by the same rule. It is the read behind the
Set as Shading and Clear Shading menu items (`features/shading/declarations/menu.rb`): Set as Shading is offered
on a right-click when assign would mark a selected entity and Clear Shading when one carries the mark, and
neither is in the Extensions menu; their handler invokes assign or clear with the read's references and
revision and writes nothing itself. `shading.list` answers
every marked entity and each shading component (`display_name`, `face_count`, world `area_m2`), from
Zones' walk of its occurrences and one walk of the Model. A component is named by the nearest enclosing named Group or component (an instance's own name before its definition's), a Zone as
that container giving its name followed by " Shading", and "Shading" with none. A name the artifact guard would
read as a local file path (`Diagnostics.absolute_path?`) counts as none, so a Group's name never blocks an
export. A classified Zone Face that is shading only through a container is not a Shading Face to the list,
Colour-by or export: classification wins (`Reads.exported?`, the one rule all three apply).

The Colour-by mode `ph_composer.shading.by_component` (label "Shading", `entity_kind` `face`,
`features/shading/colour_modes.rb`) gives one entry per Shading Face occurrence by the rule `shading.list`
applies (`Inventory.shading_face?`), with its root path and world transform, keyed and labelled by the
component name, each name its own colour (`ColourBy::Palette.spread_entries`); an unmarked Face has no entry.
Each entry's figure is its world area, so a legend row reads the component's Face count and area in the
display units. A Face whose transform flattens it is `incomplete` with no area, so the mode stays on. The
projection reads what `shading.list` reads, Zones' occurrences and one walk of the Model, once per rebuild;
a committed assign or clear advances the revision and rebuilds it.

The mark's store is constructed with `excludes_from_envelope: true`. `Records::EntityStore.envelope_excluded?
(inside)` is true when an entity in `inside` (from the first entity inside the Zone Group down to the Face,
as Zones' `holding` returns it) carries an excluding store's record and none is claimed;
`envelope_excluded_entries?(entries)` applies the same rule to detached snapshot entries through their
`dictionaries` map, and `claimed_entries?(entries)` is `claimed?` over them. All read by presence and name no
feature. Zones reads them at every call site
("Zones geometry rules", "Envelope exclusion").

`ph_composer.shading.export_preflight` is the Shades section's preflight, in `Export::PREFLIGHT_RESULT`, so
every export reads it. Its notes: `shading.zone_inside` names each marked Group or component that is a Zone,
holds one, holds a claimed object or holds a cutting component such as a Window Unit, which the mark does not
reach; `shading.classified_inside` names each marked Group or component inside a Zone that holds classified
Faces, which stay envelope (assign refuses such a Group with `shading.face_classified`, naming the count), and
a container that also holds a Zone, a claimed object or a cutting component takes both notes;
`shading.geometry_invalid` and `target.ambiguous` name a Shading Face the section leaves out; and
`record.unreadable` names a mark whose text is not a JSON object with object metadata maps; any metadata map it
holds that is an object is still read, so a required envelope beside a malformed `user_data` still refuses. A
container name that reads as a local file path is left out of these notes as it is left out of component names,
since they join every export's result. A mark's
`extension_data` the left-out rules refuse, and a Shading Face whose transform is singular, are blocking rows,
as they block the export for any record or Face. Each row names its path in its message and carries
`object_id` `shd_` and a digest of that path, the id the section's note for the same condition uses, so the
export lists each condition once and two marked Groups give two rows. No row has a `locate`: Shading has no
locate command.

**Containment.** `ph_composer.zones.containment` answers, for each root-to-entity path, the Zone
occurrence holding the drawing element at its end (`zone_id`, `zone_path`, `name`, `building_segment`,
`level`), the `entity_path` from inside that Zone, and its `write_refusal`, read along the path
alone. One read over many paths, here and in `faces.host_context`, scans each collection it steps
into once (`Zones::ChildLookup`), so its cost grows with the paths asked, not with paths times
siblings. The Zone is the innermost one above the element, by the rule Face picking applies; with no
Zone, `reason` says why: `not_found` (a step missing or repeated), `not_a_drawing_element`,
`cutting_instance`, `outside_zone` or `outside_envelope` (a Face inside a Zone that has left its envelope).
`faces.host_context` stays Face-only over
the same code. A feature whose reference target stores records on other elements inside Zones
resolves its Face-shaped reference with `Zones::Occurrences.resolve_element(model, reference, noun:,
mutable:, index:)` from its `locate:`, which has no request: Zones resolves the Zone and every step and
refuses what a write meets, and the owner checks the element's kind and its own record. The
thermal-bridge Edge target (`ph_composer.thermal_bridges.edge`) does this, and refuses no duplicated
`tbe_` id. A type delete with `replacement_id` rewrites, or with null removes, every Edge naming the
type in the same step, passing them as the `reference_plan`; an Edge it cannot reach (outside every
Zone, in shared storage, locked) refuses the whole delete as `reference.in_use`.

A Window unit target is reached from the Model root, not from a Zone, because a Unit may sit
outside every Zone and still blocks deletion of its Type:

```json
{ "unit_id": "wun_...", "entity_path": [1201, 1203] }
```

`entity_path` is the root-to-instance persistent-id path. The reference target id is
`ph_composer.windows.unit`; its occurrence inventory includes Units outside Zones and every
placement of shared storage, so a pasted orphan or a repeated parent still makes a duplicate id
visible.

A Space, Volume or Floor Segment target is reached from the Model root too, as `{ "space_id" |
"volume_id" | "floor_segment_id", "entity_path" }`: a Space may sit outside every Zone. See "Space membership".
The Spaces inventories include every placement of shared storage and every record found where the
hierarchy does not put it (a Volume outside a Space, a Floor Segment not directly in a Volume).

`ph_composer.spaces.volume_context.get` returns the active persistent-id edit path and, for each
affected Volume occurrence, its reference, `open`, `moved` and the context-sensitive findings
`space.volume_unprotected` and `space.volume_moved`. The panel reads those values alongside the
whole inventory. It revisits Volumes held by Groups on the current path or the path the inventory
was built under. Floor Segment geometry, metrics and other findings stay in the inventory.

**Space membership.** A Space's Zone is the `zone_id` core reference on its record
(`ph_composer.zones.zone`), wherever its Group sits; nothing derives it from the Group's parent or a stamp.
Reads resolve it against the Zones read (the first occurrence in path order for a repeated id, which carries
its own finding). A record with no `zone_id` reads `space.outside_zone`; one whose `zone_id` names no Zone
occurrence reads `space.zone_missing`, blocking export, with the repair `ph_composer.spaces.unhost`, which clears
the reference. Zones have no delete operation: a Zone is erased natively, so the Space survives it and the finding
offers the repair, in a later step of its own (W6-9 of the Spaces packet). `ph_composer.spaces.move_to_zone` is a
record edit in any edit context. Export keys each Space by `zone_id`.

Create Space takes Faces loose in the open edit context: the root, a plain Group or a Zone's own context
(`Spaces::CreateFaces`). It never nests: from an open Zone the Space Group is placed in the Zone's parent at the same
world position (W6-2), and a Face in a Group within a Zone is left out. `create_preview` names the Zone to preselect: the open
Zone, otherwise the first whose plan footprint holds the outlines' centroid and whose height range holds them
(`Spaces::ZoneInference`), otherwise none. `create` takes a `zone` or none. In a file with Building Versions, a Space
drawn outside every version moves into the active one at the same world position, in the same Undo step, as Make Zone
and the line groups do; `BuildingPlacement` is the one rule for when that version can take it, and the preview leaves
every Face out with the same reason. A context inside an inactive version (`target.not_found`) or inside a Zone outside
the building (`target.wrong_hierarchy`) is refused. Space and Volume Groups are Untagged and no
tag is created (W6-4). A closed solid is refused (W6-7). `create` takes the Faces the preview would accept and leaves
the others out, never refusing for them alone; its result repeats the preview's `accepted` and `left_out`, and each
Volume in it (and in `volumes.create`) names the `faces` it was made from, in `floor_segment_ids` order. The panel's
review sends only the accepted Faces at the revision it read, so a changed Model refuses `revision.stale` rather than
taking a different set; a caller binds a reviewed set the same way. No strict all-or-nothing mode exists.

A Space already outside every Building Version, such as one drawn before the file had a version, is in no list and no
export. `spaces.all`, `spaces.findings.list` and the preflight name each one as `space.outside_version`, which does not
block export, and `ph_composer.spaces.adopt_outside` moves it into the active version with its record unchanged.
The panel's Spaces view names each one under its table, with Locate and that action.

Erasing or exploding Spaces structure (`delete`, `remove`, `volumes.delete`, `volumes.remove`) first checks whether
another store's record sits on the Group or below it (`Records::EntityStore.check_subtree_removal!`) and refuses
`target.foreign_records` with the dictionaries and paths if one does, so a Zone record on a Space Group or on a
component inside it, a classified envelope Face or a thermal-bridge Edge is never erased with it. `create` takes
Faces from the open edit context whatever order they are named in; it refuses `space.context_required` only when
no named Face is in that context.

Copies follow one contract (W6-10). A copied Space, alone or inside a copied plain Group, takes a new id and keeps
its `zone_id`. A plain Group copied whole is first given its own storage through
`ph_composer.zones.isolate_copied_group`, by whichever copy watcher runs first (`Zones::CopiedGroups`, idempotent).
The Zones watcher passes the gesture's added containers as `copy_added` to `ph_composer.zones.make_independent`,
and the Spaces contributor rewrites `zone_id` to the new Zone id on every Space under the Zone's own added container
that named the old Zone, in the same Undo step; a Space whose Zone stayed behind keeps its reference. A multi-select
copy with no wrapping Group adds separate containers, so its Spaces keep their references. Neither watcher depends on
running before the other: each binds by record and path at apply.

**Copied Unit identities.** A native copy duplicates the Unit record, so several occurrences can
carry one `wun_` id. Reads report the copy and never repair it. The next Windows action repairs
it inside its own proposal, before anything else that action proposes, from the Windows authoring
coordinator (`Windows::Authoring`) or the Unit action itself: the occurrence first in path order keeps the id and every other copy
gets a fresh one, with `user_data` copied verbatim and structured extension data copied through
its declared rules (`copy.rule_missing` when they are unavailable). Copies behind shared parent
storage refuse as `target.shared_definition`; a locked copy refuses as `target.locked`.

**Primary definitions.** Each Window Type has at most one primary generated definition, named by
the index above. Make Unique copies the definition mark, so a mark alone cannot identify the
primary: the index and a matching mark together do. A Type rewrite changes only the primary and
leaves detached definitions alone. Ordinary mutations refuse a missing or differently stamped
primary as `window.definition_missing`. An index write checks the authored pre-image
(`target.changed`) and that each pointer names exactly one definition carrying the same Type,
inside the owning native proposal and Undo step. Reset to type is the explicit reassociation: it
regenerates the primary from the authored Type, creating a new one when the indexed primary is
missing or differently stamped, and never adopts an arbitrary matching copy.
Definition names are presentation.

### Reading shading from another feature

A feature never reads Shading's `ph_composer.shading` dictionary. A feature that walks a Zone's Faces itself
reads Zones' classification-aware test, `Zones::Occurrences.envelope_excluded?(inside)` (live, as Spaces'
candidate Faces do) or `Zones::ExportProjection.outside_envelope?` (snapshot), so a Shading Face is never one of
its Zone's Faces and the check names no feature ("Zones geometry rules", "Envelope exclusion"). Those wrap the
foundation's `Records::EntityStore.envelope_excluded?` and `envelope_excluded_entries?` and add that a classified
Face stays in the envelope unless the mark is on the Face itself; the foundation checks alone would drop a
classified Face under a marked Group ("The shading mark"; context/EXTENSIBILITY.md, the claims and envelope
exclusion paragraphs). A feature that
needs the shading components reads `ph_composer.shading.list`, which applies the one rule the Colour-by mode and
the export apply (`Reads.exported?`: classification wins). The Shades section `ph_composer.shading.export.shades`
("Translation sections and artifacts") is the only writer of orphaned Shades. PHX groups every orphaned Shade
in the Model by `display_name`, whichever section wrote it, so a later writer of shading geometry (a whole Zone
as shading, for one) shares a name only where it means one shading component. These reads, the menus, the Colour-by mode and the export were confirmed
on SketchUp 2026 in Shading's integrated host run (2026-11-20). Ed opened the PHX output in WUFI-Passive and
in METr and reported no problem; WUFI-Passive's handling of a holed Face was not observed separately.

## Underlays

The `ph_composer.underlays` feature owns CAD underlays (#798). This contract holds
the mark, the grid, the pure sums, the import and placing operations, and the grid's operations and check.

**The mark.** Dictionary `ph_composer.underlay`, key `record`, on a Group at the Model root, outside every
Building Version, so no version copies it:

```json
{ "schema_version": 1, "id": "und_Ab12Cd34Ef56", "kind": "plan",
  "file_name": "first-floor.dxf", "source_sha256": "…",
  "fit": { "drawing_m": [[0, 0], [9.144, 0]], "model_m": [[0, 0, 3.2], [9.144, 0, 3.2]], "scale": 1.0 },
  "tag_persistent_id": 4821 }
```

`kind` is `plan` or `upright`. `fit` is null until the drawing is placed; `drawing_m` is in the Group's own
coordinates. The fit is the Group's transformation and the name is the Group's own. `file_name` and
`source_sha256` are null for a Group marked without its source; no folder is ever stored. `Underlays::Schema::STORE` is
built with `claims_entity: true, stops_version_walk: false, skips_walks: true`: Make Zone and Set as Shading refuse
the Group, it is never listed as building geometry left outside a version, and every walk passes it by ("Groups every
walk passes by").

**The grid.** Dictionary `ph_composer.underlay_grid` on the Model:
`{ "lines": [{ "label": "A", "points_m": [[0, 0], [0, 12.2]] }], "heights": [{ "label": "First floor",
"height_m": 3.2 }] }`. A label is used once among grid lines and once among height lines; a grid line's two points
are at least 10 mm apart (`Underlays::Schema.grid_problems`). `Underlays::Grid::SETTINGS` is its `ModelSettings`:
absent, it reads as no lines and no heights; stored and invalid, a stored JSON `null` included, every read refuses
`record.unreadable`, the write's own read too, so no write replaces it unseen. A grid write is panel-scoped
(`panel_scoped: true`): the revision advances and the Model generation does not. Neither the mark nor the grid is exported, and the
HBJSON and its report do not name underlays.

**The fit** (`Underlays::Fit.solve(kind:, drawing_m:, model_m:)`), pure, in metres, plain arrays in and out. Every fit
is one turn, one scale and one move; its determinant is positive, so nothing is mirrored.

- Plan: scale is the plan distance between the Model points over the drawing distance; the turn about the blue axis
  is the direction of `q2 − q1` less that of `p2 − p1`; `p1` lands on `q1`, at `q1`'s height.
- Upright: the pairs are swapped when `p2` is left of `p1`. Drawing X runs along `u`, the plan unit vector from `q1`
  to `q2`, drawing Y runs up, and the drawing faces `u × Z` (south when `u` is east). The scale uses the drawing's
  horizontal distance. Amber over a rise of 0.5% of the run; `underlay.points_not_level` over 5%.
- Points under 10 mm apart in the drawing or the Model refuse `underlay.points_coincide`.
- A measured scale within 0.1% of 1, or of a unit slip, is used exactly (`Fit.settle`). The slips are the size of
  the unit drawn in over the unit read as: ft/in (12), in/mm (25.4), ft/mm (304.8), m/mm (1000), m/in (39.37),
  m/ft (3.2808), cm/mm (10), and each reversed. SketchUp reads an unitless DXF as inches
  ([CAD import](SKETCHUP_HOST_BEHAVIOR.md#cad-import)), so a drawing in feet arrives at 1/12 size and settles at 12.
- The result carries the settled scale and slip, `turn_deg`, `normal`, `rise`, `point_2_off_m` and `matrix`, the
  Group's transformation as sixteen numbers in `Geom::Transformation#to_a` order with its translation in metres;
  `warnings` names `scaled`, `not_level` and `point_2_off` (over 1.6 mm). `Fit.typed_model_m` turns typed values
  (point 1, distance, angle, or "as drawn" for a plan) into the two Model points.

**The grid check** (`Underlays::GridCheck.check(kind:, matrix:, edges_m:, grid:)`), pure, reports and never moves a
drawing. Each edge goes through the matrix. A plan is checked against every grid line; an upright drawing against
each grid line that crosses its plane, as the upright line where it meets it (one within 5° of the plane is left
out), and against every height line as a level line. For each line, edges within 0.5° of it with both ends within
300 mm are grouped by offset to 1 mm and their lengths added up; the group with the most is the run found. Its
offset is the length-weighted mean of its edges', not the rounded group. A row is `agrees` within 1.6 mm, `off`
beyond, or `none`, with the signed `offset_m`, the run as two Model points (`run_m`) and the reference line over
the same stretch (`line_m`). `edges_m` only needs `each`, read once, so a caller streams a drawing into it.
`GridCheck.summary` gives a drawing's result, the worst of its rows: `off` (the row furthest off), then `none` (the
first), then `agrees`; `no_lines` when no row applies. `GridCheck.lines?` says whether any line applies to a kind
before anything is read.

**Choosing a file** (`ph_composer.underlays.files.choose`, a setup command with an `open_file` approval). The
user picks one `.dxf` or `.dwg` (any case) in the native picker, or an agent with the `setup` grant passes an
approved location; `ph_composer.locations.approve_file`'s picker offers library files and CAD drawings. It reads the name, size and SHA-256 and keeps them, with the path, for this session under a
`file_id` (`Underlays::Files`). A result, the Model, a step descriptor and the log carry the name and checksum,
never the folder. Other extensions refuse `underlay.file_unsupported`.

**Import** (`ph_composer.underlays.import`, "Import Underlay"). Planning checks the file's SHA-256 against the one
read at choosing (`underlay.file_changed`). The step then runs inside the action's operation (Route A,
[CAD import](SKETCHUP_HOST_BEHAVIOR.md#cad-import)), so a failure there aborts everything and the outcome is
`failed` with the code as `detail.cause`. These causes are not declared refusals, and their messages make no claim
about the rollback: the outcome's effect, `rolled_back` or `unknown`, does.

1. Copy the bytes into a new `Dir.mktmpdir` folder as `underlay.dxf` or `underlay.dwg` and check the copy's
   SHA-256 again. The definition's read-only `path` names that copy, and the importer's side files land beside
   it; the folder is removed after the import.
2. `DefinitionList#import` with `preserve_origin: true` and `merge_coplanar_faces`, `orient_faces`,
   `import_materials` and `show_summary` false. An `IOError`, `ArgumentError` or anything but a definition refuses
   `underlay.import_failed` with a fixed message.
3. Add an empty Group at the root and write the mark before it holds anything, so the container watch passes it
   by, then place one instance of the definition in it, not exploded, on Untagged rather than the active tag.
4. In each definition the import made, at every depth: erase everything but Edges, Groups and components, and put
   everything on Untagged. A definition already in the Model before the import is never changed, inside or out.
5. Remove the tags the import added, and no others and never the active tag; a tag the user already had keeps its
   name and what is on it. A definition already in the Model that the drawing uses and that holds more than Edges,
   Groups and components fails `underlay.holds_other`; no Edge left fails `underlay.empty`.
6. Put the Group on a new tag named after the underlay (`name (2)` and on when the name is taken) in the
   **CAD Underlays** tag folder, and lock it. The record has `kind` `plan` and `fit` null.

**Mark** (`ph_composer.underlays.mark`, "Mark as Underlay"). A root Group (`entity_path` of one id) that holds only
Edges, Groups and components at any depth, at least one Edge, and no `ph_composer.*` dictionary anywhere in it, is
named, tagged, locked and marked where it stands, with null `fit`. Its contents are not changed. The optional
`source` gives `file_name` (never with a folder) and `source_sha256` together; they are stored as given, since
PH-Composer does not read that file, and both are null without it. The step descriptor carries the name and the
source, and Place's the stored fit, so a preview of other values does not match.
`ph_composer.underlays.selection` lists the selected root Groups and components with what mark would do; it reads
no marked Group's contents.

**Fit and place.** `ph_composer.underlays.fit` (a query) and `.place` ("Place Underlay") take `kind`,
`drawing_m` and either `model_m` or `typed` (`point_1_m`, `distance_m`, optional `angle_deg`, through
`Fit.typed_model_m`); giving both or neither refuses `validation.failed`. A client gives numbers and Ruby does the
sums. Place sets the Group's transformation to the fit's matrix with the translation in inches and writes `kind`
and `fit` (the points in the order used and the scale used). Place again sends the stored `drawing_m`.

**The underlay's own tag** (`Drawing.own_tag`) is the tag whose persistent id the mark names, and only while the
Group is still on it and it is not Untagged. A stale id or a Group the user moved to another tag owns none: rename
renames the Group alone, `.set_visible` refuses `target.not_found`, and remove keeps every tag.

**Rename and remove.** `.rename` renames the Group and its own tag together, the tag taking `name (2)` and on
rather than another tag's name. `.remove` refuses `target.foreign_records` when another store's record is anywhere inside
the Group (`Records::EntityStore.check_subtree_removal!` with the underlay store owned), at planning and again at
apply; it unlocks and erases the Group, then removes its own tag only when that is not the active tag and nothing
else is on it: from the root at any depth, inside other underlays, and in every definition, placed or not
(`TagUse.exclusive?`).

**Split** (`ph_composer.underlays.split`, "Split Underlay"). A sheet that holds several views is imported once, then
replaced by one underlay for each of `views`, a `name` and a `box_m`: two opposite corners in the sheet's own
coordinates, in either order. A view takes every Edge with an end inside its box, whole and at any depth, the rule
`.edges.list` reads `box_m` by (`Underlays::Views.cut`). An Edge with an end in two boxes goes to both views. One no
view takes goes with the sheet, and so does one whose ends are up to 0.001 in apart, which SketchUp cannot draw;
`edges_left` counts them. Each view's `edges` counts the Edges it takes. Fewer may be drawn: of two with the same ends one is, and an Edge under
0.002 in long is lost where both its ends lie within SketchUp's 0.001 in of a point already drawn. Blocks are drawn as
their Edges
([Drawing many Edges](SKETCHUP_HOST_BEHAVIOR.md#drawing-many-edges)), so no component is changed. Each view is a locked
Group on a tag of its own, stands where the sheet stood and keeps its coordinates, so points read on the sheet still
fit and place the view. Its record is the sheet's, with `kind`, `file_name`, `source_sha256`, `user_data` and
`extension_data`, under an id of its own and with null `fit`. The sheet goes as Remove takes it, first, so a view can
take its name. Planning refuses `underlay.empty` for a view that takes no Edge, `underlay.holds_other` for a sheet
that holds more than Edges, Groups and components, and `target.foreign_records` as Remove does.

Every write refuses `underlay.group_open` while a Group or component is open for editing, re-reads its underlay by
record id and refuses `target.changed` when the record differs from planning. Each is one Undo step and declares
two rollback scopes. The Model root with no member fingerprints a drawing by its name, transformation, mark and
count rather than Edge by Edge. `Underlays::MutationScope` covers what that does not read: the definitions by id,
name and direct count, so an unused one is seen; the tags by id, name, visibility and folder; the tag folders; the
active tag; each root entity's tag, lock and visibility; and, by persistent id, the existing Group the step
changes.

**Reads and view commands.** `.list` returns each marked root Group's id, name, kind, file name and checksum (`source_sha256`), fit, placement
(height, for an upright drawing its line in plan and normal, and `point_2_off_m`, how far point 2 landed from its
target when over 1.6 mm, else null), tag and whether it is shown, without reading
any drawing's contents; an unreadable mark is a row with `readable` false. It answers bounded pages
(`Pages.bounded`) in the order of the Groups' persistent ids, the root path being the cursor's key because an
unreadable mark has no id and a copied Group repeats one. `.all` returns the same rows in one unbounded read, for the
panel's dialog. `.edges.list` returns one drawing's
Edges in its own coordinates, metres, optionally only those with an end inside `box_m`, in bounded pages
(`Pages.bounded`, `limit` up to 500). Rows are ordered by occurrence key, the persistent ids from the drawing's
Group down to the Edge; only the page's Edges are converted when there is no box, and a cursor is refused after
the filter or the revision changes. The view commands `.set_visible` (the underlay's own tag) and `.locate` (frame it, and select it
when nothing is open) never read inside the drawing.

**The point tool** (`features/underlays/point_tool.rb`, a viewport tool; [EXTENSIBILITY.md](EXTENSIBILITY.md),
"Viewport tools"). `.point_tool.start` takes `purpose` (`drawing` or `corners` with the underlay's `id`, or `model`) and gives the
viewport to the tool for a new run; `.point_tool.stop` ends it, and with `run` ends only that run, so a late stop
never ends a run another client started since. Both are view commands: the tool writes nothing and
calls no action. Start refuses `underlay.group_open` while a Group is open and `target.not_found` for an underlay
that is gone. A drawing run takes only ends of lines whose picked path starts at that underlay's Group: of every
path `Pick.edge_paths` finds with `Pick::LINE_APERTURE` on that Group, the end nearest the pointer by
`view.screen_coords`, and only within `SNAP_PX` (10 logical pixels) of it, so a click on the middle of a long line
takes nothing. The host's order of picked paths is not nearness ([measured host behavior](SKETCHUP_HOST_BEHAVIOR.md)
has the origin case). The point is [x, y] in the Group's own
coordinates in metres: every container below the Group, not the Group's own transformation, so the numbers equal
`.edges.list`'s and Place again reads the same points however the drawing is placed. A click first checks the
underlay is still at the root, and ends the run when it is not. A `corners` run takes two opposite corners of a box
as Split's `box_m`: each is where the line of sight (`view.pickray`) meets the Group's own plane, snapped to nothing,
since a corner stands in blank paper. The box follows the pointer, drawn on the screen, since a tool's drawing in the Model is clipped to the Model's bounds.
A line of sight along the plane takes nothing, and
neither does a second corner level with the first or straight above it. A model run takes the inference point as
[x, y, height]. Escape takes point 1 back while it is the only point, then ends the tool; the tool ends by itself at
point 2. Any other cancel, a suspension and a callback that raised drop point 1 and leave the tool picking; point 2
is refused, with point 1, when the session revision or the open edit context moved after point 1.
`.point_tool.state` and the `point_tool` snapshot section (dependencies `:always`) give `active`, `run`,
`purpose`, `id` and `points_m`, each coordinate list a copy. `run` counts the runs in the session, so a client takes
only the points of the run its own start answered.

**The panel.** The CAD Underlays dialog (`html/features/underlays/`) opens from an icon the feature contributes to the
Zones page header through the pane's `actions` region, and from the `ph_composer.underlays.open` menu item
(**Extensions > PH-Composer > CAD Underlays…**), whose handler calls `open_in_panel` with `{ "open" => "underlays" }`.
It calls only the operations above. Its Place step sends `fit` on each complete change and `place` with exactly one of
`model_m` or `typed`; a plan matched in the Model takes the typed height in place of the picked points' heights.
Only **Cancel import**, on the drawing the step was opened for straight after importing it, sends `remove`; every
other way out of the step leaves the drawing as it is, so an abandoned one lists as not placed. Every write names the
revision of what it acts on: `place` and that `remove` the revision the step last read its drawing at, a row's
`rename` and `remove` the list's, and `mark` the revision `selection` was read at, so a change made meanwhile refuses
the write as `revision.stale`. A list read after a change that shows the drawing placed by another caller restarts
the step from that placement and turns Cancel import into a Cancel that removes nothing. A new pick drops the fit of
the points it would replace and holds Place until it ends; stopped or refused, the earlier points are fitted again.
**Split into views…**, on the Place step of a drawing not yet placed, opens the Split step in its place. It picks each
box with a `corners` run, asks `.edges.list` for the box with `limit` 1 and shows its `total`, and sends one `split`
against the revision it last read the sheet at. It holds Split while a view has no name, no line or no count, and
when another caller has placed the sheet meanwhile. A change to the Model asks for no new count, since each reads the
whole sheet and `split` checks every view itself. Its Cancel and Escape write nothing and come back to the Place step, whose
Cancel import still removes the drawing. The panel's stop names its run and the run stays the panel's until the host answers; a dispose stops a run the
panel still owns.

**The grid's operations.** `ph_composer.underlays.grid.get` reads the grid. `.grid.update` ("Change Grid") takes
the whole `grid` and `expected_grid`, trims each label, and writes it in one step and one Undo entry through
`Grid::SETTINGS.propose`: a grid other than `expected_grid` refuses `target.changed`, an invalid one
`validation.failed`, and an unchanged one writes nothing. It leaves geometry caches keyed by the Model generation
in place.

`.grid.check` (`Underlays::GridRun`), a query, takes optional `ids` and reads the grid once. Without `ids` it lists
every underlay at the root whose mark reads, refusing `target.ambiguous` when two Groups carry one id; with them,
each named one (`target.not_found`, `target.ambiguous`). It
decides before reading any drawing: one not placed is an entry with `result` `not_placed` and no lines, and one
with no applicable line (`GridCheck.lines?`) is `no_lines`, both unread; a mark that cannot be read is not listed.
A placed drawing is read where its Group stands, by its transformation, and its Edges are streamed once through
`Drawing.each_edge_m` into `GridCheck.check`, with nothing collected or sorted. Each entry gives `id`, `name`,
`kind`, the stored `fit` it was checked at, `drawing_state`, `result`, `worst` (`kind`, `label`, `offset_m`) and
`lines`; the answer repeats the `grid` used. A client compares those with a later `list` and `grid.get` to tell
whether a result still holds.

`drawing_state` (`GridRun.drawing_state`), also on each `list` row, is an opaque digest of the Group's actual
transformation and a per-session count of commits, Undos and Redos made outside PH-Composer's own operations
(`GridRun::OUTSIDE_EDITS`, counted unless `session.operating?`). It reads no drawing's contents, so an edit inside
a drawing is caught only as an outside change, and any outside change puts every check out of date. A rename, Show
or Hide and PH-Composer's own writes leave it. A host that delivers its commit callback after the operation
returns counts PH-Composer's own write as outside, which only makes a check read out of date sooner.
Checking 100,000 Edges against eight lines took [under 0.8 s in SketchUp](SKETCHUP_HOST_BEHAVIOR.md#cad-import).

`.grid.locate`, a view command, takes a row's `line_m` and optional `run_m` and draws the line solid and the run
dashed with a `Zones::Faces::LocateHighlight` under its own overlay id (`Underlays::GridLocate`; the feature requires
`ph_composer.zones` for it), framing both. It selects nothing and changes nothing. `.grid.clear_locate`, a selection
change, a committed change, an Undo, a Redo, another Model shown and the next Locate clear it, and it goes with the
session.

The dialog's **Grid** tab, beside **Drawings** under the shared subtabs, lists the grid, adds, edits and removes one
line at a time through `grid.update` against the grid and revision it read (picked grid lines through the point
tool's `model` purpose, keeping [x, y]), and sends `grid.check` with no `ids`. Each drawing's row shows its worst
result, or Check again once its kind, its fit, its `drawing_state` or the grid differs from those the check
repeated; Locate is then disabled and refuses to send. Picked points carry the revision they were picked at: Save
sends that revision while any picked value stands, and a later revision asks for a fresh pick. A picked value
cancels a draft typed in its field. A refused point-tool stop keeps the step picking. A grid read that refuses drops
the grid and the last check and offers Read again; a refused check drops the last check. Only the tab shown is
painted. Closing the dialog and a dispose send `grid.clear_locate` after a Locate. Closing the whole panel runs no
underlay cleanup: a Locate stays until the next selection or Model change, and a running pick until Escape or
another tool.

## Window comfort

The `ph_composer.window_comfort` feature checks each lite of each placed Window against Phius's window comfort and
condensation criteria (#796). It requires Windows, Zones, Spaces and Climate, and none of them names it. It works
out results on request, stores two kinds of local value and adds nothing to a file. The Phius tool remains the
document that is submitted.

**What may enter the code.** Only what the Phius 2024 Certification Guidebook v25.1.0 prints: N-3 for the comfort
limit, the interior film (0.74 h·ft²·°F/Btu) and the indoor 68 °F, N-2 for the definition of fRsi, and 1.3.3.3 and
1.4.2.6 for what is compared. Nothing read from Phius's tool enters the repository, its method included. What the
Guidebook leaves to the tool is typed by the user or reads `check`. `tests/ruby/window_comfort_private_test.rb`
compares the limits with cases a person makes from their own copy of the tool, kept under the gitignored
`_private/window_comfort/`; a case that disagrees is reported and the code is not changed to match.

**Settings.** Model settings `ph_composer.window_comfort_settings`: `required_frsi` (above 0 and below 1, or null) and
`required_frsi_note` (text, at most 1,000 characters, so an agent can always read it back). `ph_composer.window_comfort.settings.get` and `.update`, which takes both values and is
guarded by both. The 99% heating temperature is Climate's `heating_99_c`; no station value stands in for it.

**Values for one lite.** Extension `ph_composer.window_comfort.unit` on a Window Unit, version 1, by element id:

```json
{ "window_type_id": "wnt_Ab12Cd34Ef56", "lites": { "wel_Ab12Cd34Ef56": {
  "comfort_exemption": "ada_door", "condensation_by": "whole_door", "head_height_m": 2.4, "rated_u_w_m2k": 1.2 } } }
```

`window_type_id` is the Window's Type when the values were entered. An element id is unique within its Type alone, so
the check ignores the payload once the Window has another Type. Every key of a lite is optional and none may be null. `comfort_exemption` is `not_regularly_occupied`, `ada_door` or
`perimeter_heat`; `condensation_by` is `whole_door` or `test`; both numbers are above 0. The payload is written with
`ph_composer.windows.units.update_metadata`, which replaces it whole. The check ignores a key for an element the Window's
Type no longer has, and the extension cannot see the Type, so a writer leaves such keys out of what it sends. Its export
relevance is `local_only`: export lists each Window that carries it under `export.metadata_omitted` and writes the same
file.

**The reads.** `ph_composer.window_comfort.lites.list` (bounded pages) and `.all` answer one row per lite, the whole
Model's `counts` and the two `inputs`. Each calls each read it depends on once: `windows.units.lites.all`, whose `units`
give each Window's name, Zone and extension data, `zones.occurrences`, `zones.faces.floors.all`,
`spaces.floor_segments.all` (which reads `zones.occurrences` for itself) and `climate.design_temperatures.get`. A page
makes the whole check, so a caller that wants every lite and has no reply budget asks for `.all`. Neither is in a
snapshot section, so a panel refresh never runs it. A Window inside a Zone with no Building Segment is left out, as export leaves it out, and counted in
`windows_left_out`. A Window whose Type is missing has no lites and is counted in `windows_without_type`.

**Head height** (`features/window_comfort/head_height.rb`), the first that answers, named in `head_source`:

1. `typed`: the lite's `head_height_m`.
2. `space_floor`: of the Zone's Floor Segments below the lite's head and within 1.0 m in plan of the middle of its bottom
   edge, the highest at most 0.3 m above its bottom, otherwise the lowest.
3. `zone_floor`: the same rule over the Zone's own Floor Faces. They lie at or below the finished floor, so the height
   may read taller than it is.

The sill, the head and the bottom edge are read from z, never from corner order. A floor is level, at its outer loop's
mean height. `crosses_floor` says another near floor lies more than 0.3 m above the lite's bottom and below its head.
Heights are rounded to a micrometre, so a head drawn at 10 ft is judged at 10 ft. A Space names its Zone by id, so while
a copied Zone still shares the original's id its Floor Segments go to the occurrence whose path they share furthest, and
to the first on a tie; the other occurrence then falls back to its own Zone floor.

**Comfort** (`check.rb`). The first row that applies decides, so the order is part of the contract:

| Condition | `comfort` | Reason code, under `window_comfort.` |
| --- | --- | --- |
| The stored values cannot be read by this version | `not_checked` | `values_unreadable` |
| Not regularly occupied, or an ADA door | `exempt` | `not_regularly_occupied`, `ada_door` |
| Perimeter heat, a head height over 6 ft that is not from the Zone's floor | `exempt` | `perimeter_heat` |
| No 99% heating temperature; no outline; no height; no U-value; a calculated U-value for another size | `not_checked` | `heating_temperature_missing`, `geometry_unknown`, `no_floor`, `u_value_missing`, `u_value_other_size` |
| A U-value of 0 or less | `check` | `u_value_not_positive` |
| A 99% heating temperature of 68 °F or above | `pass` | none |
| More than 30° from upright | `check` | `sloped` |
| At or below the limit | `pass` | none, or `perimeter_heat_low` |
| Above it, measured from the Zone's floor | `check` | `zone_floor` |
| Above it | `fail` | `u_value_above_limit`, or `perimeter_heat_low` |
| A head between 10 and 16 ft and a U-value between the two published limits | `check` | `between_heights` |

The U-value compared is the lite's own Uw without installation losses, or its `rated_u_w_m2k` (`u_source`). A scaled or
sheared Window's Uw is its Type's, for another size, so only a rated one is compared. `u_allowed_w_m2k` is the highest
U-value that passes.

**Condensation.** `test` answers `shown_by_test`. Without a required fRsi, or with a Glazing or Frame value missing, the
lite is `not_checked`, and what can be calculated still shows. The glass is `1 - 0.74 × Ug`, always an estimate. A
Frame's own `frsi` wins over the estimate from its Uf, and `frame_frsi` is the lowest of the four. Every surface is
judged: one below the required value fails the lite, then an estimate within 0.02 of it on either side reads `check`
(`frsi_too_close`), a band that is PH-Composer's own. `whole_door` puts the U-value compared in place of both.

## Managed Zone field options

Zones owns Building Segment (`ph_composer.zones.building_segment`, `bsg_`) and Level
(`ph_composer.zones.level`, `lvl_`) records. Each has a name and validated six-digit hex colour;
Segment has an immutable, collection-unique export identifier. Names compare without case after
trimming and collapsing whitespace, hyphens and underscores. Model-owned option settings hold
`default_segment_id` and source-model identity; reads never seed records.

Zone schema 3 stores a nullable `building_segment_id` and a nullable `level_id`: a Zone belongs to
at most one Building Segment, and null is No Building Segment. Make Zone, adoption, and every edit
or option rewrite that changes a Zone's values or evidence write schema 3, membership stamps
included; a metadata-only write keeps the stored version. Schema 2, the same shape with a required
`building_segment_id`, remains readable. Schema 1 and unknown versions refuse. The `choice_evidence` capsule on Zones and membership stamps carries
versioned option definitions and source identity for native clipboard recovery: the Level record
whole, and of the Building Segment only its `id`, `schema_version`, `name`, `colour` and
`export_identifier`, so its maps and other features' settings stay on the Segment and adopting a
copied Zone brings a Segment that reads its defaults; it is detached
recovery evidence, not assignment authority; it carries null for an option the Zone does not name.
Managed read rows expose resolved presentation names/colours separately as `display`. Missing/foreign
choices require explicit destination adoption; a Zone naming neither a Segment nor a Level has
nothing to adopt, and in a Model with no option settings yet its evidence keeps the source it names;
the first option such a Zone is given creates the Model's settings and default Segment.
Option rewrites validate every Zone and stamp they write. Export preflight blocks copied Zones pending adoption. Export
leaves a Zone in no Building Segment out (see "Building Segments at export").

The `ph_composer.zones.options.*` operations publish collection reads, usage, guarded definition
writes, complete-draft management, read-only adoption preview and atomic adoption. Management validates the
whole final collection and default, retargets live and recovery references, and commits one native
Undo step. Name/colour changes preserve assignment and export identities. Used deletion requires an
explicit destination: a survivor, or null, which clears a Level or moves a Building Segment's Zones
to No Building Segment. The Model keeps at least one Building Segment: a draft or removal that would
leave none refuses `zone.option_last_segment`. The default is never null. Removing the default
moves it to that Segment's destination, or, when the destination is null, to the first remaining
Segment in the final collection's order (id order for `remove`); `manage` applies this when it is
sent a null `default_segment_id` while removing the current default. `manage`, `remove` and `merge`
report each removed option's `user_data` keys (`removed_user_data`) and its extension namespaces
(`removed_extensions`, the first 50 in id order, with `removed_extensions_total`): another
feature's settings on a Segment go with it in the same Undo step.
`ph_composer.zones.update_field` with `field: building_segment` and `ph_composer.zones.update`
accept null for the Segment, guarded by the values last read, as one Undo step. Stamps have a detached reference projection whose diagnostic
`id` is `zone_id`, keyed by exact root-to-member path; synthetic IDs never enter stored stamps.

Adoption inventories all stamps needing adoption, including those hidden from Restore by a live Zone ID. Equivalent
copied names require explicit survivor mapping via `target_source` or an existing destination ID.
It converts choices, Zones, stamps and defaults atomically, preserving geometry identities and
metadata. Adopted Segment export identifiers keep their `bseg_` identifier; conflicting foreign export keys require a survivor and never silently re-key.

`ph_composer.zones.update` accepts only `building_segment_id` and `level_id` (`Zones::MEMBERSHIP_VALUES`);
`ph_composer.zones.update_field` takes an existing choice by its id or its name. A value that names no
choice, or is one choice's id and another's name, refuses `reference.invalid`.
Make Zone puts the new Zone in the default Segment;
Restore recovers a null Segment as null. Colour-by Building Segment shows Zones in no Segment as one
neutral row, "No Building Segment". The published descriptor names current schema 3;
owner validation handles schemas 2 and 3 without adding generic base-record migration machinery.

Zone export section 2 emits resolved names plus Segment ID/export key. Python accepts
Zone and Face section version 2 with managed Building Segment identity only (no legacy fallback),
groups managed Rooms by `building_segment_id`, and refuses conflicting exported identifiers before
attachment. Room `ph_composer` metadata retains the resolved names. Native-host and distribution
acceptance remain separate from these implemented branch contracts.

## Zones geometry rules

**Envelope exclusion.** A Face inside a Zone leaves the Zone's envelope when
`Zones::Occurrences.envelope_excluded?(inside)` holds: the Face itself, or a Group or component between
it and the Zone Group, carries the record of a store built with `excludes_from_envelope: true`, and none
of them is claimed (`Records::EntityStore.envelope_excluded?`). A classified Face (a Face record present,
readable or not) leaves only by a record on itself: a record on a container above it leaves the Face in the
envelope, so classification wins. `inside` starts inside the innermost Zone,
so a record on the Zone Group or above it never reaches the Zone's Faces. Only a Face leaves; an Edge or a
container beside it reads its Zone as before. The rule is applied in four places, and every Zones read and
write goes through one of them: the Face walk (`walk_faces`, behind `faces`, `Zones::Index`, faces.list
and faces.all, Suggest classification, the unclassified rows, the Zones view's counts, Colour-by, Solve's
candidates and cuts), the point read (`holding`, behind the Classify
tool, the selection read, `faces.host_context` and `zones.containment`, which answers `outside_envelope`),
the reference resolve (`resolve_face_path`, which refuses `face.outside_envelope` for reads and writes
alike, without saying why) and the export snapshot (`ExportProjection.zone_faces`,
`envelope_excluded?` and `outside_envelope?`, behind the Zones and Faces sections). An excluded Face that
still carries a Face record (the record on the Face itself, as a paste can leave it) stays in the Model and
leaves the export; a Surface partner pointing at it is omitted as `adjacency.unresolved`. Spaces' candidate Faces
read the foundation check themselves. Identity maintenance is not an envelope read: the stamp writer and
Zone copy repair walk every member Face (`Occurrences.member_faces`), so an excluded Face's stamp and record
stay in step with its Zone and it rejoins the envelope intact when the mark is cleared. Face-record id
inventories and Restore offers do not apply the check either.

**Clear classification.** `ph_composer.zones.faces.clear_classification` removes the records of explicit
classified Faces in one Undo step, so each reads as never classified; the Zone stamp stays. It refuses
whole with `face.surface_paired` for one side of a Surface pair (retire the pair with Classify first),
`face.aperture_host` for a Face carrying a glued cutting component, and `reference.in_use` while another
record names the Face.

**Cutting components.** A ComponentInstance whose definition cuts an opening owns its contents.
Those Faces are excluded from Zone discovery, Face inventories, classification, viewport picks
and explicit Face resolution. The shared export snapshot retains instance and record facts,
including nested instances, but excludes all descendant Faces from Zone geometry. This allows
Window export to account for Units inside foreign cutting components and refuse invalid hosts
instead of silently omitting them. Definition facts are detached once per definition and captured
in resumable work units; a contributor never walks the live Model again.

Solve reports `adjacency.glued_instances` when a proposed partial match would cut a Face with
glued instances. A full match still pairs. A wholly covered glued side may pair while its larger
counterpart is split, because that glued side is not cut. Detached cut permissions enter the
proposal digest separately from the unchanged geometry digest; the apply step checks live glue
on every cut side before the first split. Native split primitives check it again.

Full-outline comparisons use the corners of the outer and inner loops. Subdividing a straight
edge leaves its outline and the full-match minimum edge check unchanged. A piece of a native cut is
matched to its planned outline by the same corners, because cutting a neighbouring Face up to a shared
edge adds a vertex to it. Geometry stamps use the corners for the same reason.

**When Zones only touch.** For a potential sliver or an undecided overlay, Solve checks the original
outlines in their shared plane. For nearly parallel Faces it uses the plane halfway between their
directions. At each point of the common area, measure the shortest distance to
each Face's boundary, including holes. The largest distance found on either side is the depth.
At or below the point tolerance (0.0254 mm), Solve treats the contact as a touch and reports nothing.
A deeper tip counts even if the rest is narrower. At a reentrant corner the distance may be diagonal.
This check never moves a corner or changes the pieces of a cut. Split walls at grade keeps its
stricter rule and leaves a wall whole even for a contact too shallow for Solve to report.

**What Solve cuts.** Two Faces may have any outline without a self-crossing, concave or with holes, and may
share several separate regions. Each region becomes one Surface pair. The first region's `pair_id`
derives from the two Face ids, and each later one adds its number. Every Face the cut would make must be at
least 0.01 m2 and nowhere narrower than 0.01 m, or the whole pair is skipped as
`adjacency.sliver_skipped`. When planning a cut, outlines coincide only within roundoff (1e-9 m).
A wider mismatch in a remainder is judged as a strip of its own. Solve reports `adjacency.unsupported_shape`
where a region touches itself at a point, and where the cut would be drawn round a hole the Face already has.

A Face is cut with lines, whether into one region or several. Every outline is broken at each corner
that lies on it, each stretch is drawn once, and nothing is drawn along the Face's own boundary
([why](SKETCHUP_HOST_BEHAVIOR.md#cutting-one-face-into-regions-that-touch)).

A cut the host does not make as planned stops Solve with `geometry.split_failed` and retains nothing.
The message names the Faces it stopped on with their Zones, and the detail lists the references as
`faces` and `zones`. Inside `operation.failed`, that detail is the outcome's `detail.detail`.

**Adjacency pair.** Each side of a Surface pair stores the same `pair_id` and both directed
endpoints:

```json
{ "schema_version": 1, "pair_id": "adj_...",
  "self": { "zone_id": "zon_a", "zone_path": [1], "entity_path": [11], "entity_id": "fac_a" },
  "counterpart": { "zone_id": "zon_b", "zone_path": [2], "entity_path": [22], "entity_id": "fac_b" },
  "self_geometry": { "digest": "sha256:...", "area_m2": 12.0 },
  "counterpart_geometry": { "digest": "sha256:...", "area_m2": 12.0 } }
```

The geometry digest covers the world plane, oriented normal and the corners of every outer and inner
loop, in SI, with negative zero normalized and coordinates quantized to 0.001 mm. Each loop is rotated
to its lexicographically smallest corner with its direction kept, and holes are sorted by their
canonical corner sequence. A vertex on a straight edge is no corner, so a cut beside a paired Face, or a
user dividing its edge, leaves the pair `current`. Stamps written before API 1.140 cover every vertex.
Both forms are accepted, and they are the same digest for a Face with no such vertex, so nothing is
migrated. The exception is an older stamp of a Face that already had such a vertex: it still goes `stale`
when one is added or removed, and Solve replaces it. A digest detects change; it never locates or substitutes a target.
Face area is the world-space outer-loop area minus actual inner-loop areas. Glued component
cutouts that do not create inner loops do not reduce this gross area. SDK `Face#area` is not
the source for this value.

**Solve recovery.** Explicit Solve may recover a changed stored endpoint path only when its Zone id
names exactly one live Zone and its Face id exactly one live Face occurrence, both old envelopes
agree on the pair, and every surviving endpoint is in the caller's scope. Retirement and new
pairing share one transaction. Geometry never selects an identity.

**Splits and copies.** A native split copies the whole Face dictionary to every piece, so copied
`fac_` ids and adjacency envelopes are ambiguous data, not relationships.

- A plugin-owned split keeps the existing Face id on the piece that keeps the original persistent
  id; every other piece gets a fresh id. If the original persistent id does not survive, every
  piece gets a new id and the old endpoint is retired, after incoming references are checked.
- Non-Surface core fields and `user_data` copy to the pieces; installed extension data follows its
  copy rules. Unsafe or unavailable extension data refuses the operation before any write.
- Split walls at grade follows the same id rule for each wall it cuts, but extension data it cannot copy leaves
  that wall whole, with the copy's refusal code as the wall's reason, rather than refusing the run. When it joins
  the pieces of an earlier cut, ids follow the side, not the native id: each new piece takes the record of the old
  piece on its side that it overlaps most, the larger overlap keeping that piece's Face id and any other taking a
  copy with a fresh id, and an old id no new piece keeps is removed after incoming references are checked
  (see "Grade").
- Every copied adjacency is removed before new pairs are proposed. A surviving counterpart must be
  in the declared mutation scope or the operation refuses. Geometric similarity never keeps a pair.
- Split identity repair keeps one identity, using the stored original endpoint path or an explicit
  choice when that proof is absent; a choice that conflicts with stored proof refuses. It retires
  invalid envelopes on the pieces and their counterparts and creates no pairs.
- A copied Zone is ambiguous until it is made independent. Make Zone independent
  (`ph_composer.zones.make_independent`) makes the occurrence's own Group unique when it shares its
  Faces, and each Group inside it that still shares its contents, then gives it and its members new
  ids, updates stamps and retires copied pairs, as one step; the other occurrence keeps its id, Faces
  and pairs. It refuses a Zone inside a component, a Zone inside a still-shared parent Group, member
  Faces inside a component or a locked Group, a nested Zone, a lock and an id held only once, each
  with its prerequisite; the Zones read offers it only where its plan succeeds. Identity repair (`repair_identity`) remains for scripts and refuses shared storage.
  Both derive the new Zone id from the occurrence path and each new Face id from the id it was
  copied with (not its entity path, which Make Unique replaces), so a preview's ids hold at apply.
- Limited Restore regroups only stamped Faces and their bounding edges, and stamped nested
  containers, in one parent context and recovers only the Zone id, Building-Segment, Level and a new
  default name.

**Reconciliation.** Zones keeps one state object per session. Observers only mark what changed
dirty and queue a deferred pass, which reports missing or duplicate ids, changed paths and stamps,
and stale pairs. It emits findings and cache invalidations and never solves or edits
classification. It rebinds identity in one case only: a Zone copied natively during the session is
made independent by the copy watcher, through the registered Make Zone independent action as a
host follow-up joined to the copy (D-1). A copy is an occurrence the gesture added whose id one
original holds; a duplicate already in the Model, a copy whose path crosses a ComponentInstance and
anything Undo or Redo restores are left alone. The repair joins the latest transaction; if an
unrelated operation committed before the deferred pass, undoing it takes the repair back with it, and
the watcher tells the user the copy is read only again. A plain Group copied whole is first isolated
through `ph_composer.zones.isolate_copied_group`, joined to the copy ("Space membership"). Spaces follows the
same rule for a Space Group copied alone or inside a copied plain Group (its `CopyWatch`): the Space is made
independent through Make independent with the next free number; a copy inside a component keeps its finding with
one notice, and a Space below a Zone the same gesture copied is left to that Zone's transition. The
Spaces and Zones watchers hear the copy through the session's `container_added` host event, which
reports each Group or ComponentInstance added to any container. Windows' `HostWatch` hears a pasted
Unit the same way and a moved one through `instance_modified`, and returns a Unit that has left its
Face (`units.return_to_host`, D6 of the usability walkthrough) as a follow-up joined to the gesture;
one it cannot return gets a notice in SketchUp and keeps its finding.

**Host follow-ups.** `HostFollowUp.run(session, action, params_list)` is internal; nothing registers
it where the panel or the API can reach it. It runs the registered action's handler once per params
into one proposal, so any refusal declines the whole gesture before a write. It accepts only steps
that answer `restore` and no record changes, applies them in one transparent operation, and never
aborts: whatever a step raised, the steps that started, the failing one included, restore in reverse and the
operation commits. A step that never applied is not asked. It answers an
internal result (`completed`, `refused` with the code and message, or `failed` with whether every step asked
restored) for the caller's notice, not a public outcome, because storage isolation done before
the failure remains.

### Grade

Split walls at grade cuts every exterior wall a grade crosses: the part below becomes Ground and the part above
Outdoors. The grade is a height on the SketchUp blue axis, or a surface the user drew and selected: Faces, Groups or
components outside every Zone, at the Model root or in the active Building Version (`Scope#site_path_refusal`, as
Shading's site paths). Both are a height at each point in plan (`Zones::Grade::Surface`). A surface is read as
the triangles of `Face#mesh`, at most 50,000, less those within 1° of upright, which are the risers of steps.

A wall is a Face of type Wall whose boundary is Outdoors or Ground, in the checked Zones or in every Zone of the
active Building Version. Surface, Adiabatic and AttachedZone walls are not read; Faces with no type or boundary are
counted and skipped. The geometry is pure (`zones/grade/`), in each wall's own plane:

- **The line.** A wall is upright within 0.1°. Its foot is cut at every triangle edge it crosses, and each length
  takes its heights from the one triangle under its middle. A point in no triangle reads any within 1 mm in plan,
  so a surface drawn with a hole exactly at the walls reaches them. A length the surface does not reach leaves
  the wall whole (`grade.surface_missing`), as does one with two heights over 1 mm apart
  (`grade.surface_ambiguous`). Where two lengths meet more than 1 mm apart the line steps straight up or down.
  The line is simplified to 10 mm, keeping both ends and every step, so neighbouring walls meet at their corner.
  A wall leaning more than 0.1° is cut by a height only (`grade.wall_leans`).
- **The pieces.** The outline is split into upright strips at every corner, every point of the line and every
  crossing, and each strip into trapezoids below or above the line; trapezoids on one side that share an upright
  edge are one piece. A piece under `Overlap::MINIMUM_AREA_M2` or `MINIMUM_WIDTH_M` thick or wide changes side,
  the smallest first, so it stays with its neighbour. A hole the line crosses leaves the wall whole
  (`grade.wall_hole`); one wholly on one side stays with that piece.
- **What only the Model knows**, for a wall the split would change: the `target.*` refusal a write to it meets
  (`Occurrences.write_refusal`), a glued component whose definition bounds reach below the line
  (`grade.component_below`), and another Zone's Face that `Overlap.between` finds touching it
  (`grade.touches_zone`). A cut wall whose extension data cannot be copied to a new piece, tried with its own id
  (`copy.rule_missing`, `extension.*` or `reference.invalid`). A component glued to a cut wall whose box middle lies
  on no piece above (`grade.component_below`). Each leaves the wall whole, with its reason.

`ph_composer.zones.grade.plan` answers, for a grade and optional `zones`, `exempt` and `include` Face
references, a `summary` of every wall (counts by result, `changes`, the walls a split would change,
`boundary_changes`, `ground_wall_area_m2`, `unclassified`, and the first 50 Outdoors Floors wholly below grade with
their total; a Floor is below when its corners, the middle of each triangle of its mesh and the middle of its
corners, where that lies on it, are all below the surface) and a page of `walls`, only those whose result is in the
optional `results` when it is given: each its reference,
`result` (`cut`, `ground`, `outdoors`, `exempt`, `left`), `changes`, `reason` (`{ code, message }` or null), the
areas below and above the line and `line_m`. A wall that already matches the grade is reported as it stands, with
`changes` false. A wall joined from the pieces of an earlier cut (below) is one row, naming its first piece in
`reference` and every piece in `joins`; `joins` is null for a wall that is one Face. It reads only.
`ph_composer.zones.grade.get` answers the saved grade and any saved surface path that
no longer resolves, or now lies in another Building Version, and `surface_label`, what the saved surface is: the
name of its one Group or component, or how many Faces it holds. `ph_composer.zones.grade.selection` answers
SketchUp's selection, through the open edit context, as `surface` paths with the same `label`, refusing as a
surface read refuses.

**The dialog's viewport.** `ph_composer.zones.grade.show` draws the grade line for a plan's inputs with its own
overlay (`Grade::Lines`, a second `Faces::LocateHighlight`): on each wall cut, solid, and on each wall left whole
that has a line, dashed, along the edges its pieces below and above share, so it stops at the outline and its
holes. A selection change, a Locate or a panel click leaves it. `grade.hide`, a committed change, an Undo, a Redo
and another Model shown clear it. `ph_composer.zones.grade.select_ground` selects every Ground wall the plan reads
inside the open edit context, as `faces.select` does (filtering out-of-context Faces because SketchUp's `Selection#add`
adds them without highlighting them; [measured host behavior](SKETCHUP_HOST_BEHAVIOR.md)), counts in `not_selected`
those resolved walls outside the open edit context, and counts in
`unresolved` Ground walls whose Face reference did not resolve (such as a duplicate Face id, `target.ambiguous`,
dropped by `Faces::Locate.resolve`). The dialog sends it
the grade and Zones alone, because the split saved which walls are left out and leaving out a cut wall joins the
piece the split named. None changes the Model.

`ph_composer.zones.grade.split` takes the same `grade`, `zones`, `exempt` and `include`, and an optional
`expected_grade`, the saved grade as the caller read it; a different one refuses with `target.changed`. A locked
active Building Version refuses the call (`target.locked`); a locked Zone is a wall left whole. It writes what the
plan reads, in one step and one Undo entry named "Split Walls at Grade": every wall the plan changes, the
exemptions and the grade setting. A run that changes no wall writes nothing, the setting included, and adds no
Undo step. It answers the `summary` as the split left the walls, and `left`, the first 50 walls left whole with
their reason, and `left_total`.

- **A cut.** The preview fixes each piece's outline, a `fac_` id for every piece but one, each new id's copy of the
  extension data, one `cut_id` for the wall, and the piece above that holds each glued component. The step
  resolves every wall and checks its record, its outline by corners and each glued component's place before the
  first cut; any difference is `target.changed`. It draws the line through `FaceSplit` with glued components
  allowed, matches each piece the host made to exactly one planned outline by its corners, and checks that the
  pieces keep the wall's area; anything else fails as `geometry.split_failed` and rolls the whole split back.
- **Ids.** The piece left on the original Face keeps the Face id; every other piece takes the next id from the
  preview. When no piece keeps the original Face, the old id is checked as Solve checks it. Each piece keeps the
  wall's type, Assembly, `user_data` and extension data (its copy, on a new id), with the wall's `cut_id`: Ground
  and `side` `below`, or Outdoors and `side` `above`. Every piece gets the Zone stamp.
- **Glue.** The host leaves every glued component on the original Face, whichever piece that is. Each glued
  component whose box middle lies in a piece above is glued to that piece; it must stay glued and must not move.
- **Whole walls.** A wall wholly below grade is set to Ground, one wholly above to Outdoors, and one left out to
  Outdoors with `{ "exempt": true }`. A wall taken back (`include`) loses that mark. A piece of an earlier cut with
  no other piece to join keeps its `cut_id` and is cut as it stands, so it joins a piece that is a wall again later.
- **Running again.** Faces with one `cut_id`, in one Zone and one parent, all still Outdoors or Ground walls, are
  joined when their outlines make one outer loop with any holes inside it, whose area is theirs
  (`Zones::Grade::Rejoin`), and each Edge of the old line between them bounds exactly those two Faces; otherwise
  each is a wall of its own. When the joined wall's cut at the new line traces the pieces as they are, by their
  corners within 0.0254 mm, each with its side's boundary, the pieces are reported as they stand with `changes`
  false, so the same grade changes nothing and any other moves the line.
  Otherwise the joined wall is planned as one: cut, wholly Ground or Outdoors, or left out when any piece is left
  out, with the checks above read over the joined outline and every piece's glued components and extension data.
  It is left in its pieces when an Edge of the old line carries any non-empty `ph_composer.*` dictionary, such as a
  Thermal Bridge, or when erasing the old lines in the run would heal two collinear perimeter Edge halves with
  differing `ph_composer.*` records (`grade.line_assigned`), or when an old Face id it would remove is named, or may
  be named, by another record (that check's code, as `reference.in_use`). The step checks every piece as it was at preview, erases the
  old line (`FaceSplit.join`), and requires the one Face the host leaves to trace the joined outline; anything
  else is `geometry.split_failed`. Which piece's Face the host keeps is not relied on: each piece's record, stamp
  and glue are written from the plan. A cut joined wall's pieces take a new `cut_id`; a whole one has no `grade`,
  or `{ "exempt": true }` when left out.
- **Pairs.** A Face that becomes one side of a Surface pair, by a full match, a cut or a partition, loses `grade`
  and `height_cut`.

**Records.** The Face value `grade` is `{ "exempt": true }` for a wall the user left out, or
`{ "cut_id": "grc_...", "side": "above" | "below" }` for one piece of a cut wall. It is not exported. The grade last
used is the Model setting `ph_composer.zones_grade` (`ModelSettings`): `kind` (null, `height` or `surface`),
`height_m` and `surface_paths`, root-to-entity persistent-id paths. One setting serves every Building Version.

### Cutting walls at a height

`ph_composer.zones.faces.split_at_height` cuts chosen Wall Faces at one or more heights on the SketchUp blue axis
while keeping each piece's boundary condition, Assembly, Attached zone, opaque shading factor, `user_data` and
copied `extension_data`, in one step and one Undo entry named "Split Walls at Height". It handles construction
changes that stay above grade or keep their boundary condition (such as a concrete stem wall under a framed wall, a
masonry base or a floor band).

- **Targets and heights.** `faces` lists 1 to 500 `FACE_REFERENCE` values (deduplicated). Every chosen Face must be
  a classified Wall whose boundary condition is `Outdoors`, `Ground`, `Adiabatic` or `AttachedZone`; unclassified
  Faces, other Face types and `Surface` Faces refuse with `validation.failed`. Give exactly one of `height_m`
  (a number, or `null` to remove an earlier height cut) or `heights_m` (up to 100 numbers at least 10 mm apart,
  or `[]` to remove an earlier height cut). A locked active Building Version refuses with `target.locked`; a locked
  Zone leaves its walls whole.
- **Geometry and Windows.** Pure geometry (`zones/height_cut/geometry_pure.rb`) reuses `Grade::WallLine`,
  `Grade::Pieces` and `Grade::Rejoin`, applying the same 0.01 m² and 10 mm sliver rules and leaning-wall flat cuts
  (a wall too near level is left whole with `face.cut_wall_level`; a crossed hole leaves it whole with
  `face.cut_wall_hole`). Glued components (such as Windows) wholly above, wholly below or between cut heights,
  including sills or heads touching a cut height within 1 mm, are re-glued in place to their holding piece; a
  component crossing a cut height or whose box middle lies on no piece leaves the wall whole with
  `face.cut_component_crossed`. Touching another Zone leaves the wall whole with `face.cut_touches_zone`, and
  uncopyable extension data leaves it whole with its copy refusal code.
- **Moving and removing cuts.** Naming any piece (or all pieces) of an earlier height cut collects every eligible
  joinable sibling sharing the same `height_cut.cut_id`, `boundary_condition` and `attached_zone_id` in the same
  Zone and parent (preserving any seam that now separates different boundary assignments), verifies
  `FaceSplit.edges_between` bounds only faces from different bands (preserving any later native cut inside one band)
  and `Grade::Rejoin.outline`, and joins them before cutting at the new height(s) or leaving one whole Face. When
  the band count is unchanged, each new piece stays on its matching band (preferring overlap within that band) so
  moving a floor band preserves its Face id and Assembly even without overlap; when the band count changes or a cut
  is removed, each piece takes the old piece with the largest overlap across all bands, tie-breaking by the highest
  band. Repeating the same height(s) changes nothing and adds no Undo step. An Edge on the old cut line carrying a
  non-empty `ph_composer.*` dictionary, or a seam endpoint whose erasure in this run would heal two collinear
  perimeter Edge halves with differing `ph_composer.*` records, leaves the wall in its pieces
  (`face.cut_line_assigned`), and a dropped Face id named by another record leaves it in its pieces
  (`reference.in_use` or `copy.rule_missing`).
- **Records and interactions.** Each piece of a height cut stores optional
  `height_cut: { "cut_id": "hct_...", "band": 0.. }` (zero-based from bottom to top, not exported). Cutting a Face
  with `grade: { "exempt": true }` preserves the exemption on every piece; cutting a piece carrying a grade
  `cut_id` clears `grade` on the new pieces so a later `grade.split` at the same grade does not rejoin and erase
  the height cut. A `grade.split` cut or join clears `height_cut` on rewritten pieces, and `solve_adjacency` clears
  `height_cut` when pairing a Face as `Surface`.

## Handler-side dependency reads

`request.query(name, params = {})` returns a detached registered query result in the caller's
current read or proposal phase. It keeps the same Model session, engine and revision; it does not
re-enter the public dispatcher or open an operation. The target must belong to the caller or to
one of its explicitly required features. Each nested read uses its own owner's dependencies.
Input and result schemas and plain JSON checks still apply. Unknown query names, undeclared
reads and recursive query chains refuse with `operation.query_missing`,
`operation.dependency_missing` and `operation.query_cycle`, respectively. A nested query has no
action proposal and cannot call reference retargeting. View/session state changes remain view
commands; queries never change that state.

Colour-by projections, native menu `available:` tests and `menu_entries` providers receive the
same request with no params and no proposal, built by the shell under the declaring feature's owner
(`HandlerRequest.for`). Features never build one, and none of these callbacks connects to the
public API, so drawing the overlay or opening a context menu issues no caller handle. These reads
do not pass dispatch: they are not refused while the session is busy, and a failing read raises
rather than answering an outcome. The Colour-by service turns a raising projection off with a
notice; the shell logs a raising menu test or provider and leaves out that item alone.

`request.locate(kind, reference, mutable: true, index: nil)` returns the live entity a reference target's
`locate:` resolves, as a `Records::LocatedEntity`: the entity, the collection holding it, its
parent-to-world transform and its parent path. `request.locator(kind)` returns the bound resolver,
which a step keeps and calls again on the live Model at apply, where it has no request.
`request.locate_index(kind)` returns the owner's read-phase index, or nil, for a caller locating
many references before it proposes anything. All three apply
the `query` rule: the target must belong to the caller or a feature it requires
(`operation.dependency_missing`); an unregistered kind refuses with `reference.invalid` and a target
with no resolver with `operation.locate_missing`. The owner's `target.*` refusals pass through
unchanged. A located entity is for reading geometry and gluing to; its records stay the owner's to
write (context/EXTENSIBILITY.md, "Entity-owned reference targets").

A handler request is frozen. The foundation derives a nested one with `request.with(params:,
owner:, proposal:, engine:, query_stack:, selection:)`, which shares the caller's memos. Pass values to
feature operations as arguments. See [the contributor contract](EXTENSIBILITY.md) for the
existing scope and nested move exceptions. Only the shell constructs a handler request.

`request.memo(key) { ... }` computes a value once per request and shares it with the nested reads
and callbacks the request makes. A memo is keyed by the current owner, so two features cannot
collide, and by the current engine, so a value read through one engine is never reused under a
projected one (a library callback's). A memo does not observe writes the request stages after
computing it. Memos end with the request. During one Colour-by rebuild, a feature's
[readouts with declared record kinds](EXTENSIBILITY.md#colour-by-readouts) derive from a single
request. Each gets its own query stack and only selection readers receive selected paths.

`request.shared_walk(key) { ... }` runs one walk of the live Model for every read of a pass that cannot
pause: the export preflight, all its contributors included. `key` starts with the id of the feature that
owns the walk, and the walk is kept per Scope until the pass ends. Its value is not detached and can hold
live entities. The block is given whether the value is kept: freeze its records and paths then, and only
then, so that no reader changes what the next one sees and a panel refresh does no work for a value it
drops. A walk that raises is not kept, so each reader meets the refusal itself. Any other request walks
anew, as does a panel build, which the user can edit between turns, and a request with a proposal.
`Zones::Index.for(request)` is the shared Zone walk: a contributor's preflight reads the Zones through it.
`Export::MetadataCheck.record_carriers(request, skip:)` is the shared walk for every entity carrying a
record, which `entity_records(carriers, store)` reads one store from.
`Export::GeometrySnapshot.shared(request, keep:)` is the shared export snapshot, below under `GeometrySnapshot`.

Within one panel snapshot build, plain section queries and their dependency reads
share successful validated results with the same query name and canonical params. Each caller
still passes its own admission, params and dependency checks and receives detached data.
Reads that use request memos or projected callbacks, and results affected by the recursive
call chain, stay local to their original request. A background build keeps its cache across
timer turns and closes it when the build completes or is canceled. Standalone API reads,
native menu and Colour-by reads, and reads through a proposal or a projected engine keep their
own request scope.

## Compound proposals

Feature handlers do not write the Model; they add steps to an `Operations::Proposal` of detached
values: record changes, named geometry steps with explicit targets and created-entity slots, the
declared mutation scope, affected references and findings. A proposal participant is a step another
feature composes into its own action's proposal, so a cross-feature effect stays in one proposal and
one Undo step. It adds its changes to the proposal and returns a detached JSON result.

**Participants.** A feature declares one with `feature.proposal_participant(name, description:,
params:, result:, refuses:, examples:, participants: [])`, validated as an operation is. No client
calls it: discovery lists it under `participants` and `describe` returns its contract with `kind`
`participant`. An action, query or participant that calls one names it in `participants:`.
Registration refuses an edge to a participant that is not installed or in the batch, or whose owner
the caller's feature neither is nor requires (`registration.missing_dependency`), and participants
that name each other in a cycle (`registration.cycle`). An operation's published refusals are its
own, the codes of every participant it names through their own edges, and each such participant's
`participant` common set.

A handler calls `request.participate(name, params)`. The foundation checks, in order: the
participant is installed (`operation.participant_missing`); the request has an active proposal,
which a query never has (`operation.proposal_required`); the caller's feature owns or requires the
owner (`operation.dependency_missing`); the calling declaration names it in `participants`
(`operation.participant_missing`); the call is not recursive (`operation.participant_cycle`); the
params match (`params.invalid`). The first that fails is the refusal. The handler then
runs as `->(request, proposal) { value }` under the participant's owner, with an engine projected
from the caller's (`engine.projected(proposal, writable_kinds:, refusal_code:)`) that reads the
proposal's view and stages writes only to catalog kinds the owner registered; any other write
refuses with `proposal.foreign_write`. The same confinement holds however the handler writes: while
it runs, the proposal's change set refuses any record write outside those kinds, a direct
`proposal.put` included (`Records::ChangeSet#guarded`). A projection may derive a further one for the
same proposal, which is how a participant delegates to a kind owner's callback; the callback is
confined to its own owner's kinds for the length of its call. After the handler returns, every
write, step and finding proposed before the call must be unchanged, steps by identity and by
descriptor (`proposal.contribution_replaced`), and the result must match its schema or the call fails. The
caller receives a detached copy. Any failure refuses the whole proposal, so a caller that rescues
it still writes nothing, and a later successful call does not clear the refusal. The outer
dispatcher remains the only owner of the transaction, retry and outcome; a participant opens no
operation. Memos are keyed by engine and owner, so a participant's start empty; a caller's memo
computed before the call is not refreshed by what the participant stages.

Preview builds and validates the proposal without opening an operation. Invoke rebuilds it from the
same inputs and refuses if the revision, edit path, resolution or expected values changed, or if a
supplied preview digest no longer matches (`proposal.changed`). The order is fixed: request,
session, capability and revision; resolve the whole scope and refuse non-unique targets;
participants add their changes; steps validate projected records, references and geometry
feasibility; compute the digest and capture the scoped pre-image; run the commit checks; then open one
operation, apply the steps in order, resolve created slots, read `affected` and commit. No step or
scope is called after the commit, so nothing one raises can replace a committed answer. Each step
validates its own writes. A step whose final references exist only after an earlier part of it runs (Make Unique creating a copy's
Faces) binds the logical change instead: preview and digest cover its id mapping and record contents,
keyed without those references; apply rebuilds the plan from the live entities with the same mapping, refuses
`target.changed` if any record differs, and completes `affected` with the final references.

The pre-image fingerprints the declared containers: kind, persistent id, parent path,
transformation, loops and every `ph_composer.*` dictionary. Coordinates are rounded to six decimals
in SketchUp's internal unit and transformations are compared exactly.

When a step can name the existing entities it changes, pass their full paths to
`Operations::EntityScope.for_member` or `.for_members`, or give the parent path and direct persistent ids
as `members:`. Include the container when changing its contents. For example, Classify includes the Zones
on both sides of a retired Surface pair. Create Space includes the Faces and their bounding Edges, and
Make Piping group and Make Ducting group include the Edges and any Faces they erase. A destination that
only receives a new Group takes `members: []`. Omit `members:` to read the entire collection when the
step can affect surrounding geometry, as when exploding a Space. Two steps on one path get the union of
their members, with a full read taking precedence.

Each named member is compared in full. Elsewhere a Group or component holding no record is compared by
its own row and direct entity count. After an abort the check reads it again to verify it still holds no
record. Loose Edges at the Model root keep their full fingerprint even outside the selection. SketchUp
can [take bounding Edges with grouped Faces](SKETCHUP_HOST_BEHAVIOR.md), and a count would miss a
displaced or replaced Edge.

An error before the operation opens, a step's `descriptor`, a scope's `capture` or a start SketchUp refuses
included, is `effect: none` and answers as one the handler raises does: a `CodedError` is `refused` with its
own code, a plain `UserError` is `refused` with `validation.failed`, and anything else is `failed` with
`operation.failed`. After an abort, a matching fingerprint is `rolled_back`. Any mismatch or unreadable
target is `unknown` with `operation.rollback_unverified`. Dispatch never attempts a best-effort repair
after an abort.

**A definition delete handler** calls `request.retarget_references(kind, from: old_id, to: replacement_id)`
inside an action or preview. `to: nil` requests explicit clearing. Both non-null identities must
resolve before any retargeter runs. Every matching `FeatureScope#reference_retargeter` handler
runs in declaration-name order with its own owner on the request, the caller's proposal, and
`from:`/`to:` keywords. It adds validated rewrite steps and returns a `Records::ReferencePlan`.
The foundation combines final entity occurrences belonging to each retargeter's owner, refusing
foreign target kinds or duplicate occurrence rows. The
caller passes that plan to `engine.propose_delete(..., reference_plan: plan)`. Catalog rewrites
already in the proposal are read through its change set. The engine still refuses any incoming
reference left in the final projected state. A retargeter failure marks the proposal refused;
rescuing it does not permit a partial write. The definition feature names no referrer.

**Transition contributors.** A feature that owns records inside another feature's entity joins that
owner's change to the entity without the owner naming it. The owner names a transition, a dotted
string whose prefix before the last segment is its feature id, and lists it on each action that emits
it (`transitions: [...]`). A contributor declares `feature.transition_contributor(name, transition:,
refuses: [])`; registration refuses one whose feature neither is nor requires the emitting feature
(`registration.missing_dependency`), and an action listing a transition of another feature. The
emitting handler adds its own step first, then calls `request.contribute_transition(transition,
description)`; only an action that lists the transition may. Every contributor runs in name order
under its own owner, inside the caller's proposal, with a detached copy of `description` and the same
confinement as a participant: an engine and change set that write only its owner's kinds, and every
earlier write, step and finding unchanged afterwards (`proposal.foreign_write`,
`proposal.contribution_replaced`). It returns the references it affects, each `{"kind", "id"}` of a kind
it owns. Every step it adds must answer `restore`, since a transition can run inside a host follow-up
that cannot abort; there the follow-up asks every step that started to restore, the failing one included, in reverse,
even after one restore fails. Any failure refuses the whole proposal. An emitting action's published refusals add each
contributor's `refuses` and the two guard codes. A contributor's step usually cannot hold entity
references from preview, because the owner's step replaces them; it binds logically and re-resolves at
apply, as the paragraph above describes.

`ph_composer.zones.occurrence_independent` is emitted by `ph_composer.zones.make_independent`, for
the explicit action and for the copy watcher's follow-up, after storage is isolated. Its description
is `zone_path`, `old_zone_id`, `new_zone_id`, `mapping` (every old Zone and Face id to its new one),
`revision`, `copy_added` (the containers one native copy added, by persistent id; empty for an explicit call)
and `references`, the Zone's and Faces' new records as typed `{kind, key, record}` entries
for remapping a child's own references. Windows contributes `ph_composer.windows.units.follow_zone_copy`:
every Unit inside the occurrence whose id another occurrence holds gets a new id, and copied payloads
are remapped across the copy.

`ph_composer.zones.segment_settings_saving` is emitted by every `ph_composer.zones.save_segment_settings`
after Zones staged the General values and before it stages any settings payload. Its description is
`building_segment_id` and `extension_payloads`, the payloads by namespace as the Save sent them. A section's
owner answers it to write records of its own kinds that a payload is about to name, since Zones resolves each
payload's references as it stages it (Programs stores an unwritten default there); it never writes the Segment.

`ph_composer.zones.segment_settings_saved` is emitted by `ph_composer.zones.save_segment_settings`
after Zones staged the Segment's General values and every settings payload. Its description is
`building_segment_id` and `namespaces`, the namespaces whose payload changed, sorted (empty when
none did). A settings section's owner answers it to add its own side effects in the same Undo step
(context/EXTENSIBILITY.md, "Building Segment settings").

`Records::ReferencePlan.new(entries:, removals: [])` preserves replacement and addition entries
as typed `ReferenceEntry(kind:, key:, record:)` values. A removal is a separate typed
`ReferenceRemoval(kind:, key:, before:)`, with the complete expected record, including metadata.
It never supplies a nil record or hides every occurrence of a UUID. All entry and removal
kind/key pairs must be distinct. The engine admits only registered entity reference targets and
validates both final entries and removal pre-images through their target validators. Projection
requires exactly one current occurrence at each removed kind/key and an exact full-record match;
missing, ambiguous or changed occurrences refuse. Other occurrences sharing the removed UUID
remain in the projected inventory and still participate in resolution and incoming-reference
checks. The owning feature adds the actual removal steps to the same proposal; the plan alone
does not remove entities or write dictionaries.

Nested catalog references use the same `Records::Reference` declaration, supplied separately
from fields through `RecordKind.new(..., references: [...])`. For example, key
`layers[].segments[].material_id` visits the id in each segment; cardinality describes each leaf
(`one` for a string, `many` for an array of string ids). The JSON Schema remains on the containing
`layers` field. Registration refuses unreachable paths or incompatible cardinality. Validation,
incoming scans and collection duplication follow only declared leaves. Metadata strings that
happen to equal an id are preserved. Existing top-level field references retain their shape.

## Library providers and catalogs

The binding numbers and refusal order of the `ph_composer.library` foundation feature. The
contributor contracts are in [EXTENSIBILITY.md](EXTENSIBILITY.md), "Library providers and kind
adapters"; the runtime shape is in [TECH_STACK.md](TECH_STACK.md), "The library provider seam";
the file envelope is in [LIBRARY_FILE_FORMAT.md](../docs/LIBRARY_FILE_FORMAT.md).

| Limit | Value | Over the limit |
| --- | --- | --- |
| One library file, read or written | 32 MiB | `library.file_too_large` |
| One provider's catalog, aggregate bytes | 64 MiB | `library.catalog_too_large` (file provider), `library.catalog_budget` (admission of any provider) |
| One provider's catalog, rows | 20,000 | `library.catalog_too_many_rows` (file provider and export), `library.catalog_budget` (admission) |
| Per-machine provider setup, stored | 256 KiB | `library.setup_too_large` |
| Contract, wire and fingerprint versions | 1 | `registration.*` at install |

An over-budget catalog is refused whole, never truncated. Every provider's response passes the
same admission before it is published: budget, then duplicate record ids and unsupported wire
versions withheld per library and kind, then per-row schema normalization and the adapter's
semantic check. Third-party text never passes admission; diagnostics are reduced to the fields
`code`, `kind`, `library_id`, `record_id` and `index`.

**Catalog notes.** Admission and the file reader attach notes to a published catalog instead of
failing it. Withheld libraries are listed under `unavailable` with `library.duplicate_record_id`,
`library.identity_conflict`, `library.kind_unavailable`, `library.kind_schema_missing`,
`library.kind_schema_unsupported` or `library.kind_malformed`. Skipped or trimmed rows are listed
under `warnings` with `library.row_required_invalid`, `library.row_optional_invalid`,
`library.unit_invalid`, `library.row_semantic_invalid` or `library.row_label_invalid` (the adapter's
`display_label` gave no nonblank text; row skipped), or
`library.row_optional_absent` and `library.row_fields_omitted` (row kept). `library.row_semantic_invalid`
is also an outcome-table code: admission consumes it and skips the row, while an adapter reused
outside admission may raise it as an operation refusal. Copy/review and in-file resolution declare
it because they call mapping/fingerprint and local-read paths. Library export normalizes adapter
errors to `library.adapter_invalid`. Other catalog-only notes are data, not raised operation errors.
A folder provider
skips an unreadable or invalid file with a code-only warning carrying that file's outcome code,
such as `library.file_malformed` or `library.format_invalid`. These are the notes the file
provider and admission produce; another provider may add its own `library.*` codes, which
admission passes through reduced to the note fields. A note is not an outcome.

**Other file formats.** A registered file format (EXTENSIBILITY.md, "Library providers and kind
adapters") reads a file into the envelope before these checks, and its notes join the warnings. The
PH-Navigator reader (`ph_composer.navigator_project.project_file`) leaves out each row it cannot translate with
`library.row_semantic_invalid` and the row's `record_id`; it refuses a draft or a project with no project
number as `library.format_invalid`, and a schema other than 11 as `library.schema_unsupported`. Its library id
is `ph-navigator.` and the first 16 hex digits of the SHA-256 of the project number; no public answer carries
the number. `ph_composer.library.providers.replace_file` points a library added from one file at a newer file
the user chooses, keeping its id and label. The configured file is read again first: the newer one must hold
the same library id, or the command refuses as `library.identity_conflict`; a configured file that can no
longer be read refuses as `library.file_unreadable`, and a folder library as `library.provider_unavailable`.

**Generations.** A session holds one generation counter shared by every provider and kind. A
successful refresh publishes the next integer as an immutable entry, with state `loaded` or
`empty`. A failed refresh keeps the previous entry unchanged except for state `failed` and a
failure carrying its code and a fixed message; a provider exception that is not a `library.*` error becomes
`library.provider_failed`. An entry never read has generation null and state `unloaded`. Setup
changes drop the affected provider's entries in every open session. Nothing is cached to disk.

**Hosted catalogs.** A contract version 2 provider's catalog is loaded by a timer-polled load
(`library/connection/load.rb`). The load command answers `loading` at once. A complete admitted
snapshot publishes the next generation as `ready`, with or without rows, and names its `snapshot`. A
failed load leaves the published generation and rows unchanged and reads `stale` with its failure, or
`unavailable` when nothing was published; a cancelled one reads `cancelled`. A load that has not
answered after 120 seconds fails with `library.load_timeout`. A poll that finds the session closed,
the connection generation moved on or a newer load of the same catalog ends without publishing, whether it
answered or raised. The
load command refuses `library.connection_required` or `library.reauthorization_required` unless the
connection is connected; a refused `begin_load` also marks the catalog as a failed load. A snapshot whose source revisions do not name each row once with a positive
integer fails whole with `library.source_revision_invalid`.

**Pages.** `catalog` and `in_file` page through `shell/pages.rb` like every other list: `limit`
(default 100, maximum 500), `cursor` and `next_cursor`, with `total` on every page. Rows keep the
provider's order; a cursor is bound to the generation it was read from, and an `in_file` cursor to
the Model revision as well. A reload refuses it as `library.catalog_stale` when the caller names the
generation, and as `query.cursor_expired` otherwise; an edit refuses an `in_file` cursor as
`query.cursor_expired`.

**Copy.** `ph_composer.library.copy` runs inside the ordinary action order of "Compound
proposals". Its own checks run in this order, each refusing the whole proposal:

1. The named kind has an installed adapter (`library.kind_unavailable`), and the named provider
   is configured and serves it (`library.provider_unavailable`, `library.kind_unavailable`).
2. The supplied `generation` equals the current one (`library.catalog_stale`).
3. Exactly one row has the named library and record id (`library.row_unavailable`).
4. The adapter maps the row to valid mapped values and a lowercase SHA-256 fingerprint
   (`library.adapter_invalid`).
5. The resolver runs: exact source identity (provider kind, library id, record kind, record id)
   first, then a case-insensitive name match and mapped-value equality. Outcomes are `create`,
   `reuse`, `review_required`, `ambiguous_source` and `ambiguous_name`. A stored fingerprint of
   another version reports no comparison rather than a change.
6. The choice, which is required, must fit the outcome. A read of the resolution is `in_file` or
   a preview, never a copy that writes nothing. A supplied `local_id` that is not a reviewed candidate
   refuses first (`library.local_choice_required`); an unknown choice is `params.invalid`. `create` needs outcome `create` (`library.review_required`);
   `keep_local` and `use_library` need one reviewed candidate (`library.local_choice_required`);
   `use_library` needs the candidate's reviewed `expected_values` (`params.invalid`).
7. For a version 2 source and a `create` or `use_library` choice, the use check: the catalog must
   have been loaded under the current connection generation (`library.reload_required`); the
   provider's `authorize_use` must answer `allowed` (`library.reload_required`,
   `library.reauthorization_required`, `library.provider_unavailable`, `library.provider_invalid`
   for another answer, or a code it declares); and, measured from the start of that request, within
   5,000 ms (`library.use_expired`) with the same connection generation (`library.connection_changed`),
   destination Model (`library.model_changed`) and loaded snapshot (`library.selection_changed`).
8. The owner's callbacks run with validated params (`params.invalid`) and results
   (`library.callback_invalid`), then assignment when requested
   (`library.assignment_unavailable` when the adapter has none). A version 2 copy then repeats the
   step 7 window and identity checks, and registers them as a commit check that Dispatch runs again
   immediately before the native transaction, after every participant has staged; its `source`
   carries `source_revision` and `source_revision_schema_version`.

**Library dependencies.** A kind whose rows name records of other library kinds declares them on its
adapter (`Declarations::LibraryDependencies`: `kinds`, `list(mapped)` and `remap(mapped, ids)`,
`library/dependencies.rb`); registration refuses an undeclared or own wire kind
(`registration.missing_dependency`, `registration.schema_invalid`), and `describe` names the kinds. A row
names each such record by its wire record id in the same library; its local copy names the local
record. The Programs kinds are the shipped example: a Program names its Schedules.

- *Resolution* compares the incoming values in local terms: each dependency that already has a local
  copy from the same source (exact source identity) is named by that copy, the others by record id.
  The fingerprint stays the row's own, as its attribution stores it.
- *Copy.* A `create` or `use_library` choice copies each dependency first, in the same proposal and
  Undo step, then the row with its references remapped, and answers `dependencies`, each one's kind,
  record id, local id and outcome (`created` or `reused`). A dependency is read from the current loaded
  catalog of its kind from the same provider and library; a record that catalog does not hold, or a
  kind never loaded, refuses the whole copy as `library.dependency_missing` with its `kind`,
  `library_id`, `record_id` and `catalog_state`. It resolves as a row does: `reuse` takes the local
  record unchanged, `create` copies it (its own dependencies first) with its own attribution and use
  check, and any other outcome refuses as `library.review_required` naming it, until that record is
  replaced from the library (`use_library`, which gives it the source) or renamed. Each record is copied once per copy, however many references name it; a cycle
  refuses as `library.adapter_invalid`. `keep_local` copies nothing. A reused dependency is taken as it
  stands locally, and a row's fingerprint covers its references, not the referenced records' values, so a
  change in the library to a Schedule alone shows on that Schedule's own resolution, not its Program's.
- *Export.* A library export writes each record a written row names, and theirs in turn, even when the
  selection or `kinds` leaves it out, so the file supplies every dependency; one it cannot write (a record
  without a label) refuses the export as `library.dependency_missing`. A declared part's map
  that a row leaves out is listed among the omissions as `<path>.user_data`, such as `devices[].user_data`.

**Assemblies and Window Types.** `assemblies` (`features/assemblies/assembly_library.rb`) and `window_types`
(`features/windows/type_library.rb`) name their products as dependencies: an Assembly's Layer-Segments their
`materials`, a Window Type's elements their `glazings`, `frames` and `psi_install_types`. Neither assigns. A row's
Layers, Layer-Segments and elements carry the library's own ids, and mapping gives each a local id: one already in
the local form (prefix and 12 letters or digits) is kept, any other becomes the prefix and the first 12 hex digits of
its SHA-256, so a library part maps to the same local part on every copy and replacement, and an air barrier's
`layer_id` follows its Layer. The copied source snapshot keeps the row's own ids, so the Assembly's snapshot schema
takes any nonblank Layer, Layer-Segment and Material id. An element's optional `export_as` and `opaque` go both ways
("Export as"). Mapping checks a Window Type's layout (`Types.layout_problems`)
but not its edge installations, since it also reads and exports local Types and a stored Type may hold a partly
shared edge. A replacement goes through `Assembly::Operations.replace`, which takes whole Layers, or through
`Windows::Authoring.update_type`, so placed Windows follow as they do after a Builder edit, and a refusal there
refuses the whole copy. It writes only the fields the row gave (the keys of its copied snapshot): a field the row
leaves out, such as `notes`, `type` or `install_depth_m`, stays as it is, though a copy takes its default, and each
Layer, Layer-Segment and element whose id stays keeps its `user_data`. An Assembly's colour and photos and a Window Type's product photos are
not in the wire row. A `psi_install_types` row may carry `is_default`, whether it is its library's default
installation: read beside the mapped values, never part of them or the fingerprint, and written false by an export.
A `frames` row may carry `frsi`, the Frame's temperature factor. It is a number a product is complete without
(`Products::OPTIONAL_NUMBERS`): the fingerprint leaves it out while it is blank, so a Frame copied before the field
existed still reads as `same`, and a replacement product need not have it.

**Library import.** `ph_composer.library.compare` reads every row of the kinds `generations` names (each at the
generation given, refused as `library.catalog_stale` otherwise) against the local records, and
`ph_composer.library.import` imports the rows a caller chose, in one Undo step ("Import from Library"), all or
nothing (`library/import_plan.rb`, `library/import.rb`). Both name the generation of every kind the named kinds
depend on, or refuse as `params.invalid`, and read each kind's local records once. A row is compared on the fields
it gives only (its snapshot's keys), here as in `in_file` and copy resolution: a field it leaves out is never
compared, and no shipped kind's replacement writes it. A dependency is compared in library terms: each local record a referrer names is named by the
library record it was copied from (its `source`), or the row it matched by name earlier in the same compare.

| State | When | Choices, default first |
| --- | --- | --- |
| `new` | Nothing here matches (the resolver's `create`) | `create` |
| `same` | Matched by source, nothing differs, the stored fingerprint current | none |
| `link` | One match and nothing differs, by name or with a fingerprint out of date | `use_library`, which writes the local record's own values with the row's `source`, so only the source changes |
| `library_changed` | Matched by source; the fingerprint differs and the values here equal the last import's | `use_library`, `keep_local` |
| `local_changed` | Matched by source; the fingerprint is current and the values here differ from the last import's | `keep_local`, `use_library` |
| `both_changed` | Matched by source; both differ, or the stored fingerprint version or snapshot cannot tell | `keep_local`, `use_library`; no default |
| `same_name` | Matched by name only, with differences | `keep_local`, `use_library`; no default |
| `ambiguous` | More than one local match | `keep_local`, `use_library` with a `local_id`; no default |
| `gone` | A local record whose source names a library of this catalog and this kind, with no row; not for a library whose rows of the kind were withheld | none |
| `blocked` | A row the catalog left out (`reason` its note's code), or one naming a record its library lacks (`library.dependency_missing`, each in `missing`) | none |

A compare row gives `kind`, `library_id`, `record_id`, `display_label`, `state`, `candidates` (each local match's
`id`, label, `differences`, `use_count` and `removed_user_data`, each part id there holding `user_data` the row no
longer holds), `differences` and `removed_user_data` (its one candidate's), `choices`, `default_choice`, `needed_by`
(the rows that name it), `expected_digest` and `use_count`, how many records name it in every Building Version by referring kind
(`Records::Engine#reference_counts`, one pass for the whole compare, kept with its plan). `states` counts every row by state. Pages are bound to
the generations and the Model revision; `compact` gives `difference_fields` for `differences`.

An import item names its row by `kind`, `library_id` and `record_id`, its `choice` (one the row offers),
`expected_digest` (refused as `library.comparison_changed` when the row, its state or a candidate's authored values
changed since) and, where needed, `local_id` and `assignment`, as for copy. A `same` or `link` row also takes
`keep_local` with an `assignment`, so a record already here can be assigned in the import's Undo step. Items run `keep_local` first, then kind
by kind in dependency order, through `Coordinator.apply`, the copy's own review, use check and owner callbacks, so
each hosted row has its own use check. One map of what the import has copied or kept serves every item: a dependency
with its own item takes that item's record, and one named by several rows is copied once. A refusal is the whole
import's, with the refused row as `detail.item` (`kind`, `library_id`, `record_id`) beside the refusal's own detail,
a hosted use check that fails at commit included. Each hosted use check must still hold at commit, within
`Connection::Use::WINDOW_SECONDS`, so a hosted import must commit within that window of its first row. `created`
counts the dependencies items brought too. An import's work grows with its row count, not its square
([#855](https://github.com/ph-composer/ph-composer-skp/issues/855)): each kind's local read is indexed once by id,
source and label (`Library::Resolver::Locals`), and each shipped kind's owner checks a name through `named`, below,
rather than reading its whole kind for each row.
Until several placed Window Types can be redrawn in one operation, the Windows replacement refuses a second Type
whose change redraws its placed Windows when either is resized or exports an element as something else
(`validation.failed`, "Import one Window Type with a new size or Export as at a time").

**Callback write ownership.** A create, replace or assign callback shares the caller's proposal.
Its request's engine is `engine.projected(proposal, writable_kinds:, refusal_code:)`
(`Records::ProjectedEngine`): every read (`find`, `ids`, `named`, `kind`, `view`, `resolve_reference`,
`incoming_references`, `check_identity_removal!`) answers as the proposal would leave the records,
`find` refusing as the plain engine does (`target.not_found` for a record absent there, a staged
delete included, `record.unreadable` for one that fails its kind; `named(kind_id, name)` gives the records holding
a name, for `Records::Names.unique!`, reading the stored records once per proposal, since only `apply` writes
them (`Records::NameIndex`; `skip_unreadable` leaves an unreadable record out, as Programs names are unique among
readable ones)), and a write into another change set or to a kind its owner did not register refuses at once with
`proposal.foreign_write`, as does any record write the callback stages directly into the proposal
while it runs. A local read's projection accepts no write. After the callback returns,
every write, step and finding staged before it must be unchanged; otherwise
`proposal.contribution_replaced`. Local reads get no proposal. Any
refusal inside the coordinator or a callback poisons the proposal, so a rescued error still writes
nothing. `ph_composer.library.copy_into_proposal` applies the same rules inside another feature's
action and refuses without that action's active proposal
(`operation.proposal_required`) or when its owner neither is nor requires the library
(`operation.dependency_missing`).

## Building Segments at export

Export writes only Zones in a Building Segment (`Zones::Schema.exported?`: every Zone whose
`building_segment_id` is set). A Segment's name with spaces and punctuation reaches
WUFI-Passive and METr as written: converted by PHX 1.59.4, each Variant and its Zone take it
(`tests/python/test_site_phx_round_trip.py`). A name holding control characters is not covered.

- With Zones in the Model and none in a Segment, the Zones preflight and section refuse `zone.no_segment`.
- Each exported Zone whose written Faces do not close as one solid within 1 cm (`EnclosedVolume`) gets a
  non-blocking `zone.not_closed` warning from `ph_composer.zones.export_preflight`, naming the Zone, stating its
  volume is unknown, and carrying `ph_composer.zones.faces.locate` over `zones` (API 1.207).
- Each pair of exported Zones with touching Faces that `Solve adjacencies` would pair now — excluding Faces
  already paired and Faces classified on purpose as `Adiabatic` or `AttachedZone` — gets one non-blocking
  `adjacency.unpaired` warning from `ph_composer.zones.export_preflight`, naming both Zones and carrying
  `ph_composer.zones.faces.locate` over both Zones alongside the `solve_all` repair (API 1.208).
- Each exploded Zone whose stamped Faces remain outside any live Zone (`Zones::Repair.orphans`) gets a
  non-blocking `zone.exploded` warning from `ph_composer.zones.export_preflight`, plus an unchecked
  `ph_composer.zones.restore` repair (ordered before unchecked `solve_all`) when at least one exported Zone
  exists, the orphan's parent context is active, and restore can run without refusal, adoption, lock, shared
  storage, or feature-ownership conflict; `Export::Workflow` refreshes later selected repairs from their
  owning contributor's preflight (matching both id and action) after an earlier repair changes the Model (API 1.209).
- A Zone in no Building Segment is left out with everything that hangs on it. The Zones section leaves its
  record out and notes `zone.left_out` with its Face count; the Faces section leaves its Faces out; Spaces,
  Thermal bridges and Windows leave out the Spaces, assigned Edges and Window Units in it or on its Faces,
  each noting `space.zone_left_out`, `thermal_bridge.zone_left_out` or `window.zone_left_out` per Zone. Each
  preflight skips what it leaves out and gives the same row as info, so incomplete authoring inside the Zone
  (an unclassified Face, a missing Window Type or Space height, a copied Space identity) never blocks. Their
  sections drop what is inside the Zone (`Zones::ExportProjection.left_out?` on a snapshot path) before
  validating or reading it, and their preflights' metadata checks skip the Zone's contents
  (`Export::MetadataCheck.record_carriers(request, skip:)` with `left_out_zones`). A Zone record or thermal-bridge
  assignment that cannot be read still blocks, as does a Zone nested in a Zone.
- Solve pairs coincident Faces whatever their boundary, so while any Zone is left out the preflight's
  Solve repair is offered unchecked, its label saying it pairs those Faces again.
  Features read the rule from the projections: a Zones row's `exported` and a Faces row's `left_out`, or
  `Zones::Schema.exported?` on a live Zone record.
- The Zones projection keeps a left-out Zone's row, so Shading still names a Shade "<Zone> Shading" there,
  stops a mark above it at the Zone, and exports a Face marked as shading inside it.
- A valid Building Segment no Zone names is noted `zone.segment_empty`; it never reaches HBJSON, which builds
  Segments from Rooms.
- A current Surface pair with one side in a left-out Zone refuses `face.partner_left_out` on the exported
  side, naming the Face; a stale one is omitted, as any stale pair is. `ph_composer.zones.faces.attached_zone.offer` names both sides of every such pair,
  and the Zone's name and any Attached zone already of that name; `create_and_assign` (or `classify`, to
  reuse it) makes them AttachedZone in one Undo step, ending each pair. Moving the Zone back leaves them so;
  Solve adjacencies pairs them again.

The Faces section accepts versions 2 and 3 (version 3 adds optional `opaque_shading_factor` on `Outdoors`
opaque Faces): an AttachedZone Face carries `attached_zone`, its Attached zone's `id`,
`name` and `temperature_reduction_factor`, and translates to honeybee-ph `PhAdditionalZone` with zone type
"Unheated space", as honeybee-ph's Grasshopper component writes it. PHX 1.59.4 merges a Segment's Rooms
before it collects attached zones, so one Attached zone that two Rooms name reaches WUFI-Passive and METr as
one attached zone, and its Faces' exterior exposure names it; it carries no appliance devices (PHX 1.59.2 and
later), so a Segment's devices are counted once. WUFI XML carries its factor; METr JSON carries
the zone with `typeZ` 2 and writes its `temperature_reduction_factor` to `TRedUD`
(`tests/python/test_segment_phx_round_trip.py`). The Attached zone's kind stays in the Model.

## Foundation interfaces

A Building Segment holds up to three foundation interfaces, which METr uses to reduce the heat loss through
Faces with a Ground boundary (Phius 2024 Certification Guidebook, 1.4.4.4). They belong to the Segment, not a
Zone: Phius allows three per case and PHX makes one case per certified Segment. The feature
`ph_composer.foundation_interface` (`features/foundation_interface/`) requires Zones and Assemblies and owns
the extension `ph_composer.foundation_interface.segment` on `ph_composer.zones.building_segment`, schema 1,
export relevance `required`. Zones' `save_segment_settings` writes it like every settings section.

```json
{ "interfaces": [
  { "type": "heated_basement",
    "values": { "floor_area_m2": 69.56, "floor_u_w_m2k": 0.21, "exposed_perimeter_m": 33.6,
                "depth_below_grade_m": null, "wall_u_w_m2k": 0.18 } } ] }
```

| Type | Values | honeybee-ph class | METr `typFound` |
| --- | --- | --- | --- |
| `heated_basement` | `floor_area_m2`, `floor_u_w_m2k`, `exposed_perimeter_m`, `depth_below_grade_m`, `wall_u_w_m2k` | `PhHeatedBasement` | 1 |
| `slab_on_grade` | `floor_area_m2`, `floor_u_w_m2k`, `exposed_perimeter_m` | `PhSlabOnGrade` | 3 |
| `suspended_floor` | the three, `crawlspace_wall_height_m`, `crawlspace_wall_u_w_m2k`, `crawlspace_floor_u_w_m2k`, `vent_opening_m2` | `PhVentedCrawlspace` | 4 |

- `values` holds exactly its type's keys, each a number or null. Areas, the perimeter and U-values are above 0;
  the depth, the wall height and the vent openings are 0 or more. Four interfaces, another key or an unknown
  type refuse the save with `validation.failed`. Phius allows no unheated basement, so there is none.
- A null value follows the Model where the Model gives one (below), at every export, so it keeps up with the
  geometry; a typed value stays as typed. A null value the Model does not give exports its default: a crawlspace
  floor U-value of 5.678 W/(m² K), an uninsulated floor, and vent openings of 0 (1.4.4.4). A null value with
  neither leaves the interface out of the export whole, and honeybee-ph's own defaults (U 1.0, depth 2.5 m) never
  reach a file.
- A Segment with no payload, or one this version does not understand, has no interface.
  `ph_composer.foundation_interface.segment.get` answers the values as stored and `interfaces`, each with its
  `number` in the list, `type`, `name`, `values`, `sources` (`entered` or `default`) and `missing`. It does not
  read the Model, so a value `missing` there may still export from the Model; `segment.suggest` says.
  `FoundationInterface::Segment.resolve` is the one place that decides what a value exports (entered, then the
  Model, then the default); the read, the checks and the export call it.
- An interface's name is its type's label, Heated basement, Slab on grade or Suspended floor, numbered where the
  type repeats in the list.

### Values from the Model

`FoundationInterface::Suggestion` works out an interface's floor area, floor U-value and exposed perimeter, and a
Heated basement's depth and wall U-value, in pure Ruby over detached Face values (`Suggestion::Face`: Zone, Segment,
Face type, boundary condition, world loops in metres, and the Assembly's construction resistance and thickness).
`Live` reads those values from one captured snapshot through the Zones, Faces and Assemblies export projections
(the Assemblies one is `{assembly_id, r_construction_m2k_w, thickness_m}` by id). The query, the checks and the
export all call it, so the dialog and the file give the same numbers: the query and the checks read a partial
snapshot of every Zone and what is inside it (`keep` is `Zones::ExportProjection.zone_container?`), which in an
export preflight is part of the shared one, the export passes its whole one, and the two projections answer the same
for each exported Zone. Only exported Zones are read. The Model is taken as drawn to the outside of the envelope. Lengths compare with a 1 mm tolerance.

1. **Floors.** The Segment's Faces that are Floor and Ground. One interface covers them all. A Heated basement
   with one other interface covers each group of floors that join (share a length of edge at the same height) in
   which any Zone has a Ground Wall, so an inner Zone with no outside wall goes with the basement around it; the
   other interface covers the rest. Any other pair, or three interfaces, finds nothing.
2. **Edges.** Each loop edge of those floors, directed with the floor on its left seen from above, less every
   length another exported Ground floor, in any Segment, runs along in plan the other way: joints, party lines and
   the edges of a pit.
3. **Walls.** Each length left takes the Wall of the floor's Zone with an edge on it, split where two Walls meet
   over one edge. Outdoors, Ground and AttachedZone keep it (an Attached zone is not conditioned); Surface,
   Adiabatic and an air boundary drop it. No Wall, or an unclassified one, gives no perimeter.
4. **Depth**, Heated basement: the Segment's Ground Wall area over the exposed perimeter at the outside. An open
   side of a walk-out adds perimeter and no Ground Wall, so the mean comes out as Phius asks.
5. **Inside the walls**, Heated basement only, as Phius measures it (1.4.4.4). Each exposed edge moves in by its
   Wall's Assembly thickness; where exactly two exposed edges meet at turn φ (positive at an outside corner), each
   is cut back by `(t_other − t_own·cos φ) / sin φ`, nothing when in line, and an end with no exposed neighbour is
   not cut back. The perimeter is the sum of the inside lengths and the area loses `Σ t·(L + L_in)/2`. A 10 m by
   8 m floor with 0.3 m Walls gives 69.56 m² and 33.6 m. A Wall with no Assembly gives no area or perimeter, and
   so does a floor with no inside left: a run of in-line edges with no length once cut back, as across a bump-out
   no wider than its two Walls, or a band as large as the floor.
6. **U-values.** `1 / (R_construction + Rsi)`, area-weighted, with Rsi 0.17 for a floor, 0.13 for a Wall and no
   outside film. The Assembly's own U-value is not used: its films follow its exterior condition, which may not be
   Ground. An Assembly with no resistance gives no U-value.

Values are rounded to 4 decimal places in SI units. Every value not found carries its reason. The crawlspace
values of a Suspended floor are never read from the Model.

`ph_composer.foundation_interface.segment.suggest` takes a Segment `id` and up to three `types` in order (which
floors each covers depends on the others) and answers one entry per type: `values`, `reasons` by key for each null,
`zone_ids` and `floor_count` of the floors it covers, and a Heated basement's `wall_thicknesses_m`. Its `ground`,
whatever the types, and with none, counts the Segment's Ground Faces, Ground floors and Ground Walls and gives the
Ground floors' area at the outside (`face_count`, `floor_count`, `wall_count`, `floor_area_m2`). Where the export
would refuse what it reads of the Zones, `unreadable` holds why, `ground` is null and every value is null with that
reason; since API 1.152 a refusal outside every Zone, which the export preflight names, no longer blanks the values.
It refuses `target.not_found` and `record.unreadable` for the Segment. It reads every Zone, so the panel asks when
the settings dialog opens and when its list of types changes, not on every refresh.

The Foundation section of the Segment's settings dialog (`html/features/foundation_interface/segment_section.js`)
edits the payload: a block per interface with its Type and one field per value in the user's units. A blank field
stays null in the payload and its placeholder is the number `segment.suggest` gives, "Enter" where the Model gives
none (the reason is under the values), the default where there is one, or "Working out" while the read runs. With no
interface it says how much Ground floor the Segment has, and the first one added is a Heated basement where a Wall
is Ground, else a Slab on grade. A change of type keeps the floor area, floor U-value and exposed perimeter and
clears the rest.

`ph_composer.foundation_interface.export_preflight` reads each exported Segment's Ground Faces from a snapshot of
the Zones, as `Zones::Faces::ExportProjection.segment_envelope` gives the Faces PHX keeps, and the Model's values
from the same snapshot, and never blocks. When that snapshot is refused (the check that owns the refusal names it), the two Ground
rows are left out and `value_missing` still shows, from the entered values and defaults alone. Each row's `locate`
runs the view command `ph_composer.foundation_interface.locate` with its `building_segment_id`, which opens the
Zones tab and that Segment's settings dialog, where the Foundation section is:

| Code | When |
| --- | --- |
| `foundation_interface.missing` | The Segment has a Ground Face and no interface. None is added for it: the type is the consultant's call |
| `foundation_interface.value_missing` | An interface has a null value the Model does not give and with no default; it is left out of the export. The message gives the reasons |
| `foundation_interface.no_ground` | The Segment has an interface and no Ground Face |

The export section `ph_composer.foundation_interface.export.interfaces`, version 1, requires the Zones, Faces and
constructions sections and claims the extension on the Segment kind. It writes one record per complete interface of
each exported Segment, `{id, zone_id, building_segment, type, name, values, sources}`, with the Model's values and
the defaults applied (`sources` `entered`, `model` or `default`). `id` is
`<Segment export identifier>_foundation_<n>`, `n` the interface's place in the stored list, so leaving one out
renumbers none. `zone_id` is the Segment's exported Zone with the lowest id: PHX collects a Segment's
foundations from every Room in it and merges them by identifier, so one Room carries them all. The Python section
(`foundation_sections.py`) adds each to that Room with `room.properties.ph.add_foundation`, maps each value to its
honeybee-ph attribute (`vent_opening_m2` is `crawlspace_vent_opening_are_m2`), and writes a slab on grade's
perimeter insulation as `1-UNDEFINED` with zeros: edge losses go in as thermal bridges. Its result lists each
interface with its values and sources; the export report's Foundation table gives each value in the user's units
and whether it was entered, from the Model or a default.

PHX 1.61.29 writes each interface to METr's `lFoundPH` on the Variant's heated zone only, with `typFoundSel` 6
on the zone, `idZrel` `-1` (not related to zone), `flSlabTs` 6 (user defined), `posPerIns` 1 (undefined) and
every value encoded as a native METr ArDF user-defined list (`[[[val, 1, 0, 0]], 0]`), never "detect
automatically"; an attached zone gets none. The keys, for example `flSArea`, `bmentFlU`, `slabFlU`, `flPer`,
`bmentDepth`, `bmentWU`, `ceToUCU`, `hcsWAG`, `wallUcsAG`, `crawlFlU` and `crowlSVentO`, are checked in
`tests/python/test_foundation_phx_round_trip.py`. The WUFI XML carries the same interfaces.

## Translation sections and artifacts

A translation section declares its id, the extraction versions it can read and the section ids
and object types it requires. The package's `composition.py` lists the sections; the coordinator
sorts required dependencies topologically, with stable id order for unrelated sections, and names
no feature. A missing dependency, unsupported version or cycle is a structural error before
translation. A malformed document or section contract fails the run as `payload.contract`. A
record-level failure emits an object finding; a consumer whose required object is unavailable
emits its own finding and produces no substitute. Continuing for diagnostics never permits
publishing an invalid canonical artifact.

The Honeybee Model is built by the foundation's model assembly (`assembly.py`), which also names
no feature. A section whose objects belong inside another declares `attaches = Attachment(host,
key)`, with `host` one of `MODEL`, `SEGMENT`, `ROOM`, `FACE` or `FINALIZED_ROOM`, and implements
`attach(host, objects)`. After every section has run, the assembly attaches in that order and calls `attach` once
per host with that host's objects, in id order. honeybee-ph makes a `BldgSegment` read-only once a Room holds it, so a
`SEGMENT` host is an editable draft of the one the Rooms of an exported Building Segment share, keyed by its identifier,
the Segment's `bseg_` export identifier; it is made after every `MODEL` section, so it already carries what those set (the
`Site`), and a section changes it in place. After the last `SEGMENT` section the assembly gives each finished draft to
every Room of its Segment as one read-only object (`building_segments.py`). A section that changes a shared `BldgSegment`
at another host uses `building_segments.edit`. honeybee-ph refuses to serialize two different objects with one
identifier; that is a `payload.contract` failure at stage `assembly`, whose detail names the object and both Rooms, and no
canonical model is written. `Export::RunFindings` adds a run's failure as a blocking finding, so the panel and the report
say why. A section checks what one object's own record
shows in `translate`, so `attach` judges only what needs the host. A missing host, or a
`RecordError` from `attach`, is an `object.unavailable` finding on each of those objects;
`AttachmentRefused` names only the objects it refused. The canonical model, `{hbjson, rooms, faces,
surface_pairs}` counted from the assembled Model, is a shell field of the result document; it is
written when the Model holds a Room, all required attachments succeeded, and finalization succeeds. A
section that sets `required_for_export = False` is optional: an object of it that fails to translate or
attach is left out of the Model with a non-blocking `object.unavailable` finding, and the Model holds the
rest. An optional section's `attach` checks every object before it adds any, so a refused one is never
left half-added. After the geometry attachments, each section can implement `finalize_model(model, records)`
for a Model-wide change before the `FINALIZED_ROOM` attachments and serialization. This receives the section's own extraction records,
independently of its translated objects. A `RecordError` here fails assembly as `payload.contract` and
withholds the canonical model, even when the section's per-object translation is optional. Each section's
`result_fields` are collected after assembly and sit under its id, `result[section_id][field]`; a
section with none has no key. After the export reloads the canonical HBJSON, each section's
`conformance(model, fields)` checks it against that section's own fields.

The Zones section (`ph_composer.zones.export.zones`) accepts extraction section version 2 only, with managed
Building Segment identity (`building_segment_id` and `building_segment_export_identifier`)
required on every Zone record and no legacy fallback. The Faces section (`ph_composer.zones.faces.export.faces`) emits version 3 and Python's `FaceSection` accepts versions 2 and 3, where version 3 carries optional `opaque_shading_factor` (`0.0` to `1.0`) on `Outdoors` opaque Faces (`Wall`, `RoofCeiling`, `Floor`).

**Opaque shading reduction factor.** An optional finite number from `0.0` to `1.0` (`opaque_shading_factor`) on an exterior (`Outdoors`) opaque Face (`Wall`, `RoofCeiling`, `Floor`) sets the retained solar fraction (`0` = fully shaded, `1` = no reduction); absent uses the export default (`1.0`), distinct from an explicit `1.0`. `ph_composer.zones.faces.classify` accepts `intent.opaque_shading_factor` (`keep`, `set`, `clear`), validates all targets before mutating any Face, and refuses with `face.opaque_shading_ineligible` (listing the invalid Faces) when setting on an ineligible Face. Manually reclassifying an `Outdoors` Face to an ineligible boundary or type keeps the stored value on the Face record, surfaces a non-blocking `face.opaque_shading_ignored` finding in `faces.all`, `faces.list` and `faces.export_preflight`, and omits it from HBJSON export until cleared or reclassified back to `Outdoors`. `Solve adjacencies` removes `opaque_shading_factor` from paired `Surface` Faces (keeping it on exterior remainders); `Split walls at grade` keeps it on above-grade (`Outdoors`) pieces and removes it on below-grade (`Ground`) pieces; native split identity repair and Zone independence copies preserve it per eligible Face. Overrides stay local to the Face and never transfer to hosted Windows, Shading objects, paired interior Faces or the shared Assembly.

Spaces is the first section to attach to `ROOM`: `ph_composer.spaces.export.spaces` (Ruby
`features/spaces/export.rb`, Python `space_sections.py`) keys each honeybee-ph `Space` on its Zone
record's id, which is the Room's identifier, and is required for export. A Floor Segment leaves with
its loops projected onto its horizontal plane, so honeybee-ph's area is the plan area the metrics use,
and a Volume with its preview prism as `geometry`. Airflows follow the Zone's airflow mode, which Ruby
decides (`Spaces::Metrics.zone_modes`) and section version 2 carries on each record as `airflow_mode`:
a Zone is `by_program` until any of its Spaces stores a rate, and every Space in it then writes none of
`_v_sup`, `_v_eta`, `_v_tran`, so PHX gives it its floor share of the Room's Program ventilation; once
any Space stores one the Zone is `detailed` and every Space in it writes all three, 0 for an unset
rate, converted from m3/h to m3/s in the section and nowhere else. The section refuses a record whose
mode is missing or that stores a rate under `by_program`. The reads publish the mode on each Zone row
and a copy on each Space row; `ph_composer.spaces.clear_zone_airflows` (From Program) returns a Zone to
By Program in one Undo step. Room ventilation is never written from Space rates. A Zone in a certified Building Segment exported with no
Spaces is the preflight warning `space.zone_without_spaces`, which blocks the METr and WUFI-Passive
exporters and not the HBJSON: PHX writes the Zone with a floor area and net volume of 0. A Space with
no floor area, `space.empty` (no Volume) or `space.volume_empty` on every one of its Volumes, also blocks both (`blocks:
["metr", "wufi"]`) on those rows: the pinned PHX fails with `ZeroDivisionError` while it builds the project both
files come from, even beside a valid Space, and a Space with one empty Volume beside a floored one converts. In a Building
Segment that is not certified neither blocks an exporter, since PHX makes no case of it and never reads its Spaces
(`tests/python/test_mixed_use_phx_round_trip.py`, `tests/python/test_wufi_exporter_phx_round_trip.py`).
`space.offset_from_zone` and the record's flag mark a Space drawn outside the plan rectangle round its Zone's own
Faces by more than a wall's thickness and 10 mm: the thickest Assembly on the Zone's Wall Faces
(`wall_thickness_m` in the Zones section's `projection`, membranes left out), or 0.5 m where none is known. Its
result fields
total floor area, weighted area and net volume per Zone and per Building-Segment, and its
conformance checks the reloaded Rooms' Spaces against the per-Zone totals. Its `projection`, for another section
that reads each exported Zone's Spaces (Programs' areas and volumes), is one row per exported Zone
that holds a Space, `{zone_id, space_count, airflow_mode, floor_area_m2, weighted_area_m2, net_volume_m3}`, the totals 0 for a
Zone whose Spaces hold no Volume.

Record maps follow the object each entity becomes. The Model's own map leaves in the foundation's section
`ph_composer.model.export.model` (Ruby `shell/model_metadata.rb`, Python `model_metadata.py`, attached at
`MODEL`): one record, `{"id": "Model", "user_data"}`, only when the map is not empty; PH-Composer writes no
reserved entry on the Model, and the Model's envelopes follow the left-out rules. A Volume record carries its Space
Floor's map as `floor_user_data`, written on the `SpaceFloor`. An Assembly Layer's map rides on its own
material, the single EnergyMaterial or, when the Layer is divided (more than one Layer-Segment, or a steel
stud spacing), the hybrid host; each Layer-Segment of a divided Layer carries its map on its cell
EnergyMaterial. Material identifiers are scoped by Assembly and Layer, so no two Layers share one, and the
reversed construction reuses the same objects. A membrane Layer, its Layer-Segment (even with a steel stud
spacing) and an undivided Layer's Layer-Segment have no material of their own
(`features/assemblies/export.rb`, extraction and preflight alike); their maps, Window Elements', Thermal Bridge Edges', Attached zones', the climate's and every
definition's (Materials, Frames, Glazings, Psi-Install Types, Window Types, Thermal Bridge Types, Building
Segments and Levels) stay in the Model with one `export.metadata_omitted` finding per entity, used or
not: the Zone section passes every valid Building Segment and Level through the boundary once
(`Zones::ExportProjection.exported_choices`), and a finding repeated by a second read is listed once. Every carried map passes the reserved-key rule, extraction and
preflight alike, and the artifact guard's local-path check.

Thermal bridges are the first optional section: `ph_composer.thermal_bridges.export.thermal_bridges` (Ruby
`features/thermal_bridges/export.rb`, Python `thermal_bridge_sections.py`) writes one record per run, built
by the same run functions as the schedule from the snapshot's assigned Edge entries, and attaches at `MODEL`,
adding each honeybee-ph `PhThermalBridge` to its own Room's `thermal_bridges`. An identifier two Rooms would hold is
refused. Its only `user_data` is
the declared `ph_composer.thermal_bridge_type_id`: a run joins many Edges, so no Edge's own user_data
leaves. A missing type or psi-value refuses the section; every other finding is a note, and an Edge no Zone
holds is left out with one. Its result fields list each attached run's length, psi-value, quantity and
heat loss, and its conformance finds each run on its Zone's Room in the reloaded model. It refuses a bridge that carries
its own key and that no run reported; a bridge without the key is another section's to answer for. PHX puts a Building
Segment's Rooms' thermal bridges on its Variant, each at its length times its quantity.

**Export as.** A Window Type element that is not Empty may hold two fields (`features/windows/types/element_export.rb`,
the one reader of both):

```json
{ "export_as": "opaque_door",
  "opaque": { "u_source": "rated", "rated_u_w_m2k": 1.2, "equipment_u_w_m2k": 2.839 } }
```

`export_as` is `window`, `opaque_door`, `through_wall_equipment` or `opaque_panel`, and absent reads `window`.
`u_source` is `frame_and_panel`, worked out from the element's Frames and a panel with a g-value of 0, or `rated`. The
two values are null, or above 0 and up to 5.5 W/m²K with air films. Equipment is always rated, at `equipment_u_w_m2k`;
a door and a panel read `rated_u_w_m2k`. Absent `opaque` reads `frame_and_panel`, a null rated value and 2.839 (R-2) for
equipment, however the element was written; a null equipment value is one that was cleared, and stays so. An Empty element refuses both fields. `set_element_export` leaves out a field
that says only what its absence says, and the `window_types` library kind maps rows the same way, so an element that
never was opaque compares and fingerprints as it did before the fields. The element's kind, products, operation and
installs do not depend on it, so changing back loses nothing. Paste, merge, split, flip, Duplicate, the flipped Type and
Convert's Copy from carry both fields. `export_as` is part of the definition signature, so a change redraws the Type's
Units; an opaque element's Face takes the material `PhComposer_Window_Opaque`, which carries no meaning.

The thermal read totals the elements that export as windows and the opaque ones apart: `area_m2`, `uw_w_m2k` and
`u_effective_w_m2k` are the windows', and `opaque_area_m2`, `h_opaque_w_k`, `h_opaque_install_w_k`, `u_opaque_w_m2k` and
`u_opaque_effective_w_m2k` the opaque ones'. A total with no element is null, and an area 0. A rated element's heat loss
is its value times its area, plus its installs. It keeps its Glazing and Frames, which stay references, but no finding
reads them. The Face area reads give `opaque_element_area_m2`, which `net_opaque_area_m2` leaves out.

Two sections carry the elements that export as opaque (Ruby `features/windows/export.rb` and `export_rows.rb`, Python
`door_sections.py`, record shapes `contract/door_records.py`). Both are required for export, and read the one assessment
the Apertures and constructions read.

- `ph_composer.windows.export.doors` attaches one opaque honeybee `Door` per record to its host Face. A record is
  `{id, unit_id, type_id, type_name, element_id, name, host_face_id, zone_id, u_w_m2k, is_exterior_door, polygon_m,
  user_data}`, with no construction record beside it. `u_w_m2k` is the whole element with air films, above 0 and up to
  5.5. Its construction is one no-mass material of 1/U less the host's films, 0.17 m2K/W in a Wall and 0.14 in a
  RoofCeiling, with solar absorptance 0.4, named by a digest of all of these, so equal elements share it.
  `is_exterior_door` has no default. The host rules, the tolerance and the draw-in on a Face's edge are the Apertures'
  (`sub_faces.py`). The section requires the Apertures, so it attaches after them, and refuses its Doors on a Face where
  one leaves the Face or overlaps another opening; the Face keeps its Apertures. `window_face_areas`, the Faces with an
  Aperture, leaves Doors out of the net area, and `opaque_face_areas` gives the same for each Face with a Door. A Door's
  identifier is `wdr_` and the digest of its Unit and element.
- `ph_composer.windows.export.opaque_installs` attaches at `MODEL` too, and adds one `PhThermalBridge` per record to its
  Zone's Room, group `15-Ambient`: `{id, display_name, zone_id, type_id, type_name, install_id, install_name, psi_w_mk,
  quantity, points_m}`. `points_m` is the two ends of one side, and `quantity` counts the equal sides: those of one
  Zone, Window Type, Psi-Install Type and length, whichever element or Unit they are on (`export_opaque_installs.rb`).
  A side with a psi-value of 0, as an edge two elements share has, leaves no record. An identifier that
  any Room holds, or that two records share, refuses them all. Its only `user_data` is the declared
  `ph_composer.psi_install_type_id`.

The Site section is the first to attach at `MODEL` after another section: `ph_composer.climate.export.site`
(Ruby `features/climate/export.rb`, Python `site_sections.py`) `requires:` the Zones section, so in both
languages it runs after it and attaches once the Rooms and the Building Segments they share exist; section
ids alone would order it first. It writes one record always (C4c-4): `location` (the site, or null),
`climate` (a complete climate's values with Cooling 2 added as a copy of Cooling 1, or null),
`climate_left_out` (`site_not_set`, `incomplete` or null), `provenance` (the stored provenance in
honeybee-ph's fields, with a line saying Cooling 2 repeats Cooling 1) and `report`, the report's facts,
which Python passes to the result unchanged. Ruby decides every value, an unset climate zone written as 1
(Not defined) and an unset UTC offset as null among them; Python builds `Location`, `Climate` with its
`ClimateProvenance`, and `Site(location, climate)`, a null part becoming honeybee-ph's default, and sets
that one `Site` on every distinct Building Segment. With both parts null it sets nothing. PHX writes the climate's
`display_name` to METr as `n` and `nCli`, on every Variant. honeybee-ph names its default climate New York, so the
section's finalizer clears the name of every climate it did not write (none of those has a `provenance`), also where the
Site could not be built, and METr then gets PHX's own `User defined` and `Not defined`. honeybee-ph's default PHPP
library codes stay as they are. The Site attachment is optional. The same extraction record carries `true_north_deg` when nonzero, outside of
`location` and `climate`, with 0 as the default for older records. The section's finalizer rotates the
Honeybee Model by the negative of this angle about the world origin, after envelope, opening, Shade and
Space geometry has been attached. These azimuths then reference +Y as geographic north. Location and
directional climate data retain their geographic values. This runs even if the optional Site could not be built.
An unreadable stored angle blocks preflight and extraction, and a malformed angle in an extraction
blocks canonical serialization. The climate record's `user_data`
stays in the Model with an `export.metadata_omitted` finding. Its result fields carry the location, the
climate's identity, the four peak-load temperatures, the limit check, the edited values with what the
file read, the design temperatures, the count of Building Segments and a digest of the built `Site`;
conformance finds that `Site` on every reloaded Building Segment, honeybee-ph's default for each part the
record did not carry, its climate with no name, Cooling 2 equal to Cooling 1 and no `source_uri`. Its `projection` is what another feature's
export section reads of the climate, through `reader.section` after naming the Site section in `requires:`: the
stored monthly mean air temperatures (`monthly_air_c`, twelve values in °C, null with no climate) and both design
temperatures (`heating_99_c`, `cooling_1_c`, null while not set), as stored and whatever the climate's state.
Mechanical's heat pump export reads it.

Phius certification is the first section to attach at `SEGMENT`: `ph_composer.certification.export.segments`
(section version 5, Ruby `features/certification/export.rb`, Python `certification_sections.py`) writes one record per exported
Building Segment record, `{id, export_identifier, name, certified, category, program, use, status, type, number_of_floors, energy_factors,
energy_factor_source, limits_from, limits}`, from the
Segment's `ph_composer.certification.segment` settings, which it claims on the Building Segment kind
(`entity_projections`, "Exporting a payload on another feature's entity", above), or their defaults where
it has none. The Zones section's projection names the exported Segments and their export identifiers.
`certified` is a boolean defaulting to `true` (also when omitted in older stored payloads, so existing Models stay
understood). Python sets `host.is_certified = record.certified` on the shared `BldgSegment`, maps each choice to
honeybee-ph's `PhiusCertification` enum, and sets
`num_floor_levels` to `number_of_floors`, or to 1 where that is null. `number_of_floors` is the number of total full-height
floors, a whole number of 1 or more; a payload may leave it out, which reads null, so settings stored before it existed
stay understood.
It is required for export: a record with a value it does not map, a non-boolean `certified`, or naming no exported Segment, withholds
the model. Its result fields list each Segment's export identifier, name, `certified`, the five honeybee-ph values, the
`number_of_floors` exported, `number_of_floors_entered` and the two factor fields, and its
conformance reads the values (including `is_certified`) back from every reloaded Building Segment. The export report's Building Segments section
lists each Segment's certification scope (`Yes`/`No`), certification program and number of floors (the floors marked when none was entered), plus a **Shared faces between Building Segments** table (`shared_faces_report.rb`) summarizing each touching Segment pair from `ph_composer.zones.export.zones`'s `shared_segment_boundaries` result field (`segment_a_export_identifier`, `segment_b_export_identifier`, `face_count`, `gross_area_m2`; single-sided face pair count and average gross area). The factor and limit tables list certified Segments alone, since the others have no case to carry them. The section's preflight,
`ph_composer.certification.export_preflight`, reports `certification.none_certified` once, with no `object_id`, when no exported
Segment is certified: PHX writes a Variant for each certified Segment only and refuses a model with none, so the row blocks
METr and WUFI-Passive (`blocks: ["metr", "wufi"]`) and not the HBJSON. An unreadable certification counts as certified there, since its own finding
blocks. The preflight skips a Segment whose `certified` is `false` for the rest; otherwise it warns `certification.floors_not_set`, which never blocks, where none is
entered and the Segment's exported Zones are on more than one Level; the Level count is Zones' own, also each Building
Segment's `usage.levels`, and is never written as the number of floors. It also warns `certification.program_not_in_wufi`, a row
about the WUFI-Passive file alone (`exporters: ["wufi"]`), where the Segment's program is one WUFI-Passive does not
have (`Program`'s `wufi_passive`: Phius 2024 CORE and ZERO), since PHX writes the 2021 program of the same level
there. PHX writes the values to the WUFI XML
(`BuildingCategory`, `PH_CertificateCriteria`, `OccupancyTypeResidential`, `BuildingStatus`,
`BuildingType`, `CountStories`) and the METr JSON, the floors as `nFloor`
(`tests/python/test_certification_phx_round_trip.py`).

`Certification::Program` (`features/certification/program.rb`) holds the facts of each certification program: its label,
the edition of its Phius standard, its honeybee-ph value, its `level` (`core`, `zero`, or null for Phius 2018 and 2015)
and, for Phius 2024 CORE and ZERO, the 2021 program PHX writes to WUFI-Passive, which has no 2024 one (METr gets 9 and 10). A feature that depends on the program reads the Segment's id from
`Certification::Segment.read` or, at export, from the `program` of this section's projection
(`reader.section(Certification::SegmentExport::SECTION)`), and looks its facts up there, never by parsing the id or label. The
report says where WUFI-Passive would get a 2021 program. The default stays Phius 2021 CORE, honeybee-ph's own: a Segment with no
settings stores nothing that tells a new Segment from an old one, so a newer default would change what existing Models export.

The source energy and CO2e factors are part of the same record (`features/certification/energy_factors.rb`).
`energy_factors` has one row for each fuel an Equipment Set's devices can use, `electricity`, `natural_gas` and `lpg`:
`{fuel, source_energy, source_energy_entered, co2e_g_kwh, co2e_g_kwh_entered}`. Ruby works out each number: the one
entered in the payload (`<fuel>_source_energy`, greater than 0, or `<fuel>_co2e_g_kwh`, 0 or more; each may be left out,
which reads null), else the program's for a site in the United States. Only grid electricity's source energy factor differs
by program, and its facts are in `Program::Facts`: 2.014 for Phius 2024 (Guidebook v25.1.0, 1.4.4.2), 1.832 for Phius 2021
(Guidebook v3.2, 6.2.3) and 2.8 for Phius 2018 (Phius 2021 Standard Setting Documentation v1.1, 4.3.2.2). Every other
number is the same for all of them. PH-Composer knows no published factor for Phius 2015, so that program exports 1.8,
PH-Composer's own fallback and what every export carried before API 1.137 (PHX 2.1.3 defaults to 1.832). A Segment with no settings is Phius 2021 CORE, so it exports
1.832. A Model holds no country: a site outside the United States enters its factor, and the ones Phius publishes for Canada
and Japan count as the program's. `energy_factor_source` is the user's note on the entered numbers, replaced where it names a
file location.

honeybee-ph holds the factors on the `BldgSegment`, not on the `Site`, which every Segment shares by value, so each Variant
gets its own. Python adds them to `source_energy_factors` and `co2e_factors` under PHX's fuel names, and PHX writes them with
the selection at User defined: METr's `cliLoc.pECO2` 6, `pEud` and `CO2ud`, and the WUFI XML's `SelectionPECO2Factor`, `PEF`
and `CO2F` rows. PHX keeps its own defaults for the other thirteen fuels. A WUFI XML of a Phius 2024 Segment names the 2021
program and carries the 2024 factor. The preflight warns, and never blocks, on `certification.energy_factor_mismatch`, an
entered number that is not the program's, which still exports, and `certification.energy_factor_not_published`, Phius 2015
with no grid electricity factor entered. The export report lists each Segment's factors, marks the entered ones and gives
their sources. `tests/python/test_certification_phx_round_trip.py` reads two Segments' factors back from both files.

The Phius performance limits are part of the same record (`features/certification/limits.rb`). The payload may hold
`limits_from`, `entered` (the default, also when left out) or `climate_data`; the four space conditioning limits in SI,
`heating_demand_kwh_m2` and `cooling_demand_kwh_m2` (kWh/(m² yr)) and `heating_load_w_m2` and `cooling_load_w_m2` (W/m²);
the source energy limit, `source_energy_kwh_person` for a residential Segment and `source_energy_kwh_m2` for a
non-residential one, each in its own field so a change of category never reinterprets a number (Phius 2024 Certification
Guidebook v25.1.0, 0.5.4); and one note on where each comes from, `<limit>_note` (`heating_demand_note`, ...,
`source_energy_per_person_note`, `source_energy_per_floor_area_note`). Each number is 0
or more, or null while none is entered, and each may be left out. `limits` has five rows `{limit, value, entered, note}`:
`heating_demand`, `cooling_demand`, `heating_load`, `cooling_load`, then `source_energy_per_person` or
`source_energy_per_floor_area` by category. Entered, a space conditioning limit left blank carries honeybee-ph's default
(15 kWh/(m² yr), 10 W/m²), not the project's; under `climate_data` the four carry no value. A source energy limit not
entered carries null, and a note that names a file location is replaced.

Python sets `localization_selection_type` on the Segment's `PhiusCertification`, 2 for `entered` and 1 for
`climate_data`, and, when entered, the four `PHIUS2021_*` values; conformance reads them back. PHX 2.1.3 writes METr's
`cliLoc.selSpCtD` (1 "Calculate from climate data", 2 "User defined") with `aHDem`, `aCDem`, `pHLoad` and `pCLoad`
unconverted, and the WUFI XML's `PH_SelectionTargetData`, `AnnualHeatingDemand`, `AnnualCoolingDemand`, `PeakHeatingLoad`
and `PeakCoolingLoad`. Under `climate_data` both files still carry honeybee-ph's defaults beside the selection.
PHX writes the string `"NaN"` for heating degree days (base 65°F, `hDegDays65`), cooling degree days (base 50°F,
`cDegDays50`) and marginal state electricity price (`elPrice`) in METr's `cliLoc`
([PHX#245](https://github.com/PH-Tools/PHX/issues/245)). It also writes fixed design temperatures and annual radiation.
With selection 1, METr's Check data stops until the user supplies all three missing values. After import, select
the project's approved station with those values. This loads its weather. For Phius 2024 certification, keep
"Calculate from climate data" for standard stations. The temporary custom climate data exception uses "User defined"
under "PH Case > Target Data" with verified limits from the project-specific calculator
([Phius 2024 Guidebook v26.1.2, §1.4.6](https://www.phius.org/sites/default/files/2026-10/Phius%20Certification%20Guidebook%20v26.1.2%20%281%29.pdf#page=162)).
PH-Composer holds no Phius location table and computes no limits.
Neither file has a source energy limit. The export report lists it.
The preflight warns, and never blocks, on `certification.limits_not_entered`, a space conditioning limit left blank while
entered, and `certification.limits_calculated`, limits left to METr. Both warnings apply only to certified Segments.
Only the latter is scoped to the METr file (`exporters: ["metr"]`). The shared export report's Performance limits table gives
each limit in the user's units, marks defaults and limits pending in METr, and lists the notes.
`tests/python/test_certification_phx_round_trip.py` reads both choices back from both files.

Airtightness attaches at `ROOM`: `ph_composer.programs.export.airtightness` (Ruby `features/programs/export.rb`,
Python `airtightness_sections.py`) writes one record per exported Zone whose Building Segment stores
`ph_composer.programs.airtightness` settings, claimed on the Building Segment kind as certification's are:
`{id, building_segment_id, export_identifier, basis, value, wind_exposure, flow_per_exterior_area}`. Ruby
converts the test result (`features/programs/conversion.rb`) and Python computes nothing: it sets the Room's
honeybee `Infiltration` to that flow, in m³/s per m² at 4 Pa, when there is one, and, once every Room is attached, the
shared `BldgSegment.wind_exposure_type` once per Segment. A Segment with no test result writes a null
flow, so each Room keeps its Program's Infiltration, or none, and PHX's default; a Segment with no settings
writes no record. The conversion inverts the pinned PHX's (`from_HBJSON/create_variant.py`): q50 is the flow
times (50/4)^0.65 × 3600, with flow exponent 0.65 and air density 1, and n50 is q50 times the Segment's gross
envelope area over its net volume. The envelope is PHX's merged Room of the Segment (`cleanup.merge_rooms`):
every Face the Faces section writes for the Segment's Zones (`Faces::ExportProjection.segment_envelope`), less each
Surface Face whose other side is in the same Segment and less each Surface Face shared with another certified Segment
(both Segments have `certified: true`); a Surface Face to a non-certified Segment (`certified: false`), an Adiabatic Face and
an Attached zone's Face stay, and a shading Face is in no Zone's Faces. In PHX, a non-certified Segment has no Variant.
Cross-Segment Surface pairs between two certified Segments export in both Variants as the Variant's own simulated Zone (`idIC = 1`, `idEC = 1`, `OuterAttachment = 1`,
`is_inner_partition = True`, excluded from gross envelope area and airtightness); pairs with a non-certified Segment
export in the certified one's Variant as `"Space with the same inner conditions"` (`idEC = -3`, `OuterAttachment = -3`, kept in gross
envelope area and airtightness). The net volume is the Spaces section's
projection, each Zone's Volumes' net floor area times average clear ceiling height. PHX's merge weights each
Room's flow by its part of that gross envelope area, which returns the one flow every Room of the Segment carries.
Export refuses `airtightness.no_exposed_face` for a
Segment with a result and no such Face, and `airtightness.no_net_volume` for an n50 result with no Space net
volume, where PHX would write an n50 of 1.0. WUFI-Passive (`EnvelopeAirtightnessCoefficient`) and METr
(`tightEnv50`) carry q50 only; `tests/python/test_airtightness_phx_round_trip.py` reads it back from both and
PHX's own n50 from its Variant.

Shades are the first section that writes geometry outside every Room: `ph_composer.shading.export.shades` (Ruby
`features/shading/export.rb`, Python `shade_sections.py`, record `contract/shade_records.py`) `requires:` the
Zones section for its Zone names and writes one record per Shading Face occurrence, `{id, display_name,
boundary, holes}`: `id` is `shd_` and a digest of the Face's root path, so each placement of a component is its
own Shade and a re-export gives the same ids; `display_name` is the shading component's name ("The shading
mark"); `boundary` and `holes` are the snapshot's loops in world metres, outer first. A record with any other
key is an object finding. Which Faces are shading is `Reads.shading_face?` over `Reads::Container` rows built
from the snapshot entries above each Face (an instance's name falling back to its definition's, which the
snapshot carries as `native["definition_name"]`); inside a Zone, Zones' detached envelope test
(`Zones::ExportProjection.outside_envelope?`) decides the classification clause, so the section writes what
`shading.list` counts and a Face is a Room's or a Shade, never both. Python builds `Shade(id, Face3D(boundary, holes), is_detached=True)` with the
`display_name`, serializes it once in `translate` so geometry honeybee cannot write costs that record, and
attaches at `MODEL` with `model.add_shade` after checking every Shade against the Model. It is optional and
never blocks for its own reasons: a Face with fewer than three points in a loop or under 1 mm2 of area
(`shading.geometry_invalid`) and every Face sharing its path with another (`target.ambiguous`) are left out with
a note, and an unreadable mark still marks its Faces with a `record.unreadable` note. Each mark passes the
metadata boundary under its path's `shd_` id: its `user_data` stays in the Model with an
`export.metadata_omitted` note and its `extension_data` follows the left-out rules. Its result fields are
`shading_components` (`display_name`, `face_count`, `area_m2`), `shade_count` and `area_m2` over the attached
Shades, none when there are none, so a Model with no shading writes the same HBJSON and result as before the
section, bar its empty row in `sections`. Conformance finds the reported count of orphaned Shades, each
detached, and per component the reported count and area. The report's Shading section lists each component
and the totals, and is absent with none. PHX 1.59.4 writes one shading component per name in every Variant,
with `InnerAttachment` and `idIC` -1 (`tests/python/test_shade_phx_round_trip.py`).

For Models with two or more exported Building Segments, PHX also derives inter-Segment shading in `from_HBJSON`, which
the METr exporter always asks for (`_shade_between_segments=True`; PHX 2.0 leaves it off otherwise), rather than through `Model.orphaned_shades` (so the canonical HBJSON holds no duplicate shading
geometry and EnergyPlus/Radiance does not double-count faces). Each certified Segment's Variant receives one opaque shading
component per qualifying other Segment, certified or not, (`<OtherSegment> Shading`, `idIC = -1`, `idEC = -1`, `idAssC = -1`)
built from that other Segment's emitted `Outdoors` non-`AirBoundary` Faces (unpunched geometry preserving true
geometric holes). Own Faces, `Surface` (internal, shared between Segments, or shared with a third Segment),
`Ground`, `Adiabatic`, `PhAdditionalZone`, and `AirBoundary` Faces are excluded, and a Segment with zero
qualifying exterior Faces emits no shading component. Single-Segment Models are unchanged.
`ph_composer.zones.export.zones` reports `segment_shading` (`[]` for fewer than two exported Segments; else
one `{export_identifier, name, shade_component_name, face_count, gross_area_m2}` row per exported Segment),
checked strictly by `ZoneSection.conformance` against the reloaded HBJSON. `Shading::SegmentShadingReport`
renders **Shading between Building Segments** inside the Export report's **Shading** section when
`segment_shading` has two or more rows, one group of rows per certified Segment, which lists the uncertified ones it
is shaded by but never as shaded (`tests/python/test_segment_shading_phx_round_trip.py`).

Hot water piping is the first section that adds to another section's required objects:
`ph_composer.piping.export.piping` (Ruby `features/piping/export.rb` and the pure `runs/extraction.rb`, Python
`piping_sections.py`, record `contract/piping_records.py`). None of the attachment hosts is a hot water system, so it
attaches nowhere (`attaches = None`): it `requires` the hot water section and, in `translate`, adds the System's
trunks and recirculation elements to every `PhHotWaterSystem` that section built for the System, which the
assembly then attaches at `FINALIZED_ROOM`. The coordinator runs every `translate` before it assembles and collects
`result_fields` after, so the hot water rows' digests are taken with the pipes in place. Its Ruby contributor
`requires` the Zones section (which Piping groups a Zone holds), the Ventilator section (which Systems an exported
Zone names) and the hot water section (so that section reads the Systems first). It writes one record per Hot Water
System whose Piping groups hold pipes, `{id, system_id, recirculation_temperature_c, recirculation_hours, trunks,
recirculation}`: each trunk run `{identifier, display_name, multiplier, demand_recirculation, segments, branches}`,
each branch `{identifier, display_name, segments, twigs}`, each twig or recirculation element `{identifier,
display_name, segments}` and each segment `{identifier, display_name, points_m, material, diameter_mm,
insulation_thickness_mm, insulation_conductivity, insulation_reflective, insulation_quality, water_temp_c,
daily_period, user_data}`, the runs, parents, identifiers and names those of `ph_composer.piping.schedule`. A
distribution segment runs at honeybee-ph's 60 °C and 24 h, a recirculation segment at its pipe's values; a bare
Pipe Type with no conductivity gives honeybee-ph's 0.04 W/(m K). The trunk's or branch's inner element takes the
run's identifier and name, and a segment's name is its identifier, so no honeybee-ph default identifier, which is
random, reaches the HBJSON. A finding that blocks the schedule's run refuses the section; the other findings, and
`piping.system_unexported` for a System no exported Zone names, are notes. The snapshot has no Group definitions,
so a pipe is `shared` when a ComponentInstance holds it or its Edge is reached at two paths. A pipe's `user_data`
rides on its segment; a Piping group's and a Pipe Type's are left out with `export.metadata_omitted`. Python
builds every object for every hot water system before it adds any, so a record that fails leaves each system as it
was, and the section is required for export. The canonical HBJSON sorts its keys, and honeybee-ph keys trunks,
branches, fixtures, recirculation elements and segments by identifier, so a reloaded system holds them in
identifier order; Python adds them in it too. Sums of `recirc_temp` and `recirc_hours` do not depend on the order, so the
translated system, the reloaded one and the Ruby recirculation read agree to the bit.
Piping and ducting retain their drawing coordinates. The pinned HVAC transforms can change pipe lengths at
floating-point precision. Attaching both systems after
finalization preserves their geometry, lengths and schedules through the HBJSON round trip.
Its result fields are `trunks` (identifier, multiplier, demand recirculation, drawn length, branch count and each
branch's twig count), `recirculation` (identifier and length) and `systems` (the Rooms reached and Ruby's
recirculation temperature and hours); conformance reads each back from every reloaded Room's system of that
identifier, lengths to 1 mm and hours exactly, and refuses a trunk or recirculation element the run did not report.
The pinned PHX reads them from each Room, whether or not it has Spaces, keyed by identifier, so a System on two
Rooms gives each trunk, branch, twig and recirculation element once (`tests/python/test_piping_phx_round_trip.py`).

ERV ducting is the second: `ph_composer.ducting.export.ducting` (Ruby `features/ducting/export.rb` and the pure
`extraction.rb`, Python `ducting_sections.py`, record `contract/ducting_records.py`) `requires` the ventilation
section and, in `translate`, appends each Ventilator's duct elements to every `PhVentilationSystem` that section
built for it, through honeybee-ph's `add_supply_duct_element` and `add_exhaust_duct_element`, attaching nowhere.
The ventilation section attaches the finished systems at `FINALIZED_ROOM`. Its
Ruby contributor `requires` the Zones section and the Ventilator section, whose projection says which Ventilators an
exported Zone names. Both line-group features read their Edges from the snapshot through the layer's
`LineGroups::ExportScan` (`context/EXTENSIBILITY.md`, "Line groups"), which also gives their preflights' unreadable,
Locate and metadata rows. It writes one record per Ventilator whose Ducting groups hold ducts, `{id, ventilator_id,
supply, exhaust, supply_length_m, exhaust_length_m}`: each element `{identifier, display_name, duct_type, segments}`,
`duct_type` 1 for an Outdoor air run in `supply` and 2 for an Exhaust air run in `exhaust`, and each segment
`{identifier, display_name, points_m, diameter_m, width_m, height_m, insulation_thickness_m,
insulation_conductivity, insulation_reflective, user_data}`, the Duct Type's millimetres divided by 1,000 in Ruby. A
round type writes its diameter and null width and height; a rectangular type its width and height and honeybee-ph's
0.160 m diameter, which `shape_type` ignores; a bare type with no conductivity 0.04 W/(m K). The runs, identifiers
and names are `ph_composer.ducting.schedule`'s. honeybee-ph 1.33.68's `PhDuctElement` has no quantity, so a run of
quantity N is N elements: the first takes the run's identifier and name, copy k the identifier with `-k`, the name
with "(k of N)" and its segments' identifiers the same suffix, so it exports the lengths and element count N copies
of the Ducting group would, and the two lengths, each direction's, apply the quantity. A blocking finding refuses the section; the other findings,
`ducting.run_missing` for a Ventilator an exported Zone names and `ducting.ventilator_unexported` for one with ducts
that none names are notes, and a Model with no ducts notes nothing. A duct's `user_data` rides on its segment, every
copy's; a Ducting group's and a Duct Type's are left out with `export.metadata_omitted`. honeybee-ph reloads two
Rooms' ventilation systems sharing an identifier only when their dictionaries are equal, so Python builds every
system's ducts from the same record before it appends any, never sharing an instance, elements and segments in
identifier order (a system writes its elements as lists in the order appended, and segments as maps the canonical
HBJSON sorts), and the section is required for export. Its result fields are `elements` (Ventilator, identifier,
`duct_type`, segment count, length, shape, sizes and insulation) and `ventilators` (the system identifier, the Rooms reached and
Ruby's two lengths); conformance refuses a system whose `supply_ducting` or `exhaust_ducting` holds an element of the
other `duct_type`, reads each element back from every reloaded Room's system of that identifier, lengths and both
`supply_ducting_total_length` and `exhaust_ducting_total_length` to 1 mm, and refuses an element the run did not
report. PHX 1.59.4 builds one ventilation device per system key and keys ducts by identifier, each with its device's
id number, so a Ventilator on two Rooms gives its ducts once (`tests/python/test_ducting_phx_round_trip.py`).

Export reads one revision-bound `GeometrySnapshot`: one traversal recording each occurrence path
and accumulated transform, with no live SketchUp objects. Its entries are Faces, Edges (world SI
endpoints, vertex and Face ids within their container), Groups and ComponentInstances; Faces and
Edges inside a cutting component are left out, and their dictionaries are not read. A Group or component that holds no
record, with none above it, is not entered and has no entry ("Groups that hold no record"), so a contributor finds
geometry through a record on it, in its container or above it, and a singular transform or a non-finite coordinate in an
imported drawing does not refuse the export. The first reading of such a Group runs in one piece; the walk's slices bound
the rest. Contributors project from it
and never rescan the Model. `GeometrySnapshot.capture(scope, revision:, keep:)` takes a partial snapshot for a
query or check that needs part of the Model: `keep` is given each Group's and ComponentInstance's detached
dictionaries, and the snapshot holds each container it keeps and everything inside it, with the whole walk's paths
and transforms, and reads no Face, Edge or definition outside them. A preflight reads its snapshot through
`GeometrySnapshot.shared(request, keep:)`: the contributors of one export preflight share a single whole capture, and
one that gives `keep` reads that part of it (`part(keep)`, the same entries). Everything in it is frozen. A refused
whole capture is kept as its refusal: a reader without `keep` meets it, and one with `keep` captures its own part, so
geometry refused outside that part does not change its answer. A request whose pass keeps no walk captures only what it asks for. Each reader
builds its own `SnapshotReader`. Export always takes the whole snapshot, never a part. A changed export-relevant revision discards the
snapshot; selection and camera neither enter it nor invalidate it. A contributor that reads another contributor's section names it
in `requires:`; registration refuses a section that is not registered, or whose owner is neither
the contributor's feature nor one that feature requires, with `registration.missing_dependency`.
It reads that section's registered `projection` with `reader.section(id)` while collecting, and its
result fields with `result.section(id)` in its report, which receives an `Export::ResultView`; an
undeclared read is an internal error. `result.findings` gives the findings the run reported against the
contributor's own section, its notes among them. The Zones section projects each Zone occurrence's id, path, name,
Building-Segment and `exported`; the Faces section each Zone Face's path, record, Zone and `left_out`; the
Apertures section each placed Window's world outline. A contributor discloses what it leaves out of its records, or warns about
them, with `reader.note(code, object_id, message)`: a non-blocking finding that joins the result's findings
and so the report. Such a finding carries no `locate`; the preflight row for the same condition does.
The run reads every contributor's preflight once, at the revision it exports, before collection starts (a
preflight may read geometry itself). A finding with `blocks_export: true`, whatever its code and contributor, stops the run there (API 1.186): it ends
`refused` with `export.blocked` and those rows as its findings, starts no runtime and writes nothing. So a
preflight may block on what its section would not refuse, as `zone.none` and `zone.component` do. Each warning (a
non-blocking preflight finding) that no result finding already reports by code and object id joins
the result's findings once, without its `locate`, so the report and `summary.findings` carry what the
preflight showed. A preflight that cannot answer fails the run before translation, since a report
without its warnings is the defect this rule prevents.
`API.export_preflight` instead answers past one it can name (API 1.185): a contributor whose query refuses with
a code it declares gives one blocking row under its section, `object_id` null, and the others still answer. A
busy, failed or undeclared outcome ends it, and so does a `session.*` refusal. The run fails on the refusal
itself, with its code.
A preflight finding about an exporter's file (API 1.119) names the exporter by its registered name, `metr`
or `wufi`, in one of two optional lists, each absent rather than empty: `blocks`, the exporters it blocks whatever
`blocks_export` says, and `exporters`, the only exporters it is about. `blocks_export` keeps its meaning,
the HBJSON export; the panel's HBJSON list, the HBJSON run's report and `ready` follow it alone and leave out
a row with `exporters`. Each finding comes from the feature that owns the record, through its existing preflight:
`space.zone_without_spaces` (one per Zone of a certified Building Segment) and the one climate row below carry
`blocks: ["metr", "wufi"]` (`Export::Exporters::THROUGH_PHX`), since both files need each Zone's floor area and the
monthly data and peak loads, which PHX writes as 0 where the HBJSON has none. The no-Spaces row's `locate` (API 1.121) is
the Zones feature's Faces Locate with `zones`, every occurrence of the Zone up to 500, which reads and outlines
their Faces when the user asks, so the preflight never walks a Zone's Faces for it. The climate row is the one whose reason
the Site section gives for writing no climate (`climate.site_not_set` or `climate.incomplete`), or
`climate.missing`, a row about those files alone, when the Model has none. `certification.none_certified` carries the same `blocks`. The
warning `mechanical.fan_quantity_not_in_metr`, about the METr and WUFI-Passive files alone (a kitchen hood or dryer of quantity above 1 serving a certified Building Segment: the pinned
PHX writes each file one range hood and one dryer per Building Segment, each at the average flow of one Fan, its Power keeping
the quantity; a user-defined Fan's flow is written times its quantity and has no finding) says what a conversion of the
pinned PHX shows (`tests/python/test_metr_quantity_phx_round_trip.py`, `tests/python/test_wufi_exporter_phx_round_trip.py`). A duct
run of quantity N reaches either file as N rows of
quantity 1 at full length and a thermal bridge as its length times its quantity; neither loses anything, so neither has a
finding.
Export contributors extend a composed privacy allowlist, one
optional entry per section; the report embeds their results unchanged. Exporters consume only the HBJSON artifact plus explicit
options, and an exporter's failure never fails the pair ([the exporter seam](TECH_STACK.md#the-exporter-seam)). The HBJSON and report pair is replaced together: an injected failure leaves the previous
pair intact. A run that cannot publish writes neither file, but its figures are the ones a user needs
to clear the block, so `Export::Report.render` renders the same sections for it, titled as not created
and opening with one line saying the run wrote no model; the rule keys on `summary.publishable` and names
no section. That report travels in the refused export outcome as `value.report_html`, and the panel's
Export tab shows it in place, collapsed.

### The same Model gives the same file

Two exports of an unchanged Model from the same PH-Composer build write identical HBJSON, byte for byte. The assembly
settles the two things that come from the process and not from the Model (`stable_document.py`), on the serialized
document, after every section and finalizer:

- **Identifiers honeybee-ph makes up.** A version 4 UUID inside a Building Segment (its site, climate, set points,
  certifications and summer ventilation) or on the project team becomes a UUID derived from its owner, the Segment's
  `bseg_` export identifier or the Model, and the keys that lead to the object. Two Segments therefore never share one. A
  display name that only repeats the identifier follows it. Any other identifier is kept, and so
  is the Segment's own, which Rooms refer to. honeybee-ph's version 4 UUIDs cannot be told from a section's, so a section
  that sets an identifier inside either one uses another form, as every PH-Composer record id does. The namespace never changes.
- **The order of the Energy collections.** honeybee-energy builds the Model's `constructions`, `construction_sets`,
  `materials`, `program_types`, `schedule_type_limits` and `schedules`, and the `constructions` and `materials` of its
  `global_construction_set`, from sets. They are sorted by identifier, and so are `hvacs` and `shws`, which it writes in
  Room order, so one rule covers every collection a reader finds by identifier. Every other list keeps its order, such as a construction's materials, a Schedule's days and rules, and
  vertices.

A section gives each object it creates an identifier from its record. `tests/python/test_byte_stable_export.py`
translates every extraction fixture in fresh processes with different hash seeds and compares the bytes; a new list built
from a set, or an object left with a random identifier, fails there with its path.

The HBJSON carries no date or time of export. The METr file does, and they are the one permitted difference between two
METr files of an unchanged Model: PHX 2.1.3 writes the date and minute of the run to `projD.date`, and the calendar year
to the default time profile (`timeProf.lProfile[]`, `begin` and `end`) and each Variant's default simulation period
(`HaMT`, `calcStart` and `calcEnd`). In the WUFI-Passive file it is `Date_Project` alone. The export report names its run, so its bytes differ too.

### Exporter names

An exporter's name is a lowercase letter followed by lowercase letters, digits or underscores
(`^[a-z][a-z0-9_]*$`): `metr` and `wufi`. The one rule holds wherever a name appears: the Python registry
refuses another at registration (`exporters.Exporter`), the host's declarations use it
(`Export::Exporters::NAME_PATTERN`), and a preflight finding's `blocks` and `exporters` validate against it.
A `start_export` or Export tab request names only a declared exporter; any other name refuses
`params.invalid` before a dialog opens or a task starts.

### Exporter files

A run with an exporter (API 1.120) writes three files with one stem: the exporter's file (its suffix:
`name.metr.json` or `name.wufi.xml`), the HBJSON (`name.hbjson`) and its report (`name-export-report.html`). The HBJSON is the
one the exporter's file was converted from. The destination state (`ArtifactPair.state` with the exporter's
file beside the pair) covers all three, so replacing any of them needs consent to what is there now. The
task converts after `checking`, in the `converting` stage, then writes: the exporter's file is staged beside
the destination and verified, the pair commits as before, and the staged file is renamed over the
destination last. A cancel before writing, a destination that changed or a pair that fails writes none of
them; a failed conversion writes the pair (`export.exporter_failed`), and a staged file that cannot be put in
place leaves the pair written (`export.exporter_not_written`); either way an earlier exporter file stays as it
was. A run without an exporter replaces only the pair: an exporter file with the same stem stays as it was and
no longer matches the HBJSON (METr export DM-11 g, open for Ed). A staged file an interrupted run left is removed by the next run to the same destination. The report
gains a section titled with the exporter's label, rendered once the file is staged: whether it converted and
was staged (its last step, the rename, is confirmed by the outcome) and what converted it, the
preflight rows about that file alone and the exporter's own findings, and on failure the stage, subject and
full detail. That section is not part of the embedded result document.
