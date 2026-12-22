"""The PHX round trip of the multifamily lighting and plug loads (context/CONTRACTS.md, "Multifamily loads"), on the
canonical HBJSON of the five journeys tests/ruby/program_export_test.rb writes, converted by the pinned PHX of the
optional `phx` group to METr JSON and WUFI XML. The Apartments hold 3 units, so they export on the Multifamily method;
the House holds one and keeps the single-family devices. The six cases the plan was checked on, against Ruby's records:

1. A one-unit Segment's devices are the Phius single-family rows, METr types 13 to 16.
2. Five user-defined loads on one Room are three rows of type 17 and two of 18, quantity 1, each with its own kWh in
   `enDrU1` and its own `inCondSp`.
3. Two Segments with five each give five in each METr case.
4. The same five on two Rooms double every load, since PHX adds up quantities by identifier: conformance refuses it.
5. Five with the single-family devices left in export both: conformance refuses it.
6. A load at 0 W and a plain Process on each Room give one row: PHX reads no plain load in a residential Segment.

Skipped without the group: `uv run --group phx pytest tests/python/test_multifamily_phx_round_trip.py`."""

from __future__ import annotations

import copy
import json
import re
from typing import Any

import pytest

from ph_composer_translation.program_sections import ROOMS_SECTION_ID, RoomProgramSection
from test_certification_sections import run
from test_program_phx_round_trip import metr_variants, tags, wufi_variants
from test_program_sections import extraction, model, records
from test_site_phx_round_trip import convert

pytest.importorskip("PHX.from_HBJSON.create_project")

#: Each load's class, comment, conditioned space and an invented kWh a year.
FIVE = {
    "interior_lighting": ("PhCustomAnnualLighting", "Interior", True, 3045.0),
    "exterior_lighting": ("PhCustomAnnualLighting", "Exterior", False, 49.0),
    "garage_lighting": ("PhCustomAnnualLighting", "Garage", False, 120.0),
    "plug_loads": ("PhCustomAnnualMEL", "Plug loads", True, 3426.0),
    "plug_loads_outside": ("PhCustomAnnualMEL", "Plug loads outside", False, 2400.0),
}
#: METr's and WUFI-Passive's device types: the four Phius single-family rows, then user-defined lighting and MEL.
SINGLE_FAMILY = {13, 14, 15, 16}


def rooms_of(value: dict[str, Any], segment: str) -> list[dict[str, Any]]:
    zones = {row["id"]: row for row in value["sections"]["ph_composer.zones.export.zones"]["records"]}
    return sorted(
        (room for room in records(value, "rooms") if zones[room["id"]]["building_segment"] == segment),
        key=lambda room: room["id"],
    )


def export_identifier(value: dict[str, Any], segment: str) -> str:
    return next(row["export_identifier"] for row in records(value, "set_points") if row["name"] == segment)


def five(value: dict[str, Any], segment: str, room: dict[str, Any]) -> list[dict[str, Any]]:
    """The five loads as Ruby writes a carrier Room's devices, with the invented kWh."""
    identifier = export_identifier(value, segment)
    return [
        {
            "class": hbph_class,
            "attributes": {
                "display_name": load,
                "comment": comment,
                "quantity": 1,
                "in_conditioned_space": inside,
                "reference_quantity": 5,
                "energy_demand": kwh,
            },
            "identifier": f"{identifier}-multifamily-{load}",
            "process_id": f"{room['id']}-multifamily-{load}",
            "occupants": 0.0,
            "bedrooms": 0.0,
            "floor_area_ft2": 0.0,
            "watts": 0.0,
            "load": load,
        }
        for load, (hbph_class, comment, inside, kwh) in FIVE.items()
    ]


def with_five(value: dict[str, Any], segment: str) -> dict[str, Any]:
    """`segment` on the Multifamily method with the five loads on its first Room in place of what Ruby wrote."""
    rooms = rooms_of(value, segment)
    for room in rooms:
        room["devices"] = [device for device in room["devices"] if "load" not in device]
        room["multifamily"] = True
    rooms[0]["devices"] += five(value, segment, rooms[0])
    return value


def home_devices(metr: dict[str, Any], segment: str) -> list[tuple[int, int, float, bool, str]]:
    """Each METr home device of `segment`'s case: type, quantity, `enDrU1`, `inCondSp` and comment."""
    variant = next(variant for variant in metr["lVariant"] if variant["n"] == segment)
    return sorted(
        (device["tHdev"], device["quantity"], device["enDrU1"], device["inCondSp"], device["Com"])
        for zone in variant["building"]["lZone"]
        for device in zone["loadsZ"].get("lHomeDev", [])
    )


def user_defined(metr: dict[str, Any], segment: str) -> list[tuple[int, int, float, bool, str]]:
    return [row for row in home_devices(metr, segment) if row[0] in (17, 18)]


def expected_five(factor: float = 1.0) -> list[tuple[int, int, float, bool, str]]:
    return sorted(
        (17 if hbph_class.endswith("Lighting") else 18, 1, kwh * factor, inside, comment)
        for hbph_class, comment, inside, kwh in FIVE.values()
    )


def published(value: dict[str, Any]) -> dict[str, Any]:
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    return result


def refused(value: dict[str, Any], message: str) -> dict[str, Any]:
    """The translation of records that put a load twice, which conformance refuses before the export is written."""
    result = published(value)
    with pytest.raises(ValueError, match=message):
        RoomProgramSection().conformance(model(result), result[ROOMS_SECTION_ID])
    return result


def converted(hbjson: dict[str, Any]) -> tuple[str, dict[str, Any]]:
    return convert({"canonical_model": {"hbjson": json.dumps(hbjson)}})


def test_a_one_unit_segment_keeps_the_single_family_rows_and_the_apartments_get_their_loads() -> None:
    """Cases 1 and 2 on the journeys as Ruby wrote them, then with all five loads."""
    value = extraction()
    xml, metr = convert(published(copy.deepcopy(value)))
    house = {row[0] for row in home_devices(metr, "House")}
    assert house >= SINGLE_FAMILY and not house & {17, 18}, house
    apartments = home_devices(metr, "Apartments")
    assert not {row[0] for row in apartments} & SINGLE_FAMILY, apartments
    # Ruby's three loads above 0 kWh, each worked out from N-7 and exported once.
    loads = {row["load"]: row["kwh"] for row in records(value, "set_points")[0]["multifamily"]["loads"]}
    assert sorted(row[2] for row in user_defined(metr, "Apartments")) == sorted(
        float(kwh) for kwh in loads.values() if kwh
    )

    xml, metr = convert(published(with_five(extraction(), "Apartments")))
    assert user_defined(metr, "Apartments") == expected_five()
    devices = re.findall(r"<Device index=\"\d+\">(.*?)</Device>", wufi_variants(xml)["Apartments"], re.S)
    wufi = sorted(int(tags(device, "Type")[0]) for device in devices if int(tags(device, "Type")[0]) >= 17)
    assert wufi == [17, 17, 17, 18, 18], "WUFI-Passive has the same five"


def test_two_segments_with_five_each_give_five_in_each_case() -> None:
    value = with_five(with_five(extraction(), "Apartments"), "House")
    _xml, metr = convert(published(value))
    assert user_defined(metr, "Apartments") == user_defined(metr, "House") == expected_five()
    assert set(metr_variants(metr)) == {"House", "Apartments", "School"}


def test_the_same_five_on_two_rooms_double_every_load_and_conformance_refuses_it() -> None:
    value = with_five(extraction(), "Apartments")
    first, second = rooms_of(value, "Apartments")[:2]
    second["devices"] += [
        dict(device, process_id=f"{second['id']}-{device['load']}") for device in five(value, "Apartments", second)
    ]
    result = refused(value, "is on 2 Rooms")
    _xml, metr = converted(json.loads(result["canonical_model"]["hbjson"]))
    assert user_defined(metr, "Apartments") == expected_five(2.0), "PHX adds up quantities by identifier"
    assert first["id"] != second["id"]


def test_five_with_the_single_family_devices_left_in_export_both_and_conformance_refuses_it() -> None:
    value = with_five(extraction(), "Apartments")
    house = rooms_of(value, "House")
    phius = [device for room in house for device in room["devices"] if device["class"].startswith("PhPhius")]
    carrier = rooms_of(value, "Apartments")[0]
    carrier["devices"] += [dict(device, process_id=f"{carrier['id']}-{device['identifier']}") for device in phius]
    result = refused(value, "carries PhPhius")
    _xml, metr = converted(json.loads(result["canonical_model"]["hbjson"]))
    types = [row[0] for row in home_devices(metr, "Apartments")]
    assert {13, 15, 16} <= set(types) and types.count(17) == 3 and types.count(18) == 2, "both sets: counted twice"


def test_a_load_at_0_w_and_a_plain_process_on_each_room_give_one_row() -> None:
    """Ruby's journeys: Apt 1 carries the loads at 0 W, and Apt 1 and Apt 2 a plain plug load each, which PHX leaves
    out of a residential Segment. The 0 W Process keeps its device through the HBJSON."""
    value = extraction()
    result = published(value)
    hbjson = json.loads(result["canonical_model"]["hbjson"])
    carrier = rooms_of(value, "Apartments")[0]
    room = next(room for room in hbjson["rooms"] if room["identifier"] == carrier["id"])
    processes = {load["identifier"]: load for load in room["properties"]["energy"]["process_loads"]}
    interior = processes[f"{carrier['id']}-multifamily-interior_lighting"]
    assert interior["watts"] == 0.0 and interior["properties"]["ph"]["equipment"]["equipment_type"] == (
        "PhCustomAnnualLighting"
    )
    assert processes[f"{carrier['id']}_plug_loads"]["watts"] == pytest.approx(carrier["plug_load_w"])
    _xml, metr = convert(result)
    variant = next(variant for variant in metr["lVariant"] if variant["n"] == "Apartments")
    for zone in variant["building"]["lZone"]:
        assert zone["loadsZ"]["lProces"] == [] and zone["loadsZ"]["lOffEq"] == [], "no plain load reaches METr"
    assert [row[0] for row in user_defined(metr, "Apartments")].count(17) == 2, "interior lighting once, exterior once"
