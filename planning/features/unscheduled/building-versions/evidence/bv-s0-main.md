# Building versions: BV-S0's reads on main, after the Windows read fix

DATE: 2026-12-11
STATUS: Measured in SketchUp 26.1.188. Awaiting Ed's limits (BV-31)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

[BV-S0](bv-s0-baseline.md) measured a build that predates the Windows read fix
([#742](../../../../archive/windows-read-neighbour-cost/README.md)). This run repeats its reads on main's build, on
the same thirteen files, so the limits (BV-31) can be set from current numbers. File size, save, open, memory
and the viewport depend on geometry, which has not changed, and were not run again: BV-S0's figures stand.

Raw outputs, one JSON line per step, are in [bv-s0-main/](bv-s0-main/). The driver and file copies are in
gitignored `_private/host/building-versions/bv-s0-main/`.

## Outcome

- **Every result is the same as BV-S0's.** On every file the table reads answered the same rows, the export
  walk completed with the same records, and preflight gave the same findings by code. On the files where
  BV-S0 could not run the walk (medium-v5, medium-v10, large-v2), the records and findings are the
  one-version file's multiplied by the number of versions, with these exceptions, which are the same on
  medium-v2 in BV-S0:
  - The Model-wide records and findings stay at one: site, segments, programs, schedules, window
    constructions, and the climate and program-count findings.
  - The Ducting and Piping export records and the `ducting.run_missing`, `ducting.ventilator_unexported`,
    `mechanical.item_unserved` and `piping.system_unexported` findings stay at the one-version count, though
    the Ducting and Piping table rows multiply.
  - `face.boundary_unassigned` appears only with copies: today's copy repair leaves it on copied Zones.
- **The Windows read and the export walk now grow in step with the versions.** At one building the
  Windows read is 4 (small), 13 (medium) and 21 (large) times faster than in BV-S0. With 10 versions it is 10 times the one-version
  read (medium: 306 ms to 3.1 s), where BV-S0's grew 25 times with 5.
- **Preflight and the panel refresh after an edit are now the slowest reads.** At one large building they
  take 8.0 s and 7.8 s, against 47.7 s and 45.9 s in BV-S0. They also grow faster than the versions do:
  with 10 medium versions they take 13 and 16 times the one-version file's.
- **Two preflights account for most of that growth** (split below):
  - Spaces: 254 ms at one medium building, 5.1 s with 10 (20 times).
  - Programs: 337 ms at one medium building, 3.8 s with 10 (11 times).
- **Solve did not change.** It was outside #742: apply takes 31 s at one large building, against 29 s in BV-S0.
- **One Group of depth costs little, but two large readings sit on a 10% line.** Against the root-level
  control, the export walk, preflight, panel refresh, Windows read and Solve are within 5.4% on medium. On
  large they are within 10%: the panel refresh is 9.7% slower and Solve apply 9.0% faster. The table reads
  are within 7% on medium. On large, Ducting is 13% slower (37 ms) and Piping 16 ms slower. On small,
  everything is within 5 ms.

## Run identity

| Item | Value |
| --- | --- |
| Host | SketchUp 26.1.188 on the BV-S0 machine (MacBook Pro, M1 Max, 64 GB, macOS 26.7.1) |
| Extension | `ph_composer` 0.2.0a5, installed build `b6cf631786be` from commit `68610d0f7049`, the last change under `src/` on `main` (#745). The build was read in every file's `identity` line, the driver stops if it changes, and a check after SketchUp quit found the same build still installed (`installed-build-end.json`). Other installed extensions left enabled, as in BV-S0 |
| Driver | `versions_measure.rb`, `versions_check.rb` and `interaction_probe.rb` on `main` at `9ddd23a1`, byte-identical to BV-S0's (hashes in each `launch` line). The per-file script is BV-S0's `measure.sh`, with the size, save, open, memory and viewport steps removed and a stop if the build is not main's |
| Files | Copies of BV-S0's thirteen files. Each copy's SHA-256 matches BV-S0's `identity` line |
| Procedure | As BV-S0: each file in a fresh process, one bridge call per step, three runs of each timing, Windows reads one per bridge call. The panel trials waited twice the slower of the Windows read and preflight, so no capture stopped before its snapshot finished (every capture had one frame and no incomplete snapshot) |
| Time | 2026-12-12 04:01Z to 04:36Z, then the preflight split to 04:45Z |

## Table reads

Whole-Model reads, median ms of three runs, with the rows each read answered in brackets. The Windows
read is the median of three single runs. Ranges are in the raw logs.

| File | Zones | Faces | Spaces | Windows | Thermal bridges | Shading | Piping | Ducting |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| small-root | 2.7 [3] | 3.1 [18] | 8.9 [18] | 28.8 [36] | 0.4 [0] | 1.0 [0] | 0.6 [0] | 2.6 [0] |
| small-v1 | 3.4 [3] | 3.5 [18] | 10.0 [18] | 29.9 [36] | 0.3 [0] | 1.2 [0] | 0.4 [0] | 2.8 [0] |
| small-v2 | 8.0 [6] | 16.6 [36] | 18.7 [36] | 69.6 [72] | 1.7 [0] | 6.4 [0] | 1.5 [0] | 4.9 [0] |
| small-v5 | 11.0 [15] | 10.5 [90] | 46.6 [90] | 149 [180] | 1.4 [0] | 5.4 [0] | 3.7 [0] | 12.3 [0] |
| small-v10 | 20.8 [30] | 18.6 [180] | 91.5 [180] | 269 [360] | 3.5 [0] | 9.7 [0] | 5.9 [0] | 24.1 [0] |
| medium-root | 35.1 [30] | 31.4 [180] | 98.0 [180] | 297 [360] | 2.4 [0] | 12.3 [0] | 6.4 [10] | 41.2 [10] |
| medium-v1 | 32.8 [30] | 31.4 [180] | 105 [180] | 306 [360] | 2.8 [0] | 11.7 [0] | 5.6 [10] | 43.8 [10] |
| medium-v2 | 70.8 [60] | 55.4 [360] | 227 [360] | 604 [720] | 7.1 [0] | 24.3 [0] | 12.1 [20] | 80.6 [20] |
| medium-v5 | 180 [150] | 118 [900] | 572 [900] | 1,534 [1,800] | 16.3 [0] | 59.0 [0] | 32.3 [50] | 219 [50] |
| medium-v10 | 369 [300] | 240 [1,800] | 1,269 [1,800] | 3,055 [3,600] | 29.3 [0] | 111 [0] | 83.2 [100] | 465 [100] |
| large-root | 272 [200] | 257 [1,200] | 820 [1,200] | 2,133 [2,400] | 21.2 [0] | 72.0 [0] | 29.3 [60] | 286 [60] |
| large-v1 | 261 [200] | 253 [1,200] | 847 [1,200] | 2,022 [2,400] | 21.1 [0] | 77.1 [0] | 45.2 [60] | 323 [60] |
| large-v2 | 562 [400] | 403 [2,400] | 1,886 [2,400] | 4,446 [4,800] | 45.6 [0] | 162 [0] | 111 [120] | 666 [120] |

Only the Windows read changed. #742 touched none of the other seven. On the medium and large files the
Zones, Faces and Spaces reads are within 10% of BV-S0's, and the reads under 50 ms move by up to 27%. On the
small files, at a few ms, they move by up to 10 ms. medium-v10's Windows read, which BV-S0 did not run, now
completes in 3.1 s.

## Export walk, preflight, panel refresh and Solve

Medians with the range of three runs, measured as in [BV-S0](bv-s0-baseline.md#export-walk-preflight-panel-refresh-and-solve).
The BV-S0 column repeats its median, or "not run" where its Windows read passed 100 s.

| File | Export walk ms | BV-S0 | Preflight ms | BV-S0 | Panel refresh ms | BV-S0 | Solve preview ms | Solve apply ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| small-root | 28 (27–30) | 128 | 72 (70–82) | 177 | 102 (98–119) | 218 | 2.4 | 21.6 |
| small-v1 | 28 (28–29) | 132 | 77 (75–80) | 188 | 99 (93–115) | 214 | 2.5 | 19.2 |
| small-v2 | 71 (67–76) | 448 | 151 (143–174) | 551 | 190 (177–191) | 575 | 6.5 | 31.8 |
| small-v5 | 115 (112–141) | 2,706 | 373 (362–375) | 2,969 | 399 (381–408) | 3,000 | 14.1 | 71.0 |
| small-v10 | 229 (216–234) | 11,079 | 756 (749–758) | 11,362 | 796 (796–804) | 11,114 | 31.4 | 133 |
| medium-root | 258 (255–262) | 3,974 | 936 (917–974) | 4,564 | 825 (770–859) | 4,394 | 95.1 | 779 |
| medium-v1 | 259 (258–261) | 3,980 | 986 (970–991) | 4,656 | 837 (795–883) | 4,492 | 96.9 | 821 |
| medium-v2 | 507 (494–540) | 16,079 | 2,013 (1,957–2,035) | 17,968 | 1,736 (1,706–1,788) | 16,609 | 240 | 1,590 |
| medium-v5 | 1,291 (1,249–1,295) | not run | 5,472 (5,382–5,516) | not run | 5,170 (5,135–5,374) | not run | 777 | 4,144 |
| medium-v10 | 2,653 (2,636–2,662) | not run | 12,820 (12,726–12,847) | not run | 13,550 (13,415–13,809) | not run | 1,795 | 9,808 |
| large-root | 1,657 (1,639–1,848) | 42,512 | 7,984 (7,977–8,098) | 49,420 | 7,074 (6,954–7,368) | 45,975 | 3,446 | 33,739 |
| large-v1 | 1,723 (1,686–1,751) | 42,617 | 7,972 (7,929–8,106) | 47,728 | 7,757 (7,748–8,247) | 45,921 | 3,432 | 30,709 |
| large-v2 | 3,682 (3,646–3,708) | not run | 20,502 (19,917–20,925) | not run | 21,058 (21,007–21,487) | not run | 10,216 | 69,200 |

Every panel refresh ran 32 whole-inventory handlers, as in BV-S0. On the medium and large files Solve's
preview and apply are within 14% of BV-S0's, apart from large-root's apply at 34 s against 29 s, though
Solve's code did not change. On the small files, at a few ms, they move by up to 8 ms.

## Preflight by contributor

Each export contributor's preflight query alone, median ms of three runs, on medium-v1, medium-v10 and
large-v1 in fresh processes after the main run (`preflight_split.rb` in the run folder, the same calls as
`Export.preflight_findings`; [log](bv-s0-main/preflight-split.jsonl)). The contributors add up to within
7% of the preflight measured above. Those under 100 ms on all three files are left out.

| Preflight | medium-v1 | medium-v10 | Growth with 10 versions | large-v1 |
| --- | ---: | ---: | ---: | ---: |
| Spaces | 254 | 5,144 | 20 times | 2,947 |
| Programs | 337 | 3,794 | 11 times | 2,664 |
| Windows | 203 | 2,017 | 10 times | 1,420 |
| Piping | 39 | 474 | 12 times | 328 |
| Ducting | 42 | 470 | 11 times | 320 |
| Mechanical | 37 | 402 | 11 times | 289 |
| Zones, Faces, Thermal bridges, Shading, together | 68 | 571 | 8 times | 503 |
| All | 986 | 12,820 | 13 times | 7,972 |

The Spaces preflight grows faster than the Spaces in the file: ten times the Spaces (medium-v10) take
twenty times as long, and 6.7 times (large-v1) take twelve times. The others grow about in step with the
versions. Why the Spaces and Programs preflights cost what they do was not traced.

The panel refresh after an edit takes 0.85 to 1.06 times the preflight on every medium and large file. It
was not split by handler, so which of its 32 handlers carries the time is not measured.
