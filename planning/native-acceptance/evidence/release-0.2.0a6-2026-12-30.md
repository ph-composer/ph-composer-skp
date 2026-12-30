# 0.2.0a6 release check

DATE: 2026-12-30 (New York)
STATUS: Draft checked in SketchUp 2026 and 2027. Not published yet.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1055](https://github.com/ph-composer/ph-composer-skp/issues/1055)

| Item | Value |
| --- | --- |
| Tag and commit | `v0.2.0a6` on `398e450c8185c6fed677b3a13f96e9faa11f1a44`, version bump [PR #1085](https://github.com/ph-composer/ph-composer-skp/pull/1085) |
| Release workflow | [Run 52756535439](https://github.com/ph-composer/ph-composer-skp/actions/runs/52756535439), succeeded |
| Asset | `ph_composer.rbz` |
| Build | `cea7d26674b5` |
| SHA-256 | `b449c99ccbc522e656753b2fb8fd1d8db41e09c8af6886998a45bc5e8c389d69` |

## Host check, SketchUp 26.1.188 and 27.0.300 on macOS

The development bridge was off in both versions until step 5.

1. **Uninstall.** Extension Manager removed 0.2.0a5 from 2026 and a development build from 2027. No file of PH-Composer was
   left in either Plugins folder, and the Extensions menu had no PH-Composer entry.
2. **Install.** The draft's file was installed through Extension Manager in both. All 1,096 files match the asset, with none extra.
3. **After a restart.** Help & Diagnostics showed `PH-Composer 0.2.0a6 · Build cea7d26674b5` and **Supported** in both. The
   panel opened and named the Model.
4. **Export HBJSON** from the panel wrote the HBJSON and the Export report in both. The two HBJSON files hold the same data.
5. With the bridge back, `release_check.py --rbz` on this asset ended with `PASS` in 26 s.

In 2027 the first try at step 4 failed: the GUI controller had left a SketchUp menu open, which takes every click. A
sample of the process showed SketchUp waiting in that menu. After a restart, real pointer clicks worked on every tab tried.

## A Model made with 0.2.0a5

Made in 26.1.188 with the published 0.2.0a5: two Zones, a Space, an Assembly on every Face, and a Window.

- It opened in both versions with no notice about records.
- After 0.2.0a6 exported and saved it in 2027, all 52 record dictionaries were there. 50 were unchanged. The other two are the
  Faces that touch, which the export had matched to each other.
- Against the HBJSON that 0.2.0a5 wrote, the differences are that match, the keys that honeybee-ph 2 renamed or added, and ids.
- Opening a Model saved by 0.2.0a6 in 0.2.0a5 was not tried.

## The note on changed METr results

The [note](../../features/unscheduled/release-notes-metr-results.md) was drafted at `1aaad8f1`. The 19 test extractions that
export a file were converted to METr with the code of that commit and of this tag. Apart from ids and dates, no value differs.

## Left to do

Publish, check the permanent download link, rebuild the website with the version table, and add the row to the
[project status](../../STATUS.md#releases).
