"""Compare writer identities across the Ruby and Python fixture generators."""

from __future__ import annotations

import sys
from pathlib import Path


def main(log: Path) -> int:
    owners: dict[Path, str] = {}
    for row in log.read_text().splitlines():
        filename, owner = row.split("\t", 1)
        path = Path(filename).resolve()
        first = owners.setdefault(path, owner)
        if first != owner:
            print(f"{path.relative_to(Path.cwd())}: competing fixture writers {first} and {owner}", file=sys.stderr)
            return 1
    if not owners:
        raise ValueError("No fixture owners were recorded")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(Path(sys.argv[1])))
