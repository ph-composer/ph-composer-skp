# Hostkit open-document guard in SketchUp 2026

On 2026-12-20, [issue #928](https://github.com/ph-composer/ph-composer-skp/issues/928) passed host verification on SketchUp `26.1.188` (macOS, Ruby `3.2.2`) using synthetic copies of `_private/host/blank-template.skp`. This is a host-tooling verification summary with no `cases.json` ledger row. Raw logs and temporary fixtures remain local under gitignored `_private/host/issue-928-2026-12-20/`.

## Environment

- Branch: `fix/issue-928-01` (branched from `main` at `674d0673a`).
- Host: SketchUp `26.1.188`, Ruby `3.2.2`, macOS, with `ph_composer_host_bridge.rb` installed in SketchUp Plugins (`make bridge-install`).
- Extension: `ph_composer` `0.2.0a5` (`loaded: true`, 17 features).

## Observed cases

All cases were driven through `tools/hostkit/host_bridge.py` (`_private/host/issue-928-2026-12-20/verify_928.sh`).

| Case | Starting host state | Command | Observed result |
| --- | --- | --- | --- |
| Unresponsive bridge refusal | SketchUp running (`pid 94349`) without a live bridge | `host_bridge.py quit` | Exited `1`; refused with `SketchUp is running and the host bridge is not answering` and named `--discard-open-documents`; `pid 94349` stayed running. Follow-up `quit --discard-open-documents` exited SketchUp cleanly. |
| Disposable fixture launch (no flag) | SketchUp not running | `host_bridge.py launch _private/host/issue-928-2026-12-20/fixture-a.skp --fresh-from _private/host/blank-template.skp` | Exited `0`; launched `pid 96998`; `ACTIVE_DOCUMENT` returned `fixture-a.skp` (`title: "fixture-a"`); System Events listed `fixture-a.skp - SketchUp 2026`. |
| Disposable fixture relaunch (no flag) | Sole open document `fixture-a.skp` (`pid 96998`) | `host_bridge.py launch _private/host/issue-928-2026-12-20/fixture-b.skp --fresh-from _private/host/blank-template.skp` | Exited `0` with no `--discard-open-documents`; closed `fixture-a.skp` cleanly (`closed 1 documents`) and launched `pid 97033`. |
| Disposable fixture quit (no flag) | Sole open document `fixture-b.skp` (`pid 97033`) | `host_bridge.py quit` | Exited `0`; `SketchUp quit cleanly (closed 1 documents)`; no SketchUp process remained. |
| Non-fixture refusal on `quit` | Sole open document `_private/issue-928-non-fixture.skp` (`pid 97625`, outside `_private/host/`) | `host_bridge.py quit` | Exited `1`; refused naming `'issue-928-non-fixture.skp'` and `--discard-open-documents`; `pid 97625` stayed running. |
| Non-fixture refusal on `launch --fresh-from` | Same non-fixture open (`pid 97625`) | `host_bridge.py launch _private/host/issue-928-2026-12-20/fixture-c.skp --fresh-from _private/host/blank-template.skp` | Exited `1`; refused naming `'issue-928-non-fixture.skp'` and `--discard-open-documents`; `fixture-c.skp` was not created; `pid 97625` stayed running. Follow-up `quit --discard-open-documents` exited cleanly (`closed 1 documents`). |
| Multi-window refusal with disposable active model | Two windows open (`pid 97727`): disposable `fixture-a.skp` active on top of background `issue-928-non-fixture.skp` | `host_bridge.py quit` | Exited `1`; refused naming both windows (`fixture-a.skp - SketchUp 2026, issue-928-non-fixture.skp - SketchUp 2026`), active document `'fixture-a.skp'`, and `--discard-open-documents`; `pid 97727` stayed running. Follow-up `quit --discard-open-documents` exited SketchUp cleanly. |

## Closeout

The temporary non-fixture file `_private/issue-928-non-fixture.skp` was removed and no SketchUp process remained running.
