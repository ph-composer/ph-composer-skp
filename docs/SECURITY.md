# Security policy

## Reporting a vulnerability

The project designates GitHub private vulnerability reporting. That option is currently disabled.
Check the repository's [Security page](https://github.com/ph-composer/ph-composer-skp/security)
for the private reporting option. Keep vulnerability details out of public issues.

Include the PH-Composer build from Help & Diagnostics, your SketchUp version and platform,
and the steps that demonstrate the problem. Say whether it involves an agent token or library.
Use a synthetic model and omit tokens and client data.

## Scope and supported builds

This policy covers the extension package, including its dialogs, local agent connection,
export runtime and approved file access. During the alpha the project supports the latest
release, the build at
https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz.
Fixes ship in the next alpha. Reports against a development build from `main` are also welcome.

## What PH-Composer sends

PH-Composer makes the following requests when you choose the corresponding action.

- **Check for updates** fetches the current published build from https://ph-composer.com/latest.json.
  The request has no identifier, model data, or installed build. SketchUp supplies its usual request
  headers, including a User-Agent with its version. PH-Composer compares the builds on your computer.
- **Send Feedback** submits your category, message, optional reply address, and the build and host
  details shown in **Details included with your feedback**. When available, those details include the
  active tab and selected incident reference. The diagnostic report is attached only when you opt in.
  PH-Composer does not collect model names, model data, or agent tokens for feedback. The relay at
  `feedback.bldgtyp.com` uses Resend to deliver the message to `phtools@bldgtyp.com`.

Ruby makes both requests through SketchUp. The dialogs have no direct network access.

## Response

The maintainers aim to acknowledge private reports within seven days. The next release records
the fix or the decision on a confirmed issue.
