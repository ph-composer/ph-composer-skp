"""Run or summarize private, repeatable SketchUp interaction traces. See INTERACTION_PERFORMANCE.md."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import platform
import statistics
import subprocess
import time
from collections import Counter, defaultdict
from itertools import pairwise
from pathlib import Path
from typing import Any
from zipfile import ZipFile

from acceptance_run import installed_package
from host_bridge import DEFAULT_VERSION, evaluate, read_state
from host_diagnostics import ruby_string

PROBE = Path(__file__).with_name("interaction_probe.rb")
PROBE_NAME = "PhComposerInteractionProbe"
CONTROLLER_SOURCES = (Path(__file__), PROBE, PROBE.with_suffix(".js"), PROBE.with_name("native_pointer.swift"))
HOST_CALLBACKS = {
    "host.selection",
    "host.edit_path",
    "host.tags",
    "host.commit",
    "host.undo",
    "host.redo",
    "host.tool",
    "host.tool_state",
}
CLICK_CALLBACKS = {"host.commit", "host.undo", "host.redo"}
RUBY_WORK_SPANS = HOST_CALLBACKS | {
    "colour_by.draw",
    "colour_by.readouts",
    "colour_by.rebuild",
    "panel.command",
    "panel.encode",
    "panel.script",
    "panel.snapshot",
    "panel.snapshot.turn",
    "session.refresh",
    "snapshot.build",
    "snapshot.section",
}


class BenchmarkRefused(ValueError):
    """A runner-authored message safe to show outside the private receipt."""


def osascript(source: str) -> None:
    result = subprocess.run(["osascript", "-e", source], capture_output=True, text=True, timeout=15, check=False)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "System Events failed.")


def source_hashes() -> dict[str, str]:
    return {source.name: hashlib.sha256(source.read_bytes()).hexdigest() for source in CONTROLLER_SOURCES}


def check_probe_sources(actual: dict[str, Any] | None, expected: dict[str, str], *, check_page: bool) -> None:
    sources = {path.name: expected[path.name] for path in (PROBE, PROBE.with_suffix(".js"))}
    if not actual or actual["sources"] != sources:
        raise BenchmarkRefused("The host loaded different interaction probe sources. Restart SketchUp and retry.")
    if check_page and actual["dialog_open"] and actual["page_sha256"] != sources[PROBE.with_suffix(".js").name]:
        raise BenchmarkRefused(
            "The open dialog did not acknowledge the expected interaction probe. Reopen the panel and retry."
        )


def percentile(values: list[float], quantile: float) -> float | None:
    if not values:
        return None
    return round(sorted(values)[math.ceil(len(values) * quantile) - 1], 1)


def distribution(values: list[float]) -> dict[str, float | int | None]:
    return {
        "n": len(values),
        "p50": round(statistics.median(values), 1) if values else None,
        "p95": percentile(values, 0.95),
        "max": round(max(values), 1) if values else None,
    }


def action_window(trial: dict[str, Any]) -> tuple[float, float, float]:
    posts = trial.get("posts")
    marks = [row["at_ms"] for row in posts] if posts is not None else trial["input_ms"]
    start, stop = trial["trace"]["start_ms"], trial["trace"]["stop_ms"]
    if not marks:
        raise ValueError("The action did not report a timestamp.")
    if (
        not all(math.isfinite(mark) for mark in marks)
        or marks != sorted(marks)
        or not start <= marks[0] <= marks[-1] <= stop
    ):
        raise ValueError("The action timestamps do not share the host monotonic clock.")
    if posts:
        clicks = [row for row in posts if row["event"] in ("down", "up")]
        if clicks:
            expected = [(input_id, event) for input_id in range(1, len(clicks) // 2 + 1) for event in ("down", "up")]
            if [(row["input"], row["event"]) for row in clicks] != expected:
                raise ValueError("Native click timestamps must include each ordered down/up pair.")
            # The second down can trigger handling before the second up is posted.
            return marks[0], clicks[-2]["at_ms"], clicks[-1]["at_ms"]
    return marks[0], marks[0], marks[-1]


def message_feedback(trial: dict[str, Any], decisive_start: float, decisive: float) -> dict[str, Any]:
    events = trial["trace"]["events"]
    cutoff = trial["feedback_cutoff_ms"]
    scripts = {row["message"]: row for row in events if row["name"] == "panel.script" and not row.get("failed")}
    builds = {row["build"]: row for row in events if row["name"] == "snapshot.build"}
    receives = {row["message"]: row for row in events if row["name"] == "web.receive"}
    expected = trial["visibility"] == "visible" and trial["panel_asserted"]
    result = {"status": "not_expected", "cutoff_ms": cutoff}
    if not expected:
        return result
    if trial.get("panel_feedback") == "repaint":
        repaints = {row["repaint"]: row for row in events if row["name"] == "web.repaint"}
        matched = [
            frame
            for frame in events
            if frame["name"] == "web.repaint_frame"
            and (repaint := repaints.get(frame["repaint"]))
            and decisive_start <= repaint["at_ms"] <= frame["at_ms"]
            and visible_match(repaint)
            and visible_match(frame)
        ]
        return frame_feedback(matched, cutoff, decisive, "repaint")
    matched = []
    for frame in events:
        if frame["name"] != "web.frame":
            continue
        message = frame["message"]
        script = scripts.get(message)
        receive = receives.get(message)
        if not script or not receive:
            continue
        build = builds.get(script["build"])
        if not build or build.get("failed") or script["message_type"] not in ("full", "partial"):
            continue
        if not decisive_start <= build["at_ms"] <= script["at_ms"] <= receive["at_ms"] <= frame["at_ms"]:
            continue
        if visible_match(receive) and visible_match(frame):
            matched.append(frame)

    return frame_feedback(matched, cutoff, decisive, "message")


def visible_match(event: dict[str, Any]) -> bool:
    return event["disposition"] == "applied" and event["visibility"] == "visible" and event["matched"]


def frame_feedback(matched: list[dict[str, Any]], cutoff: float, decisive: float, correlation: str) -> dict[str, Any]:
    result: dict[str, Any] = {"cutoff_ms": cutoff}
    if matched:
        first = min(matched, key=lambda row: row["at_ms"])
        result.update(
            {correlation: first[correlation], "acknowledged_ms": first["at_ms"], "actual_ms": first["at_ms"] - decisive}
        )
        if first["at_ms"] <= cutoff:
            return {**result, "status": "acknowledged", "sample_ms": result["actual_ms"]}
    # Use a visible timeout penalty in the same denominator. A late acknowledgement keeps its actual time separately.
    return {**result, "status": "late" if matched else "missing", "sample_ms": max(151.0, cutoff - decisive)}


def command_feedback(trial: dict[str, Any], decisive_start: float, decisive: float) -> dict[str, Any]:
    outcome = trial.get("panel_command_outcome")
    if outcome is None:
        return {"status": "not_expected"}
    events = trial["trace"]["events"]
    commands = {row["request"]: row for row in events if row["name"] == "panel.command"}
    scripts = {
        row["message"]: row
        for row in events
        if row["name"] == "panel.script"
        and row["message_type"] == "result"
        and row.get("outcome") == outcome
        and not row.get("failed")
    }
    results = []
    for event in events:
        if (
            event["name"] != "web.command_result"
            or event["visibility"] != "visible"
            or event["disposition"] != "applied"
        ):
            continue
        script = scripts.get(event["message"])
        command = commands.get(script.get("request")) if script else None
        if command and script and decisive_start <= command["at_ms"] <= script["at_ms"] <= event["at_ms"]:
            results.append(event)
    if not results:
        return {"status": "missing", "outcome": outcome}
    first = min(results, key=lambda row: row["at_ms"])
    return {
        "status": "received" if first["at_ms"] <= trial["feedback_cutoff_ms"] else "late",
        "outcome": outcome,
        "message": first["message"],
        "actual_ms": first["at_ms"] - decisive,
    }


def matches_callback(event: dict[str, Any], choices: list[dict[str, Any]]) -> bool:
    return any(all(event.get(key) == value for key, value in choice.items()) for choice in choices)


def observation_end(trial: dict[str, Any], last_post: float) -> float:
    if "feedback_cutoff_ms" not in trial:  # Earlier exploratory capture.
        return trial["trace"]["stop_ms"]
    feedback = trial.get("feedback", {})
    if trial.get("window_until_feedback") and feedback.get("status") == "acknowledged":
        return max(last_post, feedback["acknowledged_ms"])
    return trial["feedback_cutoff_ms"]


def callback_delays(trial: dict[str, Any], observers: list[dict[str, Any]]) -> list[dict[str, Any]]:
    checks = trial.get("input_callbacks", [])
    if not checks:
        return []
    posts = [row for row in trial["posts"] if row["event"] == "down"]
    if len(checks) != len(posts):
        raise ValueError("Each native click needs a corresponding input_callbacks entry.")
    stop = observation_end(trial, action_window(trial)[2])
    input_starts: dict[int, float] = {}
    moved_inputs = set()
    for post in trial["posts"]:
        input_starts.setdefault(post["input"], post["at_ms"])
        if post["event"] == "move":
            moved_inputs.add(post["input"])
    records = []
    unresolved: list[dict[str, Any]] = []
    for post, choices in zip(posts, checks, strict=True):
        input_id = post["input"]
        record = {"input": input_id, "posted_ms": post["at_ms"], "received_ms": None, "delay_ms": None}
        if choices is None:
            if input_id > 1:
                records.append({**record, "status": "unobserved"})
            continue
        # The next pointer move can elicit a callback before the next down is posted.
        deadline = min(stop, input_starts.get(input_id + 1, stop))
        matching = [
            row for row in observers if post["at_ms"] <= row["at_ms"] < deadline and matches_callback(row, choices)
        ]
        candidates = matching
        if input_id in moved_inputs:
            # A tool-state callback can come from the pointer move even after button-down.
            candidates = [row for row in matching if row["name"] in CLICK_CALLBACKS]
            choices = [
                {**choice, "name": callback}
                for choice in choices
                for callback in CLICK_CALLBACKS
                if choice.get("name", callback) == callback
            ]
        if len(candidates) == 1 and not matches_callback(candidates[0], unresolved):
            received = candidates[0]["at_ms"]
            record.update(status="attributed", received_ms=received, delay_ms=received - post["at_ms"])
        else:
            unresolved.extend(choices)
            record["status"] = "ambiguous" if matching else "missing"
        records.append(record)
    return records


def timer_intervals(capture: dict[str, Any], first: float, stop: float) -> list[tuple[float, float, float]]:
    gaps = [
        (row["at_ms"], row["at_ms"] + row["ms"], row["ms"])
        for row in capture["events"]
        if row["name"] == "host.timer_gap" and row["at_ms"] <= stop and row["at_ms"] + row["ms"] >= first
    ]
    if not (
        gaps
        and capture["start_ms"] <= gaps[0][0] <= first <= stop <= gaps[-1][1] <= capture["stop_ms"]
        and all(start < end for start, end, _ in gaps)
        and all(abs(before[1] - after[0]) <= 0.000001 for before, after in pairwise(gaps))
    ):
        raise ValueError("The capture lacks continuous host timer coverage for the observation window.")
    return gaps


def measured_gaps(capture: dict[str, Any], first: float, stop: float) -> list[float]:
    return [duration for _, _, duration in timer_intervals(capture, first, stop)]


def timer_time_lost(intervals: list[tuple[float, float, float]], first: float, stop: float, tick_ms: float) -> float:
    """Count only the delayed portion of each timer interval inside the observation window."""
    return sum(max(0, min(end, stop) - max(first, start + tick_ms + 2)) for start, end, _ in intervals)


def observed_ruby_work(events: list[dict[str, Any]], first: float, stop: float) -> float:
    """Union timed Ruby intervals so nested callbacks and publication work count once."""
    intervals = sorted(
        (max(first, event["at_ms"]), min(stop, event["at_ms"] + event["ms"]))
        for event in events
        if event["name"] in RUBY_WORK_SPANS
        and event.get("timing") != "elapsed"
        and not (event["name"] == "panel.snapshot" and "script_at_ms" in event)
        and not (event["name"] == "snapshot.build" and "wall_ms" in event)
    )
    total = 0.0
    covered_until = first
    for start, finish in intervals:
        total += max(0.0, finish - max(start, covered_until))
        covered_until = max(covered_until, finish)
    return total


def trial_metrics(trial: dict[str, Any]) -> dict[str, float]:
    first, _, last = action_window(trial)
    events = trial["trace"]["events"]
    if trial["trace"].get("dropped", 0):
        raise ValueError("The capture dropped events.")
    stop = trial.get("feedback_cutoff_ms", trial["trace"]["stop_ms"])

    trace = [
        event
        for event in events
        if event["at_ms"] <= stop
        and (event["at_ms"] >= first or (event["name"] == "host.timer_gap" and event["at_ms"] + event["ms"] >= first))
    ]
    snapshots = [event for event in trace if event["name"] == "panel.snapshot" and "script_at_ms" not in event]
    grouped_snapshots = sum(
        row["name"] == "panel.snapshot" and first <= row.get("script_at_ms", -1) <= stop for row in events
    )
    incomplete = {"snapshot.discarded", "snapshot.incomplete"}
    turns = [event for event in events if event["name"] == "panel.snapshot.turn"]
    timed_builds = {event["build"] for event in turns}
    discarded_builds = {event.get("build") for event in events if event["name"] in incomplete}
    turn_work = [
        (event["build"], max(0, min(stop, event["at_ms"] + event["ms"]) - max(first, event["at_ms"])))
        for event in turns
    ]
    discarded_turn_work = sum(ms for build, ms in turn_work if build in discarded_builds)
    discarded_work = sum(
        event["ms"] for event in trace if event["name"] in incomplete and event.get("build") not in timed_builds
    )
    gaps = (
        measured_gaps(trial["trace"], first, stop)
        if "feedback_cutoff_ms" in trial
        else [event["ms"] for event in trace if event["name"] == "host.timer_gap"]
    )
    observers = [event for event in trace if event["name"] in HOST_CALLBACKS]
    metrics = {
        "snapshots": len(snapshots) + grouped_snapshots,
        "largest_timer_gap_ms": max(gaps, default=0),
        "snapshot_work_ms": sum(event["ms"] for event in snapshots) + discarded_work + sum(ms for _, ms in turn_work),
        "discarded_snapshot_work_ms": discarded_work + discarded_turn_work,
        "observed_ruby_work_ms": observed_ruby_work(events, first, stop),
        "discarded_builds": sum(
            event["name"] == "snapshot.discarded" and first <= event["at_ms"] + event.get("wall_ms", 0) <= stop
            for event in events
        ),
    }
    if observers:
        end = max(event["at_ms"] + event["ms"] for event in observers)
        metrics["first_input_to_last_host_callback_ms"] = end - first
    for stage in ("web.receive", "web.frame"):
        samples = [event for event in trace if event["name"] == stage]
        metrics[stage + "_count"] = len(samples)
        if samples:
            metrics[stage + "_last_report_after_final_input_ms"] = max(event["at_ms"] for event in samples) - last
    if "feedback_cutoff_ms" in trial:
        scripts = {
            row["message"]: row
            for row in trace
            if row["name"] == "panel.script" and row["message_type"] in ("full", "partial")
        }
        receives = {row["message"]: row for row in trace if row["name"] == "web.receive"}
        frames = {row["message"]: row for row in trace if row["name"] == "web.frame"}
        metrics.update(
            {
                "full_messages": sum(row["message_type"] == "full" for row in scripts.values()),
                "partial_messages": sum(row["message_type"] == "partial" for row in scripts.values()),
                "messages_without_receive": len(scripts.keys() - receives.keys()),
                "unmatched_frames": len(frames.keys() - (scripts.keys() & receives.keys())),
                "obsolete_receives": sum(row["disposition"] == "obsolete" for row in receives.values()),
                "failed_receives": sum(row["disposition"] in ("failed", "render_failed") for row in receives.values()),
                "superseded_frames": sum(row["disposition"] == "superseded" for row in frames.values()),
                "script_bytes": sum(row["bytes"] for row in scripts.values()),
                "section_calls": sum(row["name"] == "snapshot.section" for row in trace),
                "failed_sections": sum(
                    status == "failed" for row in scripts.values() for status in row.get("sections", {}).values()
                ),
                "handler_runs": sum(row["name"] == "query.handler" for row in trace),
                "inventory_handler_runs": sum(row["name"] == "query.handler" and row["inventory"] for row in trace),
            }
        )
        if "sample_ms" in trial["feedback"]:
            metrics["final_state_feedback_ms"] = trial["feedback"]["sample_ms"]
        if trial["feedback"]["status"] == "acknowledged":
            metrics["last_input_to_current_frame_ms"] = trial["feedback"]["actual_ms"]
        if trial.get("command_result", {}).get("status") == "received":
            metrics["last_input_to_command_result_ms"] = trial["command_result"]["actual_ms"]
        tick_ms = trial["trace"].get("tick_ms")
        if tick_ms and stop > first:
            end = stop
            acknowledged = trial["feedback"]["status"] == "acknowledged"
            if acknowledged:
                end = max(last, trial["feedback"]["acknowledged_ms"])
            if end > first:
                intervals = timer_intervals(trial["trace"], first, end)
                lost = timer_time_lost(intervals, first, end, tick_ms)
                metrics["timer_time_lost_ms"] = lost
                metrics["timer_time_lost_percent"] = 100 * lost / (end - first)
        if trial.get("window_until_feedback") and trial["feedback"]["status"] == "acknowledged":
            metrics["largest_timer_gap_through_feedback_ms"] = max(
                measured_gaps(trial["trace"], first, observation_end(trial, last))
            )
    return metrics


def match_edit_windows(visible: list[dict[str, Any]], closed: list[dict[str, Any]]) -> dict[str, Any]:
    """Use each visible frame's first-input-to-ack duration in both paired trials."""
    open_gaps = []
    closed_gaps = []
    for opened, reference in zip(visible, closed, strict=False):
        if opened["feedback"]["status"] != "acknowledged":
            continue
        first, _, last = action_window(opened)
        end = observation_end(opened, last)
        reference_first, _, reference_last = action_window(reference)
        reference_end = reference_first + (end - first)
        if not reference_last <= reference_end <= reference["feedback_cutoff_ms"]:
            continue
        open_gaps.append(max(measured_gaps(opened["trace"], first, end)))
        closed_gaps.append(max(measured_gaps(reference["trace"], reference_first, reference_end)))
    enough = len(open_gaps) == len(visible) and bool(visible)
    open_p95 = percentile(open_gaps, 0.95)
    closed_p95 = percentile(closed_gaps, 0.95)
    return {
        "matched": len(open_gaps),
        "visible_valid_trials": len(visible),
        "closed_valid_trials": len(closed),
        "gate_available": enough,
        "visible_gap_ms": distribution(open_gaps),
        "matched_closed_gap_ms": distribution(closed_gaps),
        "p95_open_minus_closed_ms": (
            round(open_p95 - closed_p95, 1) if enough and open_p95 is not None and closed_p95 is not None else None
        ),
    }


def summarize(result: dict[str, Any], *, exploratory: bool = False) -> dict[str, Any]:
    formal = result.get("formal") or result.get("installed_package") is not None
    if (
        formal
        and not exploratory
        and not (
            result.get("status") == "completed"
            and result.get("fixture_unchanged") is True
            and result.get("controller_unchanged") is True
            and not result.get("failure")
        )
    ):
        raise BenchmarkRefused(
            "The formal run did not complete with verified provenance. Use --exploratory to inspect it."
        )
    groups: dict[str, list[dict[str, Any]]] = defaultdict(list)
    closed_edits: dict[str, dict[str, list[dict[str, Any]]]] = defaultdict(lambda: defaultdict(list))
    blocks = result.get("specification", {}).get("blocks", [])
    multiple_closed_blocks = sum(block.get("visibility") == "closed" for block in blocks) > 1
    for trial in result["trials"]:
        groups[f"{trial['condition']}/{trial['scenario']}"].append(trial)
        if trial.get("window_until_feedback") and trial.get("visibility") == "closed":
            reference = closed_edits[trial["scenario"]][trial["condition"]]
            if trial["accepted"]:
                reference.append(trial)

    summary = {}
    for group, trials in sorted(groups.items()):
        accepted = [trial for trial in trials if trial["accepted"]]
        per_trial: dict[str, list[float]] = defaultdict(list)
        per_span: dict[str, list[float]] = defaultdict(list)
        page_spans: dict[str, dict[str, list[float]]] = defaultdict(lambda: defaultdict(list))
        per_callback: dict[int, list[float]] = defaultdict(list)
        callback_missing: Counter[int] = Counter()
        callback_coverage: Counter[str] = Counter()
        feedback: Counter[str] = Counter()
        command_results: Counter[str] = Counter()
        per_query: dict[str, list[float]] = defaultdict(list)
        for trial in accepted:
            for name, value in trial_metrics(trial).items():
                per_trial[name].append(value)
            if "feedback" in trial:
                feedback[trial["feedback"]["status"]] += 1
            if trial.get("command_result", {}).get("status") not in (None, "not_expected"):
                command_results[trial["command_result"]["status"]] += 1
            if "input_delay_coverage" in trial:
                callback_coverage[trial["input_delay_coverage"]] += 1
            for callback in trial.get("callbacks", []):
                if callback["delay_ms"] is None:
                    callback_missing[callback["input"]] += 1
                else:
                    per_callback[callback["input"]].append(callback["delay_ms"])
            handler_runs: Counter[tuple[str, int, int]] = Counter()
            events = trial["trace"]["events"]
            message_types = {
                event["message"]: event.get("message_type")
                for event in events
                if event["name"] == "panel.script" and "message" in event
            }
            for event in events:
                if event["name"] == "panel.script":
                    per_span["panel.script.bytes"].append(event["bytes"])
                    if event.get("ms"):
                        per_span["panel.script"].append(event["ms"])
                        if kind := event.get("message_type"):
                            per_span[f"panel.script.{kind}.ms"].append(event["ms"])
                elif event["name"] != "host.timer_gap":
                    name = event["name"]
                    if event.get("timing") == "elapsed":
                        name += ".elapsed"
                    per_span[name].append(event["ms"])
                if event["name"] == "query.handler":
                    handler_runs[event["query"], event["build"], event["params_id"]] += 1
                attribution = page_attribution(event, message_types)
                if attribution:
                    kind, name = attribution
                    page_spans[kind][name].append(event["ms"])
            for (query, _, _), count in handler_runs.items():
                per_query[query].append(count)
        summary[group] = {
            "accepted": len(accepted),
            "attempted": len(trials),
            "rejected": len(trials) - len(accepted),
            "feedback": dict(feedback),
            "command_results": dict(command_results),
            "input_delay_coverage": dict(callback_coverage),
            "input_delay_gate_available": bool(callback_coverage) and set(callback_coverage) == {"complete"},
            "callbacks": {
                input_id: {**distribution(per_callback[input_id]), "missing": callback_missing[input_id]}
                for input_id in sorted(per_callback.keys() | callback_missing.keys())
            },
            "handler_runs_per_build_and_params": {
                name: distribution(values) for name, values in sorted(per_query.items())
            },
            "per_trial": {name: distribution(values) for name, values in sorted(per_trial.items())},
            "per_span": {name: distribution(values) for name, values in sorted(per_span.items())},
            "page_spans_ms": {
                kind: {name: distribution(values) for name, values in sorted(spans.items())}
                for kind, spans in sorted(page_spans.items())
            },
        }
        if trials[0].get("window_until_feedback") and trials[0].get("visibility") == "visible":
            controls = closed_edits[trials[0]["scenario"]]
            ambiguous = multiple_closed_blocks or len(controls) > 1
            reference = [] if ambiguous else next(iter(controls.values()), [])
            comparison = match_edit_windows(accepted, reference)
            if ambiguous:
                comparison["reason"] = "multiple_closed_blocks"
            summary[group]["native_edit_comparison"] = comparison
    return {"status": "exploratory", "groups": summary} if exploratory else summary


def page_attribution(event: dict[str, Any], message_types: dict[int, str | None]) -> tuple[str, str] | None:
    kind = "local" if "repaint" in event else message_types.get(event.get("message"))
    if kind not in ("full", "partial", "local"):
        return None
    if event["name"] == "web.phase":
        return kind, event["phase"]
    if event["name"] == "web.section":
        return kind, "section." + event["section"]
    if event["name"] in ("web.receive", "web.repaint"):
        return kind, event["name"].removeprefix("web.")
    return None


def write_result(path: Path, result: dict[str, Any]) -> None:
    temporary = path.with_suffix(".tmp")
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as stream:
        json.dump(result, stream, indent=2)
        stream.write("\n")
    temporary.replace(path)


def model_guard(path: Path, code: str) -> str:
    return (
        "raise 'Interaction benchmark Model changed' unless Sketchup.active_model&.path == "
        f"{ruby_string(str(path))}\n{code}"
    )


def native_action(pointer: Path, pid: int, action: list[str]) -> list[dict[str, Any]]:
    process = subprocess.run([str(pointer), str(pid), *action], check=True, capture_output=True, timeout=15)
    posts = json.loads(process.stdout)
    if not isinstance(posts, list) or not all(isinstance(row, dict) for row in posts):
        raise ValueError("Recompile native_pointer.swift to obtain named native input marks.")
    return posts


def perform_action(
    scenario: dict[str, Any], pointer: Path, pid: int, version: str, model: Path
) -> list[dict[str, Any]]:
    if "native" in scenario:
        return native_action(pointer, pid, scenario["native"])
    # For non-pointer workflows, timestamp immediately before the actual Ruby or AX action.
    if "ruby" in scenario:
        source = model_guard(model, scenario["ruby"])
        before = evaluate(version, f"mark = {PROBE_NAME}.capture.now\nbegin\n{source}\nend\nmark", 30)
    else:
        before = time.clock_gettime_ns(time.CLOCK_MONOTONIC) / 1_000_000
        osascript(scenario["applescript"])
    return [{"event": "dispatch", "input": 1, "at_ms": before}]


def panel_assertions(scenario: dict[str, Any], visibility: str | None, version: str, model: Path) -> list[list[Any]]:
    if visibility not in ("visible", "hidden"):
        return []
    checks = list(scenario.get("panel_expected", []))
    if code := scenario.get("panel_expected_ruby"):
        checks.extend(evaluate(version, model_guard(model, code), 30))
    if not all(
        isinstance(row, list)
        and len(row) == 2
        and isinstance(row[0], list)
        and row[0]
        and all(type(part) in (str, int) for part in row[0])
        for row in checks
    ):
        raise ValueError("panel_expected and panel_expected_ruby supply [path, expected] pairs.")
    return checks


def require_panel_assertions(
    scenario: dict[str, Any], visibility: str | None, checks: list[list[Any]], *, package_verified: bool
) -> None:
    mode = scenario.get("panel_feedback", "check")
    if mode not in ("check", "repaint", "skip") or (mode == "skip" and checks):
        raise BenchmarkRefused('Use "check" or "repaint" with expectations, or "skip" without them.')
    if scenario.get("panel_command_outcome") not in (None, "completed", "refused", "failed"):
        raise BenchmarkRefused("Use a supported panel command outcome.")
    if package_verified and visibility == "visible" and mode != "skip" and not checks:
        raise BenchmarkRefused(
            "A package-verified visible trial needs explicit panel expectations or an exploratory opt-out."
        )


def host_probe_identity(version: str, model: Path) -> dict[str, Any] | None:
    return evaluate(
        version, model_guard(model, f"{PROBE_NAME}.source_identity if {PROBE_NAME}.respond_to?(:source_identity)"), 30
    )


def check_dialog_condition(
    identity: dict[str, Any] | None,
    controller_hashes: dict[str, str],
    visibility: str | None,
) -> None:
    expected_open = {"closed": False, "visible": True, "hidden": True}.get(visibility)
    check_probe_sources(identity, controller_hashes, check_page=expected_open is True)
    if expected_open is not None and identity is not None and identity["dialog_open"] != expected_open:
        raise BenchmarkRefused("The live SketchUp dialog differs from the declared trial condition.")


def chromium_matches_condition(events: list[dict[str, Any]], visibility: str | None) -> bool:
    if visibility not in ("visible", "hidden"):
        return True
    return all(
        event["visibility"] == visibility
        for event in events
        if event["name"] in ("web.receive", "web.frame", "web.repaint", "web.repaint_frame", "web.command_result")
    )


def wait_for_timer_coverage(version: str, cutoff_ms: float) -> None:
    deadline = time.monotonic() + 1
    while (remaining := deadline - time.monotonic()) > 0:
        try:
            tick = evaluate(version, f"{PROBE_NAME}.capture.last_tick_ms", remaining)
        except TimeoutError:
            return
        if tick >= cutoff_ms:
            return
        time.sleep(min(0.025, max(0, deadline - time.monotonic())))


def run_trial(
    scenario: dict[str, Any],
    condition: dict[str, Any],
    pointer: Path,
    pid: int,
    version: str,
    model: Path,
    session: str,
    controller_hashes: dict[str, str],
    *,
    package_verified: bool,
) -> dict[str, Any]:
    evaluate(version, model_guard(model, scenario["prepare"]), 30)
    time.sleep(scenario.get("prepare_wait_s", 1.4))
    visibility = condition.get("visibility")
    expected_panel = panel_assertions(scenario, visibility, version, model)
    require_panel_assertions(scenario, visibility, expected_panel, package_verified=package_verified)
    open_from_closed = scenario.get("panel_initially_closed", False)
    if type(open_from_closed) is not bool or (open_from_closed and visibility != "visible"):
        raise BenchmarkRefused("Use panel_initially_closed for a scenario that opens into a visible block.")
    initial_visibility = "closed" if open_from_closed else visibility
    check_dialog_condition(host_probe_identity(version, model), controller_hashes, initial_visibility)
    native_check = condition.get("check_applescript")
    if native_check and not open_from_closed:
        osascript(native_check)
    probe_expectation = [["session"], session]
    criteria = [probe_expectation, *expected_panel] if expected_panel else None
    serialized = ruby_string(json.dumps(criteria))
    arm = evaluate(version, model_guard(model, f"{PROBE_NAME}.start(expected: JSON.parse({serialized}))"), 30)
    posts = []
    error = None
    observe_s = scenario.get("observe_s", 1.7)
    try:
        if visibility in ("visible", "hidden") and arm["web_needs_reopen"]:
            raise RuntimeError("Open the panel after installing the interaction probe.")
        posts = perform_action(scenario, pointer, pid, version, model)
        if not posts:
            raise ValueError("The action did not report a timestamp.")
        now_ms = time.clock_gettime_ns(time.CLOCK_MONOTONIC) / 1_000_000
        cutoff_ms = posts[-1]["at_ms"] + observe_s * 1_000
        remaining_s = (cutoff_ms - now_ms) / 1_000
        time.sleep(max(0, remaining_s + scenario.get("late_s", 0.25)))
        wait_for_timer_coverage(version, cutoff_ms)
    except (subprocess.SubprocessError, ValueError, RuntimeError) as failure:
        error = str(failure)
    finally:
        trace = evaluate(version, f"{PROBE_NAME}.stop", 30)
    try:
        observed, condition_observed, active_session = evaluate(
            version,
            model_guard(
                model,
                f"[begin\n{scenario['check']}\nend, begin\n{condition['check']}\nend, PhComposer::Sessions.current.id]",
            ),
            30,
        )
        if native_check:
            osascript(native_check)
        check_dialog_condition(host_probe_identity(version, model), controller_hashes, visibility)
    except (OSError, subprocess.SubprocessError, RuntimeError, ValueError) as failure:
        error = f"Host readback failed: {failure}"
        observed, condition_observed, active_session = None, None, None
    if error is None:
        if active_session != session:
            error = "The active fixture session changed."
        elif observed != scenario["expected"]:
            error = "The native action did not reach the expected state."
        elif condition_observed != condition["expected"]:
            error = "The panel condition changed during the trial."
        elif not chromium_matches_condition(trace["events"], visibility):
            error = "Chromium reported a different visibility than the verified native window condition."
    trial = {
        "condition": condition["name"],
        "scenario": scenario["name"],
        "posts": posts,
        "input_ms": [row["at_ms"] for row in posts],
        "observed": observed,
        "expected": scenario["expected"],
        "arm": arm,
        "visibility": visibility,
        "condition_observed": condition_observed,
        "panel_expected": expected_panel,
        "panel_asserted": bool(expected_panel),
        "panel_feedback": scenario.get("panel_feedback", "check"),
        "panel_command_outcome": scenario.get("panel_command_outcome"),
        "input_callbacks": scenario.get("input_callbacks", []),
        "window_until_feedback": scenario.get("window_until_feedback", False),
        "accepted": error is None,
        "error": error,
        "trace": trace,
    }
    if trial["accepted"]:
        try:
            first, decisive_start, decisive = action_window(trial)
            trial["feedback_cutoff_ms"] = decisive + observe_s * 1_000
            trial["feedback"] = message_feedback(trial, decisive_start, decisive)
            trial["command_result"] = command_feedback(trial, decisive_start, decisive)
            observers = sorted(
                (row for row in trace["events"] if row["at_ms"] >= first and row["name"] in HOST_CALLBACKS),
                key=lambda row: row["at_ms"],
            )
            trial["callbacks"] = callback_delays(trial, observers)
            gated_callbacks = [row for row in trial["callbacks"] if row["input"] > 1]
            trial["input_delay_coverage"] = (
                ("incomplete" if any(row["delay_ms"] is None for row in gated_callbacks) else "complete")
                if gated_callbacks
                else "not_configured"
            )
            trial_metrics(trial)
        except ValueError as failure:
            trial["accepted"] = False
            trial["error"] = str(failure)
    return trial


def provenance(args: argparse.Namespace, identity: dict[str, Any]) -> dict[str, Any] | None:
    if not args.rbz:
        if args.plugins:
            raise ValueError("--plugins requires --rbz.")
        return None
    plugins = args.plugins or Path.home() / f"Library/Application Support/SketchUp {args.version}/SketchUp/Plugins"
    package = installed_package(args.rbz, plugins)
    with ZipFile(args.rbz) as archive:
        build = json.loads(archive.read("ph_composer/build.json"))
    if not package["matches"] or build != identity["build"]:
        raise ValueError("The loaded build or installed extension does not match the supplied RBZ.")
    return package


def collect(args: argparse.Namespace, output: Path, private: Path, result: dict[str, Any]) -> None:
    specification = result["specification"]
    model = Path(specification["model"]).resolve(strict=True)
    if not model.is_relative_to(private):
        raise SystemExit("Use a disposable model copy under _private/host.")
    state = read_state(args.version)
    if state is None:
        raise SystemExit("Start the local SketchUp host bridge first.")
    pid = state["pid"]
    fixture_hash = hashlib.sha256(model.read_bytes()).hexdigest()
    if specification.get("fixture_sha256", fixture_hash) != fixture_hash:
        raise SystemExit("The open fixture's disk bytes differ from the specification.")
    identity = evaluate(
        args.version,
        model_guard(
            model,
            'PhComposerHost.state.merge("build" => PhComposer::BuildIdentity.recorded, '
            '"session" => PhComposer::Sessions.current.id)',
        ),
        30,
    )
    if identity["model"]["modified"]:
        raise SystemExit("Open a fresh copy of the specified fixture before the benchmark.")
    package = provenance(args, identity)
    if package and not (specification.get("fixture_sha256") and specification.get("controller")):
        raise SystemExit("A package-verified run requires fixture_sha256 and controller in the local specification.")
    if package and any(
        block.get("visibility") not in ("visible", "hidden", "closed") for block in specification["blocks"]
    ):
        raise SystemExit("Each package-verified block must name its visibility.")
    if package and any(
        not block.get("check_applescript") for block in specification["blocks"] if block["visibility"] != "closed"
    ):
        raise SystemExit("A package-verified open or minimized block needs a native window check in check_applescript.")
    controller_hashes = source_hashes()
    guarded = model_guard(
        model, f"require {ruby_string(str(PROBE))} unless defined?({PROBE_NAME}); {PROBE_NAME}.install; true"
    )
    evaluate(args.version, guarded, 30)
    loaded_probe = host_probe_identity(args.version, model)
    check_probe_sources(loaded_probe, controller_hashes, check_page=False)
    result.update(
        {
            "pid": pid,
            "host": identity,
            "machine": platform.machine(),
            "os_version": subprocess.check_output(["sw_vers", "-productVersion"], text=True).strip(),
            "installed_package": package,
            "controller_sources_sha256": controller_hashes,
            "host_probe": loaded_probe,
            "pointer_sha256": hashlib.sha256(args.pointer.read_bytes()).hexdigest(),
            "fixture_sha256": fixture_hash,
        }
    )
    write_result(output, result)
    for block_index, condition in enumerate(specification["blocks"], start=1):
        evaluate(args.version, model_guard(model, condition["prepare"]), 30)
        if condition.get("applescript"):
            osascript(condition["applescript"])
        time.sleep(condition.get("wait_s", 1.7))
        observed = evaluate(args.version, model_guard(model, condition["check"]), 30)
        if observed != condition["expected"]:
            result["block_failure"] = {
                "condition": condition["name"],
                "observed": observed,
                "expected": condition["expected"],
            }
            write_result(output, result)
            raise SystemExit("The block did not reach its expected panel state. See the private run record.")
        for scenario_index, scenario in enumerate(specification["scenarios"], start=1):
            valid = 0
            for attempt in range(1, condition.get("max_attempts", condition["repetitions"]) + 1):
                trial = run_trial(
                    scenario,
                    condition,
                    args.pointer.resolve(),
                    pid,
                    args.version,
                    model,
                    identity["session"],
                    controller_hashes,
                    package_verified=package is not None,
                )
                result["trials"].append(trial)
                write_result(output, result)
                status = trial["feedback"]["status"] if trial["accepted"] else "rejected"
                print(f"Block {block_index} scenario {scenario_index} attempt {attempt} {status}", flush=True)
                valid += trial["accepted"]
                if valid >= condition["repetitions"]:
                    break
    result["fixture_unchanged"] = hashlib.sha256(model.read_bytes()).hexdigest() == fixture_hash
    final_probe = host_probe_identity(args.version, model)
    result["host_probe_end"] = final_probe
    result["controller_unchanged"] = (
        source_hashes() == controller_hashes
        and hashlib.sha256(args.pointer.read_bytes()).hexdigest() == result["pointer_sha256"]
    )
    write_result(output, result)
    if not result["fixture_unchanged"]:
        raise RuntimeError("The fixture was saved during the benchmark.")
    if not result["controller_unchanged"]:
        raise RuntimeError("The controller source or executable changed during the benchmark.")
    check_probe_sources(final_probe, controller_hashes, check_page=False)
    if package is not None and provenance(args, identity) != package:
        raise RuntimeError("The installed extension or source RBZ changed during the benchmark.")
    result["status"] = "completed"
    write_result(output, result)


def run(args: argparse.Namespace) -> None:
    output = args.output.resolve()
    if output.exists() or output.with_suffix(".tmp").exists():
        raise SystemExit("Use a new output file for each run.")
    private = Path(__file__).resolve().parents[2] / "_private" / "host"
    if not output.is_relative_to(private):
        raise SystemExit("Write run traces under _private/host.")
    if not output.parent.is_dir():
        raise SystemExit("Create the private output directory before running the benchmark.")
    result: dict[str, Any] = {"schema": 2, "status": "running", "formal": args.rbz is not None, "trials": []}
    try:
        result["specification"] = json.loads(args.spec.read_text())
        collect(args, output, private, result)
    except (OSError, RuntimeError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as failure:
        result["status"] = "failed"
        result["failure"] = str(failure)
        try:
            write_result(output, result)
        except OSError:
            raise SystemExit("Benchmark stopped and its private run record could not be written.") from None
        if isinstance(failure, BenchmarkRefused):
            raise SystemExit(str(failure)) from None
        raise SystemExit("Benchmark stopped. See the private run record for details.") from None


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", default=DEFAULT_VERSION, help="default: %(default)s")
    subcommands = parser.add_subparsers(dest="command", required=True)
    capture = subcommands.add_parser("run")
    capture.add_argument("spec", type=Path)
    capture.add_argument("pointer", type=Path)
    capture.add_argument("output", type=Path)
    capture.add_argument("--rbz", type=Path, help="Verify the installed and running package against this archive.")
    capture.add_argument(
        "--plugins", type=Path, help="Override the default Plugins directory for package verification."
    )
    summary = subcommands.add_parser("summary")
    summary.add_argument("trace", type=Path)
    summary.add_argument(
        "--exploratory", action="store_true", help="Label statistics from an unfinished or failed run."
    )
    args = parser.parse_args()
    if args.command == "run":
        run(args)
    else:
        try:
            result = summarize(json.loads(args.trace.read_text()), exploratory=args.exploratory)
        except BenchmarkRefused as failure:
            raise SystemExit(str(failure)) from None
        print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
