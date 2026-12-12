# Preflight cost: the Spaces and Programs checks take seconds at 200 Zones

DATE: 2026-12-12
STATUS: Requested. Measured, not traced; scoping awaits Ed
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#748](https://github.com/ph-composer/ph-composer-skp/issues/748)

## Defect

With the Windows read fixed (#742), the export preflight and the panel refresh after an edit are the slowest
reads. On SketchUp 26.1.188 with main at `68610d0f` (build `b6cf631786be`), on the synthetic Building Versions
files, one building and no versions:

| File | Preflight | Panel refresh after an edit |
| --- | ---: | ---: |
| medium (30 Zones) | 986 ms | 837 ms |
| large (200 Zones) | 8.0 s | 7.8 s |

The panel refresh takes 0.85 to 1.06 times the preflight on every medium and large file, so a user waits
about 8 s after each edit on a 200-Zone building.

## Evidence

Each preflight contributor timed alone ([split](../../features/unscheduled/building-versions/evidence/bv-s0-main.md#preflight-by-contributor),
medians of three):

| Preflight | medium-v1 | medium-v10 | Growth with 10 versions | large-v1 |
| --- | ---: | ---: | ---: | ---: |
| Spaces | 254 ms | 5,144 ms | 20 times | 2,947 ms |
| Programs | 337 ms | 3,794 ms | 11 times | 2,664 ms |
| Windows | 203 ms | 2,017 ms | 10 times | 1,420 ms |
| All contributors | 986 ms | 12,820 ms | 13 times | 7,972 ms |

- **Spaces** grows faster than the Spaces in the file: ten times the Spaces take twenty times as long, and
  the large file's 6.7 times take twelve times. That points to a cost per Space that grows with the Spaces,
  as the Windows read's did with the Units.
- **Programs** grows about in step with the file and costs 2.7 s at 200 Zones.
- The panel refresh was not split by handler, so which of its 32 handlers carries the time is not measured.

Neither cost has been traced to code.

## Proposed next step

A stage 0 like [#742's](../windows-read-neighbour-cost/README.md#stage-0-on-the-host): one read-only host
run on copies of medium-v1 and large-v1, with a prepended timing wrapper on the Spaces and Programs
preflights and the reads they make, and a canonical-JSON hash of each preflight's findings as the "before"
side of parity. Then a diagnosis and a proposed fix for Ed to scope. Needs Ed's yes.

Proposed target, drafted with the Building Versions limits ([BV-Q17](../../features/unscheduled/building-versions/DECISIONS.md#open)):
a panel refresh after an edit under 2 s at 200 Zones.
