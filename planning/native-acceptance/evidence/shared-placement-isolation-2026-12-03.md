# Shared Zone placement crash isolation

DATE: 2026-12-03
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/609

The synthetic fixture opened on all 30 native double-clicks and 10 native menu entries
across five test conditions. The Phase 7 crash remains unexplained.

## Historical crash

On 2026-11-28, SketchUp 26.1.188 crashed on the mouse-down of a native double-click after
a click in empty sky. The PH-Composer panel was visible. The target was a component
placement containing a Zone Group, with the same definition placed twice. The crash report
recorded Ruby `rb_bug` / SIGSEGV in SketchUp's notification dispatch. The rerun entered
through Edit > Component > Edit Component and passed the remaining `ZO-O7` steps. On
2026-11-26, a bridge evaluation that set `active_path` and then selected the child Zone
also crashed. That evaluation combined two operations, so it does not isolate the path
setter from the selection change. [Phase 7 final](phase-07-final.md#decisions-recorded-at-the-sitting),
[Phase 7 hold 2](phase-07-ms2.md#zo-o7-begun-not-finished).

## Fixture and controls

- SketchUp 26.1.188 on macOS 26.7.1. Where enabled, the byte-verified PH-Composer RBZ
  contains 889 entries, development build `3e0a2f2d7a6b` from `862ee02c547c`.
- The synthetic SKP contains a 3 m box authored as a Zone through `ph_composer.zones.make`.
  A wrapper around the Zone Group was converted to a component, and the same definition
  placed again at an offset of `[18, 6, 0]` m. The two placement IDs are `48914` and `48915`.
  Both contain the same Zone Group, `48881`, and PH-Composer reads two `shared_definition`
  occurrences. Each extension configuration opened a copy of seed SHA-256
  `75d4a3338b15ad2698f01e49862bff658ea97b09da4782545c77a2818eb4b428`.
- Each of the four extension configurations started in a fresh SketchUp process. The
  PH-Composer-only runs with the panel closed and visible used the same process. The
  inventory recorded `loaded?` and `load_on_start?` for registered extensions and checked
  the raw Ruby loaders separately. A disabled extension stops running after restart.
  [SketchupExtension API](https://ruby.sketchup.com/SketchupExtension.html#uncheck-instance_method).
- Each trial began at the model root with the Select tool active. A native click in empty
  sky verified an empty selection. A pick at the target verified placement `48914` before
  entry. The double-click was sent as Core Graphics mouse events. For the menu control,
  a native single click selected `48914`, then System Events pressed Edit > Component (2 in
  model) > Edit Component. An entry counted when SketchUp reported `active_path` as `[48914]`.
  With PH-Composer loaded, a native click in empty sky returned to the root. With PH-Composer
  disabled, the driver reset `active_path` to `nil` in a separate bridge call after recording
  the native entry.

## Native entries

Counts include one traced trial per route per condition. The other trials used no callback
probe. No counted entry produced a crash report.

| Registered extensions loaded | PH-Composer panel | Double-click | Edit Component |
| --- | --- | ---: | ---: |
| Usual set | Visible | 6 of 6 | 2 of 2 |
| PH-Composer only | Closed | 6 of 6 | 2 of 2 |
| PH-Composer only | Visible | 6 of 6 | 2 of 2 |
| None | Unavailable | 6 of 6 | 2 of 2 |
| Usual set without PH-Composer | Unavailable | 6 of 6 | 2 of 2 |

The usual set loaded Add Location 1.8.6, AI Assistant 1.0.8, AI Render 1.2026.07.31,
BT Attribute Inspector 0.1.0, Claude Bridge 1.0.0, designPH 2.2.29, Dynamic Components
1.8.5, Migrate Extensions 1.0.1, PH-Composer 0.1.0-dev, PH-Elements Library 0.1.0,
PH-Navigator for SketchUp 0.4.0-b2, Sandbox Tools 2.3.5 and Trimble Connect 2.0.10.
The development host bridge ran in every configuration. The two runs using the usual
extension set also loaded the PH-Navigator bridge and designPH compatibility warning
helper. Those two raw scripts were parked for the PH-Composer-only and
no-registered-extension runs.

## Callback traces

Separate trace trials recorded Ruby callback entry and return with `TracePoint`, plus
selection and edit-path notifications from test Model and Selection observers. The
trace window started before the sky click. The double-click sequence below starts at the
entry marker after that click. The menu trace marks placement selection and the menu press
separately.

On all five traced double-clicks, the first `onSelectionBulkChange` followed the first
mouse-up. The second followed the second mouse-down and preceded the second mouse-up,
as did the commit and edit-path callbacks where recorded. The test observer recorded
`onActivePathChanged` 3.8 to 10.0 ms after the driver marked the second mouse-down, before
the second mouse-up in every condition. The menu control showed the same callback types,
with one bulk change at placement selection and the second during menu entry.

| Registered extensions loaded | Extension callbacks in the second mouse-down interval |
| --- | --- |
| Usual set | PH-Composer, PH-Navigator and Dynamic Components each received `onSelectionBulkChange`. PH-Composer and PH-Navigator each received `onTransactionCommit` then `onActivePathChanged`. Dynamic Components also received `onActivePathChanged`. |
| PH-Composer only, panel closed or visible | PH-Composer received `onSelectionBulkChange`, `onTransactionCommit`, then `onActivePathChanged`. |
| None | The test observers recorded a selection bulk change and an active-path change. |
| Usual set without PH-Composer | PH-Navigator and Dynamic Components each received `onSelectionBulkChange`. PH-Navigator received `onTransactionCommit` then `onActivePathChanged`. Dynamic Components also received `onActivePathChanged`. |

Every recorded Ruby callback returned. The test observers recorded both bulk changes and
the active-path change in every condition.

## Restoration and scope

The original extension configuration was restored after the no-registered-extension
run, then restored again after the usual set without PH-Composer. Both fresh processes
verified the original registered extension inventory, startup flags and raw script bytes.
The disposable Model reopened clean with the panel closed.

The fixture preserves the shared-definition structure. It omits the historical Model's
legacy option adoption and earlier copy and Undo operations. The traces describe successful
entries on the current build. The last callback in the historical crash and its cause remain
unknown.
