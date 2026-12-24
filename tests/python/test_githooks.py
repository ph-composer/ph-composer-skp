"""Which checks the pre-commit hook plans for a set of staged paths, and the commit-msg sign-off rule."""

from __future__ import annotations

import ast
import re
import subprocess
import sys
from pathlib import Path
from types import ModuleType

import pytest

import ci_scope
import staged_checks
from staged_checks import Change, has_signoff, needs_pull_request, plan, pre_push

MAKEFILE = Path(__file__).resolve().parents[2] / "Makefile"


def names(paths: list[str], removed: list[str] | None = None) -> list[str]:
    return [check.name for check in plan(paths, removed or [])]


def args(paths: list[str], name: str, removed: list[str] | None = None) -> tuple[str, ...]:
    return next(check.make_args for check in plan(paths, removed or []) if check.name == name)


def test_a_docs_only_commit_runs_only_the_reference_and_home_path_checks() -> None:
    paths = ["README.md", "docs/DEVELOPMENT.md", "context/CONTRACTS.md"]
    assert names(paths) == ["docs", "home paths"]
    assert args(paths, "home paths") == (
        "lint-paths",
        "PATH_LINT_FLAGS=--cached",
        "PATH_LINT_PATHS=README.md docs/DEVELOPMENT.md context/CONTRACTS.md",
    )


def test_test_paths_are_checked_too() -> None:
    assert "home paths" in names(["tests/ruby/diagnostics_test.rb", "tools/hostkit/tests/fault_controls_test.rb"])
    assert "home paths" in names(["starter-library/materials.json", ".agents/skills/x/SKILL.md"])


def test_a_tool_script_is_linted_by_name_and_type_checked_whole() -> None:
    paths = ["tools/hostkit/host_bridge.py", "tools/hostkit/tests/test_host_bridge_client.py"]
    assert names(paths) == ["ruff", "types", "home paths"]
    assert args(paths, "ruff") == ("lint-python", "RUFF_ARGS=--force-exclude " + " ".join(paths))
    assert args(paths, "types") == ("python-check",)


def test_python_outside_the_ruff_roots_is_still_type_checked() -> None:
    assert names(["scratch.py"]) == ["types", "home paths"]


def test_ruby_gets_syntax_rubocop_architecture_on_src_and_citations_for_src() -> None:
    paths = ["src/ph_composer/extension.rb"]
    assert names(paths) == ["ruby syntax", "rubocop", "architecture", "citations", "home paths"]
    assert args(paths, "ruby syntax") == ("syntax", "RB_FILES=src/ph_composer/extension.rb")
    assert args(paths, "rubocop") == ("lint-ruby", "RUBOCOP_ARGS=--force-exclusion src/ph_composer/extension.rb")
    assert args(paths, "architecture") == ("lint-architecture",)


def test_feature_ruby_scopes_architecture_check_and_install_triggers_whole_tree() -> None:
    assert args(["src/ph_composer/core/scope.rb"], "architecture") == (
        "lint-architecture",
        "ARCH_LINT_ARGS=src/ph_composer/core/scope.rb",
    )
    assert args(["src/ph_composer.rb"], "architecture") == (
        "lint-architecture",
        "ARCH_LINT_ARGS=src/ph_composer.rb",
    )
    assert args(["src/ph_composer/features/zones/install.rb"], "architecture") == ("lint-architecture",)
    assert args(["tools/lint_architecture.rb"], "architecture") == ("lint-architecture",)


def test_a_panel_module_needs_eslint_and_both_manifests() -> None:
    assert names(["src/ph_composer/html/table.js"]) == [
        "eslint",
        "panel manifest",
        "js types",
        "runtime manifest",
        "citations",
        "home paths",
    ]


def test_a_panel_stylesheet_or_page_needs_both_manifests() -> None:
    assert names(["src/ph_composer/html/table.css"]) == [
        "css lint",
        "panel manifest",
        "runtime manifest",
        "citations",
        "home paths",
    ]
    assert args(["src/ph_composer/html/table.css"], "css lint") == (
        "lint-css",
        "CSS_LINT_ARGS=src/ph_composer/html/table.css",
    )
    assert args(["tools/lint_css.js"], "css lint") == ("lint-css",)


def test_a_removed_file_runs_only_the_whole_set_checks() -> None:
    assert names([], removed=["src/ph_composer/html/table.js"]) == ["panel manifest", "js types", "runtime manifest"]
    assert names([], removed=["tools/rbz/build.py"]) == ["types"]


def test_ruby_type_checks_trigger_on_pilot_and_rbs_files_only() -> None:
    assert names(["src/ph_composer/features/zones/install.rb"]) == [
        "ruby syntax",
        "rubocop",
        "architecture",
        "citations",
        "home paths",
    ]
    assert names(["src/ph_composer/core/records/descriptor.rb"]) == [
        "ruby syntax",
        "rubocop",
        "ruby types",
        "architecture",
        "citations",
        "home paths",
    ]
    assert names(["Steepfile"]) == ["ruby types", "home paths"]
    assert names(["sig/sketchup.rbs"]) == ["ruby types", "home paths"]
    assert args(["tools/rbs_generate.rb"], "ruby types") == ("typecheck-ruby",)
    assert names([], removed=["sig/generated/ph_composer/core/errors.rbs"]) == ["ruby types"]


def test_typescript_config_and_type_definitions_trigger_js_types() -> None:
    assert names(["tsconfig.json"]) == ["js types", "home paths"]
    assert names(["types/panel-contracts.d.ts"]) == ["js types", "home paths"]
    assert names(["types/panel-modules.d.ts"]) == ["panel manifest", "js types", "home paths"]
    assert args(["tsconfig.json"], "js types") == ("typecheck-js",)


def test_a_linter_config_change_lints_the_whole_tree() -> None:
    assert args([".rubocop.yml"], "rubocop") == ("lint-ruby",)
    assert args(["package.json"], "eslint") == ("lint-js",)
    assert names(["pyproject.toml"]) == ["ruff", "types", "home paths"]
    assert args(["Makefile"], "home paths") == ("lint-paths", "PATH_LINT_FLAGS=--cached")
    assert args(["pyproject.toml"], "ruff") == (
        "lint-python",
        "RUFF_ARGS=--force-exclude tools tests/python src/ph_composer/python",
    )


def test_paths_reach_make_quoted_for_the_recipe_shell() -> None:
    value = args(["tools/a b.py", "tools/$c.py"], "ruff")[1]
    assert value == "RUFF_ARGS=--force-exclude 'tools/a b.py' 'tools/$$c.py'"


def test_a_translation_module_needs_the_runtime_manifest() -> None:
    assert "runtime manifest" in names(["src/ph_composer/python/ph_composer_translation/sections.py"])


def test_citations_read_the_index_for_shipped_code_and_tests_only() -> None:
    paths = ["src/ph_composer/extension.rb", "tests/all_tests.rb", "tools/rbz/build.py"]
    assert args(paths, "citations") == (
        "lint-citations",
        "CITATION_FLAGS=--cached",
        "CITATION_PATHS=src/ph_composer/extension.rb tests/all_tests.rb",
    )


def test_every_planned_target_and_variable_exists_in_the_makefile() -> None:
    makefile = MAKEFILE.read_text(encoding="utf-8")
    staged = [
        "tools/a.py",
        "src/ph_composer/html/a.js",
        "src/ph_composer/b.rb",
        "src/ph_composer/core/errors.rb",
        "docs/a.md",
    ]
    for check in plan(staged):
        target, *assignments = check.make_args
        assert re.search(rf"^{re.escape(target)}:", makefile, re.MULTILINE), target
        for assignment in assignments:
            variable = assignment.split("=", 1)[0]
            assert re.search(rf"^{variable} =", makefile, re.MULTILINE), variable


def citation_lint(tmp_path: Path, text: str) -> tuple[int, str]:
    """`make lint-citations` over one file holding `text`, in a scratch repository: its exit status and last line."""
    subprocess.run(["git", "init", "-q"], cwd=tmp_path, check=True)
    (tmp_path / "planted.rb").write_text(text + "\n", encoding="utf-8")
    run = ["make", "-s", "-f", str(MAKEFILE), "lint-citations", "CITATION_PATHS=planted.rb"]
    completed = subprocess.run(run, cwd=tmp_path, capture_output=True, text=True, check=False)
    return completed.returncode, completed.stdout.strip().splitlines()[-1]


# Built by joining, so this file carries none of them: the lint reads tests too.
def test_the_citation_lint_catches_stage_register_and_svg_bypass_ids(tmp_path: Path) -> None:
    caught = [
        "# Follows " + "P4" + "-08b, as agreed.",
        '<path d="M1 1 L1 17"/> # cite ' + "M" + "16",
        'd = "planning' + '/notes.md"',
        '<path aria-label="See ' + "M" + '05" d="' + "M" + '12 4v16"/>',
        'd = "' + "M" + '01"',
        'data-d="' + "M" + '01 2026-11-23"',
        'd="' + "M" + '05"',
        'd="' + "M" + "12.5 " + "Q" + '12"',
    ]
    subprocess.run(["git", "init", "-q"], cwd=tmp_path, check=True)
    (tmp_path / "planted.rb").write_text("\n".join(caught) + "\n", encoding="utf-8")
    run = ["make", "-s", "-f", str(MAKEFILE), "lint-citations", "CITATION_PATHS=planted.rb"]
    completed = subprocess.run(run, cwd=tmp_path, capture_output=True, text=True, check=False)
    lines = completed.stdout.strip().splitlines()
    assert completed.returncode != 0 and lines[-1].startswith("lint-citations: cite context/"), completed.stdout
    assert "builds it from parts" in lines[-1]  # the way out for a test that holds such a path as data
    flagged = {int(line.split(":")[1]) for line in lines if line.startswith("planted.rb:")}
    assert flagged == set(range(1, len(caught) + 1)), (flagged, lines)


def test_the_citation_lint_passes_svg_path_data_and_review_findings(tmp_path: Path) -> None:
    allowed = "\n".join(
        [
            '<path d="M12 4v16M4 12h16"/>',
            '<path d="M18.992 12H2.041"/>',
            "url(\"<svg><path d='M11 7 6 2'/></svg>\")",
            '<path d = "M12 4v16"/>',
            '<path d="M8.12 8.12 12 12"/><path d="M20 4 8.12 15.88"/>',
            '<path d=" M12 4v16"/>',
            '<path d="M12 4e0v16"/>',
            '<path d="M+12 4v16"/>',
            "%3Cpath d='M12 9v4'/%3E",
            "# REVIEW F05 keeps this.",
            "Phase 4 module",
            "ph_composer.mechanical",
        ]
    )
    assert citation_lint(tmp_path, allowed) == (0, "lint-citations: ok")


@pytest.mark.parametrize(
    ("message", "signed"),
    [
        ("Add a thing\n\nSigned-off-by: PH Tools <ed.p.may@gmail.com>\n", True),
        ("Add a thing\n", False),
        ("Add a thing\n# Signed-off-by: PH Tools <ed.p.may@gmail.com>\n", False),
        ("Add a thing\n\nSigned-off-by: no address\n", False),
        ("Add a thing\r\n\r\nSigned-off-by: PH Tools <ed.p.may@gmail.com>\r\n", True),
    ],
)
def test_the_sign_off_trailer(message: str, signed: bool) -> None:
    assert has_signoff(message) is signed


def test_commit_msg_refuses_an_unsigned_message(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # The checkout running the suite may itself be concluding a merge, which the hook lets through unsigned.
    monkeypatch.setattr(staged_checks, "_merging", lambda: False)
    message = tmp_path / "COMMIT_EDITMSG"
    message.write_text("Add a thing\n", encoding="utf-8")
    assert staged_checks.main(["commit-msg", str(message)]) == 1
    assert "git commit -s" in capsys.readouterr().out
    message.write_text("Add a thing\n\nSigned-off-by: PH Tools <ed.p.may@gmail.com>\n", encoding="utf-8")
    assert staged_checks.main(["commit-msg", str(message)]) == 0


def test_commit_msg_lets_a_merge_conclude_unsigned(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    message = tmp_path / "MERGE_MSG"
    message.write_text("Merge branch 'topic'\n", encoding="utf-8")
    monkeypatch.setattr(staged_checks, "_merging", lambda: True)
    assert staged_checks.main(["commit-msg", str(message)]) == 0


def test_pre_commit_runs_nothing_for_a_commit_no_check_covers(monkeypatch: pytest.MonkeyPatch) -> None:
    staged = {"--diff-filter=ACM": [], "--diff-filter=D": ["tools/hostkit/tests/notes.txt"]}
    monkeypatch.setattr(staged_checks, "_git", lambda *a: staged.get(a[-1], []))

    def refuse(*_args: object, **_kwargs: object) -> None:
        raise AssertionError("no check may run")

    monkeypatch.setattr(staged_checks.subprocess, "run", refuse)
    assert staged_checks.pre_commit() == 0


def test_pre_commit_reports_each_failure_and_its_fix(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    staged = {"--diff-filter=ACM": ["tools/a.py"], "--diff-filter=D": []}
    monkeypatch.setattr(staged_checks, "_git", lambda *a: staged.get(a[-1], []))
    monkeypatch.setattr(staged_checks.shutil, "which", lambda tool: f"/usr/bin/{tool}")
    calls: list[list[str]] = []

    def run(command: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
        calls.append(command)
        failing = command[2] == "lint-python"
        return subprocess.CompletedProcess(command, 1 if failing else 0, stdout="E501 Line too long" if failing else "")

    monkeypatch.setattr(staged_checks.subprocess, "run", run)
    assert staged_checks.pre_commit() == 1
    out = capsys.readouterr().out
    assert [c[2] for c in calls] == ["lint-python", "python-check", "lint-paths"]
    assert "ruff failed" in out and "E501 Line too long" in out and "uv run ruff format tools/a.py" in out
    assert "Nothing was committed." in out


@pytest.mark.parametrize("module", [staged_checks, ci_scope])
def test_the_hook_script_parses_as_python_3_9(module: ModuleType) -> None:
    # The hooks start staged_checks.py on the system python3, which on macOS is 3.9 (its module docstring),
    # and a push to main imports ci_scope.py for its path patterns.
    source = Path(str(module.__file__)).read_text(encoding="utf-8")
    ast.parse(source, feature_version=(3, 9))


MAIN = "aaaa000 " + "a" * 40 + " refs/heads/main " + "b" * 40
CANONICAL = "https://github.com/ph-composer/ph-composer-skp.git"
# Built from parts: the citation lint reads this file and refuses the folder's name followed by a slash.
STATUS = Path("planning", "STATUS.md").as_posix()


def raw(*changes: Change) -> list[str]:
    """`git diff --raw -z` fields for the given changes, as `_git` returns them."""
    fields: list[str] = []
    for change in changes:
        fields += [f":{change.old_mode} {change.new_mode} {'0' * 7} {'1' * 7} {change.status}", change.path]
    return fields


def test_main_takes_planning_agent_instructions_and_prose_directly() -> None:
    direct = [
        Change(STATUS),
        Change(Path("planning", "archive", "some-packet", "evidence", "shot.png").as_posix(), "A", "000000"),
        Change(Path("planning", "native-acceptance", "results.jsonl").as_posix()),
        Change(Path("planning", "bugs", "old-packet", "PLAN.md").as_posix(), "D", "100644", "000000"),
        Change(Path("planning", "features", "probe.sh").as_posix(), "A", "000000", "100755"),
        Change(".agents/stage-brief.md"),
        Change(".agents/skills/verify/SKILL.md", "A", "000000"),
        Change(".agents/skills/verify/agents/openai.yaml", "A", "000000"),
        Change(".agents/skills/ph-composer-ui-polish/references/patterns.md"),
        Change(".claude/skills/verify", "A", "000000", "120000"),
        Change("docs/PRODUCT.md"),
        Change("context/.index.md"),
        Change("AGENTS.md"),
        Change("REVIEW.md"),
        Change("README.md"),
    ]
    assert needs_pull_request(direct) == []


def test_code_configuration_and_full_route_documents_need_a_pull_request() -> None:
    held = [
        "src/ph_composer/shell/api.rb",
        "tools/ci_scope.py",
        "tests/ruby/zones_test.rb",
        "Makefile",
        ".github/workflows/ci.yml",
        ".githooks/pre-push",
        "docs/shot.png",
        "tools/hostkit/ACCEPTANCE_RUN.md",
        ".agents/skills/example/scripts/helper.py",
        *sorted(ci_scope.FULL_CI_DOCS),
    ]
    assert needs_pull_request([*(Change(path) for path in held), Change(STATUS)]) == held


@pytest.mark.parametrize(
    "change",
    [
        Change("docs/PRODUCT.md", "D", "100644", "000000"),
        Change("docs/GUIDE.md", "A", "000000", "100755"),
        Change("docs/GUIDE.md", "M", "100644", "100755"),
        Change("docs/GUIDE.md", "A", "000000", "120000"),
        Change("docs/GUIDE.md", "T", "100644", "120000"),
        Change(".agents/stage-brief.md", "D", "100644", "000000"),
        Change(".agents/skills/verify/notes.md", "A", "000000", "100755"),
        Change(".claude/skills/verify", "A", "000000", "100644"),
    ],
)
def test_outside_planning_a_deleted_executable_or_linked_file_needs_a_pull_request(change: Change) -> None:
    # CI sends each of these to the full suite (tools/ci_scope.py), and a rename arrives as a delete and an add.
    assert needs_pull_request([change]) == [change.path]


def test_the_hook_and_the_ci_docs_route_agree_outside_planning() -> None:
    samples = [
        Change("docs/PRODUCT.md"),
        Change("docs/HELP.md"),
        Change("context/CONTRACTS.md"),
        Change("docs/PRODUCT.md", "D", "100644", "000000"),
        Change(".agents/skills/verify/SKILL.md", "A", "000000"),
        Change(".claude/skills/verify", "A", "000000", "120000"),
        Change("src/ph_composer.rb"),
        Change("Makefile"),
    ]
    for change in samples:
        on_docs_route = ci_scope.docs_entry(change.path, change.status, change.old_mode, change.new_mode)
        assert (needs_pull_request([change]) == []) is on_docs_route, change


def test_pre_push_refuses_code_on_main_and_names_the_paths(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    pushed = [Change(f"tools/script_{n}.py") for n in range(12)]
    monkeypatch.setattr(staged_checks, "_git", lambda *_a: raw(Change(STATUS), *pushed))
    assert pre_push(CANONICAL, [MAIN]) == 1
    out = capsys.readouterr().out
    assert "tools/script_0.py" in out and "and 2 more" in out and STATUS not in out
    assert "pull request" in out and "Nothing was pushed." in out


def test_pre_push_lets_a_planning_push_through(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(staged_checks, "_git", lambda *_a: raw(Change(STATUS), Change("AGENTS.md")))
    assert pre_push(CANONICAL, [MAIN]) == 0


@pytest.mark.parametrize(
    ("url", "update"),
    [
        (CANONICAL, "aaaa000 " + "a" * 40 + " refs/heads/fix/thing " + "b" * 40),
        (CANONICAL, "refs/tags/v1.2.3 " + "a" * 40 + " refs/tags/v1.2.3 " + "0" * 40),
        (CANONICAL, "(delete) " + "0" * 40 + " refs/heads/main " + "b" * 40),
        ("https://github.com/someone/ph-composer-skp.git", MAIN),
        ("git@github.com:someone/ph-composer-skp-fork.git", MAIN),
        ("https://mirror.example/github.com/ph-composer/ph-composer-skp.git", MAIN),
    ],
)
def test_pre_push_leaves_branches_tags_deletions_forks_and_mirrors_alone(
    url: str, update: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    def refuse(*_args: str) -> list[str]:
        raise AssertionError("nothing may be read")

    monkeypatch.setattr(staged_checks, "_git", refuse)
    assert pre_push(url, [update]) == 0


@pytest.mark.parametrize(
    "url",
    [
        "https://github.com/ph-composer/ph-composer-skp",
        "https://github.com/ph-composer/ph-composer-skp.git",
        "https://github.com:443/ph-composer/ph-composer-skp.git",
        "git@github.com:ph-composer/ph-composer-skp.git",
        "ssh://git@github.com/ph-composer/ph-composer-skp.git",
        "ssh://git@ssh.github.com:443/ph-composer/ph-composer-skp.git",
        "https://github.com/PH-Composer/PH-Composer-SKP/",
    ],
)
def test_pre_push_knows_the_canonical_remote_in_each_spelling(url: str, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(staged_checks, "_git", lambda *_a: raw(Change("Makefile")))
    assert pre_push(url, [MAIN]) == 1


def test_pre_push_reads_a_local_ref_that_holds_spaces(monkeypatch: pytest.MonkeyPatch) -> None:
    # `git push origin "HEAD@{1 day ago}:main"` hands the hook the expression as typed.
    monkeypatch.setattr(staged_checks, "_git", lambda *_a: raw(Change("Makefile")))
    assert pre_push(CANONICAL, ["HEAD@{1 day ago} " + "a" * 40 + " refs/heads/main " + "b" * 40]) == 1


def test_pre_push_fails_closed_when_the_remote_commit_is_missing(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    def missing(*args: str) -> list[str]:
        raise subprocess.CalledProcessError(128, ["git", *args])

    monkeypatch.setattr(staged_checks, "_git", missing)
    assert pre_push(CANONICAL, [MAIN]) == 1
    assert "git fetch origin" in capsys.readouterr().out


def test_the_pre_push_entry_point_reads_git_s_arguments_and_every_stdin_line(tmp_path: Path) -> None:
    # A real repository and the real script, started the way .githooks/pre-push starts it: the remote name
    # and URL as arguments, one line per pushed ref on stdin, with the guarded ref after an unguarded one.
    def git(*args: str) -> str:
        identity = ["-c", "user.name=T", "-c", "user.email=t@example.test"]
        return subprocess.run(
            ["git", *identity, *args], cwd=tmp_path, capture_output=True, text=True, check=True
        ).stdout

    git("init", "-q", "-b", "main")
    (tmp_path / "docs").mkdir()
    (tmp_path / "docs" / "GUIDE.md").write_text("one\n", encoding="utf-8")
    git("add", ".")
    git("commit", "-q", "-m", "base")
    base = git("rev-parse", "HEAD").strip()
    (tmp_path / "docs" / "GUIDE.md").write_text("two\n", encoding="utf-8")
    git("commit", "-q", "-am", "prose")
    prose = git("rev-parse", "HEAD").strip()
    (tmp_path / "tool.py").write_text("print(1)\n", encoding="utf-8")
    git("add", ".")
    git("commit", "-q", "-m", "code")
    code = git("rev-parse", "HEAD").strip()

    def push(local: str, remote: str) -> subprocess.CompletedProcess[str]:
        lines = f"refs/heads/topic {code} refs/heads/topic {'0' * 40}\nHEAD {local} refs/heads/main {remote}\n"
        command = [sys.executable, staged_checks.__file__, "pre-push", "origin", CANONICAL]
        return subprocess.run(command, cwd=tmp_path, input=lines, capture_output=True, text=True, check=False)

    assert push(prose, base).returncode == 0
    refused = push(code, base)
    assert refused.returncode == 1 and "    tool.py" in refused.stdout and "docs/GUIDE.md" not in refused.stdout
    # A main the remote does not have yet is compared with an empty tree, so its code is still seen.
    assert push(code, "0" * 40).returncode == 1
    assert push(prose, "0" * 40).returncode == 0


def test_the_pre_push_hook_is_executable_and_runs_the_check() -> None:
    hook = MAKEFILE.parent / ".githooks" / "pre-push"
    assert hook.stat().st_mode & 0o111
    assert "staged_checks.py pre-push" in hook.read_text(encoding="utf-8")


def test_make_syntax_checks_valid_broken_and_missing_ruby_files(tmp_path: Path) -> None:
    repo = MAKEFILE.parent
    good = tmp_path / "good file.rb"
    good.write_text("# frozen_string_literal: true\nx = 1 + 2\n", encoding="utf-8")
    ok = subprocess.run(
        ["make", "--no-print-directory", "syntax", f"RB_FILES={staged_checks._make_words([str(good)])}"],
        cwd=repo,
        capture_output=True,
        text=True,
    )
    assert ok.returncode == 0, ok.stderr
    assert "Ruby syntax: 1 files OK" in ok.stdout

    bad = tmp_path / "bad.rb"
    bad.write_text("def broken(\n", encoding="utf-8")
    bad_enc = tmp_path / "bad_enc.rb"
    bad_enc.write_text("# encoding: nonexistent\nx = 1\n", encoding="utf-8")
    missing = tmp_path / "missing.rb"
    subdir = tmp_path / "adir"
    subdir.mkdir()
    failed = subprocess.run(
        [
            "make",
            "--no-print-directory",
            "syntax",
            f"RB_FILES={staged_checks._make_words([str(good), str(bad), str(bad_enc), str(missing), str(subdir)])}",
        ],
        cwd=repo,
        capture_output=True,
        text=True,
    )
    assert failed.returncode != 0
    for path in (bad, bad_enc, missing, subdir):
        assert str(path) in failed.stderr


def test_grep_errors_do_not_pass_citation_lint(tmp_path: Path) -> None:
    run = ["make", "-s", "-f", str(MAKEFILE), "lint-citations", "CITATION_FLAGS=--no-such-grep-option"]
    assert subprocess.run(run, cwd=tmp_path, capture_output=True, check=False).returncode != 0


@pytest.mark.parametrize("target", ["lint-ruby", "lint-js", "typecheck-js"])
def test_ci_requires_development_tools(tmp_path: Path, target: str) -> None:
    run = ["make", "-s", "-f", str(MAKEFILE), target, "BUNDLE=/missing", "ESLINT=/missing", "TSC=/missing"]
    result = subprocess.run([*run, "CI=1"], cwd=tmp_path, capture_output=True, check=False)
    assert result.returncode != 0 and b"not found" in result.stdout
    assert subprocess.run([*run, "CI="], cwd=tmp_path, capture_output=True, check=False).returncode == 0


def test_preview_requires_playwright_in_ci(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("NODE_OPTIONS", "--no-global-search-paths")
    run = ["make", "-s", "-f", str(MAKEFILE), "ui-checks", "UI_DEPS=empty", "UI_CHECKS=example.cjs"]
    result = subprocess.run([*run, "CI=1"], cwd=tmp_path, capture_output=True, check=False)
    assert result.returncode != 0 and b"missing Playwright" in result.stdout
    local = subprocess.run([*run, "CI="], cwd=tmp_path, capture_output=True, check=False)
    assert local.returncode == 0 and b"skipped" in local.stdout


FOCUSED = {"test-ruby": "tests/ruby/feature_map_test.rb", "test-js": "tests/js/feature_map_test.js"}


def focused(target: str, files: str) -> subprocess.CompletedProcess[str]:
    """One focused target from the repository root. `RUBY=false` and a missing file keep a test from running."""
    run = ["make", "-s", target, f"T={files}", "RUBY=false"]
    return subprocess.run(run, cwd=MAKEFILE.parent, capture_output=True, text=True, check=False)


@pytest.mark.parametrize("target", sorted(FOCUSED))
def test_a_focused_test_target_needs_its_files_named_and_names_a_real_example(target: str) -> None:
    result = focused(target, "")
    assert result.returncode != 0 and f'make {target} T="{FOCUSED[target]}"' in result.stdout
    assert (MAKEFILE.parent / FOCUSED[target]).is_file()


@pytest.mark.parametrize("target", sorted(FOCUSED))
@pytest.mark.parametrize("separator", [" ", "\n"])
def test_a_focused_test_target_refuses_a_missing_file_beside_a_real_one(target: str, separator: str) -> None:
    # Node passes a run that skipped a misspelt file, so every name is checked first. A newline between
    # the names, as from `git diff --name-only`, must reach the same check and not become recipe text.
    missing = Path("tests", "no_such" + Path(FOCUSED[target]).suffix).as_posix()
    result = focused(target, FOCUSED[target] + separator + missing)
    assert result.returncode != 0 and f"{target}: no such test file: {missing}" in result.stdout


def test_a_focused_test_target_does_not_read_its_list_as_shell(tmp_path: Path) -> None:
    marker = tmp_path / "ran"
    result = focused("test-ruby", f"tests/x.rb; touch {marker}")
    assert result.returncode != 0 and not marker.exists()


def test_the_focused_javascript_target_runs_through_the_guard() -> None:
    # A bare `node --test` on a failed stub-DOM assertion can print without bound; the guard ends it.
    recipe = MAKEFILE.read_text(encoding="utf-8").split("\ntest-js:\n", 1)[1].split("\n\n", 1)[0]
    assert "node tools/js_test_guard.js node " in recipe and '"$$@"' in recipe
