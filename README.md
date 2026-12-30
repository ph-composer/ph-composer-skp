<p>
  <a href="https://ph-composer.com">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/ph-composer/ph-composer-design-system/main/design-system/assets/lockups/lockup-sketchup-horizontal-dark@2x.png" />
      <source media="(prefers-color-scheme: light)" srcset="https://raw.githubusercontent.com/ph-composer/ph-composer-design-system/main/design-system/assets/lockups/lockup-sketchup-horizontal@2x.png" />
      <img alt="PH-Composer for SketchUp" src="https://raw.githubusercontent.com/ph-composer/ph-composer-design-system/main/design-system/assets/lockups/lockup-sketchup-horizontal@2x.png" width="260" />
    </picture>
  </a>
</p>

# PH-Composer for SketchUp

PH-Composer is a free, open-source SketchUp extension for authoring Phius passive building models. The `.skp` file holds the geometry, definitions, and assignments. You can enter everything by hand or copy definitions from a library into the model. Export writes HBJSON and a companion report, Export METr writes a `.metr.json` file beside them, and Export WUFI-Passive writes a `.wufi.xml` file.

[Website](https://ph-composer.com) ·
[Download latest alpha (.rbz)](https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz) ·
[Releases](https://github.com/ph-composer/ph-composer-skp/releases) ·
[Documentation](docs/.index.md) ·
[Issues](https://github.com/ph-composer/ph-composer-skp/issues)

<p>
  <a href="https://ph-composer.com">
    <img src="https://raw.githubusercontent.com/ph-composer/ph-composer.github.io/main/public/img/screenshots/zones-overview.webp" alt="PH-Composer Zones panel beside SketchUp 2026 showing a multi-level building coloured by surface type" width="100%" />
  </a>
</p>

## What you can model

- **Envelope and geometry:** Group envelope geometry into Zones, classify Faces, solve adjacencies, and assign opaque Assemblies and Window Types.
- **Assemblies and windows:** Build layered opaque Assemblies from Materials with live U-value readouts, and define multi-sash Window Types with glazing, frames, and installed psi-values.
- **Thermal bridges and shading:** Assign psi-values to edges, review thermal bridge runs in the Schedule, and tag neighbor buildings, fins, and overhangs as Shading surfaces.
- **Spaces, climate, and programs:** Add Spaces, mark iCFA, enter ventilation rates, configure Climate and site settings, and assign Programs, Dwellings, Equipment Sets, and Building Segments.
- **Mechanical systems:** Model mechanical equipment, hot water piping, and ERV ducting in the same `.skp` file.
- **Preflight and export:** Run Export preflight, resolve blocking findings, and write HBJSON and a companion report, or a `.metr.json` or `.wufi.xml` file beside them.

## Install and status

> **Public alpha:** Tested on macOS with SketchUp 2026 and 2027 only. Back up your `.skp` file before opening it in an alpha build. Models saved with one alpha may fail to open in another. Check the release notes for model compatibility and [project status](planning/STATUS.md) for platform verification.

<!-- supported-versions -->
| PH-Composer | SketchUp | Computer | Mac |
| --- | --- | --- | --- |
| [Newest release](https://github.com/ph-composer/ph-composer-skp/releases/latest) | 2026 and 2027 | macOS. Windows is not tested | Apple silicon. Intel is not tested |
<!-- /supported-versions -->

1. Download [`ph_composer.rbz`](https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz). In Terminal, run `shasum -a 256 ph_composer.rbz` from the download folder and compare the result with the SHA-256 in the [matching release notes](https://github.com/ph-composer/ph-composer-skp/releases). Install only if they match.
2. In SketchUp, open **Extensions > Extension Manager**, choose **Install Extension**, and select the `.rbz`. Alpha packages are unsigned by Trimble. If your policy blocks the extension, choose **Approve Unidentified Extensions** in Extension Manager settings, restart SketchUp, and approve PH-Composer. See [installation help](docs/HELP.md).
3. To upgrade, uninstall the old build in Extension Manager, restart SketchUp, then install the new one.

PH-Composer authors models. Simulation and compliance verification take place outside the extension. Run simulations in METr with a valid subscription, or in WUFI-Passive for projects already in certification with it, and use the applicable code or Phius certification process to verify compliance. You are responsible for checking the HBJSON, `.metr.json` or `.wufi.xml`, and companion report before using them for design, code compliance, or Phius certification. PH-Composer is provided "AS IS," without warranty. See [LICENSE](LICENSE), sections 15 and 16.

## Documentation

| Guide | Covers |
| --- | --- |
| [Modeling guide](docs/PRODUCT.md) | End-to-end workflow for Zones, Assemblies, Windows, Spaces, Programs, Mechanical, and Export |
| [Installation and troubleshooting](docs/HELP.md) | Installing, upgrading, and diagnosing SketchUp host issues |
| [Shading guide](docs/SHADING.md) | Tagging neighbors, fins, and overhangs as shading surfaces |
| [Rhino geometry handoff](docs/RHINO_HANDOFF.md) | Bringing Rhino Zone shells into SketchUp |
| [Import from PH-Navigator](docs/PH_NAVIGATOR_IMPORT.md) | Bringing a PH-Navigator project's Assemblies and windows into a Model, and its later changes |
| [Privacy and data handling](docs/PRIVACY.md) | Data stored locally and sent by optional services |
| [Agent access](docs/AGENT_ACCESS.md) | Connecting local scripts and coding agents through explicit grants |
| [Ruby API quickstart](docs/API_QUICKSTART.md) | Scripting PH-Composer through its public Ruby API |
| [Library provider guide](docs/LIBRARY_PROVIDER_EXAMPLE.md) | Registering a third-party SketchUp Library provider |
| [Full documentation index](docs/.index.md) | Complete index of user, scripting, and contributor docs |

## Contribute and extend

- **Find something to work on:** Planned features and known bugs are [GitHub issues](https://github.com/ph-composer/ph-composer-skp/issues). Most planned features link their plan and the code to start from. Comment on the issue before you start.
- **Codebase and architecture:** Start with the [development guide](docs/DEVELOPMENT.md) and the [engineering context](context/.index.md). Coding agents start at [AGENTS.md](AGENTS.md).
- **Design system and brand:** Panel tokens, kit-part guidelines, and the Open Floorplan brand kit live in [`ph-composer-design-system`](https://github.com/ph-composer/ph-composer-design-system) ([live gallery](https://ph-composer.com/ph-composer-design-system/)).
- **Third-party extensions:** Use [`ph-composer-library-provider-example`](https://github.com/ph-composer/ph-composer-library-provider-example) as a starting point for registering a custom Library provider.
- **Contributions and security:** Sign off every commit under the [Developer Certificate of Origin](docs/DCO.md). Report suspected vulnerabilities through the [security policy](docs/SECURITY.md), or reach out at [phtools@bldgtyp.com](mailto:phtools@bldgtyp.com).

### Repository layout

Only `src/` ships inside `dist/ph_composer.rbz`.

| Path | Role |
| --- | --- |
| [`src/`](src/ph_composer.rb) | **Ships in `.rbz`**: SketchUp Ruby extension, HtmlDialog panel JS/CSS, Python HBJSON translation, and vendored Pyodide/wheels (`src/ph_composer/vendor/`) |
| [`services/feedback/`](services/feedback/README.md) | Companion Cloudflare Worker (`feedback.bldgtyp.com`) for in-app feedback (deployed separately) |
| [`starter-library/`](starter-library/README.md) | Optional CC0 starter `materials.json` for Library setup (never bundled in `.rbz`) |
| [`tests/`](tests/README.md) | Offline Ruby, JavaScript, and Python suites, golden fixtures, and SketchUp/DOM test doubles |
| [`sig/`](sig/README.md) · [`types/`](types/README.md) | Dev-only Ruby RBS signatures ([`Steepfile`](Steepfile)) and JS ambient declarations ([`tsconfig.json`](tsconfig.json)) |
| [`tools/`](tools/.index.md) | Build/release scripts, CI linters, standalone browser [UI preview](tools/ui-preview/.index.md), SketchUp [host kit](tools/hostkit/.index.md), and contributor examples |
| [`docs/`](docs/.index.md) · [`context/`](context/.index.md) | User/scripting guides (`docs/`) and engineering contracts and measured host behavior (`context/`) |
| [`planning/`](planning/README.md) | Roadmap, the detailed plans behind the open issues, native-acceptance ledger, and archive |
| [`vendor/`](vendor/README.md) | Local gitignored Bundler cache (`vendor/bundle/`) for dev-only Ruby linters |

## License and independence

PH-Composer is licensed under [AGPL-3.0-or-later](LICENSE). See [Licensing](docs/LICENSING.md) for third-party components, library data, and contributions. The **PH-Composer** name and **Open Floorplan** mark are reserved for official releases (see the [trademark policy](https://github.com/ph-composer/ph-composer-design-system/blob/main/design-system/brand.md#4-name-and-trademark-policy)).

Started by [BLDGTYP, LLC](https://www.bldgtyp.com). Independent of Phius, C3RRO, PH-Tools, and Trimble. SketchUp is a trademark of Trimble Inc. PH-Composer is neither endorsed nor sponsored by Trimble.
