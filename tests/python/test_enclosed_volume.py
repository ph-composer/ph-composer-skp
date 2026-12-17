"""honeybee's own Room volume over the cases of tests/enclosed_volume_test.rb. Air changes multiply it in the export,
so PhComposer::EnclosedVolume has to give the same number, and none where honeybee's is not the volume."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation import stack

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures" / "zones" / "enclosed_volumes.json"
CASES = json.loads(FIXTURE.read_text())["cases"]
MEASURED = [case for case in CASES if case["volume_m3"] is not None]


def room_volume(faces: list[Any]) -> float:
    point = stack.load("ladybug_geometry.geometry3d.pointvector").Point3D
    face3d = stack.load("ladybug_geometry.geometry3d.face").Face3D
    face = stack.load("honeybee.face").Face
    built = []
    for index, loops in enumerate(faces):
        outer, *holes = [[point(*corner) for corner in loop] for loop in loops]
        built.append(face(f"face_{index}", face3d(outer, holes=holes or None)))
    return stack.load("honeybee.room").Room("room", built).volume


@pytest.mark.parametrize("case", MEASURED, ids=lambda case: case["name"])
def test_ruby_gives_honeybees_room_volume(case: dict[str, Any]) -> None:
    assert room_volume(case["faces"]) == pytest.approx(case["volume_m3"], rel=1e-6)


def test_ruby_gives_none_where_honeybees_number_is_not_the_volume() -> None:
    """Each leaves a gap, or holds a Face that honeybee takes as drawn. It sums what is there, unchecked."""
    unknown = {case["name"]: case["faces"] for case in CASES if case["volume_m3"] is None and case["faces"]}
    solids = {
        "two boxes, one split, the other turned inside out": 120.0,
        "a void drawn as a solid beside a split wall": 59.0,
    }
    assert len(unknown) == 10
    for name, faces in unknown.items():
        assert room_volume(faces) != pytest.approx(solids.get(name, 60.0), rel=0.01), name
