# In-app feedback

DATE: 2026-12-05
STATUS: Scoped (decisions FB-D01 to FB-D10 confirmed 2026-12-05; awaiting clickable UI mockup and implementation authorization)
AUTHOR: Ed May, BLDGTYP
ISSUE: none (local planning draft)

Allow PH-Composer users to submit feedback, bug reports, and ideas directly from inside the app in a
few seconds, with no GitHub account and no local email client setup required.

## Read order

1. [PRD.md](PRD.md): goal, delivery-mechanism evaluation (email vs. relay vs. hosted services vs. messaging), typical in-app feedback patterns, UI/UX contract, privacy/security posture, and payload shape.
2. [DECISIONS.md](DECISIONS.md): confirmed product, UI, and infrastructure decisions (`FB-D01` to `FB-D10`), plus technical gates (`FB-G1`, `FB-G2`).
3. [PLAN.md](PLAN.md): staged implementation sequence (`FB-01` to `FB-04`) and acceptance outline, held until the clickable UI mockup (`FB-D10`) is reviewed and implementation is authorized.
4. [STATUS.md](STATUS.md): packet ledger, confirmed decisions summary, and next step.

## Scope

In:
- One-click upper-right header entry point in the PH-Composer panel (`.phc-app-tools`), plus secondary access when the panel is closed or from Help & Diagnostics.
- Compact in-app feedback dialog: comment text area, optional category selector, optional reply-to email, visible non-PII build/host/tab context, and opt-in sanitized diagnostic log attachment (reusing `SupportReport`).
- Decoupled outbound submission via Ruby (`Sketchup::Http::Request`) to a first-party Cloudflare Worker at `feedback.ph-composer.com/v1/submit` sending through Resend to `phtools@bldgtyp.com` by default, retargetable later without shipping a new `.rbz` (`FB-D01`, `FB-D02`, `FB-D07`).
- Offline/failure fallback that preserves the user's draft and offers Copy and `mailto:phtools@bldgtyp.com`.

Out:
- Passive telemetry, usage analytics, or automatic background uploads.
- Automatic viewport screenshots (privacy risk on client architectural models).
- In-app live chat, user accounts, or forced GitHub authentication.
- Public voting/roadmap portal inside SketchUp.
- Replacing Help & Diagnostics (`SupportDialog`), which remains the recovery, log-management, and public GitHub bug-reporting surface.
