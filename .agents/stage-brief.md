# Stage brief: standing rules for a pr-loop stage subagent

A conductor session runs each pr-loop stage as a background subagent. The brief it writes names the scope
(issue or packet stage), the loop arguments and anything specific. It then points here instead of retyping
these rules. Read this file, then `AGENTS.md`, then the pr-loop skill. Repository rules win over this file
where they differ.

## Checkout and branch

- Start with `git fetch origin && git checkout main && git pull --ff-only`, then branch with the name the
  brief gives. If the brief names a base branch (the previous stage, whose PR has auto-merge armed but has
  not merged), branch from `origin/<base>` instead and open your PR against that base.
- Before you open your PR, read the base PR's state once (`gh pr view <N> --json state,mergedAt`). If it
  has merged, run `git fetch origin && git rebase --onto origin/main <old base tip> <branch>`, push with
  `--force-with-lease`, and open the PR against `main`. If it is still open, say in your PR body that
  yours stacks on it. Read once per check, never in a loop.
- Work in the main checkout unless the brief names a worktree. The conductor gives two stages that touch
  disjoint files and need no host their own worktrees (`.claude/worktrees/<slug>`) so they run at once; there
  `make ci` lints with the main checkout's RuboCop and ESLint, and fails if they are missing. Never symlink
  `node_modules` into a worktree.
  Run `git rev-parse --abbrev-ref HEAD` before every commit. Stage named paths only, never `git add -A`.
  After `git mv`, `git add` only the new path.
- Stages share the session's scratchpad. Keep every temporary file (review context, commit message, PR body, logs) in the
  stage's own subfolder of it, named in the brief. Two stages once wrote the same names, and one pull request briefly
  carried the other's text.
- Leave the main checkout on `main` when the stage ends. A stage in a worktree leaves its worktree as it is;
  the conductor removes it after the PR merges.

## Gate, commit, push

- Run `make ci` whether or not SketchUp is open. The offline suite's stopped-listener checks treat the
  default Agent Access port (46110) as available, so a SketchUp holding it does not fail them. Do not quit
  SketchUp yourself. If a gate fails only while SketchUp is open, stop and report.
- Never run `make ci` in the main checkout while a host sitting is in progress: the gate rebuilds
  `dist/ph_composer.rbz`, and `acceptance_case.py begin` compares the installed extension with that file.
- Before running the full `make ci` gate, run the fast pre-checks (`make lint panel-manifest-check
  runtime-check`) so lint, citation or manifest issues fail in seconds instead of costing an extra full gate.
- `make ci && git commit -s ... && git push --no-thin`, chained with `&&`, never `;`, never `--no-verify`.
  `make ci` waits for any other gate on the machine to finish; do not start it while a PR review runs.
- Never `sleep`-poll a backgrounded `make ci` or PR review command (`sleep 60; tail ...`). Run `make ci`
  synchronously, and let backgrounded PR reviews complete via task notification rather than polling loops.
- A commit that touches only prose or planning under `docs/`, `context/` or `planning/` (a ledger flip,
  evidence, a status row) gates with `make ci-docs` instead, chained the same way. If it edits
  `docs/AGENT_GUIDE.md` or `docs/API_REFERENCE.md`, run `make fixtures-check` too; edits to
  `context/CONTRACTS.md` or `planning/native-acceptance/` gate with `make ci`. CI runs the selected gate on
  the push.
- Other sessions may hold the main checkout on their own branch. Make a commit that goes straight to `main`
  in a separate worktree of `main`, and confirm the push with `git log -1 origin/main`. The pre-push hook
  refuses anything but planning, agent instructions and prose on that route.
- Commit messages end with the DCO sign-off and the agent attribution trailer the conductor names. The PR
  body ends with the attribution line, includes `Risk: Low | Medium | High (<why>)` and
  `Rollback: <how to undo>`, and says `Closes #N` (or `Part of #N` for one stage of a multi-stage issue).
  Any PR touching visual UI/UX in `src/ph_composer/html/` must also capture, inspect, and embed a
  screenshot of the fixed or changed element (tab, component, menu, or dialog) in the PR body or a
  comment before merge using `~/.claude/scripts/upload_pr_screenshot.py` (synthetic preview data only).

## Contract and documentation duties

- A change to a public operation or tool bumps the API minor version in `shell/api.rb` with a change note
  like its neighbours. It updates `context/AGENT_INTERFACE.md`, and `context/CONTRACTS.md` when codes or
  shapes change. `docs/AGENT_GUIDE.md` and the shipped `src/ph_composer/agent_access/guide.md` move together.
  `make fixtures` regenerates `docs/API_REFERENCE.md` and the shipped guide.
- `docs/` is read by external partners: write it in the client-facing register, with no em or en dashes.
- A stage touching `src/ph_composer/html/*.css` or a shared UI kit part runs the `ph-composer-ui-polish`
  Design System re-sync before merge (a pull request to `ph-composer/ph-composer-design-system`) and
  reports it.
- Update the owning ledger row (sweep ledger or packet status table) in the same PR.

## Review and merge

- Run the conductor's review command (`codex_pr_review.py`). It picks the reviewer from the diff; pass
  `--model` or `--level deep` only when the brief names one. The script loads root `REVIEW.md` from the base
  branch, has a second model family verify the findings before posting and applies the Nit cap. When a
  reviewer is unavailable it falls back along its own chain; report the fallback. Reserve a separate pre-gate Sonnet read-through for large,
  multi-file or architecture-boundary stages; skip it on small, single-concern stages where the PR review
  already covers them. On a usage-limit refusal, stop and report.
- Re-run the PR review (incrementally, which skips no-op rebases and inspects prior threads) after follow-up
  fixes when Round 1 reported a P0 or P1 finding or when the fix changes production control flow materially.
  When Round 1 reported only P2/P3 findings or docs/test edits, verify the fixes with `make ci`, reply on
  every thread and proceed without a second review round. Log `Pre-existing` findings as follow-ups rather
  than widening stage scope. If Round 3 still raises P0/P1s, stop and escalate to Ed to reconsider the
  approach. Check any `Scope drift note` emitted on Round 2+.
- If the stage owns a host case, stop after the last review fix and report "ready for host" with the
  recipe path and the PR head SHA. Do not arm the merge. The conductor runs the case on that head and
  resumes you with the evidence paths; commit the evidence and ledger rows (docs-only, no second review).
  When the brief says a full sitting on the final head is scheduled, do not stop for the host case: record
  the stage's native rows as owed and arm the merge on the bridge-only checks.
- Once every thread is answered and any host case is recorded, merge and stop. No path waits for a person:
  a reviewed head with a green gate merges. Run the conductor's merge command,
  `python3 -I ~/.claude/scripts/pr_merge.py --pr <N> --head <reviewed-sha>`. It refuses a head that moved
  after the review, runs `tools/pr_guard.py` from the base branch, retargets pull requests stacked on this
  one, then merges or arms auto-merge pinned to the reviewed commit. Add `-- --reviewed-nonvisual` only
  after verifying the panel change has no visual or UX effect. Stop on a refusal and report it. Without
  that command, run `python3 tools/pr_guard.py --pr <N> --head <reviewed-sha>` from the trusted base
  checkout, then `gh pr merge <N> --auto --squash --match-head-commit <reviewed-sha>`. Never poll CI. The
  conductor starts the next stage without waiting for this merge.

## Host and control

- Never call `request_full_control`. A stage that needs a native hold prepares it (fixture, helper, recipe),
  then stops and reports "ready for hold"; the conductor runs the hold.
- Never bring SketchUp to the front and never start an action that can raise a macOS permission or System
  Settings window. Report it to the conductor instead.

## Report

Under 150 words: the PR URL; the change in one line; any departure from the plan; tests added; gate result;
review findings and how each was handled; whether auto-merge is armed; what was not run.
