# Synthetic interaction baseline

Issue [#643](https://github.com/ph-composer/ph-composer-skp/issues/643). SketchUp
26.1.188 on macOS loaded PH-Composer build `40a13a73cc69` from `b040a08c29f4`.
Installed package comparison and loaded process readback agreed. The 42- and
167-Zone lanes retained their original synthetic geometry, one Window Unit
each, and their separate native edit targets. The larger lane built and read
back 250 Zones, 1,500 Faces, 225 current reciprocal pairs, 32 hosted Window
Units, 32 Spaces and 32 assigned Ventilators.

Run the [interaction benchmark](../../../tools/hostkit/INTERACTION_PERFORMANCE.md)
against a disposable copy of each fixture. Keep the input controller, Model
geometry, camera, window placement, panel visibility and capture windows the
same across compared runs. The local receipts under `_private/host/issue-643/`
include the scenario JSON, native input marks, fixture SHA-256, controller
hashes, installed package comparisons and observed states. Run
`interaction_benchmark.py summary <trace>` on each completed capture.
Use the runbook's probe and native pointer commands to repeat the trials.

## Native edits and navigation

Five accepted trials per row. Times are medians in ms except timer time lost,
which is a percentage. Ruby work and the largest gap use the fixed cutoff.
Timer loss uses the window through the acknowledged frame when visible and
through the cutoff when closed.

| Zones | Condition and gesture | Observed Ruby work | Largest timer gap | Timer time lost | Last input to current frame |
| --- | --- | ---: | ---: | ---: | ---: |
| 42 | Closed Move | 4.3 | 35.3 | 0.8% | — |
| 42 | Closed Push/Pull | 2.4 | 33.7 | 0.3% | — |
| 42 | Closed Line | 12.2 | 37.8 | 1.1% | — |
| 42 | Open Move | 155.5 | 59.5 | 19.5% | 221.9 |
| 42 | Open Push/Pull | 166.0 | 48.5 | 13.2% | 209.8 |
| 42 | Open Line | 175.8 | 54.7 | 5.7% | 498.2 |
| 42 | Select Face | 9.8 | 36.5 | 5.2% | 92.5 |
| 42 | Enter Zone | 16.8 | 34.4 | 3.6% | 63.2 |
| 167 | Closed Move | 17.5 | 50.0 | 1.6% | — |
| 167 | Closed Push/Pull | 6.1 | 41.3 | 1.0% | — |
| 167 | Closed Line | 52.6 | 51.4 | 3.1% | — |
| 167 | Open Move | 571.2 | 71.8 | 25.7% | 853.4 |
| 167 | Open Push/Pull | 563.4 | 87.5 | 24.7% | 788.5 |
| 167 | Open Line | 624.8 | 65.4 | 15.1% | 1,100.0 |
| 167 | Select Face | 7.1 | 30.6 | 1.1% | 300.7 |
| 167 | Enter Zone | 17.9 | 36.6 | 3.1% | 296.3 |

All 80 native trials were accepted, including all expected visible
acknowledgements. The browser receive intervals did not overlap. The
selections and entries used zero whole-Model inventory handlers on both lanes.

## Push/Pull message attribution

| Zones | Message | Median bytes | Ruby execute_script (ms) | Browser receive (ms) | Synchronous render (ms) |
| --- | --- | ---: | ---: | ---: | ---: |
| 42 | Intermediate delta | 10,775 | 0.17 | 53.0 | 52.9 |
| 42 | Current replacement | 497,894 | 6.22 | 40.1 | 38.6 |
| 167 | Intermediate delta | 10,775 | 0.36 | 150.2 | 149.8 |
| 167 | Current replacement | 1,877,240 | 24.00 | 132.6 | 127.2 |

The delta arrived first and failed the final-state assertion in all ten
matched pairs. The Overview section accounted for most of the difference
between the delta and replacement renders. Its median was 12.3 ms longer in
the delta on the 42-Zone lane and 19.3 ms longer on the 167-Zone lane. The
median reducer was zero at reporting precision for both deliveries.
The browser receive begins after parsing. These samples explain where the
difference was measured while comparing consecutive states with different
content and delivery order.

## Same-Model automatic recovery save

SketchUp created a recovery copy of the modified 167-Zone fixture while the
panel was visible. The source SKP's SHA-256 held steady. The pre-save and
post-save callbacks reported revision 2, and post-save advanced the
Model-data generation from 1 to 2. The next full replacement sent 1,877,031
bytes. Observed Ruby work was 518.3 ms, including 24.4 ms inside
`execute_script`. Chromium spent 151.3 ms in receive, and the current frame
was acknowledged 767.5 ms after post-save began.

The automatic-save capture used a 100 ms timer interval for the long wait.
The edit matrix used 25 ms intervals.

## In-panel commands and local navigation

The panel trials started with a scripted event in the live SketchUp
HtmlDialog. Tab, Locate, Colour by and cell edits used the corresponding
page controls or their handlers. The Face selection and four-Zone batch edit
sent their requests through the panel's normal command channel. The driver
verified the Model action, expected browser state and visible frame. Times
are medians in ms. Ruby command measures the host handler's duration.
The receipt and frame columns measure from the controller's dispatch mark.

| Zones | Operation | Trials | Ruby command | Current state receipt | Command result | Current frame |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 42 | Tab switch | 5 | — | 152.9 | — | 172.6 |
| 42 | Locate from a row | 5 | 159.8 | 203.0 | 253.6 | 253.7 |
| 42 | Select Face from the panel | 5 | 162.7 | 211.5 | 255.9 | 255.9 |
| 42 | Colour by Face type | 5 | 185.5 | 229.0 | 272.8 | 272.9 |
| 42 | Zone name cell edit | 5 | 198.1 | 245.5 | 285.9 | 286.0 |
| 42 | Four-Zone ground depth edit | 5 | 221.1 | 266.6 | 308.5 | 308.6 |
| 167 | Tab switch | 5 | — | 495.2 | — | 604.5 |
| 167 | Locate from a row | 5 | 586.2 | 732.2 | 897.7 | 897.9 |
| 167 | Select Face from the panel | 5 | 566.3 | 733.0 | 893.2 | 893.5 |
| 167 | Colour by Face type | 5 | 590.9 | 734.8 | 887.3 | 887.7 |
| 167 | Zone name cell edit | 5 | 643.3 | 796.3 | 937.9 | 938.2 |
| 167 | Four-Zone ground depth edit | 5 | 741.1 | 886.2 | 1,041.5 | 1,041.8 |

## Input during a background build

On the 167-Zone lane, a native Push/Pull started the refresh. The controller
waited until the first background slice had run, then updated the live
SketchUp selection and committed a second geometry edit through the native
Model API. The final readback verified the selection and geometry.

All five trials canceled one build and acknowledged the current revision.
Median discarded work was 46.7 ms, observed Ruby work was 591.4 ms, and
timer time lost was 26.5%. The largest timer gap was 77.6 ms. The current
frame arrived 826.6 ms after the final pointer mark, or 775.2 ms after the
second transaction callback began.

## Larger lane

Five accepted and acknowledged trials per gesture on the 250-Zone fixture.
The full Push/Pull replacement was 2,906,235 bytes at the median. A Face
selection sent a median 11,008-byte delta and used zero whole-Model
inventory handlers.

| Gesture | Observed Ruby work (ms) | Largest timer gap (ms) | Timer time lost | Last input to current frame (ms) |
| --- | ---: | ---: | ---: | ---: |
| Push/Pull | 996.6 | 163.2 | 33.3% | 1,397.8 |
| Select Face | 8.2 | 33.7 | 1.2% | 459.8 |

The two smaller lanes, panel commands, overlap trials and larger lane
account for 155 accepted trials. The automatic recovery save was captured
separately. Each completed matrix verified its fixture and controller
through the end. The standalone recovery-save receipt also contains its
file hash, build and lifecycle readback.

One restart after the recovery-save sitting produced a SketchUp Problem
Report during shutdown of the earlier process. The affected attempt
produced no timed trials. The subsequent matrices closed the profiled
panel before restarting, verified the copied fixtures, and completed.
