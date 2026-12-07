# METr piping calculation method after PHX 1.61.9

December 6, 2026. Consumer check for [issue #677](https://github.com/ph-composer/ph-composer-skp/issues/677),
following the [METr export acceptance](metr-export-2026-12-05.md) of December 5.

## Host

SketchUp 26.1.188 on macOS. Installed `main` at `a0c645c9` by `make install`: build `d2ca3fa311f7`, all 896
RBZ entries verified, PHX 1.61.9 and honeybee-ph 1.33.77 vendored. The installed `build.json` read
commit `a0c645c9` from the running process.

## Export

The same real project model as on December 5 (private, `_private/`; a copy, SHA-256 prefix `307beaba`,
unchanged before and after, never saved). It was exported through the agent route with a labelled
approved-location stand-in, revoked afterwards (0 left). Outcome `export.complete`, METr exporter findings 0.

METr `distrib` of the one System, before and after:

| Key | 2026-12-05, PHX 1.61.1 | 2026-12-06, PHX 1.61.9 |
| --- | --- | --- |
| `cmpW` | 4 | 3 |
| `ufW` | 2 | 2 |
| `pdW` | 1 | 5 |
| `sfeW` | 1 | 2 |
| `hwfeW` | 1 | 0.95 |

## In METr

METr v1.98/2.75 at metr.c3rro.com in the app's built-in browser, units IP, already signed in. The file was
loaded through Project > Locally > Load. The native file chooser was replaced in the page by the exported
file, and the replace-project confirm was set to return OK.

The file imports. Its METr check reported one message, the shading-factor inconsistency it also gave on
December 5. System1 > Distribution > DHW: "Calculation method individual pipes" reads **Hot water piping
calculator (unit method)**. On December 5 this field was blank. The table below it shows the design flow
temperature of 140 °F and the circulation pipe length, heat loss coefficient, room temperature and running
hours as exported.

The Hot water piping sub-tab and the Count of units or floors field were not read.

## Closeout

SketchUp quit cleanly, with the copy unmodified. The original model is unchanged (`307beaba`). No file was
left in `~/Documents`. Screenshots are kept privately in `_private/host/issue-677/`.
