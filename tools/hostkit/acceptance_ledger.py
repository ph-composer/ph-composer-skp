# /// script
# requires-python = ">=3.11"
# ///
"""Dependency fingerprints and attested case results. Never runs SketchUp or awards acceptance."""

from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import subprocess
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
CATALOG = Path("planning/native-acceptance/cases.json")
RESULTS = Path("planning/native-acceptance/results.jsonl")
EVIDENCE_LOCATIONS = Path("planning/native-acceptance/evidence-locations.json")


def read_catalog(root: Path) -> dict[str, dict[str, Any]]:
    document = json.loads((root / CATALOG).read_text())
    if document.get("schema_version") != 1:
        raise ValueError("unsupported catalog version")
    cases: dict[str, dict[str, Any]] = {}
    for case in document["cases"]:
        if case["id"] in cases or not case["paths"]:
            raise ValueError("duplicate case or missing dependency paths")
        for pattern in case["paths"]:
            if Path(pattern).is_absolute() or ".." in Path(pattern).parts:
                raise ValueError("dependency path must be repository-relative")
        cases[case["id"]] = case
    return cases


def source_names(root: Path) -> list[str]:
    """Tracked and nonignored names, including tracked deletions."""
    output = subprocess.check_output(["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], cwd=root)
    return sorted(set(output.decode().split("\0")) - {""})


def source_fingerprint(root: Path, patterns: list[str]) -> str:
    """Hash names and contents, including additions/deletions, without private/ignored material."""
    names = source_names(root)
    digest = hashlib.sha256()
    for name in names:
        if any(fnmatch.fnmatchcase(name, pattern) for pattern in patterns):
            path = root / name
            digest.update(name.encode() + b"\0")
            if path.is_symlink():
                digest.update(b"symlink:" + str(path.readlink()).encode())
            elif path.is_file():
                digest.update(path.read_bytes())
            else:
                digest.update(b"deleted")
            digest.update(b"\0")
    return digest.hexdigest()


def fingerprint_at(root: Path, commit: str, patterns: list[str]) -> str | None:
    """What `source_fingerprint` gives for `patterns` when the working tree holds exactly `commit`, read from
    git's objects; None when the commit or one of its files is not available locally."""
    if not commit:
        return None
    probe = subprocess.run(
        ["git", "cat-file", "-e", f"{commit}^{{commit}}"], cwd=root, capture_output=True, check=False
    )
    if probe.returncode != 0:
        return None
    listing = subprocess.check_output(["git", "ls-tree", "-r", "-z", "--full-tree", commit], cwd=root)
    entries = {}
    for line in listing.decode().split("\0"):
        if line:
            meta, name = line.split("\t", 1)
            mode, kind, blob = meta.split()
            if kind == "blob" and any(fnmatch.fnmatchcase(name, pattern) for pattern in patterns):
                entries[name] = (mode, blob)
    names = sorted(entries)
    request = "".join(entries[name][1] + "\n" for name in names).encode()
    stream = subprocess.run(
        ["git", "cat-file", "--batch"], cwd=root, input=request, capture_output=True, check=True
    ).stdout
    digest = hashlib.sha256()
    offset = 0
    for name in names:
        header_end = stream.index(b"\n", offset)
        header = stream[offset:header_end].split()
        if len(header) < 3:
            return None
        size = int(header[2])
        content = stream[header_end + 1 : header_end + 1 + size]
        offset = header_end + 1 + size + 1
        digest.update(name.encode() + b"\0")
        digest.update(b"symlink:" + content if entries[name][0] == "120000" else content)
        digest.update(b"\0")
    return digest.hexdigest()


def result_is_current(root: Path, case: dict[str, Any], result: dict[str, Any]) -> bool:
    """A result holds while the files its case depends on are unchanged. With the same dependency list that is
    the recorded fingerprint against now. With a narrowed or widened list, the files the current list names
    must be unchanged since the result's commit, and that commit must reproduce the recorded fingerprint:
    narrowing drops files the result never needed, and widening adds ones that have not changed since it
    was observed."""
    current = source_fingerprint(root, case["paths"])
    if result.get("dependency_paths") == case["paths"]:
        return result.get("source_fingerprint") == current
    commit = result.get("commit", "")
    # The commit stands for the observed code only if it reproduces the recorded fingerprint: a result
    # captured with uncommitted changes records HEAD but fingerprints the working tree.
    observed = fingerprint_at(root, commit, result.get("dependency_paths") or [])
    if observed is None or observed != result.get("source_fingerprint"):
        return False
    return fingerprint_at(root, commit, case["paths"]) == current


def snapshot(root: Path, case: dict[str, Any]) -> dict[str, Any]:
    return {
        "schema_version": 1,
        "case_id": case["id"],
        "captured_at": datetime.now(UTC).isoformat(),
        "commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip(),
        "source_fingerprint": source_fingerprint(root, case["paths"]),
        "dependency_paths": case["paths"],
    }


def validate_recovery(case: dict[str, Any], result: dict[str, Any]) -> None:
    """A fault run needs restore readback and a separate normal-run evidence file."""
    if not case.get("faults") and "recovery" not in result:
        return
    recovery = result.get("recovery")
    if (
        not isinstance(recovery, dict)
        or set(recovery) != {"restored", "faults", "normal_run"}
        or not case.get("faults")
        or recovery.get("faults") != case["faults"]
        or recovery["restored"] is not True
    ):
        raise ValueError("fault case requires restored: true and a normal_run reference")
    evidence = result.get("evidence", [])
    if not evidence or recovery["normal_run"] not in evidence[1:] or Path(recovery["normal_run"]) == Path(evidence[0]):
        raise ValueError("include separate normal-run evidence after the fault evidence")


def validate_result(
    root: Path, cases: dict[str, dict[str, Any]], result: dict[str, Any], *, current: bool = True
) -> None:
    case = cases[result["case_id"]]
    if case.get("deferred"):
        raise ValueError("deferred case requires a scope decision and catalog update")
    allowed = {
        "schema_version",
        "case_id",
        "captured_at",
        "commit",
        "source_fingerprint",
        "dependency_paths",
        "evidence_kind",
        "outcome",
        "assertions",
        "evidence",
        "control",
        "recovery",
        "host",
    }
    if set(result) - allowed:
        raise ValueError("unknown result fields; record only publication-safe summary fields")
    captured = datetime.fromisoformat(result["captured_at"])
    if captured.tzinfo is None:
        raise ValueError("captured_at requires a timezone")
    if result.get("schema_version") != 1 or result.get("outcome") not in ("pass", "fail", "blocked", "unknown"):
        raise ValueError("invalid result version/outcome")
    if result.get("evidence_kind") != "observed":
        raise ValueError("record accepts new observed results only; historical summaries stay distinct")
    if not result.get("assertions") or not all(
        isinstance(row.get("observation"), str)
        and row["observation"].strip()
        and row.get("status") in ("pass", "fail", "blocked", "unknown")
        for row in result["assertions"]
    ):
        raise ValueError("each assertion needs an observed status and observation")
    if result["outcome"] == "pass" and any(row["status"] != "pass" for row in result["assertions"]):
        raise ValueError("a passing result cannot contain failed/unknown assertions")
    for evidence in result.get("evidence", []):
        if Path(evidence).is_absolute() or ".." in Path(evidence).parts or not (root / evidence).is_file():
            raise ValueError("evidence must be an existing repository-relative file")
    if not result.get("evidence"):
        raise ValueError("result requires evidence")
    if current or "recovery" in result:
        validate_recovery(case, result)
    if "recovery" in result and (root / result["evidence"][0]).samefile(root / result["recovery"]["normal_run"]):
        raise ValueError("normal-run evidence must be a different file")
    if current and (
        result.get("dependency_paths") != case["paths"]
        or result.get("source_fingerprint") != source_fingerprint(root, case["paths"])
    ):
        raise ValueError("source/dependency baseline changed; capture again and recheck")
    if case["mode"] in ("native", "mixed"):
        host = result.get("host", {})
        required = ("sketchup", "ruby", "session_id", "fixture_id", "fixture_sha256", "rbz_sha256", "composition")
        if any(not host.get(key) for key in required) or host.get("composition") not in ("normal", "synthetic"):
            raise ValueError("native result requires host/session/fixture/RBZ provenance and composition")
        if result.get("control") not in ("bridge", "native", "human", "combined"):
            raise ValueError("native result requires its observed control route")
        if case.get("native_control_required") and result["control"] not in ("native", "human", "combined"):
            raise ValueError("this case requires native interaction, not bridge-only simulation")


def read_evidence_locations(root: Path) -> dict[str, str]:
    """Resolve archived evidence without rewriting the append-only result index."""
    path = root / EVIDENCE_LOCATIONS
    if not path.exists():
        return {}
    locations = json.loads(path.read_text())
    if not isinstance(locations, dict):
        raise ValueError("evidence locations must be a path mapping")
    for original, archived in locations.items():
        for name in (original, archived):
            if not isinstance(name, str) or not name or Path(name).is_absolute() or ".." in Path(name).parts:
                raise ValueError("evidence locations must be repository-relative paths")
        if not (root / archived).is_file():
            raise ValueError("missing archived evidence")
    return locations


def read_results(root: Path, cases: dict[str, dict[str, Any]]) -> list[dict[str, Any]]:
    locations = read_evidence_locations(root)
    results = []
    for line in (root / RESULTS).read_text().splitlines():
        result = json.loads(line)
        result["evidence"] = [locations.get(path, path) for path in result.get("evidence", [])]
        if isinstance(result.get("recovery"), dict):
            normal = result["recovery"].get("normal_run")
            result["recovery"]["normal_run"] = locations.get(normal, normal)
        if result["case_id"] not in cases or result.get("schema_version") != 1:
            raise ValueError("unknown result case or schema")
        if result.get("evidence_kind") == "observed":
            validate_result(root, cases, result, current=False)
        elif result.get("evidence_kind") != "historical_summary" or result.get("outcome") not in (
            "pass",
            "fail",
            "blocked",
            "unknown",
        ):
            raise ValueError("invalid historical result")
        for evidence in result.get("evidence", []):
            if Path(evidence).is_absolute() or ".." in Path(evidence).parts or not (root / evidence).is_file():
                raise ValueError("missing or unsafe result evidence")
        results.append(result)
    return results


def status(root: Path, cases: dict[str, dict[str, Any]], changed: list[str]) -> list[dict[str, Any]]:
    latest = {row["case_id"]: row for row in read_results(root, cases)}
    rows = []
    for key, case in cases.items():
        result = latest.get(key, {})
        affected = [path for path in changed if any(fnmatch.fnmatchcase(path, p) for p in case["paths"])]
        state = "not_run"
        if case.get("deferred"):
            state = "deferred"
        elif result.get("evidence_kind") == "historical_summary":
            state = "historical_affected" if affected else "historical_evidence"
        elif result:
            same = result_is_current(root, case, result)
            state = "source_unchanged_environment_unchecked" if same and not affected else "needs_recheck"
        rows.append(
            {
                "case_id": key,
                "state": state,
                "affected_paths": affected,
                "outcome": result.get("outcome"),
                "evidence": result.get("evidence", []),
            }
        )
    return rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("validate")
    show = commands.add_parser("status")
    show.add_argument("--changed", action="append", default=[])
    capture = commands.add_parser("snapshot")
    capture.add_argument("case_id")
    capture.add_argument("--output", type=Path, required=True)
    record = commands.add_parser("record")
    record.add_argument("--input", type=Path, required=True)
    args = parser.parse_args()
    root = args.root.resolve()
    cases = read_catalog(root)
    if args.command == "snapshot":
        args.output.parent.mkdir(parents=True, exist_ok=True)
        with args.output.open("x") as stream:
            stream.write(json.dumps(snapshot(root, cases[args.case_id]), indent=2) + "\n")
    elif args.command == "record":
        result = json.loads(args.input.read_text())
        validate_result(root, cases, result)
        with (root / RESULTS).open("a") as stream:
            stream.write(json.dumps(result, sort_keys=True) + "\n")
    else:
        rows = status(root, cases, getattr(args, "changed", []))
        changed = getattr(args, "changed", [])
        unmapped = [
            path
            for path in changed
            if not any(fnmatch.fnmatchcase(path, pattern) for case in cases.values() for pattern in case["paths"])
        ]
        print(json.dumps({"schema_version": 1, "cases": rows, "unmapped_changes": unmapped}, indent=2))


if __name__ == "__main__":
    try:
        main()
    except (KeyError, TypeError, ValueError, OSError) as error:
        raise SystemExit(f"Invalid acceptance input: {error}") from error
