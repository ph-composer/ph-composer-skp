# Which switches of Model SketchUp announces

DATE: 2026-12-29
STATUS: Measured. The checks of the fix are in the results comment on [#1054](https://github.com/ph-composer/ph-composer-skp/issues/1054).
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1054](https://github.com/ph-composer/ph-composer-skp/issues/1054)

SketchUp 27.0.300 and 26.1.188 on macOS, PH-Composer 0.2.0a5 at commit `55e4f61e`, synthetic Models only. Every
callback of the extension's observers was logged, with an extra App, Model and Pages observer. A 20 ms timer read
`Sketchup.active_model` to show when it really changed. Clicks were real pointer clicks on tabs, one at a time.
These are development observations. No row was added to the native case ledger.

## Answer

`onActivateModel` fires on every tab click, until a file fails to open. From then on it is silent, for every
observer and in both versions, until another file opens. The first run on the same day saw the silent state: it had
answered No to SketchUp's Read-Only question just before its tab clicks.

## SketchUp 27.0.300

| Step | Switches | `onActivateModel` | Panel |
| --- | --- | --- | --- |
| Tab clicks, SketchUp in front | 24 | 24 | Followed each one |
| Tab clicks with another application in front, plain and with Command | 4 | 4 | Followed |
| The same five clicks through the GUI controller the first run used | 5 | 5 | Followed |
| Between the main window and a tab pulled out into its own window: tab, title bar and viewport clicks | 9 | 9 | Followed |
| After No to the Read-Only question | 11 | 0 | Stayed on the old Model |
| After a damaged file | 2 | 0 | Stayed |
| After a missing file | 2 | 0 | Stayed |
| After the next file opened | 4 | 4 | Followed again |

- In the silent state no other callback marks a switch: not selection, view, tools, tags, rendering, Scenes,
  transactions or a new `AppObserver`. The failed open itself fires `onCloseModel` for an untitled Model.
- Clicking the panel did not correct it when the panel already had the focus: the page then sends nothing.
- A write sent by the page for the Model it still showed was refused with `session.inactive`, "Nothing was
  written". Neither Model changed, and the panel then moved to the active Model.
- Closing the last Model calls `onActivateModel(nil)`. The observer raised on it, so the panel kept the closed Model.
- Opening an already open file from Finder activates it and fires `onOpenModel`, with no question.
- The page reported `visible` with the panel minimized, SketchUp hidden, or another application's window over it.
- The PH-Composer toolbar starts as a small floating window over the tab strip. A tab under it cannot be clicked.

## SketchUp 26.1.188

Raising a Model's window fired `onActivateModel` in 6 of 6 switches. After a damaged file it fired in 0 of 4, and it
came back once another file opened. So the callback alone is not enough in 2026 either.

## What follows from it

While a Model is open, PH-Composer compares the active Model with the last one reported, in both versions
(`src/ph_composer/session/active_model_watch.rb`). No version test is needed. The check ran only with the panel open
until [#1058](https://github.com/ph-composer/ph-composer-skp/issues/1058).
