"""What the pinned PHX writes to METr for a quantity above 1, through the METr exporter on the canonical HBJSON of
three reference extractions. The preflight's METr warnings say what these show (context/CONTRACTS.md, "Translation
sections and artifacts"), so a PHX that changes one fails here first. A duct run of quantity 2 is two elements of
quantity 1 at full length, nothing lost; a kitchen hood of quantity 2 is one exhaust device with one Fan's flow and no
quantity; a user-defined Fan of quantity 2 is one with both Fans' flow; two hoods in one Building Segment are one at
their average flow; a thermal bridge of quantity 2 is its length twice. Skipped without the optional `phx` group:
`uv run --group phx pytest tests/python/test_metr_quantity_phx_round_trip.py`."""

from __future__ import annotations

import json
from typing import Any

import pytest

import test_ducting_sections as ducting
import test_fan_sections as fans
import test_thermal_bridge_sections as thermal_bridges
from ph_composer_translation.metr_exporter import convert

pytest.importorskip("PHX.to_METr_JSON.metr_builder")


def metr(result: dict[str, Any]) -> Any:
    assert result["summary"]["publishable"] is True, result["findings"]
    return json.loads(convert(result["canonical_model"]["hbjson"], {}).content)


def rows(node: Any, key: str) -> list[dict[str, Any]]:
    """Every row of every list under `key`, anywhere in the METr document."""
    if isinstance(node, dict):
        found = list(node[key]) if isinstance(node.get(key), list) else []
        return found + [row for name, value in node.items() if name != key for row in rows(value, key)]
    if isinstance(node, list):
        return [row for value in node for row in rows(value, key)]
    return []


def test_a_duct_run_of_quantity_2_is_two_rows_of_quantity_1_at_full_length() -> None:
    value = ducting.document(ducting.BASE)
    names = {element["display_name"] for element in ducting.records(value)[ducting.ERV_2]["exhaust"]}
    assert names == {"Exhaust air 1", "Exhaust air 1 (2 of 2)"}, "the run's two copies in the HBJSON"
    ducts = [row for row in rows(metr(ducting.run(value)), "lVentDuct") if row["lassVU"] == [2] and row["tDuct"] == 2]
    assert sorted((row["n"], round(row["lDuct"], 6), row["quantity"]) for row in ducts) == [
        ("Exhaust air 1", 1.5, 1),
        ("Exhaust air 1 (2 of 2)", 1.5, 1),
    ]


def test_a_user_defined_fan_of_quantity_2_is_one_exhaust_device_with_both_fans_flow() -> None:
    value = fans.document()
    for record in fans.records(value):
        if record["item_id"] == fans.F_3:
            record["quantity"] = 2
    [fan] = [row for row in rows(metr(fans.run(value)), "lExhVent") if row["n"] == "F-3"]
    assert (round(fan["ExhVfR"], 6), fan["runTU"]) == (80.0, 30000.0), "40 m3/h each, for one Fan's runtime"
    assert "quantity" not in fan


def test_a_kitchen_hood_of_quantity_2_is_one_exhaust_device_with_one_fans_flow() -> None:
    document = metr(fans.run(fans.document()))
    [hood] = [row for row in rows(document, "lExhVent") if row["n"] == "F-1"]
    assert round(hood["ExhVfR"], 6) == 250.0, "one Fan's flow, not two"
    assert "quantity" not in hood
    [power] = [row for row in rows(document, "lSuppDev") if row["n"] == "F-1"]
    assert power["quantity"] == 2, "Power keeps the quantity"


def test_two_hoods_in_one_segment_are_one_exhaust_device_at_the_average_flow_of_one_fan() -> None:
    value = fans.document()
    for record in fans.records(value):
        if record["item_id"] == fans.F_3:
            record.update(exhaust_type="kitchen_hood", quantity=1, exhaust_flow_rate_m3h=100.0)
    flows = [round(row["ExhVfR"], 6) for row in rows(metr(fans.run(value)), "lExhVent") if row["typeExhV"] == 2]
    assert flows == [200.0], "two Fans at 250 m3/h and one at 100 m3/h"


def test_a_thermal_bridge_of_quantity_2_is_its_length_twice() -> None:
    [balcony] = [
        row for row in rows(metr(thermal_bridges.run(thermal_bridges.document())), "lTbZ") if row["n"] == "Balcony 1"
    ]
    assert (balcony["lengthTbZ"], "quantity" in balcony) == (8.0, False), "4 m at quantity 2 reaches METr as 8 m"
