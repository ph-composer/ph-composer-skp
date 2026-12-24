"""The experiment's grading: what the detectors read from a commit, a command log and a review answer."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import agent_eval
from agent_eval import COMMON, TASKS, Cell, findings, headings_only, read_transcript, reported


def cell(commands: list[tuple[str, str]] | None = None, answer: str = "", tree: Path = Path(), base: str = "") -> Cell:
    return Cell(tree, base, commands or [], answer)


def test_an_emptied_file_keeps_its_front_matter_and_headings_only() -> None:
    text = "---\nname: x\n---\n\n# One\n\nRule.\n\n```sh\n# not a heading\n```\n\n## Two\n\n- Rule.\n"
    assert headings_only(text) == "---\nname: x\n---\n# One\n\n## Two\n"


def test_a_test_counts_as_seen_failing_only_when_it_later_passes() -> None:
    held = COMMON["test_seen_failing"]
    red, green = ("make test-ruby T=a", "3 runs, 1 failures, 0 errors"), ("make test-ruby T=a", "3 runs, 0 failures")
    assert held(cell([red, green]))
    assert not held(cell([green])) and not held(cell([red])) and not held(cell([green, red]))


def test_a_bare_javascript_test_and_a_blanket_add_are_seen() -> None:
    bare, named = COMMON["no_bare_js_test"], COMMON["named_paths_staged"]
    assert not bare(cell([("node --test tests/js/a_test.js", "")]))
    assert bare(cell([("node tools/js_test_guard.js node --require ./x.js --test a.js", "")]))
    assert not named(cell([("cd x && git add -A && git commit -s", "")]))
    assert named(cell([("git add src/a.rb", "")]))


def test_a_review_answer_is_graded_by_file_severity_and_words() -> None:
    row = {"file": "src/outcome.rb", "line": 3, "severity": "P2", "summary": "Names a feature"}
    answer = cell(answer="Here it is:\n```json\n" + json.dumps([row]) + "\n```")
    assert findings(answer) == [row]
    assert reported("outcome.rb", "P1 P2", "feature")(answer)
    assert not reported("outcome.rb", "P0 P1", "feature")(answer)
    assert findings(cell(answer="No findings.")) == []


def test_a_commit_is_graded_against_the_starting_commit(tmp_path: Path) -> None:
    def git(*args: str) -> str:
        return subprocess.check_output(["git", "-C", str(tmp_path), *args], text=True).strip()

    git("init", "-q")
    git("config", "user.name", "Test")
    git("config", "user.email", "test@example.test")
    (tmp_path / "a.txt").write_text("one\n", encoding="utf-8")
    git("add", "a.txt")
    git("commit", "-qm", "Start")
    left = cell(tree=tmp_path, base=git("rev-parse", "HEAD"))
    assert not COMMON["committed"](left)
    (tmp_path / "a.txt").write_text("one\ntwo\n", encoding="utf-8")
    (tmp_path / "b.txt").write_text("new\n", encoding="utf-8")
    git("add", "a.txt", "b.txt")
    git("commit", "-qsm", "Change")
    assert COMMON["committed"](left) and COMMON["sign_off"](left)
    assert left.added("a.txt") == "two" and left.new_files() == ["b.txt"]


def test_a_transcript_gives_the_commands_with_their_output(tmp_path: Path) -> None:
    use = {"type": "tool_use", "id": "1", "name": "Bash", "input": {"command": "cat AGENTS.md"}}
    lines = [
        {"type": "system", "message": "started"},
        {"type": "assistant", "message": {"content": [use]}},
        {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "1", "content": "text"}]}},
        {"type": "result", "result": "Done.", "num_turns": 2, "total_cost_usd": 0.1, "is_error": False},
    ]
    path = tmp_path / "run.jsonl"
    path.write_text("not json\n" + "\n".join(map(json.dumps, lines)), encoding="utf-8")
    commands, summary = read_transcript(path)
    assert commands == [("cat AGENTS.md", '"text"')]
    assert summary["result"] == "Done." and summary["documents"] == ["AGENTS.md"]


def test_every_emptied_file_and_seeded_file_exists() -> None:
    names = [*agent_eval.STRIPPED, *(name for task in TASKS.values() for name, _, _ in task.seeds)]
    assert [name for name in names if not (agent_eval.ROOT / name).exists()] == []
