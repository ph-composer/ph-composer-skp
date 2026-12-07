# In-app feedback: status

DATE: 2026-12-05
STATUS: In progress (Step 0 approved 2026-12-07)
AUTHOR: Ed May, BLDGTYP
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/697

## Current state

- Planning packet drafted and all ten design decisions (`FB-D01`–`FB-D10`) confirmed by Ed on 2026-12-05.
- The [clickable mockup and gallery](mockups/README.md) are approved by Ed on 2026-12-07 under `FB-D10`.
- `make ui-gallery MOCKUP=planning/features/unscheduled/in-app-feedback/mockups/mockup.html` captured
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
| `FB-G1` | Pass on macOS 2026-12-07 (GET and POST); Windows not run | `Sketchup::Http::Request` POST/TLS/timeout probe on SketchUp 2026 macOS. GET, TLS verification and the missing timeout: the release packet's `RV-04` probe ([evidence](../../../archive/release-and-versioning/evidence/rv-04-http-probe.md)). POST with JSON and custom headers, 200 KB bodies, 2xx and 4xx answers and the headers SketchUp adds: [POST probe](evidence/fb-g1-post-probe.md). Summary in [measured host behavior](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#outbound-http). The relay must accept SketchUp's `Origin` header |
| `FB-G2` | Live check pending | `node --test services/feedback/feedback_test.mjs` passed 14 tests covering payload caps, Reply-To, rate windows, concurrent delivery attempts, the kill switch and provider failures. Local workerd with a stub provider returned five `202` and seven `429` answers across 12 simultaneous requests from one IP, and `400` for invalid JSON. A further 24 requests from distinct IPs received fourteen `202` and ten `429` answers, for twenty provider calls total. The disabled Cloudflare deployment of `c87e25c7` (version `b810715a-3cd8-46c0-88a5-a56c95b6d83d`) returned `503` with `unavailable` on an HTTPS POST to `feedback.bldgtyp.com/v1/submit`. Resend sender DNS verification, the Worker secret, and delivery to Rackspace and Gmail remain pending. |

## Stages

| Stage | State | PR / Issue | Notes |
| --- | --- | --- | --- |
| Step 0 (Clickable UI mockup & issue intake) | Complete | [#697](https://github.com/ph-composer/ph-composer-skp/issues/697) | Mockup approved by Ed on 2026-12-07 under `FB-D10` |
| `FB-01` (Host spike + Cloudflare Worker / Resend) | In review | [#698](https://github.com/ph-composer/ph-composer-skp/pull/698) | `FB-G1` verified. The [relay, tests and deployment configuration](../../../../services/feedback/README.md) include the shared Resend delivery cap. `FB-G2` is open. |
| `FB-02` (Ruby feedback service & transport) | Pending | — | Pending preceding stage |
| `FB-03` (Panel UI & narrow-width fit) | Pending | — | Pending preceding stage |
| `FB-04` (Secondary entries, docs & native acceptance) | Pending | — | Pending preceding stage |

## Next step

Sign in to DreamHost to add the sending records that Resend issued for `ph-composer.com`. Verify
the sender in Resend, provision the Worker secret, enable the relay, and record live delivery for
`FB-G2`. Merge each reviewed stage when CI and acceptance pass and all reviewer comments are resolved.

The [independent review](https://github.com/ph-composer/ph-composer-skp/pull/698#pullrequestreview-6226006178)
covered the Worker and plan. Both threads are resolved. The [re-review](https://github.com/ph-composer/ph-composer-skp/pull/698#pullrequestreview-6226062913)
covers functional head `c87e25c7`. The subsequent plan edit corrects the hostname and records the
disabled deployment without changing Worker code or configuration.
