"""Each docs rule refuses a planted fault and passes its nearest valid neighbour."""

from __future__ import annotations

import subprocess
from pathlib import Path

import pytest

import lint_docs

CITED = "context/CONTRACTS.md"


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


def test_instructions_name_real_kit_functions_and_tokens(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write("src/ph_composer/html/base.css", ":root { --line: #000; }\n")
    write("src/ph_composer/html/dom.js", "return { tooltip: tooltip };\n")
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
    assert problems(capsys) == []


def test_every_packet_has_its_index_row(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    folder = Path("planning")
    write((folder / "STATUS.md").as_posix(), "| [grade](features/unscheduled/grade/) |\n")
    write((folder / "archive/README.md").as_posix(), "| [old](old.md) |\n")
    write((folder / "features/unscheduled/grade/PLAN.md").as_posix(), "# Plan\n")
    write((folder / "archive/old.md").as_posix(), "# Old\n")
    assert problems(capsys) == []
    write((folder / "features/unscheduled/lost.md").as_posix(), "# Lost\n")
    assert problems(capsys) == [f"{(folder / 'STATUS.md').as_posix()}: add a row for the packet `lost`"]


def test_instructions_stay_inside_their_budget(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write("AGENTS.md", "x" * lint_docs.BUDGETS["AGENTS.md"])
    assert problems(capsys) == []
    write("AGENTS.md", "x" * (lint_docs.BUDGETS["AGENTS.md"] + 1))
    assert "over its budget" in problems(capsys)[0]
