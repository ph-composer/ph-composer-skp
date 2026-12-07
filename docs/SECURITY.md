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

PH-Composer sends one request off your computer, and only when you choose Check for updates in
Help & Diagnostics: a plain request for https://ph-composer.com/latest.json, which names the newest
published build. PH-Composer adds no identifier, no model data, no installed version and no headers of
its own. SketchUp adds its standard browser headers, including a User-Agent that names SketchUp and
its version. The comparison with your build happens on your
computer. Nothing checks for updates automatically. The dialogs themselves reach no network.

## Response

The maintainers aim to acknowledge private reports within seven days. The next release records
the fix or the decision on a confirmed issue.
