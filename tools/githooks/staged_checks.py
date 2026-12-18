"""The checks the repository's git hooks run (docs/DEVELOPMENT.md, "Git hooks").

`pre-commit` runs the parts of `make lint`, `make python-check` and the two manifest checks that the
staged files can affect, through the same Makefile targets CI runs. The linters read only the staged
files, because the checkout is shared and another contributor's unfinished file should not fail this
commit. Three things still read more: the type check reads its whole configured set, since a subset
changes its verdict; the manifest checks read the tree they hash; and a change to a linter's own
configuration lints the whole tree. `commit-msg` refuses a message without a DCO sign-off (docs/DCO.md).

Nothing here fixes or re-stages a file. A failure names the command that fixes it and writes nothing.
The hook starts this file with whatever `python3` is on PATH, which on macOS can be 3.9, so it uses the
standard library only and nothing newer than 3.9 at run time.
"""

from __future__ import annotations

import os
import re
import shlex
import shutil
import subprocess
import sys
from collections.abc import Sequence
from dataclasses import dataclass

# The roots `make lint-python` lints. The type check (ty) reads its own include list, so any staged `.py`,
# added, changed or removed, runs it.
RUFF_ROOTS = ("tools/", "tests/python/", "src/ph_composer/python/")
# The roots `make syntax` covers, and with them rubocop's.
RUBY_ROOTS = ("src/", "tests/", "tools/")
ARCH_ROOTS = ("src/ph_composer/", "src/ph_composer.rb")
ARCH_CONFIG = (
    "src/ph_composer/extension.rb",
    "src/ph_composer/core/building_versions.rb",
    "tools/lint_architecture.rb",
    "Makefile",
)
JS_SUFFIXES = (".js", ".cjs", ".mjs")
# `tools/panel_manifest.js` writes the module list and stylesheets into the panel pages, so any change
# under the panel, a module, a stylesheet or a page, can leave them stale.
PANEL_ROOT = "src/ph_composer/html/"
TYPES_ROOT = "types/"
# What the runtime manifest hashes: the panel pages and assets, the translation package, the pinned payload.
RUNTIME_ROOTS = ("src/ph_composer/html/", "src/ph_composer/python/", "src/ph_composer/vendor/")
# `make lint-citations` covers shipped code and tests.
CITATION_ROOTS = ("src/", "tests/")
# `make lint-paths` covers every file outside the tests, whose synthetic home paths are deliberate. The
# Makefile's own pathspec exclusions still apply to the staged paths named here.
PATH_UNLINTED = ("tests/", "tools/hostkit/tests/")
# A change to a linter's configuration can change its verdict on files nobody staged, so it re-runs that
# linter over the whole tree. The Makefile defines every target, so a change to it re-runs them all.
PYTHON_CONFIG = ("pyproject.toml", "uv.lock", "Makefile")
RUBY_CONFIG = (".rubocop.yml", "Gemfile", "Gemfile.lock", "Makefile")
JS_CONFIG = ("eslint.config.js", "eslint.config.mjs", "package.json", "pnpm-lock.yaml", "Makefile")
TS_CONFIG = ("tsconfig.json", "package.json", "pnpm-lock.yaml", "Makefile")
CSS_CONFIG = ("tools/lint_css.js", "Makefile")
SIG_ROOT = "sig/"
RBS_CONFIG = ("Steepfile", "Gemfile", "Gemfile.lock", "Makefile", "tools/rbs_generate.rb")
RUBY_TYPECHECK_PREFIXES = ("src/ph_composer/core/records/", "src/ph_composer/core/operations/")
RUBY_TYPECHECK_FILES = (
    "src/ph_composer/core/errors.rb",
    "src/ph_composer/core/occurrence_path.rb",
    "src/ph_composer/core/units.rb",
    "src/ph_composer/shell/registry.rb",
    "src/ph_composer/shell/outcome.rb",
    "src/ph_composer/export/task_contract.rb",
)

SIGNOFF = re.compile(r"^Signed-off-by: .+ <[^<>@\s]+@[^<>\s]+>\s*$", re.MULTILINE)


@dataclass(frozen=True)
class Check:
    """One Makefile target run on the staged files it applies to."""

    name: str
    make_args: tuple[str, ...]
    fix: str


def _under(path: str, roots: Sequence[str]) -> bool:
    return path.startswith(tuple(roots))


def _make_words(paths: Sequence[str]) -> str:
    """Paths as one Make variable value the recipe's shell splits back into exactly these paths."""
    return " ".join(shlex.quote(p).replace("$", "$$") for p in paths)


def _shell_words(paths: Sequence[str]) -> str:
    return " ".join(shlex.quote(p) for p in paths)


def plan(present: Sequence[str], removed: Sequence[str] = ()) -> list[Check]:
    """The checks a commit needs, in the order they run.

    `present` are the staged paths that exist after the commit (added, copied, modified, or the new name
    of a rename); linters read those. `removed` are deleted paths and the old names of renames; they can
    only break whole-set checks, the type check and the two manifests. Paths are repository-relative. A
    commit that touches no code, such as a planning or docs edit, needs only the home-path check.
    """
    every = [*present, *removed]
    full_python = any(p in PYTHON_CONFIG for p in every)
    full_ruby = any(p in RUBY_CONFIG for p in every)
    full_arch = any(p in ARCH_CONFIG for p in every) or any(
        p.startswith("src/ph_composer/features/") and p.endswith("/install.rb") for p in every
    )
    full_js = any(p in JS_CONFIG for p in every)
    full_ts = any(p in TS_CONFIG for p in every) or any(p.startswith(TYPES_ROOT) for p in every)
    full_css = any(p in CSS_CONFIG for p in every)
    ruby_types = (
        any(p in RBS_CONFIG for p in every)
        or any(p.startswith(SIG_ROOT) for p in every)
        or any(_under(p, RUBY_TYPECHECK_PREFIXES) or p in RUBY_TYPECHECK_FILES for p in every)
    )
    ruff = [p for p in present if p.endswith(".py") and _under(p, RUFF_ROOTS)]
    ruby = [p for p in present if p.endswith(".rb") and _under(p, RUBY_ROOTS)]
    arch = [p for p in ruby if _under(p, ARCH_ROOTS) and not p.startswith("src/ph_composer/vendor/")]
    js = [p for p in present if p.endswith(JS_SUFFIXES)]
    css = [p for p in present if p.endswith(".css") and p.startswith(PANEL_ROOT)]
    cited = [p for p in present if _under(p, CITATION_ROOTS)]
    public = [p for p in present if not _under(p, PATH_UNLINTED)]
    checks: list[Check] = []
    if full_python or ruff:
        scope = ["tools", "tests/python", "src/ph_composer/python"] if full_python else ruff
        checks.append(
            Check(
                "ruff",
                ("lint-python", f"RUFF_ARGS=--force-exclude {_make_words(scope)}"),
                f"uv run ruff format {_shell_words(scope)} && uv run ruff check --fix {_shell_words(scope)}, "
                "then edit what it cannot fix",
            )
        )
    if full_python or any(p.endswith(".py") for p in every):
        checks.append(Check("types", ("python-check",), "fix the type errors above; the check reads its whole set"))
    if ruby or full_ruby:
        if ruby:
            checks.append(Check("ruby syntax", ("syntax", f"RB_FILES={_make_words(ruby)}"), "fix the syntax error"))
        rubocop_args = (
            ("lint-ruby",) if full_ruby else ("lint-ruby", f"RUBOCOP_ARGS=--force-exclusion {_make_words(ruby)}")
        )
        checks.append(
            Check(
                "rubocop",
                rubocop_args,
                f"bundle exec rubocop --autocorrect {_shell_words(ruby) or '.'}, then edit what it cannot fix",
            )
        )
    if ruby_types:
        checks.append(
            Check(
                "ruby types",
                ("typecheck-ruby",),
                "run 'make rbs-generate' if sig/generated/ is stale, or fix the Steep errors above",
            )
        )
    if full_arch or arch:
        arch_args = (
            ("lint-architecture",) if full_arch else ("lint-architecture", f"ARCH_LINT_ARGS={_make_words(arch)}")
        )
        checks.append(
            Check(
                "architecture",
                arch_args,
                "fix the architectural boundary violation reported above",
            )
        )
    if js or full_js:
        eslint_args = ("lint-js",) if full_js else ("lint-js", f"ESLINT_ARGS=--no-warn-ignored {_make_words(js)}")
        checks.append(
            Check(
                "eslint", eslint_args, f"pnpm exec eslint --fix {_shell_words(js) or '.'}, then edit what it cannot fix"
            )
        )
    if full_css or css:
        css_args = ("lint-css",) if full_css else ("lint-css", f"CSS_LINT_ARGS={_make_words(css)}")
        checks.append(Check("css lint", css_args, "fix the CSS guardrail violation reported above"))
    if any(p.startswith(PANEL_ROOT) for p in every) or any(
        p in ("types/panel-modules.d.ts", "tools/panel_manifest.js") for p in every
    ):
        checks.append(
            Check("panel manifest", ("panel-manifest-check",), "make panel-manifest, then stage the rewritten pages")
        )
    if full_ts or any(p.startswith(PANEL_ROOT) and p.endswith(JS_SUFFIXES) for p in every):
        checks.append(
            Check(
                "js types",
                ("typecheck-js",),
                "fix the TypeScript/JSDoc errors above (or run 'make panel-manifest' if types/ are stale)",
            )
        )
    if any(_under(p, RUNTIME_ROOTS) for p in every):
        checks.append(
            Check(
                "runtime manifest",
                ("runtime-check",),
                "make panel-manifest runtime-manifest, then stage src/ph_composer/vendor/manifest.json",
            )
        )
    if cited:
        checks.append(
            Check(
                "citations",
                ("lint-citations", "CITATION_FLAGS=--cached", f"CITATION_PATHS={_make_words(cited)}"),
                "cite context/ instead of a planning document or id (context/CODING_STANDARDS.md)",
            )
        )
    if public or "Makefile" in every:
        # The index, never the working copy, even over the whole tree: a staged home path with an unstaged
        # scrub beside it must still fail.
        path_args = (
            ("lint-paths", "PATH_LINT_FLAGS=--cached")
            if "Makefile" in every
            else ("lint-paths", "PATH_LINT_FLAGS=--cached", f"PATH_LINT_PATHS={_make_words(public)}")
        )
        checks.append(
            Check(
                "home paths",
                path_args,
                "replace the home path with ~ or <repo>",
            )
        )
    return checks


def has_signoff(message: str) -> bool:
    """Whether a commit message carries a DCO `Signed-off-by` trailer, ignoring git's comment lines."""
    text = "\n".join(line for line in message.splitlines() if not line.startswith("#"))
    return bool(SIGNOFF.search(text))


def _git(*args: str) -> list[str]:
    out = subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout
    return [p for p in out.split("\0") if p]


def _environment() -> dict[str, str]:
    env = dict(os.environ)
    # Source-scanning checks read files as UTF-8; a C or POSIX locale makes them error rather than fail cleanly.
    if env.get("LC_ALL") in ("C", "POSIX"):
        env["LC_ALL"] = "en_US.UTF-8"
    env.setdefault("LANG", "en_US.UTF-8")
    return env


def pre_commit() -> int:
    present = _git("diff", "--cached", "--name-only", "-z", "--no-renames", "--diff-filter=ACM")
    removed = _git("diff", "--cached", "--name-only", "-z", "--no-renames", "--diff-filter=D")
    checks = plan(present, removed)
    if not checks:
        return 0
    missing = [tool for tool in ("make", "uv") if shutil.which(tool) is None]
    if missing:
        print(f"pre-commit: {' and '.join(missing)} not on PATH (docs/DEVELOPMENT.md, Prerequisites).")
        print("  Nothing was committed.")
        return 1
    partial = sorted(set(present) & set(_git("diff", "--name-only", "-z")))
    if partial:
        print("pre-commit: these files also have unstaged changes; their working copy was checked:")
        for path in partial:
            print(f"  {path}")
    failed: list[Check] = []
    env = _environment()
    for check in checks:
        result = subprocess.run(
            ["make", "--no-print-directory", *check.make_args],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            env=env,
        )
        output = result.stdout.strip()
        if result.returncode != 0:
            failed.append(check)
            print(f"pre-commit: {check.name} failed")
            if output:
                print(output)
            print(f"  fix: {check.fix}")
        elif "skipped" in output:
            # A missing developer tool skips by name, as `make lint` does; CI still runs it.
            print(f"pre-commit: {output}")
    if failed:
        print(f"pre-commit: {len(failed)} check(s) failed. Nothing was committed.")
        print("  Fix them and commit again. Do not bypass the hook with --no-verify.")
        return 1
    return 0


def _merging() -> bool:
    """Whether this commit concludes a merge, whose generated message the DCO check leaves alone."""
    return subprocess.run(["git", "rev-parse", "-q", "--verify", "MERGE_HEAD"], capture_output=True).returncode == 0


def commit_msg(message_file: str) -> int:
    with open(message_file, encoding="utf-8") as handle:
        message = handle.read()
    if has_signoff(message) or _merging():
        return 0
    print("commit-msg: the message has no 'Signed-off-by: Name <email>' line (docs/DCO.md).")
    print("  Commit with 'git commit -s', or add it with 'git commit --amend -s --no-edit'. Nothing was committed.")
    return 1


def main(argv: Sequence[str]) -> int:
    if len(argv) >= 1 and argv[0] == "pre-commit":
        return pre_commit()
    if len(argv) >= 2 and argv[0] == "commit-msg":
        return commit_msg(argv[1])
    print("usage: staged_checks.py pre-commit | commit-msg <message-file>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
