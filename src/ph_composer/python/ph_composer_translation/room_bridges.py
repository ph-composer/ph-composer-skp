"""What every section that puts honeybee-ph thermal bridges on a Room shares: their geometry, and the check that the
reloaded model holds the ones it reported. No feature owns this, so a feature with bridges of its own need not name
Thermal Bridges."""

from __future__ import annotations

import math
from collections.abc import Mapping, Sequence
from typing import Any

from . import stack
from .contract import RESERVED_USER_DATA_KEY, JSONValue
from .contract.space_records import Point


def geometry(points_m: Sequence[Point]) -> Any:
    lb_point = stack.load("ladybug_geometry.geometry3d.pointvector")
    lb_polyline = stack.load("ladybug_geometry.geometry3d.polyline")
    points = [lb_point.Point3D(*point) for point in points_m]
    if len(points) == 2:
        return lb_polyline.LineSegment3D.from_end_points(*points)
    return lb_polyline.Polyline3D(points)


def check_runs(model: Any, rows: Sequence[Mapping[str, JSONValue]], type_key: str, type_field: str) -> None:
    """Each reported run is on its Zone's Room in the reloaded model with the length, psi-value, group and quantity the
    run reported, marked under `type_key` with the row's `type_field`. No Room holds a thermal bridge marked with
    `type_key` that the run did not report on it: one on a second Room would count its heat loss twice. A bridge
    without the key is another section's to answer for."""
    by_room = {room.identifier: room.properties.ph.thermal_bridges for room in model.rooms}
    held = {
        (zone_id, bridge.identifier)
        for zone_id, bridges in by_room.items()
        for bridge in bridges.values()
        if type_key in marks(bridge)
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
        if (mark := marks(bridge).get(type_key)) != row.get(type_field):
            raise ValueError(f"thermal bridge {identifier} has {type_key} {mark}, not {row.get(type_field)}")


def marks(bridge: Any) -> Mapping[str, Any]:
    """PH-Composer's own user_data on a bridge."""
    return (bridge.user_data or {}).get(RESERVED_USER_DATA_KEY) or {}
