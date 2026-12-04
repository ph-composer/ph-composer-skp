# Heat pump assignment findings

December 4, 2026. [Issue #618](https://github.com/ph-composer/ph-composer-skp/issues/618) and
[PR #658](https://github.com/ph-composer/ph-composer-skp/pull/658).

## Isolated Ruby benchmark

On an Apple M1 Max with Ruby 3.2.2, the driver passed one exported Zone, one
indoor unit, and one outdoor unit per assignment to `HeatPumpPlan.unit_findings`.
Every Zone was in one Building Segment and there were no excluded Zones. Each
size returned zero findings before the seven timed calls. Times are medians.

| Zones and units per kind | Baseline | Indexed |
| ---: | ---: | ---: |
| 250 | 16.393 ms | 0.411 ms |
| 500 | 66.022 ms | 0.829 ms |
| 1,000 | 259.166 ms | 1.911 ms |

The focused heat pump suite passed on Ruby 2.7.2 and 3.2.2 with 29 tests and 359
assertions per run. A seeded comparison returned identical ordered findings
for 1,000 mixed assignment sets. The local `make ci` gate passed with 3,769 Ruby
tests, 1,289 JavaScript tests, and 531 Python tests passing. One optional
test skipped in each of the Ruby and Python suites.

## SketchUp results

SketchUp 26.1.188, Ruby 3.2.2, macOS 26.7.1. Fresh processes loaded the
baseline build `3e0a2f2d7a6b` from `bca0033651ee` and candidate build
`1b989f3c4789` from `aa847795c60d`. Each matched all 889 files of its installed
RBZ. The candidate RBZ SHA-256 was
`a4b7512db2cf0f5fae974c007b8e7d2ac03f087d09ab48962f3465b1510c3fea`.

The same untouched synthetic SKP was opened for both runs. It held 167 Zones,
with 84 in the first Building Segment, 82 in the second, and one excluded.
There were 168 indoor and 168 outdoor units, one outdoor unit shared by
two Segments, and one spare indoor and outdoor pair. The fixture SHA-256 was
`509f4ee37f4ef6e51a7117c5b0640dbcca706c2ed6082a4984be2dcd588f92b2`
before and after the runs.

The public queries ran on the SketchUp main thread with the panel closed.
After one warm-up, each query ran 11 times. Full responses matched byte for
byte after serialization, including both blends and all five heat pump
findings. The findings covered one excluded Zone, one outdoor unit crossing
Building Segments, and three unpaired units.

| Query | Baseline median (range) | Candidate median (range) |
| --- | ---: | ---: |
| Heat Pumps Blended | 189.455 ms (175.858 to 212.856) | 176.596 ms (171.303 to 203.456) |
| Mechanical preflight | 198.587 ms (187.920 to 219.769) | 196.748 ms (190.766 to 218.838) |

The timing ranges overlap for both full reads. The isolated benchmark
establishes the improvement in the assignment helper. The host run verifies
the installed build's query results and covers the targeted read portion of
M08.
