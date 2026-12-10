# 0.2.0a5 release check

DATE: 2026-12-10 (New York)
STATUS: Published. Bridge-free host check and permanent-download check passed.

| Item | Value |
| --- | --- |
| Tag and commit | `v0.2.0a5` on `2b4cf1fc7b26217d86f2b68ed84b304471736b32`, version bump [PR #737](https://github.com/ph-composer/ph-composer-skp/pull/737) |
| Release workflow | [Run 48582988455](https://github.com/ph-composer/ph-composer-skp/actions/runs/48582988455), succeeded |
| Asset | `ph_composer.rbz` |
| Build | `d018196dab09` |
| SHA-256 | `0b27272adae22139c41b21224b7a7240558e4ca6a8856c2b5c1c2ff4cc14cd76` |
| Published | `2026-12-10T15:47:06Z`, latest release. [Release notes](https://github.com/ph-composer/ph-composer-skp/releases/tag/v0.2.0a5) |

## SketchUp host check

1. Quit SketchUp (no documents open), moved the installed PH-Composer and the development bridge out of
   Plugins and removed the bridge state file. Opened a fresh copy of the synthetic two-Zone fixture from the
   0.2.0a1 check; Extensions showed no PH-Composer.
2. Downloaded the draft asset. Its SHA-256, its `build.json` build `d018196dab09` and commit `2b4cf1fc7b26`
   matched the run's notes. Installed it through Extension Manager (Ed chose the file in the Open panel).
   `acceptance_run.py package` matched all 902 RBZ entries with no mismatches or extras.
3. Restarted SketchUp with the bridge absent. Help & Diagnostics showed `PH-Composer 0.2.0a5 · Build
   d018196dab09` and SketchUp `26.1.188` on macOS as Supported. The Extensions menu showed the 10-entry
   PH-Composer menu. The panel opened and showed both Zones.
4. **Export HBJSON** from the panel wrote the HBJSON Model and the HTML Export report. The parsed HBJSON
   held two Rooms, 12 Faces and one reciprocal pair of Surface Faces. A first attempt with the name typed
   without `.hbjson` was refused with "The export destination must end in .hbjson." The fixture's checksum
   was unchanged after SketchUp quit. Reinstalled the development bridge afterward.

## Publication check

The tag still named the built commit, the draft held only `ph_composer.rbz`, and a new download matched
the host-checked SHA-256 before publication. After `gh release edit --draft=false --latest` the
[permanent download link](https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz)
returned the same SHA-256.

The [Pages deployment](https://github.com/ph-composer/ph-composer.github.io/actions/runs/48584698359)
succeeded. The live [update feed](https://ph-composer.com/latest.json) returned schema `1`, version
`0.2.0a5`, and the publication timestamp shown above.
