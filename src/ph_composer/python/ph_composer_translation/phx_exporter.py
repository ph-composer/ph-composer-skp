"""What the exporters that convert through PHX share (context/TECH_STACK.md, "The exporter seam"): the stages that
read the canonical HBJSON and build the PHX project, and how a stage that fails is reported.

Each exporter adds the stage that writes its own file. A stage that raises becomes one `ExporterFailure` naming the
stage, the Zone, Assembly or item the failure stopped at when the traceback identifies one, and the full traceback
with the PHX and honeybee-ph versions. PHX is imported through `stack`, on first use.
"""

from __future__ import annotations

import json
import math
import traceback
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from types import TracebackType
from typing import Any

from . import stack
from .contract import JSONObject
from .exporters import ExporterFailure, ExporterOutput


@dataclass(frozen=True)
class Stage:
    """One PHX step: `run` takes the previous stage's value and returns the next one's."""

    id: str
    #: What the stage does, completing "PHX could not ...".
    action: str
    run: Callable[[Any], Any]


#: Maximum Face IDs named inline in a user-facing summary; full lists stay in failure detail.
MAX_INLINE_FACES = 5


def summarize_faces(face_ids: Sequence[str], limit: int = MAX_INLINE_FACES) -> str:
    """Bounded inline summary of Face identifiers so user messages never truncate recovery text."""
    ordered = sorted(face_ids)
    shown = ordered[:limit]
    extra = len(ordered) - len(shown)
    noun = "Face" if len(ordered) == 1 else "Faces"
    listed = ", ".join(shown)
    if extra > 0:
        return f"{len(ordered)} {noun}: {listed}, and {extra} more"
    return f"{noun} {listed}"


class UnsupportedOpaqueShadingError(RuntimeError):
    """Raised when an HBJSON requests opaque_shading_factor on Faces but the runtime cannot export it."""

    def __init__(self, face_ids: Sequence[str], package: str, minimum_version: str) -> None:
        self.face_ids = tuple(sorted(face_ids))
        summary = summarize_faces(self.face_ids)
        super().__init__(
            f"Reinstall PH-Composer with {package} {minimum_version} or later to export Face opaque shading "
            f"reduction factors ({summary})."
        )

    @property
    def subject(self) -> JSONObject | None:
        return {"kind": "Face", "name": self.face_ids[0]} if self.face_ids else None


def hbjson_opaque_shading_faces(data: object) -> dict[str, float]:
    if not isinstance(data, Mapping):
        return {}
    found: dict[str, float] = {}
    rooms = data.get("rooms")
    if not isinstance(rooms, list):
        return found
    for room in rooms:
        if not isinstance(room, Mapping):
            continue
        faces = room.get("faces")
        if not isinstance(faces, list):
            continue
        for face in faces:
            if not isinstance(face, Mapping):
                continue
            props = face.get("properties")
            ph = props.get("ph") if isinstance(props, Mapping) else None
            value = ph.get("opaque_shading_factor") if isinstance(ph, Mapping) else None
            face_id = face.get("identifier")
            if (
                isinstance(face_id, str)
                and value is not None
                and not isinstance(value, bool)
                and isinstance(value, (int, float))
                and math.isfinite(value)
            ):
                found[face_id] = float(value)
    return found


def _verify_model_opaque_shading(model: Any, requested: Mapping[str, float]) -> None:
    faces = {face.identifier: face for room in getattr(model, "rooms", ()) for face in getattr(room, "faces", ())}
    dropped = []
    for face_id, expected in sorted(requested.items()):
        face = faces.get(face_id)
        ph = getattr(getattr(face, "properties", None), "ph", None) if face is not None else None
        actual = getattr(ph, "opaque_shading_factor", None) if ph is not None else None
        if actual is None or not math.isclose(float(actual), expected, rel_tol=0.0, abs_tol=1e-9):
            dropped.append(face_id)
    if dropped:
        raise UnsupportedOpaqueShadingError(dropped, "honeybee-ph", "2.0.24")


def _model_opaque_shading_faces(model: Any) -> list[str]:
    found: list[str] = []
    for room in getattr(model, "rooms", ()):
        for face in getattr(room, "faces", ()):
            ph = getattr(getattr(face, "properties", None), "ph", None)
            if ph is not None and getattr(ph, "opaque_shading_factor", None) is not None:
                found.append(str(face.identifier))
    return sorted(found)


def _require_phx_opaque_shading_support(face_ids: Sequence[str]) -> None:
    create_building = stack.load("PHX.from_HBJSON.create_building")
    components = stack.load("PHX.model.components")
    if not hasattr(create_building, "get_opaque_shading_factor") or not hasattr(
        components.PhxComponentOpaque(), "opaque_shading_factor"
    ):
        raise UnsupportedOpaqueShadingError(face_ids, "PHX", "2.1.116")


def read_hbjson(hbjson: str) -> Any:
    data = json.loads(hbjson)
    requested = hbjson_opaque_shading_faces(data) if '"opaque_shading_factor"' in hbjson else {}
    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    reader = stack.load("PHX.from_HBJSON.read_HBJSON_file")
    model = reader.convert_hbjson_dict_to_hb_model(data)
    if requested:
        _verify_model_opaque_shading(model, requested)
    return model


def build_project(model: Any) -> Any:
    # Building Segments are parts of one building, so each shades the others; PHX leaves that out unless asked.
    shaded = _model_opaque_shading_faces(model)
    create_project = stack.load("PHX.from_HBJSON.create_project")
    if shaded:
        _require_phx_opaque_shading_support(shaded)
    return create_project.convert_hb_model_to_PhxProject(model, _shade_between_segments=True)


#: The stages every PHX exporter starts with, so their files describe the same building.
READ_HBJSON = Stage("read_hbjson", "read the HBJSON", read_hbjson)
BUILD_PROJECT = Stage("build_project", "build the PHX project", build_project)

#: The longest detail a failure carries into the report; a deep PHX traceback is cut, not dropped.
MAX_DETAIL = 50_000

#: honeybee and PHX classes a failure can stop at, by the PH-Composer term for what they carry.
SUBJECT_KINDS = {
    "Room": "Zone",
    "PhxZone": "Zone",
    "OpaqueConstruction": "Assembly",
    "PhxConstructionOpaque": "Assembly",
    "WindowConstruction": "Window Type",
    "PhxConstructionWindow": "Window Type",
    "Door": "Opaque element",
    "Face": "Face",
    "PhxComponentOpaque": "Face",
    "Aperture": "Window",
    "PhxComponentAperture": "Window",
}
#: Named before the Face that holds it, which PHX passes beside it.
SUB_FACE_TYPES = frozenset({"Aperture", "Door"})


def convert(hbjson: str, stages: Sequence[Stage], label: str) -> ExporterOutput:
    """The last stage's text as the file. `label` is how a message names that file, such as METr."""
    value: Any = hbjson
    for stage in stages:
        try:
            value = stage.run(value)
        except Exception as error:  # every PHX failure is reported by its stage
            raise failure(stage, error, label) from error
    return ExporterOutput(str(value).encode("utf-8"), software=versions())


def failure(stage: Stage, error: BaseException, label: str) -> ExporterFailure:
    trace = "".join(traceback.format_exception(type(error), error, error.__traceback__))
    detail = f"{versions()}\n{trace}"
    if len(detail) > MAX_DETAIL:
        detail = detail[:MAX_DETAIL] + "\n[detail truncated]"
    if isinstance(error, stack.StackUnavailable):
        message = f"This runtime does not carry PHX, so no {label} file was written."
        return ExporterFailure(stage.id, message, None, detail)
    if isinstance(error, UnsupportedOpaqueShadingError):
        affected = "Affected Faces: " + ", ".join(error.face_ids)
        full_detail = f"{versions()}\n{affected}\n{trace}"
        if len(full_detail) > MAX_DETAIL:
            full_detail = full_detail[:MAX_DETAIL] + "\n[detail truncated]"
        return ExporterFailure(stage.id, str(error), error.subject, full_detail)
    found = subject(error)
    at = f' at {found["kind"]} "{found["name"]}"' if found else ""
    message = f"PHX could not {stage.action}{at} ({type(error).__name__})."
    return ExporterFailure(stage.id, message, found, detail)


def subject(error: BaseException) -> JSONObject | None:
    """The innermost frame's named honeybee or PHX object; best effort, so a name that cannot be read is
    no subject rather than a second failure."""
    try:
        for frame_locals in reversed(frames(error.__traceback__)):
            for value in sorted(frame_locals.values(), key=lambda value: type(value).__name__ not in SUB_FACE_TYPES):
                if (kind := SUBJECT_KINDS.get(type(value).__name__)) and (name := display_name(value)):
                    return {"kind": kind, "name": name}
    except Exception:  # noqa: BLE001 - a subject is a courtesy; the stage and detail still report the failure
        return None
    return None


def frames(trace: TracebackType | None) -> list[dict[str, Any]]:
    found: list[dict[str, Any]] = []
    while trace is not None:
        found.append(dict(trace.tb_frame.f_locals))
        trace = trace.tb_next
    return found


def display_name(value: Any) -> str | None:
    for attribute in ("display_name", "identifier"):
        if isinstance(name := getattr(value, attribute, None), str) and name:
            return name
    return None


def versions() -> str:
    """The wheels the runtime unpacked keep their metadata, so the installed versions read back."""
    from importlib import metadata

    found = []
    for distribution in ("PHX", "honeybee-ph"):
        try:
            found.append(f"{distribution} {metadata.version(distribution)}")
        except metadata.PackageNotFoundError:
            found.append(f"{distribution} unknown")
    return ", ".join(found)
