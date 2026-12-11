# Building versions: status

DATE: 2026-12-11
STATUS: Requested
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

## Current state

PRD and mockup drafted 2026-12-11 after an interview that settled the name and five more scope decisions
(BV-01 to BV-12 in [DECISIONS.md](DECISIONS.md)). Ed's review the same day settled BV-13 to BV-33. The
four host spikes in [SPIKES.md](SPIKES.md) ran on 2026-12-11 with no crash
([results](evidence/host-spikes.md)): records on the Group work, and Undo recovers an exploded version in
full. PRD, PLAN, MEASUREMENT and RESEARCH were then rewritten from the decisions, and the mockup gained
its eighth journey, Building Segment settings in a version.

Writing them turned up four questions no decision covered (BV-Q11 to BV-Q14). Ed answered them the same
day, each as recommended (BV-34 to BV-37), and PRD and PLAN were reconciled. The mockup grew to ten
journeys: the lost bar keeps a list of the other versions, and Zones outside the building and a native
copy each have a journey. BV-36 raised one more question, BV-Q15, answered as BV-38: Make Zone is refused
while no version is active. No decision row is open.

Ed's click-through began the same day with the tab bar. The mockup was redrawn on the shipping panel's
shell, and he chose the Version row under the tab bar (BV-39) and kept the Schedule sub-tabs where they
are (BV-40). Journeys 1 to 3 are accepted (BV-41, BV-42, BV-44). On journey 3 he asked for a cue in the SketchUp
window at the Model root, decided as a corner-tick overlay (BV-43). On journey 4 he made a Type that a Locked version uses read-only (BV-45) and accepted it (BV-46).
Journeys 5 and 6 are accepted (BV-47, BV-48). On journey 7 the leave confirmation gained a choice for the
loose Zones (BV-49), and he accepted it (BV-50). Journeys 8 to 10 are accepted (BV-51 to BV-53), which completes the click-through.

Nothing is implemented. The only SketchUp runs are the four spikes; nothing has been timed.

| Stage | Scope | State |
| --- | --- | --- |
| BV-S0 | Baseline measurements on today's build, with the building inside a Group | Authorized 2026-12-11; in progress |
| BV-S1 | Host checks, the Duplicate recipe and its timing, a throwaway prototype, the owed native gestures and Scene check, and the host-record rows (BV-54) | Requested |
| BV-S2 | Scope and homes: the versions index, a home per record kind, the walk filter, identity inside a version | Requested |
| BV-S3 | The Building Group: first Zone, adoption, Duplicate, Switch, Delete, Locked, the lost-version watch | Requested |
| BV-S4 | The two-row tab bar with the Version row, switcher, Manage versions and the other screens | Requested |
| BV-S5 | Shared-Type warning, copy for this version, Replace Assembly | Requested |
| BV-S6 | Extension and agent reads, export of a named version | Requested |
| BV-S7 | Comparison of two versions | Deferred |

## Owed after the review

Empty since 2026-12-11. The review settled BV-13 to BV-33; PRD, PLAN, MEASUREMENT and RESEARCH were
brought up to date the same day, and the mockup left the table when Ed finished the click-through
(BV-39 to BV-53). The two host rows that remained were moved into BV-S1 by BV-54, since BV-S0 depends
on neither:

- The four native gestures and the Scene-change check ([SPIKES.md](SPIKES.md#outcome)). BV-37 rests on the
  first, the native copy of the Building Group, read with an array copy and a typed distance. They need
  Ed at the Mac.
- Folding [the spikes' rows](evidence/host-spikes.md#proposed-rows-for-the-host-record) into
  `context/SKETCHUP_HOST_BEHAVIOR.md`, after a clean rerun of the re-lock reading, and the review of the
  spike script ([#739](https://github.com/ph-composer/ph-composer-skp/pull/739)).

An empty table authorizes nothing by itself: each stage still needs Ed's yes.

## Next step

BV-S0, the baseline measurement on today's build. Ed said go on 2026-12-11, and issue
[#740](https://github.com/ph-composer/ph-composer-skp/issues/740) is filed. It needs a small change to the
performance fixture and a run in SketchUp. Ed then sets the limits from its numbers (BV-31).
BV-S1 follows with its own yes and a sitting at the Mac.
