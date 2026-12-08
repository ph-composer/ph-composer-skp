## Install

Download `ph_composer.rbz` from this page. In Terminal, run `shasum -a 256 ph_composer.rbz` from the download folder and compare the result with the SHA-256 under Build below. Install only if they match.

Open **Extensions > Extension Manager**, choose **Install Extension**, and select the `.rbz`. Alpha packages are unsigned by Trimble. If SketchUp blocks PH-Composer, select **Approve Unidentified Extensions** in Extension Manager settings, restart SketchUp, and approve PH-Composer. See [SketchUp's loading policy guide](https://help.sketchup.com/en/extensions-loading-policy).

## Upgrade

To upgrade, uninstall the PH-Composer build you have in Extension Manager. Restart SketchUp, then install the new build.

## Tested on

Tested only on macOS with SketchUp 2026. Host check on SketchUp 2026 build FILL IN BEFORE PUBLISHING. Windows and other SketchUp versions are not yet verified.

## Model compatibility

Back up your `.skp` file before opening it in this alpha. Check compatibility on a copy before working with a model saved in another alpha. PH-Composer reports records it cannot read and leaves them as they are.

## Design and certification use

PH-Composer authors models. Simulation and compliance verification take place outside the extension. Use a simulation tool to run simulations and the applicable code or Phius certification process to verify compliance. You are responsible for verifying HBJSON, `.metr.json`, and companion reports before relying on them for design, code compliance, or Phius certification. PH-Composer is provided "AS IS," without warranty, under [LICENSE](https://github.com/ph-composer/ph-composer-skp/blob/main/LICENSE), sections 15 and 16.

## Build

- Version: `${version}`
- Build: `${build}`
- Commit: `${commit}`
- SHA-256 of `ph_composer.rbz`: `${sha256}`

Help & Diagnostics shows your installed version and build.
