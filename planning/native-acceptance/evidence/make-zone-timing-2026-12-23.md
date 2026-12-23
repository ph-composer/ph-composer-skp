# Make Zone beside large CAD drawings

On 2026-12-23, Claude ran the investigation in
[#912](https://github.com/ph-composer/ph-composer-skp/issues/912) on SketchUp 26.1.188, macOS 26.7.1,
Ruby 3.2.2 and the normal package, build `5496d19b618c` from `b13c3fd17989`. All drawings and models were
synthetic. The bridge ran everything and no collector setting was changed. Raw samples stay local.

The model kept for the 2026-12-19 run was gone, so these runs use a rebuilt fixture with two Zones and a Space in
each. It already has a Building Version, where the first one did not. Compare arms within a series here, not times
against the earlier series.

## Findings

1. **A drawing costs Make Zone nothing until something reads it from Ruby.** A marked drawing of 1,000,000 Edges
   that nothing had read left Make Zone unchanged, at 2 Zones and at 100.
2. **Reading a drawing once creates one Ruby object per Edge, which stays for as long as the Model is open.** They
   survive a full collection. Each minor collection then takes longer, about 2 ms per 100,000 Edges. Once the
   Model closes, the next collection frees them.
3. **On the test machine another extension did the reading.** PH-Navigator for SketchUp walks the whole Model when a
   document becomes active. PH-Composer made no call into the marked drawing on open or activation.
4. **PH-Composer creates the same objects when it imports, marks or grid-checks a drawing.** Only the import was
   measured. The other two read every Edge in the code. Closing the Model lets the next
   collection clear them.
5. **The number of Zones matters as much as the largest drawing.** Without any drawing Make Zone went from 10 ms at
   one Zone to 73 ms at 95. A 1,000,000-Edge drawing added nothing to that while unread and 67 ms once read. At 95 to
   99 Zones, 68% of the time was the fingerprint taken before the change.

## What reads the drawing

Each row is a fresh process that started on a blank Model, then opened and activated the marked 100,000-Edge seed.
The blank Model accounts for 1,778 Edges and the seed's Zones for 33. A trace of native calls watched every
collection of more than 1,000 members. A deliberate `each` at the end was detected both times.

| Process | Live Edges after activation | Calls into the drawing |
| --- | ---: | --- |
| All extensions | 101,811 | 100,000 `Entities#[]` from PH-Navigator's `core/model_walker.rb`, for its Windows panel |
| PH-Navigator's observers detached in memory | 1,811 | none |

Before activation both processes held 1,811. SketchUp does not create the objects on open. PH-Composer also read a
collection of 1,888 members, which is the figure component in the blank Model and not the drawing.

PH-Composer itself reads a drawing that is only locked. With PH-Navigator detached, opening the unmarked
100,000-Edge seed took the count from 1,778 to 101,811 before any script had read the Model. The trace shows 10 full
reads of the drawing during open and activation, from `RecordFree` and `BuildingVersions.index`. After the Model closed, a full collection took the count back to 1,778.
With nothing forced, a marked drawing that had been read still had 101,844 live Edges just after closing and
reopening, and 1,871 after five Make Zones and one minor collection.

Importing a DXF of 60,000 lines and one repeated 100-line
block through the shipping action raised the count from 33 to 60,133: one object per unique Edge, none per repeat.

## Why it costs time

One process per size, with the collector called directly. Medians in ms.

| Edges | Minor, objects absent | Minor, objects live | Full, objects absent | Full, objects live |
| ---: | ---: | ---: | ---: | ---: |
| 10,000 | 0.40 | 0.58 | 17.0 | 16.5 |
| 100,000 | 0.65 | 2.64 | 19.3 | 20.8 |
| 500,000 | 0.55 | 11.46 | 17.2 | 30.2 |
| 1,000,000 | 0.64 | 21.45 | 16.3 | 38.1 |

Ruby reports ordinary objects as write-barrier protected and Edge objects as not. A minor collection normally skips
objects that have aged. This cost grows with the live Edges instead, so they are being visited every time. Which
SketchUp structure holds them cannot be read from Ruby.

Six repetitions of 21 Make Zones, with the order reversed every other time. In this and the later tables the difference
is a mean, paired by repetition and by call, with the least and greatest repetition in brackets. A few long calls move
it more than they move the median beside it. Each group is compared with its own first row.

| Arm | Live Edges | Median ms | Collection ms per 21 | Difference ms | Less collection ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| **All extensions:** plain | 2,063 | 12.86 | 36.6 | | |
| Marked | 102,063 | 15.48 | 64.4 | +1.70 [+1.38, +2.35] | +0.38 [+0.14, +0.75] |
| **PH-Navigator detached:** plain | 2,063 | 12.88 | 32.7 | | |
| Marked, not read | 2,063 | 13.22 | 36.3 | +0.41 [−1.18, +1.96] | +0.24 [−0.99, +1.69] |
| Marked, read once | 102,063 | 13.93 | 55.5 | +1.16 [−0.38, +1.97] | +0.08 [−0.84, +0.63] |
| Plain, 100,000 ordinary Ruby objects kept | 2,063 | 13.08 | 39.3 | +0.40 [−0.26, +0.80] | +0.09 [−0.42, +0.60] |

The 2026-12-19 samples show the same shape. Paired by call and less collection time, the median difference of the
reopened series is 0.003 ms and the mean 0.18 ms. The marked runs had 30 calls with 3 ms or more of collection and
the plain runs none.

## Size and layout

PH-Navigator detached, two Zones at the start, three repetitions of 21 Make Zones. "Read" means every Edge was
enumerated once before timing.

| Drawing | Live Edges | Median ms | p95 ms | Difference ms | Less collection ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| None | 2,063 | 13.92 | 22.27 | | |
| 1,000,000, not read | 2,063 | 14.13 | 21.78 | −0.43 [−0.62, −0.29] | −0.01 |
| 10,000, read | 12,063 | 13.78 | 21.79 | −0.46 [−0.74, +0.05] | −0.35 |
| 100,000, read | 102,063 | 14.55 | 23.25 | +0.55 [−0.14, +0.92] | −0.46 |
| 500,000, read | 502,063 | 18.80 | 31.60 | +4.20 [+3.32, +5.00] | +0.24 |
| 1,000,000, read | 1,002,063 | 18.15 | 42.31 | +9.09 [+7.18, +10.86] | +0.53 |
| Ten of 100,000, read | 1,002,063 | 19.07 | 42.99 | +10.10 [+8.60, +10.85] | +0.42 |
| 1,000,000 hidden, read | 1,002,063 | 17.98 | 41.55 | +8.39 [+7.03, +9.09] | −0.11 |
| Imported DXF, read | 62,163 | 14.78 | 22.93 | +0.22 [−0.56, +0.63] | −0.44 |
| 100,000 locked, not marked | 102,063 | 24.18 | 39.84 | +8.58 [+6.88, +9.56] | +0.15 |

Clock-only controls gave 13.45 ms without a drawing and 17.25 ms with 1,000,000 read Edges, so the counters do not
explain the difference. Committed edits had medians of 1.02 to 1.18 ms in every arm. The extracted document was the
same byte for byte in all 30 processes that extracted one.

The locked, unmarked drawing is the outlier. Each extraction read it in full and took 1,348 ms against 3.6 ms, and
three extractions before the timing left more for the collector. Two repetitions without them gave
1.8 ms, from a run set aside because another session's tests overlapped it. Marking the drawing removes the cost.

## Zone count

PH-Navigator detached. Three repetitions of 100 Make Zones from a Model with no Zones, so the first call also creates
the Building Version. Deferred work ran between calls, outside the timing. Medians in ms, over three repetitions of
the five calls around each count.

| Zones before the call | No drawing | 1,000,000 Edges, not read | 1,000,000 Edges, read |
| ---: | ---: | ---: | ---: |
| 0 (first version) | 11.5 | 11.6 | 11.7 |
| 1 | 9.9 | 9.4 | 10.3 |
| 10 | 14.8 | 15.7 | 15.2 |
| 27 | 25.7 | 27.1 | 49.0 |
| 50 | 42.4 | 43.6 | 65.7 |
| 95 | 72.5 | 72.9 | 139.2 |
| Slowest call | 85.4 | 78.8 | 150.0 |

A call allocates about 22,000 objects at one Zone and 332,000 at 95, so a larger building starts more collections, and
each one pays for the live Edges. The two effects multiply. The row for one Zone has three calls, not five.

One instrumented process without a drawing, in ms. After the first call, medians of five calls.

| Zones before the call | Total | Fingerprint before the change | Plan | Suggest Faces |
| ---: | ---: | ---: | ---: | ---: |
| 0 (first version) | 10.6 | 1.7 | 1.3 | 2.3 |
| 1 to 5 | 12.1 | 3.1 | 1.1 | 2.6 |
| 25 to 29 | 28.2 | 15.6 | 2.5 | 5.6 |
| 95 to 99 | 79.6 | 54.4 | 6.3 | 13.6 |

`Dispatch#commit` takes the fingerprint before every change and reads it only when the change fails, to tell
`rolled_back` from `unknown`.

With the panel open and 2 to 13 Zones, the time from the call to the panel's repaint had a median of 88 ms without a
drawing and 119 ms with 1,000,000 read Edges (12 calls, one process each, slowest 108 and 163 ms).

## CU02 failed again on the Make Zone limit

The arms and limit were chosen before the results were seen, though the recipe file does not record them. The ledger
takes the two arms with the machine's normal extensions, as on 2026-12-19, against the original 10% limit. The
detached arms only explain the result. Four repetitions of four arms, each a fresh process with 21 edits and 21 Make
Zones on the two-Zone fixture. Medians over 84 calls, in ms.

| Arm | Live Edges on open | Committed edit | Make Zone |
| --- | ---: | ---: | ---: |
| Plain | 1,811 | 1.145 | 14.229 |
| Marked | 101,811 | 1.216 (+6.2%) | **16.142 (+13.4%)** |
| Plain, PH-Navigator detached | 1,811 | 1.129 | 13.739 |
| Marked, PH-Navigator detached | 1,811 | 1.107 (−2.0%) | 14.706 (+7.0%) |

With the normal extensions the marked arm spent 65 to 74 ms per process in collection against 38 to 44 ms. Detached,
the two arms matched at 36 to 42 ms. The +7.0% between the detached medians is not collection. Paired by call the
difference was +0.21 ms [−0.24, +0.80], about 1.5% of a call. Four pairs do not separate that from zero.

That fixture has no Assemblies and cannot be published. The export was therefore compared on the synthetic mixed-use
Model of `mixed_use_fixture.rb`, with the normal extensions, three fresh processes per arm and 21 extractions in each.
Extraction plus translation took 37.4 ms plain and 39.4 ms marked (+5.4%). Extraction alone rose from 12.1 to 13.6 ms.
Every extracted document was the same byte for byte. Both translations were publishable with 74 objects and none
unavailable. HBJSON matched after normalizing generated UUIDs and resource order, and named no drawing.

## A real drawing set

A private set of 24 architectural drawings, uncleaned, imported through the shipping action: 981,640 unique Edges and
1,061,334 placed. PH-Navigator detached, three fresh processes per case, medians. The unmarked case is the same Groups,
locked and on their tags, with the mark removed. The Zones were synthetic boxes.

| | No CAD | Marked, reopened | Marked, just imported | On tags, not marked |
| --- | ---: | ---: | ---: | ---: |
| Committed edit, ms | 1.0 | 1.8 | 1.7 | 44.9 |
| Export extraction, ms | 4.5 | 4.2 | 4.0 | 24,569 |
| Make Zone at 1 Zone, ms | 10.6 | 13.1 | 12.8 | 167.8 |
| Make Zone at 27 Zones, ms | 27.7 | 29.9 | 54.0 | 186.3 |
| Make Zone at 95 Zones, ms | 78.6 | 81.2 | 154.2 | 287.3 |

The extracted document was the same byte for byte in all 12 processes that extracted one. The one-minute load was 7 to
23 during these runs, so small differences mean little. [#949](https://github.com/ph-composer/ph-composer-skp/issues/949) takes up CAD that nobody has marked.

## Recommendation

1. **Make no change to the underlay code.** Marked drawings are already passed by.
2. **Restate the CU02 criterion.** A 10% limit on a 13 ms call is 1.3 ms, inside the spread between processes.
   Proposed: no call into a marked drawing during open, edit, Make Zone and export, checked with a positive control,
   and at most 5 ms added to the median Make Zone by a marked 1,000,000-Edge drawing that nothing has read. This is a
   proposal. The 10% criterion stands until it is accepted.
3. **Take the fingerprint up separately.** It is the largest part of Make Zone in a large building with or without a
   drawing. An issue should decide what the failure report needs to know about unchanged Zones.
4. **Turn off PH-Navigator for SketchUp on machines that use PH-Composer with large drawings.**
5. **Mark a drawing that was imported by hand.** Until it is marked, PH-Composer reads it on open and on every export.
   After importing or marking a very large drawing, save, close and reopen the Model.

## Not covered

- Drawings over about 1,000,000 Edges and a DWG in the timed series.
- The panel, preflight and hidden tags with the real drawing set.
- Whether PH-Navigator walks the drawing again after each commit.
- Viewport frame rate and import time.
- Other sessions used the machine during some series. The one-minute load reached 13 in the size series and 19 in the
  CU02 rerun. Reversing the order every other repetition spreads that over the arms but does not remove it.
