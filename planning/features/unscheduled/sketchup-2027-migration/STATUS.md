# SketchUp 2027 migration: status

DATE: 2026-12-10
STATUS: Scoped
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: [#735](https://github.com/ph-composer/ph-composer-skp/issues/735)

## Current state

Scoped 2026-12-10. Ed confirmed **Option B** provisionally (`D-SU27-1`: drop SketchUp 2023–2025, keep SketchUp 2026 + 2027 compatibility in `src/ph_composer/`, move proving host and `tools/hostkit/` to SketchUp 2027 only) subject to a mandatory complexity checkpoint (`D-SU27-2`) before `SU27-03` to revisit Option A (SketchUp 2027-only) if thresholds trip. On 2026-12-10, Ed confirmed all stages and thresholds and asked to hold execution until he purchases the SketchUp 2027 upgrade.

Implementation is not authorized.

## Stages

| Stage | Scope | State | Notes |
| --- | --- | --- | --- |
| `SU27-01` | Offline Ruby `3.4.9` support | Scoped | Removes `require "base64"`, adds Ruby `3.4.9` to CI and the suite's range. The floor bump to SU 2026 (Ruby `3.2.2`, Chromium 137) and the `sketchup-2023-floor` archive landed in [#746](https://github.com/ph-composer/ph-composer-skp/issues/746) (BV-55) |
| `SU27-02` | macOS SU 2027 install, host probe and `D-SU27-2` checkpoint | Scoped | Measures Qt, MDI, CEF 149, Ruby `3.4.9`, and 2026-only complexity ledger before `SU27-03` |
| `SU27-03` | Extension adaptations and `tools/hostkit/` migration to SU 2027 | Scoped | Gated on `D-SU27-2` checkpoint; `hostkit` moves to 2027 Qt/MDI only |
| `SU27-04` | Windows code preparation (offline) | Scoped | Adds Windows path/replace for `ComputerSettings`, audits NTFS rename & `CredentialStore`; settles `Q-SU27-2` |
| `SU27-05` | Windows 11 + SU 2027 host acceptance pass | Scoped | Verifies RBZ, `ComputerSettings`, `CredentialStore`, Pyodide/CEF 149, overlays, and MDI on Windows 11 |
| `SU27-06` | Supported-host metadata, `docs-pass` and closeout | Scoped | Updates `support_report.rb`, `ph_composer.rb`, `help/`, `docs/`, and archives completed packets |

## Settled decisions

- **`D-SU27-1` (Ed, 2026-12-10):** Drop SketchUp 2023–2025 (`Ruby 2.7.2`, `Chromium 88`); target SU 2026–2027 in `src/` and SU 2027 only for proving host & `tools/hostkit/` (Option B).
- **`D-SU27-2` (Ed, 2026-12-10):** Log all 2026-only compatibility code/workarounds during `SU27-01` and `SU27-02`, and hold an Option B vs. Option A checkpoint against the [PLAN.md](PLAN.md#decisions) thresholds before starting `SU27-03`.

## Open questions

| # | Question | Options |
| --- | --- | --- |
| `Q-SU27-2` | How should the Windows SU 2027 acceptance pass (`SU27-05`) be driven? | Manual guided host pass on Windows 11 + SU 2027 vs. adding a minimal cross-platform/Windows transport to `tools/hostkit/` (settle in `SU27-04`) |

## Next step

Held pending Ed's SketchUp 2027 upgrade purchase and explicit stage authorization for `SU27-01`.
