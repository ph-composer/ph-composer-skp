# METr export: host recipe

DATE: 2026-12-05
STATUS: Run 2026-12-05 on `851e875b`: every case passes ([evidence](../../native-acceptance/evidence/metr-export-2026-12-05.md)).
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#666](https://github.com/ph-composer/ph-composer-skp/issues/666)

The export task cases S5 owes (STATUS, "S5 evidence", M1 to M6) and the Export tab cases S6 owes ("S6
evidence", T1 to T5). Run them on the installed build of the packet's final head, through the
[native acceptance skill](../../../.agents/skills/ph-composer-native-acceptance/SKILL.md) and
`tools/hostkit/acceptance_case.py begin`/`finish`. S6 adds the Export METr… button: run M1 to M6 by clicking it
in the panel, arming M5's and M6's faults through the bridge first. The bridge start below is for task-level checks
only: its task belongs to the bridge's caller, so the panel never shows it (`export_status`, polling and
`cancel_export` reuse that caller).

## Fixture

A synthetic Model in `_private/host/metr-export/`, saved under a stable name such as `metr-s5.skp`: two
Zones in one Building Segment, each with one Space with a floored Volume, one Assembly on every Face, a
complete Site climate (a station from the local Phius corpus, never committed). `export_preflight` with
`exporter: "metr"` and `compact: true` must answer `ready: true` before any case. Keep an empty folder
`_private/host/metr-export/out/` as the Save destination.

## Starting Export METr from the bridge

```sh
uv run tools/hostkit/host_bridge.py eval 'm = Sketchup.active_model; s = PhComposer::Sessions.for(m);
  c = PhComposer::API.connect(:session_id => s.id, :capabilities => %w[read model_write export]);
  PhComposer::Export::Workflow.start(s, :context => c, :exporter => "metr",
    :request => -> { { "sequence" => 1, "expected_revision" => s.revision } })'
```

The Save sheet opens: it must read **Export METr** with the name `metr-s5.metr.json`. Wait with
`host_bridge.py wait-for export_finished` on the task id the outcome names, then read `export_status`.

## Cases

| Case | Steps | Pass when |
| --- | --- | --- |
| M1 Three files | Export METr to the empty folder, Save | `metr-s5.metr.json`, `metr-s5.hbjson` and `metr-s5-export-report.html` exist; outcome `export.complete`, "METr file, HBJSON and Export report created."; the report's METr section says Converted and names PHX 1.61.1; no `.ph-composer-export-` file is left. The stages seen while polling include `converting` |
| M2 HBJSON beside | Export HBJSON… from the panel to the same folder and stem | Only the pair is replaced; the METr file's bytes are unchanged |
| M3 Replace question | Export METr again to `metr-s5.metr.json`; on macOS the Save sheet asks about the METr file, answer Replace | One more question, naming the three files, appears (the HBJSON and report exist). Answer Cancel: outcome `export.cancelled`, all three files unchanged (compare SHA-256 before and after). Repeat, answer Replace: all three replaced |
| M4 Replace with only the METr file | Delete the HBJSON and report, Export METr to the same name, Replace in the Save sheet | No second question; the run completes |
| M5 Forced METr failure | Arm the failure below, Export METr to the existing trio, Replace | Outcome `export.exporter_failed`, its message names the stage and says the HBJSON and Export report were written; the HBJSON and report are new; `metr-s5.metr.json` keeps its prior SHA-256; the report's METr section shows the stage, subject and detail; `host_bridge.py diagnostics` shows no failure message or detail. Restore, then confirm a fresh M1 |
| M6 Cancel during converting | Hold the conversion below, Export METr to the existing trio, poll until `stage` is `converting`, then `cancel_export` | Outcome `export.cancelled`; all three files keep their SHA-256; the runtime dialog closes. Release the hold, then confirm a fresh M1 |

## Development faults for M5 and M6

Both patch the loaded extension in memory only; quitting SketchUp removes them. Restore in the same sitting
and confirm a normal run afterwards.

```ruby
# M5: every conversion answer becomes a failure at build_project.
PhComposer::Export::ExporterRun.prepend(Module.new do
  def received(_document)
    super({ "name" => "metr", "state" => "failed", "failure" => {
      "stage" => "build_project", "message" => "Forced failure for the S5 host case.",
      "subject" => { "kind" => "Zone", "name" => "Zone A" }, "detail" => "forced" } })
  end
end)
# M6: hold the answer so the task stays in converting until cancelled.
PhComposer::Export::Task.prepend(Module.new { def converted(_payload); end })
```

Restore by quitting SketchUp (`host_bridge.py quit`) and relaunching the installed build; a `prepend` cannot be
undone in place.

## Export tab cases (S6)

Panel at 1280 x 800, then at 420 x 732. Capture by window id only.

| Case | Steps | Pass when |
| --- | --- | --- |
| T1 Blocked | Delete one Zone's Spaces (one Undo step to restore), open the Export tab | The page header holds the title only; the line reads "Ready to export HBJSON. Finish 1 thing before exporting METr."; the Zone's row is under it with **Locate**; Export HBJSON… is enabled, Export METr… disabled with the amber mark beside it, whose bubble names the list. **Locate** frames the Zone's Faces in the viewport and outlines them. Undo restores the Spaces and the tab returns to Ready to export |
| T2 Running | Export METr… on the fixture, Save | The status line passes through "Converting to METr…"; only Cancel export shows while it runs; the tab cannot be left |
| T3 Failure in the tab | During M5, started from the panel | The red block shows the outcome's sentence; Copy details becomes available once the report is read; pasting into TextEdit gives the sentence, the stage, the subject and the detail; Details shows the same lines; Last export report opens the report with its METr section |
| T4 Done | After M1 | "Last export: METr file, HBJSON and Export report created."; Last export report opens the report |
| T5 Narrow | T1 and T3 at 420 x 732 | No sideways scroll; the actions row wraps inside the pane |
