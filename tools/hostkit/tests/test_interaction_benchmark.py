from __future__ import annotations

import argparse
import json
import stat
from pathlib import Path
from typing import Any

import pytest

import interaction_benchmark
from interaction_benchmark import (
    BenchmarkRefused,
    action_window,
    callback_delays,
    check_dialog_condition,
    check_probe_sources,
    chromium_matches_condition,
    command_feedback,
    match_edit_windows,
    message_feedback,
    require_panel_assertions,
    summarize,
    trial_metrics,
)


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


def test_discarded_build_time_is_counted_without_a_publication() -> None:
    trial = sample()
    trial["trace"]["events"].append({"name": "snapshot.discarded", "at_ms": 111, "ms": 8})
    metrics = trial_metrics(trial)

    assert metrics["snapshots"] == 1
    assert metrics["snapshot_work_ms"] == 22
    assert metrics["discarded_snapshot_work_ms"] == 8


def test_grouped_work_is_clipped_and_only_scripts_in_the_window_count_as_publications() -> None:
    trial = modern_sample()
    trial["feedback"] = {"status": "missing"}
    trial["trace"]["events"] += [
        {"name": "panel.snapshot.turn", "at_ms": 110, "ms": 7, "build": 4},
        {"name": "panel.snapshot.turn", "at_ms": 180, "ms": 10, "build": 4},
        {"name": "panel.snapshot", "at_ms": 110, "ms": 17, "build": 4, "script_at_ms": 187},
        {"name": "panel.snapshot.turn", "at_ms": 102, "ms": 8, "build": 5},
        {"name": "panel.snapshot.turn", "at_ms": 193, "ms": 4, "build": 5},
        {"name": "snapshot.discarded", "at_ms": 102, "ms": 12, "build": 5},
    ]
    assert trial_metrics(trial)["snapshots"] == 0
    assert trial_metrics(trial)["snapshot_work_ms"] == 18
    assert trial_metrics(trial)["discarded_snapshot_work_ms"] == 6


def test_summary_distinguishes_elapsed_handlers_and_sections_from_active_work() -> None:
    trial = modern_sample()
    trial["feedback"] = {"status": "missing"}
    for event in list(trial["trace"]["events"]):
        if event["name"] in {"query.handler", "snapshot.section"}:
            trial["trace"]["events"].append({**event, "ms": 110, "timing": "elapsed"})
    spans = summarize({"trials": [trial]})["open/enter"]["per_span"]
    for name in ("query.handler", "snapshot.section"):
        assert spans[name]["p50"] == 1
        assert spans[name + ".elapsed"]["p50"] == 110


@pytest.mark.parametrize("marks", [[], [110, 109], [90, 110], [110, 201]])
def test_invalid_clocks_cannot_produce_a_latency(marks: list[int]) -> None:
    trial = sample()
    trial["input_ms"] = marks
    with pytest.raises(ValueError):
        trial_metrics(trial)


def modern_sample() -> dict[str, Any]:
    trial = sample()
    trial.update(
        posts=[
            {"event": name, "input": input_id, "at_ms": time}
            for name, input_id, time in [
                ("move", 1, 104),
                ("down", 1, 110),
                ("up", 1, 115),
                ("move", 2, 118),
                ("down", 2, 120),
                ("up", 2, 124),
            ]
        ],
        visibility="visible",
        panel_asserted=True,
        feedback_cutoff_ms=185,
        input_callbacks=[[{"name": "host.selection"}], [{"name": "host.commit"}]],
    )
    trial["trace"]["events"] = [
        {"name": "host.timer_gap", "at_ms": 100, "ms": 40},
        {"name": "host.timer_gap", "at_ms": 140, "ms": 25},
        {"name": "host.timer_gap", "at_ms": 165, "ms": 25},
        {"name": "host.edit_path", "at_ms": 120, "ms": 1},
        {"name": "host.commit", "at_ms": 126, "ms": 0},
        {"name": "snapshot.build", "at_ms": 121, "ms": 8, "build": 1},
        {"name": "snapshot.build", "at_ms": 143, "ms": 3, "build": 3},
        {"name": "snapshot.section", "at_ms": 122, "ms": 1, "build": 1, "outcome": "failed"},
        {
            "name": "query.handler",
            "at_ms": 123,
            "ms": 1,
            "query": "inventory",
            "build": 1,
            "params_id": 1,
            "inventory": True,
        },
        {
            "name": "panel.script",
            "at_ms": 135,
            "ms": 0,
            "message": 1,
            "message_type": "full",
            "build": 1,
            "bytes": 1_000,
            "sections": {"faces": "failed", "assignment": "failed"},
        },
        {
            "name": "panel.script",
            "at_ms": 142,
            "ms": 0,
            "message": 2,
            "message_type": "partial",
            "build": None,
            "bytes": 50,
        },
        {
            "name": "panel.script",
            "at_ms": 147,
            "ms": 0,
            "message": 3,
            "message_type": "partial",
            "build": 3,
            "bytes": 50,
        },
        *[
            {
                "name": stage,
                "message": message,
                "at_ms": at,
                "ms": 1,
                "disposition": disposition,
                "visibility": "visible",
                "matched": matched,
            }
            for stage, message, at, disposition, matched in [
                ("web.receive", 1, 150, "applied", True),
                ("web.frame", 1, 155, "superseded", False),
                ("web.frame", 2, 156, "applied", True),
                ("web.receive", 3, 160, "applied", True),
                ("web.frame", 3, 170, "applied", True),
            ]
        ],
    ]
    return trial


def test_named_marks_and_exact_panel_acknowledgement_ignore_obsolete_or_unmatched_frames() -> None:
    trial = modern_sample()
    assert action_window(trial) == (104, 120, 124)
    trial["feedback"] = message_feedback(trial, 120, 124)
    assert trial["feedback"] == {
        "status": "acknowledged",
        "cutoff_ms": 185,
        "message": 3,
        "acknowledged_ms": 170,
        "actual_ms": 46,
        "sample_ms": 46,
    }
    trial["callbacks"] = callback_delays(trial, trial["trace"]["events"])
    group = summarize({"trials": [trial]})["open/enter"]
    assert group["callbacks"][1]["missing"] == 1
    assert group["callbacks"][2]["p95"] == 6
    assert group["handler_runs_per_build_and_params"]["inventory"]["p95"] == 1
    metrics = trial_metrics(trial)
    assert metrics["full_messages"] == 1
    assert metrics["partial_messages"] == 2
    assert metrics["script_bytes"] == 1_100
    assert metrics["failed_sections"] == 2
    assert metrics["superseded_frames"] == 1
    assert metrics["unmatched_frames"] == 1


def test_observed_work_unions_nested_spans_and_timer_loss_ends_at_the_current_frame() -> None:
    trial = modern_sample()
    trial["trace"]["tick_ms"] = 25
    trial["trace"]["events"] += [
        {"name": "panel.snapshot", "at_ms": 119, "ms": 17},
        {"name": "panel.snapshot.turn", "at_ms": 102, "ms": 6, "build": 5},
        {"name": "snapshot.discarded", "at_ms": 102, "ms": 6, "wall_ms": 58, "build": 5},
    ]
    trial["feedback"] = message_feedback(trial, 120, 124)
    metrics = trial_metrics(trial)
    assert metrics["observed_ruby_work_ms"] == 24
    assert metrics["discarded_builds"] == 1
    assert metrics["timer_time_lost_ms"] == 13
    assert metrics["timer_time_lost_percent"] == pytest.approx(100 * 13 / 66)
    assert metrics["last_input_to_current_frame_ms"] == 46


def test_failed_snapshot_script_cannot_supply_a_frame_acknowledgement() -> None:
    trial = modern_sample()
    script = next(
        event for event in trial["trace"]["events"] if event["name"] == "panel.script" and event["message"] == 3
    )
    script["failed"] = True
    assert message_feedback(trial, 120, 124)["status"] == "missing"


def test_local_render_join_and_command_result_do_not_count_as_state_messages() -> None:
    trial = modern_sample()
    trial.update(panel_feedback="repaint", panel_command_outcome="completed")
    visible = {"disposition": "applied", "visibility": "visible", "matched": True}
    trial["trace"]["events"] += [
        {"name": "web.repaint_frame", "at_ms": 125, "ms": 1, "repaint": 4, **visible},
        {"name": "web.repaint", "at_ms": 128, "ms": 3, "repaint": 7, **visible},
        {"name": "web.repaint_frame", "at_ms": 168, "ms": 1, "repaint": 7, **visible},
        {"name": "web.phase", "at_ms": 128, "ms": 2, "phase": "render", "repaint": 7},
        {"name": "web.section", "at_ms": 150, "ms": 1, "section": "faces", "message": 1},
        {"name": "web.section", "at_ms": 160, "ms": 4, "section": "faces", "message": 3},
        {"name": "panel.command", "at_ms": 124, "ms": 16, "request": 8},
        {
            "name": "panel.script",
            "at_ms": 139,
            "ms": 1,
            "message": 9,
            "message_type": "result",
            "bytes": 80,
            "outcome": "completed",
            "request": 8,
        },
        {"name": "web.command_result", "at_ms": 144, "ms": 0, "message": 9, **visible},
    ]
    trial["feedback"] = message_feedback(trial, 120, 124)
    trial["command_result"] = command_feedback(trial, 120, 124)
    metrics = trial_metrics(trial)
    assert trial["feedback"]["repaint"] == 7
    assert metrics["last_input_to_current_frame_ms"] == 44
    assert metrics["last_input_to_command_result_ms"] == 20
    assert metrics["messages_without_receive"] == 1
    summary = summarize({"trials": [trial]})["open/enter"]
    assert summary["page_spans_ms"]["local"]["render"]["p50"] == 2
    assert summary["page_spans_ms"]["full"]["section.faces"]["p50"] == 1
    assert summary["page_spans_ms"]["partial"]["section.faces"]["p50"] == 4
    assert summary["command_results"] == {"received": 1}


@pytest.mark.parametrize(
    ("disposition", "execution_failed"),
    [("failed", False), ("obsolete", False), ("render_failed", False), ("applied", True)],
)
def test_report_requires_a_successful_and_applied_command_result(disposition: str, execution_failed: bool) -> None:
    trial = modern_sample()
    trial["panel_command_outcome"] = "completed"
    trial["trace"]["events"] += [
        {"name": "panel.command", "at_ms": 124, "ms": 16, "request": 8},
        {
            "name": "panel.script",
            "at_ms": 139,
            "ms": 1,
            "message": 9,
            "message_type": "result",
            "outcome": "completed",
            "request": 8,
            "failed": execution_failed,
        },
        {
            "name": "web.command_result",
            "at_ms": 144,
            "ms": 0,
            "message": 9,
            "visibility": "visible",
            "disposition": disposition,
        },
    ]
    assert command_feedback(trial, 120, 124) == {"status": "missing", "outcome": "completed"}


@pytest.mark.parametrize(("frame_ms", "status"), [(None, "missing"), (190, "late")])
def test_visible_timeout_stays_in_feedback_distribution(frame_ms: float | None, status: str) -> None:
    trial = modern_sample()
    final_frame = trial["trace"]["events"].pop()
    if frame_ms is not None:
        trial["trace"]["events"].append({**final_frame, "at_ms": frame_ms})
    trial["feedback"] = message_feedback(trial, 120, 124)
    group = summarize({"trials": [trial]})["open/enter"]
    assert group["accepted"] == 1
    assert group["feedback"] == {status: 1}
    assert group["per_trial"]["final_state_feedback_ms"]["p95"] > 150
    trial["visibility"] = "hidden"
    assert message_feedback(trial, 120, 124)["status"] == "not_expected"


def test_dropped_events_never_produce_valid_host_sample() -> None:
    trial = modern_sample()
    trial["trace"]["dropped"] = 1
    with pytest.raises(ValueError, match="dropped"):
        trial_metrics(trial)


def test_formal_action_marks_require_matching_down_and_up_events() -> None:
    trial = modern_sample()
    trial["posts"].pop()
    with pytest.raises(ValueError, match="down/up"):
        action_window(trial)


@pytest.mark.parametrize("missing_tick", [100, 140, 165])
def test_host_window_rejects_truncated_or_discontinuous_timer_trace(missing_tick: int) -> None:
    trial = modern_sample()
    trial["feedback"] = message_feedback(trial, 120, 124)
    trial["trace"]["events"] = [
        event
        for event in trial["trace"]["events"]
        if event["name"] != "host.timer_gap" or event["at_ms"] != missing_tick
    ]
    with pytest.raises(ValueError, match="continuous host timer coverage"):
        trial_metrics(trial)


@pytest.mark.parametrize("build", [None, 17])
def test_frame_without_actual_build_does_not_qualify_for_feedback_gate(build: int | None) -> None:
    trial = modern_sample()
    script = next(row for row in trial["trace"]["events"] if row.get("message") == 3)
    script["build"] = build
    assert message_feedback(trial, 120, 124)["status"] == "missing"


def test_unresolved_earlier_click_cannot_be_attributed_to_later_click_with_same_callback() -> None:
    trial = modern_sample()
    trial["input_callbacks"] = [[{"name": "host.commit"}], [{"name": "host.commit"}]]
    trial["callbacks"] = callback_delays(trial, [{"name": "host.commit", "at_ms": 126}])
    assert [(row["status"], row["delay_ms"]) for row in trial["callbacks"]] == [("missing", None), ("ambiguous", None)]
    trial["feedback"] = message_feedback(trial, 120, 124)
    trial["input_delay_coverage"] = "incomplete"
    group = summarize({"trials": [trial]})["open/enter"]
    assert group["accepted"] == 1
    assert group["input_delay_gate_available"] is False
    assert group["callbacks"][2]["missing"] == 1


def test_input_delay_window_ends_at_the_matching_frame() -> None:
    trial = modern_sample()
    trial["window_until_feedback"] = True
    trial["feedback"] = message_feedback(trial, 120, 124)
    callback = {"name": "host.commit", "at_ms": 171, "ms": 0}
    assert callback_delays(trial, [callback])[-1]["status"] == "missing"
    assert callback_delays(trial, [{**callback, "at_ms": 169}])[-1]["delay_ms"] == 49


def test_next_pointer_move_cannot_be_the_previous_clicks_callback() -> None:
    trial = modern_sample()
    observer = {"name": "host.selection", "at_ms": 119, "ms": 0}
    assert callback_delays(trial, [observer])[0]["status"] == "missing"


def test_delayed_move_callback_is_ambiguous_even_after_its_click_has_posted() -> None:
    trial = modern_sample()
    trial["input_callbacks"][1] = [{"name": "host.tool_state", "state": 2}]
    callback = {"name": "host.tool_state", "at_ms": 121, "ms": 0, "state": 2}
    assert callback_delays(trial, [callback])[-1]["status"] == "ambiguous"


@pytest.mark.parametrize("commit_choice", [{"name": "host.commit"}, {"tool": "Line"}])
def test_delayed_move_callback_does_not_mask_the_click_commit(commit_choice: dict[str, str]) -> None:
    trial = modern_sample()
    trial["input_callbacks"][1] = [{"name": "host.tool_state", "state": 2}, commit_choice]
    move = {"name": "host.tool_state", "at_ms": 121, "ms": 0, "state": 2, "tool": "Line"}
    commit = {"name": "host.commit", "at_ms": 126, "ms": 0, "tool": "Line"}

    result = callback_delays(trial, [move, commit])[-1]
    assert (result["status"], result["delay_ms"]) == ("attributed", 6)


def test_timer_comparison_covers_the_same_window_in_visible_and_closed_trials() -> None:
    trial = modern_sample()
    trial["trace"]["stop_ms"] = 250
    trial["trace"]["events"] = [row for row in trial["trace"]["events"] if row["name"] != "host.timer_gap"] + [
        {"name": "host.timer_gap", "at_ms": start, "ms": duration}
        for start, duration in [(100, 25), (125, 25), (150, 25), (175, 60)]
    ]
    trial["feedback_cutoff_ms"] = 230
    trial["window_until_feedback"] = True
    trial["feedback"] = message_feedback(trial, 120, 124)
    visible = trial_metrics(trial)
    closed = trial_metrics({**trial, "feedback": {"status": "not_expected"}})
    assert visible["largest_timer_gap_ms"] == closed["largest_timer_gap_ms"] == 60
    assert visible["largest_timer_gap_through_feedback_ms"] == 25


def test_matched_native_edit_gate_excludes_common_stalls_after_acknowledgement() -> None:
    opened = modern_sample()
    opened["feedback_cutoff_ms"] = 500
    opened["window_until_feedback"] = True
    opened["feedback"] = {"status": "acknowledged", "acknowledged_ms": 320}

    def timer_trace(intervals: list[tuple[int, int]]) -> dict[str, Any]:
        return {
            "start_ms": 100,
            "stop_ms": 620,
            "events": [{"name": "host.timer_gap", "at_ms": at, "ms": gap} for at, gap in intervals],
        }

    opened["trace"] = timer_trace([(100, 200), (300, 25), (325, 275)])
    reference = {**opened, "trace": timer_trace([(at, 25) for at in range(100, 325, 25)] + [(325, 275)])}
    matched = match_edit_windows([opened], [reference])
    assert matched["gate_available"] is True
    assert matched["p95_open_minus_closed_ms"] == 175
    assert match_edit_windows([opened, opened], [reference])["gate_available"] is False


@pytest.mark.parametrize("same_label", [False, True])
def test_native_edit_gate_requires_a_single_closed_block(same_label: bool) -> None:
    opened = {**modern_sample(), "visibility": "visible", "window_until_feedback": True}
    opened["feedback"] = message_feedback(opened, 120, 124)
    first: dict[str, Any] = {
        **opened,
        "condition": "closed",
        "visibility": "closed",
        "feedback": {"status": "not_expected"},
    }
    second = {**first, "condition": "closed" if same_label else "closed repeat"}
    second["trace"] = {**first["trace"], "events": [{"name": "host.timer_gap", "at_ms": 100, "ms": 100}]}
    result: dict[str, Any] = {"trials": [opened, first, second]}
    if same_label:
        result["specification"] = {"blocks": [{"visibility": "closed"}, {"visibility": "closed"}]}

    comparison = summarize(result)["open/enter"]["native_edit_comparison"]
    assert comparison["gate_available"] is False
    assert comparison["reason"] == "multiple_closed_blocks"
    assert comparison["p95_open_minus_closed_ms"] is None


def test_formal_summary_requires_a_completed_and_unchanged_receipt() -> None:
    run = {"formal": True, "status": "running", "trials": [sample()]}
    with pytest.raises(BenchmarkRefused, match="verified provenance"):
        summarize(run)
    assert summarize(run, exploratory=True)["status"] == "exploratory"
    valid = {**run, "status": "completed", "fixture_unchanged": True, "controller_unchanged": True}
    assert summarize(valid)["open/enter"]["accepted"] == 1
    with pytest.raises(BenchmarkRefused, match="verified provenance"):
        summarize({**valid, "fixture_unchanged": False})


def test_formal_visible_trials_require_expectations_or_explicit_opt_out() -> None:
    with pytest.raises(BenchmarkRefused, match="explicit panel expectations"):
        require_panel_assertions({}, "visible", [], package_verified=True)
    require_panel_assertions({"panel_feedback": "skip"}, "visible", [], package_verified=True)
    require_panel_assertions({}, "visible", [[["edit_path"], []]], package_verified=True)
    require_panel_assertions({}, "hidden", [], package_verified=True)


def test_warm_process_and_open_page_must_prove_expected_sources() -> None:
    hashes = {"interaction_probe.rb": "expected Ruby", "interaction_probe.js": "expected JS"}
    state = {"sources": hashes, "dialog_open": True, "page_sha256": hashes["interaction_probe.js"]}
    check_probe_sources(state, hashes, check_page=True)
    with pytest.raises(BenchmarkRefused, match="Restart SketchUp"):
        check_probe_sources({**state, "sources": {**hashes, "interaction_probe.rb": "stale"}}, hashes, check_page=True)
    with pytest.raises(BenchmarkRefused, match="Reopen the panel"):
        check_probe_sources({**state, "page_sha256": None}, hashes, check_page=True)
    check_probe_sources({**state, "dialog_open": False, "page_sha256": None}, hashes, check_page=True)


def test_closed_condition_requires_actual_dialog_to_be_closed() -> None:
    hashes = {"interaction_probe.rb": "Ruby", "interaction_probe.js": "JS"}
    state = {"sources": hashes, "dialog_open": True, "page_sha256": hashes["interaction_probe.js"]}
    with pytest.raises(BenchmarkRefused, match="differs from the declared"):
        check_dialog_condition(state, hashes, "closed")
    check_dialog_condition({**state, "dialog_open": False}, hashes, "closed")


@pytest.mark.parametrize(("expected", "actual"), [("visible", "hidden"), ("hidden", "visible")])
def test_chromium_visibility_cannot_contradict_the_native_window_check(expected: str, actual: str) -> None:
    assert chromium_matches_condition([], expected)
    assert not chromium_matches_condition([{"name": "web.receive", "visibility": actual}], expected)


def test_driver_failure_details_are_written_only_to_private_receipt(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    private = tmp_path / "_private" / "host"
    private.mkdir(parents=True)
    output = private / "run.json"
    spec = private / "spec.json"
    spec.write_text("{}")
    monkeypatch.setattr(interaction_benchmark, "__file__", str(tmp_path / "tools/hostkit/interaction_benchmark.py"))

    def fail(*args: Any) -> None:
        raise RuntimeError("private model readback")

    monkeypatch.setattr(interaction_benchmark, "collect", fail)
    with pytest.raises(SystemExit, match="See the private run record") as raised:
        interaction_benchmark.run(argparse.Namespace(output=output, spec=spec, rbz=None))
    assert "private model readback" not in str(raised.value)
    assert json.loads(output.read_text())["failure"] == "private model readback"
    assert stat.S_IMODE(output.stat().st_mode) == 0o600
