# Building versions: BV-S0 baseline on today's build

DATE: 2026-12-11
STATUS: Measured in SketchUp 26.1.188. Its reads were run again on main after #742 the same day ([bv-s0-main.md](bv-s0-main.md)). Awaiting Ed's limits (BV-31)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

The first run of [MEASUREMENT.md](../MEASUREMENT.md#first-run-todays-build): file size and speed with 1,
2, 5 and 10 full copies of a building in one file, each copy unique at every level, against a control with
the building at the Model root. Today's build has no version filter, so every read here reads every set:
these are the worst case the walk filter has to bring back to the one-version numbers.

Raw outputs, one JSON line per step, are in [bv-s0/](bv-s0/). Files and run folders are in gitignored
`_private/host/building-versions/bv-s0/`.

## Outcome

- **One Group of depth costs nothing measurable.** On the medium and large files the export walk,
  preflight, panel refresh, Windows read and Solve of the one-version file are within 3.5% of the
  root-level control, and save and open are no slower. Reads under 45 ms, and everything on the small
  file, move by up to 11 ms either way.
- **File size is cheap.** Each added version adds 0.75 to 0.93 times the building's own bytes, and 0.05 to
  0.75 times the one-version file.
- **Hidden versions cost the viewport nothing.** Forced redraws round the visible building take the same
  time with 0 or 9 hidden versions, and locking them changes nothing.
- **Every read grows with the number of versions,** as expected without a filter. Solve on one version
  grows too: about 12 times slower with 10 versions of the medium building.
- **Already too slow on today's build, with one building and no versions:**
  - The Windows read takes 3.9 s at 30 Zones (360 Window Units) and 42 s at 200 Zones (2,400). Each
    Unit's findings test its outline against every other Unit in the file
    (`src/ph_composer/features/windows/units/actions.rb`, `unit_row`): a plane check against all of them
    and a polygon overlap against those on its own wall plane (`placement/fit.rb`). So the time grows
    with the Units in the file and with the Units sharing a wall plane. A version stands on the same
    planes as the original, so it adds to both: one more version takes the read to 16.6 s and 167 s.
    Moved onto planes of their own, the nine copies in small-v10 read in 1.7 s instead of 11.1 s.
  - The export walk, every preflight and the panel refresh after an edit all run that read, so each takes
    the same time or more: the panel refresh after an edit is 4.5 s at 30 Zones and 46 s at 200 Zones.
  - Solve applies in 28.7 s at 200 Zones.
- **Today's copy repair** after a Ruby copy of the Building Group takes 24 s for one 30-Zone copy and
  18.7 minutes for one 200-Zone copy. Duplicate will not run it (BV-19), so this is today's cost only, not
  a forecast for Duplicate.

## Run identity

| Item | Value |
| --- | --- |
| Host | SketchUp 26.1.188, Ruby 3.2.2, macOS 26.7.1, MacBook Pro (MacBookPro18,2), Apple M1 Max, 64 GB |
| Extension | `ph_composer` 0.2.0a5, installed build `d018196dab09` from commit `2b4cf1fc7b26`, the last change under `src/` on `main` at the run. Other installed extensions left enabled, as in the host spikes |
| Fixture and driver | [#741](https://github.com/ph-composer/ph-composer-skp/pull/741) at `5d02fe25`: `tools/hostkit/versions_fixture.rb`, `versions_measure.rb`, `versions_check.rb`. Script hashes are in each log's `launch` line |
| Files | Built 2026-12-11 by the fixture at `5d02fe25`. Each file's SHA-256 is in its `identity` line. No Group definition had more than one placement in any file (`identity` refuses otherwise), and no file had a repeated Zone, Space or Window Unit id or any Zone, Face or Space finding before saving |
| Procedure | Each file in a fresh process, one bridge call per step, the panel closed until its own trial. Open time in a second fresh process on a blank file, three opens each closed by its window button. Resaves written outside Dropbox. Three runs of each timing unless noted |

## The files

| Size | Zones | Window Units | Spaces | Ventilators, Ducting groups, Piping groups | Root-level build |
| --- | ---: | ---: | ---: | ---: | --- |
| Small | 3 | 36 | 18 | 0 | under 1 s |
| Medium | 30 | 360 | 180 | 10 each | 72 s |
| Large | 200 | 2,400 | 1,200 | 60 each | 53 min (Windows 21 min, Spaces 17 min) |

Each Zone is a 12 m by 6 m by 3 m box with classified Faces, 12 Window Units of one complete Type and 6
Spaces; neighbours in a row are paired by Solve. The copies stand side by side and hidden. Placed on top of
each other, every Window Unit reads `window.overlap`, which blocks export, so the export walk would stop at
the first copy (observed in the pilot).

Small and Medium were built with 1, 2, 5 and 10 versions. **Large stops at 2.** Its first copy's repair
took 18.7 minutes, and on Medium the repair of each later copy took up to 4.8 times the first's, so 5 and
10 large versions would take hours of copy repair to build. They were not built.

## File size, save, open and memory

Bytes are the saved file; resave bytes are the same file saved again after reopening. Times are medians
with the range of three runs. Resident memory is SketchUp's after the file opened in a fresh process; a
blank file reads 572 to 589 MB.

| File | Bytes | Resave bytes | Save ms | Open ms | Memory after open, MB | Memory at end of run, MB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| small-root | 184,786 | 195,109 | 87 (75–107) | 165 (154–242) | 589 | 647 |
| small-v1 | 185,398 | 195,706 | 74 (73–78) | 157 (152–168) | 589 | 638 |
| small-v2 | 195,822 | 194,170 | 73 (68–73) | 156 (148–180) | 592 | 653 |
| small-v5 | 225,631 | 220,455 | 84 (83–99) | 230 (218–234) | 592 | 660 |
| small-v10 | 274,999 | 268,306 | 84 (83–86) | 301 (290–349) | 597 | 689 |
| medium-root | 282,080 | 311,840 | 93 (84–96) | 311 (309–322) | 600 | 714 |
| medium-v1 | 283,635 | 313,480 | 81 (78–84) | 309 (308–329) | 595 | 715 |
| medium-v2 | 383,700 | 388,329 | 90 (87–95) | 496 (484–521) | 603 | 757 |
| medium-v5 | 685,119 | 680,062 | 104 (100–105) | 1,098 (1,069–1,107) | 638 | 763 |
| medium-v10 | 1,199,325 | 1,191,619 | 134 (131–147) | 2,052 (1,993–2,078) | 686 | 799 |
| large-root | 869,902 | 916,029 | 128 (127–131) | 1,415 (1,341–1,438) | 674 | 1,072 |
| large-v1 | 873,786 | 919,961 | 124 (122–135) | 1,306 (1,292–1,321) | 679 | 1,063 |
| large-v2 | 1,529,801 | 1,562,190 | 187 (182–198) | 2,817 (2,587–2,960) | 726 | 1,082 |

The blank template is 172,068 bytes, so the building alone is 13 KB (small), 112 KB (medium) and 702 KB
(large). Each added version adds 10 KB, 102 KB and 656 KB. Open time grows by 0.6 times (medium) to 1.2
times (large) the one-version file's per added version. Memory after open grows by about 10 MB per medium
version and 47 MB for the second large one. Ten switches could not be measured: Switch does not exist yet.

## Table reads

Whole-Model reads, median ms of three runs (range in the raw logs), with the rows each read answered in
brackets. Today's reads return every version's rows.

| File | Zones | Faces | Spaces | Windows | Thermal bridges | Shading | Piping | Ducting |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| small-root | 8.2 [3] | 9.4 [18] | 13.0 [18] | 159 [36] | 1.0 [0] | 2.4 [0] | 0.6 [0] | 6.6 [0] |
| small-v1 | 5.3 [3] | 12.9 [18] | 13.9 [18] | 132 [36] | 1.0 [0] | 2.6 [0] | 0.3 [0] | 5.4 [0] |
| small-v2 | 7.6 [6] | 12.3 [36] | 23.7 [36] | 458 [72] | 1.3 [0] | 2.8 [0] | 1.2 [0] | 7.4 [0] |
| small-v5 | 13.9 [15] | 17.7 [90] | 41.5 [90] | 2,694 [180] | 1.9 [0] | 14.6 [0] | 3.4 [0] | 18.2 [0] |
| small-v10 | 24.5 [30] | 23.9 [180] | 81.9 [180] | 10,419 [360] | 5.1 [0] | 19.9 [0] | 6.3 [0] | 28.8 [0] |
| medium-root | 32.2 [30] | 31.4 [180] | 92.3 [180] | 3,942 [360] | 4.7 [0] | 19.1 [0] | 9.4 [10] | 38.7 [10] |
| medium-v1 | 35.4 [30] | 31.7 [180] | 98.9 [180] | 3,977 [360] | 5.3 [0] | 17.0 [0] | 9.6 [10] | 42.7 [10] |
| medium-v2 | 67.2 [60] | 53.3 [360] | 215.6 [360] | 16,567 [720] | 9.7 [0] | 25.9 [0] | 11.3 [20] | 97.0 [20] |
| medium-v5 | 164.3 [150] | 112.3 [900] | 555.3 [900] | 99,733 [1,800] | 19.5 [0] | 54.7 [0] | 31.6 [50] | 217.2 [50] |
| medium-v10 | 349.4 [300] | 218.7 [1,800] | 1,216.2 [1,800] | not run | 36.3 [0] | 114.7 [0] | 79.4 [100] | 457.4 [100] |
| large-root | 267.9 [200] | 234.2 [1,200] | 807.2 [1,200] | 42,316 [2,400] | 29.1 [0] | 69.6 [0] | 31.5 [60] | 294.8 [60] |
| large-v1 | 254.6 [200] | 250.7 [1,200] | 819.4 [1,200] | 41,754 [2,400] | 20.5 [0] | 75.7 [0] | 42.4 [60] | 303.8 [60] |
| large-v2 | 526.8 [400] | 400.1 [2,400] | 1,729.1 [2,400] | 166,907, one run [4,800] | 42.3 [0] | 143.6 [0] | 115.8 [120] | 663.0 [120] |

The fixture draws no Thermal bridges or Shading, so those two reads time the walk alone. One Windows read
ran per bridge call.

The Windows read depends on how many Units share a wall plane as well as on how many the file holds.
Small-v10 and medium-root both hold 360 Units, with 180 and 60 to a plane, and read in 10.4 s and 3.9 s.
Medium-root and large-root both have 60 to a plane, with 360 and 2,400 in the file, and read in 3.9 s and
42 s. Because the copies stand side by side along the rows, each copy's walls share the original's
planes, as co-located versions would. A check on small-v10, not saved, moved each hidden copy onto planes
of its own: the read fell from 11.1 s to 1.7 s, with no finding on any Unit
([log](bv-s0/off-plane-small-v10.jsonl)). On a file where one run passed 100 s, the rest were not run (medium-v5's third run,
large-v2). On medium-v10, which has twice medium-v5's Units, the Windows read was not run.

## Export walk, preflight, panel refresh and Solve

The export walk is `Export::Collection.build`, the extraction every contributor reads, without the
translation; it completed on every file where it ran. Preflight is every contributor's preflight. The panel
refresh is from a Ruby edit (a 1 mm move of a Group outside the building, in its own operation) to the
panel's last frame, through the interaction probe: it starts at the commit, not at a pointer-up, so it is
not comparable with the December pointer table. Every observed refresh ran 32 whole-inventory handlers.
Solve runs on the visible building's Zones alone, with their pairs retired before each run so each apply
does the work.

| File | Export walk ms | Preflight ms | Panel refresh ms | Solve preview ms | Solve apply ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| small-root | 128 (127–146) | 177 (175–177) | 218 (205–225) | 3.9 | 17.1 |
| small-v1 | 132 (126–134) | 188 (181–191) | 214 (208–224) | 3.0 | 16.6 |
| small-v2 | 448 (443–456) | 551 (550–553) | 575 (558–588) | 4.6 | 29.5 |
| small-v5 | 2,706 (2,701–2,772) | 2,969 (2,959–2,979) | 3,000 (2,981–3,052) | 13.5 | 64.8 |
| small-v10 | 11,079 (10,773–11,190) | 11,362 (11,314–11,516) | 11,114 (10,794–11,478) | 28.0 | 124.8 |
| medium-root | 3,974 (3,956–3,981) | 4,564 (4,563–4,566) | 4,394 (4,314–4,597) | 86.3 | 738.7 |
| medium-v1 | 3,980 (3,977–3,985) | 4,656 (4,636–4,663) | 4,492 (4,364–4,676) | 88.7 | 727.1 |
| medium-v2 | 16,079 (16,070–16,263) | 17,968 (17,668–18,180) | 16,609 (16,515–18,218) | 252.1 | 1,703.7 |
| medium-v5 | not run | not run | not run | 739.5 | 4,010.3 |
| medium-v10 | not run | not run | not run | 1,637.2 | 8,631.0 |
| large-root | 42,512 (42,091–42,621) | 49,420 (49,123–49,468) | 45,975 (43,191–47,913) | 3,220.3 | 28,707.5 |
| large-v1 | 42,617 (42,482–43,056) | 47,728 (47,680–47,974) | 45,921 (44,575–48,282) | 3,174.4 | 28,900.8 |
| large-v2 | not run | not run | not run | 9,624.3 | 64,621.2 |

The walk, preflight and panel refresh were not run where the Windows read passed 100 s: each includes that
read. The first medium-v2 run stopped each panel capture 8 s after the edit, before its snapshot finished,
so the file was measured again with the wait set from its Windows read
([first log](bv-s0/measure-medium-v2-first.jsonl)); open time is from the first run, whose three opens
completed (the rerun's third close did not find its window).

## Viewport

Forced redraws (`view.refresh`) with the camera moved round the visible building 36 times, and ten
selections of a Zone, median ms. A Ruby redraw, not a native orbit or a GPU frame time.

| File | Others hidden | Hidden and locked | All versions framed | Selection |
| --- | ---: | ---: | ---: | ---: |
| small-v1 | 1.9 | none hidden | 1.6 | 1.9 |
| small-v10 | 2.6 | 1.7 | 2.1 | 2.7 |
| medium-v1 | 9.9 | none hidden | 9.8 | 11.0 |
| medium-v10 | 9.7 | 9.8 | 9.6 | 11.1 |
| large-v1 | 62.2 | none hidden | 62.0 | 71.0 |
| large-v2 | 65.3 | 65.2 | 71.8 | 81.4 |

## Today's copy repair

Each copy is one operation: a Ruby copy of the Building Group, made unique at every level (40, 411 and
2,721 Groups at the three sizes), with the version's records written on it. Today's build then repairs the
copy on its own timer: Zones get new ids and lose their pairs, Spaces new ids. Times are each repair pass
alone, recorded on their own line as MEASUREMENT.md asks, and are not Duplicate's cost.

| Size | Copy operation, ms | Zones repair, s | Spaces repair, s |
| --- | --- | --- | --- |
| Small, 2nd to 10th copy | 40 to 125 | 0.10 to 0.43 | 0.18 to 0.81 |
| Medium, 2nd to 10th copy | 547 to 2,641 | 8.9 to 42.3 | 14.8 to 75.5 |
| Large, 2nd copy | 13,441 | 432.6 | 692.0 |

Each repair pass grows with the versions already in the file. The Window Unit watcher ran no pass, yet no
Unit id repeated after the copies; what gave the copied Units new ids was not traced.

## Not measured in BV-S0

| Row of "What to measure" | Why |
| --- | --- |
| Duplicate | Its recipe is timed in BV-S1, after the glue and Volume check (BV-54) |
| Switch and Delete | They do not exist until BV-S3 |
| Edit of a shared Type | The lookup does not exist until BV-S5 |
| Memory after ten switches | Switch does not exist |
| Large with 5 and 10 versions | Not built: one copy's repair took 18.7 minutes (above) |
| Windows-read rows past 100 s | Stopped after one run, as described above |
