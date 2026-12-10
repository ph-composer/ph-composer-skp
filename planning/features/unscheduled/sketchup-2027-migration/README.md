# SketchUp 2027 migration (macOS and Windows)

DATE: 2026-12-10
STATUS: Requested
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: none (local planning draft)

Refactor and host-verification packet for moving PH-Composer from the SketchUp 2026 (`26.1.188`) macOS proving host to SketchUp 2027 (`27.0.264`) on both macOS and Windows.

This packet is at the research and decision stage (`Q-SU27-1` open). No implementation or `PLAN.md` is authorized yet.

## Read order

1. [RESEARCH.md](RESEARCH.md): SketchUp 2027 developer release-note findings, codebase audit and compatibility-floor tradeoff analysis (Options A, B and C).
2. [STATUS.md](STATUS.md): current state, open decisions (`Q-SU27-1`, `Q-SU27-2`) and next step.

## Related

- [Windows support verification](../windows-support/README.md): pre-existing Windows gaps (`ComputerSettings`, NTFS atomic rename, Credential Manager Fiddle backend) that converge with the Windows 2027 gate.
- [SketchUp 2023 floor verification](../sketchup-2023-floor/README.md): unrun 2023 floor gate affected by `Q-SU27-1`.
