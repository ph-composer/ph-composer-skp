"""The run order and the arithmetic of the Make Zone timings (tools/hostkit/make_zone_timing.py)."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import pytest

import make_zone_timing as timing


def row(arm: str, repetition: int, times: list[float], gc_ms: float = 0.0) -> dict[str, Any]:
    makes = [{"ms": value, "gc_ms": gc_ms, "major": 0, "minor": 1} for value in times]
    return {"arm": arm, "repetition": repetition, "result": {"ready": {"live_edges": 10}, "makes": makes}}


def test_every_other_repetition_runs_the_arms_backwards() -> None:
    assert timing.schedule(["a", "b"], 3) == [(1, "a"), (1, "b"), (2, "b"), (2, "a"), (3, "a"), (3, "b")]


def test_a_difference_is_paired_by_repetition_and_by_position() -> None:
    rows = [
        row("plain", 1, [1.0, 9.0]),
        row("marked", 1, [3.0, 11.0], gc_ms=2.0),
        row("plain", 2, [2.0, 10.0]),
        row("marked", 2, [6.0, 14.0], gc_ms=2.0),
    ]
    marked = next(line for line in timing.summarize(rows, "plain") if line["arm"] == "marked")
    assert marked["diff_ms"] == pytest.approx(3.0)
    assert marked["diff_ms_range"] == pytest.approx([2.0, 4.0])
    assert marked["diff_less_gc_ms"] == pytest.approx(1.0)


def test_calls_that_do_not_line_up_are_refused() -> None:
    with pytest.raises(ValueError, match="zip"):
        timing.summarize([row("plain", 1, [1.0, 2.0]), row("marked", 1, [1.0])], "plain")


def test_samples_from_two_sketchup_builds_are_never_paired(tmp_path: Path) -> None:
    old, new = row("plain", 1, [1.0]), row("marked", 1, [3.0])
    old["result"]["sketchup"], new["result"]["sketchup"] = "26.1.188", "27.0.300"
    with pytest.raises(SystemExit, match=r"26\.1\.188, 27\.0\.300"):
        timing.summarize([old, new], "plain")

    results = tmp_path / "results.jsonl"
    results.write_text(json.dumps(old) + "\n")
    with pytest.raises(SystemExit, match=r"holds samples from SketchUp 26\.1\.188"):
        timing.run("2027", {"blank": "blank.skp", "arms": {"plain": {}}, "repetitions": 1}, results)


def test_an_uninstrumented_control_has_no_collection_time_to_drop() -> None:
    bare = {"result": {"makes": [{"ms": 4.0}]}}
    assert timing.calls(bare, drop_gc=True) == [4.0]
