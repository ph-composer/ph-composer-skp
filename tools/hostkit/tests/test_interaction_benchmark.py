from typing import Any

import pytest

from interaction_benchmark import summarize, trial_metrics


def sample() -> dict[str, Any]:
    return {
        "condition": "open",
        "scenario": "enter",
        "accepted": True,
        "input_ms": [110, 120],
        "trace": {
            "start_ms": 100,
            "stop_ms": 200,
            "events": [
                {"name": "host.timer_gap", "at_ms": 100, "ms": 40},
                {"name": "host.edit_path", "at_ms": 121, "ms": 3},
                {"name": "panel.snapshot", "at_ms": 124, "ms": 14},
                {"name": "panel.script", "at_ms": 133, "ms": 0, "bytes": 1_000},
                {"name": "web.receive", "at_ms": 150, "ms": 5},
            ],
        },
    }


def test_summary_keeps_timer_overlap_and_missing_frame_distinct_from_zero() -> None:
    trial = sample()
    metrics = trial_metrics(trial)
    assert metrics["largest_timer_gap_ms"] == 40
    assert metrics["first_input_to_last_host_callback_ms"] == 14
    assert metrics["web.receive_last_report_after_final_input_ms"] == 30
    assert metrics["web.frame_count"] == 0
    assert "web.frame_last_report_after_final_input_ms" not in metrics

    rejected = {**trial, "accepted": False}
    group = summarize({"trials": [trial, rejected]})["open/enter"]
    assert group["accepted"] == 1
    assert group["attempted"] == 2
    assert group["per_span"]["panel.script.bytes"]["p50"] == 1_000


@pytest.mark.parametrize("marks", [[], [110, 109], [90, 110], [110, 201]])
def test_invalid_clocks_cannot_produce_a_latency(marks: list[int]) -> None:
    trial = sample()
    trial["input_ms"] = marks
    with pytest.raises(ValueError):
        trial_metrics(trial)
