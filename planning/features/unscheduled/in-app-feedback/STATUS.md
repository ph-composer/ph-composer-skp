# In-app feedback: status

DATE: 2026-12-05
STATUS: Scoped — decisions FB-D01 to FB-D10 confirmed 2026-12-05; ready for clickable UI mockup (Step 0). No implementation authorized.
AUTHOR: Ed May, BLDGTYP
ISSUE: none (local planning draft)

## Current state

- Planning packet drafted and all ten design decisions (`FB-D01`–`FB-D10`) confirmed by Ed on 2026-12-05.
- No GitHub issue opened yet (open once the clickable UI mockup is reviewed).
- No UI mockup, backend Worker, or extension code has been created.

## Decisions (`FB-D01`–`FB-D10`)

| ID | Topic | Status |
| --- | --- | --- |
| `FB-D01` | Submission transport | Confirmed: first-party Cloudflare Worker relay (`feedback.ph-composer.com/v1/submit`) via Ruby `Sketchup::Http::Request` |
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
| `FB-G2` | Not run | Live Cloudflare Worker + Resend smoke test to `phtools@bldgtyp.com` + rate-limit/abuse tests |

## Stages (none authorized)

| Stage | State | PR / Issue | Notes |
| --- | --- | --- | --- |
| Step 0 (Clickable UI mockup & issue intake) | Ready for go | — | Next step per `FB-D10` |
| `FB-01` (Host spike + Cloudflare Worker / Resend) | Pending | — | Not authorized |
| `FB-02` (Ruby feedback service & transport) | Pending | — | Not authorized |
| `FB-03` (Panel UI & narrow-width fit) | Pending | — | Not authorized |
| `FB-04` (Secondary entries, docs & native acceptance) | Pending | — | Not authorized |

## Next step

When Ed gives the go for Step 0, scaffold the clickable mockup under
`planning/features/unscheduled/in-app-feedback/mockups/` via `make mockup-new` and review the
rendered gallery across `1280x800`, `420x732`, and `360x520` before opening the GitHub issue and
authorizing `FB-01`.
