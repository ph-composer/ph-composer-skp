# SketchUp 2027 migration: status

DATE: 2026-12-10
STATUS: Requested
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: none (local planning draft)

## Current state

Initial developer release-note review and codebase audit recorded in [RESEARCH.md](RESEARCH.md) on 2026-12-10. Awaiting decision on the target compatibility floor (`Q-SU27-1`) before authoring `PLAN.md`, opening a GitHub issue, and updating `context/` / CI.

## Open questions

| # | Question | Options |
| --- | --- | --- |
| `Q-SU27-1` | Which SketchUp compatibility floor should PH-Composer target going forward? | **Option A:** SU 2027-only floor (Ruby `3.4.9`, CEF 149, Qt/MDI, Apple Silicon / Win 11); **Option B:** Proving host and `hostkit` on SU 2027 only while keeping SU 2026 compatibility in `src/` (drop SU 2023–2025); **Option C:** Keep full SU 2023–2027 span |
| `Q-SU27-2` | How should the Windows SU 2027 acceptance pass be driven? | Manual guided host pass on Windows 11 + SU 2027 vs. adding a minimal cross-platform/Windows transport to `tools/hostkit/` |

## Next step

Ed settles `Q-SU27-1` (and sequencing between macOS 2027 smoke probe, offline Ruby `3.4.9` CI prep, and Windows 2027 prep), after which we draft `PLAN.md` and open the tracking GitHub issue.
