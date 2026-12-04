# Geometry repaint after viewport updates

December 3, 2026. SketchUp 26.1.188 on macOS. Issue [#639](https://github.com/ph-composer/ph-composer-skp/issues/639).

The Geometry view keeps its projected rows and ordinary cells when a viewport
update leaves their inputs current. Row actions, checks, Segment headings and
the selection bar still update. Active drafts, command results, recovery and
a new view use the full paint path.

## Matched native gestures

The control was `0f1e2c022f56`, build `1548aadab472`. The candidate was
`ac1ca4ad6042`, build `07733ffa2d18`. Each run verified all 888 installed
package entries and loaded the recorded commit in a fresh SketchUp process.
Both used the same controller and probe versions and the same fixture bytes,
camera, gesture points and visible Geometry view as the
[shared benchmark](interaction-baseline-2026-12-03.md). The two fixtures
contained 42 Zones with 252 Faces and 167 Zones with 1,002 Faces.

Each row has five accepted trials per build. Times are medians in milliseconds.
The frame column starts at the final pointer-up. The last column measures from
the end of Chromium receive to the probe's current-frame callback.

| Zones | Gesture | Build | Ruby work | Chromium receive | Overview render | Pointer-up to current frame | Receive end to frame |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| 42 | Enter Zone | Control | 12.6 | 48.9 | 31.8 | 61.0 | 19.5 |
| 42 | Enter Zone | Candidate | 12.9 | 24.0 | 9.7 | 36.8 | 17.7 |
| 42 | Select Face | Control | 9.0 | 63.3 | 40.0 | 92.7 | 13.6 |
| 42 | Select Face | Candidate | 3.6 | 35.9 | 16.4 | 54.9 | 8.6 |
| 167 | Enter Zone | Control | 18.2 | 145.2 | 118.9 | 293.9 | 67.4 |
| 167 | Enter Zone | Candidate | 14.3 | 62.4 | 37.0 | 131.9 | 64.5 |
| 167 | Select Face | Control | 4.2 | 192.3 | 156.8 | 300.8 | 83.4 |
| 167 | Select Face | Candidate | 4.1 | 108.3 | 73.8 | 148.6 | 26.4 |

All 40 trials acknowledged the expected panel state and reported zero full
replacements, whole-inventory handlers, failed receives and failed sections.
The candidate p95 for Face selection was 58.5 ms with 42 Zones and 154.4 ms
with 167 Zones. These five-trial samples describe the matched fixtures.

## Native and browser readback

On the dense native fixture, clearing and replacing the viewport selection
updated the exact Face checkbox, mixed Zone checkbox and selection bar.
An unsaved Zone name kept its draft, input node and focus while the table
kept its 120 px scroll position. Escape cancelled the edit. Exiting the
Zone showed the root edit path. The synthetic SKP bytes matched the source
after the run.

The focused panel regressions cover ordinary cell paint suppression, an
edit-path change that advances the revision used by the next write, a new
selection generation that clears checks with the same empty Face set, and
recovery from a stale delta while a draft is held. The affected browser
checks covered checked-Zone Solve at narrow widths, column filters, Zone
options and the Spaces view.
