# In-app feedback: provisional implementation plan

DATE: 2026-12-05
STATUS: In progress (Step 0 approved 2026-12-07)
AUTHOR: Ed May, BLDGTYP
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/697

This plan is bound to Ed's confirmed decisions in [DECISIONS.md](DECISIONS.md) (`FB-D01` through
`FB-D10`).

## Pre-implementation step (design lock)

- **Step 0 — Mockup & issue intake** (`FB-D10`):
  1. Build a clickable mockup under `planning/features/unscheduled/in-app-feedback/mockups/` via
     `make mockup-new` covering: header icon placement (`[IP | SI] [Feedback] [Setup]` at wide and
     narrow `360x520`), empty/filled `overlay.formDialog`, diagnostics opt-in + preview, sending
     state, success notice, and offline error fallback (Try again / Copy feedback / Open email app).
  2. Capture gallery via `make ui-gallery`, get Ed's sign-off, and open a GitHub issue linking this
     packet.

Ed approved the [clickable mockup and gallery](mockups/README.md) on 2026-12-07.
[Issue #697](https://github.com/ph-composer/ph-composer-skp/issues/697) tracks delivery.

## Provisional stages

| Stage | Delivers | Depends on | Done when |
| --- | --- | --- | --- |
| `FB-01` | **Host spike (`FB-G1`) + Intake Worker (`FB-G2`)**: verify `Sketchup::Http::Request` POST/TLS/timeout behavior on SketchUp 2026 macOS and record in `context/SKETCHUP_HOST_BEHAVIOR.md`; stand up the small Cloudflare Worker (`feedback.ph-composer.com/v1/submit`) sending via BLDGTYP's existing Resend account (`feedback@ph-composer.com` -> `phtools@bldgtyp.com`) with schema validation, size caps, rate limiting, `Reply-To` sanitization, `.txt` diagnostics attachment, and kill switch | `FB-D01`, `FB-D02`, `FB-D07` (confirmed) | Both `FB-G1` and `FB-G2` pass; live test email lands cleanly in `phtools@bldgtyp.com`; Worker automated tests pass |
| `FB-02` | **Ruby feedback service & transport seam**: `src/ph_composer/shell/feedback.rb` (config constants, payload assembly from `SupportReport.about` + optional `SupportReport.text(capture_id)`, validation, async `Sketchup::Http::Request` transport behind an injectable seam for offline tests, timeout handling, `mailto:` URL builder) + `PanelMessages` declarations | `FB-01`, `FB-D03`, `FB-D05`, `FB-D06`, `FB-D08` | Offline Ruby unit tests cover valid submit, validation refusals, diagnostics attachment, timeout, network error, `mailto:` fallback, and zero Model-data leakage; `make ci` passes |
| `FB-03` | **Panel UI & narrow-width fit**: Lucide `message-square` glyph in `icons.js`; Feedback icon button in `.phc-app-tools` (`index.html`, `base.css` with updated `<= 500px` `.phc-tabs::after` reservation); Feedback dialog module (modal form, category pills, message, optional email, diagnostics opt-in + preview, collapsible "What gets sent" disclosure, sending/error/copy/`mailto:` states); refresh panel & runtime manifests | `FB-02`, approved mockup (`FB-D10`) | Deterministic JS tests, `tests/page_csp_test.js` (`connect-src 'none'` preserved), `tests/panel_messages_test.rb`, `tests/icons_test.js`, and `pane_fit.cjs` at `1280x800`, `420x732`, `360x520` all pass; `make ci` green |
| `FB-04` | **Secondary entry points, docs & native host acceptance**: `Extensions > PH-Composer > Send Feedback…` menu entry, Help & Diagnostics **Send feedback…** handoff (passing selected `incident`), docs pass (`docs/HELP.md`, `docs/SECURITY.md`, `context/TECH_STACK.md`), and real-host SketchUp acceptance (`FB01`–`FB06`) | `FB-03`, `FB-D04` | All native acceptance cases pass in a fresh SketchUp process; evidence recorded under `planning/native-acceptance/evidence/`; `make ci` and `make rbz-check` green |

### FB-02 submission size checks

Check the exact UTF-8 `SupportReport` capture against the 256 KiB attachment limit, including
its header. Check the final serialized JSON against the separate 320 KiB body limit before Ruby
starts the request. If the full capture or encoded payload does not fit, preserve the draft and
offer to submit without diagnostics. Keep previewed bytes intact. Test a near-limit JSON-lines
report paired with a multibyte message and verify that an accepted attachment matches its preview.

## Provisional native acceptance outline (`FB01`–`FB06`)

| Case | Verifies |
| --- | --- |
| `FB01` | Upper-right Feedback button opens dialog from any tab and with no Model active; layout clean at wide and narrow (`360x520`) sizes |
| `FB02` | End-to-end submission (category + message + optional email) delivers email to `phtools@bldgtyp.com` with `Reply-To` and non-PII context; SketchUp viewport stays responsive |
| `FB03` | Opt-in diagnostic log previews exact `SupportReport` bytes and arrives attached/formatted without Model names, paths, or tokens |
| `FB04` | Simulated endpoint failure / offline state preserves draft text in the open dialog and **Copy feedback** + **Open email app** both work |
| `FB05` | `Extensions > PH-Composer > Send Feedback…` works when the panel is closed |
| `FB06` | Help & Diagnostics **Send feedback…** passes an incident reference (`PHC-xxxxxx`) when opened from a failure notice |

## Worker hosting note

The Worker lives under [`services/feedback/`](../../../../services/feedback/) in this repository,
outside the packaged extension. Its configuration and tests travel with the wire contract in the
same PR. The SketchUp extension and the deployed Worker can be updated independently.
