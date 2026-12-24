# SketchUp interaction performance

Use the development host bridge to capture timings from the installed extension. The
probe lives in the host kit, outside the RBZ. It works on the SketchUp UI thread and in
the panel's Chromium page. It does not install a persistent preference or send telemetry.
The [shared synthetic baseline](../../planning/native-acceptance/evidence/interaction-baseline-2026-12-03.md)
records the matched measurements for the panel follow-up issues.

## Prepare a run

1. Follow [native-control capabilities](../../context/NATIVE_CONTROL_CAPABILITIES.md).
   Verify SketchUp is free to use. Copy the fixture under `_private/host/`, open the copy
   and record its hash, the installed build, SketchUp version and display setup. Keep the
   source fixture closed. Verify the installed package with
   [the host acceptance tools](ACCEPTANCE_RUN.md).
2. Set a repeatable camera, tool, edit path, selection and overlay state. Put the model
   and panel side by side with room for the intended viewport point. Record the window
   bounds, active tab and selection targets. Read model state after test clicks to confirm
   the coordinates. For a minimized panel, read the native minimized flag. SketchUp can
   report `HtmlDialog#visible?` as true while the panel is minimized.
3. Use the same warmed fixture and panel state within each condition. Alternate the
   order across blocks to reduce warm-up and drift. Keep profiling runs free of builds,
   unrelated input and other active host probes.

### Synthetic geometry lanes

Build in an empty unsaved SketchUp document with the panel closed. For each size, load
the same fixture script and run the build command, then read the state in a separate
bridge call after SketchUp has handled deferred work:

```sh
uv run tools/hostkit/host_bridge.py eval \
  "require \"$PWD/tools/hostkit/interaction_fixture.rb\"; PhComposerInteractionFixture.build(42)"
uv run tools/hostkit/host_bridge.py eval 'PhComposerInteractionFixture.readback'
```

Repeat with 167 boxes in a second empty document. Use 250 boxes for the larger lane.
It adds 32 hosted Window Units, 32 Spaces with real Floor Segments and 32 Ventilators
assigned through Serves. The generator reuses the
[gesture-cost geometry and authoring](../examples/authoring/gesture_cost_walkthrough.rb)
and [Window Type authoring](../examples/authoring/windows_walkthrough.rb). Its readback
includes actual Zone, Face and current reciprocal-pair counts, the first Zone's roof
and west wall references, the roof's bounding Edge paths, a hosted Window Unit and its
Type ID, the counts of Windows, Spaces and Ventilators, and a separate edit Group.
That Group is 3 m square and stands at
(-6 m, -6 m), clear of the Zone rows. Save each model under `_private/host/`, set the
same camera and view size for both by explicit position and target, and reopen each
saved file on the proving build before its run. Record the readback and calibrate each
pointer coordinate against those occurrence paths. Select the same Face and the same
number of Edges in both lanes. Use actual Face counts in evidence because native
reconciliation can change the pre-reconciliation totals of 252 and 1,002.

### Building versions

`versions_fixture.rb` builds the file-size and speed files for several copies of one building
in a file, and `versions_measure.rb` times one of them. Three sizes, each Zone a 12 m by 6 m by
3 m box, ten to a row and flush along it, with classified Faces, solved pairs, 12 Window Units
and 6 Spaces:

| Size | Zones | Ventilators, Ducting groups and Piping groups |
| --- | ---: | ---: |
| `small` | 3 | 0 |
| `medium` | 30 | 10 each |
| `large` | 200 | 60 each |

Every product record is written by a shipping operation. Start from a fresh copy of the blank
template with its scale figure erased and the panel closed. The build is a queue of steps, so no
bridge call outlives its timeout. Repeat `advance` until it answers `"done": true`:

```sh
uv run tools/hostkit/host_bridge.py eval \
  "require \"$PWD/tools/hostkit/versions_fixture.rb\"; PhComposerVersionsFixture.start(\"medium\")"
uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.advance(90)'
uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.save("<abs>/medium-root.skp")'
uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.wrap'
uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.save("<abs>/medium-v1.skp")'
uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.add_versions(2)'
uv run tools/hostkit/host_bridge.py wait-for session_settled --param session=<uuid> --deadline 1800
uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.repair_timings'
uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.save("<abs>/medium-v2.skp")'
```

On current builds, `make_zones` creates the active Building Group automatically and `start` resets
any active native tool to Select. `wrap` renames the active Building Version to `Building Version 1`,
wraps its Zones and Spaces in a storey Group inside that Building Group, and solves again since
every pair's stored path gains a step. It refuses if any table reads a different count afterwards.
`add_versions(n)` duplicates the first Building Version through `ph_composer.building_versions.duplicate`
until there are `n` and ensures the first version is active so every copy stays hidden and locked.
`save` refuses while any Group definition has more than one placement; Window Types share their
definition by design and are not counted. `counts` reports active-version Zone, Space and Window
Unit counts, repeated ids, and findings by code. On unversioned Models (files with no Building
Versions state record), `wrap` and `add_versions` fall back to raw Building Group wrapping and
deep-unique copying.

Measure each file in a fresh process. Load the script, then make one bridge call per step:
`identity` (bytes, SHA-256, versions and resident memory; it refuses a file with a shared Group
definition, so call it first), `read(table, 3)` for
each of `READS` (one table's whole-Model read per call), `export_walk(3)` (the export walk without
the translation, or the time to its refusal), `preflight(3)` (every preflight, findings by code),
and `orbit(36)` (forced redraws round the visible building, with the other versions hidden, then
hidden and locked, then framing every version, and selection). `panel_open`, then `panel_start`
and `panel_stop` per trial, after loading `interaction_probe.rb` with the panel closed, time a
Ruby edit to the edit target until the panel's last frame; this is not a pointer-up time.
`solve(3)` times Solve on the visible building's Zones, retiring their pairs before each run so
each apply does the work. It and the panel trial write to the Model, so run them last and close
without saving.

### Underlays

`underlay_fixture.rb` builds four Zones with a Space each and a drawing beside them: loose Edges in four locked Groups at
the Model root, 100,000 in all unless told otherwise. Start in a new, empty, unsaved document with the panel closed. The
same calls run on a build without the skip, so load the script from one checkout for both builds:

```sh
uv run tools/hostkit/host_bridge.py eval \
  "require \"$PWD/tools/hostkit/underlay_fixture.rb\"; PhComposerUnderlayFixture.build(100_000)"
uv run tools/hostkit/host_bridge.py eval 'PhComposerUnderlayFixture.measure(5)'
```

`measure` gives the median of five committed edits, five Make Zones and five Spaces reads. The edit's timing includes
the work its commit leaves to timers. `build(0)` gives the same Model with no drawing, which is the time to compare with.
On a build that passes Groups by, `test_cost` times the one reading after an Undo, the answers after it and
`Entities#length`.

`plant(way)` puts one record inside the first drawing through no PH-Composer store: `zone`, `grouped_edge`, `explode`,
`swapped_component` or `face_at_the_same_length`. In a later call `compare` reads every record with the skip and with the
plain walk; `agree` must be true and the first `passed_by` false. `planted` counts the records naming the planted Zone,
read by the plain walk. Repeat it after `PhComposerUnderlayFixture.undo` and `.redo`, each in a call of its own:
they call `Sketchup.undo` and `Sketchup.redo`, which act with SketchUp in the background, where the Edit menu's actions
do nothing. `planted` then drops by one and comes back. A plant that fails aborts its operation.

### Make Zone beside large drawings

`make_zone_timing.py` times successive Make Zones in fresh SketchUp processes and records every call's elapsed time,
collection time, collection counts and allocated objects, with the live `Sketchup::Edge` objects before and after.
Build the seeds once, each from a launch of its base: `seed(path, zones)` on a blank template, then
`draw(path, edges, count: 1, marked: true, hidden: false)` on a seed. Keep plans, seeds and results under
`_private/host/`.

```sh
uv run tools/hostkit/host_bridge.py eval \
  "load \"$PWD/tools/hostkit/make_zone_timing.rb\"; PhComposerMakeZoneTiming.draw(\"$PWD/_private/host/run/marked.skp\", 100_000)"
uv run tools/hostkit/make_zone_timing.py run _private/host/run/plan.json _private/host/run/results.jsonl
uv run tools/hostkit/make_zone_timing.py summary _private/host/run/results.jsonl plain
```

The process starts on the plan's `blank` Model, runs an arm's `before` file, then opens the seed, so `before` can
detach another extension's observers ahead of the open. An extension that enumerates the drawing creates one Ruby
object per Edge, which stays live until a collection after the Model closes. Read `opened.live_edges` in every row before comparing arms.
`hold: "walk"` creates those objects on purpose and `hold: "objects:N"` keeps N plain objects instead. A repetition
runs every arm once and every other repetition runs them backwards. `summary` takes one baseline arm: compare a
detached arm with the detached baseline, in a summary of its own. Its differences are means. An interrupted run continues where it stopped.
Do not run anything else on the machine during a series.

### Export beside unmarked drawings

Case `CT01` (#949) measures what a drawing nobody marked costs an export. The export passes by a Group that holds no
record, so what is left is the one reading that finds out. The limit is 1 s added to the median extraction by 1,000,000
Edges, with the same document byte for byte. Everything goes over the bridge, with the panel closed and nothing on the
machine reading the drawing: an arm's `before` file detaches any other extension's observers.

1. Install the build under test and build three seeds from one saved two-Zone base (`seed(path, 2)`), each from its own
   launch of that base: `plain.skp` is the base saved again, `unmarked.skp` has the drawing without the mark and
   `marked.skp` has it marked.

   ```sh
   H="$PWD/_private/host/ct01"
   uv run tools/hostkit/host_bridge.py eval \
     "load \"$PWD/tools/hostkit/make_zone_timing.rb\"; PhComposerMakeZoneTiming.draw(\"$H/unmarked.skp\", 1_000_000, marked: false)"
   ```

2. Write `plan.json` with the `blank` Model, `"repetitions": 3` and the arms `plain`, `unmarked` and `marked`. Each arm
   names its `seed`, its `before` file and
   `"measure": "calls: 1, settle: true, exports: 5, document: \"<abs>/<arm>.json\""`. Run it:

   ```sh
   uv run tools/hostkit/make_zone_timing.py run "$H/plan.json" "$H/results.jsonl"
   ```

   Compare the median `result.exports[].ms` of the arms. `result.documents` must hold one digest, the same one in every
   row. Read `result.opened.drawing_members` (1,000,000, or 0 for `plain`) and `result.opened.marked` first, so that no
   arm measures another arm's Model. These rows do not say whether the drawing was passed by, and `session_settled` does
   not wait for the container watch that decides it. An `unmarked` row counts only if step 3 confirms it.
3. Open `unmarked.skp` once more in a fresh process, wait for the session to settle, then time the reading alone and the
   preflight. `passed_by` must be `[true]`: until the container watch has looked at the Model, nothing is passed by and
   the times mean nothing. `first_reading` is also the longest stretch the export cannot pause in. A started export can
   make it twice, as it starts and again for the preflight it checks.
   Once `passed_by` is `[true]`, time five extractions in the same process with the last call below. Hold their median
   against the limit. It should agree with step 2's.

   ```sh
   uv run tools/hostkit/host_bridge.py wait-for session_settled --param session=<uuid>
   uv run tools/hostkit/host_bridge.py eval \
     "load \"$PWD/tools/hostkit/underlay_fixture.rb\"; PhComposerUnderlayFixture.test_cost(5)"
   uv run tools/hostkit/host_bridge.py eval "c = PhComposer::API.connect(session_id: \"<uuid>\"); 5.times.map { \
     t = Process.clock_gettime(Process::CLOCK_MONOTONIC); s = PhComposer::API.export_preflight(context: c)[\"status\"]; \
     [s, ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t) * 1000).round(1)] }"
   uv run tools/hostkit/host_bridge.py eval "load \"$PWD/tools/hostkit/make_zone_timing.rb\"; \
     5.times.map { PhComposerMakeZoneTiming.extraction(Sketchup.active_model, true).fetch(:row) }"
   ```

4. As the control, run step 2's `unmarked` arm on a build from before the change. It took 24.6 s with 981,640 real Edges.

## Capture a manual gesture

Start with the panel closed so the probe can register its separate callback before the
dialog is created. From the repo root:

```sh
uv run tools/hostkit/host_bridge.py eval "require \"$PWD/tools/hostkit/interaction_probe.rb\"; PhComposerInteractionProbe.install; true"
```

Open the panel if the case calls for it and let it settle. Start the capture, do one
gesture, then stop in a separate bridge call. A warm run should start on stable state.
A cold panel-open run starts before opening the new dialog.

```sh
uv run tools/hostkit/host_bridge.py eval 'PhComposerInteractionProbe.start'
uv run tools/hostkit/host_bridge.py eval 'PhComposerInteractionProbe.stop' > _private/host/gesture.json
```

The capture holds up to 12,000 events in memory and counts any additional events as
dropped. `stop` cancels the timer and detaches the active capture. An already queued
Chromium report belongs to its original capture and is ignored after stop. Restart
SketchUp to remove the development wrappers from the process. If `start` reports
`web_needs_reopen`, reopen the dialog before the next trial to enable page reports.
When moving to another fixture, close the profiled panel and wait for
`PhComposer::Panel.open?` to read false before restarting SketchUp.

## Run a repeatable matrix on macOS

Compile the native input helper. It requires permission to post input and verifies that
the foreground application is the expected SketchUp process. Pointer commands use
global display points and post paired native mouse-down and mouse-up events, with click
counts for double-clicks. Use the local Mac while the pointer run is idle.

```sh
swiftc tools/hostkit/native_pointer.swift -o _private/host/native-pointer
uv run tools/hostkit/interaction_benchmark.py run _private/host/scenarios.json \
  _private/host/native-pointer _private/host/trials.json --rbz dist/ph_composer.rbz
uv run tools/hostkit/interaction_benchmark.py summary _private/host/trials.json
```

The local specification contains an absolute `model` path, a list of `blocks`, and a list of
`scenarios`. For an acceptance run record the expected `fixture_sha256`, the `controller`
and its geometry and camera setup. Pass the exact proving package as `--rbz`. The runner
checks the open Model's path and clean state, compares the installed extension byte
for byte with the archive and checks the build and source commit loaded in the host.
The record includes SHA-256 for the controller sources and compiled pointer helper.
The runner compares those probe sources with fingerprints held by the running Ruby
probe and acknowledged by its open Chromium page. Restart SketchUp after updating
the probe sources. Reopen the dialog if it has not acknowledged the loaded script.
Use `--plugins` only to override the standard Plugins folder for the selected host
version. A run without an RBZ is exploratory.

- A block has a `name`, `visibility` (`visible`, `hidden` or `closed`), `repetitions`,
  Ruby `prepare` and `check` expressions, and an `expected` JSON value. Use an optional
  `applescript` to set native window minimization and `wait_s` for settling.
  A package-verified open or minimized block requires `check_applescript` to check
  the native window condition before and after each trial, outside capture. Raise an
  AppleScript error if the condition differs. The runner also checks dialog presence
  and rejects a trial if reported Chromium visibility contradicts the native condition.
  Run three repetitions for a pilot. For the formal sample set `repetitions` to the
  target valid trials per scenario per block and an optional `max_attempts` to bound
  retries if trials are rejected. The summary keeps both denominators.
- A scenario has its own `name`, `prepare`, `check` and `expected`, plus one action.
  Use `"native": ["double", "620", "565"]` for a viewport gesture, `applescript` for a
  native menu action, or `ruby` for a bridge diagnostic. The pointer helper also
  accepts `click X Y`, `move X Y`, and `sequence INTERVAL_MS X1 Y1 X2 Y2 ...`. A
  sequence posts a move 40 ms before each independent click and reports every move,
  down and up on the host monotonic clock. For E1 use 250 ms and check the observed
  down-to-down spacing in the raw trace. Prepare the tool and restore exact starting
  geometry outside capture.
- For visible feedback, set `panel_expected` to `[path, expected]` pairs from the
  page's applied state, e.g. `[[["edit_path"], ["Synthetic Zone"]]]`. Use exact
  references from the selected-Face section at
  `["sections", "ph_composer.zones.faces.selected", "value", "faces"]` for one Face.
  A Face with bounding Edges selected produces `selection.invalid` in this section.
  In that case use the section's `status` and `code`, the edit path, and confirm the
  exact Face and Edge paths in the native `check`. Set the expected value of
  `["sections", "ph_composer.zones.faces.selection_change", "value", "generation"]`
  to distinguish the final Face-and-Edges state from a refused selection with no
  selected Faces. Read the starting value and pilot its expected advance with
  `panel_expected_ruby`, which supplies additional pairs from a pre-capture Ruby
  read. The runner checks the active session automatically. A visible block run
  with `--rbz` needs assertions for each scenario. Use `"panel_feedback": "skip"`
  only for an exploratory scenario that deliberately omits browser feedback.
  Set `panel_initially_closed` to true for a scenario that opens a new visible dialog.
- For a local render, use `"panel_feedback": "repaint"` with an assertion for the
  requested tab or local state. A scroll that does not render a section may have
  native readback, with no repaint timing. For a panel command, set
  `panel_command_outcome` to the expected outcome, such as `"completed"`, to record
  the browser's result receipt separately from the frame that shows the current state.
- For multi-input host timing, use `input_callbacks` with one entry per click.
  Each entry is a list of alternatives that match trace fields such as
  `[{"name":"host.commit"},{"name":"host.tool_state","state":2}]`. Use `null` if
  the click has no observed callback to time. Calibrate by event order in the
  pilot. If an earlier click has no attributable callback, a later callback that
  also fits the earlier click is ambiguous. Repeated Line commits have no per-input
  identifier. Missing, unobserved or ambiguous callbacks make the input-delay
  gate unavailable while leaving valid native geometry and timer measurements in
  the run. A later pointer move ends the previous click's attribution window. In a
  sequence that posts a move before its down, only transaction callbacks qualify.
  A queued movement can deliver a tool-state callback after its own down.
  Set `window_until_feedback` to true for E1 to report the largest timer gap through
  the visible acknowledgement and end click attribution there. Use `native_edit_comparison`
  for the E1 timer gate. It pairs valid visible and closed trials in order within
  the same scenario and compares each pair over the same first-input-to-ack duration.
  Use one closed control block per run. Multiple closed blocks leave the comparison
  unavailable, as does a visible frame missing its match. The general
  `largest_timer_gap_ms` describes the full fixed cutoff.

Set `prepare_wait_s` and `observe_s` to the same values for matched comparisons.
`observe_s` is the cutoff from the decisive post. The runner observes for optional
`late_s` seconds beyond that cutoff (default 0.25 s) to identify late acknowledgements.
Confirm the prepare wait leaves no work from setup in the trial window. The Ruby and
AppleScript fields are executable local driver instructions. Use a specification you
wrote or reviewed.

The runner checks the active fixture before setup and confirms the resulting selection,
edit path, visibility or other specified state in a later call. It writes traces to
`_private/host/` after every trial. Reject trials with a failed state assertion, invalid
timestamps or dropped events. Keep failed and interrupted attempts in the run record.
The formal summary requires a completed run that verified its fixture and controller
through the end of capture. Use `summary <trace> --exploratory` for diagnostic statistics
from an unfinished or failed run.
Host timing also needs a continuous chain of timer intervals from the first input
through the measured cutoff. The runner gives the host an opportunity to record
the interval crossing the cutoff before stopping capture.
A valid native trial with a visible feedback timeout still contributes to the feedback
p95 at the cutoff or 151 ms, whichever is greater. Neither hidden nor closed trials
expect a frame. Report sample counts alongside nearest-rank p95, which is the maximum
for fewer than 20 accepted trials. Keep manual captures, assertion values, coordinates,
fixtures and any project identifiers private.

## Read the timings

| Signal | What it measures |
| --- | --- |
| `host.selection`, `host.edit_path`, `host.commit`, `host.tags`, `host.tool_state` | Time inside Composer's native callbacks, including their synchronous subscribers |
| `host.timer_gap` | Gap between nominal 25 ms main-thread callbacks. A proxy for SketchUp's ability to service work, with a floor set by its timer interval. The runner includes whole measured intervals that overlap the window |
| `session.refresh`, `panel.snapshot`, `snapshot.build`, `snapshot.section`, `query.handler` | Nested Ruby spans. Section events carry outcome status. Handler runs share a capture-local parameter ID per query and equal params. A section's span includes the handlers it calls |
| `snapshot.slice`, `panel.snapshot.turn` | Active time spent reading during a grouped turn and the total active time of that turn, including publication work. Per-trial work includes only the part of a turn inside the observation window |
| `snapshot.discarded`, `snapshot.incomplete` | Work from a group canceled before delivery or still pending when capture stopped. A grouped snapshot counts as a publication when its script is sent within the observation window |
| `panel.encode`, `panel.script` | Ruby serialization and time inside `HtmlDialog#execute_script`. The latter records original bytes and links the build, message and request IDs where present |
| `web.receive`, `web.phase`, `web.section` | Synchronous receive, reducer, render and section time. Message IDs distinguish full replacements from deltas. The receive clock starts after script parsing, and the render span includes the section calls it contains |
| `web.repaint`, `web.repaint_frame` | Synchronous local render and its second animation frame, linked by repaint ID |
| `panel.command`, `web.command_result` | Time inside the Ruby command handler and the page's result receipt. Result receipts and frames that show current state are reported separately |
| `web.frame` | Second animation frame callback for that message. A newer authoritative update supersedes it. Minimized or occluded pages may never report it |
| Native action timestamps | OS input posting times in the same clock domain as Ruby. For AppleScript the mark is before the AppleScript process starts, so menu latency includes automation overhead |

For a completed grouped build, `snapshot.build` records active read time and `wall_ms`
records elapsed time from the first slice to delivery. Section and query spans marked
`elapsed` can include time between turns. The summary reports those spans under names
ending in `.elapsed` so they can be read alongside the separate active-work spans.

The benchmark sums the `inventory` flag on query handlers for its whole-Model read count.
The Window Unit, Duct, Pipe and Thermal Bridge selection handlers can return unbounded API
replies and are classified as contextual reads. Their query names remain in the trace. Original
baseline receipts retain their original flags. For a historical inventory-count comparison,
classify these handlers from their recorded names. This change only affects the flag. The
timing windows, capture schema and collection of timing events stay the same.

The summary unions observed active Ruby spans, so a nested section read or
`execute_script` call contributes once. The canceled-build count uses the discard
time. Timer time lost uses the portion of each gap after the requested interval
plus 2 ms, clipped to the window from first input through the first acknowledged
frame or the observation cutoff. The percentage uses that same window as its
denominator. The last-input metric uses the decisive input mark. The existing
largest-gap and timeout samples remain available.

The development probe prepares an instrumented copy of the installed panel in a
temporary directory. The installed files stay eligible for the package comparison.
Page timings cover synchronous work in the copied panel. The second animation frame
crosses a rendering opportunity and combines scheduling with rendering and layout.

The feedback measurement uses the host receipt of the first visible frame for an applied
message that still shows the expected state. It measures from the single or final
mouse-up. For correlation, the matching message needs a recorded build that started
at or after that click's mouse-down, since SketchUp can react before the up is posted.
Native menu timings use the dispatch mark. The receipt includes callback queuing.
Viewport paint and GPU presentation require native evidence.
