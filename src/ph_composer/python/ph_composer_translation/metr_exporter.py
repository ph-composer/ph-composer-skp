"""The METr exporter: canonical HBJSON to a METr JSON file through PHX (context/TECH_STACK.md, "The exporter
seam"). It shares the stages that read the HBJSON and build the PHX project with the other PHX exporters
(phx_exporter.py) and adds the one that writes METr JSON."""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import Any

from . import phx_exporter, stack
from .contract import JSONValue
from .exporters import Exporter, ExporterOutput
from .phx_exporter import BUILD_PROJECT, READ_HBJSON, Stage


def write_metr(project: Any) -> str:
    return stack.load("PHX.to_METr_JSON.metr_builder").generate_metr_json_text(project)


STAGES: tuple[Stage, ...] = (READ_HBJSON, BUILD_PROJECT, Stage("write_metr", "write the METr JSON", write_metr))


def convert(hbjson: str, options: Mapping[str, JSONValue], stages: Sequence[Stage] = STAGES) -> ExporterOutput:
    return phx_exporter.convert(hbjson, stages, "METr")


METR = Exporter(name="metr", format="METr JSON", suffix=".metr.json", run=convert)
