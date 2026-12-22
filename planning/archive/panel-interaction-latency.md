# Panel interaction latency

DATE: 2026-12-02  
STATUS: Complete on the proving host. See [P5 native acceptance](#p5-final-native-acceptance).\
AUTHOR: Codex  
ISSUE: [#631](https://github.com/ph-composer/ph-composer-skp/issues/631)

## Defect

With PH-Composer open, ordinary Select tool gestures can interrupt SketchUp for more
than half a second. A double-click can trigger two such interruptions. A native edit
that commits, such as hiding a Group, pays the same interruption. The slowdown
persists when the panel is minimized and clears when it closes.

## Native evidence

The [host kit benchmark](../../tools/hostkit/INTERACTION_PERFORMANCE.md) captures native
input, Ruby callbacks and snapshot queries, and the panel's Chromium receive and frame
callbacks. The baseline used a disposable copy of a privately held residential model,
with the Overview tab selected and no Colour-by overlay draws observed. SketchUp
26.1.188 on macOS, Ruby 3.2.2, build `9ba0fea9e1cb` from `e8ec95b646ca`. The installed
package matched the RBZ byte for byte. The run used fixed camera, window geometry and
edit targets. Raw traces and the runnable specification are in private workspace storage.

The table reports the median and maximum of each trial's largest main-thread timer gap,
in milliseconds. Each cell has eight valid trials, except closed Face selection with
seven. Closed had zero snapshots. The timer's nominal interval was 25 ms.

| Native action | Open p50 / max | Minimized p50 / max | Closed p50 / max |
| --- | ---: | ---: | ---: |
| Enter Zone by double-click | 630 / 654 | 628 / 657 | 64 / 71 |
| Select Face | 596 / 614 | 601 / 617 | 27 / 32 |
| Double-click Face and bounding Edges | 601 / 615 | 600 / 609 | 31 / 33 |
| Hide Group | 575 / 600 | 571 / 599 | 30 / 41 |

Three native menu trials per condition put the median gap for Close Group at
591 ms open, 581 ms minimized and 50 ms closed. Showing a Group measured 561,
576 and 32 ms respectively. Escape did not exit the Zone in this controller's
matrix, so the Close Group readback supplies the exit result. Four fresh panel
opens reached the Chromium frame acknowledgement in 1.28 s at the median,
measured from menu dispatch. The viewport matrix used one macOS host, one model,
and the Overview tab.

In one open-panel Zone entry, the first selection callback ran 33 ms after the first
mouse-down. It immediately queued a 577 ms refresh. The second mouse-down was posted at
128 ms while that refresh held the main thread. SketchUp reported entry into the edit
path at 625 ms and a second snapshot refresh took 550 ms. Chromium reported processing
each snapshot in about 73–74 ms. This sequence explains the visible pause between the
two parts of the double-click.

Across 48 open-panel snapshots, the median Ruby build took 563 ms. The script
was 499–508 kB and median Ruby encoding took 5.1 ms. The most expensive section
medians were Window Unit areas (108 ms), Window Units (64 ms), Ventilators (57 ms),
Faces (40 ms), and occupancy (29 ms). The two double-click cases spent about 1.15 s
in snapshots per gesture. The minimized panel reported 48 Chromium receives and
zero frame callbacks.

The main-thread gap tracks the Ruby work. Face selection had a 596 ms median gap
against 581 ms of snapshot work, and hiding a Group had 575 ms against 559 ms. Chromium's
73 ms receive runs after the script is handed over and does not appear in the gap.

An offline count on 2026-12-02 ran one snapshot build with the standard composition on
an empty stub Model. The build made 61 distinct top-level reads and 28 nested reads.
`ph_composer.zones.all` ran 20 times and `ph_composer.spaces.all` four times. The Face,
Window Unit, Assembly, design temperature and Program Zone reads each ran twice. Handlers
that read lazily add more on a populated Model, so these counts are a lower bound. They
do not grow with Model size. At the residential section medians the repeats come to
roughly half of the 563 ms build. That share is an estimate, not a measurement.

A synthetic 505 kB result took 26 ms for schema validation, 19 ms for the plain-JSON
check and 9 ms for a detached copy per pass (Ruby 3.2.2, same computer, synthetic
schema). Every repeated read pays these passes again.

## Cause

- A selection observer calls `request_refresh`. The zero-delay timer coalesces events
  already pending, then runs the refresh before the next native event is serviced.
  Commit and edit-path handlers also request a refresh. These paths currently share
  one cost regardless of which view data changed. Selection is one trigger among
  several. Every native commit, Undo and Redo reaches the same full build.
  [Selection observer](../../src/ph_composer/session/host_observers.rb),
  [refresh scheduling](../../src/ph_composer/session/model_session.rb),
  [panel subscriptions](../../src/ph_composer/shell/panel.rb)
- The panel runs every registered section query and sends a full snapshot. Memoization
  inside one build covers identical top-level section queries. It misses duplicate
  reads nested inside other queries. Dispatch builds a new handler request for each
  top-level section, so the memo that nested reads share never spans sections. The
  Window area section asks for the entire Face and Window Unit reads that also have
  their own sections. Each Mechanical inventory reads every Zone to list what it serves.
  [Snapshot builder](../../src/ph_composer/shell/snapshot.rb),
  [handler request](../../src/ph_composer/shell/handler_request.rb),
  [Window area query](../../src/ph_composer/features/windows/units/areas.rb),
  [served Zones read](../../src/ph_composer/features/mechanical/serves/state.rb)
- The page receives the full snapshot and calls every registered section renderer,
  including sections in hidden panes. In the minimized condition, the native window
  and Chrome animation callbacks were suppressed while Ruby snapshots and
  synchronous Chrome receive work continued. Chromium reported `hidden`, while
  Ruby's dialog `visible?` continued to report true.
  [Panel receive and render](../../src/ph_composer/html/panel.js)

### Ruled-out primary causes

Snapshot serialization took only a few milliseconds per ~500 KB script. Result
validation and copying are a secondary cost that falls with the repeated reads. The
largest measured Chromium receive spans were much shorter than the Ruby snapshot build
and ran outside the main-thread gap.
No Colour-by draw spans appeared in the benchmark. Small readout rebuilds did occur
on edit-path/commit events, including with the panel closed. This run isolates the
panel's main-thread workload, with separate evidence for Chromium work. SketchUp GPU
presentation and orbit at high scene complexity need their own measurements.

## Review outcome

A design review on 2026-12-02 confirmed the mechanism above against the code and the
trace. It changed the plan in four ways.

- **Shared reads come first.** Repeated reads are an estimated half of the measured
  build and are fixed in one place in the shell. The earlier plan left them to the last
  implementation stage with a gate of one duplicate removed. They are now P1.
- **Native edits get a budget.** The earlier gates timed selection and navigation only.
  A native Move, Push/Pull or Hide could still stall after every stage. Case E1 and its
  gate now cover that path, and P4 owns it.
- **Staleness is state.** P2 decides what to build by comparing per-section generations
  at publish. The earlier plan carried refresh reasons through the timer and stored a
  union of them while the panel was hidden.
- **The pane render boundary is deferred.** Page work runs outside the main-thread gap
  and fits the feedback budget once the Ruby share is small. See
  [deferred work](#deferred-from-this-packet).

The transport design and the visibility pause with its host gate stand as first
written. So do the correctness cases, except W4, which now tests a partial update
against a held draft and gates P2. Cases E1 and R1 are new.

## Implementation order

This packet is scoped for implementation. The profiler and the investigation above are
complete in the workspace. Work through the six stages below in order and record each stage's build,
checks and evidence in the status table. A stage can land independently only when its
correctness checks and applicable native gates pass.

| Stage | Deliverable | Status |
| --- | --- | --- |
| P0 | Reproducible acceptance baseline and instrumentation for partial updates | Merged to main |
| P1 | One shared read per query in a snapshot build | Merged to main |
| P2 | Bounded selection and edit-path refresh | Merged to main |
| P3 | No background delivery while the panel is hidden | Merged to main |
| P4 | Budgeted native edits and lower cost after a real change | Merged to main as `2f02445b0050`. Native acceptance passed. |
| P5 | Final native verification and attribution of remaining stalls | Complete |

Read the [panel architecture](../../context/TECH_STACK.md#panel), [host behavior](../../context/SKETCHUP_HOST_BEHAVIOR.md),
[revision and retry contracts](../../context/CONTRACTS.md#revisions-transactions-and-host-execution),
and [contributor architecture](../../context/EXTENSIBILITY.md#snapshot-section-work)
before implementation. Keep Ruby 2.7 and Chromium 88 compatibility. The shell owns transport
and scheduling. Feature owners declare what their reads depend on. Preserve public API
queries and outcomes, transactions, persistence, and export behavior. The evidence here
scopes the latency defect to the panel path. Rendering changes apply to that path first.

### P0. Establish a comparison the next build can repeat

1. Start from the [host kit benchmark](../../tools/hostkit/INTERACTION_PERFORMANCE.md)
   and the private interaction run already recorded under `_private/host/interaction-performance/`.
   Reuse its fixture copy, camera, tested OS gestures and checked object references for the
   residential baseline. Obtain the installed RBZ identity with the existing acceptance
   procedure. Save the benchmark spec and action readbacks with each run.
2. Reuse the [gesture-cost walkthrough](../../tools/examples/authoring/gesture_cost_walkthrough.rb)
   for a reproducible synthetic geometry lane. Start with 42 and 167 boxes (252 and 1,002
   Faces before any geometry reconciliation). Build in a disposable document and record
   actual Zone, Face and reciprocal-pair counts. Hold the picked Face and gesture size
   fixed across both sizes. Add one representative synthetic Window Unit and its Type
   for the hosted geometry checks. Generate the fixture through existing [Window authoring
   examples](../../tools/examples/authoring/windows_walkthrough.rb) and stable public
   operations. Retain unique occurrence paths and expectations in the run spec.
   Add the native edit sequence E1 to both lanes on a disposable Group. Extend the
   pointer helper where an edit needs pointer movement between clicks.
3. Keep instrumentation opt-in. Extend the existing probe only where a new path would
   otherwise be invisible. Count full and partial messages separately, associate each
   with its Ruby build and web receive/frame spans, and record section calls, handler
   runs per query and script bytes. Give a failed section, an obsolete message, a build with a mismatched fixture,
   and a missing or late frame a recognizable outcome. Keep trace labels to code ids,
   timing, counts and internal ordering metadata. Keep any assertion readback that
   contains Model data in the private run record.
4. Pilot each native action three times before collecting the formal samples.
   Establish the timing marks and denominator in [the validation matrix](#validation-matrix).
   The current runner reports the last post-input callback and the last browser
   acknowledgement. For the visible feedback gate add a marker for the first
   acknowledgement of the update that carries the expected final state. Record the
   posted decisive mouse event and compare it to the host receipt of that acknowledgement.
   Repeat the pre-change on/off/minimized set with the same instrumentation used by the
   candidate. Retain the short exploratory baseline above as evidence, separate from the
   acceptance sample.

**Gate.** The baseline has valid state readbacks and build/fixture provenance. Runner tests
cover action marks, mixed message types, unmatched or absent frames, and dropped events.
A no-capture run has the normal panel message format and no probe timer. The candidate
can be compared using the same clock, thresholds, fixture and controller.

#### P0 evidence

- The opt-in host kit records query handlers by query and canonical params, full and
  partial deliveries, linked build and receive/frame spans, and named native input
  marks. The runner checks loaded controller identity, installed RBZ bytes, the
  active disposable fixture, exact final-state readbacks and timer coverage. Visible
  timeouts stay in the feedback denominator. Ambiguous callback attribution keeps
  the input-delay comparison open.
- SketchUp 26.1.188 on macOS with Ruby 3.2.2 ran a byte-verified pre-change build
  (`9ba0fea9e1cb`). The residential pilot had 54 valid readbacks across open,
  minimized and closed conditions. The open-panel Face selection median timer gap
  was 628 ms, versus 627 ms minimized and 28 ms closed. This three-repeat pilot
  calibrated the formal comparison.
- The synthetic fixture authoring procedure produced 42 Zones, 252 Faces and 37
  reciprocal pairs in the smaller Model, and 167 Zones, 1,002 Faces and 150 pairs
  in the larger one. Each Model contained a Window Unit with its verified host
  occurrence and Window Type. Native Move, Push/Pull and five-segment Line
  calibration reached the intended geometry at the 250 ms input spacing on the
  residential copy and both synthetic sizes.
- In the larger Model's pre-change open-panel pilot, the native Line sequence
  posted all six clicks and created five native commits. The actual segment
  endpoints differed from the fixture's expected points, so the trial was
  rejected. Move and Push/Pull reached their intended geometry. Their browser
  feedback missed the initial 2.2 s cutoff. The matched native edit budget is
  still gated in P4.
- The formal residential I1–I4 comparison captured 360 valid trials, 30 per action
  and condition. Five attempts missed the expected Face selection. Every valid
  visible trial acknowledged its expected state before the cutoff. Foreground
  focus changed during the first run. The first three completed blocks retained
  their original provenance, and the last two were run from a fresh process using
  the same fixture, installed package, controller and window setup. The interrupted
  block remains in the private evidence.

Each timer cell reports p50, nearest-rank p95 and maximum in milliseconds. Visible
feedback p95 is measured separately from the decisive pointer or native menu mark.

| Action | Open timer p50 / p95 / max | Minimized timer p50 / p95 / max | Closed timer p50 / p95 / max | Open feedback p95 |
| --- | ---: | ---: | ---: | ---: |
| Select a Face | 631 / 697 / 713 | 608 / 635 / 635 | 29 / 38 / 46 | 794 |
| Select a Face and bounding Edges | 632 / 701 / 703 | 604 / 625 / 626 | 30 / 33 / 36 | 1,320 |
| Enter a Zone | 674 / 698 / 710 | 649 / 683 / 689 | 54 / 73 / 75 | 1,247 |
| Exit a Zone | 571 / 631 / 636 | 596 / 645 / 726 | 44 / 62 / 68 | 930 |

The synthetic comparison produced 45 valid readbacks at each Model size. Two
attempts in the smaller Model missed the expected west Face. The viewport camera
was set explicitly and checked because reopening the saved fixture changed its
view. In the 42-Zone Model, Face-selection timer-gap p95 was 773 ms open, 753 ms
minimized and 36 ms closed. In the 167-Zone Model it was 2,824 ms open, 3,155 ms
minimized and 35 ms closed. With three valid trials per cell, these p95 values are
also the cell maxima.

Three fresh native menu opens had matching feedback acknowledgements. First usable
feedback took 1,332 ms at the median and 1,344 ms at the maximum. Their Ruby
snapshot builds took 562 ms at the median and 578 ms at the maximum. The open
timing includes native menu dispatch.

`make ci` passed on `c6cb3eef`. The focused benchmark tests cover continuous timer
coverage, renderer failures, the visibility and provenance checks, dropped events,
unmatched frames and matched native-edit windows. The P0 PR review threads are
resolved. The final follow-through after the second posted review has focused
regressions and the full gate, and remains in scope for the packet's archive review.

Run specifications and raw evidence are under gitignored `_private/host/panel-latency-p0/`.

### P1. Run each read once in a snapshot build

1. Add a read context that lives for one snapshot build. `Snapshot.build` opens it.
   Every top-level section read and every `request.query` made inside that build goes
   through it. A query handler runs once per query name and canonical params. Its
   result is validated once, and each consumer receives its own detached copy.
2. Scope it to the plain reads of one synchronous build. A request that carries a
   proposal or a projected engine never reads from it or writes to it. The context ends
   with the build, so [no result survives into the next one](../../context/EXTENSIBILITY.md#organization-and-dependencies).
   Public queries outside a build, agent reads, Colour-by projections and native menu
   tests keep their current path.
3. Keep the owner check, the cycle check and params validation for each caller, as
   [handler-side dependency reads](../../context/CONTRACTS.md#handler-side-dependency-reads)
   require. A failed or refused read keeps its current outcome for each caller: a section
   reports it and a nested caller receives the same error it gets today. One caller's
   refused dependency never answers for another caller.
4. Test the same query with distinct params and distinct callers, a refused read
   followed by a retry in the next build, and a build that runs while the session is
   busy. Compare section outcomes with the baseline on the residential copy and both
   synthetic sizes.

**Gate.** Case R1 passes offline and in the native trace: no query handler runs more
than once per query and params in a build of the standard composition. Section outcomes
match the baseline exactly. C7 passes. No timing in the matrix is slower. Record the
snapshot build and panel open times beside the baseline. This stage alone is not
expected to meet the I1–I4 budget.

The branch shares validated plain results across the top-level and dependency
reads of a synchronous snapshot. Each caller still passes admission, ownership,
recursive-call and params checks. Projected callbacks, request memos and ancestry-dependent
results stay local to their original call. Focused tests cover both call orders,
busy and restricted callers, copy isolation and retry in the next build.

The first installed candidate matched all 62 section outcomes on each fixture.
The synthetic fixtures already ran each distinct handler once. On the residential
fixture, Assembly assignment made the Face inventory use a request memo, leaving
three calls to that inventory per build. The Face projection now gives its own
read a lazy Assembly lookup. A regression with an assigned Assembly asserts one
inventory call for the Face table, Assembly usage and Window areas.

#### P1 evidence

The package from `f2f3950a` was verified against its installed files in SketchUp
26.1.188 on macOS. Every fixture returned the same 62 section outcomes as the
pre-change package. Counts below are for a fresh build of each fixture at its
root with the panel closed.

| Fixture | Handler calls before / after | Distinct reads | Ruby build before / after |
| --- | ---: | ---: | ---: |
| Residential | 95 / 63 | 63 | 607 / 236 ms |
| 42 Zones | 93 / 63 | 63 | 715 / 177 ms |
| 167 Zones | 93 / 63 | 63 | 2,888 / 603 ms |

R1 found one invocation per query and params on each fixture. Native C7 preserved
the exact results for valid and invalid params, a restricted caller, a busy
snapshot and a subsequent read. The Model stayed unmodified.

The timing pilots produced 129 valid trials and zero rejected attempts across
the three fixtures and three fresh menu opens. The measured open and minimized
cells had lower timer-gap p95 than the pre-change cells. Four closed synthetic
cells had higher p95 by 0.3 to 3.7 ms. Those cells ran zero snapshots and stayed
close to the 25 ms timer interval. They provide a control for native timing
variation outside the changed read path.

| Trial | Pre-change median | P1 median |
| --- | ---: | ---: |
| Residential open Face selection timer gap | 631 ms | 279 ms |
| 42-Zone open Face selection timer gap | 760 ms | 207 ms |
| 167-Zone open Face selection timer gap | 2,816 ms | 623 ms |
| Residential fresh panel first usable feedback | 1,332 ms | 989 ms |

`make ci` passed on the source used for the installed candidate. The focused
snapshot suite passed on Ruby 2.7.2 and 3.2.2. The populated Assembly regression
and exact native comparisons cover the first PR review finding. The follow-up
review found no remaining issues. The timing receipts are under gitignored
`_private/host/panel-latency-p1/`.

### P2. Keep selection and edit-path refresh bounded

1. Trace the selection observer, `Sessions.notify_refresh`, `ModelSession#request_refresh`,
   `Panel`, and `Snapshot.build`. Inventory every built-in snapshot registration.
   Record whether it depends on selection, active edit path, Model data, or a combination.
   Follow nested queries and render consumers as part of the audit. Start with the
   Face selection and generation, Window selection, Duct and Pipe selection, thermal
   bridge selection, and any tool or inspector that reads these. A read that combines a
   large inventory with editability or selected rows should expose a bounded context
   projection for the interaction. Keep the full read for existing callers. The measured
   selection reads are already bounded (the selected-Face section took 1.7 ms), so
   expect the audit to confirm most inventories as Model-data reads. Inventory every
   caller of `request_refresh` and `session.changed` as well. Tools, the library
   connection, setup commands and feature watchers each change state that no Model
   counter covers. A section that reads such state stays undeclared until its owner
   gives that state a generation.
2. Add a small, validated dependency declaration at the existing Ruby snapshot section
   registration point. Audit all built-ins before routing interaction refreshes through
   it. Preserve existing external registration calls. For an undeclared section, use
   conservative refresh eligibility for that section alone, with a diagnostic that tells
   its contributor to declare dependencies. Refresh eligibility for that section is
   independent of classified inventories. Unknown Model change sources, true commits, native Undo/Redo,
   panel startup and Model switches still use the authoritative path.
3. Decide what to build from state when the refresh runs. Give the session one
   generation for each declared dependency. Keep, for each dialog, the generations every
   section was last published at. A refresh builds the sections whose generations moved,
   plus every undeclared section. A refresh request then carries no reason, coalescing
   has nothing to merge, and a cancelled timer cannot lose work. Review the existing
   counters before reusing them. The view generation also advances with the camera. The
   export generation's rule for a navigation commit is measured on SketchUp 26.1 only and
   belongs to export. Selection still publishes
   all its existing host events. Recheck the current Model and dialog immediately before
   doing deferred work. On the proving host, distinguish a commit that accompanies
   an edit-path transition from a content commit using the observed callback order
   and existing path bookkeeping as evidence. Preserve the two revision advances when
   the host delivers both callbacks. A preceding content commit, actual uncertain
   mutation, or unproven callback order keeps conservative invalidation. Exercise a
   content commit followed immediately by path entry and a deferred feature repair
   followed by path exit. Measure a double-click to verify that its first lightweight
   update stays within budget without a long debounce.
4. Keep the full replacement envelope for startup, switches and resync. Add one
   shell-owned partial envelope carrying the current session, authoritative revision,
   edit path, changed sections and ordering metadata. Use a per-dialog presentation
   sequence for publication order because multiple selections can share one Model
   revision. Apply a delta only to its matching base. Ignore duplicates, reject old
   sessions, and request one full resync on a forward gap. On replacement, clear the
   former session's presentation data and pending work according to existing behavior.
   Treat explicit failed or empty section outcomes as replacements and retain omitted
   sections. Keep query-owner checks, schema validation and copy isolation.
5. Keep the current authoritative-snapshot-before-result behavior for action invoke
   and retained status at this stage. Verify that a commit's timer cancellation cannot
   discard a newly dirty selection or edit path, and that a stale action still returns
   its existing refusal with no write. Add evidence for a previously focused draft
   whose editability changes while it is held. The page still renders every registered
   section on each message at this stage. Check that a partial update leaves a held
   draft, focus and scroll as a full snapshot does today.

**Gate.** Visibility and paint work remain separate from selection query cost in the trace.
Run I1–I5, W4 and the Model/action overlap cases C1–C3 below. Query counters must prove that
the standard composition's pure selection and verified navigation issue zero full inventory
reads. Cover same-revision deltas, stale/duplicate/missing bases, session replacement,
empty/error outcomes, and unchanged section identity with Ruby and JS tests.

#### P2 dependency audit

The standard composition registers 63 sections. The five selected-object sections
read the edit path and Model state along with selection. The selected-Face generation
reads selection alone. The Space Volume context reads the edit path and Model data to
update open, moved and unprotected status. The 42 Model-only sections keep the
previous published outcome when only selection or edit path changes.

| Owner | Sections that depend on Model data alone |
| --- | --- |
| Assemblies | Materials and Assemblies |
| Zones | Options, overview, Attached Zone list, Faces, Face usage, Assembly choices and Face settings |
| Windows | Settings, Frames, Glazings, Psi-install Types, Window Types, Units and glazed area by Face |
| Spaces | Spaces |
| Thermal Bridges | Thermal Bridge Types |
| Climate | Site, design temperatures and summary |
| Programs | Programs, Schedules, Equipment Sets and Zone occupancy |
| Mechanical | Zone service, Ventilators, Hot Water Systems, Water Heaters and Tanks, outdoor and indoor Heat Pump equipment and units, blended Heat Pumps, Electric Heaters, Pumps and Fans |
| Piping | Pipe Types and Piping Systems |
| Ducting | Duct Types and Ducting Ventilators |

Fourteen sections explicitly opt into every refresh because their state has no
declared generation. These cover the Colour-by legend, Library provider setup,
connections and catalogs, approved locations, attached-Face assignment, Face
classification palette, Window conversion and placement, Space label options,
marking and creation review, Thermal Bridge tool and Pipe tool.

Selection observers and the panel's Model observers request a refresh after
recording host events. Open and activation also refresh the active document. Tool
controllers, Library connection tasks and export request a refresh for session
state. Window conversion, Space review and label options, and attached-Face
assignment announce session changes. Zone names and copy repair, Space copy and
context reconciliation, Window repair and Model operations invalidate Model data.
Model changes with uncertain effects use the same authoritative path.

The Model-only Zones overview uses the Zones inventory projection. The public
whole read still includes the selection-dependent Make Zone target. Face usage
and Window area still share the Face inventory on authoritative builds. Selected
Face and Window rows now read from live occurrences in the active edit context.
Selected Duct, Pipe and Thermal Bridge rows use contextual reads and the current
Model's identity data to preserve duplicate and editability checks.

#### P2 review follow-up

The changes after the second posted review keep resync active through an older
replacement, reserve publication sequences per dialog, include root-level Volumes
in the standalone context read, and align the probe's inventory count with the
acceptance gate. The archive review covers these four changes.

The probe now distinguishes the four selected Window and Edge projections from
full inventory reads. Earlier captures keep their original flags. P2 reused
the timing windows, clock and native controller.

#### P2 evidence

The RBZ from `31db9bc9` matched its installed files and loaded as build
`c7300f24fe8a` in SketchUp 26.1.188 on macOS with Ruby 3.2.2. The native pilot
accepted 108 trials. One closed-panel Face click missed its target and was
excluded. Pure selection and verified clean navigation ran zero inventory
handlers on all three fixtures. I5 hid and showed the disposable Group through
SketchUp's menus, with the exact visibility readback and one authoritative
replacement per trial.

| Fixture | P1 open Face selection gap p95 | P2 open gap p95 | P2 closed gap p95 | P2 visible feedback p95 |
| --- | ---: | ---: | ---: | ---: |
| Residential | 280 ms | 40 ms | 29 ms | 73 ms |
| 42 Zones | 223 ms | 36 ms | 30 ms | 72 ms |
| 167 Zones | 630 ms | 33 ms | 35 ms | 83 ms |

Each timing cell has three valid trials. Residential double-click Face and
Zone entry feedback p95 were 50 ms and 55 ms. On 167 Zones they were 66 ms
and 67 ms. Across the three fixtures, the first publication after the first
release in these double-clicks was acknowledged within 108 ms. I5's 42-Zone
timer-gap p95 was 180 ms for Hide and 198 ms for Show. Those Model edits
still call the full inventory handlers. The P4 and P5 samples carry the
formal timing gates.

- C1 matched the baseline revision advances. Clean entry and exit each
  advanced twice and sent a delta. Content followed by entry advanced three
  times and rebuilt the inventories. Copy repair followed by exit advanced
  four times and preserved distinct Zone identities. Live checks confirmed
  that editing a shared Group rebuilt its sibling's Face references, that a
  sibling inside unused storage still affected the Zone's shared status, and
  that an opened unprotected Volume cleared its finding through a delta.
- C2 returned `revision.stale` with no write, recovered the same retained
  result, and applied the next current action once. Each result followed its
  authoritative replacement.
- C3 omitted one real publication and recovered with one replacement after
  the next delta. Native Model switch and close showed the correct session or
  no-Model state. A delayed former-session delta had no effect.
- W4 kept the draft, focus and scroll through a partial update and query
  result. A native-session Material write then changed the held thickness
  field to read-only. Enter made no additional write. Escape released the
  guard, and Zones showed the current selection.

`make ci` passed on the installed source. Ruby ran 3,690 tests with one
fixture skip, and JavaScript passed 1,271 tests. The Assembly dimension and Spaces browser checks
passed. Both posted reviews' threads are resolved. Raw native receipts,
fixture and build comparisons are under gitignored
`_private/host/panel-latency-p2/`. The native navigation fast path is proven
on SketchUp 26.1.188 on macOS. Other hosts keep conservative replacements.

### P3. Stop background delivery while the panel is hidden

1. Probe how `visibilitychange` and `focus` reach Ruby on the target SketchUp releases.
   Compare open and covered, minimized, restored without a click, reopened, and switching
   Models while minimized. Check the native flag and the page signal as separate reads.
   Use a validated, dialog-scoped visibility message only after observing both transitions.
   Treat missing, unverified or ambiguous signals as visible for background delivery. A
   supported host with no reliable restore signal still needs a documented fallback and
   native acceptance for its actual behavior.
2. Pause background reads before snapshot construction while a dialog is confirmed
   hidden. The per-section generations from P2 already say what is stale, so the hidden
   period stores no list of reasons. Activation of
   another Model while hidden requires full replacement on restore. On restoration, read
   the latest active session and do one catch-up, including any changes between visibility
   and the refresh callback. Duplicate focus and visibility notifications coalesce.
   A closed dialog discards its pending presentation work. Keep required replies and
   request recovery independent of the pause, and keep Model events, revision checks
   and feature work on their existing paths.
3. Test a background update while a native or panel form is open, and a restore while
   a request is unanswered.

**Gate.** Cases W1–W3 and C1–C3 pass. While confirmed hidden, background viewport events
send zero full snapshots and run zero snapshot queries. On restore the latest Model and
revision are visible after exactly one catch-up when anything changed, and a second focus
event produces no extra refresh. If a target host cannot reliably report both transitions,
record the observed fallback and leave that host's hidden-delivery claim open.

PR [#636](https://github.com/ph-composer/ph-composer-skp/pull/636) completed two posted
review cycles. Include the subsequent changes to queued native navigation, resync ordering
and detach during replacement in the final archive review.

#### P3 evidence

The native run used SketchUp 26.1.188 on macOS with Ruby 3.2.2. The installed package
matched build `da58419ec126` from `d3376238a518` byte for byte. W1–W3 and C1–C3
passed on that package.

- Hidden selection, edit-path and committed changes produced zero background snapshots
  and zero snapshot queries. Restoration showed the latest Model in one replacement.
  A held Assembly draft survived a hidden Material edit. It became read-only when its
  Material changed, Enter made no write, and Escape cleared the guard.
- Restoration showed the newly active Model after a switch and after the previous Model
  closed. Closing the only Model while minimized produced one empty snapshot on restore.
  Duplicate focus produced no additional snapshots.
- A covering SketchUp dialog kept Chromium visible and the panel updated. In a separate
  run, a native document window fully occluded the panel and Chromium reported hidden
  while the native minimize flag was false. Resizing the document clear of the panel
  delivered one replacement without a click. The visible switch-and-close case was rerun
  with the native document and panel side by side.
- Closing and reopening the panel reset its presentation, and callbacks from the old
  dialog could not refresh the new one. After two deliberately dropped replacements,
  restoring inside the normal resync interval sent one full replacement without a click.
  The lost-reply control intercepted one action result. Check status delivered the
  retained stale refusal after a snapshot and made no write. Fault restoration returned
  `restored: true`.
- C1 matched the previous package's revisions and outcomes. Clean entry and exit sent
  deltas with zero full inventory handlers. Content commits and repaired copies still
  sent replacements. C2 matched the refusal, retained status and successful action
  order. C3 recovered from the induced gap and showed the correct Model after switch,
  close and final empty state.

The matched minimized residential pilot accepted all 12 I1–I4 trials. P2 sent 18
partial snapshots and ran 378 query handlers in the corresponding pilot. P3 sent
zero and ran zero. Six additional minimized synthetic I5 hide/show trials also
changed native visibility and ran zero snapshot work. These trials followed a fresh
process after the fault case.

The hidden-delivery claim is verified on this macOS build. Other supported host builds
continue ordinary background delivery. Raw recordings, exact package and fixture receipts
are under `_private/host/panel-latency-p3/`.

### P4. Bound native edits and reduce work after a real change

After P1 to P3 a real commit still rebuilds every Model-data section on the main thread,
and that cost grows with the Model. The baseline has one measured instance, hiding a
Group at 575 ms. Measure before choosing the remedy.

1. With P1 to P3 in place, run E1 and I5 on the residential copy and both synthetic
   sizes with the panel open, minimized and closed. Record the largest main-thread gap
   in the window, each input's delay to its first host callback, the sections built,
   handler runs and script bytes. Profile a real Face or Window Unit change, a move or
   copy affecting a host reference, assignment of an independent definition, Undo/Redo
   and first usable panel state after opening. Include the Window Unit areas, Window
   Units, Faces and Mechanical Ventilator sections in the report. Draw a dependency
   tree for the remaining slow queries from source and traces.
2. Choose the remedy from that measurement. Record the choice and the rejected options
   in this packet before implementing. The candidates can combine. Prefer the one that
   meets the E1 gate with the least new protocol.
   - **Defer Model-data sections until the edit settles.** The session already tracks
     the active tool and its state. Selection and edit-path sections still publish on
     the next turn. Action invoke and retained status keep snapshot-before-result.
   - **Build only what the page consumes.** The page declares the section names its
     visible pane and global controls read, and none while hidden. Sections are read
     across areas (the Zone overview feeds Zones and Windows views), so interest goes by
     section name and never by pane ownership. A pane switch then needs a catch-up.
   - **Split the Model-data build across timer turns.** Restart when a generation moves,
     so the largest stall is one section.
3. Use the P2 dependency audit to skip unnecessary reads after known changes.
   Keep the full replacement path for uncertain invalidation. Any state retained across
   refreshes needs a dependency list and tests covering host visibility and tags, entity
   transforms, Undo/Redo, model activation, deferred repair, copies/shared definitions,
   and genuinely different named occurrences. Model revision alone is too broad for reuse
   across edit-path changes and too narrow as a key for selection. Verify every other
   generation used against the facts it represents.
4. Compare exact owned records, reported areas, occurrence references, readiness findings
   and action outcomes before and after. Check successful and stale action invoke/status
   so the panel result still follows its authoritative data. Compare actual bytes and
   elapsed time. Keep any further changes proportional to measured remaining cost.

**Gate.** Cases E1 and C4–C8 pass. The E1 budget and the fresh-open and edit timing
guardrails pass. The chosen remedy and its measurement are recorded here. The section
outcomes and retained public results match across geometry, definition, and session cases.

#### P4 baseline and decision

The P4 pilot used the accepted P3 package `da58419ec126` on macOS SketchUp
26.1.188. Every edit's next click was scheduled 250 ms after the preceding click.
The open, minimized and closed conditions used the same disposable Model and
verified geometry or visibility. Each comparable pilot cell has three valid trials.
The dense open Line cell had six failed attempts and no valid exact geometry.

| Fixture | Valid edit trials | Largest p95 open-minus-closed timer gap | Last Line input p95 open / closed |
| --- | ---: | ---: | ---: |
| Residential | 45 | 241.8 ms, Hide Group | 95.2 / 5.6 ms |
| Synthetic, 42 Zones | 45 | 179.2 ms, Push/Pull | 3.1 / 15.2 ms |
| Synthetic, 167 Zones | 42 | 622.9 ms, Hide Group | No valid open readback / 6.9 ms |

Move and Push/Pull accepted their final clicks on all lanes. Their latest-input
callback p95s stayed within 4.1 ms of the comparable closed controls. The native
Move completion delivered two commit callbacks for one click. Its trace checks
that the first click enters the active gesture without a commit, then uses the
first callback after the final click. The longer Line gesture produced five
separate commits and kept its native tool state active at every segment.

The 167-Zone Model ran the same real edits and readbacks as the 42-Zone Model.
The dense definition edit, Undo and Redo spent 582, 594 and 573 ms in their
snapshot builds. Moving the host Zone took 553 ms, assigning the independently
copied Window Type took 601 ms, copying the Zone took 584 ms, and changing tag
visibility took 573–615 ms. The held draft survived Undo and Redo. The copied
Zone's two placements began with one definition and ended with independent
Faces, Windows, and host paths. The original and copied Window references
resolved to their own Zones.

| Section | Dense real-edit span |
| --- | ---: |
| Faces | 215–241 ms |
| Window Unit areas | 43–64 ms |
| Window Units | 12–20 ms |
| Mechanical Ventilators | 4–5 ms |

The named spans are inclusive, so they should not be added to the spans of
queries they call. One dense native Hide build spent 217 ms on the Faces section,
including 159 ms in its handler. The Zone overview section took 96 ms. Another
pilot build spent up to 257 ms on Faces alone. Its shape explains the shared
work retained from P1.

```text
snapshot
  Zones overview → Zones inventory → occurrence records and Face areas
  Faces → faces.all → occurrence paths, geometry, classifications and links
  Window Units → units.all → explicit host contexts and Zone states
  Window Unit areas → glazed_area_by_face → existing faces.all and units.all reads
  Mechanical Ventilators → ventilators.all → owned records and served Zones
```

The dependency paths come from the [Zones and Faces handlers](../../src/ph_composer/features/zones/faces/operations.rb),
[Window Unit areas](../../src/ph_composer/features/windows/units/areas.rb), and
[Mechanical Serves reads](../../src/ph_composer/features/mechanical/serves/state.rb).

The 42-Zone fresh-open pilot accepted three trials each before and after a
Window Type edit. First usable p95 was 777 ms before the edit and 748 ms after
it, with build p95s of 164 and 160 ms. Native Undo and Redo acknowledged the exact
name at 471 and 461 ms p95. The measured budgets stay at 150 ms for additional
main-thread gap, 35 ms for additional per-input delay and dense-lane growth, and
the larger of 50 ms or 10% for the Undo, Redo and fresh-open guardrails. The pilot
sets the comparison and the formal samples use the packet's 30-trial counts.

Build changed Model data in groups of sections on the UI timer, with an initial
soft target of 40 ms per turn. Keep one `SnapshotReads` for the entire build and
publish one complete snapshot. If the active Model, presentation or relevant
Model and view state changes between turns, discard the candidate. Fresh open and
explicit request replies continue to build synchronously. Keep the last coherent
panel state during the brief native Line sequence, then begin the background
build after 300 ms without another Line commit. Model events, revision checks and tool behavior keep running during that
interval.
The measured Move and Push/Pull callback delays support starting their refreshes
without that quiet period.

Reduce the largest Faces section's work by sharing a native capture across a
Face row's area and classification, with a lightweight geometry read where the
reply only needs measurements. Preserve the world-space loops, gross area of a
Face with glued Windows, transformed normal and exact ground-depth comparison.
Keep the established full replacement for uncertain invalidation and use the P2
bounded context reads on a clean selection or edit-path update.

Quieting every edit would leave the end-of-edit stall and add delay to native
Undo and Redo. Typical section slicing alone would leave the measured
215–257 ms Faces section. Restricting data to the active pane would add a new
interest protocol across views that already share the Face and Zone reads.
The candidate combines a shorter largest section with grouped background work and
Line-only quieting. Check the maximum group and final feedback separately on the
packaged build. Keep raw baselines and reproducible scripts under
`_private/host/panel-latency-p4/`.

The first packaged development calibration restored the intended five Line
segments in the dense Model. The dense Faces section still took 173–187 ms.
The largest through-feedback timer gaps were 186–202 ms dense and 58–71 ms
on the 42-Zone Model. Add time checks within the measured expensive inventory
loops, plus a check before validating and copying a completed large result.
Validation and copying took 59–77 ms after the dense Faces handler returned.
Window Units and Ventilators stay on their existing read paths.

A native probe on the disposable dense Model yielded and resumed Face reads on
the same SketchUp main thread, then canceled the suspended read and observed its
cleanup. Limit suspension to background snapshot builds and yield only after
native calls return. Inventory iteration must hold a Ruby array before it can
yield. A canceled build closes its query state and cannot publish partial data.
The ordinary request path still runs its handler to completion synchronously.
Ruby 2.7 supports resuming and canceling that cooperative work. [Ruby Fiber API](https://ruby-doc.org/core-2.7.0/Fiber.html)

#### P4 native acceptance

[PR #637](https://github.com/ph-composer/ph-composer-skp/pull/637) ran `make ci` at
`e8831270f345`. SketchUp 26.1.188 with Ruby 3.2.2 loaded verified RBZ build
`cb109bd1118d`. C1–C3 and the W1, W2 Model-switch and W3 resync cases passed on this
package. C3 recovered at presentation sequences 1, 4, 5, 6 and 7 through gap
recovery, activation, return and close. The 42- and 167-Zone edit profiles both
passed the 13 case readbacks, including a held unrelated Window Type draft through
native Undo and Redo, moved host geometry, a copied Zone and tag visibility.
Newly allocated Window Types were paired by their unique scripted names because
the catalog orders them by identifier. Their references were matched one to one
through all cases.

| Fixture | Valid | Rejected | Largest open-minus-closed timer p95 | Largest later-input p95 increase | Line timer p95 open / closed |
| --- | ---: | ---: | ---: | ---: | ---: |
| Residential | 450 | 0 | 72.0 ms | 2.8 ms | 107.2 / 74.1 ms |
| 42 Zones | 450 | 0 | 39.0 ms | 4.5 ms | 74.7 / 53.6 ms |
| 167 Zones | 450 | 0 | 50.9 ms | 2.7 ms | 67.1 / 56.8 ms |

Each action and condition had 30 valid trials. Every timed dense Line produced the
five expected segments at 250 ms input spacing. The largest difference between
the two synthetic lanes was 21.6 ms for the extra timer gap and
9.9 ms for the extra later-input delay. All minimized edit cells
recorded zero background snapshot work.

| First usable acknowledgement | P3 p95 | P4 p95 | Allowed P4 p95 |
| --- | ---: | ---: | ---: |
| Undo | 455.1 ms | 465.5 ms | 505.1 ms |
| Redo | 439.6 ms | 450.2 ms | 489.6 ms |
| Fresh open | 761.3 ms | 795.8 ms | 837.4 ms |
| Fresh open after edit | 758.9 ms | 770.6 ms | 834.8 ms |

All 30 trials in each guardrail cell acknowledged the expected state. Source
Models, complete traces and installed-byte receipts remain in the gitignored
native evidence folder.

The archive review also covers the post-cap P4 changes in `e8831270`: pending
native routes wait for the latest reserved sequence, nested contributor queries
check cancellation without yielding across the caller's native iterator, and the
probe excludes reentrant synchronous replacements from discarded work. The
existing location-store refresh covers a native approval during a grouped build,
with a regression that drives the menu handler after the locations section read.

### P5. Verify on the native host and account for remaining delay

1. Run the matched acceptance matrix on the final packaged build. Compare the primary
   residential Zones → Geometry runs and the supplemental Zones → Spaces runs. Repeat the
   native gesture set on both synthetic Models. Check Colour-by off, then a representative
   mode and readout. Use the same Model, window positions and camera for paired results.
2. Where view movement or overlay drawings still shows a delay, record native frame
   evidence in a separate pass and attribute host timing, overlay building/drawing and
   Chromium work separately. Orbit the small and dense synthetic Models at matched
   camera speeds. Use actual native window evidence for a paint claim. Treat a probe's
   main-thread timer gap and Chromium frame acknowledgement as their own metrics.
3. Run `make runtime-manifest` after changes to shipped panel assets, and `make panel-manifest`
   for module inventory changes. Run `make ci` on the final implementation. Screen
   affected native cases through the existing ledger and add case entries when the
   synthetic regressions need independent reruns. Record only publication-safe synthetic
   results in the shared ledger. Keep source Models, captures and raw measurements
   private. Record the installed build and outstanding host coverage in the stage table.

**Gate.** Primary performance budgets and the native correctness checks below pass on
the named proving host. Open remaining viewport investigation separately with its
measured scope if it survives the panel fixes. Change the durable architecture to
describe the actual released transport and scheduling only after those changes land.

#### P5 final native acceptance

The [P4 implementation](https://github.com/ph-composer/ph-composer-skp/pull/637)
merged as `2f02445b0050`. The installed P5 package was the same verified
`cb109bd1118d` RBZ on macOS SketchUp 26.1.188 with Ruby 3.2.2. The native ledger
dependency screen covered all touched shipping paths. The targeted synthetic results are in
[PL01-42, PL01-167, PL02-42 and PL02-167](../native-acceptance/evidence/panel-interaction-latency-2026-12-03.md).

The panel's internal Overview tab is labeled Zones. Geometry was the primary
view, and Spaces was the alternate view. The setup selected each explicitly and
verified it in the boundary checks. Residential Geometry had 30 valid trials per
gesture and condition. The record retains five rejected attempts. Times are in milliseconds. Timer cells report p50,
nearest-rank p95 and maximum.

| Gesture | Baseline open p95 | Final open | Final minimized | Final closed | Final open feedback p95 | Final open minus closed p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Select a Face | 696.5 | 30.9 / 41.0 / 41.1 | 28.3 / 34.1 / 35.6 | 28.6 / 34.7 / 35.4 | 146.4 | 6.3 |
| Select a Face and bounding Edges | 701.0 | 33.5 / 43.4 / 104.4 | 30.2 / 39.9 / 44.6 | 31.2 / 39.9 / 50.8 | 131.1 | 3.5 |
| Enter a Zone | 698.4 | 42.8 / 52.4 / 73.7 | 66.7 / 80.6 / 81.2 | 70.5 / 85.0 / 133.1 | 120.5 | -32.6 |
| Exit a Zone | 630.7 | 49.8 / 61.2 / 61.6 | 48.1 / 59.3 / 60.0 | 49.9 / 60.7 / 61.3 | 359.8 | 0.5 |

The Spaces view had six valid trials per gesture and condition. The original and
final runs each retained one rejected attempt. The primary timing gate uses
residential Geometry and applies the pointer-feedback budget to I1–I3.

| Gesture | Baseline open p95 | Final open | Final minimized | Final closed |
| --- | ---: | ---: | ---: | ---: |
| Select a Face | 642.5 | 30.7 / 42.3 / 42.3 | 28.9 / 33.5 / 33.5 | 28.0 / 36.4 / 36.4 |
| Select a Face and bounding Edges | 627.3 | 34.0 / 125.4 / 125.4 | 32.8 / 34.1 / 34.1 | 32.4 / 34.8 / 34.8 |
| Enter a Zone | 676.3 | 50.7 / 68.5 / 68.5 | 69.2 / 77.5 / 77.5 | 64.1 / 77.5 / 77.5 |
| Exit a Zone | 621.2 | 50.1 / 56.4 / 56.4 | 49.9 / 59.6 / 59.6 | 53.4 / 62.4 / 62.4 |

Each residential series retained one valid double-click that coincided with a
scheduled save refresh. The two offsets matched the independent 300-second
autosave observation to within one second. The replay captured the native
pre-save and post-save callbacks, the scratch recovery file and a new Model-data
generation without a revision advance. A full replacement followed.
The original timings remain in the tables. Separate monitored repeats accepted
30 Geometry and six Spaces double-clicks without save callbacks or whole-Model
inventory reads.

Each synthetic lane repeated five gestures, including both Face targets. The table
shows Face selection. All pure selection and navigation trials ran zero whole-Model
inventory reads. An earlier dense-lane run stopped at a lost native window
boundary. The rerun reseated the document and verified the same camera and
window bounds for each condition.

| Zones | Valid | Rejected | Open | Minimized | Closed | Open feedback p95 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 42 | 45 | 1 | 35.1 / 41.9 / 41.9 | 35.6 / 36.8 / 36.8 | 28.4 / 30.8 / 30.8 | 114.1 |
| 167 | 45 | 0 | 33.2 / 46.0 / 46.0 | 30.0 / 34.4 / 34.4 | 34.9 / 35.4 / 35.4 | 330.9 |

On the 167-Zone lane, the Face-selection acknowledgements took 319.5–330.9 ms,
including 194.2–202.6 ms in Chromium receive, with 5.1–12.5 ms of host snapshot
work and zero inventory reads. Dense double-click acknowledgements took
358.5–390.5 ms and Zone entry took 309.0–326.8 ms. These three-trial cells identify
a dense-panel rendering cost after the primary residential gate passed. The
[deferred pane-rendering work](https://github.com/ph-composer/ph-composer-skp/issues/639)
is open for that measured scope.

R1 matched the 62 common section outcomes on all three fixtures after accounting
for the P2 separation of the Zones inventory and the additional Spaces context
section. The public whole Zones result separately matched the original exactly.
The final snapshot used 65 distinct reads once each. C7 passed distinct params,
refused grants, busy refusal, detached results and retry. W4 held the same
invalid in-place draft and focus during a partial update and a query reply,
refused a stale save after a real record change, and showed the current Face
selection on the first allowed return to Zones.

The archive review found a pending native route could survive a Model switch and
open unexpectedly on returning to its target. A usable presentation now discards a
route held for a different Model. A targeted check used installed build
`3284a9812956` from `aedbb6bd325d` on the same macOS SketchUp host. With the panel
minimized, the driver queued a route for the 167-Zone Model. The 42-Zone Model's
replacement cleared it on restore. Returning to the 167-Zone Model showed Zones
without replaying navigation. A fresh route opened Climate once.

The benchmark now leaves the matched timing gate unavailable when an edit run
has multiple closed control blocks. It attributes a moved click using qualifying
transaction callbacks. Replaying the 1,350 captured P4 edit trials matched every
recorded callback and the original summaries. Timing receipts retain the source
fingerprints for their capture build.

Orbit used the same initial camera, native 180-by-60-point drag and 1.2-second
motion in each lane. A SketchUp document-window stream from ScreenCaptureKit
provided changed viewport frames. Each table row covers three runs. Frame spacing
uses capture presentation timestamps. The timer and Chromium events remain
separate host and browser measurements. [Apple ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos)

| Zones | Overlay | Changed frames during drag | Changed-frame p95 range (ms) | Highest overlay draw p95 (ms) | Snapshot builds | Chromium receives |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 42 | Off | 55–57 | 34.7–37.2 | 0.0 | 0 | 0 |
| 42 | Face type | 53–55 | 34.8–35.2 | 7.5 | 0 | 0 |
| 42 | Face type + Show Spaces | 48–53 | 35.0–36.9 | 8.3 | 0 | 0 |
| 167 | Off | 53–57 | 34.5–35.1 | 0.0 | 0 | 0 |
| 167 | Face type | 52–57 | 34.8–35.5 | 16.0 | 0 | 0 |
| 167 | Face type + Show Spaces | 55–56 | 34.8–36.0 | 9.9 | 0 | 0 |

Across all Orbit runs, p95 spacing between changed viewport frames was
34.5–37.2 ms. The drags recorded zero snapshot builds, Chromium receives or
overlay rebuilds. The remaining full-refresh growth after real edits is tracked
in [#638](https://github.com/ph-composer/ph-composer-skp/issues/638).

### Deferred from this packet

- **Pane render boundary in `html/panel.js`.** The earlier plan limited repaint to
  visible sections and marked hidden panes dirty. Chromium's receive ran outside the
  main-thread gap at about 73 ms for a full snapshot, inside the 150 ms feedback
  budget once the Ruby share is small. The change also touches held drafts, focus,
  navigation guards and inspectors in every section. Reopen it if the visible feedback
  gate fails after P2 with the Ruby share inside its budget.
- **Unbounded inventory sections at multifamily scale.** The evidence is one small
  residential Model. Snapshot sections read whole-Model inventories that the registry
  already marks as unbounded, with a paged read preferred. Open a separate packet if
  the dense synthetic lane still shows growth with Model size after P4.

## Validation matrix

Prepare actions outside the observation window and verify the expected state in a separate
call. Start with the normal Select tool. Run comparable conditions in forward and reverse
blocks with the same fixture and installed build. Validate actual persistent ids and
occurrence paths as well as counts. Each row's assertion can be reproduced independently.

| Case | Action and setup | Required observation |
| --- | --- | --- |
| I1 | Inside a Zone, single-click a classified Face, then click another and clear | Exact selection, current assignment controls and editability. Pure selection issues zero full inventory reads |
| I2 | Double-click the same Face with no selection | Face and expected bounding Edges selected. Both clicks land with only bounded context reads |
| I3 | From the root, double-click a Zone at a verified target | Exact edit path and Face affordances. Both clicks land within budget |
| I4 | Exit the Zone using native Close Group. Repeat after a real edit | Empty edit path and correct panel state. Check the clean and edited paths separately |
| I5 | Hide and show a disposable Group through native controls | Native visibility changes, the affected view and records are correct, and the commit is handled. Timed with E1 |
| E1 | On a disposable Group with the panel open, Move it, Push/Pull one Face and draw a five-segment Line, each by native pointer with the next input following at a fixed interval | Every input lands and the resulting geometry matches. The panel shows the final state. The largest stall and the per-input delay meet the E1 budget |
| R1 | Build one snapshot with the standard composition and count handler runs per query and params | No handler runs more than once per query and params. Section outcomes match the baseline |
| W1 | Minimize a ready panel, do I1–I4 and a native Model edit, then restore without a click | Dirty work is preserved. Confirm zero background full snapshots and query reads while hidden, and one correct catch-up |
| W2 | Minimize on Model A, activate B, then restore. Repeat with A closed | B is shown at its current revision, or the no-Model state when appropriate. A's queued work cannot repaint B |
| W3 | Close/reopen the panel and cover/uncover it. Also test duplicate focus events | Full initial snapshot for the current session, no stale reply from the closed dialog, no duplicate catch-up |
| W4 | Hold an inline draft or form on the active pane, receive a partial update for another pane and a result, then attempt to visit that pane before and after resolving the draft | Guard holds while the draft requires it. The pane shows current rows on first allowed display. Inspector choice, focus, scroll, Save/Cancel and request recovery keep their existing behavior |
| C1 | Content commit immediately before entry, then a clean entry/exit and delayed watcher repair | Each refresh builds the sections whose state changed: all Model-data sections after the content commit, edit-path sections after a clean entry or exit. Revision and deferred repair behavior match installed baseline |
| C2 | Attempt an action with a stale revision after navigation or Model switch, then recover its status | Existing refusal/effect, zero writes, retained result and no duplicate apply. Current snapshot and successful next action work |
| C3 | Exercise visible update, delayed duplicate, gap, failed section, old session and model close during queued refresh | Atomic merges, one resync, correct empty or refusal state and no stale repaint. Use deterministic transport tests plus native switch/close |
| C4 | Edit a definition, then Undo and Redo through native controls | One Undo step, exact original/restored records, updated pane state and stable unrelated drafts |
| C5 | Split or copy a Zone with paired Faces and a Window Unit, including two occurrences of a definition | Exact occurrence references, correct findings, no reuse of a sibling's cached data |
| C6 | Change host transforms, tag visibility or visible Group state | Matching native state, Window host/areas and relevant controls after hide/show and a refresh |
| C7 | Alternate successful and refused reads across distinct params, grants or sessions (where relevant) | Outcomes are validated and detached. A failed read leaves another caller or later retry correct |
| C8 | Open a fresh panel with the disposable Model active and repeat after a genuine Model edit | First usable panel shows current data. Both timing guardrails and exact result readbacks pass |

### Sample and performance gates

- Repeat I1–I4 on the residential copy in Zones → Geometry with at least **30 valid trials
  per gesture and condition** for both baseline and final build. Repeat with six valid
  trials per gesture and condition in Zones → Spaces. Include the two synthetic sizes as
  a scaling check. Record sample count, p50, nearest-rank p95, maximum and rejection count.
  A wrong gesture or missing host readback is a failed attempt. An absent frame for a
  verified visible result before the cutoff counts against the feedback gate. Keep those
  timeouts visible and above the 150 ms threshold when calculating p95. A trial can have
  a valid host timing and a failed browser feedback result. Frames are expected only in a verified visible condition.
- The host statistic is each trial's largest observed gap in the 25 ms timer during
  the gesture observation window, using the same interval and window for both builds.
  Time one select click at a time for I1, and use the clean exit for I4. Keep the edited
  exit as a separate correctness case.
  In residential Zones → Geometry, open-panel p95 for I1–I4 must be within **35 ms**
  of the same-build closed-panel p95. Open-panel p95 for I1 and I3 must fall at least
  **85%** from their matched baseline p95 in that view. Zones → Spaces timings are
  supplemental.
  Preserve the separate zero-full-inventory condition, including when the dense fixture grows.
- The **150 ms** visible feedback p95 gate applies to I1–I3 in residential Zones → Geometry.
  Measure to the first acknowledged frame for the expected final state. Use the single
  mouse-up for I1 and the second mouse-up for I2 and I3. Keep native menu launch and
  AppleScript overhead separate from this pointer budget. Verify references and panel
  state in addition to the timing marker.
- For E1 and I5, run at least 30 valid trials per condition on the residential copy and
  both synthetic sizes. Post the inputs of each edit **250 ms** apart and record the
  interval in the run spec. Observe from the first input until the panel acknowledges
  the final state. Two measures apply to that whole window, whichever remedy P4 picks.
  The largest single main-thread gap at open-panel p95 may exceed the same-build
  closed-panel p95 by at most **150 ms**. For every input after the first, the delay
  from posting it to the first host callback it causes must be within **35 ms** of the
  closed-panel p95. As a scaling check, each measure's open-minus-closed difference on
  the 167-box lane must be within **35 ms** of the same difference on the 42-box lane.
  These numbers are proposed. Confirm them against the P4 pilot before the formal
  sample, and record any change and why.
- For C4 and C8, record baseline and candidate first usable acknowledgement on at least
  30 trials each using the same edit or open command. The candidate p95 may increase
  by at most the larger of **50 ms or 10%** of the matched baseline p95. These are proposed
  guardrails for real changes and opening. Record both snapshot cost and end-to-end time.
  If either gate fails, scope the next profiling step with measured spans.
- Use existing focused tests as the first offline gate. Extend
  [session tests](../../tests/ruby/sessions_test.rb), [snapshot query tests](../../tests/ruby/snapshot_queries_test.rb),
  [panel and message tests](../../tests/ruby/panel_test.rb), and [panel application tests](../../tests/js/panel_app_test.js)
  for the corresponding contracts. Use the [browser preview](../../tools/ui-preview/.index.md)
  to check render counts, held state and errors. Use the [native case ledger](../native-acceptance/README.md)
  to record observed native behavior. A stub or browser result covers only its own boundary.

Run these focused checks from the checkout as the relevant stages land. The commands use
the existing suite entry points and the development guide owns the package and host setup.

```sh
rbenv exec ruby -Itests -e 'ARGV.each { |file| require File.expand_path(file) }' \
  tests/sessions_test.rb tests/registry_test.rb tests/snapshot_queries_test.rb \
  tests/panel_test.rb tests/panel_messages_test.rb
node --require ./tools/js_test_stdout.js --test --test-force-exit --test-timeout=60000 \
  tests/panel_app_test.js tests/panel_regions_test.js
uv run pytest -q tools/hostkit/tests/test_interaction_benchmark.py
uv run tools/hostkit/acceptance_ledger.py status --changed src/ph_composer/shell/panel.rb \
  --changed src/ph_composer/session/model_session.rb --changed src/ph_composer/html/panel.js
```

Add the actual changed source paths to the dependency screen. Record the case ID, build,
fixture, expected and observed state, timing result, and any fallback in each receipt.
