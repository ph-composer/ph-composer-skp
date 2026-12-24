"""Settling an HBJSON's identifiers and list order (`stable_document.py`) changes nothing PHX writes to METr but the
date of the run. The calendar year PHX also writes is the same for two conversions made together.
Skipped without the optional `phx` group:
`uv run --frozen --group phx pytest tests/python/test_byte_stable_phx_round_trip.py`."""

from __future__ import annotations

import json
from typing import Any

import pytest

from ph_composer_translation import stable_document
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.entry import export_json
from ph_composer_translation.exporters import run_exporter
from ph_composer_translation.metr_exporter import METR
from test_byte_stable_export import FIXTURES, MIXED_USE, REFERENCE

pytest.importorskip("PHX.to_METr_JSON.metr_builder")


def exported(name: str) -> tuple[str, dict[str, Any]]:
    """The extraction's HBJSON, and its METr document without the date PHX stamps on it."""
    document = json.loads((FIXTURES / name).read_text())
    for section in SECTIONS:
        document["sections"].setdefault(section.id, {"version": max(section.versions), "records": []})
    hbjson = json.loads(export_json(json.dumps(document)))["canonical_model"]["hbjson"]
    output = run_exporter(METR, hbjson, {})
    assert output.failure is None, output.failure
    metr = json.loads(output.content)
    assert metr["projD"].pop("date")
    return hbjson, metr


@pytest.mark.parametrize("name", [REFERENCE, MIXED_USE])
def test_metr_is_the_same_from_the_unsettled_hbjson(name: str, monkeypatch: pytest.MonkeyPatch) -> None:
    hbjson, metr = exported(name)
    monkeypatch.setattr(stable_document, "stabilize", lambda document: None)
    unsettled_hbjson, unsettled_metr = exported(name)

    assert unsettled_hbjson != hbjson
    assert unsettled_metr == metr
