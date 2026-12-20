"""The merge check asks for visual evidence on a panel change, on either side of a rename."""

from __future__ import annotations

from pr_guard import PANEL, merge_errors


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
