"""The PHX round trip of each Building Segment's foundation interfaces (context/CONTRACTS.md, "Foundation interfaces"):
the canonical HBJSON of the two-Segment extraction tests/ruby/segment_foundation_interface_test.rb writes, converted by
the pinned PHX of the optional `phx` group. Each METr Variant's heated zone lists its Segment's interfaces once, though
the Segment has two Rooms, with every value under its METr key and the settings Phius requires, and the WUFI XML
carries the same. An attached zone gets no copy.
Skipped without the group: `uv run --group phx pytest tests/python/test_foundation_phx_round_trip.py`."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation.foundation_sections import FOUNDATION_SECTION_ID
from test_foundation_sections import EXTRACTION, run
from test_site_phx_round_trip import convert

create_project = pytest.importorskip("PHX.from_HBJSON.create_project")

#: The attached-zone extraction of tests/ruby/segment_export_rules_test.rb: House with an ADU attached to it.
ATTACHED = Path(__file__).resolve().parents[1] / "fixtures" / "segments" / "extraction.json"
#: METr's foundation type numbers.
HEATED_BASEMENT, SLAB_ON_GRADE, VENTED_CRAWLSPACE = 1, 3, 4
#: METr's floor slab setting for user-defined values, and the undefined perimeter insulation position.
USER_DEFINED, UNDEFINED = 6, 1
#: METr's "Not related to zone" value for a foundation interface's `idZrel`.
NOT_RELATED_TO_ZONE = -1


def value(field: Any) -> Any:
    """Unpack a native METr ArDF user-defined field (`[[[v, 1, 0, 0]], 0]`)."""
    assert isinstance(field, list) and len(field) == 2 and field[1] == 0, field
    outer = field[0]
    assert isinstance(outer, list) and len(outer) == 1, field
    inner = outer[0]
    assert isinstance(inner, list) and len(inner) == 4 and inner[1:] == [1, 0, 0], field
    return inner[0]


def foundations(metr: dict[str, Any]) -> dict[tuple[str, str], list[dict[str, Any]]]:
    """Each METr zone's foundations, by its Variant's and its own name."""
    return {
        (variant["n"], zone["n"]): zone["lFoundPH"]
        for variant in metr["lVariant"]
        for zone in variant["building"]["lZone"]
    }


def zones_by_key(metr: dict[str, Any]) -> dict[tuple[str, str], dict[str, Any]]:
    return {(variant["n"], zone["n"]): zone for variant in metr["lVariant"] for zone in variant["building"]["lZone"]}


def test_each_variants_heated_zone_carries_its_interfaces_under_their_metr_keys() -> None:
    result = run(json.loads(EXTRACTION.read_text()))
    assert result["summary"]["publishable"] is True, result["findings"]

    xml, metr = convert(result)

    zones = zones_by_key(metr)
    for key, zone in zones.items():
        assert zone["typFoundSel"] == USER_DEFINED, key

    found = foundations(metr)
    assert {key: [row["typFound"] for row in rows] for key, rows in found.items()} == {
        ("House", "House"): [HEATED_BASEMENT, VENTED_CRAWLSPACE],
        ("ADU", "ADU"): [SLAB_ON_GRADE],
    }
    basement, crawlspace = found[("House", "House")]
    (slab,) = found[("ADU", "ADU")]
    keys = ("flSArea", "bmentFlU", "slabFlU", "flPer", "bmentDepth", "bmentWU")
    assert {key: value(basement[key]) for key in keys} == {
        "flSArea": 69.56,
        "bmentFlU": 0.21,
        "slabFlU": 0.21,
        "flPer": 33.6,
        "bmentDepth": 2.4,
        "bmentWU": 0.18,
    }
    assert {key: value(slab[key]) for key in ("flSArea", "slabFlU", "bmentFlU", "flPer")} == {
        "flSArea": 16.0,
        "slabFlU": 0.2551,
        "bmentFlU": 0.2551,
        "flPer": 16.0,
    }
    keys = ("ceilCelA", "flSArea", "ceToUCU", "flPer", "hcsWAG", "wallUcsAG", "crawlFlU", "crowlSVentO")
    assert {key: value(crawlspace[key]) for key in keys} == {
        "ceilCelA": 20.0,
        "flSArea": 20.0,
        "ceToUCU": 0.15,
        "flPer": 18.0,
        "hcsWAG": 0.6,
        "wallUcsAG": 0.3,
        "crawlFlU": 5.678,
        "crowlSVentO": 0.0,
    }
    for row in (basement, crawlspace, slab):
        assert (row["flSlabTs"], row["posPerIns"], row["idZrel"]) == (
            USER_DEFINED,
            UNDEFINED,
            NOT_RELATED_TO_ZONE,
        ), row["n"]
    assert [row["n"] for row in (basement, crawlspace, slab)] == ["Heated basement", "Suspended floor", "Slab on grade"]

    blocks = re.findall(r"<FoundationInterface index=\"\d+\">(.*?)</FoundationInterface>", xml, re.S)
    names = [re.findall(r"<Name>([^<]*)</Name>", block)[0] for block in blocks]
    assert sorted(names) == [
        "Heated basement",
        "Slab on grade",
        "Suspended floor",
    ]


def test_an_attached_zone_gets_no_copy_of_its_segments_interfaces() -> None:
    value_ = json.loads(ATTACHED.read_text())
    zones = value_["sections"]["ph_composer.zones.export.zones"]["records"]
    host = min(zones, key=lambda row: row["id"])
    record = json.loads(EXTRACTION.read_text())["sections"][FOUNDATION_SECTION_ID]["records"][0]
    record.update(
        id=f"{host['building_segment_export_identifier']}_foundation_1",
        zone_id=host["id"],
        building_segment=host["building_segment"],
    )
    value_["sections"][FOUNDATION_SECTION_ID] = {"version": 1, "records": [record]}
    result = run(value_)
    assert result["summary"]["publishable"] is True, result["findings"]

    _xml, metr = convert(result)

    found = foundations(metr)
    assert {key: [row["typFound"] for row in rows] for key, rows in found.items()} == {
        ("House", "House"): [HEATED_BASEMENT],
        ("House", "ADU"): [],
    }
