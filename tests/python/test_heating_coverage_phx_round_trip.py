"""The PHX round trip of each Building Segment's heat pump settings (context/CONTRACTS.md, "Heating coverage" and
"Dehumidification"): the canonical HBJSON of the model tests/ruby/mechanical_heating_coverage_test.rb writes, converted
by the pinned PHX of the optional `phx` group and read as METr gets it, where the space heating coverage of one
Variant's devices must sum to 1, and as WUFI-Passive gets its dehumidification.
Skipped without the group: `uv run --group phx pytest tests/python/test_heating_coverage_phx_round_trip.py`."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

import pytest

from test_heat_pump_sections import records, reloaded, run

create_project = pytest.importorskip("PHX.from_HBJSON.create_project")
metr_builder = pytest.importorskip("PHX.to_METr_JSON.metr_builder")
xml_builder = pytest.importorskip("PHX.to_WUFI_XML.xml_builder")

GOLDEN = Path(__file__).resolve().parents[1] / "fixtures" / "mechanical" / "heating_coverage_extraction.json"
#: Where METr's device coverage list holds space heating and cooling.
HEATING, COOLING = 0, 2


def phx_project(value: dict[str, Any]) -> Any:
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    return create_project.convert_hb_model_to_PhxProject(reloaded(result))


def metr_systems(value: dict[str, Any]) -> list[dict[str, Any]]:
    """Every mechanical system in the METr file, of every Variant."""
    model = json.loads(metr_builder.generate_metr_json_text(phx_project(value)))
    return [system for variant in model["lVariant"] for system in variant["HVAC"]["lSystem"]]


def metr_dehumidification(value: dict[str, Any]) -> dict[str, tuple[Any, ...]]:
    """What METr reads of each blended heat pump's cooling, by its name: whether it cools by recirculation, whether it
    dehumidifies, the COP of that and whether its heat loss is useful."""
    return {
        device["n"]: tuple(system["distrib"][key] for key in ("recC", "dehumC", "dcopC", "udhlC"))
        for system in metr_systems(value)
        for device in system["lDevice"]
        if device["n"].startswith("Heat pumps")
    }


def metr_coverage(value: dict[str, Any]) -> list[dict[str, list[float]]]:
    """Each Variant's devices in the METr file, by name, with their coverage lists."""
    model = json.loads(metr_builder.generate_metr_json_text(phx_project(value)))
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


def test_metr_and_wufi_get_each_segments_dehumidification() -> None:
    assert metr_dehumidification(document()) == {
        "Heat pumps: Main": (True, True, 1.2, False),
        "Heat pumps: Annex": (True, True, 1.5, False),
    }
    xml = xml_builder.generate_WUFI_XML_from_object(phx_project(document()))
    assert sorted(re.findall(r"<DehumdificationCOP>([^<]*)<", xml)) == ["1.2", "1.5"]
    assert re.findall(r"<Dehumidification>([^<]*)<", xml) == ["true", "true"]
    assert re.findall(r"<UsefullDehumidificationHeatLoss>([^<]*)<", xml) == ["false", "false"]


def test_dehumidification_off_leaves_the_heat_pump_cooling() -> None:
    value = document()
    for row in records(value):
        row["dehumidification"]["used"] = False
    assert {row[:2] for row in metr_dehumidification(value).values()} == {(True, False)}
    assert "<Dehumidification>" not in xml_builder.generate_WUFI_XML_from_object(phx_project(value))
