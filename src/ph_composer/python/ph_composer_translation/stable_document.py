"""Makes the Honeybee Model's document the same in every process (context/CONTRACTS.md, "The same Model gives the
same file").

Two things in a serialized Model come from the process that wrote it, not from the Model: the random identifier
honeybee-ph gives each object it makes by default, and the order of the Energy collections, most of which
honeybee-energy builds from Python sets. Both are settled here, on the finished document, so an object that a section
or a later edit replaced is covered too. Every other list keeps the order it was written in: the materials of a
construction, the vertices of a face, the days and rules of a Schedule and the segments of a pipe or duct run mean
something by it.
"""

from __future__ import annotations

import json
from collections.abc import Iterator
from typing import Any
from uuid import UUID, uuid5

#: Never change it: every derived identifier in every exported file comes from it.
NAMESPACE = UUID("072dfbe4-cd96-4107-b6ee-a9f5ec3fd12b")
#: Free-form data, never searched for objects.
OPAQUE_KEYS = frozenset({"user_data", "assumptions"})
#: The Model's Energy collections. honeybee-energy reads each one back into a map by identifier.
ENERGY_COLLECTIONS = (
    "constructions",
    "construction_sets",
    "hvacs",
    "materials",
    "program_types",
    "schedule_type_limits",
    "schedules",
    "shws",
)
#: The honeybee default constructions and their materials, which the file carries for other readers.
GLOBAL_COLLECTIONS = ("constructions", "materials")


def stabilize(document: dict[str, Any]) -> None:
    """Edits a `Model.to_dict()` in place."""
    ph = document["properties"]["ph"]
    _derive_identifiers({"team": ph["team"]}, ("model",))
    for segment in ph["building_segments"]:
        _derive_identifiers(segment, ("building_segment", segment["identifier"]))
    energy = document["properties"]["energy"]
    _sort_by_identifier(energy, ENERGY_COLLECTIONS)
    _sort_by_identifier(energy["global_construction_set"], GLOBAL_COLLECTIONS)


def derived_identifier(owner: tuple[str, ...], role: tuple[str, ...]) -> str:
    """The UUID of the object at `role`, the keys that lead to it, inside `owner`. Two owners never share one."""
    return str(uuid5(NAMESPACE, json.dumps([owner, role])))


def _derive_identifiers(root: dict[str, Any], owner: tuple[str, ...]) -> None:
    """Replaces every version 4 UUID that identifies an object inside `root`, never the root's own identifier,
    which Rooms refer to. A display name is kept, unless it only repeats the identifier, as honeybee-ph's default
    does."""
    for role, item in _objects(root, ()):
        random = item.get("identifier")
        if not role or not _is_random(random):
            continue
        item["identifier"] = derived_identifier(owner, role)
        if item.get("display_name") == random:
            item["display_name"] = item["identifier"]


def _objects(value: Any, role: tuple[str, ...]) -> Iterator[tuple[tuple[str, ...], dict[str, Any]]]:
    if isinstance(value, dict):
        yield role, value
        for key, item in value.items():
            if key not in OPAQUE_KEYS:
                yield from _objects(item, (*role, key))
    elif isinstance(value, list):
        for index, item in enumerate(value):
            yield from _objects(item, (*role, str(index)))


def _is_random(identifier: object) -> bool:
    """A version 4 UUID, which is what honeybee-ph makes up. One a section set would look the same, so a section
    sets another form, as every PH-Composer record id is."""
    try:
        return isinstance(identifier, str) and UUID(identifier).version == 4
    except ValueError:
        return False


def _sort_by_identifier(holder: dict[str, Any], collections: tuple[str, ...]) -> None:
    for name in collections:
        # The content settles two definitions with one identifier, which an identifier alone would leave as found.
        holder.get(name, []).sort(key=lambda item: (item["identifier"], json.dumps(item, sort_keys=True)))
