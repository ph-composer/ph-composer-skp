# SketchUp interaction performance

Use the development host bridge to capture timings from the installed extension. The
probe lives in the host kit, outside the RBZ. It works on the SketchUp UI thread and in
the panel's Chromium page. It does not install a persistent preference or send telemetry.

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

## Run a repeatable matrix on macOS

Compile the native input helper. It requires permission to post input and verifies that
the foreground application is the expected SketchUp process. Pointer commands use
global display points and post paired native mouse-down and mouse-up events, with click
counts for double-clicks. Use the local Mac while the pointer run is idle.

```sh
swiftc tools/hostkit/native_pointer.swift -o _private/host/native-pointer
uv run tools/hostkit/interaction_benchmark.py run _private/host/scenarios.json \
  _private/host/native-pointer _private/host/trials.json
uv run tools/hostkit/interaction_benchmark.py summary _private/host/trials.json
```

The local specification contains an absolute `model` path, a list of `blocks`, and a list of
`scenarios`. A block has a `name`, `repetitions`, Ruby `prepare` and `check` expressions,
an `expected` JSON value, and optionally an `applescript` for native window setup and
`wait_s`. A scenario has its own `name`, `prepare`, `check` and `expected`, plus one
action. Use `"native": ["double", "620", "565"]` for a viewport gesture, `applescript`
for a native menu action, or `ruby` for a bridge-driven diagnostic. Set `prepare_wait_s`
and `observe_s` for the workload. Confirm the settle window captures the last callbacks
without a growing queue at the end. The Ruby and AppleScript fields are executable local
driver instructions. Use a specification you wrote or reviewed.

The runner checks the active fixture before setup and confirms the resulting selection,
edit path, visibility or other specified state in a later call. It writes traces to
`_private/host/` after every trial. Reject trials with a failed state assertion, invalid
timestamps or dropped events. Keep failed and interrupted attempts in the run record.
Report sample counts alongside nearest-rank p95, which is the maximum for fewer than
20 accepted trials. Keep manual captures, fixtures and any project identifiers private.

## Read the timings

| Signal | What it measures |
| --- | --- |
| `host.selection`, `host.edit_path`, `host.commit`, `host.tags` | Time inside Composer's native callbacks, including their synchronous subscribers |
| `host.timer_gap` | Gap between nominal 25 ms main-thread callbacks. A proxy for SketchUp's ability to service work, with a floor set by its timer interval |
| `session.refresh`, `panel.snapshot`, `snapshot.build`, `query.*` | Nested spans for the refresh, snapshot, and registered section queries. A section's query time includes work it calls. Compare parent and child spans without summing both |
| `panel.encode`, `panel.script` | Ruby script serialization time and outgoing script bytes |
| `web.receive` | Synchronous execution of the snapshot receive expression in Chromium after script parsing |
| `web.frame` | Time from receive to the second animation frame callback. An estimate of a rendering opportunity. Minimized or occluded pages may never report it |
| Native action timestamps | OS input posting times in the same clock domain as Ruby. For AppleScript the mark is before the AppleScript process starts, so menu latency includes automation overhead |

The summarized host onset and span times provide separate evidence from the Chromium
callback acknowledgement. A page report's host timestamp includes the callback queue on
both sides. Paint and GPU presentation are outside these measurements. Use scoped native
window evidence or a separate graphics profiler when a fix needs a viewport paint claim.
