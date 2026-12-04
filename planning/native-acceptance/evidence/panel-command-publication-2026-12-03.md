# Panel command publication and Check status

December 3, 2026. SketchUp 26.1.188 on macOS. Issue [#644](https://github.com/ph-composer/ph-composer-skp/issues/644).

Completed view and setup commands use the dirty-section delta. Actions and
Check status build current authoritative sections in background slices before
sending the result. Compact delivery uses [the background refresh protocol](full-panel-refresh-cost-2026-12-03.md).
Each correlated result names the publication it follows. Chromium waits for
recovery when that publication did not arrive.

The control is `d1db83ce577d`, build `41e47c235eb2`, with the same shipped
sources as merged [PR #654](https://github.com/ph-composer/ph-composer-skp/pull/654).
Matched runs used the same probe, controller, camera, fixture bytes and 42-
and 167-Zone synthetic lane inputs. Locate, Colour by and the cell edit used
their installed HtmlDialog handlers. Face selection and the four-Zone batch
used the panel's ordinary request channel. Each timed case has five accepted
trials per build.
The candidate was `a3f5f7474192`, build `120808d02ffd`. The verification
confirmed all 889 installed archive entries and loaded the candidate in fresh
SketchUp processes.

## Matched timing

Action handler and current-frame times are medians. The timer-gap column is
the p95 of the largest main-thread timer gap. Times are in milliseconds. Each
cell shows control → candidate. The script column is the state message that
reached the expected panel state.

| Zones | Operation | Ruby command handler | Current frame | Timer-gap p95 | State script (bytes) |
| --- | --- | ---: | ---: | ---: | ---: |
| 42 | Locate from row | 191.2 → 26.0 | 284.6 → 109.2 | 195.4 → 47.5 | 497,685 → 9,008 |
| 42 | Face selection | 179.1 → 24.1 | 293.9 → 115.2 | 200.4 → 57.4 | 498,150 → 11,031 |
| 42 | Colour by | 200.1 → 37.7 | 295.2 → 131.1 | 216.9 → 86.3 | 498,123 → 9,397 |
| 42 | Zone name edit | 213.3 → 47.7 | 315.8 → 313.8 | 225.5 → 56.3 | 498,406 → 230,506 |
| 42 | Four-Zone batch | 238.0 → 85.3 | 331.7 → 332.5 | 249.7 → 92.0 | 498,408 → 2,292 |
| 167 | Locate from row | 618.8 → 39.3 | 918.8 → 255.0 | 633.3 → 62.1 | 1,877,031 → 9,008 |
| 167 | Face selection | 572.6 → 40.8 | 899.6 → 275.4 | 589.0 → 70.0 | 1,877,496 → 11,031 |
| 167 | Colour by | 599.0 → 60.0 | 894.6 → 262.9 | 642.6 → 91.9 | 1,877,471 → 9,399 |
| 167 | Zone name edit | 685.1 → 119.7 | 971.4 → 941.6 | 710.6 → 133.2 | 1,877,754 → 906,159 |
| 167 | Four-Zone batch | 719.9 → 193.1 | 1007.1 → 978.2 | 734.4 → 225.2 | 1,877,756 → 2,292 |

Locate, Face selection and Colour by each went from 32 whole-inventory
handlers to zero. Both write cases still built the 32 handlers in background
turns on the candidate. The authoritative state script preceded its command
result in each of the 50 accepted control and candidate trials.

The revision-neutral setup check sent `ph_composer.library.cancel_load`
for an unused synthetic provider. It completed with `cancelled: false` and
no Model revision change. From dispatch to the Ruby result publication, the
median of five trials fell from 147.7 to 4.7 ms at 42 Zones and from 482.1 to
4.0 ms at 167 Zones. The preceding publication fell from 63 sections to 14.

## Native outcome and recovery

- After entering and leaving an unmanaged Group, an action using the old
  revision returned `revision.stale` with effect `none`. The test suppressed
  that reply. Check status returned the identical outcome with the Zone name
  still unchanged. The following current edit committed at revision 6 and
  Chromium already showed the new name when it received the result.
- A later native edit advanced the Model to revision 7. Check status for
  the committed request returned its original revision-6 result after
  publishing revision 7. The native record and revision matched immediately
  before and after Check status.
- The test suppressed one authoritative delta, publication 12. Chromium
  held the result at revision 7 and publication 11, then applied it when the
  recovery snapshot brought the renamed Zone current at revision 8 and
  publication 13. The synthetic source SKP hash remained unchanged.
