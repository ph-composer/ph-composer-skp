# Windows 11 pass: checklist

DATE: 2026-12-30
STATUS: Not run. It needs a person at a Windows 11 PC that SketchUp 2027 supports.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1007](https://github.com/ph-composer/ph-composer-skp/issues/1007), stage `SU27-05` of [#735](https://github.com/ph-composer/ph-composer-skp/issues/735)

A person does this pass by hand, in about three hours. [Why no automation](STATUS.md#decisions). Until it is done, no
document may say that PH-Composer works on Windows.

## Before you start

- **The computer.** Windows 11 on an Intel or AMD processor, with its own graphics card. SketchUp's maker, Trimble,
  supports neither ARM nor Parallels, so a pass there does not count.
- **The account.** Make a new Windows user named `Zoë Test`, and work in it. This tests names outside ASCII.
- **The files.** The `.rbz` built from the commit under test, its SHA-256, and `tests/fixtures/climate/folder` copied to
  `C:\PH Test\Zoë 東\weather`. Use synthetic Models only.
- **Leave as they are:** the antivirus software and the long path setting.

Paste this into Extensions > Developer > Ruby Console and keep the answer:

```ruby
[Sketchup.version, Sketchup.platform, RUBY_VERSION, RUBY_PLATFORM, Encoding.default_external.to_s, ENV["APPDATA"], ENV["APPDATA"].encoding.to_s, PhComposer::ROOT, PhComposer::ROOT.encoding.to_s, Sketchup.get_locale, Sketchup::RegionalSettings.decimal_separator]
```

Also write down the Windows build (`winver`), the graphics card and driver, the antivirus product, and the value of
`LongPathsEnabled` under `HKLM\SYSTEM\CurrentControlSet\Control\FileSystem`.

For each row, write Pass or Fail, what you saw, and one screenshot when it fails. Go on after a failure unless a row
says to stop.

## 1. Install and start

| # | Do | Expect |
| --- | --- | --- |
| 1.1 | Run `certutil -hashfile ph_composer.rbz SHA256` | The SHA-256 you were given. If not, stop |
| 1.2 | Extensions > Extension Manager > Install Extension, choose the file, restart SketchUp | PH-Composer is listed and no error window opens |
| 1.3 | Open the panel, then Help & Diagnostics | It names Windows and says this host is not verified. The build is the one under test |
| 1.4 | In Help & Diagnostics, open Help, then the log folder | Help opens in the browser. The folder opens in File Explorer |
| 1.5 | Uninstall in Extension Manager, restart, install again | No file from the first install is reported as left behind |

## 2. Author a Model

| # | Do | Expect |
| --- | --- | --- |
| 2.1 | Draw two boxes and make two Zones | Two Zones in the panel |
| 2.2 | Start Classify. Click, Shift-click and drag over Faces | The cursor is sharp, the Faces change, and one Ctrl+Z undoes one gesture |
| 2.3 | Press Escape during a Classify gesture, then again | The first ends the gesture and the second the tool. No window closes |
| 2.4 | With the panel in front, press Escape, Ctrl+Z, Ctrl+Y. In a text field, Ctrl+A, Ctrl+C, Ctrl+X, Ctrl+V | The panel stays open. Undo and Redo step the Model once each. The four keys edit the field |
| 2.5 | Turn on Colour by, and orbit | Colors and labels follow the Model. The text is readable at the screen's scale |
| 2.6 | Open a second Model and click between the tabs | The panel follows, and names the Model in front |

## 3. Export

Save the Model as `C:\PH Test\Zoë 東\model.skp`. Export to the same folder.

| # | Do | Expect |
| --- | --- | --- |
| 3.1 | Export HBJSON | The runtime starts. `model.hbjson` and `model-export-report.html` are there and no file starts with a dot |
| 3.2 | Export METr | Three files. The METr file loads in METr |
| 3.3 | Export HBJSON again to the same name | Write down every question asked and by which window. PH-Composer asks once. If Windows asked first, that is a finding |
| 3.4 | In the Save dialog, try the names `a:b` and `CON` | Write down what the dialog does. `a:b` must not be accepted |
| 3.5 | Open the report in Word, then export to the same name | If Word holds the file, the export fails within about 3 s and says the destination was left as it was. The old HBJSON and report still open. Close Word and export: it passes |
| 3.6 | In PowerShell run the line under this table, then export to the same name while it waits. Press Enter in PowerShell and export again | The first export fails and both old files are unchanged. The second passes |
| 3.7 | Make folders until the path is about 200 characters long, and export there | It passes, or it says the folder and name are too long and by how many characters. Nothing is left in the folder |
| 3.8 | Export to a network share, and to a OneDrive folder that is syncing | Both pass. Write down any failure's exact text |
| 3.9 | Export ten times in a row to one name | Ten passes. SketchUp stays open |

For 3.6:

```powershell
$f = [IO.File]::Open('C:\PH Test\Zoë 東\model-export-report.html', 'Open', 'Read', 'Read'); Read-Host; $f.Close()
```

## 4. Recover after a crash

| # | Do | Expect |
| --- | --- | --- |
| 4.1 | Save every Model. Keep copies of `model.hbjson` and its report. Paste the line under this table into the Ruby Console | SketchUp ends at once. `model.hbjson` now holds only `[]` |
| 4.2 | Start SketchUp, open the Model, export to the same name, and press Cancel while it runs | `model.hbjson` and its report are the copies you kept, byte for byte (`fc /b`). No file starts with a dot |

```ruby
PhComposer::Export::ArtifactPair::Transaction.new("C:/PH Test/Zoë 東/model.hbjson", run_id: "lost", fault: ->(point) { Process.kill(:KILL, Process.pid) if point == :after_hbjson_commit }).commit("[]", '<p id="phc-export-result">lost</p>')
```

## 5. Climate folders and the settings file

These rows are the Windows part of `CM03`, `CM04` and `CM08`.

| # | Do | Expect |
| --- | --- | --- |
| 5.1 | Climate tab: add the folder `C:\PH Test\Zoë 東\weather` | It is listed with its station count, as `…/Zoë 東/weather`, without a drive letter |
| 5.2 | Look in `%APPDATA%\PH-Composer` | `settings.json` and `settings.lock`, and nothing else. The folder is not inside `%APPDATA%\SketchUp` |
| 5.3 | Restart SketchUp. If SketchUp 2026 is there too, open it | The folder is still listed, in both |
| 5.4 | Add the same folder again, typed in capitals in the chooser | Refused as already listed |
| 5.5 | Add a folder on a USB drive. Remove the drive, then add another folder | The USB row says it is not found, and the other folder is added at once |
| 5.6 | Put the drive back under another letter and use Locate | The row is found again and keeps its name |
| 5.7 | In the Climate tab choose Set Location: latitude 40.7, longitude -100, elevation 621 m. Attach the station Inside Both XA, then press Ctrl+Z | The station is inside both limits. One step adds the climate and one removes it |
| 5.8 | Rename and remove a folder. Restart | Both changes stay |
| 5.9 | Close SketchUp. Start it from a Command Prompt after `set APPDATA=`, and open the Climate tab | It says the settings are not available on this computer. No settings file is made anywhere. If SketchUp does not start, write that down and skip this row |

One more row needs a computer whose administrator has redirected the roaming folder to a server. Skip it if there is none.

| # | Do | Expect |
| --- | --- | --- |
| 5.10 | Compare `APPDATA` with the folder the server holds, then repeat 5.1 to 5.3 | The settings file is in the redirected folder. With the server unreachable, the Climate tab says the settings are not available, and no second file is made |

## 6. Credential Manager

Paste each line into the Ruby Console.

| # | Do | Expect |
| --- | --- | --- |
| 6.1 | `PhComposer::Library::Connection::CredentialStore.write("test.windows", "pass-1", "synthetic")` | `nil`. Control Panel > Credential Manager > Windows Credentials lists `ph-composer/test.windows/pass-1` |
| 6.2 | Restart SketchUp. `PhComposer::Library::Connection::CredentialStore.read("test.windows", "pass-1")` | `"synthetic"` |
| 6.3 | `PhComposer::Library::Connection::CredentialStore.delete("test.windows", "pass-1")` | `true`, and the item is gone from Credential Manager |

## 7. Agent Access

| # | Do | Expect |
| --- | --- | --- |
| 7.1 | Create a token with read access | Each client shows one setup, which carries the token and does not mention `/bin/cat` |
| 7.2 | Press Connect | It says Connect works on macOS only |
| 7.3 | Use the setup in Claude Code or Codex on the same PC and ask for the Model's Zones | The two Zones. Windows Firewall asks nothing. If it does, write that down |

## Afterwards

1. Write the results to `evidence/` beside this file, with the build, the console answer and each failure.
2. Record each difference in [SketchUp host behavior](../../../../context/SKETCHUP_HOST_BEHAVIOR.md), and file an issue for each defect.
3. Tick a box in #1007 only when every row it needs has passed.
4. Remove the test user, `C:\PH Test` and the token.
