# The rest of the SketchUp 2027 checks on macOS

DATE: 2026-12-29
STATUS: Measured. This finishes `SU27-02`. The fixes it calls for are not made here.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1050](https://github.com/ph-composer/ph-composer-skp/issues/1050)

SketchUp 27.0.300 (Ruby 3.4.9, Chromium 149) and 26.1.188 (Ruby 3.2.2, Chromium 137), both open on one Mac,
PH-Composer 0.2.0a5 at `f6e26b7c` in both. Synthetic Models only. Clicks and keys were real macOS input events,
sent with SketchUp in front. What was drawn was read from captures of SketchUp's own windows. These are
development observations. No row was added to the native case ledger.

In this file "2027" means 27.0.300 and "2026" means 26.1.188.

## Defects found

| | What happens | Where | Severity |
| --- | --- | --- | --- |
| A | **SketchUp 2027 ends without warning when exports are repeated.** Changes since the last save or autosave are at risk | `RuntimeHost` and SketchUp 2027 together | High |
| B | Cmd-A, Cmd-C, Cmd-X and Cmd-V do nothing in a panel text field in 2027 | SketchUp 2027, in every HtmlDialog | Medium |
| C | `sill=` and `offset=` cannot be typed for the Place Window tool in 2027 | `Placement::ToolMeasurements` and SketchUp 2027 together | Medium |
| D | A secret that the other SketchUp version stored can be replaced, and then not read back | `CredentialStore::Keychain#write` | Low |

### A. The export crash

An export opens a small runtime window and closes it when it ends. Ruby later frees the closed window's object.
In 2027, freeing it runs SketchUp code that looks a value up in a Ruby Hash. The first such lookup on a Ruby
thread creates an object, and Ruby 3.4.9 stops the whole process when an object is created while it is freeing
memory. So the crash needs three things: a dialog with an `on_closed` callback, nothing left that refers to it, and
memory being freed on a Ruby thread that is not the main one. The runtime's file server has such threads, and so
does Agent Access.

| Test | 2027 | 2026 |
| --- | --- | --- |
| Six plain dialogs with a callback, closed and dropped, then `GC.start` on a new thread | **Crashed**, 1 of 1 | No crash, 1 of 1 |
| The same six, `GC.start` on the main thread | No crash, 1 of 1 | No crash, 1 of 1 |
| Six dialogs without a callback, `GC.start` on a new thread | No crash, 2 of 2 | No crash, 2 of 2 |
| Runtime started and stopped again and again, as built | **Crashed on the second start** | 20 of 20 passed |
| The mixed-use Model exported again and again, as built | **Crashed on the third export** | 8 of 8 passed |
| Runtime started and stopped, closed windows kept in a list | 20 of 20 passed | |
| The mixed-use Model exported, closed windows kept in a list | 8 of 8 passed | |

SketchUp 2027 ended five times in all: the three bold rows, an earlier loop of runtime starts, and a later export for
which the test code had emptied its list of kept windows by mistake. All five crash reports show the
same calls on the thread that stopped:

```text
rb_bug < newobj_slowpath_wb_protected < rb_ident_hash_new < exec_recursive < obj_any_hash < rb_hash_aref
  < SketchUp UnregisterRubyObject < RubyHtmlDialog OnClosedCallback::~OnClosedCallback
  < RubyHtmlDialog::Dialog::~Dialog < rb_gc_obj_free < gc_sweep_plane
```

The panel, Agent Access and Help windows are not affected. Their callbacks refer to the dialog, so Ruby never
frees it. `RuntimeHost` refers to it through `@dialog`, which `stop` clears.

**Proposed fix:** keep every closed runtime window in a list for the life of the process, or open one window and use it again. About
10 lines in `runtime_host.rb` and tests, with no version test. A kept window also keeps its callback, and through it the runtime, the
export task and the Model's session. So `stop` must let go of `@on_message`, and a test must show that a closed Model's session is freed after
repeated exports. The host runs above did not measure that. Until this is fixed, an export in 2027 can end SketchUp.

A short script repeats it in a Model with nothing to lose:

```ruby
# In one call, then wait for the windows to open.
note = proc {}
$dialogs = Array.new(6) { UI::HtmlDialog.new(:width => 200, :height => 100).tap { |d| d.set_html("x"); d.set_on_closed(&note); d.show } }
# In a second call.
$dialogs.each(&:close); $dialogs = nil
# In a third.
Thread.new { GC.start }.join
```

### B. Clipboard keys in the panel

| Key in a text field of the panel | 2026 | 2027 |
| --- | --- | --- |
| Cmd-A | Selects all | Nothing |
| Cmd-C, Cmd-X | Copies, cuts | Nothing, and the clipboard is unchanged |
| Cmd-V | Pastes | Nothing, and the page gets no `paste` event |
| Right-click, Paste | Not tried | Pastes |
| Cmd-Z | Undoes nothing | Undoes nothing |

Each key was tried once per version, and Cmd-A twice. In 2027 Cmd-V also failed with input from System Events, with
Control in place of Command, and in a plain dialog that has nothing to do with PH-Composer. The Model did not change.

**Proposed fix:** report it to Trimble, and let the page do the work when SketchUp does not. In 2027 the page could select all, copy
and cut by itself from the key press. It could not paste: `execCommand("paste")` answered false, and reading the
clipboard waits for a permission nobody is asked for. Ruby would have to read the clipboard for it. About 25
lines of JavaScript and 10 of Ruby. If the page acts only when no `paste` event follows the key, it needs no version test.

### C. Measurements that begin with a letter

| In a tool that takes typed values | 2026 | 2027 |
| --- | --- | --- |
| Click in the Measurements box, type `sill=1m`, Return | The tool gets `sill=1m` | Each letter is a SketchUp shortcut. The `m` starts Move and the tool ends |
| The same after a double click, or with a value already shown | The tool gets it | The same failure |
| Type `sill=1m` without clicking in the box | The shortcuts run | The shortcuts run |
| Type `1m`, or `=1m` | The tool gets it | The tool gets it |

A click in the box does not move the keyboard to it in 2027. Accessibility confirmed that the click was on the box and that the box
was enabled. Set Height is not affected, because its values begin with a digit.

**Proposed fix:** accept values that begin with a digit in both versions, such as `1m` for the sill and `1m offset`, and change the hint.
About 5 lines, no version test.

### D. Secrets stored by the other version

With macOS prompts turned off for the test, reading a secret that the other version had stored was refused with
status -25293, in both directions. With prompts on, macOS would ask for the login password. Replacing the secret was
allowed, but the version that replaced it could then not read it either. Deleting it was allowed.
It matters only if a provider uses the same connection id in both versions.

**No fix is proposed yet.** Deleting the item and adding it again would give the new version the right to read it, but a crash between the two
steps would lose the secret. `CredentialStore` now replaces it in one call to prevent exactly that. One item per SketchUp version is an
alternative. Either needs the interrupted-write check first.

**Settled 2026-12-30:** one item per version ([#1064](https://github.com/ph-composer/ph-composer-skp/issues/1064), [PR #1086](https://github.com/ph-composer/ph-composer-skp/pull/1086)).
Checked on build `aa626601` in 26.1.188 and 27.0.300, with one connection id for both, synthetic values and macOS prompts
turned off for each call:

| Step | Result |
| --- | --- |
| 2026 writes and reads. 2027 reads, writes and reads. 2026 reads again | 2027 first found nothing. Then each read its own value |
| Both replace their value, and both restart | Each read its new value |
| 2027 is ended by force while it replaces a 2,000-byte value over and over | The next process read one whole value. One try |
| 2027 deletes | The value of 2026 was still there. No synthetic item was left at the end |

Not run: a sign-in through the PH-Elements connector in both versions, which is part of case `LH1`.

## 1. Ruby threads

PH-Composer's own servers are not slow in 2027. The development bridge is, because it never gives its threads
time to run.

SketchUp runs Ruby threads only while the main thread waits. The product's servers run a timer
that sleeps for 0.5 ms every 0.1 s when idle, and for 5 ms at shorter intervals when busy. The development bridge has a timer that never sleeps.
In 2026 the bridge looked fast because a live agent token kept the Agent Access timer running.

| Request to the development bridge | Median | Worst | Requests |
| --- | --- | --- | --- |
| 2027, no agent token | 1,322 ms | 1,432 ms | 25 |
| 2027, with a 0.5 ms sleep every 0.1 s | 51 ms | 100 ms | 25 |
| 2027, with `Thread.pass` in place of the sleep | 256 ms | 1,116 ms | 25 |
| 2027, Agent Access running | 50 ms | 56 ms | 20 |
| 2026, Agent Access running | 50 ms | 55 ms | 25 |
| 2026, Agent Access stopped for the test | 356 ms | 404 ms | 20 |

**Proposed fix:** add `sleep(0.0005)` to the bridge's timer in `tools/hostkit/host_bridge.rb`. One line.

The real Agent Access listener, one new connection per request, 30 requests each. "Front" is with SketchUp in front.

| Request | 2027 behind | 2027 front | 2026 behind | 2026 front |
| --- | --- | --- | --- | --- |
| `tools/list`, answered on a thread. Median, worst | 153, 303 ms | 151, 262 ms | 50, 155 ms | 52, 159 ms |
| `discover`, answered on the main thread | 132, 262 ms | 122, 228 ms | 122, 131 ms | 126, 337 ms |

The Python runtime's file server, 25 requests each (20 for the group):

| Request | 2027 behind | 2027 front | 2026 behind | 2026 front |
| --- | --- | --- | --- | --- |
| A 1 KB file. Median, worst | 75, 175 ms | 77, 182 ms | 53, 100 ms | 51, 78 ms |
| A 9 MB file | 108, 237 ms | 128, 237 ms | 87, 177 ms | 84, 131 ms |
| 12 files on 6 connections | | 58, 245 ms | | 58, 237 ms |

A Python start took 1,476 ms in 2027 (worst 1,604) and 1,293 ms in 2026 (worst 1,332), 20 starts each. The 2027 starts
kept their closed windows, as in defect A. A whole export took 2.6 to 3.2 s in both.

Not separated: why a request takes longer in 2027 than in 2026 when nothing sleeps, and why `tools/list` takes three
times as long. Neither needs a change.

Both versions use port 46110 for Agent Access unless told otherwise. With 2026 listening, 2027 says that the port is in use
and that another can be chosen, and does not listen. The 2027 readings above used port 46127 for the test.

## 2. The three behaviors limited to 26.1.188

| Behavior | In 2027 | What the code should do |
| --- | --- | --- |
| Panel hidden and restored | Never happens. The page stayed `visible` and drew 122 frames in 2 s in front, behind another application, minimized, and with SketchUp hidden. 2026 reported `hidden` in the last three and drew 1 | Drop the version test. The code acts only on what the page reports |
| Line tool's quiet period | Holds. Each of 4 segments left the tool in state 1 after its commit, as in 2026 (5 of 5) | Include 27.0.300 |
| Commits that only change navigation | Holds. In 4 of 4 openings and closings of a Group the commit arrived with the new path already set, then the path callback, as in 2026 (4 of 4) | Include 27.0.300 |

With the 2026 rules turned on in 2027 for a test, 5 of 6 openings and closings left the Model's data generation
alone, as in 2026 (6 of 6). The first did not, because the panel had not yet read the Model under the new rule. A Push/Pull inside the
Group still counted as a change. With the rules off, as built, each opening or closing counts as two changes and the panel reads the Model again. That
is slower and not wrong.

## 3. Toolbar, icons and cursors

- The toolbar icon and the Classify cursor draw correctly from the PDF and from the SVG, in **both** versions. One capture each. PH-Composer's
  own PDF copies can go, with the two tests that pick them. The choice between `icon_mac` and `icon_win` stays: other extensions supply both.
- A new Ruby toolbar starts as a floating window near the top left, at 40, 102, over the tab strip. The Ruby API cannot place it. The only way to
  avoid it is to leave the toolbar hidden until the user shows it.
- Dragging it onto the native toolbar row docks it. SketchUp 2027 kept a moved position, a docked position and a hidden toolbar
  across a clean quit and start, one time each.

## 4. Menus and named actions

| | 2026 | 2027 |
| --- | --- | --- |
| `A & B` in a menu title | The `&` is lost | The `&` is lost |
| `A && B` | Both are lost | Shows `A & B` |
| `copy:` and `cut:` | Work with the Model window in front, before the call returns. Behind, they answer true and do nothing | Work in front and behind. `cut:` removes the objects after the call returns |
| `pasteInPlace:` | Works in front | Answers false. There is no such action. Edit > Paste In Place works |

Each action ran twice per version. Only the development walkthroughs use these actions.

## 5. Tools, keys and drawing

A plain Ruby tool logged 13 gestures per version: plain, Shift, Option and Command clicks, a Control move, a Shift-Option move, a
Shift drag, a double click, typing, Return, a letter shortcut, Escape and Cmd-Z.

- Mouse and `onKeyDown` flags are the same. In 2027 `onKeyUp` flags carry two more bits (`0xC000`), and Cmd-Z also
  sends an `onKeyUp` for Z. PH-Composer handles neither.
- Classify gave the same result in both for hover, a drag over two Faces, Shift-click, Option-click, three Cmd-Z, Escape
  during a press and Escape at rest. One gesture was one Undo step.
- Set Height took a typed `3m` and a drag, and each undid in one step. Place Window placed and undid a Window three times in 2027 and six times in 2026.
  It refused one point in 2027 where the Window would have left the Face, and said so.
- Overlays, Space labels, the Colour by legend, the tooltip, the Window preview and the instructions in the status bar look the same in both.
- Each Model in 2027 keeps its own tool. Clicking another Model's tab and coming back left a plain Ruby tool and Classify active (2 of 2
  each). The plain tool got `onCancel` with reason 1 on leaving, and no `suspend`, `deactivate` or `resume`. A Move that was partway was
  cancelled: the box went back and the tool reported state 0 (2 of 2).
- The Pipe, Mark, Edge and Underlay point tools were not driven. They use the same callbacks.

## 6. The panel under Chromium 149

Same in both versions, one pass each, and most steps twice in 2027: a click gives a field the keyboard, typed letters and Delete stay in the page, Tab moves on, Escape stays
in the page, Cmd-Z with no field active is one Undo and Cmd-Shift-Z one Redo. The clipboard keys are defect B.
Visibility is under section 2.

## 7. Keychain

Write, read, replace, read, delete, read and delete again passed three times in each version through
`CredentialStore`, with no prompt. A write took 11 to 51 ms and a read 1 to 2 ms. The secret was synthetic and is
gone. Defect D covers a secret shared by two versions. The macOS password prompt itself was not raised.

## 8. Settings

| Setting | Shared by the two versions? |
| --- | --- |
| This computer's settings file (the climate folder) | Yes. Both read the same file. 200 writes from each at the same time lost nothing |
| Units, Colour by, dimension formats | No |
| Agent tokens and their port, approved locations, library folders | No |
| Secrets in the macOS keychain | Visible to both, readable only by the version that stored them |
| PH-Composer's log | No, one per version |

## 9. Files saved by the other version

The mixed-use Model holds 85 PH-Composer record dictionaries. A digest of all of them, with each object's persistent id, was
compared after each step.

| Step | Question from SketchUp | Records |
| --- | --- | --- |
| Saved in 2026, opened in 2027 | None | Identical |
| Saved in 2027, opened in 2026 | "File Version Warning. The file that you are trying to open was created in a newer version of SketchUp. If you continue, some data may be lost or displayed incorrectly." OK is the only button, and the file then opens | Identical |
| That file saved in 2026 | "Saving changes to this file may result in data loss. Save anyway?" No or Yes | |
| Opened in 2027 again | None | Identical |

Each step ran once.

## 10. The same export from both versions

| Compared | HBJSON | METr |
| --- | --- | --- |
| The file saved by 2026, exported from each | Same bytes | Same bytes |
| The file saved by 2027, exported from each | No difference | Only the minute of the export |
| The 2027 file after 2026 had saved it, exported from 2027 | No difference | No difference |
| The Model built from nothing in each version, with ids that do not depend on the session | Same bytes | No difference |

The Export report differed in its display units, because 2026 is set to IP and 2027 still has the default, SI. With the same
units, and the run id left out, the two reports are identical. So **nothing is left to explain**, and both versions meet the condition in
[`D-SU27-2`](../PLAN.md#decisions) for this Model. The METr files were not loaded into METr.

## 11. Save As

[SketchUp's forum](https://forums.sketchup.com/t/sketchup-2027-mac-save-as-dialog-requires-empty-extension-cannot-save-as-skp/351064) describes the fault
in 27.0.267: a name gets a bare `.` at the end, and a name ending in `.skp` is refused. The planning notes call it `SU-64319`.

It did not happen in 27.0.300. Seven native saves out of seven wrote the right file: names with and without `.skp`, from a saved Model
and from a new one, the suggested name, and a replaced file. The panel opened in the Model's folder and asked before replacing.

## 12. Closing the window

Closing the main window with one unedited Model open ended SketchUp 2027, 2 of 2. With every Model closed from Ruby, the empty window
stayed and SketchUp kept running (1 of 1). An edited Model was not tried this way.

## Notes for the host kit

- After Save As, a tab's Accessibility description keeps the Model's first name. Its title is right. `host_windows.py` reads the description.
- After Save As, `Model#path` named a file under `/private/tmp` as `/tmp`. It is the same file.
- macOS shows "SketchUp quit unexpectedly" some time after a crash. The alert takes the keyboard from a run in progress.
