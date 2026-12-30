# SketchUp 2027 migration: status

DATE: 2026-12-10
STATUS: In progress
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: [#735](https://github.com/ph-composer/ph-composer-skp/issues/735)

## Current state

Scoped 2026-12-10. Ed confirmed **Option B** provisionally (`D-SU27-1`: drop SketchUp 2023–2025, keep SketchUp 2026 + 2027 compatibility in `src/ph_composer/`, move proving host and `tools/hostkit/` to SketchUp 2027 only) subject to a complexity checkpoint (`D-SU27-2`) before `SU27-03` to revisit Option A (SketchUp 2027-only) if thresholds trip. On 2026-12-10, Ed confirmed all stages and thresholds and asked to hold execution until he purchases the SketchUp 2027 upgrade.

2026-12-29: SketchUp 2027 (`27.0.300`) is installed, so the hold is lifted. `SU27-00` and `SU27-01` are merged. `SU27-02` is measured: PH-Composer [ran in 2027](evidence/first-run-2026-12-29.md) with no code change, and the [rest of the checks](evidence/host-checks-2026-12-29.md) found four defects. The worst ends SketchUp 2027 when exports are repeated. Ed then settled `D-SU27-2`: keep SketchUp 2026, under [five rules](PLAN.md#decisions). The state of each stage, the decision log and the investigations are in the [progress comment on #735](https://github.com/ph-composer/ph-composer-skp/issues/735#issuecomment-8194004057), not here.

2026-12-30: three of the four defects are fixed and merged. The fourth, secrets stored by the other version, waits for a decision ([#1064](https://github.com/ph-composer/ph-composer-skp/issues/1064)). The host kit drives SketchUp 2027, and a [scripted check](../../../../tools/hostkit/.index.md#the-release-check) compares the exports of both versions. [Native acceptance on 27.0.300](../../../native-acceptance/evidence/sketchup-2027-2026-12-30.md): all 16 cases pass, three of them on a rerun after [#1077](https://github.com/ph-composer/ph-composer-skp/issues/1077) and [#1072](https://github.com/ph-composer/ph-composer-skp/issues/1072). SketchUp 2027 is not a supported version until [#1055](https://github.com/ph-composer/ph-composer-skp/issues/1055) says so.

## Stages

| Stage | Scope | State | Notes |
| --- | --- | --- | --- |
| `SU27-00` | Host kit safe with two versions open | See [#1048](https://github.com/ph-composer/ph-composer-skp/issues/1048) | New on 2026-12-29 (`D-SU27-3`) |
| `SU27-01` | Offline Ruby `3.4.9` support | See [#1049](https://github.com/ph-composer/ph-composer-skp/issues/1049) | Removes `require "base64"`, adds Ruby `3.4.9` to CI and the suite's range. The floor bump to SU 2026 (Ruby `3.2.2`, Chromium 137) and the `sketchup-2023-floor` archive landed in [#746](https://github.com/ph-composer/ph-composer-skp/issues/746) (BV-55) |
| `SU27-02` | macOS SU 2027 install, host probe and `D-SU27-2` checkpoint | See [#1050](https://github.com/ph-composer/ph-composer-skp/issues/1050) | Measures Qt, MDI, CEF 149, Ruby `3.4.9`, and 2026-only complexity ledger before `SU27-03` |
| `SU27-03` | Extension adaptations and `tools/hostkit/` migration to SU 2027 | See [#1051](https://github.com/ph-composer/ph-composer-skp/issues/1051) | `D-SU27-2` is settled. Includes the panel fix, [#1054](https://github.com/ph-composer/ph-composer-skp/issues/1054). Complete 2026-12-30 |
| `SU27-04` | Windows code preparation (offline) | See [#1007](https://github.com/ph-composer/ph-composer-skp/issues/1007) | Settings folder, file rules, credential calls and a Windows CI job without SketchUp ([audit](../windows-support/evidence/offline-audit-2026-12-30.md)). Nothing is claimed for SketchUp on Windows |
| `SU27-05` | Windows 11 + SU 2027 host acceptance pass | Blocked: needs a supported PC | [Checklist](../windows-support/HOST_PASS.md). Verifies RBZ, `ComputerSettings`, `CredentialStore`, Pyodide/CEF 149, overlays, and MDI on Windows 11 |
| `SU27-06` | Release story, supported-host metadata, `docs-pass` and closeout | See [#1055](https://github.com/ph-composer/ph-composer-skp/issues/1055) | The code is in [#1080](https://github.com/ph-composer/ph-composer-skp/pull/1080). The release adds 2027 to the list and archives completed packets |

## Settled decisions

- **`D-SU27-1` (Ed, 2026-12-10):** Drop SketchUp 2023–2025 (`Ruby 2.7.2`, `Chromium 88`); target SU 2026–2027 in `src/` and SU 2027 only for proving host & `tools/hostkit/` (Option B).
- **`D-SU27-2` (Ed, 2026-12-10):** Log all 2026-only compatibility code/workarounds during `SU27-01` and `SU27-02`, and hold an Option B vs. Option A checkpoint against the [PLAN.md](PLAN.md#decisions) thresholds before starting `SU27-03`. **Outcome (Ed, 2026-12-29): keep SketchUp 2026**, under the [five rules](PLAN.md#decisions).
- **`D-SU27-3` (Ed, 2026-12-29):** Make the host kit safe with two versions open first, as `SU27-00`.

## Open questions

| # | Question | Options |
| --- | --- | --- |
| `Q-SU27-2` | How should the Windows SU 2027 acceptance pass (`SU27-05`) be driven? | Manual guided host pass on Windows 11 + SU 2027 vs. adding a minimal cross-platform/Windows transport to `tools/hostkit/`. **Recommended 2026-12-30: by hand** ([reasons](../windows-support/STATUS.md#decisions)) |

## Next step

0.2.0a6 supports SketchUp 2026 and 2027 on macOS ([release record](../../../native-acceptance/evidence/release-0.2.0a6-2026-12-30.md)). Left: `SU27-05` on a supported Windows PC, and a decision on [#1064](https://github.com/ph-composer/ph-composer-skp/issues/1064). The [progress comment on #735](https://github.com/ph-composer/ph-composer-skp/issues/735#issuecomment-8194004057) has the state.
