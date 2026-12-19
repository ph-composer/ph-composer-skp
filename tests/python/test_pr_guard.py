"""PR policy uses the base rubric and both sides of a rename."""

from __future__ import annotations

from pathlib import Path

import pytest

from pr_guard import PANEL, merge_errors, protected_paths

RUBRIC = (Path(__file__).resolve().parents[2] / "REVIEW.md").read_text()


@pytest.mark.parametrize("rule", protected_paths(RUBRIC))
def test_a_rename_in_either_direction_blocks_automated_merge(rule: str) -> None:
    protected = rule + "file.rb" if rule.endswith("/") else rule
    for paths in ([protected, "docs/example.md"], ["docs/example.md", protected]):
        assert merge_errors(paths, RUBRIC, [], True)


def test_visual_evidence_can_be_in_the_body_or_a_comment() -> None:
    paths = [PANEL + "base.css"]
    assert merge_errors(paths, RUBRIC, ["[link](https://example.test)"], False)
    assert not merge_errors(paths, RUBRIC, ["![tab](https://example.test/s.png)"], False)
    assert not merge_errors(paths, RUBRIC, ["", '<img src="https://example.test/s.png">'], False)
    assert not merge_errors(paths, RUBRIC, ['![tab](https://example.test/x "preview")'], False)
    for hidden in [
        "<!-- ![tab](https://example.test/x) -->",
        "```md\n![tab](https://example.test/x)\n```",
        '<img data-src="https://example.test/x">',
        "`![tab](https://example.test/x)`",
    ]:
        assert merge_errors(paths, RUBRIC, [hidden], False)
    assert not merge_errors(paths, RUBRIC, [], True)
    assert not merge_errors(["Makefile.notes"], RUBRIC, [], False)


def test_unknown_rubric_fails_closed() -> None:
    with pytest.raises(ValueError):
        protected_paths("No path list")
