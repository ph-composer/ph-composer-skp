"""Each docs rule refuses a planted fault and passes its nearest valid neighbour."""

from __future__ import annotations

import subprocess
from pathlib import Path

import pytest

import lint_docs

CITED = "context/CONTRACTS.md"
ISSUE = "ISSUE: [#7](https://github.com/ph-composer/ph-composer-skp/issues/7)\n"


@pytest.fixture
def repo(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    monkeypatch.chdir(tmp_path)
    subprocess.run(["git", "init", "-q"], check=True)
    write("Makefile", "NAME := x\nlint lint-docs: help\n\t@true\nhelp:\n\t@true\n")
    write(CITED, "# Core\n\n## Retries\n\n## Focused reads and more\n\n**Library kinds.** Words.\n\n| `Edge` | A |\n")
    return tmp_path


def write(name: str, text: str) -> None:
    path = Path(name)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def problems(capsys: pytest.CaptureFixture[str]) -> list[str]:
    subprocess.run(["git", "add", "-A"], check=True)
    code = lint_docs.main()
    errors = capsys.readouterr().err.splitlines()
    assert code == int(bool(errors))
    return errors


def test_the_repository_has_no_problem() -> None:
    assert lint_docs.main() == 0


@pytest.mark.parametrize("section", ["Retries", "Focused reads", "Library kinds", "Edge", "Focused\n# reads"])
def test_a_citation_of_a_real_section_passes(repo: Path, capsys: pytest.CaptureFixture[str], section: str) -> None:
    write("src/a.rb", f'# Reads once ({CITED}, "{section}").\n')
    assert problems(capsys) == []


def test_a_citation_of_a_missing_section_names_the_line(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write("src/a.rb", f'x = 1\n# Reads once ({CITED},\n# "Model context").\n')
    assert problems(capsys) == [f'src/a.rb:2: {CITED} has no section "Model context"; cite one of its headings']


@pytest.mark.parametrize(
    ("name", "text"),
    [("a.py", '"""One ({}, "Model\ncontext")."""\n'), ("a.js", '/* One ({},\n   "Model context"). */\n')],
)
def test_a_citation_that_wraps_is_read_whole(
    repo: Path, capsys: pytest.CaptureFixture[str], name: str, text: str
) -> None:
    write("src/" + name, text.format(CITED))
    assert ["Model context" in error for error in problems(capsys)] == [True]
    write("src/" + name, text.format(CITED).replace("Model", "Focused").replace("context", "reads"))
    assert problems(capsys) == []


def test_an_ambiguous_opening_is_not_a_section() -> None:
    sections = {"Focused reads", "Focused writes"}
    assert not lint_docs.names_section("Focused", sections)
    assert lint_docs.names_section("Focused reads", sections)


def test_instructions_name_real_targets_and_files(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write("docs/GUIDE.md", f"Run `make lint help`, `make lint-docs` and `make lint-*`. Read `{CITED}`.\n")
    assert problems(capsys) == []
    write("docs/GUIDE.md", "Run `make lint gone`.\nRead `tools/gone.py`.\n")
    assert problems(capsys) == [
        "docs/GUIDE.md:1: the Makefile has no target `gone`",
        "docs/GUIDE.md:2: `tools/gone.py` is not a tracked file or folder",
    ]
    write("docs/GUIDE.md", "See `.githooks/gone`.\n\n```sh\nmake help\nmake gone X=1\n```\n")
    assert [error.split(":")[1] for error in problems(capsys)] == ["1", "5"]


def test_instructions_name_real_kit_functions_and_tokens(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write("src/ph_composer/html/base.css", ":root { --line: #000; }\n")
    write("src/ph_composer/html/workspace.js", "return { tooltip: tooltip };\n")
    write("src/ph_composer/html/table.js", "var hint = 1; node.style.color = 'var(--rule)';\n")
    write("context/TECH_STACK.md", "Use `ui.tooltip(node, text)` and `--line`.\n")
    assert problems(capsys) == []
    write("context/TECH_STACK.md", "Use `ui.hint(node)` and `--rule`.\n")
    assert problems(capsys) == [
        "context/TECH_STACK.md:1: the panel has no `hint`",
        "context/TECH_STACK.md:1: the panel has no `--rule`",
    ]


def test_public_docs_hold_no_dash(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write("docs/GUIDE.md", "One \N{EM DASH} two.\n")
    write("context/NOTES.md", "One \N{EM DASH} two.\n")
    assert [error.split(":")[0] for error in problems(capsys)] == ["docs/GUIDE.md"]


def test_a_skill_needs_its_link(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write(".agents/skills/example/SKILL.md", "# Example\n")
    assert "ln -s ../../.agents/skills/example .claude/skills/example" in problems(capsys)[0]
    Path(".claude/skills").mkdir(parents=True)
    Path(".claude/skills/example").symlink_to("../../.agents/skills/example")
    # Made but not staged: the commit would leave it behind.
    assert len(lint_docs.skill_errors(lint_docs.tracked())) == 1
    assert problems(capsys) == []


def test_every_packet_has_its_index_row(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    folder = Path("planning")
    write((folder / "STATUS.md").as_posix(), "| [grade](features/unscheduled/grade/) |\n")
    write((folder / "archive/README.md").as_posix(), "| [old](old.md) |\n")
    write((folder / "features/unscheduled/grade/PLAN.md").as_posix(), f"# Plan\n\n{ISSUE}")
    write((folder / "archive/old.md").as_posix(), "# Old\n")
    assert problems(capsys) == []
    write((folder / "features/unscheduled/lost.md").as_posix(), f"# Lost\n\n{ISSUE}")
    assert problems(capsys) == [f"{(folder / 'STATUS.md').as_posix()}: add a row that links the packet `lost`"]


def test_a_longer_name_is_not_the_packets_row_and_a_phase_packet_needs_none(
    repo: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    folder = Path("planning")
    write(
        (folder / "STATUS.md").as_posix(), "The grade work. | [split](features/unscheduled/grade-split/README.md) |\n"
    )
    write((folder / "features/phase-08-post/ACCEPTANCE.md").as_posix(), "# Acceptance\n")
    write((folder / "features/phase-08-post/evidence/run.md").as_posix(), "# Run\n")
    assert problems(capsys) == []
    write((folder / "features/unscheduled/grade/README.md").as_posix(), f"# Grade\n\n{ISSUE}")
    assert ["`grade`" in error for error in problems(capsys)] == [True]


def test_every_active_packet_names_its_issue(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    folder = Path("planning")
    write((folder / "STATUS.md").as_posix(), "| [grade](features/unscheduled/grade/) | [slow](bugs/slow.md) |\n")
    write((folder / "archive/README.md").as_posix(), "| [old](old.md) |\n")
    write((folder / "archive/old.md").as_posix(), "# Old\n\nISSUE: none (closed before it had one)\n")
    write((folder / "features/unscheduled/README.md").as_posix(), "# Unscheduled\n\nISSUE: none (an index)\n")
    write((folder / "bugs/slow.md").as_posix(), f"# Slow\n\n{ISSUE}")
    plan, notes = folder / "features/unscheduled/grade/PLAN.md", folder / "features/unscheduled/grade/NOTES.md"
    write(notes.as_posix(), "# Notes\n")
    write(plan.as_posix(), "# Plan\n")
    # One file of a packet has to name the issue, not each of them.
    assert ["`grade` names no issue" in error for error in problems(capsys)] == [True]
    write(plan.as_posix(), f"# Plan\n\n{ISSUE}")
    assert problems(capsys) == []
    write((folder / "bugs/slow.md").as_posix(), "# Slow\n")
    assert ["`slow` names no issue" in error for error in problems(capsys)] == [True]
    write((folder / "bugs/slow.md").as_posix(), f"# Slow\n\n{ISSUE}")
    # A line below the header block is an example, whatever it says.
    write(plan.as_posix(), "# Plan\n" + "\n" * lint_docs.HEADER_LINES + ISSUE)
    assert ["`grade` names no issue" in error for error in problems(capsys)] == [True]
    write(plan.as_posix(), f"# Plan\n\n{ISSUE}")
    for value in ("none (local planning draft)", "none ([#7](https://example.org/issues/7) asked)", "TBD", ""):
        write(notes.as_posix(), f"# Notes\n\nISSUE: {value}\n")
        assert [error.partition(": ")[0] for error in problems(capsys)] == [f"{notes.as_posix()}:3"], value


def test_instructions_stay_inside_their_budget(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write("AGENTS.md", "x" * lint_docs.BUDGETS["AGENTS.md"])
    assert problems(capsys) == []
    write("AGENTS.md", "x" * (lint_docs.BUDGETS["AGENTS.md"] + 1))
    assert "over its budget" in problems(capsys)[0]
