.PHONY: ci ci-run ci-docs syntax lint lint-ruby lint-architecture lint-versions lint-js lint-css lint-python lint-citations lint-paths lint-docs verify test test-ruby test-js fixtures fixtures-check coverage hostkit-test python-check \
        panel-manifest panel-manifest-check typecheck-js rbs-generate typecheck-ruby ui-preview ui-deps ui-checks ui-fuzz ui-gallery mockup-new rbz rbz-check install clean bridge-install \
        bridge-uninstall runtime-check runtime-pin-check runtime-manifest runtime-browser-check \
        hooks hooks-auto help help-check supported-versions supported-versions-check older-sketchup-check

# `.ruby-version` pins 3.2.2, the Ruby the current proving host embeds. rbenv resolves it when it
# is installed; without rbenv this falls back to whatever `ruby` is on PATH, and the suite's own
# version guard says so if that is outside the supported span.
# `:=`, not `?=`: a recursive assignment re-runs `rbenv which` on every recipe line naming $(RUBY).
ifeq ($(origin RUBY),undefined)
RUBY := $(shell rbenv which ruby 2>/dev/null || command -v ruby)
endif
export RUBY
# Each lint target takes its file list from a variable so the pre-commit hook can run the same target on
# the staged files alone (tools/githooks/staged_checks.py). The defaults are the whole tree. A command-line
# assignment overrides them; an environment variable of the same name does not, so CI cannot be narrowed by one.
RB_FILES = $(shell find src tests tools -name '*.rb' -type f | sort)
RUBOCOP_ARGS =
ARCH_LINT_ARGS =
CSS_LINT_ARGS =
ESLINT_ARGS = .
RUFF_ARGS = tools tests/python src/ph_composer/python
CITATION_FLAGS = --untracked
CITATION_PATHS = src tests
PATH_LINT_FLAGS = --untracked
PATH_LINT_PATHS = .
JS_TESTS := $(wildcard tests/js/*_test.js services/feedback/*_test.mjs)
# Rubocop is reached through the bundler that belongs to $(RUBY), never whatever `bundle` is first
# on PATH: on macOS that is the system Ruby's, which cannot read this lock.
BUNDLE := $(dir $(RUBY))bundle
# A linked worktree (`.claude/worktrees/<slug>`) has no gems or node_modules of its own: they live in the main
# checkout. Run Bundler against the main checkout's Gemfile (its `.bundle/config` names the gems' path, and a
# worktree's own config would override a BUNDLE_PATH variable) and its eslint, so the worktree gate lints the
# worktree's files exactly as the main checkout does; in a worktree a missing linter fails the gate instead of
# printing a skip.
# A linked worktree's git directory differs from the shared one; a primary checkout's does not, whatever its
# layout (a separate git directory, a submodule). The main checkout is the first entry `git worktree list` gives.
GIT_DIR_ABS := $(shell git rev-parse --path-format=absolute --git-dir 2>/dev/null)
GIT_COMMON_DIR := $(shell git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
ifneq ($(GIT_DIR_ABS),$(GIT_COMMON_DIR))
IN_WORKTREE := 1
MAIN_CHECKOUT := $(shell git worktree list --porcelain | sed -n '1s/^worktree //p')
export BUNDLE_GEMFILE := $(MAIN_CHECKOUT)/Gemfile
ESLINT := $(MAIN_CHECKOUT)/node_modules/.bin/eslint
TSC := $(MAIN_CHECKOUT)/node_modules/.bin/tsc
else
ESLINT := node_modules/.bin/eslint
TSC := node_modules/.bin/tsc
endif
# The SketchUp that `install`, `bridge-install` and `bridge-uninstall` act on; SKETCHUP_VERSION=2026 names the other.
SKETCHUP_VERSION ?= 2027

# Every target docs/DEVELOPMENT.md claims for the offline loop that exists today. `ci` holds a machine-wide
# lock (tools/gate_lock.py) so two gates never run at once; `ci-run` is the gate itself.
ci:
	@python3 tools/gate_lock.py $(MAKE) --no-print-directory ci-run

ci-run: hooks-auto syntax older-sketchup-check lint test fixtures-check panel-manifest-check typecheck-js typecheck-ruby help-check runtime-check runtime-pin-check \
    hostkit-test python-check rbz rbz-check ledger-check

# Comparison checks use committed revisions. CI calls this on the tested merge or main push.
.PHONY: ci-diff
ci-diff:
	@test -n "$(BASE)" || { echo "ci-diff needs BASE=<base revision>"; exit 1; }
	@$(RUBY) tools/api_reference/check_shapes.rb "$(BASE)"
	@$(MAKE) phx-diff BASE="$(BASE)"
	@route=$$(node tools/panel_changes.cjs "$(BASE)") || exit 1; \
	  if [ "$$route" = run ]; then $(MAKE) preview-check; fi

.PHONY: phx-diff phx-check preview-check
# Foundation contributors such as shell/model_metadata.rb also feed translation.
phx-diff:
	@changes=$$(git diff --name-only "$(BASE)" HEAD -- 'src/ph_composer/**/*.rb' src/ph_composer/python \
	    tests/fixtures tests/python pyproject.toml uv.lock) || exit 1; \
	  if [ -n "$$changes" ]; then $(MAKE) phx-check; fi

phx-check:
	@uv run --frozen --group phx pytest tests/python/test_*_phx_round_trip.py

preview-check: $(if $(CI),ui-deps)
	@$(MAKE) ui-checks

# Local check for prose, planning and skill commits. Changes to code or generated docs
# (docs/AGENT_GUIDE.md, docs/API_REFERENCE.md) still gate with `make fixtures-check` or `make ci`.
ci-docs: hooks-auto lint-citations lint-paths lint-docs help-check

syntax:
	@$(RUBY) tools/ruby_syntax.rb $(RB_FILES)

# What a SketchUp older than PH-Composer supports runs, on Ruby 2.7, which SketchUp 2021 to 2023 embed. It uses
# rbenv's 2.7 and says so when there is none and the check is skipped. CI names OLD_RUBY, and then a missing Ruby or
# another version is a failure.
OLD_RUBY = $(lastword $(sort $(wildcard $(or $(RBENV_ROOT),$(HOME)/.rbenv)/versions/2.7.*/bin/ruby)))
older-sketchup-check:
ifeq ($(origin OLD_RUBY)$(OLD_RUBY),file)
	@echo "older-sketchup-check: SKIPPED, no Ruby 2.7 here, so nothing showed that the loader runs in SketchUp 2023."
	@echo "older-sketchup-check: install it with 'rbenv install 2.7.2'. CI has a job that runs this check."
else
	@version=$$("$(OLD_RUBY)" -e 'print RUBY_VERSION') || { echo "older-sketchup-check: cannot run '$(OLD_RUBY)'"; exit 1; }; \
	case "$$version" in \
	  2.7.*) ;; \
	  *) echo "older-sketchup-check: needs Ruby 2.7, and $(OLD_RUBY) is $$version"; exit 1 ;; \
	esac; \
	"$(OLD_RUBY)" tests/ruby/older_sketchup_test.rb && echo "older-sketchup-check: ok on Ruby $$version"
endif

# JavaScript tests run under tools/js_test_guard.js, which kills the test process tree once its resident
# memory passes JS_TEST_MAX_RSS_MB, and each test has a time limit. A failing assertion that printed a stub
# DOM node once grew three processes past 100 GB each and stalled the machine; a Node heap flag does not
# stop that, because the memory is not the JS heap. `--test-force-exit` ends each file once its tests
# finish: a panel test leaves a request pending, and its 20 s recovery timer (request.js) otherwise holds
# the process open, about 20 s idle per file (the suite took 64 s without it, 2.7 s with it). On macOS that
# early exit dropped results still in a file's stdout pipe, so the runner counted fewer tests and passed
# (5 of 30 runs); tools/js_test_stdout.js, preloaded into every test process, makes that pipe blocking.
JS_TEST_MAX_RSS_MB ?= 4096
NODE_TEST_TIMEOUT_MS ?= 60000
export JS_TEST_MAX_RSS_MB ESLINT TSC
ifdef IN_WORKTREE
test test-js ci-diff: export NODE_PATH := $(MAIN_CHECKOUT)/node_modules$(if $(NODE_PATH),:$(NODE_PATH))
endif

# One run reports every language's failures instead of stopping at the first. The JavaScript files
# are found by glob, including the standalone feedback relay’s tests. The Ruby suite runs as one process
# per processor (tests/parallel_tests.rb; RUBY_TEST_JOBS overrides the count); `$(RUBY) -Itests
# tests/all_tests.rb` is the same suite in one process.
test: hooks-auto
	@$(RUBY) -Itests tests/parallel_tests.rb; ruby_status=$$?; \
	 if [ -n "$(JS_TESTS)" ]; then \
	   node tools/js_test_guard.js node --require ./tools/js_test_stdout.js --test --test-force-exit --test-timeout=$(NODE_TEST_TIMEOUT_MS) $(JS_TESTS); js_status=$$?; \
	 else echo "JavaScript suite: no tests found"; js_status=1; fi; \
	 uv run pytest; py_status=$$?; \
	 exit $$((ruby_status | js_status | py_status))

# Focused runs of the test files a change touches (the `verify` skill); `T` names them, separated by
# spaces or newlines. Ruby runs on the pinned interpreter, which a bare `ruby` on PATH may not be.
# JavaScript runs through the guard, as the suite does: a failed assertion on a stub DOM node can print
# without bound. The list reaches the shell as one environment variable and is split there, so nothing in
# it is read as recipe text, and every named file must exist before anything runs: Node would otherwise
# pass a run that skipped a misspelt file.
test-ruby test-js: export FOCUSED_TESTS := $(T)

FOCUSED_FILES = set -f; set -- $$FOCUSED_TESTS; \
	if [ -z "$$1" ]; then echo '$@: name the files, as in: make $@ T="$(1)"'; exit 1; fi; \
	for file in "$$@"; do [ -f "$$file" ] || { echo "$@: no such test file: $$file"; exit 1; }; done

test-ruby:
	@$(call FOCUSED_FILES,tests/ruby/feature_map_test.rb); \
	for file in "$$@"; do $(RUBY) -Itests "$$file" || exit 1; done

test-js:
	@$(call FOCUSED_FILES,tests/js/feature_map_test.js); \
	node tools/js_test_guard.js node --require ./tools/js_test_stdout.js --test --test-force-exit --test-timeout=$(NODE_TEST_TIMEOUT_MS) "$$@"

# Three rule sets, one target. Rubocop and eslint are developer tools the extension does not
# need, so each prints a named skip when absent and `make test` keeps working on a checkout with
# neither. CI installs both, so nothing skips there; a local skip is not gate evidence.
lint: hooks-auto lint-ruby lint-architecture lint-js lint-css lint-python lint-citations lint-paths lint-docs

lint-ruby:
	@if [ -x "$(BUNDLE)" ] && $(BUNDLE) check >/dev/null 2>&1; then \
	  $(BUNDLE) exec rubocop $(RUBOCOP_ARGS); \
	elif [ -n "$(IN_WORKTREE)$(CI)" ]; then \
	  echo "lint-ruby: rubocop not found in the development checkout's vendor/bundle (run 'bundle install' there)"; exit 1; \
	else \
	  echo "lint-ruby: skipped, rubocop is not installed (run 'bundle install')"; \
	fi

# With it, the check that keeps differences between SketchUp versions in one file and counts them.
lint-architecture: lint-versions
	@$(RUBY) tools/lint_architecture.rb $(ARCH_LINT_ARGS)

lint-versions:
	@$(RUBY) tools/lint_sketchup_versions.rb

lint-js:
	@if [ -x "$(ESLINT)" ]; then \
	  "$(ESLINT)" $(ESLINT_ARGS); \
	elif [ -n "$(IN_WORKTREE)$(CI)" ]; then \
	  echo "lint-js: eslint not found in the development checkout's node_modules (run 'pnpm install' there)"; exit 1; \
	else \
	  echo "lint-js: skipped, eslint is not installed (run 'pnpm install')"; \
	fi

lint-css:
	@node tools/lint_css.js $(CSS_LINT_ARGS)

# Shipped code and tests never cite planning documents (context/CODING_STANDARDS.md, "Comments").
# Planning ids: phase stages (P1-D, P3b-01, P4-01, P4-08b), interview questions (Q18), decisions (D7, R-D4,
# D3b-02), acceptance cases (A02, R06, S01, T01, M01) and contract, requirement or finding numbers (C4, I10, U1,
# B2, F8, F26). A review finding kept as a code comment is written `REVIEW F05` and is not a planning id.
PLANNING_IDS := \b(P\d-[A-F]\d?|P\d+[a-z]\d*-\d+|P\d+-\d+[a-z]?|M\d\d[a-z]?|Q\d{1,2}|D\d{1,2}|D\d+[a-z]\d*-\d+|D-\d+|M\d[a-z]|R-D\d+|R0\d|A\d\d|S\d\d|T\d\d|B\d|C\d|I\d{1,2}|U\d|(?<!REVIEW )F\d\d?)\b
# An SVG path's data (`<path d="M12 4v16"/>`) is skipped whole: its move commands read as register ids. Only the
# value of a `d` written first in a `<path` tag, or a URL-encoded `%3Cpath` in a stylesheet, holding path data is
# skipped: a move to two coordinates, the first read whole and the second free to start at its sign or point, then
# path characters. The lookbehind is fixed length, which every PCRE2 git links reads, so a `d` after another
# attribute is linted like any text: write `d` first.
SVG_PATH_DATA := (?<=<path |%3Cpath )d\s*=\s*([\x22\x27])\s*[Mm]\s*(?>[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)(?:[\s,]+|(?=[-+.]))[-+]?[\d.][-+\d\s,.eEMmLlHhVvCcSsQqTtAaZz]*\1(*SKIP)(*FAIL)|
# Planning moves when it is archived; a citation into it breaks. The vendored payload is exempt.
lint-citations:
	@git grep $(CITATION_FLAGS) -nP '$(SVG_PATH_DATA)planning/|\bPRD\b|CONTRACTS\.md C\d|$(PLANNING_IDS)' -- $(CITATION_PATHS) \
	    ':!src/ph_composer/vendor' \
	    ':!tests/fixtures'; status=$$?; \
	if [ $$status -eq 0 ]; then \
	  echo "lint-citations: cite context/ instead of planning (context/CODING_STANDARDS.md). A test that needs such a path or id as data builds it from parts, as tests/python/test_ci_scope.py does."; exit 1; \
	elif [ $$status -eq 1 ]; then echo "lint-citations: ok"; \
	else echo "lint-citations: git grep failed ($$status)"; exit 1; \
	fi

lint-paths:
	@python3 tools/lint_paths.py $(PATH_LINT_FLAGS) -- $(PATH_LINT_PATHS)

# References from code to documents and from instructions to targets and files, public prose, skill links, the
# planning indexes and the size of what an agent loads (tools/lint_docs.py).
lint-docs: supported-versions-check
	@python3 tools/lint_docs.py

# The one list of supported SketchUp versions, src/ph_composer/supported_sketchup.json, written into every document
# that states it (docs/DEVELOPMENT.md, "Supported SketchUp versions").
supported-versions:
	@python3 tools/supported_versions.py --write
	@$(MAKE) --no-print-directory help

supported-versions-check:
	@python3 tools/supported_versions.py

# What the files changed on this branch need before a commit (the `verify` skill). VERIFY_ARGS=--plan prints it.
verify:
	@uv run --no-project python tools/verify.py $(VERIFY_ARGS)

lint-python:
	@uv run ruff check $(RUFF_ARGS)
	@uv run ruff format --check $(RUFF_ARGS)

# The owning tests, one per golden: exactly one test may write each file (docs/DEVELOPMENT.md
# "Fixtures and coverage"). A new golden adds its owner here and its path below.
FIXTURE_OWNERS := phase_one_export segment_export_rules segment_certification segment_foundation_interface segment_airtightness segment_mechanical mixed_use_export program_export program_records thermal_bridge_export shading_export mechanical_export mechanical_hot_water_export mechanical_heat_pump_export mechanical_electric_heater_export mechanical_heating_coverage mechanical_pump_export mechanical_fan_export mechanical_photovoltaic_export piping_export ducting_export window_export window_opaque_export window_opaque_panel api_reference agent_guide climate_folder_scan climate_export enclosed_volume project_details library_import_review
# Python owners run after the Ruby ones, whose extractions they translate.
PYTHON_FIXTURE_OWNERS := tests/python/test_site_sections.py::test_board_18_reloads_with_its_site_on_the_building_segment_and_owns_the_result_golden \
  tests/python/test_window_sections.py::test_empty_registered_window_sections_write_the_two_zone_golden
FIXTURE_PATHS := tests/fixtures tests/python/fixtures docs/API_REFERENCE.md src/ph_composer/agent_access/guide.md

fixtures:
	@owners=$$(mktemp) || exit 1; trap 'rm -f "$$owners"' EXIT; \
	 export PHC_FIXTURE_OWNERS="$$owners" PHC_WRITE_FIXTURES=1; \
	 if [ -z "$(strip $(FIXTURE_OWNERS))" ]; then echo "fixtures: no generated goldens yet"; else \
	  $(RUBY) -Itests -Itests/ruby $(addprefix -r,$(addsuffix _test,$(FIXTURE_OWNERS))) -e "" || exit 1; fi; \
	 uv run pytest -q $(PYTHON_FIXTURE_OWNERS) || exit 1; \
	 python3 tools/fixture_owners.py "$$owners"

# Regenerate, then fail if that changed any golden on disk. The comparison is by content, not against
# the last commit, so a golden regenerated and not yet committed passes and `make ci && git commit -s`
# works in one chain; CI's clean checkout compares against the commit itself.
# Paths are resolved when each snapshot runs, so a golden the regeneration creates or deletes counts.
FIXTURE_SUMS = for p in $(FIXTURE_PATHS); do [ ! -e "$$p" ] || find "$$p" -type f; done | xargs cksum | LC_ALL=C sort
fixtures-check:
	@before=$$($(FIXTURE_SUMS)); \
	 $(MAKE) --no-print-directory fixtures >/dev/null || exit 1; \
	 after=$$($(FIXTURE_SUMS)); \
	 if [ "$$before" != "$$after" ]; then \
	   echo "fixtures are stale; 'make fixtures' created, rewrote or removed these, so commit the result:"; \
	   printf '%s\n%s\n' "$$before" "$$after" | LC_ALL=C sort | uniq -u | awk '{ print $$3 }' | LC_ALL=C sort -u; \
	   exit 1; \
	 fi
	@echo "Fixtures up to date"

# Separate from ci: informational line-coverage report. Override any *_COVERAGE_MIN on the command line
# to enforce a floor for a specific run; the defaults report coverage without failing the target.
RUBY_COVERAGE_MIN ?= 0
JS_COVERAGE_MIN ?= 0
PYTHON_COVERAGE_MIN ?= 0

coverage:
	@$(RUBY) tools/coverage_ruby.rb $(RUBY_COVERAGE_MIN)
	@NODE_TEST_TIMEOUT_MS=$(NODE_TEST_TIMEOUT_MS) node tools/coverage_js.js $(JS_COVERAGE_MIN)
	@uv run pytest -q --cov=src/ph_composer/python --cov-report=term --cov-fail-under=$(PYTHON_COVERAGE_MIN) tests/python

# The panel pages' <script> lists, generated from the PhComposerUI.define declarations
# (tools/panel_manifest.js). Rewrite after adding, renaming or re-declaring a panel module.
panel-manifest:
	@node tools/panel_manifest.js --write

panel-manifest-check:
	@node tools/panel_manifest.js

# Dev-only TypeScript `checkJs` + JSDoc check over opted-in panel files and generated module types.
typecheck-js:
	@if [ -x "$(TSC)" ]; then \
	  "$(TSC)" -p tsconfig.json --noEmit; \
	elif [ -n "$(IN_WORKTREE)$(CI)" ]; then \
	  echo "typecheck-js: tsc not found in the development checkout's node_modules (run 'pnpm install' there)"; exit 1; \
	else \
	  echo "typecheck-js: skipped, typescript is not installed (run 'pnpm install')"; \
	fi

# Regenerate `sig/generated/*.rbs` from `# rbs_inline: enabled` annotations in the Steep pilot files.
rbs-generate:
	@if [ -x "$(BUNDLE)" ] && $(BUNDLE) check >/dev/null 2>&1; then \
	  PATH="$(dir $(RUBY)):$$PATH" $(BUNDLE) exec $(RUBY) tools/rbs_generate.rb; \
	else \
	  echo "rbs-generate: bundler gems are not installed (run 'bundle install')"; exit 1; \
	fi

# Dev-only inline RBS freshness check + Steep static type-check over the Ruby boundary pilot.
typecheck-ruby:
	@if [ -x "$(BUNDLE)" ] && $(BUNDLE) check >/dev/null 2>&1; then \
	  PATH="$(dir $(RUBY)):$$PATH" $(BUNDLE) exec $(RUBY) tools/rbs_generate.rb --check && \
	    PATH="$(dir $(RUBY)):$$PATH" $(BUNDLE) exec steep check; \
	elif [ -n "$(IN_WORKTREE)" ] || [ -n "$(CI)" ]; then \
	  echo "typecheck-ruby: rbs/steep not found in vendor/bundle (run 'bundle install')"; exit 1; \
	else \
	  echo "typecheck-ruby: skipped, rbs/steep gems are not installed (run 'bundle install')"; \
	fi

# The offline help page the extension ships is generated from docs/HELP.md (tools/help/help_page.py).
help:
	@uv run tools/help/help_page.py

help-check:
	@uv run tools/help/help_page.py --check

# The panel preview (tools/ui-preview/.index.md): the real panel, a stand-in host and the synthetic editor.
# Serves the repository root so the page can load the panel files; ctrl-c stops it.
UI_PREVIEW_PORT ?= 8765

ui-preview:
	@echo "preview on http://127.0.0.1:$(UI_PREVIEW_PORT)/tools/ui-preview/; ctrl-c stops it"
	@uv run --no-project python -m http.server $(UI_PREVIEW_PORT) --bind 127.0.0.1

# Playwright is never a project dependency. It lives outside the repository in UI_DEPS, where `make
# ui-deps` installs the pinned version, and drives the installed Chrome. NODE_PATH, when set, wins.
UI_DEPS ?= $(HOME)/.cache/ph-composer-ui
PLAYWRIGHT_VERSION ?= 1.63.0
ui-deps:
	@mkdir -p "$(UI_DEPS)" && cd "$(UI_DEPS)" && { [ -f package.json ] || echo '{"private": true}' > package.json; } \
	  && pnpm add --save-exact playwright@$(PLAYWRIGHT_VERSION)

# The browser checks in tools/ui-preview/ against the preview, on a loopback server this target starts and
# stops. UI_CHECKS narrows the run, as in `make ui-checks UI_CHECKS=tools/ui-preview/spaces_checks.cjs`.
# `fuzz_checks.cjs` is excluded from default UI_CHECKS and runs separately via `make ui-fuzz`.
# When the default port is already serving (the preview pane), the run takes a free port instead; a port
# given on the command line or in the environment is refused when busy.
# Without Playwright the target skips by name. Not part of `ci`: it launches a browser. A browser pass is
# not host acceptance.
UI_CHECKS ?= $(filter-out tools/ui-preview/fuzz_checks.cjs,$(sort $(wildcard tools/ui-preview/*.cjs)))
ui-checks:
	@export NODE_PATH="$${NODE_PATH:+$$NODE_PATH:}$(UI_DEPS)/node_modules"; \
	if [ -z "$(strip $(UI_CHECKS))" ]; then echo "ui-checks: UI_CHECKS names no check"; exit 1; fi; \
	if ! node -e "require.resolve('playwright')" >/dev/null 2>&1; then \
	  if [ -n "$(CI)" ]; then echo "ui-checks: missing Playwright, run make ui-deps"; exit 1; fi; \
	  echo "ui-checks: skipped, Playwright is not resolvable from NODE_PATH=$$NODE_PATH; run 'make ui-deps' (tools/ui-preview/.index.md)"; exit 0; \
	fi; \
	port=$(UI_PREVIEW_PORT); \
	if curl -s -o /dev/null "http://127.0.0.1:$$port/"; then \
	  if [ "$(origin UI_PREVIEW_PORT)" != file ]; then \
	    echo "ui-checks: port $$port is already serving; stop that server or choose another UI_PREVIEW_PORT"; exit 1; \
	  fi; \
	  port=$$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'); \
	  echo "ui-checks: port $(UI_PREVIEW_PORT) is already serving (the preview?), so this run serves on $$port"; \
	fi; \
	uv run --no-project python -m http.server $$port --bind 127.0.0.1 >/dev/null 2>&1 & server=$$!; \
	trap 'kill $$server 2>/dev/null; wait $$server 2>/dev/null' EXIT; \
	for attempt in $$(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$$port/" && break; sleep 0.2; done; \
	status=0; \
	for script in $(UI_CHECKS); do \
	  UI_PREVIEW_PORT=$$port node "$$script" || status=1; \
	done; \
	exit $$status

# Seeded Playwright UI fuzzer over tools/ui-preview/ (`UI_FUZZ_SEED`, `UI_FUZZ_STEPS`, `UI_FUZZ_FIXTURES`,
# `UI_FUZZ_SIZES`). Separate from `make ci`: launches Chrome and is not SketchUp host acceptance.
ui-fuzz:
	@$(MAKE) --no-print-directory ui-checks UI_CHECKS=tools/ui-preview/fuzz_checks.cjs

# Full-size screenshots of every tab, subtab and key container at each panel size, for a design review
# (tools/ui-preview/.index.md). A capture, not a check: UI_GALLERY_OUT names the folder (a temporary
# folder by default), UI_GALLERY_SIZES and UI_GALLERY_FIXTURES narrow the run. With MOCKUP naming a planning
# mockup built on the mockup kit, it shoots that page's scenes beside it and rewrites its README scene table
# instead (UI_GALLERY_SCENES narrows the run).
export MOCKUP
ui-gallery:
	@$(MAKE) --no-print-directory ui-checks UI_CHECKS=tools/ui-preview/gallery/$(if $(MOCKUP),mockup_gallery.cjs,gallery.cjs)

# A new planning mockup from the mockup kit's starter (tools/ui-preview/.index.md, "Mockup kit"): copies
# tools/ui-preview/mockup/starter/ into MOCKUP_DIR and points its page at the kit.
mockup-new:
	@test -n "$(MOCKUP_DIR)" || { echo "mockup-new: set MOCKUP_DIR=planning/features/<slug>/mockups"; exit 1; }
	@test ! -e "$(MOCKUP_DIR)/mockup.html" || { echo "mockup-new: $(MOCKUP_DIR)/mockup.html already exists"; exit 1; }
	@mkdir -p "$(MOCKUP_DIR)" && cp tools/ui-preview/mockup/starter/* "$(MOCKUP_DIR)/"
	@python3 -c 'import os, pathlib, sys; d = pathlib.Path(sys.argv[1]); p = d / "mockup.html"; \
	  p.write_text(p.read_text().replace("\"../mockup.js\"", "\"%s/mockup.js\"" % os.path.relpath("tools/ui-preview/mockup", d)))' "$(MOCKUP_DIR)"
	@echo "mockup-new: $(MOCKUP_DIR)/mockup.html; capture with make ui-gallery MOCKUP=$(MOCKUP_DIR)/mockup.html"

# The development host bridge and helpers: Ruby tests against the stub, then the Python client.
.PHONY: ledger-check
ledger-check:
	@uv run tools/hostkit/acceptance_ledger.py validate >/dev/null

hostkit-test:
	@$(RUBY) -Itests -Itools/hostkit/tests tools/hostkit/tests/all.rb
	@uv run pytest -q tools/hostkit/tests

# ty over the set `[tool.ty.src]` in pyproject.toml includes; ruff's ANN rules require the annotations it reads.
python-check:
	@uv run ty check

# The runtime manifest (src/ph_composer/vendor/manifest.json) pins every asset the loopback server may
# serve. Regenerate it after editing anything under html/ or python/: panel-manifest first, since
# the runtime manifest hashes the pages it writes, then this, then rbz.
runtime-manifest:
	@uv run tools/runtime/vendor.py --refresh-manifest

# Offline: the tree, the Pyodide pin, the gates and the installed-size budget agree with the manifest.
runtime-check:
	@uv run tools/runtime/vendor.py --check

runtime-pin-check:
	@uv run tools/runtime/vendor.py --pins-check

# The shipped runtime page, booted in Chromium 137 (tools/runtime/browser_check.py). Not part of `ci`: it
# launches a browser, and a browser pass is not host evidence.
runtime-browser-check:
	@uv run tools/runtime/browser_check.py

rbz:
	@uv run tools/rbz/build.py

rbz-check:
	@uv run tools/rbz/build.py --check

install:
	@uv run tools/rbz/build.py --install --sketchup-version "$(SKETCHUP_VERSION)"

clean:
	@uv run tools/rbz/build.py --clean

PLUGINS_DIR := $(HOME)/Library/Application Support/SketchUp $(SKETCHUP_VERSION)/SketchUp/Plugins

# Development host bridge (tools/hostkit/host_bridge.rb): never part of the RBZ.
bridge-install:
	@cp tools/hostkit/host_bridge.rb "$(PLUGINS_DIR)/ph_composer_host_bridge.rb"
	@echo "host bridge installed into $(PLUGINS_DIR)"

bridge-uninstall:
	@rm -f "$(PLUGINS_DIR)/ph_composer_host_bridge.rb" "$(PLUGINS_DIR)/../ph_composer_host_bridge.json"
	@echo "host bridge removed"

# The repository's git hooks (.githooks/, docs/DEVELOPMENT.md "Git hooks"): lint, type and manifest checks
# on the staged files before each commit, and a DCO sign-off check on each message.
hooks:
	@git config core.hooksPath .githooks && echo "git hooks: installed from .githooks"

# Installs the hooks once from the targets every contributor runs, so no one has to remember `make hooks`.
# It never replaces a hooks path someone set on purpose, does nothing outside a git checkout, and never fails
# the target that called it: a locked or read-only git config only prints a line.
hooks-auto:
	@if git rev-parse --git-dir >/dev/null 2>&1; then \
	  current=$$(git config --get core.hooksPath || true); \
	  if [ -z "$$current" ]; then \
	    { git config core.hooksPath .githooks && echo "git hooks: installed from .githooks"; } || \
	      echo "git hooks: could not set core.hooksPath; run 'make hooks' later"; \
	  elif [ "$$current" != ".githooks" ]; then \
	    echo "git hooks: core.hooksPath is $$current, not .githooks; run 'make hooks' to use this repository's"; \
	  fi; \
	fi
