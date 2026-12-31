# Development

## Set up the checkout

Install Ruby 3.2.2 through rbenv, Node 22 with pnpm, and uv for Python 3.11.
Install the Ruby and JavaScript development dependencies:

```sh
bundle install
pnpm install --frozen-lockfile
```

Use Bundler for the Ruby version under test. The Makefile finds rbenv's Ruby in a non-interactive
shell, where running `ruby` directly can pick up the system interpreter.

## Run the checks

```sh
make ci
```

For substantive changes, GitHub Actions runs `make ci` on Ruby 3.2.2, what SketchUp 2026 embeds, and on
Ruby 3.4.9, what SketchUp 2027 embeds. The suite checks Ruby syntax,
lint, Ruby/JavaScript/Python tests, generated fixtures, panel and help pages, runtime pins,
host tools, Python types and the RBZ contents. Ruby tests use a SketchUp stub. JavaScript tests
use a DOM double. See [test support](../tests/support/.index.md) for what each stub models.

`make ci` holds a machine-wide lock, so a second gate started elsewhere waits until the first finishes.
In a linked worktree it lints with the main checkout's RuboCop and ESLint and fails if either is missing.
On pull requests and pushes to `main`, [CI selects checks from the Git diff](../tools/ci_scope.py).
Both routes validate new inline local Markdown links, including heading fragments, and check
inbound links when a target or heading disappears. Older broken links stay outside the diff.
Each PR commit other than merges needs a DCO sign-off. Edits and additions to prose and skill
instructions use the fast path, which checks home paths and changed skill entry points or symlinks. Changes to Help, the
Agent Guide, the generated API reference, core contracts or the native acceptance ledger use the full
suite. Deletions, renames and paths outside the allowlist also use the full suite. The required `CI gate`
reports the result of the selected checks. Use `make ci-docs` locally for prose and planning commits
to check citations, home paths and the help page; run `make fixtures-check` or `make ci` when changing
code or generated docs (`docs/AGENT_GUIDE.md`, `docs/API_REFERENCE.md`).

From a clean checkout, run `uv run python tools/ci_scope.py HEAD^1` to preview the latest commit's
route. For a change spanning several commits, pass its base commit. On GitHub, the **Select CI
checks** job logs the selected route.

The full route also runs `make ci-diff BASE=origin/main` (use the first parent on a merge).
It compares offline API declarations in separate Ruby processes, runs the pinned PHX round trips
for Ruby source, translation, test input or Python dependency changes, and runs
`make ui-checks` for panel assets and executable JS edits. JS token comparisons retain line
breaks between tokens. New modules get advisory checks for role suffixes and same-line statements.
The Ruby 3.4.9 job runs only the PHX round trips (`make phx-diff`), because the rest does not depend on Ruby.
CI installs the pinned Playwright dependency for preview runs. Run `make ui-deps` locally first.
Missing Playwright during a CI preview, or missing RuboCop, ESLint or TypeScript in CI, fails the job.
Native SketchUp acceptance remains separate.

### The Windows job

The full route also runs the tests of the code that writes files on a Windows Server 2025 runner, with
Ruby 3.4.9 and paths limited to 259 characters. They cover the export files, the settings file, the climate
data folders, library exports and stored credentials. `tests/ruby/windows_host_test.rb` holds the checks that
need real Windows. It is skipped elsewhere, and only CI runs its Credential Manager check.

A pass shows that this Ruby code works with real Windows files, file locks and Credential Manager. It shows
nothing about SketchUp for Windows: no SketchUp runs there, the Ruby is not the one SketchUp embeds, and the
runner is not Windows 11. It has no redirected folder or network share, and it does not test antivirus
software. PH-Composer has not been run in SketchUp on Windows.

### The Ruby 2.7 job

SketchUp 2021 to 2023 embed Ruby 2.7.2. They read `src/ph_composer.rb`, which must run there to say that PH-Composer
needs a later SketchUp. `make older-sketchup-check` starts the loader on Ruby 2.7 as those versions do. It is part of
`make ci`, which skips it with a message when rbenv has no 2.7. The CI job has 2.7.2 and never skips it.

`make ledger-check` validates the tracked native results. CI compares the log with its base to
prevent rewriting earlier rows. See the [fault evidence procedure](../tools/hostkit/ACCEPTANCE_RUN.md).
`make fixtures-check` records each generating test even if its output is unchanged. Use
the fixture helper or explicitly register a direct writer with `PHC_FIXTURE_OWNERS`.

`make verify` runs what the files changed on your branch need: their tests, browser checks, goldens and
manifests. Use `make lint` and `make test` for focused work. To run only the test files a change touches, use
`make test-ruby T="tests/ruby/<name>_test.rb"` and `make test-js T="tests/js/<name>_test.js"`. Ruby tests run in
shards and print their seeds.
Set `RUBY_TEST_JOBS=1` or use `ruby -Itests tests/all_tests.rb` to investigate order-dependent
failures. Run `make coverage` for an informational line-coverage report (pass `RUBY_COVERAGE_MIN`,
`JS_COVERAGE_MIN` or `PYTHON_COVERAGE_MIN` to enforce a floor on a specific run).

Four tests skip unless you give them an input or a dependency that the repository does not hold. Set
`PH_COMPOSER_CLIMATE_CORPUS` to a folder of Phius station files you are licensed to use, to run
`tests/ruby/climate_station_corpus_test.rb`. Set `PH_COMPOSER_MAP_DATA` as the
[outline map data guide](../tools/map_data/README.md) says, to check the shipped map borders against
their source. Run `uv run --group phx pytest tests/python` for the PHX round trips of the exported site, the exported
Shades and a Zone left out of every Building Segment as an Attached zone. Keep the location of any licensed files in a gitignored
`_private/` manifest, never in a tracked file.

The lint tools are RuboCop, ESLint, TypeScript (`tsc`), Steep (`rbs-inline` + `steep`), and Ruff. Install the project's dependencies with `bundle install` and `pnpm install --frozen-lockfile` if lint or type-checking reports a skip. Each failure names the rule and the fix. The rules are in the linter's own configuration: `.rubocop.yml`,
`eslint.config.mjs`, `pyproject.toml`, `Steepfile`, `tsconfig.json`, and the `lint_*` scripts and
`panel_manifest.js` in [tools](../tools/.index.md). `make test` stays Bundler-free.
Use `~` or `<repo>` in public instructions. CI flags possible model and workbook files for human review.

## Before an automated merge

From the current trusted base checkout, fetch the PR head and run
`python3 tools/pr_guard.py --pr <number> --head <reviewed-sha>`. The read-only check confirms the PR is
open at the reviewed commit. On a panel change, counting both sides of a rename, it checks the PR body
and issue comments for an embedded image. Inspect the
actual image and its synthetic content. Use `--reviewed-nonvisual` only after reviewing a change
that leaves the UI and UX unchanged. Stop on failure. Use `--match-head-commit <reviewed-sha>`
when merging to guard against a later push.

## Git hooks

`make hooks` installs the repository hooks. `make ci` also installs them when the checkout
has no configured hooks path. Pre-commit runs checks for the staged paths. Changes to a
shared linter configuration run its full check. The commit message hook requires the
[DCO sign-off](DCO.md).

The pre-push hook guards `main` on the canonical remote. A direct push to `main` may change anything
under `planning/`. It may also add or edit agent instructions (`AGENTS.md`, `REVIEW.md`, skill files and
Markdown notes under `.agents/`, and the skill links under `.claude/skills/`), the root `README.md`, and
prose under `docs/` and `context/`. The hook refuses every other change and names its path. Outside
`planning/`, that includes a deleted or renamed file, an executable file and a symbolic link in place of
prose, as well as the documents that [CI sends to the full suite](../tools/ci_scope.py), because those are
test inputs or ship as generated copies. Refused changes go through a pull request, where the CI gate runs
before the merge. The hook does not read pushes to a branch, a tag, a fork or a mirror on another host.

For a code change, run the final gate before committing:

```sh
make ci && git commit -s
```

## Fixtures and coverage

- Edit [Help](HELP.md) and run `make help` to regenerate the offline HTML.
- Edit the [agent operating guide](AGENT_GUIDE.md) and run `make fixtures` to copy it into
  the extension. Section headings define discovery topic IDs.
- Change registered API declarations at their source. Run `make fixtures` to regenerate the
  [API reference](API_REFERENCE.md). Its schemas and examples come from the declarations.
- Review every regenerated fixture. `make fixtures-check` compares the generated contents
  with the files in your checkout.

After adding, renaming or re-declaring a panel module, run `make panel-manifest`. After editing
shipped `html/` or `python/` files, run `make runtime-manifest` before `make ci`. The
[technical architecture](../context/TECH_STACK.md#pyodide-and-export-boundary) explains the
pinned runtime. `make runtime-browser-check` runs its browser probe. The browser check exercises
the pinned HBJSON translation outside SketchUp.

## Build, install and reload

```sh
make rbz       # dist/ph_composer.rbz
make install  # replaces this extension in SketchUp 2027's Plugins folder
make install SKETCHUP_VERSION=2026
```

You can also install the RBZ through Extension Manager. Restart SketchUp after replacing the
loader. Close and reopen the panel after installing changes to its assets.

`make runtime-check` requires a versioned license for each pinned wheel. When updating a wheel,
copy its upstream license into `src/ph_composer/vendor/licenses/` under the new wheel name and
version, and remove the superseded file.

`make rbz-check` verifies the package contents and size limits. The package's
`ph_composer/build.json` records a 12-character digest of the shipped files, the source commit and
the sorted list of shipped Ruby files. A `-dirty` suffix identifies a build made with local source
changes. Help & Diagnostics and support reports show the build. Source checkouts report a development
build. A package loads only the Ruby files its record lists, so a file left by installing over an
older build is not loaded and is listed in Help & Diagnostics. A record without the list reports its
build as unavailable and loads every file.

## The panel

```sh
make ui-deps
make ui-preview
make ui-checks
make ui-checks UI_CHECKS=tools/ui-preview/spaces_checks.cjs
make ui-fuzz
make ui-gallery
```

The preview runs the real panel in a browser with a stand-in host and synthetic data. Consult
`tools/ui-preview/feature_map.json` to map a tab, subtab, or dialog to its owning JS modules, Ruby
operations, and targeted `make ui-checks UI_CHECKS=...` scripts (`tests/ruby/feature_map_test.rb` and
`tests/js/feature_map_test.js` verify the map offline in `make ci`). `make ui-fuzz` runs the seeded
Playwright UI fuzzer (`tools/ui-preview/fuzz_checks.cjs`, separate from `make ci`) with
deterministic seed replay via `UI_FUZZ_SEED`, `UI_FUZZ_STEPS`, `UI_FUZZ_FIXTURES`, and `UI_FUZZ_SIZES`.
Browser checks record console, page, request and HTTP errors. The gallery captures screen states.
See the [preview guide](../tools/ui-preview/.index.md) for fixtures, screenshots and traces.

## Test in SketchUp

Use the [native acceptance procedure](../.agents/skills/ph-composer-native-acceptance/SKILL.md)
with the [case ledger](../planning/native-acceptance/README.md). Start from the specified build
and fixture in a fresh SketchUp process. Use the [host kit](../tools/hostkit/.index.md) for
fixture setup, bounded waits and read-back. Use [native controls](../context/NATIVE_CONTROL_CAPABILITIES.md)
for assertions that depend on SketchUp gestures, pixels or windows. Record the observed results
and verify restoration of the normal build after fault cases.

The development bridge evaluates Ruby in SketchUp. Install and remove it with
`make bridge-install` and `make bridge-uninstall`. Like `make install` and the host kit, they act on SketchUp 2027;
add `SKETCHUP_VERSION=2026` for the other version. On a development machine the bridge stays
installed. A check that removes it, such as the release check below, ends with
`make bridge-install` as soon as the check is recorded. Reinstalling needs no approval. The bridge
loads at the next SketchUp start. Keep host fixtures and raw evidence in
gitignored `_private/`. Before closing a document, `launch`, `swap` and `quit` verify that
no document is open, or that the sole open document is a file with no unsaved changes or a
disposable fixture under `_private/host/` or a temporary folder. In SketchUp 2026 the document's window
must also show that same file, because 2026 can report the wrong path. They refuse unsaved changes in any
other document, multiple open document windows, or an unresponsive bridge unless
`--discard-open-documents` is passed. That flag first saves a copy of those changes and prints its
path. When the bridge does not answer, no copy is possible and the flag still ends SketchUp. See the
[host kit](../tools/hostkit/.index.md) for the command reference and the
[acceptance run procedure](../tools/hostkit/ACCEPTANCE_RUN.md) for evidence receipts.

The [foundation example](../tools/examples/foundation/README.md) shows a complete feature built
against the public contracts. The [authoring walkthroughs](../tools/examples/authoring/README.md)
exercise commands with the panel closed.

## Profile interaction latency

Use the [interaction benchmark](../tools/hostkit/INTERACTION_PERFORMANCE.md) when a
change adds work to SketchUp observers, panel snapshot sections, or panel rendering.
Start with the same installed build, camera, tool, click target, panel tab, and
fixture in each condition. Compare the panel open, minimized, and closed. Verify the
resulting selection or edit path after the gesture. Use a larger synthetic Model
with the same gesture to check whether work grows with unrelated inventory.

Record SketchUp main-thread timer gaps, per-query Ruby timings, outgoing script size,
and Chromium receive and frame acknowledgements separately. Keep timeouts and failed
gestures in the run record. For a native paint claim, capture the relevant native
window in a separate pass. Store raw traces and real Models under `_private/`, and
stop the opt-in capture after the trial. Review the [panel performance guidance](../context/TECH_STACK.md#panel-interaction-performance)
before putting a new whole-Model read on this path.

## Answer a support report

1. Match the incident reference to its log record. Use `session`, `request` or `run_id` to
   follow related records.
2. Match the log's `build` to its source commit. For a development or dirty build, ask for the
   checkout details if the report cannot identify the source.
3. Check the reported `effect`. Explain whether the model changed and what the user should
   inspect when the effect is unknown.
4. Reproduce the issue with synthetic data. Record the build that carries the fix and the
   offline or host checks that verified it.

## Prepare a release

### Version numbers

A version is `MAJOR.MINOR.PATCH` with an optional suffix: `aN` for an alpha, `bN` for a beta and
`rcN` for a release candidate. `N` starts at 1 and has no leading zero. PH-Composer is in alpha:
the series is `0.2.0a1`, `0.2.0a2`, `0.2.0a3`, and its base `0.2.0` stays the same throughout.
A published version is never rebuilt or reused. A fix ships under the next number. The release
tag is `v` followed by the version, for example `v0.2.0a1`.

`PhComposer::VERSION` in `src/ph_composer.rb` is the only place the version is written.
Extension Manager, Help & Diagnostics, support reports and the agent interface read it. Help, the
README and the site carry no version: they use the permanent download link,
https://github.com/ph-composer/ph-composer-skp/releases/latest/download/ph_composer.rbz. A build
from a commit that is not a release tag reports the last version with its own build and commit.

### Who can release

A release starts with a `v*` tag. Repository ruleset 28937915, "Tags: admins only", allows only
repository admins and organization owners to create, move or delete any tag; only a `v*` tag
starts the release workflow. Published releases are immutable: once a release is published,
its asset and tag cannot be changed. A draft is not, so a draft that fails its host check is
deleted, with its tag, before anything is published. The
[release workflow](../.github/workflows/release.yml) creates the draft with its own token and
needs no stored secret.

### Release steps

1. **Bump pull request.** Change `VERSION` in `src/ph_composer.rb` and nothing else that states a
   PH-Composer version. If this release adds a SketchUp version, also change the list and run
   `make supported-versions` (see [Supported SketchUp versions](#supported-sketchup-versions)). Merge it when the CI gate
   is green.
2. **Tag.** An admin tags the merge commit and pushes the tag:
   `git tag v<version> <commit>` then `git push origin v<version>`.
3. **Release workflow.** The tag starts it. It stops unless the tag is `v` followed by `VERSION`
   and the tagged commit is on `main`, and it stops if a release on that tag already exists,
   draft or published. It runs `make ci`, `make rbz` and `make rbz-check`, and
   stops if the archive's `build.json` records another commit or a `-dirty` tree. It then
   creates a draft release named `PH-Composer <version>` with one asset, `ph_composer.rbz`. The
   notes come from [the release notes template](../tools/release_notes.md), filled with the
   supported SketchUp versions, version, build, commit and the asset's SHA-256 by `tools/release.py`, followed by GitHub's list
   of pull requests merged since the previous tag on the tagged commit's history. Just before it creates the draft, it stops if
   the tag no longer points to the commit it built. The run's summary page shows the notes as
   written; keep it as the record of the build. Do not move a tag while its run is in progress.
4. **Host check** on the draft's asset, not a local build, in each SketchUp version the notes name. For
   SketchUp 2026 add `SKETCHUP_VERSION=2026` to both `make` commands. Run `make bridge-uninstall`, uninstall
   any PH-Composer build in Extension Manager, restart SketchUp and confirm that neither the bridge
   state file nor the extension is present. Download the asset with
   `gh release download v<version> --pattern ph_composer.rbz`. Confirm that its SHA-256
   (`shasum -a 256 ph_composer.rbz`) matches the run's summary, that its `ph_composer/build.json`
   build matches the summary, and that its 12-character commit starts the commit there. Install
   it through Extension Manager and restart SketchUp. Confirm that Help & Diagnostics shows the
   version and build, open the panel and run one HBJSON export. Edit the draft's notes: put the
   SketchUp build you used in "Tested on", and correct "Model compatibility" if this release
   opens models from earlier builds or breaks more. Then run `make bridge-install` for each version.
   With the asset installed in SketchUp 2026 and 2027 and the bridge back in both, run
   `uv run tools/hostkit/release_check.py --rbz ph_composer.rbz`. It builds the same synthetic Model in each version,
   compares the exports, and opens the Model saved in 2026 in 2027. It takes about a minute and must end with `PASS`.
   On `FAIL`, do not publish. See [the release check](../tools/hostkit/.index.md#the-release-check).
5. **Publish.** First confirm the tag still names the built commit:
   `gh api repos/ph-composer/ph-composer-skp/commits/refs/tags/v<version> --jq .sha` must print
   the commit in the run's summary. Then confirm the draft still holds exactly one asset,
   `ph_composer.rbz`, with the host-checked SHA-256: `gh release view v<version> --json assets
   --jq '.assets[].name'` must print only that name, and a download into a new empty folder
   (`gh release download v<version> --pattern ph_composer.rbz --dir "$(mktemp -d)"`) must succeed
   and give the same `shasum -a 256`.
   Stop on any difference: once published, the asset cannot be changed. Then run
   `gh release edit v<version> --draft=false --latest`.
   Do not flag the release as a pre-release: GitHub's latest release skips flagged releases, and
   the permanent link would stop working. `--latest` is needed because GitHub does not order
   versions with a suffix by itself. Download the permanent link and check its SHA-256 against
   the run's summary. Add a row to the release table in the
   [project status](../planning/STATUS.md) with the host check.
6. **Site.** Rebuild ph-composer.com so that Check for updates sees the release:
   `gh workflow run deploy.yml -R ph-composer/ph-composer.github.io`. When the run finishes, confirm
   that `curl -sS https://ph-composer.com/latest.json` shows the new version, and that `oldest_sketchup` is the first year
   in the list. The site also rebuilds
   once a day, so a missed step corrects itself within a day. GitHub Pages lets the file be cached for
   up to ten minutes.

### Supported SketchUp versions

`src/ph_composer/supported_sketchup.json` is the one list of SketchUp versions that PH-Composer supports and is tested
on, on macOS, by year and oldest first. These read it:

| Reader | What it takes from the list |
| --- | --- |
| The loader | It does not load PH-Composer in a SketchUp older than the first year |
| Extension Manager, Help & Diagnostics, support reports, feedback | Which versions are tested, and whether this one is |
| `tools/release.py` | "Tested on" in the release notes, with one host check for each version |
| `make supported-versions` | It writes the README and its table, [Help](HELP.md) and its offline copy, and the other documents |
| ph-composer.com | `oldest_sketchup` in `latest.json`, and its table. It reads the file at the tag of the latest release, so keep the path and the shape |

`make lint-docs` fails when a document says something else, or names a supported version in words the tool cannot keep
current. Until a version is in the list, PH-Composer loads there and says that it is not tested.

**To add a version** in the release pull request, once its host checks have passed:

1. Add the year to the list, for example `"sketchup": [2026, 2027]`.
2. Run `make supported-versions` and review the diff.

**To drop the oldest version**, remove its year and run the same command. Then edit what the list does not decide:
the last release that supported it in `src/ph_composer/older_sketchup.rb` (a test fails until you do), the same
sentence in Help, the Ruby and Chromium versions named beside the old floor, and the code marked `2026 only`. Name that
last release in the release notes and in the table on the site.

### When a step fails

| Failure | What to do |
| --- | --- |
| The workflow fails | Nothing is published. Delete any draft the run left, which may have no asset (`gh release list` shows drafts), then an admin deletes the tag. The fix merges to `main` and the same version is tagged again. A version that was never published may be tagged again. |
| The host check fails | Delete the draft and the tag. Merge the fix and tag the same version again. If this release added a SketchUp version and the fix has to wait, take the version out of the list and run `make supported-versions`, because the README on `main` already names it. |
| A defect is found after publishing | The release stays. The fix ships as the next version. |
| The workflow is unavailable | Cut the release by hand, as below, and say so in the status row. |

### Cutting a release by hand

Work in a fresh clone of the tag, so that no ignored file under `src/` enters the archive, with
the toolchain of the [CI workflow](../.github/workflows/ci.yml). The script stops if a release
on the tag exists, draft or published, or if the lookup fails. Then run, with your version in
place of `0.2.0a1`:

```sh
set -euo pipefail
tag="v0.2.0a1"
python3 tools/release.py check-tag "$tag"
if out="$(gh release view "$tag" --repo ph-composer/ph-composer-skp 2>&1)"; then
  echo "a release on $tag already exists"; exit 1
elif [ "$out" != "release not found" ]; then
  echo "the release lookup failed: $out"; exit 1
fi
previous="$(git describe --tags --abbrev=0 --match 'v[0-9]*' "$tag^")"
git merge-base --is-ancestor HEAD origin/main
make ci
make rbz
make rbz-check
notes="$(mktemp)"
python3 tools/release.py notes "$tag" --commit "$(git rev-parse HEAD)" --out "$notes"
cat "$notes"
test "$(gh api "repos/ph-composer/ph-composer-skp/commits/refs/tags/$tag" --jq .sha)" = "$(git rev-parse HEAD)"
gh release create "$tag" dist/ph_composer.rbz --verify-tag --draft \
  --title "PH-Composer ${tag#v}" --notes-file "$notes" --generate-notes \
  --notes-start-tag "$previous"
```

Keep the printed notes as the record of the build, then run steps 4 and 5.
