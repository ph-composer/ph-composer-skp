"""The merge check asks for visual evidence on a panel change, on either side of a rename."""

from __future__ import annotations

import json
import sys
from dataclasses import dataclass, field

import pytest

import pr_guard
from pr_guard import PANEL, body_errors, check_merge, merge_errors

HEAD = "a" * 40
BASE = "b" * 40
SHOT = "![tab](https://example.test/s.png)"
BODY = "Risk: Low (tests only)\nRollback: revert the squash commit\n"


def test_a_panel_path_on_either_side_of_a_rename_needs_visual_evidence() -> None:
    # The diff is read without rename detection, so a file moved into or out of the panel lists both paths.
    for paths in ([PANEL + "base.css", "docs/example.md"], ["docs/example.md", PANEL + "base.css"]):
        assert merge_errors(paths, [], False)


def test_visual_evidence_can_be_in_the_body_or_a_comment() -> None:
    paths = [PANEL + "base.css"]
    assert merge_errors(paths, ["[link](https://example.test)"], False)
    assert not merge_errors(paths, ["![tab](https://example.test/s.png)"], False)
    assert not merge_errors(paths, ["", '<img src="https://example.test/s.png">'], False)
    assert not merge_errors(paths, ['![tab](https://example.test/x "preview")'], False)
    for hidden in [
        "<!-- ![tab](https://example.test/x) -->",
        "```md\n![tab](https://example.test/x)\n```",
        '<img data-src="https://example.test/x">',
        "`![tab](https://example.test/x)`",
    ]:
        assert merge_errors(paths, [hidden], False)
    assert not merge_errors(paths, [], True)


def test_no_path_outside_the_panel_holds_a_merge() -> None:
    paths = ["Makefile", ".github/workflows/ci.yml", "src/ph_composer/shell/api.rb", "tools/rbz/build.py"]
    assert not merge_errors(paths, [], False)


@dataclass
class FakeGitHub:
    """What the guard's gh and git calls answer, and the calls it made."""

    pr: dict[str, object] = field(
        default_factory=lambda: {
            "author": {"is_bot": False},
            "baseRefOid": BASE,
            "headRefOid": HEAD,
            "body": BODY,
            "state": "OPEN",
        }
    )
    paths: list[str] = field(default_factory=lambda: [PANEL + "base.css"])
    comments: list[str] = field(default_factory=list)
    calls: list[tuple[str, ...]] = field(default_factory=list)

    def read(self, *args: str) -> str:
        self.calls.append(args)
        if args[:3] == ("gh", "pr", "view"):
            return json.dumps(self.pr)
        if args[:2] == ("git", "diff"):
            return "".join(path + "\0" for path in self.paths)
        if args[:2] == ("gh", "api"):
            # gh prints each string the --jq filter yields raw, followed by a newline. Teach this table
            # any new filter the guard uses, with what gh would print for it.
            # gh's tojson leaves non-ASCII characters, line separators included, unescaped.
            output = {
                ".[].body": lambda body: body,
                ".[].body | tojson": lambda body: json.dumps(body, ensure_ascii=False),
            }
            filter_ = args[args.index("--jq") + 1]
            assert filter_ in output, f"the fake does not know gh's output for --jq {filter_!r}"
            return "".join(output[filter_](body) + "\n" for body in self.comments)
        raise AssertionError(f"unexpected command: {args}")


@pytest.fixture
def github(monkeypatch: pytest.MonkeyPatch) -> FakeGitHub:
    fake = FakeGitHub()
    monkeypatch.setattr(pr_guard, "read", fake.read)
    return fake


def test_an_unclosed_fence_in_one_comment_does_not_hide_a_screenshot_in_the_next(github: FakeGitHub) -> None:
    github.comments = ["```text\nlog output, fence never closed", SHOT]
    assert not check_merge(1, HEAD, False)


def test_a_fenced_image_example_after_a_bare_fence_in_another_comment_is_not_evidence(github: FakeGitHub) -> None:
    github.comments = ["```", f"```\n{SHOT}\n```"]
    assert check_merge(1, HEAD, False)


def test_a_unicode_line_separator_inside_a_comment_keeps_the_comment_whole(github: FakeGitHub) -> None:
    github.comments = ["one\u2028two\u2029three\u0085four", SHOT]
    assert not check_merge(1, HEAD, False)


@pytest.mark.parametrize("change", [{"state": "CLOSED"}, {"state": "MERGED"}, {"headRefOid": "c" * 40}])
def test_a_closed_pull_request_or_a_moved_head_is_refused(github: FakeGitHub, change: dict[str, str]) -> None:
    github.pr.update(change, body=SHOT)
    assert check_merge(1, HEAD, True) == ["Expected an open PR at the reviewed commit"]


@pytest.mark.parametrize("panel_side", [0, 1])
def test_a_panel_rename_is_read_on_both_sides(github: FakeGitHub, panel_side: int) -> None:
    paths = ["docs/base.css", "docs/base.css"]
    paths[panel_side] = PANEL + "base.css"
    github.paths = paths
    assert check_merge(1, HEAD, False)
    (diff,) = [call for call in github.calls if call[:2] == ("git", "diff")]
    assert "--no-renames" in diff and diff[-1] == f"{BASE}...{HEAD}"


@pytest.mark.parametrize(("flags", "code"), [([], 1), (["--reviewed-nonvisual"], 0)])
def test_the_nonvisual_override_passes_a_panel_change_through_the_entry_point(
    github: FakeGitHub, monkeypatch: pytest.MonkeyPatch, flags: list[str], code: int
) -> None:
    monkeypatch.setattr(sys, "argv", ["pr_guard.py", "--pr", "1", "--head", HEAD, *flags])
    assert pr_guard.main() == code


@pytest.mark.parametrize(
    "body",
    [
        BODY,
        "- **Risk:** Medium (host)\n- **Rollback:** revert\n",
        "**Risk:** `Low` (docs)\nRollback: <https://example.test/r>",
    ],
)
def test_a_body_that_states_risk_and_rollback_passes(body: str) -> None:
    assert body_errors(body) == []


@pytest.mark.parametrize(
    "body",
    [
        "",
        "Risk: Low | Medium | High (<why>)\nRollback: <how to undo>",
        f"<!--\n{BODY}\n-->",
        "Risk: none",
        f"```\n{BODY}```",
        "Risk: Low (<why>)\nRollback:\n\nPart of #1",
    ],
)
def test_a_missing_or_unfilled_risk_and_rollback_are_both_named(body: str) -> None:
    assert ["Risk" in error or "Rollback" in error for error in body_errors(body)] == [True, True]


def test_a_dependency_bot_writes_its_own_body(github: FakeGitHub) -> None:
    github.paths = ["uv.lock"]
    github.pr["body"] = ""
    assert len(check_merge(1, HEAD, False)) == 2
    github.pr["author"] = {"is_bot": True}
    assert check_merge(1, HEAD, False) == []
