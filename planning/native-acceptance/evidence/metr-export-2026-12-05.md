# METr export host and consumer acceptance

December 5, 2026. [Issue #666](https://github.com/ph-composer/ph-composer-skp/issues/666), stage S7 of
[METr export](../../archive/metr-export/README.md). Cases from its [host recipe](../../archive/metr-export/host-recipe.md).

## Host

SketchUp 26.1.188 on macOS, Ruby 3.2.2. Installed `main` at `851e875b` by `make install`: build
`f86d3a36d8e0`, all 896 RBZ entries matched, RBZ SHA-256
`cc8d012e1776bfc3c779498c08842b2d148aea1c2759d5d25f981e21a7675612`. The RBZ hash, the installed
`build.json` and the Ruby version were read at closeout from the same installation, which the sitting left
in place. Session ids for the ledger rows come from the extension's diagnostic log, matched to the sitting's
processes by launch and export-run times: MX01 to MX05, MXT2 to MXT4 in one process, MX06 in the next.
MXT1 and MXT5 export nothing and cannot be tied to a process, so they pass here with no ledger row. No case
was begun with `acceptance_case.py`: the rows were recorded afterwards through `acceptance_ledger.py record`.

The fixture is synthetic: `metr-s5.skp`, SHA-256 prefix `9a0e8f78`, unchanged after every restore. Two Zones
in one Building Segment share one wall (Zone A 5 x 4 x 3 m, Zone B 4 x 4 x 3 m); three Assemblies cover all 12
Faces; Space A (14.96 m²) and Space B (11.56 m²) each have one floored Volume; the site is 40.78, -73.97, 40 m
with a complete climate from the nearest station. The METr preflight answered ready. It was built through
public operations, with geometry and floor outlines as labelled native setup.

The panel was about 1080 x 680 for M1 to M6 and T1 to T4, and 420 x 732 for T5. Files were saved to a
scratch folder and kept privately.

## Cases

| Case | Result | Observation |
| --- | --- | --- |
| MX01 (M1) | Pass | The Save sheet was titled Export METr with the name `metr-s5.metr.json`. The METr file, HBJSON and report were written, and no `.ph-composer-export-` file was left. The tab read "Last export: METr file, HBJSON and Export report created." The report's METr section said Converted, by PHX 1.61.1 and honeybee-ph 1.33.68. The tab showed "Converting to METr…" during the run |
| MX02 (M2) | Pass | Export HBJSON to the same stem changed the HBJSON and report hashes. The METr file's SHA-256 was unchanged |
| MX03 (M3) | Pass | After Replace in the macOS Save sheet, one SketchUp question, "Replace the existing METr file, HBJSON and Export report?", listed the three files with No and Yes. No: "Export cancelled. Nothing was written.", all three hashes unchanged. Yes: all three replaced |
| MX04 (M4) | Pass | With the pair deleted and only the METr file left, Export METr and Replace in the Save sheet asked no second question; the run wrote the three files |
| MX05 (M5) | Pass | Forced failure armed by a development `prepend` on `ExporterRun#received`. The tab's red block read "METr conversion failed: Forced failure for the S5 host case. The HBJSON and Export report were written; any previous METr file is unchanged." The HBJSON and report were new and the METr file kept its prior hash. The report held stage `build_project` and the forced message. `host_bridge.py diagnostics` held no part of it. Restored by quitting and relaunching; a fresh normal METr export completed |
| MX06 (M6) | Pass | Hold armed by a development `prepend` making `Task#converted` a no-op. Cancel export while held: "Export cancelled. Nothing was written.", all three hashes equal to those taken before, the runtime window closed. Restored by quitting and relaunching |
| MXT1 (T1) | Pass | Space B deleted in one operation. The header held the title only; the line read "Ready to export HBJSON. Finish 1 thing before exporting METr."; Zone B's row had Locate; Export HBJSON was enabled and Export METr disabled with the amber mark, titled "Why Export METr is unavailable". Locate moved the camera target to Zone B's centre and outlined its Faces. Undo with the viewport focused restored Space B and the tab returned to "Ready to export." |
| MXT2 (T2) | Pass | During MX01 the line read "Converting to METr…" and only Cancel export showed |
| MXT3 (T3) | Pass | During MX05: the red block; Copy details put the sentence, "Stage: build_project", "Subject: Zone Zone A" and the detail on the clipboard; Details showed the same lines. Last export report was not opened in a browser; the report file was read instead |
| MXT4 (T4) | Pass | After MX01: "Last export: METr file, HBJSON and Export report created." |
| MXT5 (T5) | Pass | At 420 x 732 the blocked and failure states both fit with no sideways scroll; the actions row wrapped inside the pane |

Observations, not failures:

- "Subject: Zone Zone A" repeats the word when a Zone's name starts with "Zone": the kind and the name both print.
- Edit > Undo is disabled while the panel window has focus, as SketchUp does; focus the viewport first.
- The macOS Save sheet opened on the last folder another Model had used.

## METr consumer acceptance

METr v1.98/2.75 at metr.c3rro.com in the app's built-in browser, units IP (SI values below are METr's own
conversions). Ed signed in. Files were loaded through Project > Locally > Load; the built-in browser
auto-cancels the page's replace-project confirmation, which was overridden in the page to return OK.

### Synthetic fixture

`metr-s5.metr.json` (SHA-256 prefix `f6f98cc3`) imports.

| Check | In METr |
| --- | --- |
| Zone | One case "Building", Zone 1 "Building": the two Rooms merged |
| iCFA | 285.459 ft² = 26.52 m², Space A plus Space B |
| Volume | Net 2,341.362 ft³ = 66.30 m³; gross 3,813.984 ft³ = 108.0 m³ |
| Assemblies | 4: Synthetic wall, slab, roof and wall (reversed); 11 materials |
| Wall U-value | 0.029023 Btu/hr ft² °F = 0.1648 W/m²K with surface films; the file's U-value without films is 0.1695 |
| Climate | Latitude 40.78, longitude -73.97, 131.234 ft = 40 m, zone 4A, summer swing 14.04 °F = 7.8 K, wind 17.553 ft/s = 5.35 m/s. Name "User defined" |
| METr check | One message: Room 1-Space A not assigned to mechanical ventilation (the fixture has no ventilator) |

Every assembly's Assignment read "Outer wall". Envelope areas, the omitted Surface pair and identifiers were
not read in METr.

### One real project export

One real project export (private, `_private/`) imports. Its METr check gave one message, the inconsistent
shading factors METr reports after importing a model with shading.

| Check | In METr |
| --- | --- |
| Zone | Pass: one Zone, named as authored |
| iCFA | Pass: equal to the exported file |
| Volume | Pass: net volume equal to the exported file |
| Assemblies named as authored | Pass: the first six rows read in METr's virtualised list, of 18 in the file |
| Ducts | Pass: the supply and exhaust runs, each one row of quantity 1 with its shape, length, size, insulation and reflective flag, both assigned to the project's ventilator |
| Recirculation | Pass: length, heat loss coefficient, temperature and hours equal to the exported file |

METr's "Calculation method individual pipes" was blank.

### Not exercised

Neither model has a thermal bridge of quantity other than 1, distribution piping (pipe tree and diameter
enum), an item shared across Zones or Building Segments, fans or pumps, or cooling over 200 kW.
