"""Builds the one Honeybee Model from the sections' attachments (context/CONTRACTS.md, "Translation
sections and artifacts").

Honeybee nests Apertures in Faces, Faces in Rooms and Rooms in the Model, and the Rooms of one Building
Segment share one read-only honeybee-ph `BldgSegment`. A section whose objects belong inside another declares
`attaches = Attachment(host, key)`; the assembly attaches each host level in turn, outermost first, so a Face
exists before anything is attached to it, and a Building Segment once the Rooms that share it are in the Model.
Each host's objects are attached in one call, in id order, so the attaching section can check them together.
A section attached to a Building Segment gets an editable copy of it, which every Room of the Segment shares once
the last such section is done. Model-wide transforms run before the final Room attachments, which retain their
authored coordinates. The assembly names no section and knows no feature: it only follows the declarations.

The canonical model is serialized when it holds a Room and its required attachments and finalizers succeed, even
when other findings keep it from being published, so a run that fails still shows what did translate. A
required section's refusal withholds it, because the Model would then not hold what the sections said. A
section with `required_for_export = False` may be refused: its refused objects are left out of the Model with
a non-blocking finding each, and the Model holds the rest. Its accounting counts what the Model holds, not what
any section reports.
"""

from __future__ import annotations

import json
from collections.abc import Mapping, Sequence
from typing import Any

from . import building_segments, stable_document, stack
from .contract import JSONObject, RecordError
from .result import OBJECT_UNAVAILABLE, Failure, Finding, Translation
from .sections import FACE, FINALIZED_ROOM, HOSTS, MODEL, ROOM, SEGMENT, AttachmentRefused, Section

MODEL_ID = "ph_composer_model"


def assemble(
    translation: Translation,
    sections: Sequence[Section[Any, Any]],
    records: Mapping[str, Sequence[tuple[str, Mapping[str, object]]]],
) -> None:
    """Attach declared objects and finalize geometry before setting `translation.canonical`."""
    attaching = [section for section in sections if section.attaches is not None]
    if not any(section.attaches.host == MODEL for section in attaching if section.attaches):
        return
    hb_model = stack.load("honeybee.model")
    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    model = hb_model.Model(MODEL_ID, units="Meters")
    complete = True
    for level in HOSTS:
        if level == FINALIZED_ROOM and complete and model.rooms:
            complete = _finalize(translation, model, sections, records)
        hosts = _hosts(model, level)
        for section in attaching:
            if section.attaches and section.attaches.host == level:
                attached = _attach(translation, section, hosts, ROOM if level == FINALIZED_ROOM else level)
                complete = complete and (attached or not section.required_for_export)
        if level == SEGMENT:
            building_segments.share(model.rooms, hosts)
    if complete and model.rooms:
        try:
            translation.canonical = _canonical(model)
        except RecordError as error:
            translation.failure = Failure("assembly", "payload.contract", str(error))


def _finalize(
    translation: Translation,
    model: Any,
    sections: Sequence[Section[Any, Any]],
    records: Mapping[str, Sequence[tuple[str, Mapping[str, object]]]],
) -> bool:
    for section in sections:
        try:
            section.finalize_model(model, [raw for _, raw in records[section.id]])
        except RecordError as error:
            translation.failure = Failure("assembly", "payload.contract", f"{section.id}: {error}")
            return False
    return True


def _hosts(model: Any, level: str) -> dict[str, Any]:
    if level == MODEL:
        return {"": model}
    if level == SEGMENT:
        return building_segments.drafts(model.rooms)
    if level in (ROOM, FINALIZED_ROOM):
        return {room.identifier: room for room in model.rooms}
    assert level == FACE
    return {face.identifier: face for room in model.rooms for face in room.faces}


def _attach(translation: Translation, section: Section[Any, Any], hosts: dict[str, Any], level: str) -> bool:
    """Whether every one of the section's objects was attached."""
    attachment = section.attaches
    assert attachment is not None
    groups: dict[str, list[tuple[str, object]]] = {}
    for object_id, translated in sorted(translation.objects(section.id).items()):
        groups.setdefault(attachment.key(translated), []).append((object_id, translated))
    complete = True
    for host_id, items in groups.items():
        host = hosts.get(host_id)
        try:
            if host is None:
                raise RecordError(f"has no emitted host {level} {host_id}")
            section.attach(host, [translated for _, translated in items])
        except RecordError as error:
            complete = False
            refused = error.refused if isinstance(error, AttachmentRefused) else [item for _, item in items]
            translation.findings.extend(
                Finding(OBJECT_UNAVAILABLE, section.id, object_id, str(error), section.required_for_export)
                for object_id, translated in items
                if any(translated is item for item in refused)
            )
    return complete


def _canonical(model: Any) -> JSONObject:
    faces = [face for room in model.rooms for face in room.faces]
    surfaces = sum(1 for face in faces if face.boundary_condition.name == "Surface")
    try:
        document = model.to_dict()
    except Exception as error:
        # honeybee-ph refuses two different systems under one identifier with a ValueError naming both and their
        # Rooms, and honeybee re-raises that as a bare Exception.
        if not isinstance(error.__context__, ValueError):
            raise
        raise RecordError(str(error.__context__)) from error
    stable_document.stabilize(document)
    return {
        "hbjson": json.dumps(document, sort_keys=True, separators=(",", ":")),
        "rooms": len(model.rooms),
        "faces": len(faces),
        "surface_pairs": surfaces // 2,
    }
