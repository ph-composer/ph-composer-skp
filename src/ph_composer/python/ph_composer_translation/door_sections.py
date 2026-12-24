"""The elements of a Window Type that export as opaque: a door, through-wall equipment or a panel.

Each is one opaque honeybee `Door` in its host Face, so the Face keeps its outline and identifier and PHX takes the
Door's area out of the Wall. Its one no-mass material holds the element's U-value less the air films, which honeybee
and PHX add themselves. `is_exterior_door` is always written: honeybee-ph's own default is true, which would mark a
louver as a door.

A Door has no place for an installation psi-value, so those leave as thermal bridges on the Zone's Room, one for all
equal sides, with a quantity. Both sections are required for export: a missing one would understate the heat loss."""

from __future__ import annotations

import hashlib
import json
import math
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

from . import stack
from .conformance import result_rows
from .contract import RESERVED_USER_DATA_KEY, JSONValue, RecordError
from .contract.door_records import DoorRecord, OpaqueInstallRecord
from .model_sections import FACES, ZONE_SECTION_ID, TranslatedZone
from .room_bridges import check_runs, geometry
from .sections import FACE, MODEL, Attachment, Inputs, Requirement, Section
from .sub_faces import (
    FIT_TOLERANCE_M,
    HOST_ANGLE_TOLERANCE_DEGREES,
    HOST_FACE_TYPES,
    check_drawn_overlap,
    fitted,
    host_face,
)
from .window_sections import APERTURES, TranslatedAperture

DOOR_SECTION_ID = "ph_composer.windows.export.doors"
OPAQUE_INSTALL_SECTION_ID = "ph_composer.windows.export.opaque_installs"
ZONES = Requirement(ZONE_SECTION_ID, TranslatedZone)
#: The air films in a U-value in m2K/W, by the host Face's type: 0.04 outside, and 0.13 or 0.10 inside.
FILMS_M2K_W = {"Wall": 0.17, "RoofCeiling": 0.14}
#: What PHX writes for every window, so an element takes the same sun by either route. honeybee's default is 0.7.
SOLAR_ABSORPTANCE = 0.4
#: honeybee-ph's group for a bridge to outside air.
INSTALL_GROUP = "15-Ambient"
#: The one user_data key the install section writes, declared by the Ruby contributor's `user_data_keys`.
INSTALL_ID_KEY = "psi_install_type_id"


@dataclass(frozen=True)
class TranslatedDoor:
    source: DoorRecord
    #: The element's Face3D as extracted; `door` is drawn in from it where it meets its host's edge.
    drawn: Any
    door: Any
    #: The Apertures that name the same host Face.
    beside: tuple[TranslatedAperture, ...]


@dataclass
class TranslatedOpaqueInstall:
    source: OpaqueInstallRecord
    bridge: Any
    #: Whether `attach` added it to its Room; a refused bridge is not in the model.
    attached: bool = False


def _host_face_id(item: TranslatedAperture) -> str:
    return item.source.host_face_id


class DoorSection(Section[DoorRecord, TranslatedDoor]):
    id = DOOR_SECTION_ID
    versions = frozenset({1})
    object_type = TranslatedDoor
    # Apertures attach first, so `attach` sees every opening of the Face.
    requires = (FACES, APERTURES)
    attaches = Attachment(FACE, lambda item: item.source.host_face_id)

    def read(self, raw: Mapping[str, object]) -> DoorRecord:
        return DoorRecord.read(raw)

    def translate(self, record: DoorRecord, inputs: Inputs) -> TranslatedDoor:
        host = host_face(inputs, record.host_face_id, record.zone_id, f"opaque element {record.id}")
        stack.load("honeybee_energy._extend_honeybee")
        stack.load("honeybee_ph")
        hb_door = stack.load("honeybee.door")
        try:
            drawn, shape = fitted(record.polygon, host, "an opaque element")
            door = hb_door.Door(record.id, shape)
            door.display_name = record.name
            if record.user_data:
                door.user_data = dict(record.user_data)
            door.properties.energy.construction = construction(record.u_w_m2k, host.face_type)
            door.properties.ph.is_exterior_door = record.is_exterior_door
        except (AssertionError, ValueError) as error:
            raise RecordError(f"opaque element {record.id} could not be built: {error}") from error
        return TranslatedDoor(record, drawn, door, inputs.group(APERTURES, _host_face_id, record.host_face_id))

    def attach(self, host: Any, objects: Sequence[TranslatedDoor]) -> None:
        """Checks a Face's Doors together, against each other and the openings it holds, before it adds any.
        honeybee has no way to take one Door off a Face, and `remove_doors` detaches the Face's Apertures."""
        windows = {item.source.id: item.drawn for door in objects for item in door.beside}
        held = [windows.get(sub_face.identifier, sub_face.geometry) for sub_face in host.sub_faces]
        angle_tolerance = math.radians(HOST_ANGLE_TOLERANCE_DEGREES)
        try:
            for item in objects:
                if not host.geometry.is_sub_face(item.door.geometry, FIT_TOLERANCE_M, angle_tolerance):
                    raise ValueError(f"{item.source.id} is not in its plane and inside its edges")
            check_drawn_overlap(host, [*held, *(item.drawn for item in objects)], "openings")
        except ValueError as error:
            raise RecordError(f"opaque element host {host.identifier} could not be built: {error}") from error
        for item in objects:
            host.add_door(item.door)

    def result_fields(self, objects: Mapping[str, TranslatedDoor]) -> Mapping[str, JSONValue]:
        attached = [item for _, item in sorted(objects.items()) if item.door.has_parent]
        hosts = {item.source.host_face_id: (item.door.parent, item.source.zone_id) for item in attached}
        elements: list[JSONValue] = [door_row(item) for item in attached]
        faces: list[JSONValue] = [face_row(face, zone_id) for _, (face, zone_id) in sorted(hosts.items())]
        return {"opaque_elements": elements, "opaque_face_areas": faces}

    def conformance(self, model: Any, fields: Mapping[str, JSONValue]) -> None:
        """Each reported element is one opaque Door in its host Face in the reloaded model, with the area,
        resistance and exterior door flag the run reported. A Door no row names is another section's."""
        held: dict[str, list[tuple[Any, Any, Any]]] = {}
        for room in model.rooms:
            for face in room.faces:
                for door in face.doors:
                    held.setdefault(door.identifier, []).append((room, face, door))
        hosts: dict[str, Any] = {}
        for row in result_rows(fields, "opaque_elements"):
            identifier = str(row.get("identifier"))
            found = held.get(identifier, [])
            if len(found) != 1:
                raise ValueError(f"the model holds {len(found)} Doors for opaque element {identifier}")
            room, face, door = found[0]
            if (room.identifier, face.identifier) != (row.get("zone_id"), row.get("face_id")):
                raise ValueError(f"opaque element {identifier} is in Face {face.identifier} of {room.identifier}")
            check_door(row, face.type.name, door)
            hosts[face.identifier] = face
        for face in hosts.values():
            if face.boundary_condition.name != "Outdoors" or face.type.name not in HOST_FACE_TYPES:
                raise ValueError(f"opaque elements have an ineligible parent {face.identifier}")
            face.check_doors_valid(FIT_TOLERANCE_M, HOST_ANGLE_TOLERANCE_DEGREES)
            face.check_sub_faces_overlapping(tolerance=FIT_TOLERANCE_M)


def construction(u_w_m2k: float, face_type: str) -> Any:
    """The one-layer construction of a U-value in a Face type. Its identifiers and names come from everything
    that shapes it, so equal elements share it and one identifier never names two."""
    material_r = resistance(u_w_m2k, face_type)
    if not 0 < material_r < math.inf:
        raise ValueError(f"U-value {u_w_m2k} leaves no finite resistance")
    energy_material = stack.load("honeybee_energy.material.opaque")
    energy_construction = stack.load("honeybee_energy.construction.opaque")
    signature = (u_w_m2k, face_type, FILMS_M2K_W[face_type], SOLAR_ABSORPTANCE)
    digest = hashlib.sha256(json.dumps(signature, separators=(",", ":")).encode()).hexdigest()[:32]
    name = f"Opaque element, U {u_w_m2k:g} W/m2K, {face_type}"
    material = energy_material.EnergyMaterialNoMass("dmat_" + digest, material_r, solar_absorptance=SOLAR_ABSORPTANCE)
    material.display_name = name
    built = energy_construction.OpaqueConstruction("dcon_" + digest, [material])
    built.display_name = name
    return built


def resistance(u_w_m2k: float, face_type: str) -> float:
    """The material's own resistance in m2K/W, the U-value's air films taken out."""
    return 1 / u_w_m2k - FILMS_M2K_W[face_type]


def door_row(item: TranslatedDoor) -> dict[str, JSONValue]:
    """One exported element as the report lists it."""
    source = item.source
    return {
        "identifier": source.id,
        "unit_id": source.unit_id,
        "type_id": source.type_id,
        "type_name": source.type_name,
        "zone_id": source.zone_id,
        "face_id": source.host_face_id,
        "is_exterior_door": source.is_exterior_door,
        "u_w_m2k": source.u_w_m2k,
        "area_m2": float(item.door.area),
    }


def face_row(face: Any, zone_id: str) -> dict[str, JSONValue]:
    """What a Face that holds a Door keeps, its Apertures counted too: the Apertures section lists only the Faces that
    hold an Aperture."""
    glazed = sum(aperture.area for aperture in face.apertures)
    opaque = sum(door.area for door in face.doors)
    return {
        "face_id": face.identifier,
        "zone_id": zone_id,
        "gross_area_m2": face.area,
        "glazed_area_m2": glazed,
        "opaque_element_area_m2": opaque,
        "net_area_m2": face.area - glazed - opaque,
    }


def check_door(row: Mapping[str, JSONValue], face_type: str, door: Any) -> None:
    identifier = door.identifier
    door.check_planar(tolerance=FIT_TOLERANCE_M)
    if door.is_glass or door.properties.ph.is_exterior_door is not row.get("is_exterior_door"):
        raise ValueError(f"opaque element {identifier} reads back with another exterior door flag, or as glass")
    u_w_m2k, area_m2 = row.get("u_w_m2k"), row.get("area_m2")
    materials = door.properties.energy.construction.materials
    if not (
        isinstance(u_w_m2k, (int, float))
        and len(materials) == 1
        and math.isclose(materials[0].r_value, resistance(u_w_m2k, face_type), rel_tol=1e-9)
    ):
        raise ValueError(f"opaque element {identifier} does not read back with U-value {u_w_m2k}")
    if not isinstance(area_m2, (int, float)) or not math.isclose(door.area, area_m2, rel_tol=1e-9, abs_tol=1e-9):
        raise ValueError(f"opaque element {identifier} reads back at {door.area} m2, the run reported {area_m2}")


class OpaqueInstallSection(Section[OpaqueInstallRecord, TranslatedOpaqueInstall]):
    id = OPAQUE_INSTALL_SECTION_ID
    versions = frozenset({1})
    object_type = TranslatedOpaqueInstall
    requires = (ZONES,)
    # At the Model, once its Rooms are there: honeybee-ph keeps one bridge per identifier in the whole Model.
    attaches = Attachment(MODEL)

    def read(self, raw: Mapping[str, object]) -> OpaqueInstallRecord:
        return OpaqueInstallRecord.read(raw)

    def translate(self, record: OpaqueInstallRecord, inputs: Inputs) -> TranslatedOpaqueInstall:
        inputs.get(ZONES, record.zone_id)
        thermal_bridge = stack.load("honeybee_energy_ph.construction.thermal_bridge")
        try:
            bridge = thermal_bridge.PhThermalBridge(record.id, geometry(record.points_m))
            bridge.display_name = record.display_name
            bridge.psi_value = record.psi_w_mk
            bridge.group_type = INSTALL_GROUP
            bridge.quantity = record.quantity
            bridge.user_data = {RESERVED_USER_DATA_KEY: {INSTALL_ID_KEY: record.install_id}}
        except (AssertionError, ValueError) as error:
            raise RecordError(f"opaque install {record.id} could not be built: {error}") from error
        return TranslatedOpaqueInstall(record, bridge)

    def attach(self, host: Any, objects: Sequence[TranslatedOpaqueInstall]) -> None:
        """Adds every bridge beside what the Rooms hold, or none. An identifier that any Room holds, or that two
        records share, is refused: honeybee-ph would keep one of two equal bridges and lose the other's heat loss."""
        rooms = {room.identifier: room.properties.ph for room in host.rooms}
        added: dict[str, list[Any]] = {}
        for item in objects:
            if item.source.zone_id not in rooms:
                raise RecordError(f"opaque install {item.source.id} has no emitted Room {item.source.zone_id}")
            added.setdefault(item.source.zone_id, []).append(item.bridge)
        held = {zone_id: ph.thermal_bridges for zone_id, ph in rooms.items()}
        try:
            wanted = {**held, **{zone_id: held[zone_id].with_added(bridges) for zone_id, bridges in added.items()}}
        except ValueError as error:
            raise RecordError(f"the Model cannot take its opaque installs: {error}") from error
        before, after = ({key for bridges in runs.values() for key in bridges} for runs in (held, wanted))
        if len(after) != len(before) + len(objects):
            raise RecordError("two thermal bridges of the Model share an identifier")
        for zone_id in added:
            rooms[zone_id].thermal_bridges = wanted[zone_id]
        for item in objects:
            item.attached = True

    def result_fields(self, objects: Mapping[str, TranslatedOpaqueInstall]) -> Mapping[str, JSONValue]:
        rows: list[JSONValue] = [install_row(item) for _, item in sorted(objects.items()) if item.attached]
        return {"opaque_install_runs": rows}

    def conformance(self, model: Any, fields: Mapping[str, JSONValue]) -> None:
        check_runs(model, result_rows(fields, "opaque_install_runs"), INSTALL_ID_KEY, "install_id")


def install_row(item: TranslatedOpaqueInstall) -> dict[str, JSONValue]:
    """One exported bridge as the report lists it: psi times length times quantity is its heat loss in W/K."""
    source, length = item.source, float(item.bridge.length)
    return {
        "identifier": source.id,
        "display_name": source.display_name,
        "zone_id": source.zone_id,
        "type_id": source.type_id,
        "type_name": source.type_name,
        "install_id": source.install_id,
        "install_name": source.install_name,
        "group": INSTALL_GROUP,
        "psi_w_mk": source.psi_w_mk,
        "quantity": source.quantity,
        "length_m": length,
        "heat_loss_w_k": source.psi_w_mk * length * source.quantity,
    }
