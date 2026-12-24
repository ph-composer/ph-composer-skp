---
name: verify
description: Exercise a PH-Composer code change before committing it by running the part that changed and reading the result. Use before each commit that touches Ruby, panel, Python or tooling code. Not for docs-only commits, not the final gate (make ci) and not SketchUp host acceptance.
---

# Verify a change

The pre-commit hook and `make ci` check that the tree is sound. This step checks that the change does what it
was meant to do.

While you work, run one test file with `make test-ruby T="tests/ruby/<name>_test.rb"` or
`make test-js T="tests/js/<name>_test.js"`, never a bare `node --test`. Before the commit:

1. Run `make verify`. It reads what changed since the branch left `origin/main`, writes the manifests a shipped
   asset needs, runs the tests, browser checks, goldens and round trips those files call for, and stops at the
   first failure. `make verify VERIFY_ARGS=--plan` prints the plan without running it.
2. Do what it says at the end. When no changed test covers a file, add one or name the one that does. Open the
   screenshot of each surface you changed and look at it.
3. See a new or changed test fail once without the change. Run it before you write the code, or against
   `origin/main` in a separate worktree. Do not stash your work to check.
4. Read a changed golden against the contract it records.

Do not run `make ci` here, and do not start, quit or drive SketchUp: host checks belong to the
[native acceptance skill](../ph-composer-native-acceptance/SKILL.md).

Say what you ran and what you saw in a line or two when you report the commit. If a step could not run
(Playwright is not installed, a private corpus is absent), say so instead of counting it as passed.
