# Release and versioning

DATE: 2026-12-07
STATUS: In progress (decisions RV-D01 to RV-D08 confirmed 2026-12-07; packet authorized by Ed 2026-12-07; RV-01 to RV-03 complete 2026-12-07; RV-04 implemented on branch 2026-12-07, host case RV03 owed; RV-05 after the conference)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#691](https://github.com/ph-composer/ph-composer-skp/issues/691)

How PH-Composer is versioned, built, published, installed and updated, starting with the first
public alpha. Ed presents the project at a conference on 2026-12-08 and will tell people for the
first time that they can download a test build.

## Read order

1. [PRD.md](PRD.md): what was found, and the contract for versions, releases, installs, upgrades
   and update notices.
2. [DECISIONS.md](DECISIONS.md): the confirmed decisions (`RV-D01` to `RV-D08`), the open
   questions and the directions ruled out.
3. [PLAN.md](PLAN.md): the stages (`RV-01` to `RV-06`), what each delivers and when it is done.
4. [STATUS.md](STATUS.md): the ledger and the next step.

## Scope

In:
- The version scheme and its single source.
- A tag-triggered release workflow, the release notes template and the release runbook in
  [the development guide](../../../../docs/DEVELOPMENT.md).
- Who can release, enforced on GitHub.
- One permanent download link, used by Help, the README and the site.
- The alpha policy as users read it: the tested platform and the model-compatibility statement.
- A user-clicked "Check for updates" in Help & Diagnostics.
- The upgrade path: what an install over an older build leaves behind, and a loader guard for it.

Out:
- Extension Warehouse listing and RBZ signing. Both are manual portal steps with a review; they
  are revisited at the first beta (`RV-D04`).
- An automatic update check (`RV-D04`).
- Platform and host-version verification: [Windows](../windows-support/README.md), the
  [SketchUp 2023 floor](../sketchup-2023-floor/README.md) and SketchUp 2027, which has no packet
  yet. A load-time notice on an unsupported host belongs with that work (`RV-D08`).
- Migrations between alphas (`RV-D03`), and the review of pre-alpha compatibility code in
  [#690](https://github.com/ph-composer/ph-composer-skp/issues/690).
- The [in-app feedback](../in-app-feedback/README.md) feature, which is built after `RV-01`.
