# Windows: what was checked without SketchUp

DATE: 2026-12-30
STATUS: Complete. No part of this ran in SketchUp on Windows, so nothing here is a claim that PH-Composer works there.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1007](https://github.com/ph-composer/ph-composer-skp/issues/1007)

Two kinds of evidence were used:

- **Measured:** Ruby 3.4.9 (RubyInstaller, `x64-mingw-ucrt`) on GitHub's Windows Server 2025 runner. CI's
  [Windows job](../../../../../docs/DEVELOPMENT.md#the-windows-job) repeats the lasting checks.
- **Documented:** the pages under [Sources](#sources).

Before this stage the extension loaded on Windows against the SketchUp stand-in. Every completed export failed there,
and so did every climate folder.

## Faults found and fixed

| Fault | Evidence | Fix |
| --- | --- | --- |
| Every export with a line end failed its byte check. The HBJSON, report and exporter files were opened as text, so Windows wrote CRLF | Measured: `"a\nb\n"` was written as `"a\r\nb\r\n"`. 19 of 61 export task tests failed. [1] | `HostFiles::NEW_FILE` opens as binary |
| Replacing or deleting a file fails while another program has it open | Measured: `EACCES` for rename over, rename away and delete. Documented: without `FILE_SHARE_DELETE`, no process can open the file for delete access, which renaming needs. Ruby does not ask for it. [2][3] | `HostFiles.wait_while_held` tries again for at most 1 s, then fails as before. Before each try the file to be replaced is checked again, so one changed during the wait is kept |
| When the export could not be undone either, it said that no new pair was created | Read in the source, on every platform. More likely on Windows, where the undo can be refused too | The message says to close the program and export again, which restores the files |
| A second SketchUp reading the settings file could make a write fail, and the reverse | Measured with two processes working without pause: 810 replacements met 1,964 refusals, and each succeeded within 0.23 s. About 1 read in 700 was refused, never more than 2 in a row | The same wait for the write, and 0.1 s for the read |
| Clearing a stale copy of the settings file could not match it | Measured: `Dir.glob` found nothing in a folder written with `\`. A bracket in a folder name is a pattern to it too. [4] | Names are matched from `Dir.children` |
| No climate folder could be stored | `valid_row?` accepted only a location that starts with `/` | A drive and folder, or a share, is accepted too |
| Adding a climate folder would never end when a listed one is on a drive that is gone | Measured: `File.dirname("Z:/")` is `Z:/` | The walk stops where a folder is its own parent |
| A climate folder could be listed twice under another case | Measured: `realpath` kept the case it was given, and both names open the same folder. [5] | Compared in one case on Windows |
| Reading the number format started a program from the current drive | Measured: a program placed at `\usr\bin\defaults.exe` ran | The command runs only on macOS. SketchUp's own language stands on Windows |
| Open log folder and offline help used `file://C:/...`, where `C:` is in the host's place | The form of a file address. [6] | `file:///C:/...`, and `file://server/share/...` for a share |
| A share path, as Ruby writes it (`//server/share`), passed the log's redaction and the export's path check | A test | Both now find it |
| The export journal was read in the computer's default encoding | A test: under Windows-1252 a file name outside ASCII could not be recovered | Read as UTF-8 |
| A destination too long for Windows failed without a reason | Measured with long paths off: `ENOENT` from 260 characters. The names written beside a report are up to 72 characters longer than its own. [7] | The message says how many characters to remove |
| Agent Access offered a setup that runs `/bin/cat` | Read in the source. Connect already refuses on Windows | Only the setup that carries the token is offered |

## Checked, and nothing changed

| Question | Result |
| --- | --- |
| Rename over an existing file, or over a read-only one | Works. Ruby asks Windows to replace the file. [3] |
| `fsync` on a folder | The extension never does it |
| POSIX modes | Windows ignores them. A new file takes its folder's access rules. [2] |
| Locks between two processes | `flock` without waiting answers false while another handle holds it, as on macOS. Two processes writing 40 times each lost nothing |
| Reserved names such as `CON` | `CON.hbjson` and `NUL.hbjson` were ordinary files on this Windows. The export takes its name from the Save dialog alone. [5] |
| Reserved characters | `a?.hbjson` is refused with an error. `a:b.hbjson` would write a hidden stream, but only the Save dialog can name a file, and it has to refuse the colon: on the [checklist](../HOST_PASS.md) |
| Names outside ASCII | Folder and file names, `APPDATA`, and the lists Ruby reads were UTF-8. [8] |
| Windows Credential Manager | The code wrote, read, replaced and deleted a synthetic item of 3 and of 2,560 bytes in the real store, with no change |
| The diagnostic log | New lines are written as binary. The clean-up at load rewrites the log as text, so its line ends become CRLF. It is read as text again, so no line is lost |
| Library exports and support reports | Already written as binary. Their rename now waits too |
| A run lost between the two renames | A process ended there was recovered by the next run |

## Known limits, not fixed

- **A redirected roaming folder.** The code takes what `APPDATA` says, a share included. No computer with a redirected
  folder was available, and Microsoft's page gives `%APPDATA%` only as the default path [9]. It is on the checklist.
- **A file name in another case.** This was there before, and macOS has it too. After a crash during an export to
  `model.hbjson`, an export to `MODEL.hbjson` finds the same journal and refuses it as another file's. Exporting to the
  name as first written recovers it.
- **Number format.** On Windows the digit grouping follows SketchUp's language, not the Windows region. The
  decimal sign comes from SketchUp and is right.
- **Agent Access, Connect.** It works on macOS only. A connection listed from a client's own settings still shows the
  macOS setup under it on Windows.
- **An empty read.** One settings read in about 291,000 came back empty while another process replaced the file without
  pause. It reads as unreadable once, and nothing is written from it.
- **Refused files.** The wait cannot tell a file that is held from one the user may not change, so that refusal takes
  1 s longer.

## The retry and its basis

Microsoft documents why the refusal ends: a share mode lasts until the other handle is closed [2]. No current Microsoft
page was found that names a number of tries or a time. The limit of 1 s is four times the longest wait measured, and
SketchUp waits with it.

## Sources

1. [Ruby 3.4: File open modes and data mode](https://docs.ruby-lang.org/en/3.4/File.html#class-File-label-Data+Mode)
2. [CreateFileW](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-createfilew): share modes, and the access rules a new file inherits
3. [MoveFileExW](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefileexw), and `wrename` and `w32_wopen` in [Ruby 3.4.9's win32.c](https://github.com/ruby/ruby/blob/v3_4_9/win32/win32.c)
4. [Ruby 3.4: Dir.glob](https://docs.ruby-lang.org/en/3.4/Dir.html#method-c-glob)
5. [Naming Files, Paths, and Namespaces](https://learn.microsoft.com/en-us/windows/win32/fileio/naming-a-file)
6. [RFC 8089, the file URI scheme](https://www.rfc-editor.org/rfc/rfc8089)
7. [Maximum Path Length Limitation](https://learn.microsoft.com/en-us/windows/win32/fileio/maximum-file-path-limitation): a program gets longer paths only when the computer and its own manifest both allow them
8. [Ruby 3.0 release notes](https://github.com/ruby/ruby/blob/v3_0_0/NEWS.md): on Windows, `ENV` and the default external encoding are UTF-8
9. [KNOWNFOLDERID](https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid): `%APPDATA%` is the roaming folder's default path, and redirection can move it
