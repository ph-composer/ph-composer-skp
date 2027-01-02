# PH-Composer help

Open this guide from Help & Diagnostics. The offline copy ships with your build.

## SketchUp compatibility

Tested only on macOS with SketchUp 2026 and 2027. Windows and other SketchUp versions are not yet
verified. Use Help & Diagnostics to check the version and platform of the running host.

PH-Composer needs SketchUp 2026 or newer. In an older SketchUp it does not load, and a message says so. The
last release built for SketchUp 2023 to 2025 is 0.2.0a5, at
https://github.com/ph-composer/ph-composer-skp/releases/tag/v0.2.0a5. It was never tested in those versions.

In a SketchUp newer than the tested ones PH-Composer loads, and Help & Diagnostics says that the version is
not tested.

## Installing and updating

PH-Composer is in alpha. Download the newest build from
https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz and read
its release notes at https://github.com/ph-composer/ph-composer-skp/releases/latest. Every
published build is listed at https://github.com/ph-composer/ph-composer-skp/releases.

Before installing, run `shasum -a 256 ph_composer.rbz` in Terminal from the download folder.
Compare the result with the SHA-256 in the matching GitHub release notes. Install only if they
match.

In SketchUp, open Extensions > Extension Manager, choose Install Extension, and select the
`.rbz` file. Alpha packages are unsigned by Trimble. If SketchUp blocks PH-Composer, open
Extension Manager settings and set the loading policy to Approve Unidentified Extensions.
Restart SketchUp and approve PH-Composer. For the available policies, see
https://help.sketchup.com/en/extensions-loading-policy.

To upgrade, uninstall the PH-Composer build you have in Extension Manager. Restart SketchUp, then
install the new build. Help & Diagnostics shows your installed version and build. If a build was
installed over an older one without uninstalling it first, Help & Diagnostics lists the files the older
build left behind; PH-Composer does not load them.

To see whether a newer build is published, choose Check for updates in Help & Diagnostics. It asks
https://ph-composer.com/latest.json once and answers in the window: you have the newest build, a newer
build is available (with Download and Release notes), a newer build needs a later SketchUp than yours, or
it could not check (with a link to the releases page). When the newer build needs a later SketchUp, keep the
build you have. The request includes normal network metadata such as your IP address and
SketchUp's User-Agent. The installed PH-Composer version is compared on your computer. PH-Composer
checks only when you ask.

Back up your `.skp` file before opening it in an alpha build. An alpha build may not open models
made with an earlier alpha. Check the release notes for model compatibility. If PH-Composer
cannot read a record, it reports the problem and leaves the record as it is.

## Typing a measurement in SketchUp

Two tools read SketchUp's Measurements box. Start typing with the tool active; you do not need to click in
the box. Press Return to apply the value.

- Place Window: a length alone, such as `900mm` or `3' 6"`, sets the sill. A length and the word edge, such as
  `300mm edge` or `12" edge`, sets how far the anchor sits from the nearest edge of the Face.
- Set Height: a length alone sets the height. In a Space with several Volumes, click the Volume first.

Start each value with a number. SketchUp can read a letter typed first as a tool shortcut and end the tool.

## Checking the result of an edit

After 20 seconds without a reply, the panel offers Check status. It asks for the original
request's result and refreshes the panel.

- "PH-Composer did not receive that change": nothing was written. Repeat the edit if needed.
- "PH-Composer can no longer tell whether that change was applied": inspect the model first.

For a non-edit request, Stop waiting clears the wait. Check the result before repeating the request.

## When Export stops

If the runtime takes about 30 seconds to start or stops responding for five minutes, Export ends
before writing files. Try Export again. If it keeps stopping, save a support report.

## Messages you may see

- `request.not_received`: PH-Composer did not receive the change. Nothing was written.
- `request.outcome_unavailable`: the result is unknown. Check the model.
- `operation.rollback_unverified`: the change failed and rollback could not be confirmed.
  Check the model before continuing.
- `runtime.boot_timeout` or `runtime.unresponsive`: the runtime failed to start or stopped
  responding. Nothing was written.
- `runtime.conformance_failed`: HBJSON failed the final check. Nothing was written.

If a message offers Get help and shows a reference such as PHC-3FA9C1, include the reference
in your report.

## Fixing settings

In Help & Diagnostics, open More actions and choose Reset display preferences to restore the
default units, dimension formats, table views and Colour-by mode. To recover a panel that has
stopped drawing, choose Reopen panel. Apply any edits you want to keep before reopening.

Use the Libraries screen to reset unreadable library setup.

Climate data folders are changed in Climate Data on This Computer, from the Climate tab or the Setup
view. Reset display preferences leaves them alone. When the screen says "The climate data settings
cannot be read", the settings file is left as it is and nothing in it is changed; see Getting help
below.

Excluded SketchUp tags are stored in each Model under Setup > This Model, not on this computer.
Reset display preferences leaves them alone. Removing a tag or folder from the list in Setup does not
delete the tag or folder in SketchUp.

## Getting help

### Send feedback

Choose Feedback in the upper right of the PH-Composer panel or Extensions > PH-Composer > Send Feedback.
Enter your message and, if you want a reply, include an email address. Open Details included with your feedback
to see the build and host details that travel with your message. Use Preview to review the diagnostic
report before choosing to attach it.

If the service is unavailable, your draft stays open. Choose Try again, Copy feedback, or Open email app.
If you open Help & Diagnostics using Get help on a failure, Send feedback carries that incident reference
into the form. If you already have a draft, you can keep writing with the new reference.

### Share a support report

Open any SketchUp document, then choose Extensions > PH-Composer > Help and Diagnostics.
You can also open it from the bottom of the panel.

1. Choose Copy diagnostics or Save support report. Review the preview before sharing.
2. Choose Report a problem to open a public GitHub issue. Share the report and steps to
   reproduce the problem with a synthetic model.

Clear diagnostic history removes the local log. Keep any reports you need before clearing it.
If Help & Diagnostics cannot open, its fallback message shows the version, build and log folder.

## If SketchUp crashes

Follow the SketchUp crash reporter's instructions at
https://help.sketchup.com/en/sketchup/reporting-errors-bugsplat. Keep the crash details.
After restarting, open Help & Diagnostics and save a report. Include both in your issue.

## If PH-Composer does not load

Reinstall the `.rbz` and restart SketchUp. If loading still fails, report the version you
installed and check `PH-Composer/logs` inside SketchUp's support folder.
