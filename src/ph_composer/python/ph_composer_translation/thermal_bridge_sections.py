"""Thermal bridges, translated through the pinned honeybee-ph stack and added to their Zone's Room.

One honeybee-ph `PhThermalBridge` per run record: a `LineSegment3D` for one Edge, otherwise a `Polyline3D` (a
closed run repeats its first point), with the type's psi-value and group and the assignment's quantity;
`fRsi_value` and `is_interior_pipe` keep their defaults. Its identifier is the run's, and its `user_data`
carries only the type id under PH-Composer's reserved key: a run joins many Edges, so no one Edge's own
user_data stands for it.

The section is optional (`required_for_export = False`): a run that fails to translate or attach is left out
with a non-blocking finding, and the canonical model is still written. honeybee-ph keeps thermal bridges on
the Room and one run per identifier in the whole Model, so the section attaches at `MODEL`, after the Zones section
has put the Rooms there, and checks every run against every Room before it adds any."""

from __future__ import annotations

import math
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any, ClassVar

from . import stack
from .conformance import result_rows
from .contract import RESERVED_USER_DATA_KEY, JSONValue, RecordError
from .contract.space_records import Point
from .contract.thermal_bridge_records import ThermalBridgeRecord
from .model_sections import ZONE_SECTION_ID, TranslatedZone
from .sections import MODEL, Attachment, AttachmentRefused, Inputs, Requirement, Section

THERMAL_BRIDGE_SECTION_ID = "ph_composer.thermal_bridges.export.thermal_bridges"
ZONES = Requirement(ZONE_SECTION_ID, TranslatedZone)
#: The one user_data key the section writes, declared by the Ruby contributor's `user_data_keys`.
TYPE_ID_KEY = "thermal_bridge_type_id"


@dataclass
class TranslatedThermalBridge:
    source: ThermalBridgeRecord
    bridge: Any
    #: Whether `attach` added it to its Room; a refused run is not in the model.
    attached: bool = False

    @property
    def zone_id(self) -> str:
        return self.source.zone_id


class ThermalBridgeSection(Section[ThermalBridgeRecord, TranslatedThermalBridge]):
    id = THERMAL_BRIDGE_SECTION_ID
    versions = frozenset({1})
    object_type = TranslatedThermalBridge
    requires = (ZONES,)
    required_for_export: ClassVar[bool] = False
    attaches = Attachment(MODEL)

    def read(self, raw: Mapping[str, object]) -> ThermalBridgeRecord:
        return ThermalBridgeRecord.read(raw)

    def translate(self, record: ThermalBridgeRecord, inputs: Inputs) -> TranslatedThermalBridge:
        inputs.get(ZONES, record.zone_id)
        thermal_bridge = stack.load("honeybee_energy_ph.construction.thermal_bridge")
        try:
            bridge = thermal_bridge.PhThermalBridge(record.id, geometry(record.points_m))
            bridge.display_name = record.display_name
            bridge.psi_value = record.psi_w_mk
            bridge.group_type = record.group
            bridge.quantity = record.quantity
            bridge.user_data = {RESERVED_USER_DATA_KEY: {TYPE_ID_KEY: record.type_id}}
        except (AssertionError, ValueError) as error:
            raise RecordError(f"thermal bridge {record.id} could not be built: {error}") from error
        return TranslatedThermalBridge(record, bridge)

    def attach(self, host: Any, objects: Sequence[TranslatedThermalBridge]) -> None:
        """Every run is checked against the Model's Rooms before any is added, so a refused run is never left
        half-added."""
        rooms = {room.identifier: room.properties.ph for room in host.rooms}
        refused = self.refused(rooms, objects)
        accepted: dict[str, list[TranslatedThermalBridge]] = {}
        for item in objects:
            if item not in refused:
                accepted.setdefault(item.zone_id, []).append(item)
        for zone_id, items in accepted.items():
            ph = rooms[zone_id]
            ph.thermal_bridges = ph.thermal_bridges.with_added([item.bridge for item in items])
            for item in items:
                item.attached = True
        if refused:
            names = ", ".join(item.bridge.identifier for item in refused)
            raise AttachmentRefused(f"the Model cannot take thermal bridge {names}", refused)

    def refused(
        self, rooms: Mapping[str, Any], objects: Sequence[TranslatedThermalBridge]
    ) -> list[TranslatedThermalBridge]:
        """The runs the Model cannot take: one whose identifier a Room already holds, or whose Room is not there.
        `rooms` is each Room's honeybee-ph properties by Zone id."""
        held = {identifier for ph in rooms.values() for identifier in ph.thermal_bridges}
        return [item for item in objects if item.bridge.identifier in held or item.zone_id not in rooms]

    def result_fields(self, objects: Mapping[str, TranslatedThermalBridge]) -> Mapping[str, JSONValue]:
        runs: list[JSONValue] = [run_row(item) for _, item in sorted(objects.items()) if item.attached]
        return {"thermal_bridge_runs": runs}

    def conformance(self, model: Any, fields: Mapping[str, JSONValue]) -> None:
        check_runs(model, result_rows(fields, "thermal_bridge_runs"), TYPE_ID_KEY)


def check_runs(model: Any, rows: Sequence[Mapping[str, JSONValue]], type_key: str) -> None:
    """Each reported run is on its Zone's Room in the reloaded model with the length, psi-value,
    group and quantity the run reported, and no Room holds a thermal bridge marked with `type_key` the run did not
    report on it. A bridge on a second Room would count its heat loss twice. A bridge without the key is another
    section's to answer for."""
    by_room = {room.identifier: room.properties.ph.thermal_bridges for room in model.rooms}
    held = {
        (zone_id, bridge.identifier)
        for zone_id, bridges in by_room.items()
        for bridge in bridges.values()
        if type_key in ((bridge.user_data or {}).get(RESERVED_USER_DATA_KEY) or {})
    }
    if extra := held - {(str(row.get("zone_id")), str(row.get("identifier"))) for row in rows}:
        names = ", ".join(f"{identifier} on {zone_id}" for zone_id, identifier in sorted(extra))
        raise ValueError(f"the model holds thermal bridges the run did not report: {names}")
    for row in rows:
        identifier = str(row.get("identifier"))
        bridges = by_room.get(str(row.get("zone_id")))
        if bridges is None or identifier not in bridges:
            raise ValueError(f"thermal bridge {identifier} is not on its Zone's Room")
        bridge = bridges[identifier]
        expected = (row.get("length_m"), row.get("psi_w_mk"), row.get("quantity"))
        actual = (float(bridge.length), float(bridge.psi_value), float(bridge.quantity))
        if not all(
            isinstance(value, (int, float)) and math.isclose(value, read, rel_tol=1e-9, abs_tol=1e-9)
            for value, read in zip(expected, actual, strict=True)
        ):
            raise ValueError(f"thermal bridge {identifier} reads back {actual}, the run reported {expected}")
        if str(bridge.group_type.value).upper() != str(row.get("group")).upper():
            raise ValueError(f"thermal bridge {identifier} group is {bridge.group_type.value}")


def geometry(points_m: Sequence[Point]) -> Any:
    lb_point = stack.load("ladybug_geometry.geometry3d.pointvector")
    lb_polyline = stack.load("ladybug_geometry.geometry3d.polyline")
    points = [lb_point.Point3D(*point) for point in points_m]
    if len(points) == 2:
        return lb_polyline.LineSegment3D.from_end_points(*points)
    return lb_polyline.Polyline3D(points)


def run_row(item: TranslatedThermalBridge) -> dict[str, JSONValue]:
    """One exported run as the report lists it, read from the built object: lengths in metres, psi in W/mK and
    psi times length times quantity in W/K."""
    source, bridge = item.source, item.bridge
    length = float(bridge.length)
    return {
        "identifier": source.id,
        "display_name": source.display_name,
        "zone_id": source.zone_id,
        "type_id": source.type_id,
        "type_name": source.type_name,
        "group": source.group,
        "psi_w_mk": float(bridge.psi_value),
        "quantity": float(bridge.quantity),
        "length_m": length,
        "heat_loss_w_k": float(bridge.psi_value) * length * float(bridge.quantity),
    }
