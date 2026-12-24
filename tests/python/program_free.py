"""For tests of Zones, Faces and Windows that rewrite a fixture's Zones: the Program sections emptied, since their
records name the fixture's own Rooms and Building Segments (context/CONTRACTS.md, "Program export"). A fixture older
than the Window sections takes them empty from `without_windows`."""

from __future__ import annotations

from typing import Any

from ph_composer_translation.program_sections import (
    PROGRAM_TYPES_SECTION_ID,
    ROOMS_SECTION_ID,
    SCHEDULES_SECTION_ID,
    SET_POINTS_SECTION_ID,
    ProgramTypeSection,
    RoomProgramSection,
    ScheduleSection,
    SetPointSection,
)

#: Each Program section and the version it reads.
PROGRAM_SECTIONS = {
    SCHEDULES_SECTION_ID: 1,
    PROGRAM_TYPES_SECTION_ID: 1,
    ROOMS_SECTION_ID: 4,
    SET_POINTS_SECTION_ID: 4,
}
#: Each Building-Segment section and the version it reads.
SEGMENT_SECTIONS = {
    "ph_composer.certification.export.segments": 5,
    "ph_composer.foundation_interface.export.interfaces": 1,
    "ph_composer.programs.export.airtightness": 1,
    "ph_composer.mechanical.export.segments": 1,
}

#: Every section the Windows feature exports, all version 1.
WINDOW_SECTIONS = (
    "ph_composer.windows.export.window_constructions",
    "ph_composer.windows.export.apertures",
    "ph_composer.windows.export.doors",
    "ph_composer.windows.export.opaque_installs",
)


def without_windows(document: dict[str, Any]) -> dict[str, Any]:
    """`document` with every Window section present and empty."""
    document["sections"].update({section: {"version": 1, "records": []} for section in WINDOW_SECTIONS})
    return document


def without_programs(document: dict[str, Any]) -> dict[str, Any]:
    """`document` with every Program section present and empty."""
    document["sections"].update(
        {section: {"version": version, "records": []} for section, version in PROGRAM_SECTIONS.items()}
    )
    return document


def without_segments(document: dict[str, Any]) -> dict[str, Any]:
    """`document` with Program and Building-Segment sections emptied for tests that rewrite Zones."""
    without_programs(document)
    document["sections"].update(
        {section: {"version": version, "records": []} for section, version in SEGMENT_SECTIONS.items()}
    )
    return document


def program_sections() -> tuple[Any, ...]:
    """The four Program sections, for a test that lists its sections by hand."""
    return (ScheduleSection(), ProgramTypeSection(), RoomProgramSection(), SetPointSection())
