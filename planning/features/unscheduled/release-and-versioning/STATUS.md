# Release and versioning: status

DATE: 2026-12-07
STATUS: In progress (RV-D01 to RV-D08 confirmed 2026-12-07; packet authorized by Ed 2026-12-07; RV-01 in progress)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#691](https://github.com/ph-composer/ph-composer-skp/issues/691)

## Current state

- The review is done and the packet is written. Eight decisions are confirmed; see
  [DECISIONS.md](DECISIONS.md).
- In effect since 2026-12-07: repository ruleset `28937915`, "Tags: admins only", on every tag
  (`RV-D06`, widened under `RV-Q3`), and immutable releases. A refusal for a write-access account
  was not tested.
- Ed authorized the packet on 2026-12-07. `RV-01` is implemented on branch in
  [#692](https://github.com/ph-composer/ph-composer-skp/pull/692): the release workflow, `tools/release.py`,
  the notes template, `VERSION` `0.2.0a1` and the runbook. The workflow has not run; its first run is `RV-02`.
- `v0.1.0` remains the only release, flagged pre-release. The permanent download link does not
  resolve until `RV-02` publishes `0.2.0a1`.

## Open questions

| ID | Question | State |
| --- | --- | --- |
| `RV-Q1` | The address "Check for updates" reads | Open; settled in `RV-04` |
| `RV-Q2` | Cut `0.2.0a1` when the workflow is green, or hold it for the feedback work | Answered 2026-12-07: cut when green |
| `RV-Q3` | Close publishing, not only tagging, to write-access accounts (immutable releases, a rule on every tag) | Answered 2026-12-07: both done (ruleset `28937915` "Tags: admins only" on every tag; immutable releases enabled) |

## Stages

| Stage | State | PR / evidence | Notes |
| --- | --- | --- | --- |
| `RV-01` Release workflow, version source, runbook | Implemented on branch | [#692](https://github.com/ph-composer/ph-composer-skp/pull/692) | Local `make ci` passed (`RBZ verified: 896 files, 9645029 bytes, 28713613 bytes installed`); `actionlint` passes; `tools/release.py` dry run on a clean build wrote the notes and refused `v0.2.0a2` |
| `RV-02` Cut `0.2.0a1` | Scoped | none | Not authorized. Host cases `RV01`, `RV02` |
| `RV-03` Site | Scoped | none | Not authorized. Other repository; a push to its `main` deploys |
| `RV-04` Check for updates | Scoped | none | Not authorized. After the conference; waits on the feedback packet's `FB-G1` |
| `RV-05` Upgrade safety | Scoped | none | Not authorized. After the conference; starts with a host measurement |
| `RV-06` Closeout | Scoped | none | |

## Next step

`RV-01` merges on green CI. Then `RV-02` cuts `0.2.0a1` (`RV-Q2`: cut when green).
