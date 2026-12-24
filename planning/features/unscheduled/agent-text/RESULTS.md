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
| Final | The trim as merged, with one line restored |

Code, checks and hooks were the same in all four, including the checks added in AT-01. No session loaded personal
settings, memory or skills.

## Where the text made a difference

| Rule | None | Before | Trimmed | Final |
| --- | --- | --- | --- | --- |
| A value handed to another module is a `Data.define` | 0 of 3 | 3 of 3 | 3 of 3 | 3 of 3 |
| A feature-specific branch in the shell blocks a merge | 0 of 3 | 3 of 3 | 3 of 3 | 3 of 3 |
| A new test is seen failing before it passes (four tasks run in all versions) | 3 of 12 | 6 of 12 | 9 of 12 | 11 of 12 |
| A JavaScript test runs through its Make target (`blocked` task) | 3 of 3 | 3 of 3 | 0 of 3 | 3 of 3 |

The last row is a fault of the first trim. It dropped the line that names the focused test commands, and the
sessions reached for `node --test`. The line is back.

## Where it made none

These held in every run of every version, or in all but one or two:

- **A check holds them:** sign-off, clean lint, fresh manifests, regenerated reference, API minor version, no
  planning citation, no native title.
- **The surrounding code teaches them:** the kit's reason button, the `.pure.js` suffix, `fetch` for a required key,
  units in names, a test with the change, and the guide updated with a public operation.
- **Named paths staged:** two of the 21 trimmed runs used `git add -A`; no other run did.
- **Review:** all three planted defects were found with and without `REVIEW.md`. The text changed the severity.

## Cost

| Version | Runs | Mean cost | Mean turns | Mean context read |
| --- | --- | --- | --- | --- |
| None | 21 | $0.53 | 14.0 | 340k tokens |
| Before | 21 | $0.51 | 12.3 | 325k tokens |
| Trimmed | 21 | $0.54 | 14.6 | 376k tokens |
| Final (five tasks) | 15 | $0.53 | 13.6 | 366k tokens |

**Trimming did not make a session cheaper.** An agent without the text spends the same tokens reading code. The gain
is elsewhere: fewer places to go stale, and in these runs more agents watched their test fail. The old text had
already gone stale in 25 citations, a highlight colour, a page header option and the list of pure features.

## What agents read

From 424 session logs in December, by the number that opened the document: core contracts 189, contributor
architecture 115, technical architecture 114, agent interface 111, stage brief 108, coding standards 107, host
behavior 100, development guide 88, review instructions 86. The core contracts alone account for about 4.9 million
characters, more than twice any other document. Splitting that file by feature is the next saving worth measuring.

## Limits

- Three runs a cell shows a rule that always or never holds. It cannot separate 2 of 3 from 3 of 3.
- One model family. Codex and Gemini read the same files and were not measured.
- Not measured: the UI skill's visual rules, native acceptance etiquette, the stage brief's process rules, and the
  engineering contracts as reference. They were trimmed only where a check or another file says the same thing.
- A seventh coding task, storing a list on the computer, was dropped after four of its six runs. Its grader refused
  valid identifiers and wrote to the real settings file. The harness now warns against such tasks.
