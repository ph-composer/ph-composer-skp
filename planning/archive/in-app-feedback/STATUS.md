# In-app feedback: status

DATE: 2026-12-05
STATUS: Complete 2026-12-07
AUTHOR: Ed May, BLDGTYP
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/697

## Current state

- Planning packet drafted and all ten design decisions (`FB-D01`–`FB-D10`) confirmed by Ed on 2026-12-05.
- The [clickable mockup and gallery](mockups/README.md) are approved by Ed on 2026-12-07 under `FB-D10`.
- `make ui-gallery MOCKUP=planning/archive/in-app-feedback/mockups/mockup.html` captured
  eight scenes. A local browser check using `browser_evidence.cjs` and `pane_fit.cjs` verified the
  layout at 1280 × 800, 420 × 732, and 360 × 520 and exercised focus return, keyboard submit,
  offline draft retention, visible recovery actions, clipboard copy, retry, and the incident handoff.
- [Issue #697](https://github.com/ph-composer/ph-composer-skp/issues/697) tracks the implementation.

## Decisions (`FB-D01`–`FB-D10`)

| ID | Topic | Status |
| --- | --- | --- |
| `FB-D01` | Submission transport | Confirmed: first-party Cloudflare Worker relay (`feedback.bldgtyp.com/v1/submit`) via Ruby `Sketchup::Http::Request` |
| `FB-D02` | Initial destination | Confirmed: email to `phtools@bldgtyp.com` via relay (swappable/expandable server-side later) |
| `FB-D03` | UI surface | Confirmed: in-panel modal (`overlay.formDialog`) inside the main panel |
| `FB-D04` | Entry points & header placement | Confirmed: panel header `[IP \| SI] [Feedback] [Setup]` + `Extensions > PH-Composer > Send Feedback…` + Help & Diagnostics handoff with incident ID |
| `FB-D05` | Form fields | Confirmed: optional category pills (`General` / `Bug` / `Idea` / `Question`, default `General`) + required comment + optional reply-to email |
| `FB-D06` | Build context & diagnostics | Confirmed: visible collapsible non-PII context + opt-in diagnostic log checkbox (unchecked by default) with `Preview…` |
| `FB-D07` | Worker email sender | Confirmed: Resend (reusing BLDGTYP's existing Resend account; `feedback@ph-composer.com` -> `phtools@bldgtyp.com`) |
| `FB-D08` | Offline / error fallback | Confirmed: preserve draft + **Try again**, **Copy feedback**, and **Open email app (`mailto:`)** |
| `FB-D09` | Reply-to persistence | Confirmed: do not persist to disk in v1 (session memory only / blank after restart) |
| `FB-D10` | UI mockup gate | Confirmed: build clickable mockup and review gallery before authorizing implementation |

## Technical gates

| Gate | Status | Evidence |
| --- | --- | --- |
| `FB-G1` | Pass on macOS 2026-12-07 (GET and POST); Windows not run | `Sketchup::Http::Request` POST/TLS/timeout probe on SketchUp 2026 macOS. GET, TLS verification and the missing timeout: the release packet's `RV-04` probe ([evidence](../release-and-versioning/evidence/rv-04-http-probe.md)). POST with JSON and custom headers, 200 KB bodies, 2xx and 4xx answers and the headers SketchUp adds: [POST probe](evidence/fb-g1-post-probe.md). Summary in [measured host behavior](../../../context/SKETCHUP_HOST_BEHAVIOR.md#outbound-http). The relay must accept SketchUp's `Origin` header |
| `FB-G2` | Pass 2026-12-07 | [Live delivery evidence](evidence/fb-g2-live-delivery.md). The public Worker returned `503` while disabled, `400` for an invalid request, and `202` for the synthetic smoke test. The same message arrived in Rackspace and Gmail. Rackspace preserved the `Reply-To` address and exact attachment bytes. Fourteen Worker tests and the local workerd quota check passed. |

## Stages

| Stage | State | PR / Issue | Notes |
| --- | --- | --- | --- |
| Step 0 (Clickable UI mockup & issue intake) | Complete | [#697](https://github.com/ph-composer/ph-composer-skp/issues/697) | Mockup approved by Ed on 2026-12-07 under `FB-D10` |
| `FB-01` (Host spike + Cloudflare Worker / Resend) | Merged to main | [#698](https://github.com/ph-composer/ph-composer-skp/pull/698) | Squashed as `ad734d9b` on 2026-12-07. `FB-G1` verified. The [relay, tests and deployment configuration](../../../services/feedback/README.md) include the shared Resend delivery cap. `FB-G2` verified live. |
| `FB-02` (Ruby feedback service & transport) | Merged to main | [#699](https://github.com/ph-composer/ph-composer-skp/pull/699) | Squashed as `e30b2547` on 2026-12-07. Focused feedback, panel, support, and update tests passed on Ruby 2.7.2 and 3.2.2 (57 runs and 447 assertions each). The [review fix](https://github.com/ph-composer/ph-composer-skp/pull/699#pullrequestreview-6226883071) settles an accepted HTTP status with a malformed receipt as a request failure. |
| `FB-03` (Panel UI & narrow-width fit) | Merged to main | [#701](https://github.com/ph-composer/ph-composer-skp/pull/701) | Squashed as `0429e89e` on 2026-12-07. At 1280 × 800, 420 × 732, and 360 × 520 the header and recovery actions fit without horizontal scroll. Focus returns to Feedback after Escape. The [independent review](https://github.com/ph-composer/ph-composer-skp/pull/701#pullrequestreview-6227117442) verified the bridge, dialog lifecycle, consent, accessibility, and CSP. After the fixes in `cc5f2b22`, an expired log needs a fresh preview before sending and a late preview leaves an unchecked submission alone. |
| `FB-04` (Secondary entries, docs & native acceptance) | Merged to main | [#703](https://github.com/ph-composer/ph-composer-skp/pull/703) | Squashed as `cab0467d` on 2026-12-07. The menu opens a closed panel and Help & Diagnostics carries the selected incident into a new or idle draft. Both findings from the [independent review](https://github.com/ph-composer/ph-composer-skp/pull/703#pullrequestreview-6227303680) were resolved and verified on `811d6a66`. `FB01`–`FB06` passed on its installed SketchUp 2026 build. [Native evidence](../../native-acceptance/evidence/in-app-feedback-2026-12-07.md) |

## Closeout

All four stages merged on green CI after review. Native acceptance covers SketchUp 2026 on macOS.
The [relay runbook](../../../services/feedback/README.md) records the live delivery configuration.
The shipped [Help](../../../docs/HELP.md#send-feedback) and [security policy](../../../docs/SECURITY.md#what-ph-composer-sends)
describe the entry points, preview and consent, and fields sent.

The [local UI patterns](../../../.agents/skills/ph-composer-ui-polish/references/patterns.md)
record the revised header. The private Design System artifact opened in the browser. Its controls
offered viewing, sharing, and Claude chat, with no direct editor. The external sync remains with
[`BR-04`](../../features/unscheduled/brand-and-docs/STATUS.md).

The [independent review](https://github.com/ph-composer/ph-composer-skp/pull/698#pullrequestreview-6226006178)
covered the Worker and plan. Both threads are resolved. The [re-review](https://github.com/ph-composer/ph-composer-skp/pull/698#pullrequestreview-6226062913)
covers functional head `c87e25c7`. The subsequent plan edit corrects the hostname and records the
deployment and delivery evidence without changing Worker code or checked-in configuration.
