# Acceptance run receipts

Development-only tooling. The bridge and native controls obtain observations; this harness freezes
and checks them. It neither controls SketchUp nor awards acceptance. Keep recipes, baselines,
observations, gate logs and raw evidence in gitignored `_private/host/<run>/`.

## One case in two commands

```sh
uv run tools/hostkit/acceptance_case.py begin A09 --run-dir _private/host/<run> \
  --fixture _private/host/<run>/A09/a09.skp --fixture-id "fresh copy of reference-assigned.skp" \
  --control native --assert narrow-keyboard --assert held-model \
  --window "a09.skp the only document in a fresh process" --target "Zones west and east, every Face classified" \
  --probe "tools-only DOM callback for layout reads; held clauses under the HeldClassifyProbe tracer"
# drive the case; write <run>/A09/steps.md and <run>/A09/observations.json as you go
uv run tools/hostkit/acceptance_case.py finish A09 --run-dir _private/host/<run> \
  --evidence planning/native-acceptance/evidence/<run>.md
```

`begin` checks first and writes last, so a refusal leaves nothing that blocks the retry. It refuses a
deferred case, a control the case does not accept, an earlier run in the folder (move it aside first, to
`A09-run1`), an open document other than the fixture or one already modified, and an installed extension
that differs from `dist/ph_composer.rbz`. It then writes `writer-check.txt`, `recipe.json`, `meta.json`,
`baseline.json` and `snapshot.json` in the case folder and starts `steps.md`. It warns when HEAD is not on
`origin/main` or the case's dependencies have uncommitted changes, because the ledger row records HEAD.

`finish` reads `observations.json`: one row per assertion with `id`, `status`, `observation` and
`evidence`, a file path absolute or relative to the directory you run from (run from the repository root).
`--evidence` is the committed evidence document, relative to the repository root. `finish` validates the
result as `acceptance_ledger.py record` does before writing anything, then writes `observed.json` and
`result.json` and appends the ledger row, so a refused `finish` can be corrected and rerun. Below are the
underlying commands, for a run the tool does not fit.

## Preflight and immutable baseline

Before asking for a human gesture, activate the actual document window, verify the active tool,
edit path and unobstructed target, and test the probe with a harmless synthetic action. Read back
its actual callback trace, undo the action through native Undo, and confirm baseline restoration.
Write and read a small evidence file before arming the probe. Do not use guessed API getters in
writers. Loading a helper must not automatically capture or replace a baseline.

Create a recipe from those observations. `ready` must be a JSON boolean, not a string. For cases
without callback instrumentation, record why `probe_callbacks_verified` is ready without a probe.
Unmatched source patterns are refused at capture. Every assertion declares conservative source patterns and relevant environment keys. Start with
its catalog case dependencies; narrow them only with a reviewed dependency rationale. Include
recipe/helper files among source dependencies when tracked; fingerprint private helper bytes in
an observation and reconsider reuse whenever they change.

```json
{
  "host": {
    "sketchup": "26.1.188", "ruby": "3.2.2", "os": "macOS",
    "controller": "observed controller/version", "session_id": "actual session",
    "fixture_sha256": "actual 64-character lowercase SHA256",
    "rbz_sha256": "actual 64-character lowercase SHA256", "composition": "normal"
  },
  "active_tool": "Classify", "edit_path": [],
  "preflight": {
    "window_active": {"ready": true, "observation": "Actual document activated and captured"},
    "tool_ready": {"ready": true, "observation": "Tool state read back through bridge"},
    "target_ready": {"ready": true, "observation": "Target Face visible and unobstructed"},
    "probe_callbacks_verified": {"ready": true, "observation": "Native down/up traced, native Undo restored records"},
    "writer_verified": {"ready": true, "observation": "Evidence file written and read back"}
  },
  "assertions": [{
    "id": "A09/release-after-context-change",
    "paths": ["src/ph_composer/session/*", "src/ph_composer/features/zones/*"],
    "environment_keys": ["sketchup", "ruby", "os", "controller", "fixture_sha256", "rbz_sha256", "composition"]
  }]
}
```

The displayed hashes are placeholders, deliberately rejected by the tool. Obtain real hashes from
the fixture and installed-package comparison; never substitute a source commit for build identity.

```sh
uv run tools/hostkit/acceptance_run.py capture --recipe _private/host/run/recipe.json --output _private/host/run/baseline.json
uv run tools/hostkit/acceptance_run.py screen --baseline _private/host/run/baseline.json --host _private/host/run/current-host.json
```

Capture creates a UUID and refuses to overwrite an existing file. `current-host.json` contains the
host object itself. Missing or changed environment fields invalidate dependent assertions. A new
session invalidates only assertions explicitly dependent on session identity. Unchanged dependencies
still require evidence review, preconditions and the owning packet's final gates.

## Installed build check

Compare the installed build metadata with the checkout's Git `HEAD` before investigating a report
that a fix is still broken.

```sh
uv run tools/hostkit/acceptance_run.py installed-build --plugins '/actual/SketchUp/Plugins'
```

The command reads `ph_composer/build.json` in the specified Plugins directory and reports
`installed_build`, `installed_commit`, `head`, `commit_matches_head` and `dirty`. It accepts an
abbreviated commit that matches the start of `HEAD`. A mismatch, a dirty recorded
build, missing or invalid metadata, or an unreadable `HEAD` exits nonzero. The `dirty` field refers
to the installed build's source metadata. This read needs only Git and the metadata file. Use the
package comparison and fresh-process readback below for installed bytes and loaded identity.

## Observation and closeout receipts

After action and readback in separate calls, create an input with `assertions`, each containing
`id`, `status` (`pass`, `fail`, `unknown`, `blocked`), concrete `observation`, and an existing
`evidence` file path. Include every baseline assertion, retaining unobserved assertions as unknown.
`observe` hashes evidence and writes a separate immutable, timestamped receipt. It does not append
to the public ledger or validate a native claim. Review synthetic publication-safe summaries and
record them through `acceptance_ledger.py` as before; historical JSONL stays unchanged.

```sh
uv run tools/hostkit/acceptance_run.py observe --baseline _private/host/run/baseline.json --input _private/host/run/observations.json --output _private/host/run/observed.json
uv run tools/hostkit/acceptance_run.py package --rbz dist/ph_composer.rbz --plugins '/actual/SketchUp/Plugins'
uv run tools/hostkit/acceptance_run.py links planning/native-acceptance/README.md tools/hostkit/ACCEPTANCE_RUN.md
uv run tools/hostkit/acceptance_ledger.py validate
```

Pass the actual RBZ you installed. Package comparison reads every archived file and checks
for extra extension files; it does not install, launch, or prove which bytes a live process loaded.
The links command checks explicit local Markdown targets, including archive symlinks. It does not
validate anchors or reference-style links. Supply affected Markdown files, including routers.

### End-of-sitting package

Before installing a test build, identify and retain the original RBZ. Record its path, SHA-256,
build and source commit, and use `package` to match it against the starting installation.
Keep it outside `dist/ph_composer.rbz`, which a new build overwrites.
If that RBZ is unavailable, retain an exact copy of the installed loader and extension folder.
Record the copy's path, build and source commit, and compare its files with the starting installation.

Use the sitting's SketchUp version for installation, the Plugins directory, and every bridge
command. The example below uses `closeout_sketchup_version=2026`.

- **Work merged.** Install the package built from the merged `main` commit. On a checkout of that
  commit with clean shipped sources, `make install SKETCHUP_VERSION="$closeout_sketchup_version"`
  builds and installs `dist/ph_composer.rbz`.
- **Work unmerged.** Reinstall the identified original RBZ or restore the verified copy. If
  restoration passes to another session, name the exact artifact and build in the handoff and state
  why the original is needed.

Run `package` against the selected RBZ and the actual Plugins directory, or compare all restored
files against the verified copy, and save the result. Check the open documents and record the
existing PID before restarting. The bridge's launch command quits the running SketchUp process.
Use it with the intended SketchUp release and a disposable fixture, then read the loaded identity.

```sh
uv run tools/hostkit/host_bridge.py --sketchup-version "$closeout_sketchup_version" launch _private/host/run/fixture.skp
uv run tools/hostkit/host_bridge.py --sketchup-version "$closeout_sketchup_version" eval \
  'PhComposerHost.state.merge("pid" => Process.pid, "build" => PhComposer::BuildIdentity.recorded)'
```

Confirm the SketchUp version and that the readback PID matches launch and differs from the prior
PID. Confirm `extension.loaded` and compare the build and commit with the selected artifact's
`ph_composer/build.json`. Keep the package comparison and process readback as separate
entries in the execution receipt beside restoration status. An unavailable or mismatched check
leaves closeout unverified.

## Current execution receipt

Keep one short current-state section in the owning packet's STATUS or handoff. Replace that section
at each material checkpoint; retain history in linked evidence and Git. This is not a new gate or
an obligation to stop or create a chat.

- Scope and next action: completed slice, exact next command/case, remaining decisions.
- Source/build: relevant source fingerprint, selected package path, RBZ SHA-256 when applicable,
  build and commit, and the installed-files comparison receipt.
- Verification: command, time, exit status, source/dependency scope and log/evidence link for each
  gate; covered review scope and unresolved findings. Explain invalidation before repeating a gate.
- Native state: case/assertion IDs, session, fixture/hash, tool/edit path, preflight and observation
  receipts, unresolved human actions, restoration status, and the fresh process PID, SketchUp
  version, loaded build and commit, and readback receipt.
- Handoff: for each human action, starting state, exact action, release/stop condition, expected
  visual cue and tool-collected readback. A dotted Group boundary is an edit-context cue, not a dialog.

List each required fault in the case catalog, e.g. `"faults": ["silent_runtime"]`. Save the JSON response
from `host_bridge.py fault restore <fault> --json` privately. After a fresh normal run, pass
`--fault-restore <private-response.json> --normal-run <public-evidence.md>` to `finish`.
Repeat `--fault-restore` for each catalog fault. The recorder checks the receipt type, fault,
session, armed state and `restore.restored`. Supply a separate repository-relative file for
the normal observation. Only the fault names, boolean and evidence reference are public.
Review the actual run order and outcome. Existing results keep their original format.

Required native and final gates remain mandatory. Private fault probes require independently
observed normal-build restoration. Missing or invalid preconditions yield unknown, never an inferred pass.
