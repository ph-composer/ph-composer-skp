# METr export: stage plan

DATE: 2026-12-04
STATUS: Complete 2026-12-05, archived: S1 released upstream, S2 to S6 merged to main (#668 to #673), S7 accepted ([evidence](../../native-acceptance/evidence/metr-export-2026-12-05.md)). Implementation authorized 2026-12-04 (Ed: "implement the entire ... metr-export on a new branch. use the pr-loop skill to manage the review. Approved to merge on green-CI and all PR reviewer comments addressed."). Stage state is in [STATUS.md](STATUS.md).
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#666](https://github.com/ph-composer/ph-composer-skp/issues/666)

Built from [DECISIONS.md](DECISIONS.md) (DM-01 to DM-08) and the [mockup](mockups/README.md). Each
stage is one PR through the repository's stage brief, except S1, which lands in PH-Tools/PHX.

## What the code has today

- `Exporter`, `ExporterOutput`, `run_exporter` and `by_name` exist in
  `python/ph_composer_translation/exporters.py`, and `composition.py` declares `EXPORTERS = ()`.
  Nothing else reads `EXPORTERS`: the runtime entry, the coordinator and the panel's runtime never
  call an exporter. The seam is declared, not wired. S3 wires it.
- `export.start` takes `repairs` only. There is no format option and no exporter name on the task.
- The export task writes the HBJSON/report pair through `Export::ArtifactPair`, asks one replace
  question (`Workflow::REPLACE_QUESTION`) and has stages `queued`, `reading`, `translating`,
  `checking`, `writing`.
- Preflight findings carry `blocks_export`, which means "blocks the HBJSON export". There is no
  per-exporter blocking.
- `run_exporter` lets any exception from an exporter propagate.

## Stages

| Stage | Repo | Delivers | Depends on |
| --- | --- | --- | --- |
| S1 | PH-Tools/PHX | PHX#157 Part A, **done**: `xlwings`, `openpyxl` and `lxml` move to extras, `rich` is removed and `pydantic` stays in the base list; a test runs the HBJSON-to-METr conversion in a child process and asserts none of the five loaded; released as PHX 1.60.0 on 2026-12-04 (PH-Tools/PHX#180). The issue stays open for its Part B, which this packet does not need | none |
| S2 | ph-composer-skp | The released PHX wheel (1.61.1 at implementation, see STATUS) in `vendor/wheels/` and the runtime manifest; license row in `THIRD_PARTY_NOTICES.md`; payload re-measured against `installed_ceiling_bytes`; the `phx` dependency group pinned to the same version, and `pins_check` in `tools/runtime/vendor.py` taught to read that group (it compares shipped wheels with `[project].dependencies` only, so a shipped PHX would fail `make ci` as pinned by nothing); native and Pyodide conversion of a synthetic fixture compared, as B1 did | S1 |
| S3 | ph-composer-skp | The METr exporter and the wired seam (below) | S2 |
| S4 | ph-composer-skp | METr preflight findings (DM-05) | none; can run beside S2 and S3 |
| S5 | ph-composer-skp | The export task: exporter option, file naming, replace and failure policy, report section | S3, S4 |
| S6 | ph-composer-skp | The Export tab: Export METr button, METr findings, stage text, failure message, Copy details; browser checks | S5 |
| S7 | ph-composer-skp | Host acceptance in SketchUp, then consumer acceptance in METr (DM-07) against STATUS's owed-checks table | S6 |

### S3: the METr exporter

- `python/ph_composer_translation/metr_exporter.py` registers `Exporter(name="metr", format="METr
  JSON", suffix=".metr.json", run=...)` in `EXPORTERS`. Core orchestration names no exporter.
- `run` calls PHX in three named stages: `read_hbjson` (`read_HBJSON_file.convert_hbjson_dict_to_hb_model`),
  `build_project` (`create_project.convert_hb_model_to_PhxProject`) and `write_metr`
  (`metr_builder.generate_metr_json_text`).
- A failure raises one typed `ExporterFailure(stage, message, subject, detail)`: `stage` is the stage
  id, `message` the plain sentence, `subject` the Zone, Assembly or item when the traceback's frames or
  the exception's args identify one, and `detail` the formatted traceback with the PHX and
  honeybee-ph versions. Subject extraction is best effort; a failure without one still reads whole.
- `run_exporter` turns `ExporterFailure` into a failed `ExporterOutput` with the structured failure;
  any other exception becomes the same with stage `unknown`. An exporter can no longer fail the
  canonical pair.
- The runtime entry runs the requested exporter on the canonical HBJSON after translation, inside the
  same Pyodide session, and returns its output or failure beside the pair.
- Tests: one per stage failure (a malformed HBJSON, a Model PHX rejects, a forced schema miss), one
  for an unexpected exception, one success on the synthetic fixture with the output parsed as JSON.

### S4: METr preflight findings

- An exporter declares the findings that block it. Findings gain an optional `blocks` list of exporter
  names beside `blocks_export`; a finding with `blocks: ["metr"]` blocks Export METr and leaves
  Export HBJSON enabled.
- Blocking for METr (DM-05): a Zone with no Spaces (one finding per Zone, Locate and Open Spaces);
  no complete Climate (one finding, Open Site).
- Warnings for METr: duct runs with quantity above 1, Fans with quantity above 1, a single thermal
  bridge with quantity above 1. Each names the item and says METr will receive quantity 1.
- Each finding comes from the feature that owns the record, through its existing preflight
  contribution, not from a METr-specific scan of the Model.
- As implemented: DM-10 records the departures (an `exporters` list beside `blocks`, no duct warning, the
  thermal-bridge and Fan wording).

### S5: the export task

- `export.start` accepts `exporter: "metr"`. The Save dialog suggests `<model>.metr.json`; the HBJSON
  and report take the same stem beside it (DM-03). One replace question names all three files.
- New stage `converting` ("Converting to METr…") after `checking`.
- Write order: HBJSON and report through the existing pair, then the METr file through a temporary
  name renamed into place, so a failed or cancelled conversion leaves any prior METr file untouched (D2).
- The report gains a METr section: outcome, the PHX version, the warnings, and on failure the stage,
  subject and full detail (DM-04).
- Agent access: the agent `export.start` takes the same `exporter` option, so agents and the panel
  share one task. Confirm in review that the agent grant covers the third file.

### S6: the Export tab

The [mockup](mockups/README.md) is the specification, except for the METr findings themselves: which exist and
their wording come from S4 (DM-10; the mockup's duct warning has no finding). The page header keeps only its title; the
export actions move to a centred row under the readiness line (DM-08). If that departs from a shared
kit pattern, record the new pattern in the UI polish skill's `references/patterns.md`. Browser checks at `PANEL_SIZES` cover: Export
METr disabled with its reason while METr findings block, HBJSON still enabled; the running stage
text; the failure sentence and Copy details; findings grouped under their own headings.

### S7: acceptance

- SketchUp: the host cases for both buttons, the replace question, a forced METr failure leaving the
  pair and a prior METr file intact, and Cancel during `converting`.
- METr: Ed signs in once in the built-in browser; Claude imports the synthetic fixture and one real
  project export kept in `_private/`, and records each owed check in STATUS.

## For Ed

- **Agents.** S5 gives agents the same METr export. Say if METr should be panel-only. Unanswered at
  authorization, so the default stands as DM-09 until Ed vetoes it.
- **Issue intake.** Filed as [#666](https://github.com/ph-composer/ph-composer-skp/issues/666) on authorization.
