# Checks after the version differences moved into one file

DATE: 2026-12-29
STATUS: Measured
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1051](https://github.com/ph-composer/ph-composer-skp/issues/1051)

SketchUp 27.0.300 and 26.1.188, both open on one Mac, on synthetic Models. Clicks and keys were real macOS input
events. These are development observations. No row was added to the native case ledger.

| Check | 27.0.300 | 26.1.188 |
| --- | --- | --- |
| The toolbar icon and the Classify cursor, drawn from the SVG | Whole, one capture each | Whole, one capture each |
| The prompt "Exhaust airflow (cfm)" | Whole, with no padding | Whole, with 16 spaces of padding |
| A Group opened with a double click and closed with Escape, 4 times, with the panel open | The Model's data generation did not change. An edit after it added 1 | The same |
| Line tool, with a Material written through Agent Access after each of 4 segments | Each write completed, and the tool stayed in its drawing state | The same |
| Quiet period after one more segment, longest reading | 0.293 s | 0.296 s |
| Panel minimized, Model edited, panel brought back from the menu | The page never reported hidden, and showed the edit at once | Refresh waited while hidden, then came once |
| `AuthoringWalkthrough.verify` after `run` | Passed: 2 Zones, 12 Faces | The same |
| Request to the development bridge, 25 each. Median, worst | 52, 55 ms with no live agent token | 53, 102 ms |

Before this change, the first opening of a Group in 2027 and each one after it counted as two changes of the Model.
