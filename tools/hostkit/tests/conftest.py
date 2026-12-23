"""Keep every hostkit test away from the SketchUp that may be running on this Mac."""

from __future__ import annotations

from collections.abc import Generator
from pathlib import Path
from unittest.mock import patch

import pytest

import host_bridge


@pytest.fixture(autouse=True)
def support_folder(tmp_path: Path) -> Generator[None]:
    """`launch` deletes the bridge's state file under SUPPORT. Against the real folder, that cuts off whichever
    session is driving SketchUp while the tests run."""
    with patch.object(host_bridge, "SUPPORT", tmp_path):
        yield
