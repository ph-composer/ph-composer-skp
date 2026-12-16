"""The PHX round trip of each Building Segment's heating coverage (context/CONTRACTS.md, "Heating coverage"): the
canonical HBJSON of the model tests/mechanical_heating_coverage_test.rb writes, converted by the pinned PHX of the
optional `phx` group and read as METr gets it, where the space heating coverage of one Variant's devices must sum to 1.
Skipped without the group: `uv run --group phx pytest tests/python/test_heating_coverage_phx_round_trip.py`."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import pytest

from test_heat_pump_sections import records, reloaded, run

create_project = pytest.importorskip("PHX.from_HBJSON.create_project")
metr_builder = pytest.importorskip("PHX.to_METr_JSON.metr_builder")

GOLDEN = Path(__file__).resolve().parents[1] / "fixtures" / "mechanical" / "heating_coverage_extraction.json"
#: Where METr's device coverage list holds space heating and cooling.
HEATING, COOLING = 0, 2


def metr_coverage(value: dict[str, Any]) -> list[dict[str, list[float]]]:
    """Each Variant's devices in the METr file, by name, with their coverage lists."""
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    project = create_project.convert_hb_model_to_PhxProject(reloaded(result))
    model = json.loads(metr_builder.generate_metr_json_text(project))
    return [
        {
            device["n"]: device["cHWCVHD"]
            for system in variant["HVAC"]["lSystem"]
            for device in system["lDevice"]
            if device["uHWCVHD"][HEATING] or device["uHWCVHD"][COOLING]
        }
        for variant in model["lVariant"]
    ]


def document() -> dict[str, Any]:
    return dict(json.loads(GOLDEN.read_text()))


def test_the_heating_coverage_metr_reads_sums_to_one_in_each_segment() -> None:
    found = {frozenset(devices): devices for devices in metr_coverage(document())}
    main = found[frozenset({"EH-1", "EH-2", "Heat pumps: Main"})]
    annex = found[frozenset({"EH-1", "Heat pumps: Annex"})]
    assert {name: row[HEATING] for name, row in main.items()} == {"EH-1": 0.1, "EH-2": 0.2, "Heat pumps: Main": 0.7}
    assert {name: row[HEATING] for name, row in annex.items()} == {"EH-1": 0.1, "Heat pumps: Annex": 0.9}
    assert [sum(row[HEATING] for row in devices.values()) for devices in (main, annex)] == [1.0, 1.0]
    assert main["Heat pumps: Main"][COOLING] == annex["Heat pumps: Annex"][COOLING] == 1.0


def test_a_heat_pump_left_no_heating_still_cools() -> None:
    value = document()
    for row in records(value):
        row["percent_coverage"] = 0.0
    for devices in metr_coverage(value):
        [pump] = [row for name, row in devices.items() if name.startswith("Heat pumps")]
        assert (pump[HEATING], pump[COOLING]) == (0.0, 1.0)
