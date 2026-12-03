# Panel interaction latency on synthetic Models

DATE: 2026-12-03
STATUS: Complete on the proving host.
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/631

SketchUp 26.1.188 for macOS with Ruby 3.2.2 loaded the byte-verified
`cb109bd1118d` package. These were disposable 42- and 167-Zone synthetic Models
with 252 and 1,002 Faces and verified hosted Window Units.

- **PL01-42 and PL01-167** recorded 45 accepted Zone/Face gestures per Model across open,
  minimized and closed panel conditions. Exact occurrence paths, Face and
  bounding Edge selections, and edit-path entry and exit all matched. The
  pure gestures ran zero whole-Model snapshot inventory queries.
- **PL02-42 and PL02-167** recorded 450 accepted native edits per Model. Every open five-segment
  Line reached the expected endpoints at 250 ms input spacing. Move, Push/Pull,
  Hide and Show reached the expected geometry or visibility. Minimized edit trials
  ran zero background snapshot work. The maximum scaling difference was 21.6 ms
  in added main-thread timer-gap p95. The later-input gate also passed.

See the [archived packet](../../archive/panel-interaction-latency.md#p5-final-native-acceptance)
for the installed build, protocol, numeric gates and Orbit measurements. Raw
models, records and native captures remain private.
