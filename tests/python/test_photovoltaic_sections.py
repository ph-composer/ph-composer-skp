"""The photovoltaic section (context/CONTRACTS.md, "Mechanical equipment") over the reference model
tests/ruby/mechanical_photovoltaic_export_test.rb writes: Zones A and B in Building Segment Main, each with its Space,
and Zone C in Annex with none. Main has Roof south (8.4 kW, 10,200 kWh a year at 75%, its maker in its name, with
user_data) and Carport 6 kW (6 kW, 7,000 kWh at 100%), both on Room A, its exported Zone with the lowest id; Annex has
Annex roof (no capacity, 3,000 kWh at 50%) on Room C. Each record builds one `PhPhotovoltaicDevice` under its Array's
id; the exact HBJSON reloads with Room A holding two and Room C one, and the section's conformance compares each
reloaded Room with its own rows."""

from __future__ import annotations

import copy
import json
from pathlib import Path
from typing import Any, cast

import pytest

from ph_composer_translation import stack
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.coordinator import translate
from ph_composer_translation.mechanical_sections import (
    PHOTOVOLTAIC_SECTION_ID,
    PhotovoltaicSection,
    TranslatedPhotovoltaic,
)

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures" / "mechanical"
GOLDEN = FIXTURES / "photovoltaic_extraction.json"
#: The result fields the Ruby contributor declares, written by the same Ruby test.
RESULT_FIELDS = FIXTURES / "photovoltaic_result_fields.json"
ZONE_A = "zon_AAAAAAAAAAAA"
ZONE_B = "zon_BBBBBBBBBBBB"
ZONE_C = "zon_CCCCCCCCCCCC"
ANNEX_ROOF = "pva_FIXED0000002"
CARPORT = "pva_FIXED0000003"
ROOF_SOUTH = "pva_FIXED0000005"


def document() -> dict[str, Any]:
    return cast(dict[str, Any], json.loads(GOLDEN.read_text()))


def records(value: dict[str, Any]) -> list[dict[str, Any]]:
    return cast(list[dict[str, Any]], value["sections"][PHOTOVOLTAIC_SECTION_ID]["records"])


def run(value: dict[str, Any]) -> dict[str, Any]:
    return cast(dict[str, Any], translate(value, SECTIONS).to_document())


def reloaded(result: dict[str, Any]) -> Any:
    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    return stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))


def devices(result: dict[str, Any]) -> dict[str, dict[str, Any]]:
    """Each reloaded Room's renewable devices by identifier."""
    return {
        room.identifier: {device.identifier: device for device in room.properties.ph_hvac.renewable_devices}
        for room in reloaded(result).rooms
    }


def test_each_record_builds_one_photovoltaic_device_under_its_arrays_id() -> None:
    built = translate(document(), SECTIONS).results[PHOTOVOLTAIC_SECTION_ID].objects
    by_id = {key: cast(TranslatedPhotovoltaic, item).device for key, item in built.items()}
    assert sorted(by_id) == sorted([ANNEX_ROOF, CARPORT, ROOF_SOUTH])
    roof = by_id[ROOF_SOUTH]
    assert type(roof).__name__ == "PhPhotovoltaicDevice"
    assert (
        roof.identifier,
        roof.display_name,
        roof.array_size,
        roof.photovoltaic_renewable_energy,
        roof.utilization_factor,
        roof.user_data,
    ) == (ROOF_SOUTH, "Roof south (8.4 kW, Sonnwerk)", 8.4, 10200.0, 0.75, {"maker_ref": "PV-ROOF"})
    assert (roof.location_type, roof.onsite_utilization_type, roof.offsite_utilization_type) == (1, 1, 1), (
        "on site with an entered factor, the off-site kind that does not apply as its first option"
    )
    assert (by_id[ANNEX_ROOF].array_size, by_id[ANNEX_ROOF].display_name) == (0.0, "Annex roof")


def test_the_reference_reloads_with_each_array_once_on_its_segments_room() -> None:
    result = run(document())
    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)

    by_room = {room: sorted(found) for room, found in devices(result).items()}
    assert by_room == {ZONE_A: sorted([CARPORT, ROOF_SOUTH]), ZONE_B: [], ZONE_C: [ANNEX_ROOF]}
    rows = result[PHOTOVOLTAIC_SECTION_ID]["photovoltaics"]
    assert [(row["identifier"], row["zone_id"], row["zone_name"], row["segment"]) for row in rows] == [
        (ANNEX_ROOF, ZONE_C, "Zone C", "Annex"),
        (CARPORT, ZONE_A, "Zone A", "Main"),
        (ROOF_SOUTH, ZONE_A, "Zone A", "Main"),
    ]
    assert set(rows[0]) == set(json.loads(RESULT_FIELDS.read_text())["photovoltaics"])


def test_conformance_reads_back_each_array_and_fails_on_a_tampered_row_a_lost_array_or_one_on_a_second_room() -> None:
    result = run(document())
    model = reloaded(result)
    fields = result[PHOTOVOLTAIC_SECTION_ID]
    section = PhotovoltaicSection()
    section.conformance(model, fields)
    for key, bad in (("annual_production_kwh", 1.0), ("utilization_factor", 0.5), ("digest", "0" * 64)):
        tampered = copy.deepcopy(fields)
        tampered["photovoltaics"][2][key] = bad
        with pytest.raises(ValueError, match="photovoltaic array is"):
            section.conformance(model, tampered)
    lost = copy.deepcopy(fields)
    lost["photovoltaics"][0]["identifier"] = "pva_ZZZZZZZZZZZZ"
    with pytest.raises(ValueError, match="lost photovoltaic array"):
        section.conformance(model, lost)
    room_b = next(room for room in model.rooms if room.identifier == ZONE_B)
    room_a = next(room for room in model.rooms if room.identifier == ZONE_A)
    room_b.properties.ph_hvac.add_renewable_device(next(iter(room_a.properties.ph_hvac.renewable_devices)))
    with pytest.raises(ValueError, match="did not report"):
        section.conformance(model, fields)


def test_another_renewable_device_on_a_room_is_not_this_sections_to_refuse() -> None:
    result = run(document())
    model = reloaded(result)
    other = stack.load("honeybee_phhvac.renewable_devices").PhPhotovoltaicDevice()
    other.identifier = "wind_turbine_1"
    next(room for room in model.rooms if room.identifier == ZONE_B).properties.ph_hvac.add_renewable_device(other)
    PhotovoltaicSection().conformance(model, result[PHOTOVOLTAIC_SECTION_ID])


@pytest.mark.parametrize(
    ("key", "bad"),
    [
        ("annual_production_kwh", 0.0),
        ("annual_production_kwh", None),
        ("utilization_factor", 1.5),
        ("utilization_factor", None),
        ("capacity_kw", -1.0),
        ("display_name", ""),
        ("user_data", []),
        ("location", "roof"),
        ("location", None),
        ("onsite_method", None),
        ("onsite_method", "typed"),
        ("offsite_kind", "owned"),
    ],
)
def test_a_bad_record_value_is_a_record_error_that_blocks_its_array(key: str, bad: object) -> None:
    value = document()
    records(value)[0][key] = bad
    result = run(value)
    assert result["summary"]["publishable"] is False
    [finding] = [row for row in result["findings"] if row["section"] == PHOTOVOLTAIC_SECTION_ID]
    assert (finding["code"], finding["object_id"], finding["blocks_export"]) == (
        "object.unavailable",
        records(value)[0]["id"],
        True,
    )


def test_an_off_site_record_takes_a_kind_and_no_on_site_method() -> None:
    value = document()
    records(value)[0].update(location="off_site", onsite_method=None, offsite_kind="recs", utilization_factor=1.0)
    built = translate(value, SECTIONS).results[PHOTOVOLTAIC_SECTION_ID].objects
    device = cast(TranslatedPhotovoltaic, built[records(value)[0]["id"]]).device
    assert (device.location_type, device.onsite_utilization_type, device.offsite_utilization_type) == (2, 1, 4)
    for key, bad in (("offsite_kind", None), ("onsite_method", "entered")):
        tampered = document()
        records(tampered)[0].update(location="off_site", onsite_method=None, offsite_kind="recs")
        records(tampered)[0][key] = bad
        assert run(tampered)["summary"]["publishable"] is False, key
