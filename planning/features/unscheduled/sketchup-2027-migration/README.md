# SketchUp 2027 migration (macOS and Windows)

DATE: 2026-12-10
STATUS: In progress
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: [#735](https://github.com/ph-composer/ph-composer-skp/issues/735)

Refactor and host-verification packet for moving PH-Composer from the SketchUp 2026 (`26.1.188`) macOS proving host to SketchUp 2027 (`27.0.x`) on both macOS and Windows 11.

Ed approved **Option B** provisionally (`D-SU27-1`): drop SketchUp 2023–2025 (`Ruby 2.7.2`, `Chromium 88`), raise the extension compatibility floor to SketchUp 2026 (`Ruby 3.2.2`, `CEF 137`), move the proving host and `tools/hostkit/` to SketchUp 2027 (`Ruby 3.4.9`, `CEF 149`, Qt/MDI) only, and hold a mandatory complexity checkpoint (`D-SU27-2`) after `SU27-02` to revisit Option A (SketchUp 2027-only) if 2026 compatibility crosses threshold.

`SU27-00` and `SU27-01` are authorized (2026-12-29). The state is in [#735](https://github.com/ph-composer/ph-composer-skp/issues/735).

## Read order

1. [PLAN.md](PLAN.md): confirmed decisions (`D-SU27-1`, `D-SU27-2`), complexity ledger, and stages `SU27-00` through `SU27-06`.
2. [RESEARCH.md](RESEARCH.md): SketchUp 2027 developer release-note findings, codebase audit and compatibility-floor tradeoff analysis (Options A, B and C).
3. [First run in 2027](evidence/first-run-2026-12-29.md): what worked and what differs. Then [the rest of the checks](evidence/host-checks-2026-12-29.md): defects, timings and what the code must do.
4. [STATUS.md](STATUS.md): stage ledger and open questions.

## Related

- [Windows support verification](../windows-support/README.md): pre-existing Windows gaps (`ComputerSettings`, NTFS atomic rename, Credential Manager Fiddle backend) that converge with `SU27-04` and `SU27-05`.
- [SketchUp 2023 floor verification](../../../archive/sketchup-2023-floor/README.md): superseded and archived in [#746](https://github.com/ph-composer/ph-composer-skp/issues/746), when the floor moved to SketchUp 2026 (BV-55) ahead of `SU27-01`.
