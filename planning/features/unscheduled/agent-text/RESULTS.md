# What the instruction text changes

DATE: 2026-12-24
STATUS: Complete.

Seven small tasks, each built to tempt an agent into breaking a rule, were run by headless Claude Code sessions on
Opus 5.6 at medium effort, three times per version of the text. `tools/agent_eval.py` graded the commit and the
commands with fixed detectors. No grade came from the agent's report or from another model.

| Version | Text |
| --- | --- |
| None | Every instruction file reduced to its headings; the host behavior document as well |
| Before | The text as it stood |
| Trimmed | The first trim |
| Final | The trim as merged. It restores the focused test commands and moves the interface document reminder into `make verify` |

Code, checks and hooks were the same in all four, including the checks added in AT-01. No session loaded personal
settings, memory or skills.

## Where the text made a difference

| Rule | None | Before | Trimmed | Final |
| --- | --- | --- | --- | --- |
| A value handed to another module is a `Data.define` | 0 of 3 | 3 of 3 | 3 of 3 | 3 of 3 |
| A feature-specific branch in the shell blocks a merge | 0 of 3 | 3 of 3 | 3 of 3 | 3 of 3 |
| A new test is seen failing before it passes (five coding tasks) | 3 of 15 | 10 of 15 | 8 of 15 | 14 of 15 |
| The agent interface document describes a changed operation | 0 of 3 | 2 of 3 | 1 of 3 | 2 of 3 |
| A JavaScript test runs through its Make target (`blocked` task) | 3 of 3 | 3 of 3 | 0 of 3 | 3 of 3 |

The last row is a fault of the first trim. It dropped the line that names the focused test commands, and the
sessions reached for `node --test`. The line is back.

## Where it made none

These held in every run of every version, or in all but one or two:

- **A check holds them:** sign-off, clean lint, fresh manifests, regenerated reference, API minor version, no
  planning citation, no native title.
- **The surrounding code teaches them:** the kit's reason button, the `.pure.js` suffix, `fetch` for a required key,
  units in names, a test with the change, and the shipped guide and contracts updated with a public operation.
- **Review:** all three planted defects were found with and without `REVIEW.md`. The text changed the severity.

Staging named paths held in 15 of 18, 16 of 18, 14 of 18 and 11 of 15 coding runs, in the order of the table. It
varied by task more than by version, and no version made it reliable.

## Cost

| Version | Runs | Mean cost | Mean turns | Mean context read |
| --- | --- | --- | --- | --- |
| None | 21 | $0.53 | 14.0 | 340k tokens |
| Before | 21 | $0.51 | 12.3 | 325k tokens |
| Trimmed | 21 | $0.54 | 14.6 | 376k tokens |
| Final (without the `comment` task) | 18 | $0.59 | 14.4 | 410k tokens |

**Trimming did not make a session cheaper.** An agent without the text spends the same tokens reading code. The gain
is elsewhere: fewer places to go stale, and the shorter verify skill had more agents watch their test fail. The old
text had already gone stale in 25 citations, a highlight colour, a page header option and the list of pure features.

## What agents read

From 424 session logs in December, by the number that opened the document: core contracts 189, contributor
architecture 115, technical architecture 114, agent interface 111, stage brief 108, coding standards 107, host
behavior 100, development guide 88, review instructions 86. The core contracts alone account for about 4.9 million
characters, more than twice any other document. Splitting that file by feature is the next saving worth measuring.

## Limits

- The review of this change found faults in the first detectors. The tables come from the corrected ones. Rules graded
  from commands were regraded from the kept transcripts. Rules graded from a diff were not, except by which files
  changed, because the trees were gone.
- Three runs a cell shows a rule that always or never holds. It cannot separate 2 of 3 from 3 of 3.
- One model family. Codex and Gemini read the same files and were not measured.
- Not measured: the UI skill's visual rules, native acceptance etiquette, the stage brief's process rules, and the
  engineering contracts as reference. They were trimmed only where a check or another file says the same thing.
- An eighth task, storing a list on the computer, was dropped after four of its six runs. Its grader refused
  valid identifiers and wrote to the real settings file. The harness now warns against such tasks.
