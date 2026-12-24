"""The Phius certification section (context/EXTENSIBILITY.md, "Building Segment settings"): each exported Building
Segment's values and factors reach the one honeybee-ph `BldgSegment` its Rooms share, attached at the `segment` host
after the Site section has set its `Site`, which stays; every value Ruby offers maps to a value the pinned
honeybee-ph enum accepts; the performance limits set where METr takes them from and, when entered, the four space
conditioning limits; and a record naming no exported Segment, or holding an unknown value, is refused."""

from __future__ import annotations

import json
from collections.abc import Callable
from pathlib import Path
from typing import Any, cast

import pytest

from ph_composer_translation import stack
from ph_composer_translation.certification_sections import (
    CERTIFICATION_SECTION_ID,
    CERTIFIED,
    FACTOR_NOTE,
    FACTORS,
    FIELDS,
    FLOORS,
    FUELS,
    LIMITS,
    LIMITS_FROM,
    SELECTION,
    SPACE_CONDITIONING,
)
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.coordinator import translate
from test_site_sections import comparable, document

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures" / "segments"
#: Ruby's values and defaults, written by tests/ruby/segment_certification_test.rb.
CHOICES = FIXTURES / "certification_choices.json"
#: The two-Segment extraction with non-default values on both, written by the same test.
EXTRACTION = FIXTURES / "certification_extraction.json"
ANNEX: dict[str, str | int | bool | None] = {
    "certified": True,
    "category": "non_residential",
    "program": "phius_2018_core",
    "use": "other",
    "status": "complete",
    "type": "mixed",
    "number_of_floors": 3,
}


def run(value: dict[str, Any]) -> dict[str, Any]:
    return cast(dict[str, Any], translate(value, SECTIONS).to_document())


def segments(result: dict[str, Any]) -> dict[str, Any]:
    model = stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))
    return {room.display_name: room.properties.ph.ph_bldg_segment for room in model.rooms}


def values(segment: Any) -> dict[str, str]:
    certification = segment.phius_certification
    return {field: str(getattr(certification, attribute).value) for field, (attribute, _) in FIELDS.items()}


def factor_rows(electricity: float = 1.832, entered: bool = False) -> list[dict[str, Any]]:
    """One row per fuel, with the source energy factor of grid electricity given."""
    return [
        {
            "fuel": fuel,
            "source_energy": electricity if fuel == "electricity" else 1.1,
            "source_energy_entered": entered and fuel == "electricity",
            "co2e_g_kwh": 250.0,
            "co2e_g_kwh_entered": False,
        }
        for fuel in FUELS
    ]


def limit_rows(heating_demand: float = 15.0, entered: bool = False) -> list[dict[str, Any]]:
    """The four space conditioning limits, honeybee-ph's defaults but the heating demand given, and no source energy
    limit."""
    defaults = {"heating_demand": heating_demand, "cooling_demand": 15.0, "heating_load": 10.0, "cooling_load": 10.0}
    rows = [
        {"limit": limit, "value": value, "entered": entered and limit == "heating_demand", "note": None}
        for limit, value in defaults.items()
    ]
    return [*rows, {"limit": "source_energy_per_person", "value": None, "entered": False, "note": None}]


def record(identifier: str, export_identifier: str, payload: dict[str, Any], **changes: Any) -> dict[str, Any]:
    values = {CERTIFIED: payload.get(CERTIFIED, True), **{key: payload[key] for key in (*FIELDS, FLOORS)}}
    factors = {FACTORS: factor_rows(), FACTOR_NOTE: None, LIMITS_FROM: "entered", LIMITS: limit_rows()}
    row = {"id": identifier, "export_identifier": export_identifier, "name": export_identifier}
    return {**row, **values, **factors, **changes}


def electricity(segment: Any) -> tuple[float, float]:
    """The source energy and CO2e factors of grid electricity on one `BldgSegment`."""
    fuel = FUELS["electricity"]
    return segment.source_energy_factors.get_factor(fuel).value, segment.co2e_factors.get_factor(fuel).value


def limits_of(segment: Any) -> tuple[Any, ...]:
    """Where a `BldgSegment`'s limits come from, then its four space conditioning limits."""
    certification = segment.phius_certification
    return (
        certification.localization_selection_type,
        *(getattr(certification, attribute) for attribute in SPACE_CONDITIONING.values()),
    )


def test_every_value_ruby_offers_maps_to_a_value_the_pinned_honeybee_ph_enum_accepts() -> None:
    stack.load("honeybee_ph")
    phius = stack.load("honeybee_ph.phius")
    choices = json.loads(CHOICES.read_text())
    assert set(choices["choices"]) == set(FIELDS)
    for field, offered in choices["choices"].items():
        attribute, mapped = FIELDS[field]
        assert set(offered) == set(mapped), field
        for value in offered:
            certification = phius.PhiusCertification()
            setattr(certification, attribute, mapped[value])
            assert getattr(certification, attribute).value == mapped[value]
    assert FIELDS["program"][1] == {key: facts["honeybee_ph"] for key, facts in choices["programs"].items()}
    defaults = phius.PhiusCertification()
    assert choices["defaults"].pop(CERTIFIED) is True
    assert stack.load("honeybee_ph.bldg_segment").BldgSegment().is_certified is True
    assert choices["defaults"].pop(FLOORS) is None
    assert SELECTION[choices["defaults"].pop(LIMITS_FROM)] == defaults.localization_selection_type
    assert set(choices["limits"]["from"]) == set(SELECTION)
    assert {
        limit["id"]: getattr(defaults, SPACE_CONDITIONING[limit["id"]])
        for limit in choices["limits"]["space_conditioning"]
    } == {limit["id"]: limit["default"] for limit in choices["limits"]["space_conditioning"]}, "honeybee-ph's defaults"
    entered = [key for key in choices["defaults"] if key not in FIELDS]
    assert all(choices["defaults"].pop(key) is None for key in entered), "no factor or limit is entered"
    assert stack.load("honeybee_ph.bldg_segment").BldgSegment().num_floor_levels == 1
    assert {field: FIELDS[field][1][value] for field, value in choices["defaults"].items()} == values(
        type("Segment", (), {"phius_certification": defaults})()
    ), "the defaults are honeybee-ph's own"


def test_each_segment_carries_its_values_and_the_site_the_site_section_set() -> None:
    value = document(annex=True)
    defaults = json.loads(CHOICES.read_text())["defaults"]
    value["sections"][CERTIFICATION_SECTION_ID] = {
        "version": 5,
        "records": [
            record("bsg_AAAAAAAAAAAA", "bseg_main_building", defaults),
            record(
                "bsg_BBBBBBBBBBBB",
                "bseg_annex",
                ANNEX,
                certified=False,
                energy_factors=factor_rows(2.9, entered=True),
                energy_factor_source="Synthetic letter",
                limits=limit_rows(21.5, entered=True),
            ),
        ],
    }

    result = run(value)

    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)
    found = segments(result)
    assert (found["Zone A"].is_certified, found["Zone B"].is_certified) == (True, False)
    assert values(found["Zone B"]) == {field: FIELDS[field][1][str(ANNEX[field])] for field in FIELDS}
    assert (found["Zone A"].num_floor_levels, found["Zone B"].num_floor_levels) == (1, 3)
    assert values(found["Zone A"])["category"] == "1-RESIDENTIAL BUILDING"
    first, second = (found["Zone A"].site, found["Zone B"].site)
    assert first.location.latitude == second.location.latitude == 40.0
    assert comparable(first.to_dict()) == comparable(second.to_dict()), "the Site is kept on both"
    assert (electricity(found["Zone A"]), electricity(found["Zone B"])) == ((1.832, 250.0), (2.9, 250.0))
    rows = result[CERTIFICATION_SECTION_ID]["building_segments"]
    assert [(row[FACTORS][0]["source_energy_entered"], row[FACTOR_NOTE]) for row in rows] == [
        (False, None),
        (True, "Synthetic letter"),
    ]
    assert [(row["name"], row[FLOORS], row["number_of_floors_entered"]) for row in rows] == [
        ("bseg_main_building", 1, False),
        ("bseg_annex", 3, True),
    ]
    certification = found["Zone B"].phius_certification
    assert (certification.localization_selection_type, certification.PHIUS2021_heating_demand) == (2, 21.5)
    assert [row[LIMITS][0]["entered"] for row in rows] == [False, True]


def test_the_ruby_extraction_reloads_with_both_segments_non_default_values() -> None:
    result = run(json.loads(EXTRACTION.read_text()))

    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)
    found = segments(result)
    assert values(found["Living"]) == {
        "category": "1-RESIDENTIAL BUILDING",
        "program": "6-PHIUS 2018 ZERO",
        "use": "6-OTHER",
        "status": "3-COMPLETE",
        "type": "3-MIXED",
    }
    assert values(found["Annex"]) == {
        "category": "2-NON-RESIDENTIAL BUILDING",
        "program": "8-PHIUS 2021 ZERO",
        "use": "5-SCHOOL",
        "status": "2-UNDER_CONSTRUCTION",
        "type": "2-RETROFIT",
    }
    assert (found["Living"].num_floor_levels, found["Annex"].num_floor_levels) == (4, 2)
    assert (electricity(found["Living"]), electricity(found["Annex"])) == ((2.8, 680.0), (1.9, 680.0))
    limits = {name: limits_of(found[name]) for name in ("Living", "Annex")}
    assert limits == {"Living": (1, 15.0, 15.0, 10.0, 10.0), "Annex": (2, 20.8, 12.3, 17.0, 9.1)}, (
        "House leaves them to METr, so honeybee-ph's defaults stay; the ADU's are its own"
    )


def test_a_record_for_no_exported_segment_or_with_an_unknown_value_withholds_the_model() -> None:
    for change in (
        {"export_identifier": "bseg_0000000000000000"},
        {CERTIFIED: "yes"},
        {CERTIFIED: None},
        {CERTIFIED: 1},
        {"use": "hotel"},
        {FLOORS: 0},
        {FLOORS: 2.5},
        {FACTORS: factor_rows()[:2]},
        {FACTORS: [{**factor_rows()[0], "fuel": "coal"}, *factor_rows()[1:]]},
        {FACTORS: [{**factor_rows()[0], "fuel": []}, *factor_rows()[1:]]},
        {FACTORS: [{**factor_rows()[0], "fuel": {}}, *factor_rows()[1:]]},
        {FACTORS: [{**factor_rows()[0], "source_energy": None}, *factor_rows()[1:]]},
        {FACTORS: [{**factor_rows()[0], "source_energy": 0}, *factor_rows()[1:]]},
        {FACTORS: [{**factor_rows()[0], "co2e_g_kwh": -1}, *factor_rows()[1:]]},
        {FACTOR_NOTE: 3},
        {LIMITS_FROM: "calculator"},
        {LIMITS_FROM: "climate_data"},
        {LIMITS_FROM: None},
        {LIMITS: limit_rows()[:4]},
        {LIMITS: [*limit_rows(), {**limit_rows()[4], "limit": "source_energy_per_floor_area"}]},
        {LIMITS: [{**limit_rows()[0], "value": None}, *limit_rows()[1:]]},
        {LIMITS: [{**limit_rows()[0], "value": -1}, *limit_rows()[1:]]},
        {LIMITS: [{**limit_rows()[0], "limit": "heating"}, *limit_rows()[1:]]},
        {LIMITS: [{**limit_rows()[0], "entered": "yes"}, *limit_rows()[1:]]},
        {LIMITS: [*limit_rows()[:4], {**limit_rows()[4], "entered": True}]},
    ):
        value = json.loads(EXTRACTION.read_text())
        value["sections"][CERTIFICATION_SECTION_ID]["records"][0].update(change)

        result = run(value)

        assert result["summary"]["publishable"] is False
        rows = [row for row in result["findings"] if row["section"] == CERTIFICATION_SECTION_ID]
        assert [row["blocks_export"] for row in rows] == [True], rows


def test_a_co2e_factor_of_zero_exports() -> None:
    value = json.loads(EXTRACTION.read_text())
    rows = [{**factor_rows()[0], "co2e_g_kwh": 0}, *factor_rows()[1:]]
    for record in value["sections"][CERTIFICATION_SECTION_ID]["records"]:
        record[FACTORS] = rows

    result = run(value)

    assert result["summary"]["publishable"] is True, result["findings"]
    assert {electricity(segment) for segment in segments(result).values()} == {(1.832, 0.0)}


@pytest.mark.parametrize("version", [3, 4])
def test_older_certification_versions_are_not_read(version: int) -> None:
    value = json.loads(EXTRACTION.read_text())
    value["sections"][CERTIFICATION_SECTION_ID]["version"] = version

    result = run(value)

    assert (result["state"], result["failure"]["code"]) == ("failed", "section.version_unsupported")


@pytest.mark.parametrize(
    ("change", "message"),
    [
        (
            lambda segment: segment.update(is_certified=False),
            "certified is False, not True",
        ),
        (
            lambda segment: segment["phius_certification"].update(building_type={"value": "1-NEW_CONSTRUCTION"}),
            "type is",
        ),
        (lambda segment: segment.update(num_floor_levels=1), "number_of_floors is 1"),
        (
            lambda segment: segment["source_energy_factors"]["factors"][0].update(value=1.8),
            "electricity source_energy is 1.8",
        ),
        (
            lambda segment: segment["phius_certification"].update(localization_selection_type=2),
            "localization_selection_type is 2, not 1",
        ),
        (
            lambda segment: segment["phius_certification"].update(PHIUS2021_cooling_load=10.0),
            "PHIUS2021_cooling_load is 10.0, not 9.1",
        ),
    ],
)
def test_conformance_refuses_a_segment_whose_value_changed_after_assembly(
    change: Callable[[dict[str, Any]], None], message: str
) -> None:
    result = run(json.loads(EXTRACTION.read_text()))
    hbjson = json.loads(result["canonical_model"]["hbjson"])
    for segment in hbjson["properties"]["ph"]["building_segments"]:
        change(segment)
    altered = {**result["canonical_model"], "hbjson": json.dumps(hbjson)}

    with pytest.raises(ValueError, match=message):
        check(altered, result, SECTIONS)
