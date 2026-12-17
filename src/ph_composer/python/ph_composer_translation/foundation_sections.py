"""Each Building Segment's foundation interfaces on one of its honeybee-ph Rooms (Ruby
`features/foundation_interface/export.rb`; context/CONTRACTS.md, "Foundation interfaces").

One record per complete interface, named by the Room it goes on. PHX collects a Segment's foundations from every
Room in it, so Ruby puts them all on one. Ruby has applied the defaults and left out any interface with a value
missing; this maps each value to its honeybee-ph attribute and computes nothing. A slab on grade's perimeter
insulation is written as undefined, with zeros: edge losses go in as thermal bridges. Conformance reads every
interface back from the reloaded model.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import Any

from . import stack
from .contract import JSONValue, RecordError
from .contract.foundation_records import FoundationRecord
from .sections import ROOM, Attachment, Inputs, Section

FOUNDATION_SECTION_ID = "ph_composer.foundation_interface.export.interfaces"
#: Each type's honeybee-ph class, and the attribute each of its values sets (honeybee_ph/foundations.py).
TYPES: dict[str, tuple[str, dict[str, str]]] = {
    "heated_basement": (
        "PhHeatedBasement",
        {
            "floor_area_m2": "floor_slab_area_m2",
            "floor_u_w_m2k": "floor_slab_u_value",
            "exposed_perimeter_m": "floor_slab_exposed_perimeter_m",
            "depth_below_grade_m": "slab_depth_below_grade_m",
            "wall_u_w_m2k": "basement_wall_u_value",
        },
    ),
    "slab_on_grade": (
        "PhSlabOnGrade",
        {
            "floor_area_m2": "floor_slab_area_m2",
            "floor_u_w_m2k": "floor_slab_u_value",
            "exposed_perimeter_m": "floor_slab_exposed_perimeter_m",
        },
    ),
    "suspended_floor": (
        "PhVentedCrawlspace",
        {
            "floor_area_m2": "crawlspace_floor_slab_area_m2",
            "floor_u_w_m2k": "ceiling_above_crawlspace_u_value",
            "exposed_perimeter_m": "crawlspace_floor_exposed_perimeter_m",
            "crawlspace_wall_height_m": "crawlspace_wall_height_above_grade_m",
            "crawlspace_wall_u_w_m2k": "crawlspace_wall_u_value",
            "crawlspace_floor_u_w_m2k": "crawlspace_floor_u_value",
            # honeybee-ph's own spelling.
            "vent_opening_m2": "crawlspace_vent_opening_are_m2",
        },
    ),
}
#: A slab on grade's perimeter insulation: undefined, with no width, thickness or conductivity.
UNDEFINED_PERIMETER_INSULATION = "1-UNDEFINED"
PERIMETER_ZEROS = ("perim_insulation_width_or_depth_m", "perim_insulation_thickness_m", "perim_insulation_conductivity")


def _foundation(record: FoundationRecord) -> Any:
    """The honeybee-ph foundation for one record."""
    class_name, attributes = TYPES[record.type]
    foundation = getattr(stack.load("honeybee_ph.foundations"), class_name)()
    foundation.identifier = record.id
    foundation.display_name = record.name
    for key, value in record.values:
        setattr(foundation, attributes[key], value)
    if record.type == "slab_on_grade":
        foundation.perim_insulation_position = UNDEFINED_PERIMETER_INSULATION
        for attribute in PERIMETER_ZEROS:
            setattr(foundation, attribute, 0.0)
    return foundation


class FoundationSection(Section[FoundationRecord, FoundationRecord]):
    id = FOUNDATION_SECTION_ID
    versions = frozenset({1})
    object_type = FoundationRecord
    attaches = Attachment(ROOM, lambda item: item.zone_id)

    def read(self, raw: Mapping[str, object]) -> FoundationRecord:
        return FoundationRecord.read(raw)

    def translate(self, record: FoundationRecord, inputs: Inputs) -> FoundationRecord:
        return record

    def attach(self, host: Any, objects: Sequence[FoundationRecord]) -> None:
        """Adds each interface to the Room's honeybee-ph properties."""
        if len({item.id for item in objects}) != len(objects):
            raise RecordError(f"Room {host.identifier} has two foundation interfaces with one identifier")
        for record in objects:
            host.properties.ph.add_foundation(_foundation(record))

    def result_fields(self, objects: Mapping[str, FoundationRecord]) -> Mapping[str, JSONValue]:
        rows: list[JSONValue] = [
            {
                "id": item.id,
                "zone_id": item.zone_id,
                "building_segment": item.building_segment,
                "type": item.type,
                "name": item.name,
                "values": dict(item.values),
                "sources": dict(item.sources),
            }
            for _identifier, item in sorted(objects.items())
        ]
        return {"foundation_interfaces": rows}

    def conformance(self, model: Any, fields: Mapping[str, JSONValue]) -> None:
        """Every reported interface is on its Room in the reloaded model, of its type, with the values set."""
        rooms = {room.identifier: room for room in model.rooms}
        rows = fields.get("foundation_interfaces")
        for row in rows if isinstance(rows, list) else []:
            if not isinstance(row, dict):
                raise ValueError("a foundation interface row is not an object")
            room = rooms.get(str(row.get("zone_id")))
            if room is None:
                raise ValueError(f"Room {row.get('zone_id')} is not in the model")
            found = {item.identifier: item for item in room.properties.ph.ph_foundations}.get(str(row.get("id")))
            class_name, attributes = TYPES[str(row.get("type"))]
            if found is None or type(found).__name__ != class_name:
                raise ValueError(f"Room {room.identifier} lost foundation interface {row.get('id')}")
            values = row.get("values")
            for key, value in values.items() if isinstance(values, dict) else ():
                actual = getattr(found, attributes[key])
                if actual != value:
                    raise ValueError(f"foundation interface {found.identifier} {key} is {actual}, not {value}")
