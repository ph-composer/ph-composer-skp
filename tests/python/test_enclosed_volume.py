"""The Room PHX reads back from the HBJSON, over the Zones of tests/ruby/enclosed_volume_test.rb. Air changes multiply
its volume in the export, so the volume PhComposer::EnclosedVolume gives the Programs view has to be the same number.
tests/python/test_program_phx_round_trip.py follows the same Zones into METr."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation import stack
from ph_composer_translation.program_sections import read_back_volume

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures" / "zones" / "enclosed_volumes.json"
CASES = json.loads(FIXTURE.read_text())["cases"]


def room(faces: list[Any]) -> Any:
    """The Room the export builds of these Faces."""
    point = stack.load("ladybug_geometry.geometry3d.pointvector").Point3D
    face3d = stack.load("ladybug_geometry.geometry3d.face").Face3D
    face = stack.load("honeybee.face").Face
    built = []
    for index, loops in enumerate(faces):
        outer, *holes = [[point(*corner) for corner in loop] for loop in loops]
        built.append(face(f"face_{index}", face3d(outer, holes=holes or None)))
    return stack.load("honeybee.room").Room("room", built)


@pytest.mark.parametrize("case", CASES, ids=lambda case: case["name"])
def test_the_room_read_back_has_the_volume_ruby_gives(case: dict[str, Any]) -> None:
    built = room(case["faces"])
    model = stack.load("honeybee.model").Model
    reloaded = model.from_dict(json.loads(json.dumps(model("model", [built]).to_dict()))).rooms[0]
    assert reloaded.geometry.is_solid
    # 0.5% is the difference the Export report names a Zone for (ProgramReport::VOLUME_DIFFERENCE).
    assert reloaded.volume == pytest.approx(case["volume_m3"], rel=5e-3 if "5 mm" in case["name"] else 1e-6)
    assert read_back_volume(built) == pytest.approx(reloaded.volume, rel=1e-9)
