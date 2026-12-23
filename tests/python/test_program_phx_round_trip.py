"""The PHX round trip of the Program export (context/CONTRACTS.md, "Program export"): the canonical HBJSON of the
five journeys tests/ruby/program_export_test.rb writes, converted by the pinned PHX of the optional `phx` group to WUFI
XML and METr JSON, reads back per Building Segment the dwelling units, occupants and bedrooms, the lighting and
ventilation PHX takes from each Room's Program, the appliances with their quantities, and the set points, against
the values Ruby derived in the extraction. The School is non-residential, so PHX drops its devices. Skipped
without the group: `uv run --group phx pytest tests/python/test_program_phx_round_trip.py`."""

from __future__ import annotations

import datetime
import json
import math
import re
from typing import Any

import pytest

from test_certification_sections import run
from test_enclosed_volume import CASES
from test_program_sections import extraction, records
from test_site_phx_round_trip import convert

pytest.importorskip("PHX.from_HBJSON.create_project")


def tags(block: str, tag: str) -> list[str]:
    return re.findall(rf"<{tag}(?: [^>]*)?>([^<]*)</{tag}>", block)


def wufi_variants(xml: str) -> dict[str, str]:
    variants = {}
    for block in re.findall(r"<Variant index=\"\d+\">(.*?)</Variant>", xml, re.S):
        variants[tags(block, "Name")[0]] = block
    return variants


def metr_variants(metr: dict[str, Any]) -> dict[str, str]:
    return {variant["n"]: repr(variant) for variant in metr["lVariant"]}


def metr_values(block: str, key: str) -> list[str]:
    return re.findall(rf"'{key}': ([^,}}]+)", block)


WEEKDAYS = ("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")


def _schedule_annual_mean(schedule: dict[str, Any] | None) -> float:
    if schedule is None:
        return 1.0
    op_mean = sum(schedule["operating_day"]) / len(schedule["operating_day"])
    off_vals = schedule["off_day"]
    off_mean = sum(off_vals) / len(off_vals) if off_vals else op_mean
    weekdays = set(schedule["operating_weekdays"])
    periods = [(tuple(start), tuple(end)) for start, end in schedule["operating_dates"]]
    day = datetime.date(2017, 1, 1)
    total = 0.0
    for _ in range(365):
        month_day = (day.month, day.day)
        in_period = any(start <= month_day <= end for start, end in periods)
        total += op_mean if (in_period and WEEKDAYS[day.weekday()] in weekdays) else off_mean
        day += datetime.timedelta(days=1)
    return total / 365.0


def segment_expectations(value: dict[str, Any]) -> dict[str, dict[str, Any]]:
    """Per Building Segment, what Ruby wrote: units, occupants and bedrooms over its Rooms, and its set points. A
    non-residential Segment without Dwelling counts relies on PHX to derive its 24-hour occupant quantity from its
    Rooms' occupancy Programs (people_per_area * floor_area_m2 * occupancy_schedule annual mean), rounded half up."""
    zones = {row["id"]: row for row in value["sections"]["ph_composer.zones.export.zones"]["records"]}
    categories = {
        row["name"]: row["category"]
        for row in value["sections"]["ph_composer.certification.export.segments"]["records"]
    }
    program_types = {row["id"]: row for row in records(value, "program_types")}
    schedules = {row["id"]: row for row in records(value, "schedules")}
    rooms = records(value, "rooms")
    found: dict[str, dict[str, Any]] = {}
    for point in records(value, "set_points"):
        members = [room for room in rooms if zones[room["id"]]["building_segment"] == point["name"]]
        dwellings = {
            room["dwelling"]["identifier"]: room["dwelling"]["num_dwellings"] for room in members if room["dwelling"]
        }
        explicit_people = sum(room["number_people"] for room in members)
        if categories[point["name"]] == "non_residential" and explicit_people == 0:
            avg = 0.0
            for room in members:
                people = program_types[room["program_type_id"]].get("people")
                if people and people.get("people_per_area") is not None:
                    sched_id = people.get("occupancy_schedule_id")
                    sched = schedules.get(sched_id) if sched_id else None
                    avg += room["floor_area_m2"] * people["people_per_area"] * _schedule_annual_mean(sched)
            occupants: float = math.floor(avg + 0.5)
        else:
            occupants = explicit_people
        found[point["name"]] = {
            "units": max(sum(dwellings.values()), 1),
            "occupants": occupants,
            "bedrooms": sum(room["number_bedrooms"] for room in members),
            "set_points": (point["winter_c"], point["summer_c"]),
            "devices": {
                device["identifier"]: sum(
                    other["attributes"]["quantity"]
                    for room in members
                    for other in room["devices"]
                    if other["identifier"] == device["identifier"]
                )
                for room in members
                for device in room["devices"]
            },
        }
    return found


def test_the_five_journeys_read_back_occupancy_devices_ventilation_and_set_points() -> None:
    value = extraction()
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    xml, metr = convert(result)
    wufi, metr_rows = wufi_variants(xml), metr_variants(metr)
    expected = segment_expectations(value)
    assert set(wufi) == set(metr_rows) == set(expected) == {"House", "Apartments", "School"}

    for name, want in expected.items():
        block, metr_block = wufi[name], metr_rows[name]
        assert int(tags(block, "NumberUnits")[0]) == want["units"], name
        assert int(tags(block, "OccupantQuantityUserDef")[0]) == int(want["occupants"]), name
        assert int(tags(block, "NumberBedrooms")[0]) == want["bedrooms"], name
        assert (
            float(tags(block, "IndoorTemperature")[0]),
            float(tags(block, "OverheatingTemperatureThreshold")[0]),
        ) == (want["set_points"]), name
        assert float(metr_values(metr_block, "indoorT")[0]) == want["set_points"][0], name
        assert float(metr_values(metr_block, "overhTLim")[0]) == want["set_points"][1], name
        assert int(metr_values(metr_block, "nUnits")[0]) == want["units"], name
        assert int(metr_values(metr_block, "nOcc")[0]) == int(want["occupants"]), name
        assert int(metr_values(metr_block, "nBedR")[0]) == want["bedrooms"], name

    # No journey's Segment has a blower-door result, so each carries its Programs' infiltration, 0.0003 m³/s per m²
    # of exterior area at 4 Pa, which PHX converts to q50 (create_variant.py).
    q50 = 0.0003 * (50 / 4) ** 0.65 * 3600
    for name, block in wufi.items():
        assert float(tags(block, "EnvelopeAirtightnessCoefficient")[0]) == pytest.approx(q50, abs=0.01), name

    # Journeys 1 to 3: the house's 4 occupants, and the apartments' 3 + 3 by the Phius rule over two Dwellings.
    assert int(tags(wufi["House"], "OccupantQuantityUserDef")[0]) == 4
    assert int(tags(wufi["Apartments"], "OccupantQuantityUserDef")[0]) == 6
    assert int(tags(wufi["Apartments"], "NumberUnits")[0]) == 3, "Apt 1 and Apt 2's two units"

    # The School's 24-hour occupant quantity is derived by PHX from its Rooms' occupancy Programs: Classroom
    # (0.25 people/m² * 30 m² * 8/24 h * 220/365 days ≈ 1.51) + Lab (0.1 * 20 * 1.0 = 2.0) = 3.51 -> 4 rounded half
    # up. Its Rooms keep their design occupancy on lPersZ for people heat gains.
    school = next(variant for variant in metr["lVariant"] if variant["n"] == "School")
    loads = school["building"]["lZone"][0]["loadsZ"]
    assert (loads["nOcc"], int(tags(wufi["School"], "OccupantQuantityUserDef")[0])) == (4, 4)
    assert sorted(person["nOcc"] for person in loads["lPersZ"]) == pytest.approx([2.0, 7.5])

    # Appliances: the default Set merged across the Apartments' Rooms by identifier, 1 + 2 of each; none in the
    # non-residential School. The House carries the interior lighting device; the Apartments' 3 units put them on the
    # Multifamily method, so their three loads above 0 kWh stand for the four Phius single-family devices.
    devices = {name: re.findall(r"<Device index=\"\d+\">(.*?)</Device>", block, re.S) for name, block in wufi.items()}
    assert len(devices["House"]) == 9, "eight default devices and the interior lighting"
    assert len(devices["Apartments"]) == 10, "the default five appliances, the Laundry's two and three loads"
    assert devices["School"] == []
    # The School's equipment is its Programs' watts alone: the Lab's Set is left out, so PHX adds no device Process.
    assert "Laundry" not in wufi["School"]
    quantities = sorted(int(tags(device, "Quantity")[0]) for device in devices["Apartments"])
    assert quantities == sorted([3] * 5 + [1, 1] + [1, 1, 1]), quantities
    assert sorted(int(tags(device, "Type")[0]) for device in devices["Apartments"])[-3:] == [17, 17, 18]

    # Ventilation from each Room's Program: the Classroom's per person over 0.25 people/m² × 30 m², the Lab's six
    # air changes over its 60 m³, both in m³/h.
    supply = sorted(float(flow) for flow in tags(wufi["School"], "DesignVolumeFlowRateSupply"))
    assert supply == pytest.approx(sorted([0.0038 * 0.25 * 30 * 3600, 6.0 * 60.0]))
    # Lighting PHX reads per Room: the Classroom's 8 W/m² and the Lab's 10.
    assert sorted(float(power) for power in tags(wufi["School"], "InstalledLightingPower")) == [8.0, 10.0]

    # Residential lighting: each House Room's installed power is its ProgramType's Phius interior rule per m².
    house = next(row for row in records(value, "program_types") if row["name"].startswith("Residential default (House"))
    for power in tags(wufi["House"], "InstalledLightingPower"):
        assert float(power) == pytest.approx(house["lighting"]["watts_per_area"])


def test_a_rate_per_floor_area_reaches_metr_over_the_floor_faces_the_run_reports() -> None:
    """PHX multiplies a rate per floor area by the Room's Floor Faces and shares the flow over its Spaces by their
    unweighted floor. The Zone's total is then the rate over the one area the panel and the report state, whether its
    Spaces cover it, part of it or several storeys of it, and whatever they weigh. A Room with no Space gets none."""
    result = run(extraction())
    reported = {row["name"]: row["floor_area_m2"] for row in result["ph_composer.programs.export.rooms"]["rooms"]}
    model = json.loads(result["canonical_model"]["hbjson"])
    for program in model["properties"]["energy"]["program_types"]:
        program["ventilation"].update(flow_per_area=0.001, flow_per_person=0, flow_per_zone=0, air_changes_per_hour=0)
    spaces = {room["display_name"]: room["properties"]["ph"]["spaces"] for room in model["rooms"]}
    segment = spaces["Classroom"][0]["volumes"][0]["floor"]["floor_segments"][0]
    segment["weighting_factor"] = 0.6
    # The Classroom is 6 m deep in x: its Space now covers half of the Floor Face.
    segment["geometry"]["boundary"] = [[min(x, 3.0), y, z] for x, y, z in segment["geometry"]["boundary"]]
    upper = json.loads(json.dumps(spaces["Corridor"][0]))
    upper.update(identifier=f"{upper['identifier']}_upper", name="Upper")
    spaces["Corridor"].append(upper)
    spaces["Lab"].clear()

    hbjson = json.dumps(model)
    _xml, metr = convert(dict(result, canonical_model=dict(result["canonical_model"], hbjson=hbjson)))
    flows: dict[str, float] = {}
    areas: dict[str, float] = {}
    for block in metr_variants(metr).values():
        for name, area, flow in re.findall(
            r"\{'n': '\d+-([^']+)', 'tRoom': [^}]*?'area': ([\d.]+)[^}]*?'dVFrSup': ([\d.]+)", block
        ):
            flows[name], areas[name] = float(flow), float(area)
    assert areas["Classroom"] == pytest.approx(9.0), "15 m² of Space weighted 0.6"
    assert flows["Classroom"] == pytest.approx(3.6 * reported["Classroom"]) == pytest.approx(108.0)
    assert flows["Corridor"] + flows["Upper"] == pytest.approx(3.6 * reported["Corridor"]) == pytest.approx(72.0)
    assert "Lab" not in flows
    for name in ("Living", "Kitchen", "Bedroom", "Laundry"):
        assert flows[name] == pytest.approx(3.6 * reported[name]), name


def test_air_changes_reach_metr_over_the_room_volume_the_run_reports_beside_every_other_rate() -> None:
    """PHX multiplies air changes by honeybee's Room volume, adds the Program's other rates and shares the sum over the
    Room's Spaces. The Zone's total then follows the one volume the panel and the report state, not its Spaces' net
    volume, which is half of it or less here. A Room with no Space gets none, and supply and extract are equal."""
    result = run(extraction())
    rooms = {row["name"]: row for row in result["ph_composer.programs.export.rooms"]["rooms"]}
    model = json.loads(result["canonical_model"]["hbjson"])
    people = {}
    for program in model["properties"]["energy"]["program_types"]:
        program["ventilation"].update(
            flow_per_area=0.0002, flow_per_person=0.002, flow_per_zone=0.01, air_changes_per_hour=0.4
        )
        people[program["identifier"]] = program["people"]["people_per_area"]
    spaces = {room["display_name"]: room["properties"]["ph"]["spaces"] for room in model["rooms"]}
    volume = spaces["Classroom"][0]["volumes"][0]
    segment = volume["floor"]["floor_segments"][0]
    # The Classroom is 6 m deep in x: its Space now covers half of it.
    segment["geometry"]["boundary"] = [[min(x, 3.0), y, z] for x, y, z in segment["geometry"]["boundary"]]
    upper = json.loads(json.dumps(spaces["Corridor"][0]))
    upper.update(identifier=f"{upper['identifier']}_upper", name="Upper")
    spaces["Corridor"].append(upper)
    spaces["Lab"].clear()

    hbjson = json.dumps(model)
    _xml, metr = convert(dict(result, canonical_model=dict(result["canonical_model"], hbjson=hbjson)))
    flows: dict[str, float] = {}
    for block in metr_variants(metr).values():
        for name, supply, extract in re.findall(
            r"\{'n': '\d+-([^']+)', 'tRoom': [^}]*?'dVFrSup': ([\d.]+), 'dVFrEx': ([\d.]+)", block
        ):
            assert supply == extract, name
            flows[name] = float(supply)
    assert "Lab" not in flows
    flows["Corridor"] += flows.pop("Upper")
    assert rooms["Classroom"]["volume_m3"] == pytest.approx(90.0)
    for name in ("Classroom", "Corridor"):
        area, room_volume = rooms[name]["floor_area_m2"], rooms[name]["volume_m3"]
        occupants = people[rooms[name]["program_type_id"]] * area
        other = (0.0002 * area + 0.002 * occupants + 0.01) * 3600
        assert flows[name] == pytest.approx(0.4 * room_volume + other, abs=0.01), name


def test_a_lighting_density_reaches_metr_over_each_spaces_icfa() -> None:
    """METr applies each lighting row's `instLP` to `frFloorA` × the zone's floor area. PHX writes the Room's density
    as it is and a Space's share of the Segment's iCFA, so a Space's watts are its density over its own iCFA, the area
    the Programs view's lighting uses: neither its unweighted floor nor its Room's Floor Faces."""
    result = run(extraction())
    model = json.loads(result["canonical_model"]["hbjson"])
    spaces = {room["display_name"]: room["properties"]["ph"]["spaces"] for room in model["rooms"]}
    segment = spaces["Classroom"][0]["volumes"][0]["floor"]["floor_segments"][0]
    segment["weighting_factor"] = 0.6
    # The Classroom is 6 m deep in x over 30 m² of Floor Faces: its Space now covers 15 m², weighted to 9.
    segment["geometry"]["boundary"] = [[min(x, 3.0), y, z] for x, y, z in segment["geometry"]["boundary"]]

    hbjson = json.dumps(model)
    _xml, metr = convert(dict(result, canonical_model=dict(result["canonical_model"], hbjson=hbjson)))
    school = next(variant for variant in metr["lVariant"] if variant["n"] == "School")
    (zone,) = school["building"]["lZone"]
    zone_area = zone["flAreaZ"]["val"][zone["flAreaZ"]["iV"]]
    watts = {row["n"].split("-", 1)[1]: row["instLP"] * row["frFloorA"] * zone_area for row in zone["loadsZ"]["lLight"]}
    assert zone_area == pytest.approx(9.0 + 20.0), "the Classroom's 9 m² of iCFA and the Lab's 20"
    assert watts == {"Classroom": pytest.approx(8.0 * 9.0), "Lab": pytest.approx(10.0 * 20.0)}


def test_one_air_change_reaches_metr_as_the_volume_ruby_gives_however_the_zone_is_drawn() -> None:
    """Each Zone of tests/ruby/enclosed_volume_test.rb as a copy of the Classroom with that Zone's Faces, at one air
    change per hour and no other rate, so its `dVFrSup` is its volume."""
    result = run(extraction())
    model = json.loads(result["canonical_model"]["hbjson"])
    for program in model["properties"]["energy"]["program_types"]:
        program["ventilation"].update(flow_per_area=0, flow_per_person=0, flow_per_zone=0, air_changes_per_hour=1)
    classroom = next(row for row in model["rooms"] if row["display_name"] == "Classroom")
    model["rooms"] = []
    for index, case in enumerate(CASES):
        copy = json.loads(json.dumps(classroom))
        copy.update(identifier=f"case_{index}", display_name=case["name"])
        # A Classroom Face for each, with only its geometry changed: building honeybee Faces here would fill the stack's
        # global construction set, which tests/python/test_window_sections.py compares.
        wall = next(face for face in classroom["faces"] if face["boundary_condition"]["type"] == "Outdoors")
        copy["faces"] = [
            {
                **{key: value for key, value in wall.items() if key not in ("apertures", "doors")},
                "identifier": f"case_{index}_face_{at}",
                "geometry": {"type": "Face3D", "boundary": loops[0], **({"holes": loops[1:]} if loops[1:] else {})},
            }
            for at, loops in enumerate(case["faces"])
        ]
        copy["properties"]["ph"]["spaces"][0].update(identifier=f"case_{index}_space", name=f"case_{index}")
        model["rooms"].append(copy)
    model["properties"]["ph"]["building_segments"] = [
        segment
        for segment in model["properties"]["ph"]["building_segments"]
        if segment["identifier"] == classroom["properties"]["ph"]["ph_bldg_segment_id"]
    ]

    hbjson = json.dumps(model)
    _xml, metr = convert(dict(result, canonical_model=dict(result["canonical_model"], hbjson=hbjson)))
    block = "".join(metr_variants(metr).values())
    flows = re.findall(r"\{'n': '\d+-case_(\d+)', 'tRoom': [^}]*?'dVFrSup': ([\d.]+)", block)
    found = {CASES[int(index)]["name"]: float(flow) for index, flow in flows}
    assert found == {case["name"]: pytest.approx(case["volume_m3"], rel=5e-3) for case in CASES}


def single_family(value: dict[str, Any], segment: str) -> dict[str, Any]:
    """The extraction with `segment` back on its Phius single-family devices, as the Single-family method exports it:
    its rule ProgramTypes' Lighting carries the interior lighting device again, and its multifamily loads are gone."""
    zones = {row["id"]: row for row in value["sections"]["ph_composer.zones.export.zones"]["records"]}
    rooms = [room for room in records(value, "rooms") if zones[room["id"]]["building_segment"] == segment]
    house = next(row for row in records(value, "program_types") if row["lighting"]["device"] is not None)
    types = {room["program_type_id"] for room in rooms}
    for row in records(value, "program_types"):
        if row["id"] in types and row["id"] != row["program_id"]:
            row["lighting"]["device"] = dict(house["lighting"]["device"], identifier=f"{row['id']}-lighting_interior")
    for room in rooms:
        room.pop("multifamily", None)
        room.pop("plug_load_w", None)
        room["devices"] = [device for device in room["devices"] if "load" not in device]
    for point in records(value, "set_points"):
        if point["name"] == segment:
            point.pop("multifamily", None)
    return value


def test_the_interior_lighting_device_survives_whichever_room_comes_first() -> None:
    # PHX merges a Segment's Rooms; before 1.59.2 the merged Room kept only its first Room's Lighting, so the
    # Apartments lost the interior lighting device when a Room on a Program without the lighting rule came first
    # (PH-Tools/PHX#171). Reversing the Rooms puts the Laundry, on a Program with no lighting rule, first. The
    # Apartments are put back on the single-family devices, which carry that device.
    result = run(single_family(extraction(), "Apartments"))
    model = json.loads(result["canonical_model"]["hbjson"])
    for rooms in (model["rooms"], list(reversed(model["rooms"]))):
        hbjson = json.dumps({**model, "rooms": rooms})
        reordered = dict(result, canonical_model=dict(result["canonical_model"], hbjson=hbjson))
        xml, _metr = convert(reordered)
        block = wufi_variants(xml)["Apartments"]
        devices = re.findall(r"<Device index=\"\d+\">(.*?)</Device>", block, re.S)
        order = [room["display_name"] for room in rooms]
        assert len(devices) == 8, "the five appliances, the Laundry's two and the interior lighting"
        # WUFI-Passive's device type 14 is the interior lighting.
        assert [tags(device, "Type") for device in devices].count(["14"]) == 1, order


def test_utilization_patterns_read_back_the_schedule_forms() -> None:
    """The ventilation pattern from the Lab's four periods and its six days, in both files; the occupancy pattern of
    the School day from its ruleset, 8 h on 220 days (5 days over 44 weeks) of 8,760 h, as PHX's fallback reads
    every Schedule without periods."""
    xml, metr = convert(run(extraction()))
    vent = re.search(
        r"<UtilizationPatternVent index=\"\d+\">\s*<Name>Lab air</Name>(.*?)</UtilizationPatternVent>", xml, re.S
    )
    assert vent, "the Lab's ventilation pattern"
    block = vent.group(1)
    assert [float(tags(block, tag)[0]) for tag in ("OperatingDays", "OperatingWeeks")] == [6, 52]
    assert [float(tags(block, f"{period}_DOS")[0]) for period in ("Maximum", "Standard", "Basic", "Minimum")] == [
        2,
        10,
        8,
        4,
    ]
    assert [float(tags(block, f"{period}_PDF")[0]) for period in ("Maximum", "Standard", "Basic", "Minimum")] == [
        1.0,
        0.8,
        0.5,
        0.3,
    ]
    lab = next(row for row in metr["lUtilVentPH"] if row["n"] == "Lab air")
    assert (lab["OperDw"], lab["OperWy"], lab["MSBMdf"]) == (6, 52, [[2.0, 1.0], [10.0, 0.8], [8.0, 0.5], [4.0, 0.3]])

    day = re.search(
        r"<UtilizationPattern index=\"\d+\">\s*<IdentNr>\d+</IdentNr>\s*<Name>School day</Name>"
        r"(.*?)</UtilizationPattern>",
        xml,
        re.S,
    )
    assert day, "the School day's occupancy pattern"
    assert float(tags(day.group(1), "RelativeAbsenteeism")[0]) == pytest.approx(1 - 8 * 220 / 8760)


def test_non_residential_explicit_occupants_take_precedence_over_program_derivation() -> None:
    """When a non-residential Segment carries nonzero explicit Dwelling/Room occupants, PHX uses that count."""
    value = extraction()
    classroom = next(row for row in records(value, "rooms") if row["name"] == "Classroom")
    classroom["number_people"] = 3.0
    xml, metr = convert(run(value))
    wufi = wufi_variants(xml)
    school = next(variant for variant in metr["lVariant"] if variant["n"] == "School")
    loads = school["building"]["lZone"][0]["loadsZ"]
    assert (loads["nOcc"], int(tags(wufi["School"], "OccupantQuantityUserDef")[0])) == (3, 3)
