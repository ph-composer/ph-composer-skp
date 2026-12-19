"""Stage 3 of #742: compare the before and after runs of s3.sh on each file.

Usage: python3 compare.py <out folder>. Reads s3-<file>-before.jsonl and s3-<file>-after.jsonl and prints, per
step, whether status, code, blocked Units and the outcome hash match, with the median time on each side.
"""

import json
import statistics
import sys
from pathlib import Path

KEYS = ("status", "code", "blocked_sha256", "sha256")


def steps(path: Path) -> dict[str, list[dict]]:
    found: dict[str, list[dict]] = {}
    for line in path.read_text().splitlines():
        row = json.loads(line)
        if isinstance(row.get("value"), dict) and "ms" in row["value"]:
            found.setdefault(row["step"], []).append(row["value"])
    return found


def same(before: list[dict], after: list[dict]) -> bool:
    values = {json.dumps([row.get(key) for key in KEYS]) for row in before + after}
    nested = {json.dumps([row.get(side, {}).get("sha256") for side in ("after", "undone")]) for row in before + after}
    return len(values) == 1 and len(nested) == 1


def main(out: Path) -> int:
    matched = True
    for before_path in sorted(out.glob("s3-*-before.jsonl")):
        stem = before_path.name.removesuffix("-before.jsonl").removeprefix("s3-")
        after_path = out / f"s3-{stem}-after.jsonl"
        if not after_path.exists():
            print(f"{stem}: no after run")
            matched = False
            continue
        before, after = steps(before_path), steps(after_path)
        print(stem)
        for name in before:
            ok = same(before[name], after.get(name, []))
            matched &= ok
            was = statistics.median(row["ms"] for row in before[name])
            now = statistics.median(row["ms"] for row in after[name]) if after.get(name) else float("nan")
            print(f"  {name:22} {'MATCH' if ok else 'DIFFER'} {was:10.1f} ms -> {now:9.1f} ms")
    print("ALL MATCH" if matched else "NOT ALL MATCH")
    return 0 if matched else 1


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))
