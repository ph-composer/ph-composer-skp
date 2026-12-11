# Building versions: status

DATE: 2026-12-11
STATUS: Requested
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

## Current state

PRD and mockup drafted 2026-12-11 after an interview that settled the name and five more scope decisions
(BV-01 to BV-12 in [DECISIONS.md](DECISIONS.md)). Ed's review began the same day (BV-13 to BV-19) and is still open. [SPIKES.md](SPIKES.md) briefs four host spikes. BV-18 is final when SP-1 and SP-2 pass; none has run. Nothing is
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

The review on 2026-12-11 has settled BV-13 to BV-19 so far. No stage is authorized until this table is
empty.

| Document | What must be redone |
| --- | --- |
| [PRD.md](PRD.md) | Drop Use versions and "a file with no versions"; move equipment, Dwellings, Levels and Attached zones to the per-version column; records on the Building Group (BV-18); ids unique within a version (BV-19), which changes the Duplicate command, the "reads that see every version" table and what an extension reads |
| [PLAN.md](PLAN.md) | Records on the Building Group (BV-18) and a home per record kind; identity and reference lookup scoped to a version (BV-19), with Duplicate as a plain copy; BV-S2 and BV-S3 for a file that always has a Building Group; how today's files gain one |
| [The mockup](mockups/README.md) | Redrawn 2026-12-11: first Zone, at the root, equipment in a version, exploded. Owed: Ed's click-through; Building Segment settings in a version; whether a one-version file shows the bar; journey 7 against SP-2 |
| [MEASUREMENT.md](MEASUREMENT.md) | The baseline file with its building inside a Group |
| [DECISIONS.md](DECISIONS.md) | BV-P9 (explode); BV-Q7 against BV-13; whether settings outlive the last Zone |
| [SPIKES.md](SPIKES.md) | Run SP-1 to SP-4 and record the results; BV-18 is final when SP-1 and SP-2 pass |

## Next step

Ed reads [SPIKES.md](SPIKES.md) and says go for the host run, or redirects. The review interview continues with identity scope, then the owed documents are redone. BV-S0
and BV-S1 run in SketchUp, so each needs its own yes.
