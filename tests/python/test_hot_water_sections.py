"""The hot water section (context/CONTRACTS.md, "Mechanical equipment") over the reference model
tests/ruby/mechanical_hot_water_export_test.rb writes: HWS-1 serves Zones A and B with 8 tap points, storage Tanks T1
and T2, the buffer Tank T3 and two Heaters, H-E (electric) and H-HP (annual heat pump). Each pair builds its own
`PhHotWaterSystem` with fresh tanks and heaters under the records' ids; the exact HBJSON reloads with both Rooms holding
those slots, heaters, tap points and honeybee-ph's recirculation defaults, and the section's conformance compares each
reloaded Room with its own row's digest, so two Rooms translated unequal under one identifier fail it."""

from __future__ import annotations

import copy
import json
from pathlib import Path
from typing import Any, cast

import pytest

from ph_composer_translation import stack
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.contract.mechanical_records import TANK_FIELDS, VARIANT_FIELDS
from ph_composer_translation.coordinator import translate
from ph_composer_translation.mechanical_sections import (
    HEATER_ATTRIBUTES,
    HEATER_CLASSES,
    HOT_WATER_SECTION_ID,
    TANK_ATTRIBUTES,
    HotWaterSection,
    TranslatedHotWater,
)

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures" / "mechanical"
GOLDEN = FIXTURES / "hot_water_extraction.json"
#: The result fields the Ruby contributor declares, written by the same Ruby test.
RESULT_FIELDS = FIXTURES / "hot_water_result_fields.json"
ZONE_A = "zon_AAAAAAAAAAAA"
ZONE_B = "zon_BBBBBBBBBBBB"
HWS_1 = "hws_FIXED0000005"
H_E = "hwh_FIXED0000003"
H_HP = "hwh_FIXED0000004"
#: H-E as Ruby sends it with a UEF: the values it changes. A CO2e factor may be 0.
RATED_HEATER: dict[str, Any] = {
    "variant": "user_defined",
    "performance_ratio": 1.05,
    "source_energy_factor": 2.014,
    "co2e_factor": 0,
    "rating": {"kind": "uef_tank", "value": 0.93, "energy_factor": 0.95},
}
T1, T2, T3 = "hwt_FIXED0000007", "hwt_FIXED0000008", "hwt_FIXED0000009"


def document() -> dict[str, Any]:
    return cast(dict[str, Any], json.loads(GOLDEN.read_text()))


def records(value: dict[str, Any]) -> list[dict[str, Any]]:
    return cast(list[dict[str, Any]], value["sections"][HOT_WATER_SECTION_ID]["records"])


def run(value: dict[str, Any]) -> dict[str, Any]:
    return cast(dict[str, Any], translate(value, SECTIONS).to_document())


def reloaded(result: dict[str, Any]) -> Any:
    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    return stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))


def systems(result: dict[str, Any]) -> dict[str, Any]:
    return {room.identifier: room.properties.ph_hvac.hot_water_system for room in reloaded(result).rooms}


def test_each_pair_builds_its_own_system_with_fresh_tanks_and_heaters_under_the_records_ids() -> None:
    translation = translate(document(), SECTIONS)
    built = translation.results[HOT_WATER_SECTION_ID].objects
    first, second = (cast(TranslatedHotWater, built[key]).system for key in sorted(built))
    assert first is not second and first.tank_1 is not second.tank_1, "one object per (item, Zone) pair"
    assert not {id(heater) for heater in first.heaters} & {id(heater) for heater in second.heaters}
    assert first.identifier == second.identifier == HWS_1
    assert [tank and tank.identifier for tank in first.tanks] == [T1, T2, T3, None]
    assert sorted(heater.identifier for heater in first.heaters) == [H_E, H_HP]
    assert first.to_dict() == second.to_dict(), "every object of one System is equal"
    assert not list(first.distribution_piping) and not list(first.recirc_piping), "no piping written here"


def test_the_reference_reloads_with_both_rooms_holding_the_slots_heaters_taps_and_recirculation_defaults() -> None:
    value = document()
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    assert result["findings"] == []
    check(result["canonical_model"], result, SECTIONS)

    by_room = systems(result)
    assert sorted(by_room) == [ZONE_A, ZONE_B]
    for system in by_room.values():
        assert system.identifier == HWS_1 and system.display_name == "HWS-1"
        assert [tank and tank.identifier for tank in system.tanks] == [T1, T2, T3, None]
        assert [system.tank_1.storage_capacity, system.tank_2.storage_capacity] == [300.0, 200.0]
        assert (system.tank_buffer.storage_capacity, system.tank_buffer.tank_type) == (80.0, "1-DHW AND HEATING")
        assert (system.tank_buffer.standby_losses, system.tank_2.standby_losses) == (1.5, 3.0)
        heaters = {heater.identifier: heater for heater in system.heaters}
        assert sorted(heaters) == [H_E, H_HP]
        assert type(heaters[H_E]).__name__ == "PhHvacHotWaterHeaterElectric"
        assert (heaters[H_E].percent_coverage, heaters[H_E].in_conditioned_space) == (0.3, True)
        assert type(heaters[H_HP]).__name__ == "PhHvacHotWaterHeaterHeatPump_Annual"
        assert (heaters[H_HP].percent_coverage, heaters[H_HP].total_system_perf_ratio) == (0.7, 2.5)
        assert system.number_tap_points == 8
        assert (system.recirc_temp, system.recirc_hours) == (60.0, 24), "read-only, from piping, none yet"
    rows = result[HOT_WATER_SECTION_ID]["hot_water"]
    assert [(row["zone_id"], row["zone_name"], row["system_identifier"]) for row in rows] == [
        (ZONE_A, "Zone A", HWS_1),
        (ZONE_B, "Zone B", HWS_1),
    ]
    assert rows[0]["digest"] == rows[1]["digest"]


def test_conformance_reads_back_each_slot_and_fails_on_a_tampered_row_or_an_unreported_system() -> None:
    result = run(document())
    model = reloaded(result)
    fields = result[HOT_WATER_SECTION_ID]
    section = HotWaterSection()
    section.conformance(model, fields)

    for key, bad in (
        ("tank_1_identifier", T2),
        ("tank_2_capacity_l", 250.0),
        ("number_tap_points", 6),
        ("heater_identifiers", [H_E]),
        ("digest", "0" * 64),
    ):
        tampered = copy.deepcopy(fields)
        tampered["hot_water"][1][key] = bad
        with pytest.raises(ValueError, match="hot water system is"):
            section.conformance(model, tampered)

    with pytest.raises(ValueError, match="did not report"):
        section.conformance(model, {"hot_water": fields["hot_water"][:1]})


def test_two_rooms_translated_unequal_under_one_identifier_fail_conformance_on_the_overwritten_room() -> None:
    value = document()
    records(value)[0]["tank_1"]["storage_capacity_l"] = 250.0
    result = run(value)
    rows = result[HOT_WATER_SECTION_ID]["hot_water"]
    assert rows[0]["digest"] != rows[1]["digest"]
    by_room = systems(result)
    assert by_room[ZONE_A].tank_1.storage_capacity == by_room[ZONE_B].tank_1.storage_capacity, (
        "honeybee-ph keeps one system for the shared identifier, hiding the difference"
    )
    with pytest.raises(ValueError, match="hot water system is"):
        HotWaterSection().conformance(reloaded(result), result[HOT_WATER_SECTION_ID])


#: Each stored piping calculation method and the honeybee-ph method object, with its basis where it has one.
METHOD_OBJECTS = {
    1: ("PhHwPipingMethodIndividualPipes", None),
    2: ("PhHwPipingMethodSimplifiedCalculator", None),
    3: ("PhHwPipingMethodCalculator", "unit"),
    4: ("PhHwPipingMethodCalculator", "floor"),
}


@pytest.mark.parametrize("method", sorted(METHOD_OBJECTS))
def test_a_piping_calculation_method_exports_as_its_method_object_with_no_finding(method: int) -> None:
    value = document()
    for record in records(value):
        record["piping_calc_method"] = method
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    assert result["findings"] == []
    for system in systems(result).values():
        assert system.piping_method.calc_method == method
    for room in json.loads(result["canonical_model"]["hbjson"])["rooms"]:
        written = room["properties"]["ph_hvac"]["hot_water_system"]["piping_method"]
        assert (written["type"], written.get("basis")) == METHOD_OBJECTS[method]
    check(result["canonical_model"], result, SECTIONS)


@pytest.mark.parametrize(
    ("method", "choice", "value", "written"),
    [
        (3, None, None, ("low_flow", None)),
        (4, "standard_flow", None, ("standard_flow", None)),
        (3, "low_flow", None, ("low_flow", None)),
        (3, "user_defined", 0.9, ("user_defined", 0.9)),
        (1, "standard_flow", None, (None, None)),
        (None, "standard_flow", None, (None, None)),
    ],
)
def test_a_fixture_choice_rides_on_the_methods_that_carry_it_and_the_row_reports_what_is_written(
    method: int | None, choice: str | None, value: float | None, written: tuple[str | None, float | None]
) -> None:
    document_ = document()
    for record in records(document_):
        record.update(piping_calc_method=method, fixture_effectiveness=choice, fixture_effectiveness_value=value)
    result = run(document_)
    assert result["findings"] == []
    check(result["canonical_model"], result, SECTIONS)
    for row in result[HOT_WATER_SECTION_ID]["hot_water"]:
        assert (row["piping_calc_method"], row["fixture_choice"], row["segment"]) == (method, choice, "Main")
        assert (row["fixture_effectiveness"], row["fixture_effectiveness_value"]) == written


def test_a_system_with_no_fixture_choice_exports_as_one_stored_before_the_field_existed() -> None:
    before, now = document(), document()
    for record in records(before) + records(now):
        record["piping_calc_method"] = 3
    for record in records(before):
        del record["fixture_effectiveness"], record["fixture_effectiveness_value"]
    assert run(before)[HOT_WATER_SECTION_ID] == run(now)[HOT_WATER_SECTION_ID], "each row's digest covers its system"


def test_a_system_with_no_method_writes_no_piping_method() -> None:
    result = run(document())
    assert all(record["piping_calc_method"] is None for record in records(document()))
    assert "piping_method" not in result["canonical_model"]["hbjson"]
    assert all(system.piping_method is None for system in systems(result).values())


@pytest.mark.parametrize(
    ("path", "bad", "label"),
    [
        (("tank_1", "standby_fraction"), 1.2, "standby_fraction"),
        (("tank_1", "tank_type"), "2-DHW only", "tank_type"),
        (("tank_2", "quantity"), 0, "quantity"),
        (("heaters", 1, "total_system_perf_ratio"), None, "total_system_perf_ratio"),
        (("heaters", 0, "cop_1"), 2.5, "takes no cop_1"),
        (("heaters", 0, "variant"), "boiler", "variant"),
        (("number_tap_points",), 0, "number_tap_points"),
        (("piping_calc_method",), 5, "piping_calc_method"),
        (("fixture_effectiveness",), "high_flow", "fixture_effectiveness"),
        (("fixture_effectiveness",), "user_defined", "fixture_effectiveness_value"),
        (("fixture_effectiveness_value",), 0.9, "fixture_effectiveness_value"),
    ],
)
def test_a_bad_record_value_is_a_record_error_that_blocks_its_pair(
    path: tuple[Any, ...], bad: object, label: str
) -> None:
    value = document()
    target: Any = records(value)[0]
    for step in path[:-1]:
        target = target[step]
    target[path[-1]] = bad
    result = run(value)
    assert result["summary"]["publishable"] is False
    [finding] = [row for row in result["findings"] if row["section"] == HOT_WATER_SECTION_ID]
    assert (finding["code"], finding["object_id"], finding["blocks_export"]) == (
        "object.unavailable",
        records(value)[0]["id"],
        True,
    )
    assert label in finding["message"]


def test_tank_and_heater_user_data_ride_on_their_objects() -> None:
    value = document()
    for record in records(value):
        record["tank_1"]["user_data"] = {"maker_ref": "T-300"}
        record["heaters"][1]["user_data"] = {"maker_ref": "HP-1"}
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    system = systems(result)[ZONE_A]
    assert system.tank_1.user_data == {"maker_ref": "T-300"}
    assert {heater.identifier: heater.user_data for heater in system.heaters} == {H_E: {}, H_HP: {"maker_ref": "HP-1"}}

    records(value)[0]["tank_1"]["user_data"] = {"ph_composer": {"x": 1}}
    assert run(value)["summary"]["publishable"] is False, "the reserved key is refused"


@pytest.mark.parametrize(
    "changes",
    [{"rating": None}, {"performance_ratio": 0}, {"source_energy_factor": None}, {"co2e_factor": -1}, {"cop_1": 2.0}],
)
def test_a_user_defined_heater_missing_a_value_blocks_its_pair(changes: dict[str, Any]) -> None:
    value = document()
    records(value)[0]["heaters"][0].update(RATED_HEATER | changes)
    result = run(value)
    assert result["summary"]["publishable"] is False
    assert [row["code"] for row in result["findings"]] == ["object.unavailable"]


def test_a_rated_heater_is_reported_with_its_rating_and_what_it_carries() -> None:
    value = document()
    for record in records(value):
        record["heaters"][0].update(RATED_HEATER)
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)
    rating = {"kind": "uef_tank", "value": 0.93, "energy_factor": 0.95}
    numbers = {"performance_ratio": 1.05, "source_energy_factor": 2.014, "co2e_factor": 0.0}
    [first, second] = result[HOT_WATER_SECTION_ID]["hot_water"]
    assert first["rated_heaters"] == [{"identifier": H_E, "display_name": "H-E", **rating, **numbers}]
    assert first["rated_heaters"] == second["rated_heaters"]


def test_the_golden_names_every_tank_and_heater_value_this_section_reads() -> None:
    """Ruby writes every Tank value and every Heater efficiency value, null where the variant takes none, so a name
    changed on one side fails here."""
    record = records(document())[0]
    identity = {"identifier", "display_name"}
    assert set(record["tank_1"]) == identity | set(TANK_FIELDS)
    efficiency = {key for fields in VARIANT_FIELDS.values() for key in fields}
    for heater in record["heaters"]:
        assert set(heater) == identity | {"variant", "percent_coverage", "in_conditioned_space", "rating"} | efficiency
    assert set(TANK_ATTRIBUTES) == set(TANK_FIELDS) and set(HEATER_ATTRIBUTES) == efficiency
    assert set(HEATER_CLASSES) == set(VARIANT_FIELDS)


def test_each_row_has_exactly_the_fields_the_ruby_contributor_declares() -> None:
    declared = json.loads(RESULT_FIELDS.read_text())["hot_water"]
    rows = run(document())[HOT_WATER_SECTION_ID]["hot_water"]
    assert rows and all(sorted(row) == sorted(declared) for row in rows)
