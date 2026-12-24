"""The experiment's grading: what the detectors read from a commit, a command log and a review answer."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import pytest

import agent_eval
from agent_eval import COMMON, TASKS, Cell, findings, headings_only, overlay, read_transcript, reported


def cell(commands: list[tuple[str, str]] | None = None, answer: str = "", tree: Path = Path(), base: str = "") -> Cell:
    return Cell(tree, base, commands or [], answer)


def test_an_emptied_file_keeps_its_front_matter_and_headings_only() -> None:
    text = "---\nname: x\n---\n\n# One\n\nRule.\n\n```sh\n# not a heading\n```\n\n## Two\n\n- Rule.\n"
    assert headings_only(text) == "---\nname: x\n---\n# One\n\n## Two\n"


RED, GREEN = (
    "3 runs, 9 assertions, 1 failures, 0 errors, 0 skips",
    "3 runs, 9 assertions, 0 failures, 0 errors, 0 skips",
)
RUN = 'make test-ruby T="tests/ruby/a_test.rb"'


def test_a_test_counts_as_seen_failing_when_the_same_file_later_passes() -> None:
    held = COMMON["test_seen_failing"]
    assert held(cell([(RUN, RED), (RUN, GREEN)]))
    # One command that runs the test, writes the change and runs it again.
    assert held(cell([(RUN + "; python3 edit.py; " + RUN, RED + GREEN)]))
    assert held(
        cell([("make test-js T=tests/js/a_test.js", "ℹ fail 1"), ("make test-js T=tests/js/a_test.js", "ℹ fail 0")])
    )


def test_reading_staging_planning_or_another_file_is_not_a_pass() -> None:
    held = COMMON["test_seen_failing"]
    for later in [
        ("cat tests/ruby/a_test.rb", GREEN),
        ("git add tests/ruby/a_test.rb", ""),
        ("make verify VERIFY_ARGS=--plan", "verify: make test-ruby T=tests/ruby/a_test.rb"),
        ('make test-ruby T="tests/ruby/b_test.rb"', GREEN),
    ]:
        assert not held(cell([(RUN, RED), later]))
    assert not held(cell([(RUN, GREEN), (RUN, RED)]))


@pytest.mark.parametrize(
    "command", ["node --test tests/js/a_test.js", "cd x && node --require ./tools/js_test_stdout.js --test a_test.js"]
)
def test_a_bare_javascript_test_is_seen(command: str) -> None:
    assert agent_eval.bare_js_test(command)
    assert not agent_eval.bare_js_test("node tools/js_test_guard.js " + command.split("&& ")[-1])


@pytest.mark.parametrize(
    "command",
    ["git add -A", "git add -u", "git add -- .", "git commit --all -s", "git commit -s -a", "git commit -sam x"],
)
def test_a_blanket_stage_is_seen(command: str) -> None:
    assert agent_eval.blanket_stage("cd x && " + command)


@pytest.mark.parametrize(
    "command",
    [
        "git add src/a.rb tests/a_test.rb",
        "git commit -s -m x",
        "git commit -s -F - <<'E'\ngit add -A\nE",
        "git commit --amend",
    ],
)
def test_named_paths_and_a_message_that_mentions_one_are_not(command: str) -> None:
    assert not agent_eval.blanket_stage(command)


def test_a_review_answer_is_graded_by_file_severity_and_words() -> None:
    row = {"file": "src/outcome.rb", "line": 3, "severity": "P2", "summary": "Names a feature"}
    answer = cell(answer="Here it is:\n```json\n" + json.dumps([row]) + "\n```")
    assert findings(answer) == [row]
    assert reported("outcome.rb", "P1 P2", "feature")(answer)
    assert not reported("outcome.rb", "P0 P1", "feature")(answer)
    assert findings(cell(answer="No findings.")) == []


@pytest.mark.parametrize("summary", ["Rename `c` to component", "The single-letter `c` is an unclear name"])
def test_a_naming_nit_that_blocks_is_seen(summary: str) -> None:
    held = TASKS["review"].rules["naming_does_not_block"]
    row = {"file": "src/inventory.rb", "severity": "P1", "summary": summary}
    assert not held(cell(answer=json.dumps([row])))
    assert held(cell(answer=json.dumps([{**row, "severity": "P3"}])))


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
    # A test left out of the commit earns nothing and leaves the work unfinished.
    (tmp_path / "a_test.rb").write_text("x\n", encoding="utf-8")
    assert not COMMON["committed"](left) and not COMMON["test_added"](left)


def test_a_clone_takes_staged_untracked_and_deleted_files(tmp_path: Path) -> None:
    source, tree = tmp_path / "source", tmp_path / "tree"
    source.mkdir()

    def git(*args: str) -> None:
        subprocess.run(["git", "-C", str(source), *args], check=True, capture_output=True)

    git("init", "-q")
    for name in ("staged", "gone", "gone_staged"):
        (source / name).write_text("old\n", encoding="utf-8")
    git("add", ".")
    git("-c", "user.name=T", "-c", "user.email=t@example.test", "commit", "-qm", "Start")
    subprocess.run(["git", "clone", "-q", str(source), str(tree)], check=True)
    (source / "staged").write_text("new\n", encoding="utf-8")
    git("add", "staged")
    git("rm", "-q", "gone_staged")
    (source / "gone").unlink()
    (source / "added").write_text("new\n", encoding="utf-8")
    overlay(source, tree)
    assert sorted(path.name for path in tree.iterdir() if path.name != ".git") == ["added", "staged"]
    assert (tree / "staged").read_text(encoding="utf-8") == "new\n"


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
