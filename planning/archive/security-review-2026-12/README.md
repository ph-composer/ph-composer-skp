# December 2026 pre-alpha security review

DATE: 2026-12-07
STATUS: Complete. All eight implementation issues closed.

The review covered the SketchUp extension, website, Design System, feedback relay, and public
repository settings. The SketchUp baseline was `401d607a`. The detailed investigation remains
in the local private project archive. This record captures the delivered changes and their checks.

## Issue closeout

| Finding | Issue | Delivery and verification |
| --- | --- | --- |
| Private reporting | [SketchUp #713](https://github.com/ph-composer/ph-composer-skp/issues/713) | Enabled on all five public repositories. Signed SketchUp policy commit `080eced5` passed the docs and CI gates. Organization policy [PR #1](https://github.com/ph-composer/.github/pull/1) and website [PR #6](https://github.com/ph-composer/ph-composer.github.io/pull/6) published the routes. [Live security.txt](https://ph-composer.com/.well-known/security.txt) returned HTTPS 200 and matched the build. |
| Station label parsing | [SketchUp #714](https://github.com/ph-composer/ph-composer-skp/issues/714) | Linear unit matching with existing label behavior. Focused compatibility tests, source review and both Ruby CI jobs passed. [PR #719](https://github.com/ph-composer/ph-composer-skp/pull/719) |
| Website supply chain | [Website #5](https://github.com/ph-composer/ph-composer.github.io/issues/5) | Pinned Actions, deploy-only write permissions, updated dependencies, weekly update checks and `main` protection. Frozen build, dependency audit and Pages deploy passed. Live release metadata matched the build. [PR #7](https://github.com/ph-composer/ph-composer.github.io/pull/7) |
| Design System transport | [Design System #2](https://github.com/ph-composer/ph-composer-design-system/issues/2) | Enforced Pages HTTPS and protected `main`. The plain HTTP project URL redirects with 301 to the working HTTPS gallery. [Verification](https://github.com/ph-composer/ph-composer-design-system/issues/2#issuecomment-7501707507) |
| Public repository settings | [SketchUp #715](https://github.com/ph-composer/ph-composer-skp/issues/715) | Verified secret scanning, push protection, Dependabot alerts and Dependabot security updates on five public repositories. Provider example and organization profile `main` block force-pushes and deletion. [Verification](https://github.com/ph-composer/ph-composer-skp/issues/715#issuecomment-7501517860) |
| License notices | [SketchUp #716](https://github.com/ph-composer/ph-composer-skp/issues/716) | Checked all nine pinned wheel license copies byte for byte and checked the RBZ notices. GitHub reports the website license as `AGPL-3.0`. [Extension PR #720](https://github.com/ph-composer/ph-composer-skp/pull/720) and [website PR #10](https://github.com/ph-composer/ph-composer.github.io/pull/10) |
| Alpha and privacy notices | [SketchUp #717](https://github.com/ph-composer/ph-composer-skp/issues/717) | Published the alpha, install, privacy and trademark notices. Verified generated Help, the diagnostics host matrix and the public privacy route at mobile and desktop widths. [Extension PR #721](https://github.com/ph-composer/ph-composer-skp/pull/721), [website PR #11](https://github.com/ph-composer/ph-composer.github.io/pull/11) and [organization PR #2](https://github.com/ph-composer/.github/pull/2) |
| Credential ownership | [SketchUp #718](https://github.com/ph-composer/ph-composer-skp/issues/718) | Made native buffer lifetimes explicit and verified read cleanup on exceptions with stubbed native calls on Ruby 2.7.2 and 3.2.2. [PR #722](https://github.com/ph-composer/ph-composer-skp/pull/722) |

Code PRs passed final-head CI and independent review. Organization profile documentation passed
local checks and independent review. The profile repository has no CI workflow. The security
issue label returned zero open issues across all five public repositories after closeout.

The extension changes shipped in [0.2.0a4](https://github.com/ph-composer/ph-composer-skp/releases/tag/v0.2.0a4).
See the [exact-asset release checks](../release-and-versioning/evidence/0.2.0a4-release-check.md).

## Ongoing work

- Windows native credential-store and compatibility checks remain in the
  [Windows support packet](../../features/unscheduled/windows-support/README.md).
- The investigation retained optional defense-in-depth recommendations outside the eight
  implementation issues. Their disposition stays in the private investigation record.

The current user-facing contracts are the [security policy](../../../docs/SECURITY.md),
[privacy statement](../../../docs/PRIVACY.md), [licensing guide](../../../docs/LICENSING.md), and
[installation Help](../../../docs/HELP.md).
