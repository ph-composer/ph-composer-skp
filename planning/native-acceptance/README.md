# Native acceptance ledger

DATE: 2026-10-07
STATUS: Development tooling implemented. Historical Phase 1 acceptance remains with its packet.
ISSUE: none (local tooling work)

[`cases.json`](cases.json) holds case identities, owning authorities, deferred scope and source
dependency patterns. [`results.jsonl`](results.jsonl) is an append-only result index with
15 historical evidence pointers and 417 observed results. Historical pointers are not reconstructed host runs. Detailed case requirements
and closure remain in [the owning acceptance register](../archive/phase-01-faces-and-zones/ACCEPTANCE.md). Add finer case IDs
when a gate needs independent reruns; a partial subcase does not close its parent.

[`evidence-locations.json`](evidence-locations.json) maps original evidence paths to their current
archive locations. Ledger reads and status output resolve these exact paths without changing
recorded observations, timestamps, build provenance or the result index. New observations must
cite existing files directly. Missing or unsafe archive locations fail validation.

On 2026-10-07, the leftover Phase 2 redirect folder and evidence symlink were removed. Four path
mappings preserve the seven original result rows that referenced that folder. Phase 2 remains
[accepted and archived](../archive/phase-02-envelope/STATUS.md); this cleanup grants no new acceptance.

Cleanup verification: all 70 result rows validate, the result index is byte-for-byte unchanged,
and all local targets in 351 tracked Markdown files exist. Eight focused ledger tests and the
bounded tooling/documentation review passed. Every `make ci` target passed, with Python checks
and packaging resumed after correcting a test type annotation. No shipping behavior changed.

The Phase 1 packet is archived and stays unchanged. Later reruns record synthetic summaries under
[`evidence/`](evidence). Completed run handoffs are disposable instructions; their outcomes and
limitations belong in the evidence summary and result index. The three completed 2026-09-30
handoffs have been deleted. Keep future temporary handoffs under gitignored `_private/host/`;
keep reusable procedures in the owning packet, hostkit tooling and native acceptance skill.

## Retained evidence

Every summary below is referenced by the append-only result index. Older results identify the
build actually tested and retain observations beyond a later rerun's scope; a newer result does
not make them disposable.

| Summary | Purpose |
| --- | --- |
| [Assembly Builder performance](evidence/assembly-builder-2027-01-01.md) | Scoped `E04` run on SketchUp 26.1.188, including the stale thickness input name (#1127) |
| [Excluded SketchUp tags and `CT01`](evidence/cad-tag-exclusion-2027-01-01.md) | Issue #949 on SketchUp 27.0.300 (`6ab17b6597a3`, `build 722f935f86ef`): `CT01` passes (3/3 assertions, unmarked 1M-Edge Group passed by in `172.6 ms`, extraction `+170.8 ms`, byte-for-byte parity) plus CT-3/CT-4 zero-read proof (`+0` live Edges vs `+500,000` positive control), paired timings, kept-holder safety/preflight/Locate, rename/delete/Undo and live panel checks; closes #949 |
| [Opaque wall elements](evidence/opaque-wall-elements-2027-01-01.md) | Issue #786 on SketchUp 27.0.300 and live METr v.1.98/2.75: `OE01` to `OE05` pass (`OE01` to `OE03` on merged `0c75b6c5b38e`, `OE04` Run 2 on `b6751238d936` after #1122 / PR #1123 fixed viewport repaint, `OE05` on `2f9a456cf788`, all five current on `build a0ca6364f21c`); closes #786 |
| [SketchUp 27.0.300](evidence/sketchup-2027-2026-12-30.md) | Issue #1051 on SketchUp 27.0.300: 16 cases chosen for what SketchUp 2027 changed. 13 passed on `b08cfa7b6f67` (`build c444e8e4e86f`). `E13`, `T07` and `MU01` passed on `c07245dc9e0b` (`build 6a65479f1ee3`), after #1077 and #1072, with both `MU01` files calculated in live METr v.1.98/2.75 |
| [Photovoltaics](evidence/photovoltaics-2026-12-24.md) | Issue #776 on SketchUp 26.1.188 and live METr v.1.98/2.75 (`e91445f2`, `build b6c7f5c39eca`): `PV01` to `PV03` passed; `PV04` and `PV05` failed, because METr gives an exported Array no credit until PHX writes `idCPH`, ignores a typed factor and does not apply the off-site factors |
| [Make Zone beside large drawings](evidence/make-zone-timing-2026-12-23.md) | Issue #912 on SketchUp 26.1.188 (`b13c3fd17989`, `build 5496d19b618c`): what creates the live Edge objects, collection cost to 1,000,000 Edges, Make Zone to 100 Zones, and `CU02` rerun, which failed the 10% Make Zone limit again (`+13.4%`) with identical HBJSON |
| [Hostkit open-document guard](evidence/issue-928-hostkit-guard-2026-12-20.md) | Issue #928: SketchUp 26.1.188 verification of `host_bridge.py launch` and `quit` guard: fixture launch/relaunch/quit with no flag, non-fixture refusal on `quit` and `launch --fresh-from`, multi-window refusal with an active disposable fixture, unresponsive-bridge refusal, and `--discard-open-documents` override; host tooling check only, no ledger row |
| [Honeybee-PH 2.0.3 and PHX 2.1.3](evidence/honeybee-ph-2-2026-12-22.md) | PR #942 on SketchUp 26.1.188 (`b2b89e78313e`, `build 5496d19b618c`): before and after exports of 200 Zones (`10.1` to `9.9 s`), one real project and the mixed-use Model; `MU01` rerun with METr blocked when no Building Segment is certified; live METr v.1.98/2.75 (`0` errors, mixed-use values equal to the 2026-12-20 run) and Rhino 8 |
| [Mixed-use two-Segment model](evidence/issue-768-mixed-use-2026-12-20.md) | `MU01` passed on SketchUp 26.1.188 (`59d1172d080b`, `build 73b69a3f4820`, `PHX 1.61.31`, PR #932), live METr v.1.98/2.75 Load A/B (`0` errors, `0` manual edits, `+387.5 ft²`, `Apartments` `q50` `0.039` to `0.0312 cfm/ft²`, `Retail` mean shading `0.4748`), and Windows `WUFI-Passive V.3.6.0.1` Load A/B in Parallels (`0` errors, `0` manual edits, matching METr within `0.04`, `Retail` mean shading `0.4758`); closes #768 |
| [Inter-Segment shading](evidence/issue-767-inter-segment-shading-2026-12-20.md) | Issue #767: SketchUp 26.1.188 overhanging two-Segment and 1-Segment control exports (`PHX 1.61.31`, 0 `orphaned_shades`, `House Shading` `162.00 m²` / 6 polys, `Retail Shading` `72.00 m²` / 4 unpunched walls, HTML table) and live METr v.1.98/2.75 Load A/B (`Retail` mean shading factor `1.0` to `0.40075`, heating `+1.29` / cooling `-4.29 kBtu/ft²yr`, 0 errors); host and consumer check only, no ledger row |
| [Shared Building Segment exposure](evidence/issue-766-shared-segment-exposure-2026-12-20.md) | Issue #766: SketchUp 26.1.188 certification toggle, `Not certified` tag, Undo/Redo, preflight (`17` to `16`), fresh reopen, artifact checks and live METr v1.98/2.75 Load A/B (`Zone 1` to `Space with the same conditions`, `+129.2 ft²`, `q50` `0.0499` to `0.0435 cfm/ft²`, 0 errors); host and consumer check only, no ledger row |
| [Foundation interface](evidence/foundation-interface-2026-12-19.md) | `FI01` to `FI05` passed on SketchUp 26.1.188 and live METr v1.98/2.75 (`FI01` to `FI04` on `0c47acdbe038`, `FI05` Run 2 on `d94fce2a8a68` with `PHX 1.61.29` after Run 1 caught `PHX 1.61.28` import errors) |
| [CAD underlays](evidence/cad-underlays-2026-12-19.md) | CU01 and CU03 through CU06 passed on the branch. CU02 exceeded the 10% Make Zone timing limit, and did again on [2026-12-23](evidence/make-zone-timing-2026-12-23.md). See [#912](https://github.com/ph-composer/ph-composer-skp/issues/912). |
| [Split a CAD sheet into views](evidence/split-cad-sheet-2026-12-28.md) | Issue #1036: CU07 (split, rollback, Undo and Redo, place, reopen) and CU08 (corners picked in the viewport with the box following the pointer) passed on SketchUp 26.1.188 |
| [In-app feedback](evidence/in-app-feedback-2026-12-07.md) | Header and native menu entry, live delivery, exact diagnostic bytes, offline recovery, and the Help & Diagnostics incident handoff (`FB01` to `FB06`) |
| [METr export](evidence/metr-export-2026-12-05.md) | METr export S7: the three files, HBJSON beside a METr file, the replace question, a forced conversion failure, Cancel while converting and the Export tab states on the installed build (`MX01` to `MX06`, `MXT2` to `MXT4`; `MXT1` and `MXT5` pass in the summary with no ledger row), and the METr consumer import |
| [METr piping method](evidence/metr-piping-method-2026-12-06.md) | Issue #677: the real project re-exported on PHX 1.61.9 writes `cmpW` 3, and METr shows "Hot water piping calculator (unit method)" where it showed blank; consumer check only, no ledger row |
| [Panel interaction latency](evidence/panel-interaction-latency-2026-12-03.md) | Native Zone/Face gestures (`PL01-42`, `PL01-167`) and Move, Push/Pull, Line, Hide and Show with paired timing (`PL02-42`, `PL02-167`) |
| [AW01 target safety](evidence/aw01-target-safety-2026-11-10.md) | Agent-workflows AW-01: claimed-contents Make Zone refusal, legacy overlap finding and removal guard, strict null Face identity, locked Zone edits, Space create receipt, native Undo/Redo and fresh-process reopen (`AW01`) |
| [AW03 inventory and candidates](evidence/aw03-inventory-candidates-2026-11-10.md) | Agent-workflows AW-03: side-effect-free candidate reads, Make Zone at the root and in a rotated wrapper, first Space, Edge assignment by path with world end points, stale refusals, native Undo/Redo (`AW03`) |
| [AW04 definition detail](evidence/aw04-definition-detail-2026-11-10.md) | Agent-workflows AW-04: 30 KB metadata fragments, 10 x 10 Type, 30 x 12 Assembly and uses pages, oversized preview by part (`AW04`) |
| [AW05 occurrence detail](evidence/aw05-occurrence-detail-2026-11-10.md) | Agent-workflows AW-05: Unit metadata, 450-hole host, run members against InstancePath, areas, guarded metadata update (`AW05`; blocked on restore offers and Floor Segment loops the fixture lacks) |
| [AW06 library paging](evidence/aw06-library-paging-2026-11-10.md) | Agent-workflows AW-06: catalog warnings and note paging, stale generation, copy-and-assign in one Undo step, compact export round trip (`AW06`) |
| [AW07 export QA and repair](evidence/aw07-export-qa-repair-2026-11-10.md) | Agent-workflows AW-07: compact and paged preflight, kept diagnostics of a refused run, Edge record repair with native Undo/Redo of exact bytes, written run hashes, save and reopen (`AW07`) |
| [AW09 host-readiness guard](evidence/aw09-host-readiness-guard-2026-11-10.md) | Agent-workflows AW-09 gate: an abandoned call never runs and its key runs once, a hidden Model's writes count for it alone, navigation refuses there, closing the target answers `session.unknown` (`AW09`) |
| [AW09M host readiness](evidence/aw09m-host-readiness-2026-11-10.md) | Agent-workflows AW-09 measurement before the guard: calls under Select, Move idle, the Classify tool, held deferred work, a sheet and a blocking message box, another Model shown and the target closing; mid-gesture rows not run (`AW09M`, recorded fail on three reproduced defects) |
| [AW08 client profiles](evidence/aw08-client-profiles-2026-11-10.md) | Agent-workflows AW-08: two Model-only profiles per client in fresh Claude Code and Codex sessions, replacement shown, stale and read-only refusals, port repair, revoking one profile leaves the other working, dialog at 560 and 360 widths (`AW08`) |
| [LH1 hosted Library, run 2](evidence/lh1-hosted-library-2026-11-03-run2.md) | P2-16's host gate on the build with the pairing display: all sixteen assertions pass, including the firm change (`LH1`) |
| [LH1 hosted Library](evidence/lh1-hosted-library-2026-11-03.md) | P2-16's host gate with the PH-Elements connector: connect, load, copy and revisions, Keychain reopen and interrupted replace, cancel, revoke, archive, offline, disconnect, credential sweep (`LH1`; fails on the missing pairing display) |
| [Production support PS-05](evidence/production-support-ps05-2026-10-19.md) | Incident references, page faults, runtime deadlines, lost replies, preference writes, Help & Diagnostics, the support report and help links on the installed build (`PS1` to `PS9`) |
| [Assembly Layer drag](evidence/assembly-layer-drag-2026-10-15.md) | Native grip drag, one native Undo and Redo per drop, draft/Escape/blur refusals, reversed orientation and fresh-process reopen (`E18`) |
| [Libraries picker actions](evidence/library-picker-actions-2026-10-07.md) | Equal file/folder actions, unreadable setup and fresh normal restoration with preserved preferences |
| [UI refinement closeout](evidence/ui-ux-refinements-2026-10-07.md) | Checked-Zone Solve, viewport masks including nested/shared occurrences, Assembly hatch/selection edges, native paint/Undo, matching Colour-by and narrow layout |
| [Managed Zone options](evidence/zone-field-options-2026-10-05.md) | Managed choices/dialogs, exact Undo/Redo, ID filters/custom hues, native copy/split/Restore, explicit destination adoption and normal reopen |
| [R06 after PR #7](evidence/r06-rerun-2026-09-30.md) | Panel-closed API evidence and the control fallback cited by the native-control reference |
| [UX follow-ups K1](evidence/ux-followups-k1-2026-09-30.md) | Colour-by evidence cited by the archived UX packet |
| [UXK1 rerun](evidence/uxk1-rerun-2026-09-30.md) | Later build baseline for the bounded Colour-by case |
| [Phase 1 after PR #10](evidence/phase-1-recheck-2026-09-30.md) | Ten-case recheck, walkthrough probe corrections and draft-settings observation |
| [Phase 1 for PR #11](evidence/phase-1-recheck-pr11-2026-09-30.md) | Later ten-case recheck including the settings gear draft guard; R05 pending visibility remains `unknown` with Ed's acceptance of offline coverage |
| [R11 host gate](evidence/r11-host-gate-2026-10-02.md) | Library dialogs, export replace, paging, Window Type grid gestures, panel navigation and unreadable setup on the installed build |
| [Library product tabs](evidence/library-product-tab-headers-2026-10-03.md) | Library heading New, Psi-Install defaults in the action bar, depth bubble, one Undo step each, setting-choice marking fix |

Raw Models, screenshots and traces live outside this folder in gitignored `_private/`. They are
not part of this cleanup.

## Resume and screen affected checks

```sh
uv run tools/hostkit/acceptance_ledger.py validate
uv run tools/hostkit/acceptance_ledger.py status --changed src/ph_composer/colour_by/service.rb
uv run tools/hostkit/acceptance_ledger.py snapshot A12 --output _private/host/a12-baseline.json
```

`--changed` is repeatable and takes repository-relative paths, including deleted/renamed paths.
Supply both sides of a rename. This is a dependency screen, not automatic acceptance. Check newly
added feature dependencies and change the catalog when its coverage is incomplete. Source
fingerprints include tracked and nonignored new files matching the case, with names and contents.
Only affected cases need targeted repeats; the packet's required final gates still apply.

A case's paths name the code its assertions exercise, not the documents that describe it: no case
depends on `context/`, so a documentation edit screens nothing (R06 keeps `docs/API_QUICKSTART.md` and
`docs/API_REFERENCE.md`, because it runs the documented quickstart). Changing a case's paths does not by
itself make its result stale: a result recorded under an earlier list stays current while the files the
current list names are unchanged since the result's commit, read from git's objects, and that commit
reproduces the result's recorded fingerprint (a result captured on uncommitted changes does not qualify). Narrowing drops
files the result never needed; widening adds files that have not changed since it was observed. When the
commit is not available locally, the result reads `needs_recheck`.

A case names the foundation files its feature reaches, not the foundation folders. Its `core/`,
`session/` and `shell/` files are the ones its feature, walkthrough and test files name by constant,
followed through those folders. Feature code reaches `session/model_session.rb`, `shell/dispatch.rb`,
its `shell/commit.rb` and `shell/panel.rb` through objects it is handed, and a foundation query or action by its id
(`ph_composer.records.`, `.context.`, `.view.`, `.locations.`), so a case that reaches them names their
files; a case that lists `core/records/engine.rb` lists `core/records/catalog.rb`, since an engine is
handed its catalog. Its `html/` files are its features' panel modules and their declared dependencies,
the modules its tests start, the panel's boot files (`index.html`, `module.js`, `panel.js`,
`sections/shell.js`) and the UI kit stylesheets. Its `tests/support/` files are the ones its tests
load. A subfolder whose every file a case reaches is one pattern (`core/operations/*`,
`tests/support/sketchup/*`, a feature's panel folder) and also covers files added to it later. Only the
whole-product cases A16 and E17 keep the top-level folder patterns, so a new file anywhere else in
those folders screens only those two until the catalog names it in the cases that reach it. A case
whose authority checks a screen its own paths do not name lists that screen as well: E01 keeps the
Zones and Export panels it checks load unchanged, and A12 the runtime page its runtime host loads. The
extension loads every foundation file and the panel loads every module, so a file that fails to load
breaks every case; the offline gate loads both, and that failure is its to catch rather than a case's.
Every pattern matches at least one source file; the ledger tests check these rules.

The catalog has no retired state, an indexed result keeps its case, and `deferred` refuses a case that
has results. A case whose feature is gone therefore stays in the catalog with its history, its label
naming what superseded it, and is not rerun: R05, the Zone details draft, since 2026-10-04.

| Change or condition | Checks to reconsider |
| --- | --- |
| Geometry, identity, records, operations or observer/session contracts | Dependent authoring/reference/export cases; relevant rollback, native Undo/Redo and reopen |
| Colour-by drawing/cache or visibility | A08 native pixels/occlusion/invalidation and affected timing; authoring if picking changes |
| Panel/tool keyboard, navigation or focus | A04/A07/A09 and export panel/lifecycle cases affected by the control |
| Translation, exporter, report, privacy or artifact commit | A10 to A14 and A16 as matched by dependency paths; canonical reload/reference/accounting/recovery |
| Runtime wheels, manifest, packaging or environment | Runtime/payload/parity and installed-build cases; platform proof is specific to that environment |
| Bridge/control helper or fixture/assertion recipe | Native cases depending on it; a helper change can change what the test actually establishes |
| Host/Ruby/OS/graphics/controller, fixture hash, installed RBZ or composition changes | Review corresponding native conditions even if source fingerprint is unchanged. A new session alone is not evidence of new product behavior |
| Documentation-only narrative/status edits | Focused consistency/link review; no automatic code/host rerun. Changed contracts or acceptance criteria require dependency review |

Historical evidence is preserved unless relevant changes or a changed claim make it insufficient.
The tool cannot prove the current environment from source hashes; a source-unchanged result is not
an automatic current-host pass. Unmapped changes require review of the catalog rather than silence.

## Record a new observed run

Capture a baseline before the action. Fill a copy with `evidence_kind: "observed"`, the observed
`outcome` (`pass`, `fail`, `blocked`, `unknown`), and `assertions`, each containing `status` and a
concrete `observation`. Add existing repository-relative `evidence` paths and a `control` route
(`bridge`, `native`, `human`, `combined`). A native/mixed result also needs `host` fields:
`sketchup`, `ruby`, `session_id`, `fixture_id`, `fixture_sha256`, `rbz_sha256`, `composition`
(`normal` or `synthetic`). Include optional `os` and `graphics` when they govern the claim.

The host tuple and hashes must be obtained from the actual tested host, fixture and installed RBZ;
`git HEAD`, a built RBZ and a fixture name alone cannot prove the installed build. Snapshotting
source is read-only and performs no host interaction or acceptance case. Record observed timestamps
and assertions, not inferred outcomes. The result is an attestation, not a test runner.

```sh
uv run tools/hostkit/acceptance_ledger.py record --input _private/host/a12-observed-summary.json
```

Only synthetic, publication-safe summaries belong in tracked results. Store raw Models, captures,
traces and artifacts in gitignored `_private/`. Review the summary before recording; arbitrary
free text still needs human/agent judgment. Passing new records require a matching source baseline,
existing evidence and all assertions passing. Native-interaction cases refuse a bridge-only result.
Deferred cases require a separate scope decision and catalog update before new observed acceptance.

## Restoration and check reuse

Keep one independent reviewer for the coherent task. Record deterministic checks at exact build
checkpoints and the reason for rerun; do not turn every case into a new review/full-suite cycle.
The ledger reports observations, not merge/release readiness. Normal-build restoration after
private providers, faults or runtime delays is an additional observed case, with its own readback.
Use the [project skill](../../.agents/skills/ph-composer-native-acceptance/SKILL.md) and
[control reference](../../context/NATIVE_CONTROL_CAPABILITIES.md) for the native procedure.

## Immutable run and verification receipts

Use the [run harness and current execution receipt](../../tools/hostkit/ACCEPTANCE_RUN.md) for
preflight, assertion-specific dependencies, private observed evidence and repeatable package/link
checks. Baselines refuse overwrite, including the ledger snapshot command. The harness supplements
the case ledger without rewriting history, narrowing catalog dependencies automatically or granting
acceptance. Keep current state compact and link historical observations.

### Current tooling checkpoint, 2026-10-01

Implemented the immutable run harness and execution receipt procedure after the Phase 2
retrospective. Preflight requires actual observations; assertion screens never award acceptance.
Independent review identified unmatched dependency patterns as a reuse risk; capture now refuses
them, with regression coverage. Historical results and product acceptance are unchanged.

Verification: `make ci` passed, plus final hostkit ruff/format/mypy checks and 31 Python hostkit
tests. Ruby hostkit: 9 tests, 30 assertions. Local links and ledger validation passed. No shipping
behavior changed and no new native gate is claimed. Next use: capture the owning case's observed
preflight and immutable baseline before its next required native acceptance run.
