# Release and versioning: implementation plan

DATE: 2026-12-07
STATUS: Bound to RV-D01 to RV-D08 (2026-12-07). Packet authorized by Ed 2026-12-07; RV-01 to RV-03 complete 2026-12-07; RV-04 implemented on branch 2026-12-07, host case RV03 owed; RV-05 after the conference.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#691](https://github.com/ph-composer/ph-composer-skp/issues/691)

This plan implements the [contract](PRD.md) under the [decisions](DECISIONS.md). Stages `RV-01`
to `RV-03` are the work of 2026-12-07, before the conference. `RV-04` and `RV-05` land before
the first release published after the conference (see `RV-Q2` for how that relates to `a2`).

## Stages

| Stage | Delivers | Depends on | Done when |
| --- | --- | --- | --- |
| `RV-01` | **Release workflow, single version source and runbook**, one pull request in this repository. See "RV-01 in detail". | `RV-D01`, `RV-D02`, `RV-D05`, `RV-D08` | `make ci` green on the pull request; the workflow file passes a syntax check; merged to `main` |
| `RV-02` | **Cut `0.2.0a1`** through the workflow: tag, draft, host check `RV01`, publish, permanent-link check `RV02`, status row. | `RV-01`, `RV-Q2` | The release is public and unflagged; the permanent link serves it, matched by digest; the status release table has its row |
| `RV-03` | **Site**, in `ph-composer/ph-composer.github.io`: the download button uses the permanent link; the five hardcoded `v0.1.0` references go; the page says "alpha", the tested-platform sentence, the model-compatibility statement and the upgrade steps. | `RV-02` (the link must resolve first) | The deployed page's button downloads `0.2.0a1`; no version is hand-written on the page |
| `RV-04` | **Check for updates** in Help & Diagnostics, per contract section 8, reading `https://ph-composer.com/latest.json` (`RV-Q1`). Built on its own GET probe of `Sketchup::Http::Request` ([evidence](evidence/rv-04-http-probe.md)), which replaced the dependency on the feedback packet's `FB-G1`. | `RV-02`; `RV-Q1` | Offline tests for the three answers and for "nothing sent before the click"; host case `RV03`; the security policy and panel rules name the request |
| `RV-05` | **Upgrade safety.** First a measurement on the host: install a build over one that shipped an extra `.rb` file and record what Extension Manager leaves, in [measured host behavior](../../../../context/SKETCHUP_HOST_BEHAVIOR.md). Then, if files are left, a packaged build loads only the files its build record names and Help & Diagnostics reports any others. Help's upgrade wording follows the result. | `RV-02` | Host case `RV04`; the loader's file walk and `build.json` covered by tests; architecture review of the loader change |
| `RV-06` | **Closeout**: durable outcomes folded into `context/` and `docs/`, the packet archived, the issue closed. | `RV-01` to `RV-05` | Archive row added; [#691](https://github.com/ph-composer/ph-composer-skp/issues/691) closed |

## RV-01 in detail

One pull request, reviewed as a workflow and documentation change with a one-line code change.

| File | Change |
| --- | --- |
| `.github/workflows/release.yml` | New. Runs on a pushed `v*` tag. Checks the tag equals `v` + `VERSION` and that the commit is on `main`; runs `make ci`, `make rbz`, `make rbz-check`; refuses a `build.json` whose commit ends in `-dirty`; computes the SHA-256; creates a draft release with `ph_composer.rbz` and the notes. `contents: write` for this workflow only; every action pinned by commit, as in `ci.yml`. |
| Release notes template | New tracked file, with the five sections of contract section 4. Its place in the tree is chosen in the pull request. |
| `src/ph_composer.rb` | `VERSION` becomes `0.2.0a1`. The extension description names the alpha in place of "Development build." |
| `tests/loader_test.rb` | One test: `VERSION` matches the scheme of contract section 1. |
| `docs/DEVELOPMENT.md` | "Prepare a release" becomes the release runbook: the five steps, the failure table, the by-hand fallback, and who can tag. |
| `docs/HELP.md` | The "Current release" line goes. The compatibility section uses the tested-platform sentence. "Installing and updating" gives the permanent link, the upgrade steps and the model-compatibility statement. `make help` regenerates the shipped copy. |
| `README.md` | The permanent link, "alpha" and the tested-platform sentence. |
| `docs/SECURITY.md` | The supported-version sentence checked against the alpha series. |

Not in `RV-01`: any change to how the extension loads, any network request, the site.

## Checks that need a person at the Mac

`RV-02`, `RV-04` and `RV-05` each include a real-SketchUp check, run by Claude under one
approval for the sitting. The development bridge is uninstalled for the release check and
reinstalled after it.

## After this packet

- Each later release follows the runbook; it needs no plan.
- The first beta reopens three things: migrations (`RV-D03`), an opt-in automatic update check
  and Extension Warehouse listing (`RV-D04`).
