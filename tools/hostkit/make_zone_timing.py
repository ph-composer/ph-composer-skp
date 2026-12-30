"""Run Make Zone timings beside CAD drawings, one fresh SketchUp process per sample series (make_zone_timing.rb).

    uv run tools/hostkit/make_zone_timing.py run <plan.json> <results.jsonl> [--sketchup-version 2026]
    uv run tools/hostkit/make_zone_timing.py summary <results.jsonl> <baseline arm>

A plan holds `blank`, a saved Model the process starts on, `repetitions`, and `arms`: name to
{"seed": path, "measure": "calls: 21, hold: \\"walk\\"", "before": path of a Ruby file run before the seed opens}.
Each repetition runs every arm once, forwards then backwards, so no arm always follows another. Every
sample is kept: the results file takes one line per process and an interrupted run continues where it stopped.
"""

from __future__ import annotations

import argparse
import json
import os
import statistics
import sys
import time
from datetime import datetime
from pathlib import Path
from typing import Any

import host_bridge as bridge

DRIVER = Path(__file__).with_suffix(".rb")
# A launch behind another app can stall before the bridge starts; activate SketchUp sooner than the bridge does.
bridge.ACTIVATE_AFTER = 8.0


def schedule(arms: list[str], repetitions: int) -> list[tuple[int, str]]:
    """Every arm once per repetition, the order reversed in every other one."""
    return [(rep, arm) for rep in range(1, repetitions + 1) for arm in (arms if rep % 2 else reversed(arms))]


def open_seed(version: str, blank: Path, seed: Path, before: Path | None) -> None:
    """Start on `blank`, run `before`, then open and show `seed`, so `before` acts ahead of every open callback."""
    bridge.launch(version, blank, None, 60.0)
    if before is not None:
        bridge.evaluate(version, f"load {json.dumps(str(before))}")
    bridge.evaluate(version, f"load {json.dumps(str(DRIVER))}; Sketchup.open_file({json.dumps(str(seed))}); true")
    bridge.show_model(version, seed.stem, 15.0)
    active = bridge.evaluate(version, "File.basename(Sketchup.active_model.path)")
    if active != seed.name:
        raise bridge.BridgeError(f"{seed.name} is not the active document ({active})")
    time.sleep(1.0)


def close_seed(version: str, seed: Path, blank: Path) -> None:
    """Close the seed unsaved, by name, and show the blank one, which the next launch checks before it quits."""
    code = (
        f"m = Sketchup.active_model; raise m.path unless m.path == {json.dumps(str(seed))}; "
        "m.active_path = nil if m.active_path; m.close(true); true"
    )
    bridge.evaluate(version, code)
    bridge.show_model(version, blank.stem, 15.0)


def recorded_builds(rows: list[dict[str, Any]]) -> set[str]:
    """The SketchUp builds the samples were taken on. Samples of two builds cannot be paired."""
    return {row["result"]["sketchup"] for row in rows if "sketchup" in row["result"]}


def run(version: str, plan: dict[str, Any], output: Path) -> None:
    rows = read_rows(output) if output.exists() else []
    if other := {build for build in recorded_builds(rows) if not build.startswith(f"{version[2:]}.")}:
        raise SystemExit(
            f"{output} holds samples from SketchUp {', '.join(sorted(other))}; continue it with that "
            f"--sketchup-version, or name a new file for SketchUp {version}"
        )
    done = {(row["repetition"], row["arm"]) for row in rows}
    blank = Path(plan["blank"]).resolve()
    for repetition, arm in schedule(list(plan["arms"]), plan["repetitions"]):
        if (repetition, arm) in done:
            continue
        spec = plan["arms"][arm]
        seed = Path(spec["seed"]).resolve()
        before = Path(spec["before"]).resolve() if spec.get("before") else None
        open_seed(version, blank, seed, before)
        result = bridge.evaluate(version, f"PhComposerMakeZoneTiming.measure({spec['measure']})")
        close_seed(version, seed, blank)
        row = {"repetition": repetition, "arm": arm, "order": len(done), "at": f"{datetime.now():%F %T}"}
        row["load"] = os.getloadavg()[0]
        with output.open("a") as file:
            file.write(json.dumps(row | {"result": result}) + "\n")
        done.add((repetition, arm))
        makes = [call["ms"] for call in result["makes"]]
        live = result["ready"]["live_edges"]
        print(f"{repetition} {arm}: median {statistics.median(makes):.2f} ms, {live} live Edges", flush=True)


def read_rows(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text().splitlines() if line]


def calls(row: dict[str, Any], *, kind: str = "makes", drop_gc: bool = False) -> list[float]:
    return [call["ms"] - (call.get("gc_ms", 0.0) if drop_gc else 0.0) for call in row["result"][kind]]


def percentile(values: list[float], share: float) -> float:
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(share * len(ordered)))]


def summarize(rows: list[dict[str, Any]], baseline: str) -> list[dict[str, Any]]:
    """One line per arm: pooled median and p95, then the paired differences from the baseline arm.

    A pair is one repetition; the difference of a pair is the mean over calls at the same position, so the growth of
    the Model over the calls cancels. The spread is the least and greatest of the pairs.
    """
    if len(builds := recorded_builds(rows)) > 1:
        raise SystemExit(f"these samples were taken on different SketchUp builds: {', '.join(sorted(builds))}")
    by_arm: dict[str, dict[int, dict[str, Any]]] = {}
    for row in rows:
        by_arm.setdefault(row["arm"], {})[row["repetition"]] = row
    lines = []
    for arm, runs in by_arm.items():
        pooled = [value for row in runs.values() for value in calls(row)]
        makes = [call for row in runs.values() for call in row["result"]["makes"]]
        line: dict[str, Any] = {
            "arm": arm,
            "processes": len(runs),
            "live_edges": statistics.median(row["result"]["ready"]["live_edges"] for row in runs.values()),
            "median_ms": statistics.median(pooled),
            "p95_ms": percentile(pooled, 0.95),
            "total_ms": sum(pooled) / len(runs),
            "gc_ms": sum(call.get("gc_ms", 0.0) for call in makes) / len(runs),
            "major": sum(call.get("major", 0) for call in makes) / len(runs),
            "minor": sum(call.get("minor", 0) for call in makes) / len(runs),
        }
        pairs = sorted(set(runs) & set(by_arm[baseline]))
        for key, drop_gc in (("diff_ms", False), ("diff_less_gc_ms", True)):
            differences = [
                statistics.mean(
                    a - b
                    for a, b in zip(
                        calls(runs[pair], drop_gc=drop_gc),
                        calls(by_arm[baseline][pair], drop_gc=drop_gc),
                        strict=True,
                    )
                )
                for pair in pairs
            ]
            line[key] = statistics.mean(differences)
            line[f"{key}_range"] = [min(differences), max(differences)]
        lines.append(line)
    return lines


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    runner = commands.add_parser("run")
    runner.add_argument("plan", type=Path)
    runner.add_argument("results", type=Path)
    runner.add_argument("--sketchup-version", default=bridge.DEFAULT_VERSION, help="default: %(default)s")
    reader = commands.add_parser("summary")
    reader.add_argument("results", type=Path)
    reader.add_argument("baseline")
    args = parser.parse_args()
    if args.command == "run":
        run(args.sketchup_version, json.loads(args.plan.read_text()), args.results)
        return 0
    print("arm | runs | live Edges | median | p95 | total | GC | major/minor | paired diff [range] | less GC [range]")
    for line in summarize(read_rows(args.results), args.baseline):
        low, high = line["diff_ms_range"]
        least, most = line["diff_less_gc_ms_range"]
        print(
            f"{line['arm']} | {line['processes']} | {line['live_edges']:,.0f} | {line['median_ms']:.2f} | "
            f"{line['p95_ms']:.2f} | {line['total_ms']:.1f} | {line['gc_ms']:.1f} | "
            f"{line['major']:.1f}/{line['minor']:.1f} | {line['diff_ms']:+.2f} [{low:+.2f}, {high:+.2f}] | "
            f"{line['diff_less_gc_ms']:+.2f} [{least:+.2f}, {most:+.2f}]"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
