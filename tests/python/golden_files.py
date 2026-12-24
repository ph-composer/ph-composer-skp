"""Goldens a Python test owns: `make fixtures` writes them and every other run compares. One test owns each file
and is listed in the Makefile's `PYTHON_FIXTURE_OWNERS` (docs/DEVELOPMENT.md, "Fixtures and coverage")."""

from __future__ import annotations

import os
from pathlib import Path


def write_or_compare(path: Path, text: str, owner: str) -> None:
    """`owner` is the test's node id, which `make fixtures` checks against every other writer's."""
    if os.environ.get("PHC_WRITE_FIXTURES") == "1":
        if log := os.environ.get("PHC_FIXTURE_OWNERS"):
            with Path(log).open("a") as stream:
                print(path.resolve(), owner, sep="\t", file=stream)
        if not path.exists() or path.read_text() != text:
            path.write_text(text)
    assert path.read_text() == text, f"{path.name} is stale; run `make fixtures`"
