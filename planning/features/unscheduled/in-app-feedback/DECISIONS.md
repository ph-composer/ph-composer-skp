# In-app feedback: decisions and technical gates

DATE: 2026-12-05
STATUS: In progress (Step 0 approved 2026-12-07)
AUTHOR: Ed May, BLDGTYP
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/697

## Confirmed decisions

| ID | Kind | Decision | Reason |
| --- | --- | --- | --- |
| `FB-D01` | Architecture / Infra | **First-party Cloudflare Worker relay (`feedback.bldgtyp.com/v1/submit`)** called asynchronously from Ruby via `Sketchup::Http::Request`. | True 1-click in-app UX, $0/mo on BLDGTYP's existing Cloudflare account, zero secrets in the public `.rbz`, preserves panel CSP (`connect-src 'none'`), supports diagnostic attachments, and decouples routing from installed `.rbz` builds. Confirmed by Ed, 2026-12-05. |
| `FB-D02` | Product / Routing | **Deliver to `phtools@bldgtyp.com` via email initially.** | Zero new inbox for a two-person team, keeps user feedback private by default, 1-click reply via `Reply-To`. Adding or swapping to a tracker (private GitHub issues, Airtable, Linear) later is a Worker-only change. Confirmed by Ed, 2026-12-05. |
| `FB-D03` | UI | **In-panel modal (`overlay.formDialog`)** inside the main panel. | Lightest feel with no extra OS window over SketchUp; reuses modal Escape/focus-return and `panel.notify` success toast; fits narrow `360x520` panes. Menu and Help & Diagnostics entry points raise the panel and open the modal. Confirmed by Ed, 2026-12-05. |
| `FB-D04` | UI | **Three entry points**: upper-right `.phc-app-tools` icon button (`[IP \| SI] [Feedback] [Setup]`), `Extensions > PH-Composer > Send Feedback…`, and **Send feedback…** in Help & Diagnostics (carrying any selected `PHC-xxxxxx` incident ID). | Primary access is one click from any tab (including no-Model state); Extensions menu works when the panel is closed; Help & Diagnostics gives non-GitHub users a direct failure-report path. Confirmed by Ed, 2026-12-05. |
| `FB-D05` | UI | **Optional category pills (`General` / `Bug` / `Idea` / `Question`, default `General`) + required comment textarea + optional reply-to email.** | Keeps friction at the floor (user can type and send immediately) while enabling subject tagging (`[PH-Composer 0.x \| Bug]`) and 1-click replies when the user wants follow-up. Confirmed by Ed, 2026-12-05. |
| `FB-D06` | Privacy / UX | **Visible collapsible non-PII context summary + opt-in sanitized diagnostic log checkbox (unchecked by default) with inline `Preview…`.** | Always shows exact version/build/SketchUp/OS/active-tab/incident fields sent; reuses `SupportReport.capture` verbatim under explicit opt-in consent, matching `production-support`. Confirmed by Ed, 2026-12-05. |
| `FB-D07` | Infra | **Resend** behind the Cloudflare Worker (reusing BLDGTYP's existing Resend account already used for PH-Elements). | Native JSON API with `.txt` attachment support, `Reply-To`, and reliable Gmail deliverability without assembling raw MIME or adding a new vendor. API key stays in Worker secrets; sends from `feedback@ph-composer.com` to `phtools@bldgtyp.com`. Chosen by Ed, 2026-12-05. |
| `FB-D08` | UX / Resilience | **Preserve draft in the open dialog on failure**, showing inline error plus **Try again**, **Copy feedback**, and **Open email app (`mailto:phtools@bldgtyp.com`)**. | Never discards what the user typed; handles air-gapped, offline, or firewalled environments for both webmail and native mail users. Confirmed by Ed, 2026-12-05. |
| `FB-D09` | Privacy / UX | **Do not persist optional reply-to email to disk in v1** (session memory only / blank after SketchUp restart). | Avoids writing PII to disk, avoids shared-machine email leakage and a clear-email flow, and avoids `computer_settings`'s macOS-only scope. Confirmed by Ed, 2026-12-05. |
| `FB-D10` | Process | **Build and review a clickable UI mockup first** (`planning/features/unscheduled/in-app-feedback/mockups/`) before opening the issue and authorizing implementation. | Matches `ph-composer-ui-polish`; verifies `.phc-app-tools` spacing and modal fit across `1280x800`, `420x732`, and `360x520` before touching `src/ph_composer/html/`. Confirmed by Ed, 2026-12-05. |

## Technical gates (evidence required before relying on assumptions)

| Gate | Question to prove | Passing evidence | If it fails |
| --- | --- | --- | --- |
| `FB-G1` | Does `Sketchup::Http::Request` cleanly POST JSON with custom headers over HTTPS to Cloudflare on SketchUp 2026 macOS without blocking the main thread, and report network errors / timeouts reliably? | Bounded native host probe in SketchUp 2026 macOS recording success (`200`), timeout/cancel, and offline error callbacks; measured facts added to `context/SKETCHUP_HOST_BEHAVIOR.md`. | Evaluate Ruby `Net::HTTP` on a worker thread pumped back via UI timer (matching `Library::Connection::Load`), or fall back to `UI.openURL` web form. |
| `FB-G2` | Does the Cloudflare Worker + Resend intake deliver formatted emails (with `Reply-To` and optional `.txt` diagnostic log) to `phtools@bldgtyp.com` without landing in spam, while enforcing payload caps and per-IP rate limits? | Live smoke submission received cleanly in `phtools@bldgtyp.com` (Gmail + Rackspace); automated tests confirm `400` on oversize/malformed payloads, `429` over rate limit, CR/LF rejection on `reply_to`, and `503` when disabled. | Verify `ph-composer.com` SPF/DKIM/DMARC records in Resend or adjust sender configuration before shipping the extension UI. |

## Ruled-out directions (recorded so they are not re-litigated)

- **Embedding SMTP / API credentials in the `.rbz`**: Unsafe in a public AGPL repository.
- **Relaxing panel CSP (`connect-src`) to call endpoints from Chromium JS**: Breaks PH-Composer's
  invariant that the panel and its dialogs never touch the network (`TECH_STACK.md`,
  `tests/page_csp_test.js`).
- **Automatic viewport screenshots or passive telemetry**: Violates PH-Composer's explicit-consent
  privacy boundary on client architectural models.
- **Requiring GitHub login as the primary feedback path**: Too much friction for SketchUp users;
  GitHub remains available via Help & Diagnostics (**Report a problem…**).
- **Hosted form-to-email SaaS (Formspree / Web3Forms) or `mailto:`-only primary path**: Superseded
  by `FB-D01`; `mailto:` is retained as an offline/error fallback (`FB-D08`).
- **Cloudflare Email Routing `send_email` raw MIME or Postmark**: Superseded by `FB-D07` (reusing
  BLDGTYP's existing Resend account).

## Ledger

| Date | Event |
| --- | --- |
| 2026-12-05 | Initial packet drafted with open decisions `FB-D01`–`FB-D10` and technical gates `FB-G1`–`FB-G2`. |
| 2026-12-05 | Ed answered `FB-D01`–`FB-D10` one by one: confirmed recommended options for `FB-D01`–`FB-D06` and `FB-D08`–`FB-D10`, and selected existing Resend account for `FB-D07`. Next step: clickable UI mockup (`FB-D10`); no implementation authorized. |
| 2026-12-07 | Ed approved the Step 0 mockup and authorized `FB-01`–`FB-04` through sequential PRs, with merge on green CI after review resolution. |
| 2026-12-07 | Ed amended `FB-D01` to use `feedback.bldgtyp.com` on the existing Cloudflare zone. DreamHost remains authoritative for `ph-composer.com`, the Resend sender domain. |
