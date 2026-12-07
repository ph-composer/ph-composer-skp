# Release and versioning: status

DATE: 2026-12-07
STATUS: In progress (RV-D01 to RV-D08 confirmed 2026-12-07; packet authorized by Ed 2026-12-07; RV-01 in progress)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#691](https://github.com/ph-composer/ph-composer-skp/issues/691)

## Current state

- The review is done and the packet is written. Eight decisions are confirmed; see
  [DECISIONS.md](DECISIONS.md).
- One thing is already in effect: the tag rule of `RV-D06` (repository ruleset `28937915`,
  active since 2026-12-07). A refusal for a write-access account was not tested, and the rule
  does not cover publishing (`RV-Q3`).
- No workflow, code, documentation or site change has been made.
- `v0.1.0` remains the only release, flagged pre-release. The permanent download link does not
  resolve until `RV-02` publishes `0.2.0a1`.

## Open questions

| ID | Question | State |
| --- | --- | --- |
| `RV-Q1` | The address "Check for updates" reads | Open; settled in `RV-04` |
| `RV-Q2` | Cut `0.2.0a1` when the workflow is green, or hold it for the feedback work | Open; needs Ed before `RV-02`. Recommended: cut when green |
| `RV-Q3` | Close publishing, not only tagging, to write-access accounts (immutable releases, a rule on every tag) | Open; needs Ed before `RV-02` |

## Stages

| Stage | State | PR / evidence | Notes |
| --- | --- | --- | --- |
| `RV-01` Release workflow, version source, runbook | Scoped | none | Not authorized. Planned for 2026-12-07, before the feedback work |
| `RV-02` Cut `0.2.0a1` | Scoped | none | Not authorized. Host cases `RV01`, `RV02` |
| `RV-03` Site | Scoped | none | Not authorized. Other repository; a push to its `main` deploys |
| `RV-04` Check for updates | Scoped | none | Not authorized. After the conference; waits on the feedback packet's `FB-G1` |
| `RV-05` Upgrade safety | Scoped | none | Not authorized. After the conference; starts with a host measurement |
| `RV-06` Closeout | Scoped | none | |

## Next step

Ed's go for `RV-01`. `RV-Q2` and `RV-Q3` are answered once it merges, before `RV-02`.
