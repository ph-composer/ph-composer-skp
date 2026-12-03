"""Run or summarize private, repeatable SketchUp interaction traces. See INTERACTION_PERFORMANCE.md."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import statistics
import subprocess
import time
from collections import defaultdict
from pathlib import Path
from typing import Any

from host_bridge import evaluate, read_state
from host_diagnostics import ruby_string

PROBE = Path(__file__).with_name("interaction_probe.rb")
PROBE_NAME = "PhComposerInteractionProbe"


def osascript(source: str) -> None:
    result = subprocess.run(["osascript", "-e", source], capture_output=True, text=True, timeout=15, check=False)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "System Events failed.")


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


def trial_metrics(trial: dict[str, Any]) -> dict[str, float]:
    marks = trial["input_ms"]
    if not marks:
        raise ValueError("The action did not report a timestamp.")
    first = marks[0]
    last = marks[-1]
    events = trial["trace"]["events"]
    start = trial["trace"]["start_ms"]
    stop = trial["trace"]["stop_ms"]
    if marks != sorted(marks) or not start <= first <= last <= stop:
        raise ValueError("The action timestamps do not share the host monotonic clock.")

    trace = [
        event
        for event in events
        if event["at_ms"] >= first or (event["name"] == "host.timer_gap" and event["at_ms"] + event["ms"] >= first)
    ]
    snapshots = [event for event in trace if event["name"] == "panel.snapshot"]
    gaps = [event["ms"] for event in trace if event["name"] == "host.timer_gap"]
    observers = [
        event for event in trace if event["name"] in ("host.selection", "host.edit_path", "host.tags", "host.commit")
    ]
    metrics = {
        "snapshots": len(snapshots),
        "largest_timer_gap_ms": max(gaps, default=0),
        "snapshot_work_ms": sum(event["ms"] for event in snapshots),
    }
    if observers:
        end = max(event["at_ms"] + event["ms"] for event in observers)
        metrics["first_input_to_last_host_callback_ms"] = end - first
    for stage in ("web.receive", "web.frame"):
        samples = [event for event in trace if event["name"] == stage]
        metrics[stage + "_count"] = len(samples)
        if samples:
            metrics[stage + "_last_report_after_final_input_ms"] = max(event["at_ms"] for event in samples) - last
    return metrics


def summarize(result: dict[str, Any]) -> dict[str, Any]:
    groups: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for trial in result["trials"]:
        groups[f"{trial['condition']}/{trial['scenario']}"].append(trial)

    summary = {}
    for group, trials in sorted(groups.items()):
        accepted = [trial for trial in trials if trial["accepted"]]
        per_trial: dict[str, list[float]] = defaultdict(list)
        per_span: dict[str, list[float]] = defaultdict(list)
        for trial in accepted:
            for name, value in trial_metrics(trial).items():
                per_trial[name].append(value)
            for event in trial["trace"]["events"]:
                if event["name"] == "panel.script":
                    per_span["panel.script.bytes"].append(event["bytes"])
                elif event["name"] != "host.timer_gap":
                    per_span[event["name"]].append(event["ms"])
        summary[group] = {
            "accepted": len(accepted),
            "attempted": len(trials),
            "per_trial": {name: distribution(values) for name, values in sorted(per_trial.items())},
            "per_span": {name: distribution(values) for name, values in sorted(per_span.items())},
        }
    return summary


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


def native_action(pointer: Path, pid: int, action: list[str]) -> list[float]:
    process = subprocess.run([str(pointer), str(pid), *action], check=True, capture_output=True, timeout=15)
    return json.loads(process.stdout)


def perform_action(scenario: dict[str, Any], pointer: Path, pid: int, version: str, model: Path) -> list[float]:
    if "native" in scenario:
        return native_action(pointer, pid, scenario["native"])
    # For non-pointer workflows, timestamp immediately before the actual Ruby or AX action.
    if "ruby" in scenario:
        source = model_guard(model, scenario["ruby"])
        return evaluate(version, f"mark = {PROBE_NAME}.capture.now\nbegin\n{source}\nend\n[mark]", 30)
    before = time.clock_gettime_ns(time.CLOCK_MONOTONIC) / 1_000_000
    osascript(scenario["applescript"])
    return [before]


def run_trial(
    scenario: dict[str, Any], condition: dict[str, Any], pointer: Path, pid: int, version: str, model: Path
) -> dict[str, Any]:
    evaluate(version, model_guard(model, scenario["prepare"]), 30)
    time.sleep(scenario.get("prepare_wait_s", 1.4))
    arm = evaluate(version, model_guard(model, f"{PROBE_NAME}.start"), 30)
    marks = []
    error = None
    try:
        marks = perform_action(scenario, pointer, pid, version, model)
        time.sleep(scenario.get("observe_s", 1.7))
    except (subprocess.SubprocessError, ValueError, RuntimeError) as failure:
        error = str(failure)
    finally:
        trace = evaluate(version, f"{PROBE_NAME}.stop", 30)
    observed = evaluate(version, model_guard(model, scenario["check"]), 30)
    accepted = error is None and observed == scenario["expected"] and trace["dropped"] == 0
    trial = {
        "condition": condition["name"],
        "scenario": scenario["name"],
        "input_ms": marks,
        "observed": observed,
        "expected": scenario["expected"],
        "arm": arm,
        "accepted": accepted,
        "error": error,
        "trace": trace,
    }
    if accepted:
        try:
            trial_metrics(trial)
        except ValueError as failure:
            trial["accepted"] = False
            trial["error"] = str(failure)
    return trial


def run(args: argparse.Namespace) -> None:
    specification = json.loads(args.spec.read_text())
    output = args.output.resolve()
    if output.exists() or output.with_suffix(".tmp").exists():
        raise SystemExit("Use a new output file for each run.")
    private = Path(__file__).resolve().parents[2] / "_private" / "host"
    if not output.is_relative_to(private):
        raise SystemExit("Write run traces under _private/host.")
    model = Path(specification["model"]).resolve(strict=True)
    if not model.is_relative_to(private):
        raise SystemExit("Use a disposable model copy under _private/host.")
    state = read_state(args.version)
    if state is None:
        raise SystemExit("Start the local SketchUp host bridge first.")
    pid = state["pid"]
    guarded = model_guard(
        model, f"require {ruby_string(str(PROBE))} unless defined?({PROBE_NAME}); {PROBE_NAME}.install; true"
    )
    evaluate(args.version, guarded, 30)
    fixture_hash = hashlib.sha256(model.read_bytes()).hexdigest()
    identity = evaluate(args.version, model_guard(model, "PhComposerHost.state"), 30)
    result: dict[str, Any] = {
        "schema": 1,
        "specification": specification,
        "pid": pid,
        "host": identity,
        "fixture_sha256": fixture_hash,
        "trials": [],
    }
    write_result(output, result)
    for condition in specification["blocks"]:
        evaluate(args.version, model_guard(model, condition["prepare"]), 30)
        if condition.get("applescript"):
            osascript(condition["applescript"])
        time.sleep(condition.get("wait_s", 1.7))
        observed = evaluate(args.version, model_guard(model, condition["check"]), 30)
        if observed != condition["expected"]:
            raise RuntimeError(f"{condition['name']} did not reach its expected panel state: {observed!r}")
        for _ in range(condition["repetitions"]):
            for scenario in specification["scenarios"]:
                trial = run_trial(scenario, condition, args.pointer.resolve(), pid, args.version, model)
                result["trials"].append(trial)
                write_result(output, result)
                status = "observed" if trial["accepted"] else trial["error"] or f"failed readback {trial['observed']!r}"
                print(f"{condition['name']}/{scenario['name']} {status}", flush=True)
    result["fixture_unchanged"] = hashlib.sha256(model.read_bytes()).hexdigest() == fixture_hash
    write_result(output, result)
    if not result["fixture_unchanged"]:
        raise RuntimeError("The fixture was saved during the benchmark.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", default="2026")
    subcommands = parser.add_subparsers(dest="command", required=True)
    capture = subcommands.add_parser("run")
    capture.add_argument("spec", type=Path)
    capture.add_argument("pointer", type=Path)
    capture.add_argument("output", type=Path)
    summary = subcommands.add_parser("summary")
    summary.add_argument("trace", type=Path)
    args = parser.parse_args()
    if args.command == "run":
        run(args)
    else:
        print(json.dumps(summarize(json.loads(args.trace.read_text())), indent=2))


if __name__ == "__main__":
    main()
