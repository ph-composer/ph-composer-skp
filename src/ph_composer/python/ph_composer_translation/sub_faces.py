"""What Apertures and Doors share: the Face each may sit in, how far one may pass that Face's edge and how far two
may overlap. The tolerance is the preflight's (`Windows::Placement::Polygons::TOLERANCE_M`)."""

from __future__ import annotations

import math
from collections.abc import Sequence
from typing import Any

from . import stack
from .contract import RecordError
from .contract.space_records import Polygon
from .model_sections import FACES, FaceSpec
from .sections import Inputs

#: The Face types an Aperture or a Door may sit in.
HOST_FACE_TYPES = ("Wall", "RoofCeiling")
#: How far an opening may pass its host Face's edge and still fit, and how far two may overlap.
FIT_TOLERANCE_M = 1e-6
HOST_ANGLE_TOLERANCE_DEGREES = 0.001
#: Just past the tolerance, so an opening that far over its Face's edge is drawn in to clearly inside it.
CONTACT_INSET_M = 1.01 * FIT_TOLERANCE_M


def host_face(inputs: Inputs, host_face_id: str, zone_id: str, label: str) -> FaceSpec:
    """The emitted Outdoors Wall or RoofCeiling of `zone_id` that `label`, such as `aperture ap_0`, sits in."""
    host = inputs.get(FACES, host_face_id)
    if host.zone_id != zone_id:
        raise RecordError(f"{label} host {host.identifier} is not a Face of Zone {zone_id}")
    if host.omission or host.boundary_condition != "Outdoors" or host.face_type not in HOST_FACE_TYPES:
        raise RecordError(f"{label} host {host.identifier} must be an emitted Outdoors Wall or RoofCeiling")
    return host


def fitted(polygon: Polygon, host: FaceSpec, kind: str) -> tuple[Any, Any]:
    """The opening's Face3D as extracted, and the one to export (`clear_of_edges`). `ValueError` when it is no
    flat, simple polygon."""
    lb_face = stack.load("ladybug_geometry.geometry3d.face")
    lb_point = stack.load("ladybug_geometry.geometry3d.pointvector")
    drawn = lb_face.Face3D([lb_point.Point3D(*point) for point in polygon])
    drawn.check_planar(FIT_TOLERANCE_M)
    if drawn.area <= 1e-10 or drawn.is_self_intersecting:
        raise ValueError(f"{kind} must have positive area and a simple polygon")
    outline, *holes = ([lb_point.Point3D(*point) for point in loop] for loop in host.loops_m)
    return drawn, clear_of_edges(drawn, lb_face.Face3D(outline, holes=holes or None))


def check_drawn_overlap(host: Any, drawn: Sequence[Any], kinds: str) -> None:
    """Refuses openings that overlap as drawn, which drawing one of them in could hide."""
    polygon = stack.load("ladybug_geometry.geometry2d.polygon").Polygon2D
    plane = host.geometry.plane
    outlines = [polygon([plane.xyz_to_xy(point) for point in face.boundary]) for face in drawn]
    if any(len(group) > 1 for group in polygon.group_by_overlap(outlines, FIT_TOLERANCE_M)):
        raise ValueError(f"its {kinds} overlap as drawn")


def clear_of_edges(opening: Any, host: Any) -> Any:
    """The opening as drawn, or, when it fits its host Face only within the tolerance, drawn in by
    CONTACT_INSET_M on every side.

    honeybee takes a tolerance for the plane alone: an opening that so much as touches its Face's edge, as a
    door on the floor line does, is not bounded by it. Every reader of the HBJSON makes that test, so the
    opening moves rather than the test. One that is really outside comes back as drawn, for `attach` to refuse.
    """
    angle_tolerance = math.radians(HOST_ANGLE_TOLERANCE_DEGREES)
    if host.is_sub_face(opening, FIT_TOLERANCE_M, angle_tolerance) or not _corners_fit(opening, host):
        return opening
    judged, moved = (_drawn_in(opening, distance) for distance in (FIT_TOLERANCE_M, CONTACT_INSET_M))
    fits = all(host.is_sub_face(face, FIT_TOLERANCE_M, angle_tolerance) for face in (judged, moved))
    return moved if fits else opening


def _drawn_in(opening: Any, distance: float) -> Any:
    plane = opening.plane
    return type(opening)([plane.xy_to_xyz(point) for point in opening.polygon2d.offset(distance)], plane)


def _corners_fit(opening: Any, host: Any) -> bool:
    """Whether no drawn corner is past the host Face's edge, or into a hole, by more than the tolerance. Drawing
    the sides in holds each side to it, but moves a corner on a sloped edge farther."""
    outline, holes = host.boundary_polygon2d, host.hole_polygon2d or ()
    corners = [host.plane.xyz_to_xy(point) for point in opening.boundary]
    return all(_on_edge(corner, outline) or outline.is_point_inside_bound_rect(corner) for corner in corners) and all(
        _on_edge(corner, hole) or not hole.is_point_inside_bound_rect(corner) for hole in holes for corner in corners
    )


def _on_edge(point: Any, polygon: Any) -> bool:
    """The preflight's edge contact (`Polygons.on_edge?`): within the tolerance of an edge's line and of its bounds."""
    reach = FIT_TOLERANCE_M
    return any(
        abs(edge.v.determinant(point - edge.p)) <= reach * edge.length
        and edge.min.x - reach <= point.x <= edge.max.x + reach
        and edge.min.y - reach <= point.y <= edge.max.y + reach
        for edge in polygon.segments
    )
