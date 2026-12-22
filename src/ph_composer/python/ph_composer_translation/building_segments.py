"""Edits to a honeybee-ph `BldgSegment` that several Rooms share (context/CONTRACTS.md, "Translation sections and
artifacts").

honeybee-ph makes a Building Segment read-only once a Room holds it, and gives each Room its own copy of an editable
one it is assigned. So an edit takes one editable copy, changes it, and assigns the same read-only result to every
Room of the Segment: its Rooms never carry different versions, and a large Model is not copied Room by Room. A section
attached at `SEGMENT` does not call this: the assembly hands it the editable copy and shares the result.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Mapping
from typing import Any


def drafts(rooms: Iterable[Any]) -> dict[str, Any]:
    """One editable copy of each Building Segment the Rooms hold, keyed by its identifier."""
    held = {room.properties.ph.ph_bldg_segment.identifier: room.properties.ph.ph_bldg_segment for room in rooms}
    return {identifier: segment.duplicate() for identifier, segment in held.items()}


def share(rooms: Iterable[Any], edited: Mapping[str, Any]) -> None:
    """Gives every Room the one read-only form of its edited Building Segment. `edited` is keyed by the identifier the
    Rooms' present Segments have; a Room whose Segment it does not name keeps the one it holds."""
    shared = {identifier: draft.as_read_only() for identifier, draft in edited.items()}
    for room in rooms:
        ph = room.properties.ph
        if (segment := shared.get(ph.ph_bldg_segment.identifier)) is not None:
            ph.ph_bldg_segment = segment


def edit(rooms: Iterable[Any], change: Callable[[Any], None]) -> None:
    """Applies `change` once to each Building Segment the Rooms hold. `rooms` is every Room of the Model, so that no
    Room is left with the Segment as it was."""
    members = list(rooms)
    edited = drafts(members)
    for draft in edited.values():
        change(draft)
    share(members, edited)
