# Repeat PH-Navigator imports: decisions

DATE: 2026-12-16
STATUS: Taken for Ed under his go of 2026-12-16. Each row is open to his veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#791](https://github.com/ph-composer/ph-composer-skp/issues/791)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| RI-D1 | PH-Navigator comes in through the Library | Teaching the script to match and compare | The Library already matches by source, spots a changed source, replaces in place and keeps references. The script would be a second copy of all that |
| RI-D2 | Assemblies and Window Types become library kinds | Keeping them in the PH-Navigator reader | Each owner's adapter is the contract for this, and dependencies exist for Programs. Any library can then hold them, and PH-Composer can export them |
| RI-D3 | The PH-Navigator reader is its own small feature. It turns the project into an ordinary library file in memory | A library provider of its own; a case in the file reader; asking PH-Navigator to write the library format | A provider would need its own stored setup, picker and dialog row to do what the file provider does now. A format adds one function, and the core stays free of vendor names. If PH-Navigator writes the format one day, the feature is deleted |
| RI-D4 | The library id is a hash of the project number in the file | The number itself; the version id; the PH-Navigator project id | It must be the same in every version. The plain download has no project id. The id goes into library files the user exports and shares, and the number should not be readable there. It is a label, not a secret: a short number can be worked out from its hash. A salt would break matching between computers |
| RI-D5 | Match by source, then by name. Equal records found by name are linked by the import | Matching the old script's `user_data` | Name match is the Library's rule. The old script kept the PH-Navigator names, and it was used before any release |
| RI-D6 | Three states from three sets of values: here, library now, library at the last import | Comparing only here and library | Without the last import, an edit made here looks like a change in the library |
| RI-D7 | No default choice when both sides changed, or a name matches a different record | Keeping mine silently | Either default loses something the user would want to know about |
| RI-D8 | One choice per record | One per field | A record mixed from two sources matches neither, and shows as changed for ever |
| RI-D9 | A record deleted in PH-Navigator is listed and kept | Deleting it; offering to | It may be on Faces. Delete already handles replacement in each list |
| RI-D10 | One import, one Undo step, all or nothing | One step per record, as the script did | A half-finished import is the worst state to find later. The refusal names the record, so the user can leave it out |
| RI-D11 | The project's default installation is offered as the Model's default: ticked when the Model has none, otherwise unticked | Always setting it; never setting it | The issue asks for it. Replacing a default the user chose changes every Window that follows it |
| RI-D12 | Window Types still name the default product on each edge | Leaving those edges to follow the Model default | The Window would change if the Model's default is something else |
| RI-D13 | Warn whenever the depth in use is 0 | Null until typed; starting at 100 mm | Settings are saved whole, so a 0 in an existing Model may never have been typed. A made-up depth looks real. A window set flush with the wall gets a warning it does not need, which does not block |
| RI-D14 | A value the library does not supply is never compared or overwritten | Treating it as cleared | PH-Navigator has no install depth. Clearing the one typed here would be a silent loss |
| RI-D15 | Layers, segments and elements keep the ids the script gave them, worked out from PH-Navigator's ids | Matching by position | A layer added on the outside would shift every note by one. The same rule makes records from the script compare as equal |
| RI-D16 | An import follows each record owner's own rule for Building Versions | A new rule for imports | Lists are shared by every version. The planned rule that a record a Locked version uses is read-only (BV-45) is not in the code yet. When it lands in the owners' operations, imports get it with no change |
| RI-D17 | The script, its test and its page are removed in RI-06 | Keeping both | Two routes with different results. Pre-release, so nothing needs it |
| RI-D18 | Changed in RI-02 (2026-12-17): the `window_types` mapping checks the layout only. `Installs.validate` is not run in `map`; the PH-Navigator reader (RI-03) leaves out a row with a partly shared edge, as the PRD says | Running `Installs.validate` in `map`, as PLAN.md said | `map` also reads local Window Types and exports them. A stored Type may hold a partly shared edge (the export preflight reports `window_type.partial_shared_edge`), so one such Type would have refused every Window Type copy and every library export of the Model |
| RI-D19 | Added in RI-02: a Layer-Segment's and an element's fields are all required in a wire row, as a stored part holds them; only `user_data` is left out | Defaults for missing part fields | A copied record's source snapshot is the row as it was and must pass the kind's snapshot schema. The Assembly's snapshot schema takes the library's own Layer, Layer-Segment and Material ids |
| RI-D20 | Added in RI-02: `is_default` is in the shipped example file. A product file without it still loads, with the `library.row_optional_absent` note every missing optional field gives | Leaving `is_default` out of that note | One rule for every optional field. The Library panel keeps such rows |
| RI-D21 | Added in RI-03: `replace_file` reads the configured file again for its library id. A configured file that can no longer be read refuses as `library.file_unreadable`, and a folder library as `library.provider_unavailable` | Storing the library id in this computer's library setup; accepting any file when the old one is gone | The setup holds an id, label and path only. Removing the library and adding the newer file loses nothing: a copied record's source names the library id, not the configured one |
| RI-D22 | Added in RI-03: the reader keeps a row that names a product the file does not hold. Compare (RI-04) shows it as Cannot import, a dependency not in the catalog | Leaving it out in the reader, as the script refused the file | One place, the Library, decides a missing dependency for every library. The row stays visible with its reason |
| RI-D23 | Changed in RI-03: the reader is the feature `ph_composer.navigator_project`, module `NavigatorProject`, in `features/navigator_project/`. The four shipped lines that must name PH-Navigator (its label, the library id prefix, the file's header and the agent guide's sentence) are in `tools/rbz/shipping_allowlist.json` with the reason | `ph_composer.ph_navigator` in `features/ph_navigator/`, as PLAN.md said | The RBZ build refuses any shipped line that matches the predecessor's namespace, `ph_navigator` included, and its `build.json` lists every Ruby file by path on one line, which no allowlist entry can hold |

## Not settled

- Whether SketchUp takes two or more resized, placed Window Types in one operation (rows RI01 and RI02). Today's code
  cannot, which was tested offline ([PLAN.md](PLAN.md)). RI-05 replaces that code. If the host refuses too, an import
  with more than one such Type asks for one at a time.
