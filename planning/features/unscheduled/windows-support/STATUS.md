# Windows support verification: status

DATE: 2026-09-30
STATUS: In progress
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1007](https://github.com/ph-composer/ph-composer-skp/issues/1007)

## State

The code for Windows is written and tested without SketchUp (stage `SU27-04`, 2026-12-30). The
[audit](evidence/offline-audit-2026-12-30.md) found 14 faults and they are fixed. No Windows host run exists, so
nothing is claimed for SketchUp on Windows.

## Decisions

- **`D-SU27-6` (Ed, 2026-12-29):** the target is Windows 11 with SketchUp 2027. Settings go in the user's roaming
  application data folder.
- **`Q-SU27-2`, recommended 2026-12-30: a person does the Windows pass by hand,** with [HOST_PASS.md](HOST_PASS.md)
  and SketchUp's Ruby Console. No Windows version of the host kit is built for it.
  - *Why:* what is left to prove is what a script cannot do for a person: the Save dialog, real keys and clicks,
    drawing on a real graphics card, antivirus software, a drive that is unplugged. The file, lock and credential
    rules already run on real Windows in CI.
  - *Considered:* carrying the host kit over. Its part inside SketchUp is Ruby on a loopback port and might run as
    it is. Starting, quitting, focus, keys and window capture use macOS tools and would have to be written and tested
    again, on a computer nobody here has.
  - *Decide again* when Windows is supported and each release needs the pass repeated.

## Next step

Find a person with a supported Windows 11 PC and run [HOST_PASS.md](HOST_PASS.md) (`SU27-05`).

## Blockers

A Windows 11 PC that SketchUp 2027 supports.

## Verification

None in SketchUp on Windows. CI's [Windows job](../../../../docs/DEVELOPMENT.md#the-windows-job) runs the file, settings and
credential tests on Windows Server 2025, which has no SketchUp.

## Ledger

| Date | Event |
| --- | --- |
| 2026-09-30 | Packet created from the Phase 1 separate-gate list. |
| 2026-11-17 | The Climate phase deferred all Windows path work here (Ed's answer E3): the per-computer settings file's Windows location is to be chosen, written and tested in this packet. See the PRD, "Carried from later phases". |
| 2026-12-30 | `SU27-04`: the settings folder, the file rules and the credential calls are written and tested without SketchUp, with a Windows job in CI. The [checklist](HOST_PASS.md) for the host pass is written. |
| 2026-12-07 | [#718](https://github.com/ph-composer/ph-composer-skp/issues/718) makes the Credential Manager buffer lifetime explicit and adds offline tests of the native call boundary. Windows host verification remains open. |
