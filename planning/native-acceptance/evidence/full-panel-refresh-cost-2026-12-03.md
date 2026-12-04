# Same-Model panel refresh after SketchUp edits and saves

December 3, 2026. SketchUp 26.1.188 on macOS. Issue [#638](https://github.com/ph-composer/ph-composer-skp/issues/638).

An authoritative background refresh still builds the registered projections in
slices. When the panel has the preceding publication for the same Model and
file path, the host sends changed outcomes and can splice one changed span of
Zone or Face rows. The panel reconstructs complete outcomes at the current
revision. Equal Geometry values keep their painted cells. First open, Save As,
Model switches and resync use complete replacements.

## Matched native Push/Pull

Control `ac1ca4ad6042`, build `07733ffa2d18`, has the same shipped sources as
merged [PR #653](https://github.com/ph-composer/ph-composer-skp/pull/653).
Candidate `d1db83ce577d`, build `41e47c235eb2`, was tested in fresh SketchUp
processes after comparing all 889 installed entries to its RBZ.
The before and after runs used the same copies, camera, points, 250 ms input
spacing and probe. Each cell has five accepted trials. Times are medians in ms
except the timer-gap p95. The last-state script column counts the publication
that reaches the expected Model revision.

| Zones | Build | Last-state script (bytes) | Ruby work | Chromium receive | Pointer-up to current frame | Timer-gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 42 | Control | 497,893 | 149.6 | 38.6 | 188.2 | 66.8 |
| 42 | Candidate | 249 | 167.5 | 18.7 | 176.4 | 61.1 |
| 167 | Control | 1,877,239 | 591.3 | 137.9 | 813.7 | 80.2 |
| 167 | Candidate | 249 | 526.8 | 53.9 | 593.9 | 111.9 |

The Push/Pull edits in this matrix target an ordinary Group outside the Zone
inventory. The earlier viewport message still precedes the current-state
publication. Both builds ran 32 whole-inventory handlers per trial. The dense
candidate's largest gap overlapped a Zone options query in a background slice.
Face, Zone, Zone options and Window inventory reads still depend on Model size.

## Automatic recovery save

The real automatic recovery save kept the source SKP's SHA-256 and revision 2
and advanced the Model-data generation from 1 to 2 on each build.
The control sent 1,877,031 bytes and acknowledged the current frame after
776.8 ms. The candidate sent 225 bytes and acknowledged after 631.6 ms.
Chromium receive fell from 155.4 to 55.7 ms. This is one observed save per build.

## Native correctness

- First open and Save As posted 63 complete sections. Sparse delivery of the
  marked-roof edit matched independent Ruby reads of the affected Zone and all
  six exact Face records. The compact Face operation replaced seven rows in
  the full inventory. The six Face paths and their current values matched on
  native Undo and Redo.
- The marked-roof edit preserved the unsaved name and its input node. Cancel
  restored the stored name. Editing while minimized and restoring the panel
  brought the Zone and Face records current. Save As kept those records and
  updated the file name. The source SKP bytes matched across the run.
- In the 250-Zone fixture, the panel first showed a protected Volume, then the
  same reference unlocked. A same-path native save began while protection was
  queued, settled it in pre-save, and showed the exact Volume protected again
  at revision 7 on both builds.

## Formal timing guardrails

The initial five-trial check put the difference between the two fixtures'
open-minus-closed gaps at 35.3 ms. A separate formal sample accepted 30 open
and 30 closed trials at each size. Closed windows used the paired open trial's
first-input-to-current-frame interval. Counts and native geometry readbacks
matched in all 120 trials. The gaps and later-input callback delays below are
nearest-rank p95 values in milliseconds.

| Zones | Open gap | Closed gap | Open minus closed gap | Open minus closed later-input delay |
| --- | ---: | ---: | ---: | ---: |
| 42 | 74.2 | 37.1 | 37.1 | -0.2 |
| 167 | 87.5 | 41.8 | 45.7 | -3.4 |

The absolute gap allowance was 150 ms, the later-input allowance was 35 ms,
and the scaling allowance was 35 ms. The larger fixture's open-minus-closed
gap was 8.6 ms greater and its later-input difference was 3.2 ms lower.

Three additional Face selection and three Zone entry trials at each size
used zero whole-inventory handlers and reached all expected frames. The 42-Zone
p95 values were 82.6 ms for selection and 55.4 ms for entry. The dense
scaling samples were 216.3 ms and 129.4 ms. In two dense selections, the
probe's frame callback followed the end of receive by about 81 ms. The
Overview render median was 75.3 ms across those three selection trials.
