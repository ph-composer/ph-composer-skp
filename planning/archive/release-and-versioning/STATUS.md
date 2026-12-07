# Release and versioning: status

DATE: 2026-12-07
STATUS: Complete 2026-12-07 and archived (RV-01 to RV-06; 0.2.0a1 published)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#691](https://github.com/ph-composer/ph-composer-skp/issues/691)

## Current state

- The review is done and the packet is written. Eight decisions are confirmed; see
  [DECISIONS.md](DECISIONS.md).
- In effect since 2026-12-07: repository ruleset `28937915`, "Tags: admins only", on every tag
  (`RV-D06`, widened under `RV-Q3`), and immutable releases. Without a bypass, tag creation, tag deletion and
  a release on a new tag are refused ([evidence](evidence/ruleset-refusal.md)).
- Ed authorized the packet on 2026-12-07. `RV-01` merged in
  [#692](https://github.com/ph-composer/ph-composer-skp/pull/692); its first release run found a
  dirty-tree refusal, fixed in [#693](https://github.com/ph-composer/ph-composer-skp/pull/693).
- [`0.2.0a1`](https://github.com/ph-composer/ph-composer-skp/releases/tag/v0.2.0a1) is published,
  unflagged and immutable, and the permanent download link serves it. The site's download button
  uses that link ([site #1](https://github.com/ph-composer/ph-composer.github.io/pull/1)).
- `RV-04` merged in [#694](https://github.com/ph-composer/ph-composer-skp/pull/694): Check for updates in Help &
  Diagnostics reads `https://ph-composer.com/latest.json` (`RV-Q1`, answered 2026-12-07). It rests on
  its own GET probe of `Sketchup::Http::Request` ([evidence](evidence/rv-04-http-probe.md)), not on the
  feedback packet's `FB-G1`. Host case `RV03` passed ([evidence](evidence/rv-04-rv03-host-check.md)), with
  the native pointer click on merged `main`.
- `RV-05` merged in [#695](https://github.com/ph-composer/ph-composer-skp/pull/695): the host measurement found that installing over an older build
  leaves its files and loads a left `.rb` ([evidence](evidence/rv-05-install-over.md)). A package now
  loads only the Ruby files its `build.json` lists, and Help & Diagnostics names the others. Host case
  `RV04` passed on head `85141ad8` ([evidence](evidence/rv-05-rv04-host-check.md)).

## Open questions

| ID | Question | State |
| --- | --- | --- |
| `RV-Q1` | The address "Check for updates" reads | Answered 2026-12-07: `https://ph-composer.com/latest.json`, written by the site from GitHub's latest release ([site #2](https://github.com/ph-composer/ph-composer.github.io/pull/2)), with a daily scheduled build as the backstop |
| `RV-Q2` | Cut `0.2.0a1` when the workflow is green, or hold it for the feedback work | Answered 2026-12-07: cut when green |
| `RV-Q3` | Close publishing, not only tagging, to write-access accounts (immutable releases, a rule on every tag) | Answered 2026-12-07: both done (ruleset `28937915` "Tags: admins only" on every tag; immutable releases enabled) |

## Stages

| Stage | State | PR / evidence | Notes |
| --- | --- | --- | --- |
| `RV-01` Release workflow, version source, runbook | Merged to main | [#692](https://github.com/ph-composer/ph-composer-skp/pull/692), fix [#693](https://github.com/ph-composer/ph-composer-skp/pull/693) | Four Codex rounds; CI green on both Rubies. The first live run refused a dirty build; #693 ignores Python bytecode |
| `RV-02` Cut `0.2.0a1` | Complete | [evidence](evidence/rv-02-release-check.md); [release](https://github.com/ph-composer/ph-composer-skp/releases/tag/v0.2.0a1) | `RV01` and `RV02` pass on SketchUp 26.1.188. Published 2026-12-07T15:23:18Z |
| `RV-03` Site | Complete | [site #1](https://github.com/ph-composer/ph-composer.github.io/pull/1) | Deployed; ph-composer.com's button links the permanent download and the page states no version |
| `RV-04` Check for updates | Merged to main | [#694](https://github.com/ph-composer/ph-composer-skp/pull/694); [probe](evidence/rv-04-http-probe.md) | Offline tests for the three answers, the timeout and nothing sent before the click. Host case `RV03` passed on head `e239e9f2` ([evidence](evidence/rv-04-rv03-host-check.md)); the native pointer click passed on merged `main` |
| `RV-05` Upgrade safety | Merged to main | [#695](https://github.com/ph-composer/ph-composer-skp/pull/695); [measurement](evidence/rv-05-install-over.md) | Install-over leaves files (measured 2026-12-07). A package loads only the Ruby files `build.json` lists; Help & Diagnostics and the support report name the others. Codex gpt-6-astra review: no findings. Host case `RV04` passed on head `85141ad8` ([evidence](evidence/rv-05-rv04-host-check.md)) |
| `RV-06` Closeout | Complete | this archive | Durable outcomes were folded by each stage: `docs/DEVELOPMENT.md` (version scheme, release runbook, who can release), `docs/HELP.md` and `docs/SECURITY.md`, `context/TECH_STACK.md` and `context/CONTRACTS.md` (build record, the one outbound request), `context/SKETCHUP_HOST_BEHAVIOR.md` (outbound HTTP, installing a build). Archived and [#691](https://github.com/ph-composer/ph-composer-skp/issues/691) closed 2026-12-07 |

## Closure 2026-12-07

Every stage is complete. `0.2.0a1` is the published alpha, served by the permanent link and named
by `https://ph-composer.com/latest.json`.

Final verification: `make ci` on each code pull request and CI green on Ruby 2.7.2 and 3.2.2 for
#692 to #695; host cases `RV01`, `RV02` ([evidence](evidence/rv-02-release-check.md)), `RV03`
([evidence](evidence/rv-04-rv03-host-check.md)) and `RV04` ([evidence](evidence/rv-05-rv04-host-check.md))
on SketchUp 26.1.188 macOS; the site's download button and `/latest.json` read back from
ph-composer.com.

Not verified, and follow-ups:

- The native pointer click on Check for updates, owed after `RV03`, passed on merged `main` later the
  same day ([evidence](evidence/rv-04-rv03-host-check.md#native-pointer-click-2026-12-07)).
- Ruleset `28937915` refusing an account without a bypass, untested at closure, passed later the same
  day with the bypass entries removed for the test ([evidence](evidence/ruleset-refusal.md)).
- The fix commit `85141ad8` on #695 (a build record must name `extension.rb`), unreviewed at closure,
  was reviewed afterwards by Codex gpt-6-astra: no runtime defect, one test gap, closed by
  [#696](https://github.com/ph-composer/ph-composer-skp/pull/696).
- The `FB-G1` POST case, left to the [in-app feedback](../../features/unscheduled/in-app-feedback/STATUS.md) packet, was measured
  later the same day.
- The first beta reopens migrations (`RV-D03`), an opt-in automatic update check and Extension
  Warehouse listing (`RV-D04`).
