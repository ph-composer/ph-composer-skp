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

PH-Composer is a free, open-source SketchUp extension for authoring Phius passive building models. The `.skp` file holds the geometry, definitions, and assignments. You can enter everything by hand or copy definitions from a library into the model. Export writes HBJSON and a companion report, and Export METr writes a `.metr.json` file beside them.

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
- **Preflight and export:** Run Export preflight, resolve blocking findings, and write HBJSON and a companion report, or a `.metr.json` file beside them.

## Install and status

> **Public alpha:** Tested only on macOS with SketchUp 2026. Windows and the SketchUp 2023 floor are not yet verified. An alpha build may not open models made with an earlier alpha; each release's notes list which earlier builds' models it opens. See [planning/STATUS.md](planning/STATUS.md) for current feature and platform acceptance.

1. Download the newest build from [`ph_composer.rbz`](https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz) (every published build is listed under [GitHub Releases](https://github.com/ph-composer/ph-composer-skp/releases)).
2. In SketchUp, open **Extensions > Extension Manager**, choose **Install Extension**, pick the `.rbz`, and restart SketchUp.
3. To upgrade, uninstall the old build in Extension Manager, restart SketchUp, then install the new one. See [docs/HELP.md](docs/HELP.md) for installation and troubleshooting details.

PH-Composer is an authoring interface and does not run energy calculations itself. You still need a valid METr subscription license to run simulations in METr.

## Documentation

| Guide | Covers |
| --- | --- |
| [Modeling guide](docs/PRODUCT.md) | End-to-end workflow for Zones, Assemblies, Windows, Spaces, Programs, Mechanical, and Export |
| [Installation and troubleshooting](docs/HELP.md) | Installing, upgrading, and diagnosing SketchUp host issues |
| [Shading guide](docs/SHADING.md) | Tagging neighbors, fins, and overhangs as shading surfaces |
| [Rhino geometry handoff](docs/RHINO_HANDOFF.md) | Bringing Rhino Zone shells into SketchUp |
| [PH-Navigator catalog handoff](docs/PH_NAVIGATOR_CATALOG_HANDOFF.md) | Reusing a PH-Navigator project catalog as editable local definitions |
| [Agent access](docs/AGENT_ACCESS.md) | Connecting local scripts and coding agents through explicit grants |
| [Ruby API quickstart](docs/API_QUICKSTART.md) | Scripting PH-Composer through its public Ruby API |
| [Library provider guide](docs/LIBRARY_PROVIDER_EXAMPLE.md) | Registering a third-party SketchUp Library provider |
| [Full documentation index](docs/.index.md) | Complete index of user, scripting, and contributor docs |

## Contribute and extend

- **Codebase and architecture:** Start with the [development guide](docs/DEVELOPMENT.md) and the [engineering context](context/.index.md). Coding agents start at [AGENTS.md](AGENTS.md).
- **Design system and brand:** Panel tokens, kit-part guidelines, and the Open Floorplan brand kit live in [`ph-composer-design-system`](https://github.com/ph-composer/ph-composer-design-system) ([live gallery](https://ph-composer.com/ph-composer-design-system/)).
- **Third-party extensions:** Use [`ph-composer-library-provider-example`](https://github.com/ph-composer/ph-composer-library-provider-example) as a starting point for registering a custom Library provider.
- **Contributions and security:** Sign off every commit under the [Developer Certificate of Origin](docs/DCO.md). Report suspected vulnerabilities through the [security policy](docs/SECURITY.md), or reach out at [phtools@bldgtyp.com](mailto:phtools@bldgtyp.com).

## License and independence

PH-Composer is licensed under [AGPL-3.0-or-later](LICENSE). See [Licensing](docs/LICENSING.md) for third-party components, library data, and contributions. The **PH-Composer** name and **Open Floorplan** mark are reserved for official releases (see the [trademark policy](https://github.com/ph-composer/ph-composer-design-system/blob/main/design-system/brand.md#4-name-and-trademark-policy)).

Started by [BLDGTYP, LLC](https://www.bldgtyp.com). Independent of Phius, C3RRO, and PH-Tools.
