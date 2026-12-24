"""Detached values for the elements of a Window Type that export as opaque: each one's outline and U-value, and the
installation psi-values round them (context/CONTRACTS.md, "Translation sections and artifacts")."""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass, field

from . import JSONObject, RecordError, as_number, as_text, bounded, user_data, whole
from .space_records import Point, Polygon, point, polygon, rows

#: The highest U-value an opaque element takes: the export takes the wall's 0.17 m2K/W of air films out of it, so at
#: 5.88 there is no material left.
MAX_U_W_M2K = 5.5


@dataclass(frozen=True)
class DoorRecord:
    #: Also the honeybee `Door`'s identifier.
    id: str
    unit_id: str
    type_id: str
    type_name: str
    element_id: str
    name: str
    host_face_id: str
    zone_id: str
    #: The whole element's U-value, air films included.
    u_w_m2k: float
    #: True for an opaque door only: through-wall equipment and a panel are Doors in honeybee alone.
    is_exterior_door: bool
    polygon: Polygon
    user_data: JSONObject = field(default_factory=dict)

    @classmethod
    def read(cls, raw: Mapping[str, object]) -> DoorRecord:
        identifier = as_text(raw.get("id"), "opaque element id")
        label = f"opaque element {identifier}"
        exterior = raw.get("is_exterior_door")
        if not isinstance(exterior, bool):
            raise RecordError(f"{label} is_exterior_door must be true or false")
        return cls(
            id=identifier,
            unit_id=as_text(raw.get("unit_id"), f"{label} unit_id"),
            type_id=as_text(raw.get("type_id"), f"{label} type_id"),
            type_name=as_text(raw.get("type_name"), f"{label} type_name"),
            element_id=as_text(raw.get("element_id"), f"{label} element_id"),
            name=as_text(raw.get("name"), f"{label} name"),
            host_face_id=as_text(raw.get("host_face_id"), f"{label} host_face_id"),
            zone_id=as_text(raw.get("zone_id"), f"{label} zone_id"),
            u_w_m2k=bounded(raw.get("u_w_m2k"), f"{label} u_w_m2k", 0, MAX_U_W_M2K, above=True),
            is_exterior_door=exterior,
            polygon=polygon(raw.get("polygon_m"), f"{label} polygon_m"),
            user_data=user_data(raw.get("user_data"), label),
        )


@dataclass(frozen=True)
class OpaqueInstallRecord:
    """The equal sides of a Zone's opaque elements: one length and one psi-value, `quantity` times."""

    #: Also the `PhThermalBridge`'s identifier.
    id: str
    display_name: str
    zone_id: str
    #: The Window Type.
    type_id: str
    type_name: str
    install_id: str
    install_name: str
    #: Signed, as on a window.
    psi_w_mk: float
    #: How many equal sides there are.
    quantity: int
    #: The ends of one of the sides, in world metres. The others differ from it in place only.
    points_m: tuple[Point, Point]

    @classmethod
    def read(cls, raw: Mapping[str, object]) -> OpaqueInstallRecord:
        identifier = as_text(raw.get("id"), "opaque install id")
        label = f"opaque install {identifier}"
        ends = [point(value, label) for value in rows(raw.get("points_m"), f"{label} points_m")]
        if len(ends) != 2 or ends[0] == ends[1]:
            raise RecordError(f"{label} points_m must be the two ends of a side")
        return cls(
            id=identifier,
            display_name=as_text(raw.get("display_name"), f"{label} display_name"),
            zone_id=as_text(raw.get("zone_id"), f"{label} zone_id"),
            type_id=as_text(raw.get("type_id"), f"{label} type_id"),
            type_name=as_text(raw.get("type_name"), f"{label} type_name"),
            install_id=as_text(raw.get("install_id"), f"{label} install_id"),
            install_name=as_text(raw.get("install_name"), f"{label} install_name"),
            psi_w_mk=as_number(raw.get("psi_w_mk"), f"{label} psi_w_mk"),
            quantity=whole(raw.get("quantity"), f"{label} quantity", minimum=1),
            points_m=(ends[0], ends[1]),
        )
