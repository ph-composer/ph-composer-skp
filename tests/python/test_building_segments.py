"""The one way an export changes a Building Segment its Rooms share (`building_segments.py`), on the pinned
honeybee-ph: every Room of a Segment ends on the same read-only object, and a Segment is copied once, not per Room."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import pytest
from honeybee_ph_utils import read_only

from ph_composer_translation import assembly, building_segments, stack
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.coordinator import translate

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures" / "segments" / "mixed_use_extraction.json"


def rooms(*segments: str) -> list[Any]:
    """One Room in each named Segment, each with its own editable `BldgSegment` until `share` runs."""
    stack.load("honeybee_ph")
    made = []
    for index, name in enumerate(segments):
        room = stack.load("honeybee.room").Room.from_box(f"room_{index}", 3, 3, 3)
        segment = stack.load("honeybee_ph.bldg_segment").BldgSegment()
        segment.identifier = name
        room.properties.ph.ph_bldg_segment = segment
        made.append(room)
    return made


def held(room: Any) -> Any:
    return room.properties.ph.ph_bldg_segment


def test_an_edit_reaches_every_room_as_one_read_only_object() -> None:
    first, second, other = rooms("bseg_a", "bseg_a", "bseg_b")
    calls = []

    def change(segment: Any) -> None:
        calls.append(segment.identifier)
        segment.num_floor_levels = 3

    building_segments.edit([first, second, other], change)

    assert sorted(calls) == ["bseg_a", "bseg_b"], "once per Segment"
    assert held(first) is held(second) and held(first) is not held(other)
    assert [held(room).num_floor_levels for room in (first, second, other)] == [3, 3, 3]
    with pytest.raises(read_only.ReadOnlyError):
        held(first).num_floor_levels = 4


def test_a_room_whose_segment_is_not_edited_keeps_it() -> None:
    first, other = rooms("bseg_a", "bseg_b")
    before = held(other)
    building_segments.share([first, other], building_segments.drafts([first]))
    assert held(other) is before


def test_the_rooms_of_an_exported_segment_share_one_object(monkeypatch: pytest.MonkeyPatch) -> None:
    """After every section and finalizer has run, on the Model the export serializes."""
    models: list[Any] = []
    canonical = assembly._canonical

    def recorded(model: Any) -> Any:
        models.append(model)
        return canonical(model)

    monkeypatch.setattr(assembly, "_canonical", recorded)
    translation = translate(json.loads(FIXTURE.read_text()), SECTIONS)
    assert translation.publishable is True, translation.findings
    [model] = models
    by_identifier: dict[str, set[int]] = {}
    for room in model.rooms:
        by_identifier.setdefault(held(room).identifier, set()).add(id(held(room)))
    assert len(by_identifier) == 2 and len(model.rooms) > 2
    assert all(len(objects) == 1 for objects in by_identifier.values())
