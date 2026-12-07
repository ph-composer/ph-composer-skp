# Release and versioning: decisions

DATE: 2026-12-07
STATUS: Closed 2026-12-07. RV-D01 to RV-D08 confirmed by Ed; RV-Q1 to RV-Q3 answered by Ed 2026-12-07.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#691](https://github.com/ph-composer/ph-composer-skp/issues/691)

## Confirmed decisions

| ID | Kind | Decision | Reason |
| --- | --- | --- | --- |
| `RV-D01` | Versioning | **Alpha builds carry an `a` suffix: `0.2.0a1`, then `a2`, `a3`, later `b1`.** The next public build is `0.2.0a1`. | The project is in alpha: features are still being added and changed, and the version should say so. `0.1.0` is already public without a suffix, so the series starts above it. The form sorts correctly under `Gem::Version` on Ruby 2.7.2 and 3.2.2 and passes the diagnostics version pattern. Confirmed by Ed, 2026-12-07. |
| `RV-D02` | Distribution | **Alpha releases are not flagged pre-release on GitHub.** `v0.1.0` keeps its flag. The flag returns to alphas once a stable line exists. | GitHub's "latest release" skips flagged releases, so `/releases/latest` is a 404 while every release is flagged. Unflagged, `releases/latest/download/ph_composer.rbz` is a permanent link and nothing needs editing per release. The `a` in the version and the release title carry the warning. Confirmed by Ed, 2026-12-07. |
| `RV-D03` | Policy | **No model-compatibility promise between alphas.** Every release's notes carry a "Model compatibility" line. Migrations begin at the first beta. | Schemas are still moving and a migration per change would slow every feature. A record at another schema version is reported as a validation problem and is not rewritten, so an upgrade does not corrupt a file, but such records need re-entering. Confirmed by Ed, 2026-12-07. |
| `RV-D04` | Updates | **A user-clicked "Check for updates" in Help & Diagnostics. No automatic check.** Extension Warehouse listing is revisited at the first beta. | Extension Manager does not appear to offer updates for a file-installed `.rbz`. An automatic check would be the first request PH-Composer sends that the user did not start, against the rule that its dialogs reach no network and the feedback packet's exclusion of background uploads. Confirmed by Ed, 2026-12-07. |
| `RV-D05` | Pipeline | **Bump pull request, admin tag, tag-triggered workflow that creates a draft, host check on the CI-built asset, publish.** `PhComposer::VERSION` in the loader is the single source. The steps are recorded in the development guide. | Repeatable and automatic up to the one step CI cannot do, which is running SketchUp. The draft keeps an unchecked build from being public. It runs on the workflow's own token, with no stored secret. Confirmed by Ed, 2026-12-07. |
| `RV-D06` | Access | **Only repository admins and organization owners may create, move or delete a `v*` tag.** | The tag starts a release, and any account with write access could push one. Done on 2026-12-07 as repository ruleset `28937915`, "Release tags: admins only", read back as active. It limits who can start the workflow, not who can publish or edit a release; see `RV-Q3`. Confirmed by Ed, 2026-12-07. |
| `RV-D07` | Sequencing | **The release workflow is built on 2026-12-07, before the in-app feedback work, and `0.2.0a1` is cut through it.** If the workflow is not green in time, `0.2.0a1` is cut by hand with the same `make` targets. | The first public alpha should come from the agreed process, and the fallback means the release does not depend on the workflow working first time. Confirmed by Ed, 2026-12-07. |
| `RV-D08` | Policy | **Say the tested platform plainly: "Tested only on macOS with SketchUp 2026."** No load-time notice on an unsupported host in this packet. | Windows, the SketchUp 2023 floor and SketchUp 2027 are verification work still to do, each in its own packet. Until then the honest statement is the tested combination. Confirmed by Ed, 2026-12-07. |

## Open questions

| ID | Question | Recommendation | Settled in |
| --- | --- | --- | --- |
| `RV-Q1` | What address does "Check for updates" read, and what publishes the answer? | A small JSON file on `ph-composer.com`, written when the site builds from GitHub's latest release, with the runbook's last step starting a site build. A first-party address can be repointed without shipping a new `.rbz`, the same reasoning as the feedback intake. The alternative is GitHub's API directly: nothing to publish, but every installed build depends on that address for good. | **Answered by Ed 2026-12-07: the recommendation.** The check reads `https://ph-composer.com/latest.json`, live since 2026-12-07 and answering `{"schema":1,"version":"0.2.0a1","published":"2026-12-07T15:23:18Z"}`. The site writes it from GitHub's latest release ([site #2](https://github.com/ph-composer/ph-composer.github.io/pull/2)); the runbook's step 6 starts a site build and a daily scheduled build is the backstop. |
| `RV-Q2` | Is `0.2.0a1` cut as soon as the workflow is green, with feedback following as `0.2.0a2`, or held until the feedback work merges? | Cut it as soon as the workflow is green. A conference build then exists whatever happens to the feedback work, and a second release the same day exercises the pipeline twice. Ed agreed that the update check and the upgrade guard land "before `a2`", when `a2` meant the first build after the conference. If feedback ships as `0.2.0a2` on 2026-12-07, that becomes "before the first release after the conference", which is how the plan states it. | **Answered by Ed 2026-12-07: cut `0.2.0a1` as soon as the workflow is green.** |
| `RV-Q3` | Should publishing be closed to write-access accounts as well as tagging? | Turn on the repository's immutable-releases setting, so a published asset and its tag cannot be changed; the draft-then-publish procedure already fits it. Then widen the tag rule from `v*` to every tag, so no release can be created on another tag name. Not verified: that a ruleset refuses a tag created through the release form. Neither change is made until Ed decides. | **Answered by Ed 2026-12-07: both.** At 14:30 UTC ruleset `28937915` was renamed "Tags: admins only" and widened to every tag (`~ALL`), same bypass (organization admins, repository admin role); immutable releases enabled (read back `enabled: true`). |

## Ruled-out directions

- **Taking the version from the tag and stamping it into the loader while packaging.** It saves
  one pull request per release, but the source checkout then has no real version, the build
  rewrites a shipped file and tests see a placeholder.
- **Keeping GitHub's pre-release flag on alphas.** There is then no permanent link, and the site
  needs an edit per release or a lookup in the visitor's browser.
- **An automatic update check**, daily or at startup. See `RV-D04`. Reconsider it as a setting
  the user turns on, no earlier than the first beta.
- **Extension Warehouse listing or RBZ signing for the first alpha.** Both are manual portal
  steps with a review and cannot be automated from CI. Unsigned builds load under SketchUp's
  "Unrestricted" loading policy.
- **Migrations from the first alpha.** See `RV-D03`.
- **A load-time notice on Windows or an untested SketchUp version now.** See `RV-D08`.

## Ledger

| Date | Event |
| --- | --- |
| 2026-12-07 | Review of the install, versioning, update and deployment story. Ed answered six questions one at a time; `RV-D01` to `RV-D08` confirmed. Ruleset `28937915` created (`RV-D06`). Issues [#690](https://github.com/ph-composer/ph-composer-skp/issues/690) and [#691](https://github.com/ph-composer/ph-composer-skp/issues/691) opened. Packet written; no stage authorized. |
| 2026-12-07 | Ed answered `RV-Q2` (cut `0.2.0a1` when the workflow is green) and `RV-Q3` (tag rule widened to every tag and renamed "Tags: admins only"; immutable releases enabled at 14:30 UTC). |
| 2026-12-07 | `RV-01` merged ([#692](https://github.com/ph-composer/ph-composer-skp/pull/692), [#693](https://github.com/ph-composer/ph-composer-skp/pull/693)). `0.2.0a1` published through the workflow after host cases `RV01` and `RV02` passed; the site links the permanent download. |
| 2026-12-07 | Ed answered `RV-Q1`: the check reads `https://ph-composer.com/latest.json`. `RV-04` no longer waits on the feedback packet's `FB-G1`: it ran its own GET probe on the host ([evidence](evidence/rv-04-http-probe.md)), and its design follows the measured behaviour (no host timeout, a cancel runs no callback). |
| 2026-12-07 | `RV-04` merged ([#694](https://github.com/ph-composer/ph-composer-skp/pull/694)) and `RV-05` merged ([#695](https://github.com/ph-composer/ph-composer-skp/pull/695)) after host cases `RV03` and `RV04`. Packet closed and archived. |
