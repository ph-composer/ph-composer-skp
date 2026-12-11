# Building versions: status

DATE: 2026-12-11
STATUS: Requested
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

## Current state

PRD and mockup drafted 2026-12-11 after an interview that settled the name and five more scope decisions
(BV-01 to BV-12 in [DECISIONS.md](DECISIONS.md)). Ed's review began the same day (BV-13 to BV-25); the open rows left are BV-Q2 to BV-Q6. The four host spikes in [SPIKES.md](SPIKES.md) ran on 2026-12-11 with no crash ([results](evidence/host-spikes.md)): records on the Group work, and Undo recovers an exploded version in full. Nothing is
implemented, and nothing has been measured or run in SketchUp.

| Stage | Scope | State |
| --- | --- | --- |
| BV-S0 | Baseline measurements on today's build | Requested |
| BV-S1 | Host checks and a throwaway prototype | Requested |
| BV-S2 | Version records, the active version and filtered reads | Requested |
| BV-S3 | Use versions, Duplicate and Delete | Requested |
| BV-S4 | Version bar, switcher and Manage versions | Requested |
| BV-S5 | Shared-record warning, copy for this version, Replace Assembly | Requested |
| BV-S6 | Extension and agent reads, export of a named version | Requested |
| BV-S7 | Comparison of two versions | Deferred |

## Owed after the review

The review on 2026-12-11 settled BV-13 to BV-25. No stage is authorized until this table is
empty.

| Document | What must be redone |
| --- | --- |
| [PRD.md](PRD.md) | Drop Use versions and "a file with no versions"; move equipment, Dwellings, Levels and Attached zones to the per-version column; records on the Building Group (BV-18); ids unique within a version (BV-19), which changes the Duplicate command, the "reads that see every version" table and what an extension reads |
| [PLAN.md](PLAN.md) | Records on the Building Group (BV-18) and a home per record kind; identity and reference lookup scoped to a version (BV-19); Duplicate with no id repair but a make-unique pass at every level and a rewrite of stored paths; BV-S2 and BV-S3 for a file that always has a Building Group; how today's files gain one |
| [The mockup](mockups/README.md) | Redrawn 2026-12-11: first Zone, at the root, equipment in a version, exploded. Owed: Ed's click-through; Building Segment settings in a version; journey 7 against SP-2 |
| [MEASUREMENT.md](MEASUREMENT.md) | The baseline file with its building inside a Group; Duplicate timed as make-unique at every level plus the path rewrite, in place of the id repair it assumed |
| [DECISIONS.md](DECISIONS.md) | BV-Q2 to BV-Q6, and the proposals BV-P1, BV-P6 and BV-P8, still wait for Ed |
| [SPIKES.md](SPIKES.md) | Four native gestures in one sitting with a held pointer, and the Scene-change check BV-24 needs; fold the proposed rows into `context/SKETCHUP_HOST_BEHAVIOR.md`: one refines the re-placing row (write the name after the erase; the shipping Spaces step already does), and the re-lock reading disagrees with its row but was confounded by a save and needs a clean rerun first; the spike script is on a branch for review |

## Next step

Ed clicks through the mockup. PRD and PLAN are then rewritten from the decisions and the mockup. BV-S0
and BV-S1 run in SketchUp, so each needs its own yes.
