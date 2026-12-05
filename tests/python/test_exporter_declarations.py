"""The host declares each exporter the runtime registers, with the same name, format and suffix, by one naming rule."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from ph_composer_translation.composition import EXPORTERS
from ph_composer_translation.exporters import NAME_PATTERN, Exporter, ExporterOutput

DECLARATIONS = Path(__file__).resolve().parents[2] / "src" / "ph_composer" / "export" / "exporters.rb"
PRINT = (
    'require "json"; module PhComposer; module Export; end; end; load ARGV[0]; '
    "e = PhComposer::Export::Exporters; "
    "puts JSON.generate(pattern: e::NAME_PATTERN, all: e::ALL.values.map { |x| [x.name, x.format, x.suffix] })"
)


def host_declarations() -> dict[str, object]:
    ruby = shutil.which("ruby")
    if ruby is None:
        pytest.skip("Ruby is not on PATH")
    done = subprocess.run([ruby, "-e", PRINT, str(DECLARATIONS)], capture_output=True, text=True, check=True)
    return json.loads(done.stdout)


def test_the_host_declares_every_registered_exporter_alike() -> None:
    declared = host_declarations()
    assert declared["all"] == [[exporter.name, exporter.format, exporter.suffix] for exporter in EXPORTERS]
    assert declared["pattern"] == f"^{NAME_PATTERN.pattern}$"


def test_a_name_outside_the_rule_is_refused_at_registration() -> None:
    def run(_hbjson: str, _options: object) -> ExporterOutput:
        return ExporterOutput(b"")

    for name in ("review-format", "Metr", "1metr", ""):
        with pytest.raises(ValueError, match="exporter name"):
            Exporter(name, "Text", ".txt", run)
    assert re.fullmatch(NAME_PATTERN, "review_format")
