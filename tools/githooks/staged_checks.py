"""The checks the repository's git hooks run (docs/DEVELOPMENT.md, "Git hooks").

`pre-commit` runs the parts of `make lint`, `make python-check` and the two manifest checks that the
staged files can affect, through the same Makefile targets CI runs. The linters read only the staged
files, because the checkout is shared and another contributor's unfinished file should not fail this
commit. Four things still read more: the type check reads its whole configured set, since a subset
changes its verdict; the manifest checks read the tree they hash; and a change to a linter's own
configuration lints the whole tree. A Markdown change reads every document, since a renamed heading breaks
the files that cite it. `commit-msg` refuses a message without a DCO sign-off (docs/DCO.md).
`pre-push` guards `main` on the canonical remote: planning, agent instructions and prose may be pushed
there directly, and every other change is refused, because a direct push skips the CI gate a pull request
waits for.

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
from types import ModuleType
from urllib.parse import urlsplit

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
# The canonical remote. A push to a fork, or to a mirror on another host, is its owner's business.
CANONICAL_HOSTS = ("github.com", "ssh.github.com")
CANONICAL_REPOSITORY = "ph-composer/ph-composer-skp"
GUARDED_REF = "refs/heads/main"
# The one tree that may reach `main` whole: packets are archived by moving and deleting them, and their
# evidence is images, mockups and logs. Everything else follows CI's own docs route (tools/ci_scope.py),
# plus the agent notes beside the skills, which CI sends to the full suite only because nothing reads them.
PLANNING_ROOT = "planning/"
AGENT_NOTE = re.compile(r"\.agents/.+\.md")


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
    public = list(present)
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
    if "Makefile" in every or any(p.endswith(".md") for p in every):
        checks.append(
            Check(
                "docs", ("lint-docs",), "point each reference at a heading, target or file that exists, as named above"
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


def _ci_scope() -> ModuleType:
    """CI's path rules. Imported for a push to `main` only, so no other hook depends on that file."""
    tools = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if tools not in sys.path:
        sys.path.insert(0, tools)
    import ci_scope

    return ci_scope


@dataclass(frozen=True)
class Change:
    """One path in a push, as `git diff --raw` reports it."""

    path: str
    status: str = "M"
    old_mode: str = "100644"
    new_mode: str = "100644"


def needs_pull_request(changes: Sequence[Change]) -> list[str]:
    """The paths that may not reach `main` in a direct push.

    Anything under planning may. Elsewhere a change passes when CI would keep it on its docs route (an added
    or edited plain prose or skill file, or a skill mirror symlink), or when it adds or edits a plain
    Markdown note under `.agents/`. A deletion, a rename, an executable file, a symlink in prose's place, a
    script and the documents CI sends to the full suite all go through a pull request with the code.
    """
    scope = _ci_scope()

    def direct(change: Change) -> bool:
        if change.path.startswith(PLANNING_ROOT):
            return True
        if scope.docs_entry(change.path, change.status, change.old_mode, change.new_mode):
            return True
        plain = change.new_mode == "100644" and (change.status != "M" or change.old_mode == "100644")
        return bool(AGENT_NOTE.fullmatch(change.path)) and change.status in ("A", "M") and plain

    return [change.path for change in changes if not direct(change)]


def _canonical(url: str) -> bool:
    """Whether a remote URL names the canonical repository, in scheme form (with or without a port) or
    scp form (`git@host:owner/name`)."""
    if "://" in url:
        parts = urlsplit(url)
        host, repository = parts.hostname or "", parts.path
    else:
        head, _, repository = url.partition(":")
        host = head.rsplit("@", 1)[-1]
    repository = repository.strip("/")
    if repository.endswith(".git"):
        repository = repository[: -len(".git")]
    return host.lower() in CANONICAL_HOSTS and repository.lower() == CANONICAL_REPOSITORY


def _pushed_changes(remote_sha: str, local_sha: str) -> list[Change]:
    """What a push changes on the remote ref. A ref the remote does not have yet is compared with an empty tree."""
    if set(remote_sha) == {"0"}:
        remote_sha = _git("hash-object", "-t", "tree", os.devnull)[0].strip()
    fields = _git("diff", "--raw", "--no-renames", "-z", remote_sha, local_sha, "--")
    changes = []
    for index in range(0, len(fields) - 1, 2):
        old_mode, new_mode, _old, _new, status = fields[index].lstrip(":").split()
        changes.append(Change(fields[index + 1], status, old_mode, new_mode))
    return changes


def pre_push(url: str, updates: Sequence[str]) -> int:
    """Refuse a push to the canonical `main` that carries anything but planning, agent instructions and prose.

    `updates` holds git's lines, `<local ref> <local sha> <remote ref> <remote sha>`. The local ref is what
    the user typed and may hold spaces, so the three fixed fields are read from the right. Branches, tags
    and forks pass unread. A deletion is left to the branch rule on the remote.
    """
    if not _canonical(url):
        return 0
    for update in updates:
        fields = update.rsplit(" ", 3)
        if len(fields) != 4 or fields[2] != GUARDED_REF:
            continue
        local_sha, remote_sha = fields[1], fields[3]
        if set(local_sha) == {"0"}:
            continue
        try:
            changes = _pushed_changes(remote_sha, local_sha)
        except subprocess.CalledProcessError:
            print("pre-push: cannot compare with the remote main. Run 'git fetch origin' and push again.")
            print("  Nothing was pushed.")
            return 1
        held = needs_pull_request(changes)
        if held:
            print("pre-push: main takes planning, agent instructions and prose directly. These paths need a")
            print("  pull request, where the CI gate runs before the merge:")
            for held_path in held[:10]:
                print(f"    {held_path}")
            if len(held) > 10:
                print(f"    and {len(held) - 10} more")
            print("  Outside planning, a deleted, renamed, executable or linked file counts as well.")
            print("  Push a branch and open a pull request (docs/DEVELOPMENT.md, Git hooks). Nothing was pushed.")
            print("  Do not bypass the hook with --no-verify.")
            return 1
    return 0


def main(argv: Sequence[str]) -> int:
    if len(argv) >= 1 and argv[0] == "pre-commit":
        return pre_commit()
    if len(argv) >= 2 and argv[0] == "commit-msg":
        return commit_msg(argv[1])
    if len(argv) >= 3 and argv[0] == "pre-push":
        return pre_push(argv[2], sys.stdin.read().splitlines())
    print("usage: staged_checks.py pre-commit | commit-msg <message-file> | pre-push <remote> <url>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
