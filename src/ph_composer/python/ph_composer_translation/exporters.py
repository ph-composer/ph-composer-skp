"""Exporters: a second consumer of the canonical HBJSON (context/TECH_STACK.md, "The exporter seam").

An exporter receives the HBJSON text and the user's explicit options, and nothing else: not the
extraction, not the result document, not the Model. It returns one output and its own findings, or
raises `ExporterFailure`. Whatever it raises, `run_exporter` returns a failed output, so an exporter
can never fail the canonical HBJSON/report pair.
"""

from __future__ import annotations

import base64
import copy
import json
import re
import traceback
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, field

from .contract import JSONObject, JSONValue

#: The stage of a failure the exporter did not describe itself.
UNKNOWN_STAGE = "unknown"

#: The one rule for an exporter's name, which the host's export task and preflight findings use too
#: (context/CONTRACTS.md, "Exporter names"): a lowercase letter, then lowercase letters, digits or underscores.
NAME_PATTERN = re.compile(r"[a-z][a-z0-9_]*")


class ExporterFailure(Exception):
    """Why an exporter wrote nothing: the stage it stopped in, one plain sentence, the Zone, Assembly or
    item it stopped at when known (`{"kind": ..., "name": ...}`), and the full detail for the report."""

    def __init__(self, stage: str, message: str, subject: JSONObject | None = None, detail: str = "") -> None:
        super().__init__(message)
        self.stage = stage
        self.message = message
        self.subject = subject
        self.detail = detail

    def to_document(self) -> JSONObject:
        return {"stage": self.stage, "message": self.message, "subject": self.subject, "detail": self.detail}


@dataclass(frozen=True)
class ExporterOutput:
    """`content` and `findings` when the exporter wrote its file; `failure` alone when it did not. `software`
    names what wrote the file, such as the converter's version, for the export report."""

    content: bytes = b""
    findings: tuple[str, ...] = ()
    failure: ExporterFailure | None = None
    software: str = ""


@dataclass(frozen=True)
class Exporter:
    """`run(hbjson, options)` writes one file of `format`, named with `suffix`."""

    name: str
    format: str
    suffix: str
    run: Callable[[str, Mapping[str, JSONValue]], ExporterOutput]
    #: Option names the exporter accepts; anything else is refused before it runs.
    options: frozenset[str] = field(default_factory=frozenset)

    def __post_init__(self) -> None:
        if not NAME_PATTERN.fullmatch(self.name):
            raise ValueError(f"exporter name {self.name!r} is not a lowercase letter then [a-z0-9_]")


def run_exporter(exporter: Exporter, hbjson: str, options: Mapping[str, JSONValue]) -> ExporterOutput:
    """Runs one exporter on a copy of its inputs, so it cannot change what the next exporter sees.

    An unaccepted option or input that is not JSON is the caller's defect and raises before the exporter
    runs. Anything the exporter itself raises, or a wrong return, becomes a failed output."""
    if unknown := sorted(set(options) - exporter.options):
        raise ValueError(f"{exporter.name} does not accept options: {', '.join(unknown)}")
    json.loads(hbjson)  # The canonical artifact is JSON; anything else is a caller defect.
    try:
        output = exporter.run(hbjson, copy.deepcopy(dict(options)))
    except ExporterFailure as failure:
        return ExporterOutput(failure=failure)
    except Exception as error:  # noqa: BLE001 - an exporter's defect is its failure, never the pair's
        return ExporterOutput(failure=unexpected(exporter, error))
    if not isinstance(output, ExporterOutput):
        message = f"{exporter.name} returned {type(output).__name__}, not ExporterOutput."
        return ExporterOutput(failure=ExporterFailure(UNKNOWN_STAGE, message, None, message))
    return output


def unexpected(exporter: Exporter, error: BaseException) -> ExporterFailure:
    detail = "".join(traceback.format_exception(type(error), error, error.__traceback__))
    return ExporterFailure(UNKNOWN_STAGE, f"The {exporter.format} export failed unexpectedly.", None, detail)


def output_document(exporter: Exporter, output: ExporterOutput) -> JSONObject:
    """What the runtime page sends on beside the result: the file's bytes in base64, or the failure."""
    document: JSONObject = {"name": exporter.name, "format": exporter.format, "suffix": exporter.suffix}
    if output.failure is not None:
        return {**document, "state": "failed", "failure": output.failure.to_document()}
    return {
        **document,
        "state": "complete",
        "content_base64": base64.b64encode(output.content).decode("ascii"),
        "findings": list(output.findings),
        "software": output.software,
    }


def by_name(exporters: Sequence[Exporter]) -> dict[str, Exporter]:
    named: dict[str, Exporter] = {}
    for exporter in exporters:
        if exporter.name in named:
            raise ValueError(f"two exporters are named {exporter.name}")
        named[exporter.name] = exporter
    return named
