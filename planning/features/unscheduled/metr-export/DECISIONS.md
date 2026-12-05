# METr export: decisions

DATE: 2026-12-04
STATUS: Interview closed 2026-12-04 (DM-01 to DM-08); DM-09 is a plan default awaiting Ed's veto
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#666](https://github.com/ph-composer/ph-composer-skp/issues/666)

Decisions from the scoping interview begun 2026-12-04. Ids `DM-nn`. Each row says whether it is a
UI or a code-structure decision.

| Id | Kind | Decision | Reason |
| --- | --- | --- | --- |
| DM-01 | UI | The Export tab gets a separate **Export METr** button beside the HBJSON export button. Both run the same export task; METr runs the registered METr exporter on the HBJSON the run produces | Ed, 2026-12-04, over a checkbox or a format picker |
| DM-02 | UI | Export METr writes three files side by side: the HBJSON, its report and the METr JSON. The HBJSON is the one the METr file was built from | Ed, 2026-12-04. Keeps a traceable source for every METr file and keeps D2's valid pair when METr fails |
| DM-03 | UI | The Save dialog asks for `name.metr.json`; `name.hbjson` and its report are written beside it with the same stem. One replace question covers all three files. Answers validation-and-export Q6 and this packet's Q1, subject to METr's import picker accepting the name at consumer acceptance | Ed, 2026-12-04. `.metr.json` tells the METr file from the HBJSON in a folder |
| DM-04 | UI and code | The METr exporter runs PHX in three named stages: read HBJSON, build the PHX project, write METr JSON. A failure shows one plain sentence in the panel naming the stage and, when the exception identifies it, the Zone, Assembly or item; it says the HBJSON and report were written and any previous METr file is unchanged. The Export report gains a METr section with the full traceback and the PHX version, and the panel offers Copy details | Ed, 2026-12-04. PHX's METr path raises raw `KeyError`/`AttributeError`; the wrapper owns the user-facing message, the report keeps the evidence |
| DM-05 | UI | Export METr has its own preflight on top of the HBJSON checks. Blocking: a Zone with no Spaces (names the Zone) and no complete Climate (points to the Site pane, D9). Warnings naming each affected item: the PHX quantity losses for ducts, exhaust fans and lone thermal bridges. HBJSON export is unaffected by these findings | Ed, 2026-12-04. Answers Q2 and Q4: a METr file with zero floor area or no peak loads is not useful; the quantity losses are upstream and cannot be fixed by the user |
| DM-06 | Code | The first stage is upstream: Part A of PH-Tools/PHX#157, which moves `xlwings`, `openpyxl` and `lxml` to PHX extras and removes `rich`. `pydantic` stays in PHX's base dependency list, because PHX's PHPP and WUFI-import packages import it and `honeybee-core` already requires it. A PHX test runs the HBJSON-to-METr conversion in a child process and asserts it loads none of `xlwings`, `openpyxl`, `lxml`, `rich` or `pydantic`. Released as PHX 1.60.0 (PH-Tools/PHX#180); S2 pins its successor 1.61.1, which declares the same dependencies (STATUS, "S2 evidence"). The released wheel is pinned in the vendor manifest beside the eight translation wheels and ships unmodified, with its normal dependency metadata. The runtime unzips the manifest's wheels onto `sys.path` and never resolves that metadata, so `pydantic` staying a PHX requirement adds nothing to the payload; it matters only to an ordinary `pip install PHX` | Ed, 2026-12-04, over shipping PHX 1.59.4 with `--no-deps`. Supersedes B1 disposition condition 1. Corrected 2026-12-04 from PHX's own scoping: this row first said five libraries, `rich` and `pydantic` included, move to extras |
| DM-07 | Process | Consumer acceptance runs in the app's built-in browser: Ed signs in to METr once; Claude imports the synthetic fixture and one real project export (kept in `_private/`), reads back the values and records them against STATUS's owed-checks table. Ed's only step is the sign-in | Ed, 2026-12-04, over Ed importing in Vivaldi or synthetic-only acceptance |
| DM-08 | UI | The Export page header holds the title only. Export HBJSON… (primary) and Export METr… sit side by side, centred, directly under the readiness line; when METr findings block, under the attached Before exporting METr list, with the amber reason mark beside Export METr. While a run is going, Cancel export takes their place | Ed, 2026-12-04, from the mockup. Resolves the one-labeled-primary-per-header conflict DM-01 raised |
| DM-09 | Code | Agents get the same METr export as the panel: the agent `export.start` takes the same `exporter` option (PLAN S5). Provisional: this is the plan's default for its "For Ed" agents question, which Ed did not answer before authorizing implementation. It stands unless Ed vetoes it; a veto makes METr panel-only before S5 merges | Left at the plan default 2026-12-04 when Ed authorized the packet without answering the question |

## Answered open questions

| PRD # | Answer |
| --- | --- |
| Q1 | DM-03 |
| Q2 | DM-05: Spaces are required; a Zone without them blocks Export METr |
| Q3 | Re-scoped 2026-12-04: every section PH-Composer writes to HBJSON today goes through PHX; there is no METr-specific section subset |
| Q4 | DM-05: no complete Climate blocks Export METr (D9, satisfied by Phase 4's Site section) |
