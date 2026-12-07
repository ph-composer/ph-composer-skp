# METr export: status

DATE: 2026-12-04
STATUS: Complete 2026-12-05, archived. DM-11 (g) decided by Ed: leave as is
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#666](https://github.com/ph-composer/ph-composer-skp/issues/666)

## State

Complete 2026-12-05. S1 released upstream in PHX 1.60.0; S2 to S6 merged to main, with the post-cap review
fixes in #673; S7's host and METr consumer acceptance pass on the installed `851e875b`
([evidence](../../native-acceptance/evidence/metr-export-2026-12-05.md)). Issue #666 closed 2026-12-05. DM-11 (g): Ed decided an HBJSON-only export leaves an existing METr file
beside it as is. Open: the follow-ups below.

Deferred by Ed on 2026-09-20. Carried out of Phase 1 as its own packet on 2026-09-30 so the
A15 row has an owner after the Phase 1 packet is archived.

## Next step

Ed scheduled the packet on 2026-12-04 and the scoping interview is under way. Re-scoped against
the features now on main: Spaces (Phase 3a) supply floor area and iCFA, so Q2 is answered by the
existing No Spaces finding; Phase 4's Site section writes a Climate only when it is complete with
peak loads, which satisfies D9, so Q4 reduces to how METr export treats a Model with no complete
Climate. The interview closed the same day with DM-01 to DM-07 in [DECISIONS.md](DECISIONS.md). The
[stage plan](PLAN.md) (S1 to S7; the first stage, Part A of PH-Tools/PHX#157, shipped in PHX 1.60.0) and the clickable [mockup](mockups/README.md)
are drafted for Ed's review. Ed authorized implementation on 2026-12-04: "implement the entire ... metr-export on a new branch. use the pr-loop skill to manage the review. Approved to merge on green-CI and all PR reviewer comments addressed."
PLAN's "For Ed" agents question was not answered, so its default (agents share the METr export) stands as
DM-09 until Ed vetoes it. S5 wired the exporter into the export task and its report (DM-11); S6 gave the Export
tab its Export METr button, findings, stage text and failure block (DM-12). S7 ran on 2026-12-05 and every case passed.

## Stages

| Stage | State | Evidence |
| --- | --- | --- |
| S1 | Released upstream | PHX 1.60.0, PH-Tools/PHX#180 |
| S2 | Merged to main ([#668](https://github.com/ph-composer/ph-composer-skp/pull/668)) | Below, "S2 evidence" |
| S3 | Merged to main ([#669](https://github.com/ph-composer/ph-composer-skp/pull/669)) | Below, "S3 evidence" |
| S4 | Merged to main ([#670](https://github.com/ph-composer/ph-composer-skp/pull/670)); post-cap review fixes in [#673](https://github.com/ph-composer/ph-composer-skp/pull/673) | Below, "S4 evidence" |
| S5 | Merged to main ([#671](https://github.com/ph-composer/ph-composer-skp/pull/671)) | Below, "S5 evidence"; native rows MX01 to MX06 run in S7 |
| S6 | Merged to main ([#672](https://github.com/ph-composer/ph-composer-skp/pull/672)); post-cap review fixes in [#673](https://github.com/ph-composer/ph-composer-skp/pull/673) | Below, "S6 evidence"; native rows MXT1 to MXT5 run in S7 |
| S7 | Complete | Below, "S7 evidence" |

## S2 evidence

- **PHX 1.61.1, not PLAN's 1.60.0.** A departure. PyPI released 1.61.1 after 1.60.0 (PH-Tools/PHX#182, a
  bare model when honeybee-ph is not importable; #185, a live model converted to metres). Its declared
  dependencies equal 1.60.0's: honeybee-core, honeybee-energy, honeybee-ph 1.33.68 or later, pydantic 2 and
  PH-units; `xlwings`, `openpyxl` and `lxml` are extras. Wheel `phx-1.61.1-py3-none-any.whl`, 483,043 bytes,
  SHA-256 `ac72c628…df8cf141`, GPL-3.0-or-later, matching PyPI's published digest.
- **No new transitive wheel.** Every PHX requirement but pydantic already ships. pydantic is imported only by
  PHX's PHPP localization and WUFI-XML import modules, in 1.60.0 and 1.61.1 alike. With pydantic installed
  (`uv run --group phx`), importing `PHX.from_HBJSON` and `PHX.to_METr_JSON` in a fresh process loaded none of
  `xlwings`, `openpyxl`, `lxml`, `rich`, `pydantic` or `numpy`.
- **Parity.** The B1 synthetic two-Room HBJSON (SHA-256 `9acfba4b…fec206ab`, unchanged from B1) converted
  natively (CPython 3.11.13, the nine shipped wheels with `--no-deps`) and in the shipped Pyodide 0.24.1 core in
  Chromium 88 (Python 3.11.3, cross-origin isolated, no console output), with the B1 runner's wheel list moved to
  honeybee-ph 1.33.68 and PHX 1.61.1. Run back to back, the two METr files were byte-identical, SHA-256
  `6f2942e3…20df86d2`, 55,916 bytes. A first pair run a minute apart differed only in `projD.date` minute, the
  `datetime.now()` stamp B1 also recorded. In that run, Pyodide: boot 1,829 ms, wheels 245 ms, first import and
  conversion 1,541 ms, warm conversion 31 ms with output identical to the first.
- **Payload.** `make runtime-check`: 242 assets, 9 wheels, 23,767,025 bytes, under the 24,000,000-byte target
  and the 30,000,000-byte `installed_ceiling_bytes` (23,283,319 bytes before). `make runtime-pin-check`: 9 wheels
  agree, PHX through the `phx` dependency group, which `pins_check` now reads.
- **Gate.** `make ci` passed. Its RBZ check, the one that reads `installed_ceiling_bytes`: 891 files, 28,636,203
  bytes installed, under the 30,000,000-byte ceiling and within 2,500,000 bytes of the 27,987,931-byte baseline.
- **PHX round trips on 1.61.1.** `uv run --group phx pytest tests/python -k phx_round_trip`: 30 passed. The
  whole Python suite with the group: 531 passed, 1 skipped.
- **Shipped runtime page.** `uv run tools/runtime/browser_check.py --translation`: PASS in Chromium 88, cold boot
  2,193 ms. Its export translation goes through the page's manifest-driven installer, which now fetches and
  extracts all nine wheels, and matched the native translation. Nothing imports PHX there yet; S3 wires that.
- **PHPP option labels in the wheel (review).** PHX ships `PHX/PHPP/phpp_localization/*.json`, which carry PHPP
  drop-down labels its PHPP writer matches. The folder is identical in 1.60.0 and 1.61.1, so it is part of the
  unmodified public wheel DM-06 chose, not of the 1.61.1 departure. For Ed: whether that wheel ships as is, or
  PHX publishes a METr build without the PHPP tables (an upstream change).

## S3 evidence

- **PHX names.** The three functions PLAN names exist unchanged in the 1.61.1 wheel:
  `read_HBJSON_file.convert_hbjson_dict_to_hb_model`, `create_project.convert_hb_model_to_PhxProject`,
  `metr_builder.generate_metr_json_text`.
- **Tests.** `uv run --group phx pytest tests/python/test_metr_exporter.py`: 11 passed. Without the group, 7
  passed and the 4 PHX conversions skip. The stage failures are real PHX failures found by running them: a
  `{"type": "Model"}` HBJSON fails at `read_hbjson` (`KeyError`); the Windows section fixture with one
  Aperture cut to three vertices fails at `build_project` (`InvalidRectangularFaceError`), subject
  `{"kind": "Window", "name": "Synthetic opening 0"}`; deleting `metr_schemas._PhxProject` fails at
  `write_metr` (`NoMETrSchemaFoundError`); the Site fixture converts and parses as JSON. Whole Python suite with
  the group: 554 passed, 1 skipped.
- **Shipped runtime page.** `uv run tools/runtime/browser_check.py --translation`: PASS in Chromium 88, cold
  boot 2,320 ms, new check `metr_export` true. The page translated the synthetic export with `exporter: "metr"`
  and returned a 48,540-byte METr file beside the result; in the page, `versions()` read
  `PHX 1.61.1, honeybee-ph 1.33.68`; `stack_not_loaded` stayed true, so registering the exporter loads no PHX at
  package import. `make runtime-manifest`: 243 assets, 9 wheels, 23,777,258 bytes.
- **Departures.** The failure subject comes from traceback frames only, not the exception's arguments: PHX's
  `KeyError('identifier')` from a missing field read as an item named "identifier". The exporter's file crosses
  to the host as `content_base64`, since `ExporterOutput.content` is bytes. A runtime without PHX fails at
  `read_hbjson` with its own sentence. No public operation changed: `export.start` and the Ruby task are S5's,
  so no API bump.
- **Not run.** Host and METr consumer acceptance (S7).

## S4 evidence

- **The three quantity losses, run on PHX 1.61.1 and honeybee-ph 1.33.68.** Each reference extraction went
  through the translation, the canonical HBJSON and S3's `metr_exporter.convert`, and the METr JSON was read
  back (`s4_repro.py`, output `repro_raw.txt`, in the stage's scratch evidence). Pinned by
  `tests/python/test_metr_quantity_phx_round_trip.py` (`uv run --group phx`: 3 passed).
  - Ducts, **no loss**: the ducting fixture's ERV-2 exhaust run of quantity 2 is two HBJSON elements and two METr
    `lVentDuct` rows, `Exhaust air 1` and `Exhaust air 1 (2 of 2)`, each `lDuct` 1.5, `quantity` 1. The 3.0 m run
    reaches METr whole. A departure: no duct warning (DM-10).
  - Fans, **reproduced**: F-1, a kitchen hood of quantity 2 at 250 m3/h, is one `lExhVent` row, `ExhVfR` 250.0,
    with no quantity key; its Power's `lSuppDev` row keeps `quantity` 2. Warning
    `mechanical.fan_quantity_not_in_metr`: one exhaust device per Building Segment, each with one Fan's flow (Codex reproduced two devices for two Segments).
  - Thermal bridges, **reproduced**: Balcony 1, 4.0 m at quantity 2, is one `lTbZ` row, `lengthTbZ` 4.0, with no
    quantity key. PHX's merge key includes the bridge's name and run names differ, so no run is merged: the warning
    `thermal_bridge.quantity_not_in_metr` covers every run whose quantity is not 1, fractions included (the
    quantity is any number above 0), without PLAN's "no other bridge to merge with" clause.
- **Findings.** `space.zone_without_spaces` carries `blocks: ["metr"]` (no duplicate finding). The climate
  preflight gives one METr-blocking row whenever the Site section writes no climate: the left-out reason's
  `climate.site_not_set` or `climate.incomplete`, or the new METr-only `climate.missing`. Shape and departures
  in DM-10; API 1.119.
- **Tests.** Ruby: `climate_export_test` (14 runs), `thermal_bridge_export_test` (12), `mechanical_fan_export_test`
  (9), `spaces_zone_airflows_test` (6), `export_preflight_test` (6), `export_tasks_test` focused run, 0 failures.
  JS: `panel_app_test.js` 75 pass.
- **Gate.** `make ci` on the first commit (70790c58): Ruby 3795 runs, 0 failures, 1 skip; JS 1293 pass, 0 fail;
  Python 558 passed, 1 skipped; RBZ verified, 892 files, 28,654,201 bytes installed.
- **Review.** Sonnet read-through before the gate: a missed `panel_test.rb` assertion (fixed), compact counts
  include METr-only rows (documented), a blocked run's METr warning (skipped). Codex gpt-6.2-sol on #670, three
  findings, all fixed: a METr-only row setting `blocks_export` is now an internal error at the preflight
  boundary; the panel's request and last-export lists leave METr-only rows out; the Fan wording says one
  exhaust device per Building Segment. Second Codex cycle, six findings: fixed, a Space that leaves export
  inside a left-out Zone no longer counts for the Zone it names; a Fan whose served Zones have no Spaces gets no
  quantity warning; a hidden METr-only row no longer hides an HBJSON finding of the same cause; PLAN's S6 line says
  the findings and wording come from S4. Owed, not fixed: a Space with no Volume (zero area) beside a valid one
  makes PHX 1.61.1 raise `ZeroDivisionError` while the HBJSON publishes (Codex reproduction); S5's failure
  report covers it, and whether it should block METr is for S5. The Ruby schema's exporter-name pattern is
  narrower than the Python registry's; S5, which gives Ruby the exporter names, aligns them. The cycle-2 fix
  commit is not Codex-reviewed (two-cycle cap).
- **Not run.** No host case; the panel's METr findings are S6's.

## S5 evidence

- **The export task.** `start_export` and the panel's `export.start` take `exporter: "metr"` (API 1.120). The Save
  dialog asks for `name.metr.json`; the HBJSON and report take its stem. After `checking` the task enters
  `converting` while the runtime page runs PHX and answers `runtime.exported`; the METr file is staged, the pair
  committed, then the staged file renamed into place. A failed conversion writes the pair and ends
  `export.exporter_failed`; Cancel while converting writes nothing. The report gains a METr section. Choices in
  DM-11.
- **S4 carry-overs.** Zero floor area: reproduced on PHX 1.61.1 through the Space section and `metr_exporter.convert`
  (`zero_area_repro.txt` in the stage's scratch evidence): a Space with no Volume, and one whose only Volume has no
  Floor Segment, each beside a valid Space, publish the HBJSON and fail `build_project` with `ZeroDivisionError`; a
  Space with one empty Volume beside a floored one converts (49,693 bytes). The Spaces preflight now gives those rows
  `blocks: ["metr"]` (DM-11 c). Exporter names: one rule in Python (`Exporter` refuses another name at
  registration), the host and the preflight schema; `tests/python/test_exporter_declarations.py` keeps the host's
  declarations equal to `composition.EXPORTERS`.
- **Agent grant.** The approved destination is an HBJSON path; the METr file is derived from it as the report is, so
  no other name is reachable. `export_preflight(location:, exporter: "metr")` reports one state over the three files,
  and `start_export` compares the same state, so an earlier METr file alone still needs `replace` and that state.
- **Tests.** Ruby: `export_tasks_test` 51 runs (11 new: three files with one stem, failed conversion, cancel while
  converting, staged-before-pair and rename failure, METr file in the destination state, a METr blocker, unreadable
  answers, unknown exporter, stale staged file, METr-only warning placement, an agent's trio review), 0 failures;
  `panel_test` 3 new (Save name and the one question, suffix added and non-macOS question, METr blocker and unknown
  exporter before any dialog); `spaces_export_test` 1 new (floorless Spaces). JS: `runtime_page_test.js` 13 pass
  (two new). Python with `--group phx`: 560 passed, 1 skipped (`python_phx.txt`).
- **Shipped runtime page.** `uv run tools/runtime/browser_check.py --translation`: PASS in Chromium 88,
  `metr_export` true, the METr answer arriving as its own `runtime.exported` message, `PHX 1.61.1, honeybee-ph
  1.33.68`, 48,540 bytes (`browser_check.txt`). `make runtime-manifest`: 243 assets, 9 wheels, 23,779,375 bytes.
- **Gate.** `make ci` on the stage commit: Ruby 3813 runs, 0 failures, 1 skip; JS 1296 pass, 0 fail; Python 560
  passed, 1 skipped; RBZ verified, 896 files, 28,684,495 bytes installed (`make_ci.txt`).
- **Review.** A Sonnet read-through before the gate found eleven items; fixed: the report's METr line no longer
  claims a write it cannot know of, the receipt hashes the verified staged bytes and a failed rename alone means
  not written, a failed stage removes its file, a finished task drops the METr bytes, revoke summaries count
  every completed export, stale staged files are matched by name and cleared only when a run writes, failure
  text is capped at 500 characters, a second answer or a late translation message is ignored, the page's
  conversion failures stay its own message. Left: an HBJSON-only export beside a METr file leaves it (DM-11 g).
  Codex gpt-6-astra on #671, two findings, both fixed in 2a79b34d: a complete answer without string
  `content_base64` is a failed conversion; the METr section renders after staging, so a file that could not be
  written is reported as not written. Second cycle on 2a79b34d: no findings, approve.
- **Owed to S7** (the [host recipe](host-recipe.md), cases M1 to M6): both buttons' files (Export METr writes
  the trio, Export HBJSON beside it leaves the METr file), the replace question on macOS, a forced METr failure
  leaving the new pair and the earlier METr file, and Cancel during `converting`. Not run in S5.

## S6 evidence

- **The Export tab.** The header holds the title; Export HBJSON… (primary) and one button per declared exporter sit
  in a centred row under the readiness line, or under the attached Before exporting METr list, with the reason mark
  beside a blocked one; Cancel export takes the row while a run goes. METr findings are listed under Before exporting
  METr and Worth checking for METr, a METr blocker no longer under Worth checking. The converting stage reads
  "Converting to METr…". A run ending `export.exporter_failed` or `export.exporter_not_written` shows the host's
  sentence in a red block; a failed conversion adds Copy details and Details, from the failure read whole in fragments
  (`export_status` part `exporter`, API 1.121). The report is read when the user opens Last export report. A task with
  an exporter names it, so a reopened tab still says Converting to METr…. The panel's preflight answer names the
  exporters. Choices and departures in DM-12; the actions row is recorded in the UI polish skill's patterns.
- **Locate for a Zone with no Spaces.** `ph_composer.zones.faces.locate` takes `zones` in place of `faces` (API
  1.121); `space.zone_without_spaces` carries it over every occurrence of its Zone. The Sonnet read-through found the
  first version, up to 500 Face references per row, walked the Model per Zone on each preflight and sent Face lists to
  the panel; the Zone form reads the Faces on the click.
- **Tests.** Ruby: `classify_tool_test` (Locate by Zones, both or neither refused), `spaces_zone_airflows_test` (the
  row's Locate, a copied Zone's occurrences), `panel_test` (exporters in the preflight answer, a report read passed
  through). JS: `panel_app_test.js` 82 pass, five new (METr blocker with its reason and headings, HBJSON blocker,
  Converting to METr with only Cancel, failure with the report read in fragments and the copied text, an unreadable
  report copying the outcome's stage and subject).
- **Browser.** `tools/ui-preview/export_checks.cjs` on the shipped page at the three `PANEL_SIZES`: PASS (Export METr
  disabled with its reason and Export HBJSON enabled, headings, Converting to METr with only Cancel, the failure
  sentence, the report in two fragments, Copy details read back from the clipboard, no sideways scroll).
  `preview_checks.cjs` and `panel_policy_checks.cjs` PASS after the button rename. `make ui-gallery` (rich fixture)
  captured for design review; screenshots compared with the mockup PNGs (`blocked`, `converting`, `failed`).
- **Gate.** `make ci`: Ruby suites 3885 runs, 0 failures, 1 skip; JS 1301 pass, 0 fail; Python 560 passed, 1
  skipped; RBZ verified, 896 files, 28,702,651 bytes installed. `make runtime-manifest`: 243 assets, 9 wheels.
- **Review.** Sonnet read-through before the gate: the Locate's Face lists (now Zones), Copy details stuck disabled
  (now falls back to the outcome's facts), unbounded report reads (capped), Details state, copied text untested; all
  fixed. Codex gpt-6.2-sol on #672, nine findings. Fixed: Locate by Zones counts Zone references; the report is read
  only when opened and Copy details reads the failure as its own part, so a large report no longer drops the
  traceback; repairs moved after the blocker lists, so the METr list stays attached; a METr blocker keeps its list and
  reason mark while the HBJSON is blocked; a task names its exporter, so a reopened tab says Converting to METr; the
  no-Spaces Locate names at most 500 occurrences; the host recipe starts M5 and T3 from the panel. Declined: naming the
  written files and warning count in the success line (the host's sentence and the report already give them; a
  follow-up if Ed wants the mockup's line). Gate after the fixes: `make ci`, Ruby suites 3886 runs, 0 failures, 1
  skip; JS 1301 pass; Python 560 passed, 1 skipped; RBZ verified, 28,704,206 bytes installed.
- **Second Codex cycle** on fc901152, six findings. Fixed after the two-cycle cap, so the fix commit is not
  Codex-reviewed: a run whose pair write failed no longer offers its retained report (it said Export complete); a
  finding that blocks one exporter still warns about another; the browser check asserts each control of the actions
  row beside the last at every panel size. Declined: Copy details copying the report's whole section (the outcome's
  sentence already holds the message and file; DM-12 c), the success line (as above), and a "Locate first 500" hint
  for a Zone copied more than 500 times.
- **Design System.** Re-synced the private PH-Composer Design System from this branch before merge (version
  1796450155-9bd5): bundle.css takes the current shell.css; the ExportReadiness guideline and preview show the
  title-only header, exporter blockers and the actions row. Tokens unchanged.
- **Owed to S7.** Cases T1 to T5 in the [host recipe](host-recipe.md), which also moves M1 to M4 to the button.

## S7 evidence

- **Host.** SketchUp 26.1.188 on macOS with `main` at `851e875b` installed, on the synthetic fixture
  `metr-s5.skp` (`9a0e8f78…`). MX01 to MX06 (the host recipe's M1 to M6) and MXT1 to MXT5 (T1 to T5) pass
  ([evidence](../../native-acceptance/evidence/metr-export-2026-12-05.md)). Ledger rows for MX01 to MX06 and MXT2 to MXT4, recorded after the sitting through
  `acceptance_ledger.py record`; MXT1 and MXT5 have none, since nothing ties them to a process's session.
- **METr.** Both files import in METr v1.98/2.75 (DM-07): the synthetic fixture with its Zone, iCFA, volume,
  four Assemblies and climate as exported, and one real project export (private, `_private/`) with its Zone,
  iCFA, volume, Assemblies named as authored, ducts and recirculation as exported. The owed rows' results are
  in the table below.
- **Follow-ups**, none blocking, each filed as an issue on 2026-12-05:
  - The climate arrives in METr as "User defined": PHX does not carry the station name. [#674](https://github.com/ph-composer/ph-composer-skp/issues/674)
  - METr's assembly Assignment reads "Outer wall" for every Assembly. [#675](https://github.com/ph-composer/ph-composer-skp/issues/675)
  - Copy details prints "Subject: Zone Zone A" when a Zone's name starts with "Zone". [#676](https://github.com/ph-composer/ph-composer-skp/issues/676)
  - METr's "Calculation method individual pipes" is blank (see the Piping calculation method row). [#677](https://github.com/ph-composer/ph-composer-skp/issues/677), closed 2026-12-06
  - Rows neither model exercised: thermal-bridge quantity, pipe tree and diameter enum, shared items, fans
    and pumps, cooling over 200 kW. [#678](https://github.com/ph-composer/ph-composer-skp/issues/678)

## Owed checks from other packets

- **Thermal-bridge quantity (thermal bridges F18, D3b-08), reproduced in the METr JSON on PHX 1.61.1 (S4).**
  HBJSON carries each thermal bridge's `quantity` as authored (Phase 3b P3b-08). A lone bridge of 4.0 m at
  quantity 2 is one METr row of `lengthTbZ` 4.0 with no quantity ("S4 evidence"); the preflight warns. Not
  exercised at S7: neither model has a bridge of quantity other than 1, so what METr shows stays open.

### From Phase 7, mechanical (handed over 2026-11-25)

Phase 7 proves what PHX 1.59.4 builds from its HBJSON by a round trip per export stage (its D4-25); the METr
file and its import are this packet's. Owner of every row: this packet, when Ed schedules it; a row naming an
upstream library also needs that library's maintainer. Sources are under
[phase-07-mechanical](../phase-07-mechanical/README.md).

| Row | What the HBJSON carries | What to check in METr | Source | In METr (S7, 2026-12-05) |
| --- | --- | --- | --- | --- |
| Duct list and `lassVU` | Each (Ventilator, Zone) ventilation system carries the Ventilator's supply and exhaust duct elements with their geometry, shape, sizes and insulation; a shared Ventilator's Rooms carry equal identifiers | METr's model-level duct list: one row per run with its length, direction, shape, sizes, insulation and reflective flag, and `lassVU` naming its ventilator device once, for one Ventilator on one Zone and for one on several | erv-ducting PRD, "What honeybee-ph and METr take"; P4-14e evidence | Pass on the real project: each run's row and its ventilator as exported. A ventilator on several Zones not exercised |
| Pipe tree and diameter enum | Each Hot Water System's trunks with their branches and twigs, a trunk's multiplier and demand recirculation, and a Pipe Type's diameter in mm, one of METr's eight nominal sizes (3/8 in to 2 in) | The trunk, branch and twig hierarchy in `lTruncW` with each trunk's `cUoF` and `drecW`; PHX snaps a run's length-weighted diameter to the nearest enum entry, so check a mixed run and each of the eight sizes | hot-water-piping PRD, "What honeybee-ph and METr take"; P4-13a, P4-13d evidence | Not exercised: neither model has distribution piping |
| Recirculation heat loss coefficient | Recirculation elements with diameter and insulation; PH-Composer shows no coefficient | The length-weighted coefficient PHX computes, the temperature and hours, and the "all pipes insulated" flag METr reads | hot-water-piping PRD; phases/p4-13-hot-water-piping.md, "Inferred in planning" | Pass on the real project: length, coefficient, temperature and hours as exported. The insulated flag not read |
| Distribution pipe temperature and hours | Trunk, branch and twig segments at honeybee-ph's 60 °C and 24 h | Whether METr reads these or only the recirculation values | phases/p4-13-hot-water-piping.md, "Inferred in planning" | Not exercised: no distribution trunks; the recirculation's temperature and hours read as above |
| Shared item | One object per (item, served Zone) pair under the item's identifier (D4-01); PHX makes one device per Building Segment's Variant, and the heat pump blend is per Segment | What METr shows for one Ventilator, Hot Water System, heater, pump or fan serving several Zones of one Segment: one row, and which Zones it names; and for one serving Zones in two Segments (`mechanical.item_across_segments`): one device in each Variant, under the same identifier | DECISIONS D4-01, F13; the round trips listed in the P4-15 evidence | Not exercised: neither model shares an item across Zones or Segments |
| Duct quantity has no carrier | A duct run of quantity N exports as N identical duct elements, copies 2 to N suffixed `-k`; neither honeybee-ph 1.33.68 nor PHX 1.59.4 carries a duct quantity | METr lists N rows of quantity 1, not one row of quantity N. Reproduced in the METr JSON on PHX 1.61.1 (S4): two `lVentDuct` rows of quantity 1 at full length, nothing lost, so no preflight warning (DM-10). What METr shows on import, and Ed's decision on the export shape, stay owed (P4-15 evidence, "For Ed") | P4-14e evidence, "Recorded at implementation" | Not exercised: neither model has a run of quantity other than 1 |
| Fans and pumps, through Spaces | A Fan's exhaust ventilator carries its quantity and a linked supportive device takes it too; Pumps are supportive devices; both are written on every served Room | PHX reads both through a Room's Spaces, so `lExhVent` and `lSuppDev` hold nothing from a Room with no Spaces; and PHX 1.59.4 drops the exhaust ventilator's quantity (a kitchen hood of 3 gave a device of 1), so METr sees one exhaust device per Fan record. Reproduced on PHX 1.61.1 (S4): one `lExhVent` row at one Fan's flow with no quantity, `lSuppDev` keeping the quantity; the preflight warns. Upstream: PH-Tools/PHX | P4-11 evidence, "Departures and choices" | Not exercised: neither model has a fan or pump |
| Re-export not byte-identical | Noted in P4-13d's review, not reproduced: two Python processes give canonical HBJSON differing in `team` identifiers, `bldg_segments` and list order | Compare a METr file from a re-export by content, not bytes; the hot water systems and piping were identical in P4-13d's comparison | P4-13d evidence, "Review" | Not compared: one export of each model |
| Cooling over 200 kW | One blended heat pump per Building Segment, unsplit (D4-29); PHX splits it only for WUFI-Passive | That METr takes one system over 200 kW with no cap, as D4-29 assumed | DECISIONS F40, D4-29 | Not exercised: no heat pump |
| Piping calculation method | Each System's method is written as honeybee-ph's method object ([honeybee_ph#135](https://github.com/PH-Tools/honeybee_ph/issues/135), closed; #686). PHX 1.61.9 writes METr `cmpW` 1 or 3 and never the floor method 4 ([PH-Tools/PHX#187](https://github.com/PH-Tools/PHX/issues/187)) | Which method METr receives and which methods read the drawn tree | DECISIONS F14, D4-12; P4-06 evidence | Blank on the real project on 2026-12-05 (PHX 1.61.1, `cmpW` 4). On 2026-12-06 (PHX 1.61.9, `cmpW` 3) METr shows "Hot water piping calculator (unit method)": [evidence](../../native-acceptance/evidence/metr-piping-method-2026-12-06.md); #677 closed |

## Blockers

None. Part A of PH-Tools/PHX#157 (DM-06) shipped in PHX 1.60.0; S2 pins 1.61.1, its successor.

## Verification

Each stage's offline and browser checks are under its evidence section; host and METr consumer acceptance under
"S7 evidence". B1 conversion evidence is prior art.

## Ledger

| Date | Event |
| --- | --- |
| 2026-09-20 | Ed deferred METr exporter development and consumer acceptance. |
| 2026-09-30 | Packet created from Phase 1 acceptance row A15. |
| 2026-10-26 | Thermal bridges P3b-08: the PHX quantity observation (F18) recorded here as unreproduced. |
| 2026-11-25 | Phase 7 P4-15: the mechanical METr rows handed over ("From Phase 7, mechanical"), ten rows, owner this packet. |
| 2026-12-04 | Ed scheduled the packet; scoping interview held, DM-01 to DM-07 recorded. |
| 2026-12-04 | Stage plan and mockup drafted for review. |
| 2026-12-04 | Ed confirmed the mockup after DM-08. Implementation not yet authorized. |
| 2026-12-04 | Ed authorized implementation through the pr-loop, merging on green CI with every review comment addressed. Issue #666 filed. The agents question stays at the plan default (DM-09). |
| 2026-12-04 | S2 implemented on branch: PHX 1.61.1 in the runtime manifest, `pins_check` reads the `phx` group. |
| 2026-12-04 | S3 implemented on branch: the METr exporter registered, `ExporterFailure`, and the runtime entry runs a requested exporter beside the result. |
| 2026-12-04 | S4 implemented on branch: preflight findings name the exporters they block or are about; the METr blockers and the two reproduced quantity warnings. |
| 2026-12-04 | S5 implemented on branch: `exporter` on the export task, the `converting` stage, the METr file staged and placed beside the pair, the report's METr section; a floorless Space blocks METr; one exporter name rule. |
| 2026-12-05 | S6 implemented on branch: the Export tab's Export METr button, METr headings, Converting to METr, the failure block with Copy details, the report read in fragments; the Faces Locate takes Zones. |
| 2026-12-05 | Post-cap Codex review of the S4 and S6 commits: a Space drawn inside a left-out Zone no longer also reads as exporting beside the Zone it names; the excluded-Space, pair-write-failure, METr-file-not-written and actions-row checks now go through the public paths. The nil-Spaces Fan fallback stays as designed. |
| 2026-12-05 | S2 to S6 and the post-cap fixes merged to main (#668 to #673). |
| 2026-12-05 | S7: host cases MX01 to MX06 and MXT1 to MXT5 pass on `851e875b`; both METr files import in METr. Complete; archived to `planning/archive/metr-export/`. DM-11 (g) open for Ed; #666 left open for Ed. |
| 2026-12-05 | Ed decided DM-11 (g): an HBJSON-only export leaves an existing METr file as is. #666 closed. |
