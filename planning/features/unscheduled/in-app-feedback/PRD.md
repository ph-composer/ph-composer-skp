# In-app feedback: product requirements and design analysis

DATE: 2026-12-05
STATUS: In progress (Step 0 approved 2026-12-07)
AUTHOR: Ed May, BLDGTYP
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/697

## Problem and goal

Today, giving feedback on PH-Composer requires opening Help & Diagnostics, copying or saving a
support report, clicking **Report a problem…**, signing in to GitHub, and filing a public issue.
That works for technical bug reports, but most SketchUp users and Passive House consultants do not
have a GitHub account (or will not stop modeling to navigate GitHub for a quick UX note, question,
or rough edge).

**Goal:** Let any user submit feedback directly from within PH-Composer in a few seconds, with zero
account creation and zero mail-client setup, while keeping PH-Composer's strict privacy and
zero-telemetry guarantees intact.

## What already exists

- **Panel app header** (`src/ph_composer/html/index.html`, `base.css`): `.phc-app-header` holds the
  top-level `.phc-tabs` on the left and `.phc-app-tools` on the right (currently the `IP`/`SI`
  toggle and the `Setup` gear icon button). At narrow widths (`<= 500px`), `.phc-tabs::after`
  reserves `112px` for `.phc-app-tools`.
- **Panel shell and modal kit** (`overlay.js`, `panel.js`, `sections/shell.js`): `overlay.formDialog`
  provides modal dialogs with Escape unwinding, focus return, and `overlay.actionRow`. Floating
  notices (`panel.notify`) handle transient confirmation (`success`, auto-fade 3 s) without layout
  shift. The shell renders even when no Model is active (`withoutModel: true`).
- **Strict panel CSP** (`TECH_STACK.md`, `tests/page_csp_test.js`): every shipped HtmlDialog runs
  with `default-src 'none'; connect-src 'none'; form-action 'none'`. Panel JavaScript makes no
  network requests.
- **Help & Diagnostics and `SupportReport`** (`shell/support_dialog.rb`, `shell/support_report.rb`):
  already gathers installation metadata (`SupportReport.about`: version, build, commit, SketchUp
  version, OS platform, Ruby version, supported-host verdict, log health) and produces a bounded
  (256 KiB), sanitized plain-text diagnostic capture (`SupportReport.capture`) guaranteed to omit
  Model names, geometry, file paths, library contents, tokens, and project data.
- **Public web and DNS infrastructure** (`planning/features/unscheduled/brand-and-docs/`):
  `ph-composer.com` is live, `phtools@bldgtyp.com` is active and monitored by BLDGTYP, and BLDGTYP
  already operates on Cloudflare.
- **No outbound HTTP in core yet**: `src/ph_composer/` has no `Sketchup::Http::Request` or
  `Net::HTTP` calls today (only `UI.openURL` in `SupportDialog`).

## Delivery architecture and channel evaluation

Because `ph-composer-skp` is a public, AGPL-3.0 desktop extension maintained by two people, two
constraints govern the design:

1. **No secrets can ship in the `.rbz`.** Anyone can inspect the repo or unzip the extension, so
   SMTP passwords, email-API keys, Slack/Discord webhook URLs, or GitHub tokens can never live in
   client code.
2. **Installed `.rbz` builds outlive routing decisions.** Users keep older extension builds for
   months. Hardcoding a third-party service URL or a single vendor format in Ruby makes changing
   from `phtools@bldgtyp.com` to another workflow painful later.

The clean answer is to **decouple client submission from maintainer delivery**: the extension POSTs
a small, versioned JSON payload from Ruby to a stable first-party intake URL, and the intake service
decides where it goes (email to `phtools@bldgtyp.com` today; anything else tomorrow).

### Comparing submission mechanisms

| Option | User friction | Secret-safe in public `.rbz`? | Retargetable without `.rbz` release? | Cost / ops | Verdict |
| --- | --- | --- | --- | --- | --- |
| **A. First-party Cloudflare Worker relay** (`feedback.bldgtyp.com/v1/submit`) -> email to `phtools@bldgtyp.com` | **Lowest**: click icon, type, click Send, stay in SketchUp | Yes (keys stay in Worker env) | **Yes** (change destination or fan out server-side) | $0/mo on CF free tier + email sender free tier (e.g. Resend 3k/mo or CF Email Service); ~100 lines to maintain | **Recommended** |
| **B. Hosted form-to-email SaaS** (Formspree, Web3Forms, Basin) | Lowest (in-app POST) | Yes (public form ID) | Mostly (dashboard routing), unless switching vendors | $0/mo free tier (often 50–250/mo; attachments usually paid) | Viable zero-code alternative if Ed wants zero backend code; weaker on diagnostic attachments and vendor portability |
| **C. Client `mailto:` via `UI.openURL`** | **High**: opens unconfigured Apple Mail/Outlook for webmail users; truncates body (~1.5–2 KB); no attachments | Yes | No (address baked into `.rbz`) | $0 / zero infra | **Fallback only** (offline / endpoint error), not primary path |
| **D. Public GitHub Issues / Discussions** (`UI.openURL`) | **High**: requires GitHub account + public posting | Yes | No | $0 | Already in Help & Diagnostics ("Report a problem…"); keep as secondary power-user route |
| **E. SaaS feedback/support suite** (Canny, Featurebase, Sentry User Feedback, Intercom, Zendesk) | Low–Medium (often requires account or breaks offline CSP) | Varies | Yes | $30–$100+/mo or heavy SDK / telemetry coupling | Overkill for a free 2-person open-source extension; clashes with zero-telemetry CSP posture |

### Is email (`phtools@bldgtyp.com`) the right destination, or another messaging channel?

**Yes — email via an intake relay is the right starting destination** for a two-person consulting
firm, with a clean path to grow:

- **Email (`phtools@bldgtyp.com`)**:
  - *Why it fits now*: Zero new tool to check (already monitored in Gmail/Rackspace); naturally
    private (users often paste rough notes, client-adjacent frustrations, or their email address
    that should never auto-post to a public GitHub tracker); 1-click reply via `Reply-To` header;
    structured subject tags (`[PH-Composer 0.x | Bug]`) make Gmail labels/filters effortless.
  - *When to outgrow it*: Once volume exceeds ~15–20 submissions/week or multiple contributors need
    shared triage state, email threads get harder to dedupe and track.
- **Instant messaging (Slack / Discord / Teams)**:
  - Poor primary store: ephemeral scrollback loses bug reports, interrupts deep work, and provides
    no native way to reply to the user's email. Useful later only as an optional secondary ping from
    the Worker.
- **Issue tracker / triage board (private GitHub Issues, Linear, Airtable, Help Scout)**:
  - Great once volume warrants a real queue, and easy to adopt later: because the extension posts to
    `feedback.bldgtyp.com`, the Worker can switch from email to creating a private GitHub issue
    or Airtable record (or fan out to **both** email and a tracker) with zero client changes.

## Evaluation of typical in-app feedback mechanisms

| Mechanism | Fit for PH-Composer | Plan recommendation |
| --- | --- | --- |
| **Always-reachable top-right trigger** | Matches SketchUp/Figma/VS Code muscle memory; works on every tab | **Include**: icon button in `.phc-app-tools` beside IP/SI and Setup |
| **Lightweight category pills** (`Bug`, `Idea`, `Question`, `General`) | Helps filter/route inbox without slowing the user down | **Include (optional / default General)**: single row of compact pills, never blocks submit |
| **Optional reply-to email** | Lets maintainers follow up without forcing registration or blocking anonymous thoughts | **Include (optional)**: plain email input, validated softly; becomes `Reply-To` on delivered email |
| **Automatic non-PII app context** (version, build, SketchUp version, OS, active tab) | Eliminates 80% of back-and-forth on bug reports | **Include, shown visibly**: compact read-only disclosure ("What gets sent") so nothing leaves unseen |
| **Opt-in sanitized diagnostic log** | Bridges quick feedback and `SupportReport` in one click | **Include (opt-in checkbox + Preview)**: reuses `SupportReport.capture` verbatim; never checked silently without visibility |
| **Incident handoff from error notices / Help & Diagnostics** | Captures the exact `PHC-xxxxxx` reference right when something fails | **Include**: optional `incident` parameter when opened from Help & Diagnostics or a failure notice |
| **Offline / failure draft preservation** | Network failures must never erase what the user typed | **Include**: keep dialog open on failure; offer **Try again**, **Copy feedback**, and **Open email app** |
| **Auto viewport screenshot** | High privacy risk on confidential architectural models; SketchUp window capture is fragile | **Skip**: users who want to share screenshots can reply to follow-up email or attach to a GitHub issue |
| **NPS / timed rating popups** | Disrupts modeling; violates quiet-workspace principle | **Skip permanently** |
| **Live chat / in-app support inbox** | Unstaffable by two people; conflicts with `connect-src 'none'` CSP | **Skip permanently** |
| **Telemetry / session replay** | Conflicts with PH-Composer's zero-telemetry trust contract | **Skip permanently** |

## User experience and interaction contract

### Entry points

1. **Primary — Panel header (`.phc-app-tools`)**: An icon button (Lucide `message-square` glyph,
   `aria-label="Send feedback"`, `data-tooltip="Send feedback"`) at the upper-right of
   `.phc-app-header`, beside the `IP`/`SI` toggle and `Setup` gear. Always enabled, including when
   no Model is active.
2. **Secondary — Extensions menu** (`Extensions > PH-Composer > Send Feedback…`): reachable even
   when the panel is closed (exact wiring depends on `FB-D03`).
3. **Secondary — Help & Diagnostics**: a **Send feedback…** button alongside **Report a problem…**
   (which remains the public GitHub issue route). When Help & Diagnostics was opened from a failure
   notice, the incident ID (`PHC-xxxxxx`) passes through to the feedback payload.

### Dialog anatomy (confirmed by `FB-D03`–`FB-D09`; layout to be reviewed in clickable mockup per `FB-D10`)

Compact in-panel modal using `overlay.formDialog` (`FB-D03`):

1. **Title**: `Send feedback` with standard top-right close button (Escape / Cancel returns focus to
   the trigger).
2. **Category row** (optional): compact pill choices (`General`, `Bug`, `Idea`, `Question`),
   defaulting to `General`.
3. **Message textarea** (required, auto-focused on open): 5–6 visible rows, plain placeholder
   ("Tell us what worked, what felt awkward, or what broke…"), character limit 10,000 (live muted
   counter only when approaching limit, e.g. > 8,000 chars).
4. **Your email (optional)**: single-line input ("Optional — if you'd like a reply").
5. **Diagnostics & transparency block**:
   - Checkbox: `Include recent diagnostic log (no model data)` + inline `Preview…` trigger showing
     the exact `SupportReport` text before sending.
   - Collapsible disclosure (`<details>`): `Details included with your feedback` listing exact
     values that will be sent (PH-Composer version/build, SketchUp version/OS, active tab, incident
     ID if any) and explicitly stating: *"No Model names, geometry, file paths, or project data are
     sent."*
6. **Inline status / error region**: shows submitting state, validation hint, or failure actions
   (**Copy feedback**, **Open email app**) without closing the dialog or clearing the user's text.
7. **Footer (`overlay.actionRow`)**: `Cancel` on the left, primary `Send feedback` on the right
   (disabled while message is empty or submission is in flight; `Cmd+Enter` / `Ctrl+Enter` submits).

### Submission lifecycle and states

1. **Idle / drafting**: `Send feedback` enables as soon as trimmed message length >= 1. The optional
   reply-to email is never written to disk in v1 (`FB-D09`; held in panel memory for the current
   session only, blank after SketchUp restart).
2. **Sending**: inputs disable, button reads `Sending…` (with a `Cancel` escape that abandons
   waiting locally), and Ruby starts the async `Sketchup::Http::Request` with a 15-second timeout.
   SketchUp remains fully responsive while sending.
3. **Success**: modal closes, draft clears, and `panel.notify("Feedback sent. Thank you.", "success")`
   appears in the floating notice layer (auto-fades after 3 s).
4. **Failure (offline, timeout, 429 rate-limited, 5xx)**: modal stays open with the user's text
   intact; inline error states the plain reason (e.g., *"Could not reach the feedback service. Check
   your connection and try again, or copy your message."*), and reveals **Copy feedback** and
   **Open email app** beside **Try again**.

### Narrow-width and CSP invariants

- Adding a `30px` icon button + `4px` gap to `.phc-app-tools` increases narrow-width (`<= 500px`)
  `.phc-tabs::after` reservation from `112px` to `146px`. Layout must pass `pane_fit.cjs` at all
  three `PANEL_SIZES` (`1280x800`, `420x732`, `360x520`) with zero horizontal overflow and no
  overlapping header controls.
- The panel HTML keeps `connect-src 'none'` and `form-action 'none'`. All outbound HTTP happens in
  Ruby (`shell/feedback.rb`), never in Chromium.

## Wire contract and security posture

### Panel <-> Ruby messages

Follows `shell/panel_messages.rb` strict allowlist (validated by `tests/panel_messages_test.rb`):

- Inbound:
  - `feedback.context` (`%w[request_id active_tab incident preview]`): asks Ruby for current
    non-PII context and the fallback contact. Set `preview` to `true` to create a local
    `SupportReport` capture. The context request ID lets a reopened dialog ignore an old reply.
  - `feedback.submit` (`%w[request_id category message reply_to active_tab include_diagnostics capture_id incident]`):
    submits feedback via Ruby's async transport.
  - `feedback.cancel` (`%w[request_id]`): abandons waiting for the named submission. The relay
    may already have accepted it.
  - `feedback.mailto` (`%w[category message active_tab]`): opens `mailto:phtools@bldgtyp.com?...`
    via `UI.openURL` as an explicit user-triggered fallback.
- Outbound:
  - `feedback.context` (`%w[request_id about target_label fallback_email preview_capture]`):
    `about` contains the same allowed fields as the relay context. `preview_capture` is null or
    contains `capture_id`, `captured_at`, and the exact report `text`.
  - `feedback.result` (`%w[request_id status code message]`): `status` is `sent`, `refused`, or `failed`.

### Client -> Intake relay payload (`POST https://feedback.bldgtyp.com/v1/submit`)

- Headers: `Content-Type: application/json`, `Accept: application/json`,
  `X-PH-Composer-Version: <VERSION>`.
- Body (JSON, max 320 KiB total):
  ```json
  {
    "schema_version": 1,
    "category": "bug",
    "message": "User text (1..10000 chars)",
    "reply_to": "user@example.com",
    "context": {
      "product": "PH-Composer",
      "version": "0.1.0",
      "build": "2026-12-05",
      "commit": "abc1234",
      "sketchup": "26.1.188",
      "platform": "macOS",
      "ruby": "3.2.2",
      "supported_host": true,
      "active_tab": "assemblies",
      "incident": "PHC-3FA9C1"
    },
    "diagnostics": null
  }
  ```
- `diagnostics` is `null` unless the user opted in, in which case Ruby sends the exact
  `SupportReport.text(capture_id)` string the user could preview (max 256 KiB).
- Response: `200`/`202` `{"ok": true, "id": "fb_<short_id>"}` on acceptance; `400` validation error;
  `429` rate-limited; `503` temporarily disabled.

### Security, abuse prevention, and open-source forks

- **Zero secrets in `.rbz`**: Endpoint URL is public; email/API credentials live exclusively in
  Cloudflare Worker secrets.
- **No open relay**: Recipient (`phtools@bldgtyp.com`) is configured strictly server-side in Worker
  env vars, never accepted from the HTTP request.
- **Header-injection guard**: `reply_to` is validated as a single email address with CR/LF rejected.
- **Rate limiting and kill switch**: Per-IP sliding-window rate limit (e.g., 5 requests / 15 min,
  20 / day) + Worker env kill switch (`FEEDBACK_ENABLED=false` returns `503` so the client falls
  back cleanly to Copy / `mailto:`).
- **Privacy boundary**: Ruby never includes `model.path`, `model.title`, Zone/Space/Assembly names,
  or user OS username in `context`. If a user pastes project details into `message`, that is
  explicit user-authored text.
- **AGPL fork hygiene (`BR-D19`)**: Endpoint URL and fallback email live in one documented module
  constant (`PhComposer::Feedback::Config`) so forks can point to their own intake or disable
  built-in submission cleanly.

## Acceptance shape (provisional)

1. Clicking the upper-right feedback icon opens the dialog from any tab and with no Model open.
2. Submitting a message delivers an email to `phtools@bldgtyp.com` with readable subject, category,
   message, non-PII build/host/tab context, `Reply-To` (when provided), and optional sanitized
   `SupportReport` attachment (when opted in) — without freezing SketchUp.
3. Offline or simulated endpoint failure keeps the dialog open with the draft intact and allows
   **Copy feedback** and **Open email app**.
4. Panel CSP stays `connect-src 'none'`; `tests/page_csp_test.js`, `tests/panel_messages_test.rb`,
   `pane_fit.cjs` at `PANEL_SIZES`, and `make ci` all pass.
5. Real-host SketchUp verification proves async `Sketchup::Http::Request` delivery and error paths
   in a fresh process without blocking the viewport.
