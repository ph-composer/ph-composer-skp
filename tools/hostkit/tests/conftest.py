"""Keep every hostkit test away from the SketchUp that may be running on this Mac."""

from __future__ import annotations

import subprocess
from collections.abc import Generator
from pathlib import Path
from typing import Any
from unittest.mock import patch

import pytest

import host_bridge
import host_windows


@pytest.fixture(autouse=True)
def support_folder(tmp_path: Path) -> Generator[None]:
    """`launch` deletes the bridge's state file under SUPPORT. Against the real folder, that cuts off whichever
    session is driving SketchUp while the tests run."""
    with patch.object(host_bridge, "SUPPORT", tmp_path):
        yield


@pytest.fixture(autouse=True)
def no_real_windows() -> Generator[None]:
    """A test's made-up process id can be a real one. Reading its windows gives a different answer on each Mac, and
    acting on them reaches someone's app."""
    refused = host_windows.WindowError("no test may reach real windows; stub the host_windows function it calls")
    with patch.object(host_windows, "frameworks", side_effect=refused):
        yield


@pytest.fixture(autouse=True)
def no_real_scripts() -> Generator[None]:
    """AppleScript can put another app in front of whoever is using this Mac."""
    real = subprocess.run

    def run(command: Any, *args: Any, **options: Any) -> Any:
        if command[0] == "osascript":
            raise AssertionError("no test may run AppleScript; stub the host_bridge function that runs it")
        return real(command, *args, **options)

    with patch.object(subprocess, "run", side_effect=run):
        yield
