"""The METr exporter: canonical HBJSON to a METr JSON file through PHX (context/TECH_STACK.md, "The exporter
seam").

PHX runs in three named stages. A stage that raises becomes one `ExporterFailure` naming the stage, the Zone,
Assembly or item the failure stopped at when the traceback or the exception identifies one, and the full
traceback with the PHX and honeybee-ph versions. PHX is imported through `stack`, on first use.
"""

from __future__ import annotations

import json
import traceback
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from types import TracebackType
from typing import Any

from . import stack
from .contract import JSONObject, JSONValue
from .exporters import Exporter, ExporterFailure, ExporterOutput


@dataclass(frozen=True)
class Stage:
    """One PHX step: `run` takes the previous stage's value and returns the next one's."""

    id: str
    #: What the stage does, completing "PHX could not ...".
    action: str
    run: Callable[[Any], Any]


def read_hbjson(hbjson: str) -> Any:
    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    reader = stack.load("PHX.from_HBJSON.read_HBJSON_file")
    return reader.convert_hbjson_dict_to_hb_model(json.loads(hbjson))


def build_project(model: Any) -> Any:
    # Building Segments are parts of one building, so each shades the others; PHX leaves that out unless asked.
    create_project = stack.load("PHX.from_HBJSON.create_project")
    return create_project.convert_hb_model_to_PhxProject(model, _shade_between_segments=True)


def write_metr(project: Any) -> str:
    return stack.load("PHX.to_METr_JSON.metr_builder").generate_metr_json_text(project)


STAGES: tuple[Stage, ...] = (
    Stage("read_hbjson", "read the HBJSON", read_hbjson),
    Stage("build_project", "build the PHX project", build_project),
    Stage("write_metr", "write the METr JSON", write_metr),
)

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
    "Face": "Face",
    "PhxComponentOpaque": "Face",
    "Aperture": "Window",
    "PhxComponentAperture": "Window",
}


def convert(hbjson: str, options: Mapping[str, JSONValue], stages: Sequence[Stage] = STAGES) -> ExporterOutput:
    value: Any = hbjson
    for stage in stages:
        try:
            value = stage.run(value)
        except Exception as error:  # every PHX failure is reported by its stage
            raise failure(stage, error) from error
    return ExporterOutput(str(value).encode("utf-8"), software=versions())


def failure(stage: Stage, error: BaseException) -> ExporterFailure:
    trace = "".join(traceback.format_exception(type(error), error, error.__traceback__))
    detail = f"{versions()}\n{trace}"
    if len(detail) > MAX_DETAIL:
        detail = detail[:MAX_DETAIL] + "\n[detail truncated]"
    if isinstance(error, stack.StackUnavailable):
        return ExporterFailure(stage.id, "This runtime does not carry PHX, so no METr file was written.", None, detail)
    found = subject(error)
    at = f' at {found["kind"]} "{found["name"]}"' if found else ""
    message = f"PHX could not {stage.action}{at} ({type(error).__name__})."
    return ExporterFailure(stage.id, message, found, detail)


def subject(error: BaseException) -> JSONObject | None:
    """The innermost frame's named honeybee or PHX object; best effort, so a name that cannot be read is
    no subject rather than a second failure."""
    try:
        for frame_locals in reversed(frames(error.__traceback__)):
            for value in frame_locals.values():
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


METR = Exporter(name="metr", format="METr JSON", suffix=".metr.json", run=convert)
