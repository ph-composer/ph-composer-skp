# Panel publication during sustained viewport input

December 4, 2026. SketchUp 26.1.188 on macOS. Issue [#645](https://github.com/ph-composer/ph-composer-skp/issues/645).

## Native method

The [shared benchmark](interaction-baseline-2026-12-03.md) supplied the same
167-Zone synthetic SKP and the separate Push/Pull fixture Group. The
[interaction probe and benchmark](../../../tools/hostkit/INTERACTION_PERFORMANCE.md)
verified each installed archive and loaded build. The two builds used the
same SKP bytes, camera, window layout, controller, and observation cutoff.
No geometry changes were saved back to the source fixture.

The controller used native Push/Pull to move the horizontal top Face from
20 to 100 inches in the active edit Group. Space selected the Select tool
75 ms after the decisive mouse-down. The sustained case posted 11 viewport
clicks at 112 ms intervals, beginning 175 ms after the decisive mouse-down.
The first and last clicks selected the front Face and the intervening
Shift-clicks toggled it. The quiet control made one click 1,285 ms after the
edit. A separate case used native Undo during the burst, 356 ms after the
edit mouse-down, then continued selecting. Native readback checked the
horizontal Face height, selected Face, and final revision. Ruby also verified
that the presented selection generation matched the Model session after the
last input. The Chromium acknowledgement asserted the final Model revision.

The first current frame is the first applied, visible Chromium frame whose
state matches the expected revision after the native commit or Undo. The
raw trace can identify a frame during the burst, including when the build
started before the last click. The ordinary single-gesture benchmark
correlates from the final click and does not score that earlier frame.
Observed Ruby work is the union of measured active spans from the first
input to the fixed cutoff 2.5 seconds after the last click.

## Matched results

The base was commit `a223a8939211`, build `952104c7fd4a`. The working-tree
candidate was build `7145550f7b77` at `a223a8939211-dirty`. Its exact changed
shipping file, `src/ph_composer/shell/panel_presentation.rb`, had SHA-256
`329cbd19d615ebc74eeb9c6259f0be38992f3024f39db80a9e25d8fc01e2eb19`.
Each cell shows the base → candidate median from three accepted trials per
build and condition. The first-frame clock starts at the Push/Pull commit,
or at the Undo callback in the Undo row. A negative last-click value means
the current revision appeared before the burst ended.

| Input | Discarded builds | Active Ruby (ms) | Largest timer gap (ms) | First current frame (ms) | First frame after last click (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Push/Pull, one late click | 1 → 0 | 690 → 580 | 85 → 67 | 982 → 677 | −317 → −618 |
| Push/Pull, sustained selection | 12 → 0 | 1,733 → 586 | 76 → 69 | 2,095 → 806 | 790 → −500 |
| Push/Pull, sustained selection and Undo | 13 → 1 | 1,704 → 942 | 81 → 85 | 1,672 → 1,114 | 766 → 208 |

In every selection-only trial, SketchUp reported one commit and 11 selection
callbacks from the picks. All three candidate trials showed the current
revision during the burst. All three then acknowledged a current frame after
the last click, at a median of 125 ms from that click. In the Undo trials,
the candidate discarded one partially read build at the Undo, and only the
replacement reached the page after the edit. All eighteen accepted trials
converged to the native revision, selection and horizontal Face height.

Offline regression tests also cover a selection change during the context
reread, an unversioned refresh for sections without dependency declarations,
same-revision Model-generation changes on save, and the correlation of
waiting commands to the authoritative presentation. The existing Line-tool
quiet interval continued to pass its regression test.
