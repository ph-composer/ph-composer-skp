"""The Program sections (context/CONTRACTS.md, "Program export") over the five journeys tests/program_export_test.rb
writes: the HBJSON reloads in the pinned stack with one ProgramType per Dwelling for the residential default and one
for a Program with no rule, each Room's People extension and its devices where Ruby put them, each Schedule's
weekday rules, weeks off and ventilation periods, and each Building Segment's set points."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation import stack
from ph_composer_translation.program_sections import ROOMS_SECTION_ID, RoomProgramSection
from test_certification_sections import run

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures" / "programs" / "extraction.json"
#: The result fields each Ruby contributor declares, written by tests/program_export_test.rb.
RESULT_FIELDS = FIXTURE.with_name("result_fields.json")
DEFAULT_PROGRAM = "pgm_PHCDEFAULT01"


def extraction() -> dict[str, Any]:
    return json.loads(FIXTURE.read_text())


def model(result: dict[str, Any]) -> Any:
    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    return stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))


def rooms(result: dict[str, Any]) -> dict[str, Any]:
    return {room.display_name: room for room in model(result).rooms}


def records(value: dict[str, Any], section: str) -> list[dict[str, Any]]:
    return value["sections"][f"ph_composer.programs.export.{section}"]["records"]


def test_the_journeys_reload_with_a_program_type_per_dwelling_and_one_for_a_plain_program() -> None:
    result = run(extraction())
    assert result["summary"]["publishable"] is True, result["findings"]
    by_name = rooms(result)
    types = {name: room.properties.energy.program_type.identifier for name, room in by_name.items()}

    assert len({types[name] for name in ("Living", "Kitchen", "Bedroom")}) == 1, "the house is one Dwelling"
    assert types["Apt 1"] != types["Apt 2"], "each apartment is its own Dwelling"
    assert all(types[name].startswith(f"{DEFAULT_PROGRAM}-") for name in ("Living", "Apt 1", "Apt 2"))
    assert types["Corridor"] == types["Laundry"], "a Program with no rule exports once"
    assert "-" not in types["Corridor"]
    house = by_name["Living"].properties.energy.program_type
    assert house.lighting.properties.ph.ph_equipment.equipment_type == "PhPhiusLightingInterior"
    assert by_name["Corridor"].properties.energy.program_type.lighting.properties.ph.ph_equipment is None


def test_each_room_carries_its_counts_dwelling_and_devices() -> None:
    value = extraction()
    by_name = rooms(run(value))
    people = {name: room.properties.energy.people.properties.ph for name, room in by_name.items()}

    assert (people["Living"].number_bedrooms, people["Living"].number_people) == (3, 4.0), "on the largest Room"
    assert (people["Kitchen"].number_bedrooms, people["Kitchen"].number_people) == (0, 0.0)
    assert people["Living"].dwellings.identifier == people["Kitchen"].dwellings.identifier, "one shared Dwelling"
    assert people["Apt 2"].dwellings.num_dwellings == 2
    assert people["Corridor"].dwellings.num_dwellings == 0, "untagged, as PHX reads a Room in no Dwelling"

    def devices(name: str) -> list[tuple[str, int]]:
        loads = by_name[name].properties.energy.process_loads
        return sorted(
            (load.properties.ph.ph_equipment.equipment_type, load.properties.ph.ph_equipment.quantity)
            for load in loads
            if load.properties.ph.ph_equipment is not None
        )

    assert len(devices("Living")) == 8 and devices("Kitchen") == []
    assert {quantity for _type, quantity in devices("Apt 2")} == {2}, "the default Set's appliances times two units"
    assert len(devices("Apt 2")) == 5, "on the Multifamily method the Phius single-family devices are left out"
    assert devices("Laundry") == [("PhClothesDryer", 1), ("PhClothesWasher", 1)]
    assert devices("Lab") == [], "a Set in a non-residential Segment is left out: the Program's watts stand for it"
    # The People extension's identifiers are Ruby's, so the HBJSON is the same each run.
    rows = {row["id"]: row for row in records(value, "rooms")}
    for name, room in by_name.items():
        dwelling = rows[room.identifier]["dwelling"]
        if dwelling:
            assert people[name].dwellings.identifier == dwelling["identifier"]


def test_a_multifamily_segments_loads_ride_on_one_room_at_0_w_and_its_rooms_take_their_plug_loads() -> None:
    """The Apartments hold 3 units, so they are on the Multifamily method: Apt 1, their first Zone, carries the loads
    as user-defined devices of 0 W, and each Dwelling's largest Room its plug loads as a plain Process."""
    value = extraction()
    by_name = rooms(run(value))
    rows = {row["name"]: row for row in records(value, "rooms")}

    def processes(name: str) -> dict[str, Any]:
        return {load.identifier: load for load in by_name[name].properties.energy.process_loads}

    loads = [load for load in processes("Apt 1").values() if "-multifamily-" in load.identifier]
    assert sorted(type(load.properties.ph.ph_equipment).__name__ for load in loads) == [
        "PhCustomAnnualLighting",
        "PhCustomAnnualLighting",
        "PhCustomAnnualMEL",
    ]
    assert {load.watts for load in loads} == {0.0}, "EnergyPlus takes the plug loads from the plain Process"
    assert {load.properties.ph.ph_equipment.quantity for load in loads} == {1}
    for name in ("Apt 1", "Apt 2"):
        plain = processes(name)[f"{rows[name]['id']}_plug_loads"]
        assert plain.properties.ph.ph_equipment is None
        assert plain.watts == pytest.approx(rows[name]["plug_load_w"])
    assert not any("-multifamily-" in identifier for identifier in processes("Apt 2"))
    lighting = by_name["Apt 1"].properties.energy.program_type.lighting
    assert lighting.properties.ph.ph_equipment is None, "the interior lighting load stands for the Phius rule's device"
    assert lighting.watts_per_area > 0, "EnergyPlus keeps the Program's lighting"


def test_conformance_refuses_a_second_copy_of_a_multifamily_load_and_a_single_family_device() -> None:
    result = run(extraction())
    fields = result[ROOMS_SECTION_ID]
    RoomProgramSection().conformance(model(result), fields)
    # Each case adds a device to Apt 2, counted so the device count passes and the multifamily check is what refuses.
    next(row for row in fields["rooms"] if row["name"] == "Apt 2")["device_count"] += 1

    reloaded = model(result)
    by_name = {room.display_name: room for room in reloaded.rooms}
    copy = next(load for load in by_name["Apt 1"].properties.energy.process_loads if "-multifamily-" in load.identifier)
    twin = copy.duplicate()
    twin.identifier = f"{copy.identifier}-twin"
    by_name["Apt 2"].properties.energy.add_process_load(twin)
    with pytest.raises(ValueError, match="is on 2 Rooms"):
        RoomProgramSection().conformance(reloaded, fields)

    reloaded = model(result)
    by_name = {room.display_name: room for room in reloaded.rooms}
    mel = stack.load("honeybee_energy.load.process").Process("mel", 10.0, None, "Electricity")
    mel.properties.ph.ph_equipment = stack.load("honeybee_energy_ph.load.ph_equipment").PhPhiusMEL()
    by_name["Apt 2"].properties.energy.add_process_load(mel)
    with pytest.raises(ValueError, match="carries PhPhiusMEL"):
        RoomProgramSection().conformance(reloaded, fields)


def test_schedules_carry_their_weekday_rules_weeks_off_and_ventilation_periods() -> None:
    schedules = {schedule.display_name: schedule for schedule in model(run(extraction())).properties.energy.schedules}

    day = schedules["School day"]
    assert len(day.schedule_rules) == 2, "the year either side of the summer weeks off"
    first = day.schedule_rules[0]
    assert (first.apply_monday, first.apply_friday, first.apply_saturday, first.apply_sunday) == (
        True,
        True,
        False,
        False,
    )
    assert (first.end_date.month, first.end_date.day) == (7, 3)
    assert (day.schedule_rules[1].start_date.month, day.schedule_rules[1].start_date.day) == (8, 29)
    assert day.default_day_schedule.values == (0.0,), "a day off is off all day"
    assert (day.properties.ph.operating_days_wk, day.properties.ph.operating_weeks_year) == (5, 44)
    assert list(day.properties.ph.daily_operating_periods) == [], "occupancy and lighting carry no periods"

    air = schedules["Lab air"]
    periods = [
        (period.name, period.start_hour, period.end_hour) for period in air.properties.ph.daily_operating_periods
    ]
    assert periods == [("high", 0, 2), ("standard", 2, 12), ("basic", 12, 20), ("minimum", 20, 24)]


def test_each_segment_takes_its_set_points() -> None:
    by_name = rooms(run(extraction()))
    points = {
        name: (
            room.properties.ph.ph_bldg_segment.set_points.winter,
            room.properties.ph.ph_bldg_segment.set_points.summer,
        )
        for name, room in by_name.items()
    }
    assert points["Living"] == (20.0, 25.0)
    assert points["Lab"] == points["Classroom"] == (20.0, 26.0), "the School carries its first Zone's pair"


def test_a_non_residential_segment_takes_its_average_occupants() -> None:
    by_name = rooms(run(extraction()))
    averages = {name: room.properties.ph.ph_bldg_segment.average_occupants for name, room in by_name.items()}
    assert averages["Classroom"] == averages["Lab"] == 6.7
    assert averages["Living"] is None, "a residential Segment's occupants come from its Dwellings"


def test_an_unknown_device_class_refuses_its_room_and_names_the_class() -> None:
    value = extraction()
    room = next(row for row in records(value, "rooms") if row["devices"])
    room["devices"][0]["class"] = "PhToaster"
    result = run(value)
    assert result["summary"]["publishable"] is False
    assert any("PhToaster" in str(finding) for finding in result["findings"])


def test_every_result_row_holds_exactly_the_fields_ruby_declares() -> None:
    result = run(extraction())
    for section, fields in json.loads(RESULT_FIELDS.read_text()).items():
        for field, keys in fields.items():
            rows = result[section][field]
            assert rows, f"{section} {field} has rows"
            assert all(sorted(row) == sorted(keys) for row in rows), f"{section} {field}"


def test_a_fractional_bedroom_count_reaches_the_people_extension_as_entered() -> None:
    value = extraction()
    room = next(row for row in records(value, "rooms") if row["number_bedrooms"] > 0)
    room["number_bedrooms"] = 1.5
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    reloaded = {room.identifier: room for room in model(result).rooms}[room["id"]]
    assert reloaded.properties.energy.people.properties.ph.number_bedrooms == 1.5
    rows = {row["zone_id"]: row for row in result["ph_composer.programs.export.rooms"]["rooms"]}
    assert rows[room["id"]]["number_bedrooms"] == 1.5


@pytest.mark.parametrize(("change", "refused"), [(0.0, False), (0.00009, False), (0.0003, True), (-0.0003, True)])
def test_conformance_holds_the_reported_floor_area_to_honeybees(change: float, refused: bool) -> None:
    result = run(extraction())
    reloaded = model(result)
    fields = result[ROOMS_SECTION_ID]
    row = next(row for row in fields["rooms"] if row["name"] == "Living")
    row["floor_area_m2"] = 20.0 * (1 + change)
    if refused:
        with pytest.raises(ValueError, match="m² of floor"):
            RoomProgramSection().conformance(reloaded, fields)
    else:
        RoomProgramSection().conformance(reloaded, fields)


def test_conformance_takes_a_room_with_no_floor_and_refuses_one_reported_with_some() -> None:
    result = run(extraction())
    reloaded = model(result)
    fields = result[ROOMS_SECTION_ID]
    room = next(room for room in reloaded.rooms if room.display_name == "Living")
    floor = next(face for face in room.faces if face.type.name == "Floor")
    floor.type = stack.load("honeybee.facetype").face_types.wall
    with pytest.raises(ValueError, match="m² of floor"):
        RoomProgramSection().conformance(reloaded, fields)
    next(row for row in fields["rooms"] if row["name"] == "Living")["floor_area_m2"] = 0.0
    RoomProgramSection().conformance(reloaded, fields)


def test_a_zone_with_a_split_wall_drawn_inside_out_reports_the_volume_phx_reads_back() -> None:
    """The Room as built takes these Faces as drawn. PHX reads the file at 1 cm, where they close and turn outward."""
    value = extraction()
    record = next(row for row in records(value, "rooms") if row["name"] == "Living")
    faces = value["sections"]["ph_composer.zones.faces.export.faces"]["records"]
    own = [row for row in faces if row["zone_id"] == record["id"]]
    for row in own:
        row["geometry"]["loops_m"] = [list(reversed(loop)) for loop in row["geometry"]["loops_m"]]
    floor = next(row for row in own if row["face_type"] == "Floor")["geometry"]["loops_m"][0]
    floor.insert(1, [(a + b) / 2 for a, b in zip(floor[0], floor[1], strict=True)])
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    row = next(row for row in result[ROOMS_SECTION_ID]["rooms"] if row["name"] == "Living")
    assert row["volume_m3"] == pytest.approx(record["volume_m3"]) == pytest.approx(row["panel_volume_m3"])
    reloaded = model(result)
    RoomProgramSection().conformance(reloaded, result[ROOMS_SECTION_ID])
    row["volume_m3"] = -row["volume_m3"]
    with pytest.raises(ValueError, match="reads back as"):
        RoomProgramSection().conformance(reloaded, result[ROOMS_SECTION_ID])
