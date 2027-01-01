"""The WUFI-Passive exporter: canonical HBJSON to a WUFI-Passive XML file through PHX (context/TECH_STACK.md, "The
exporter seam"). It shares the stages that read the HBJSON and build the PHX project with the other PHX exporters
(phx_exporter.py) and adds the one that writes the XML."""

from __future__ import annotations

import json
import re
from collections.abc import Mapping, Sequence
from typing import Any

from . import phx_exporter, stack
from .contract import JSONValue
from .exporters import Exporter, ExporterOutput
from .phx_exporter import BUILD_PROJECT, READ_HBJSON, Stage

#: What an XML 1.0 file cannot hold, even escaped. PHX writes a name's text as it is.
FORBIDDEN = re.compile("[^\t\n\r\u0020-\ud7ff\ue000-\ufffd\U00010000-\U0010ffff]")


class ControlCharacterInName(ValueError):
    """A name holds a character that would make the whole file unreadable."""


def write_wufi(project: Any) -> str:
    # WUFI-Passive does not take 200 kW or more of cooling in one system. PHX's own command splits it over more
    # systems before it writes the file, and the writer alone does not.
    split = stack.load("PHX.to_WUFI_XML._bug_fixes").split_cooling_into_multiple_systems(project)
    xml = stack.load("PHX.to_WUFI_XML.xml_builder").generate_WUFI_XML_from_object(split)
    if found := FORBIDDEN.search(xml):
        line = xml[xml.rfind("\n", 0, found.start()) + 1 :].split("\n", 1)[0].strip()
        raise ControlCharacterInName(f"U+{ord(found[0]):04X} in {line!r}. Type that name again without it.")
    return str(xml)


STAGES: tuple[Stage, ...] = (READ_HBJSON, BUILD_PROJECT, Stage("write_wufi", "write the WUFI-Passive XML", write_wufi))


def convert(hbjson: str, options: Mapping[str, JSONValue], stages: Sequence[Stage] = STAGES) -> ExporterOutput:
    shaded = (
        sorted(phx_exporter.hbjson_opaque_shading_faces(json.loads(hbjson)))
        if '"opaque_shading_factor"' in hbjson
        else []
    )
    output = phx_exporter.convert(hbjson, stages, "WUFI-Passive")
    if not shaded:
        return output
    summary = phx_exporter.summarize_faces(shaded)
    finding = (
        f"WUFI-Passive XML does not carry Face opaque shading reduction factors ({summary}); "
        "these overrides are written to HBJSON and METr JSON only."
    )
    return ExporterOutput(output.content, findings=(*output.findings, finding), software=output.software)


WUFI = Exporter(name="wufi", format="WUFI-Passive XML", suffix=".wufi.xml", run=convert)
