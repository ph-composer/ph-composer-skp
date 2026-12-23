"""The foundation interface section (context/CONTRACTS.md, "Foundation interfaces"): each complete interface reaches
the one Room Ruby names as its honeybee-ph type with every value set, a slab on grade's perimeter insulation is
undefined with zeros, the model reloads and conforms, and a record Ruby would never write withholds the model."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any, cast

import pytest

from ph_composer_translation import stack
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.contract.foundation_records import TYPES as RECORD_TYPES
from ph_composer_translation.coordinator import translate
from ph_composer_translation.foundation_sections import FOUNDATION_SECTION_ID, TYPES

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures" / "segments"
#: Ruby's types and values, written by tests/ruby/segment_foundation_interface_test.rb.
CHOICES = FIXTURES / "foundation_choices.json"
#: Two Segments: House with a heated basement and a suspended floor, ADU with a slab on grade.
EXTRACTION = FIXTURES / "foundation_extraction.json"


def run(value: dict[str, Any]) -> dict[str, Any]:
    return cast(dict[str, Any], translate(value, SECTIONS).to_document())


def rooms(result: dict[str, Any]) -> dict[str, Any]:
    model = stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))
    return {room.display_name: room for room in model.rooms}


def test_every_type_and_value_ruby_offers_maps_to_a_honeybee_ph_attribute() -> None:
    choices = json.loads(CHOICES.read_text())
    foundations = stack.load("honeybee_ph.foundations")
    assert {kind: tuple(row["keys"]) for kind, row in choices["types"].items()} == RECORD_TYPES
    for kind, (class_name, attributes) in TYPES.items():
        assert tuple(attributes) == RECORD_TYPES[kind], kind
        instance = getattr(foundations, class_name)()
        assert all(hasattr(instance, attribute) for attribute in attributes.values()), kind


def test_each_interface_reaches_its_room_once_with_its_values() -> None:
    result = run(json.loads(EXTRACTION.read_text()))

    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)
    found = {name: room.properties.ph.ph_foundations for name, room in rooms(result).items()}
    assert {name: [type(item).__name__ for item in items] for name, items in found.items()} == {
        "Living": [],
        "Kitchen": ["PhHeatedBasement", "PhVentedCrawlspace"],
        "Annex": ["PhSlabOnGrade"],
    }
    basement, crawlspace = found["Kitchen"]
    assert (basement.display_name, basement.floor_slab_area_m2, basement.slab_depth_below_grade_m) == (
        "Heated basement",
        69.56,
        2.4,
    )
    assert (crawlspace.crawlspace_floor_u_value, crawlspace.crawlspace_vent_opening_are_m2) == (5.678, 0.0)
    slab = found["Annex"][0]
    assert slab.perim_insulation_position.value == "1-UNDEFINED"
    assert (slab.perim_insulation_width_or_depth_m, slab.perim_insulation_thickness_m) == (0.0, 0.0)
    assert slab.perim_insulation_conductivity == 0.0
    rows = result[FOUNDATION_SECTION_ID]["foundation_interfaces"]
    assert [(row["building_segment"], row["name"], row["sources"].get("vent_opening_m2")) for row in rows] == [
        ("House", "Heated basement", None),
        ("House", "Suspended floor", "default"),
        ("ADU", "Slab on grade", None),
    ]
    assert set(rows[2]["sources"].values()) == {"model"}


def test_each_result_row_has_exactly_the_fields_the_ruby_contributor_declares() -> None:
    """The export's privacy check refuses a result field the Ruby contributor does not declare."""
    (declared,) = json.loads(CHOICES.read_text())["result_fields"]["foundation_interfaces"]
    rows = run(json.loads(EXTRACTION.read_text()))[FOUNDATION_SECTION_ID]["foundation_interfaces"]
    assert rows and all(sorted(row) == sorted(declared) for row in rows)
    for row in rows:
        assert set(row["values"]) == set(row["sources"]) <= set(declared["values"]) == set(declared["sources"])


@pytest.mark.parametrize(
    "change",
    [
        {"type": "unheated_basement"},
        {"zone_id": "zon_ZZZZZZZZZZZZ"},
        {"note": "x"},
        {"values": {"floor_area_m2": 16.0, "floor_u_w_m2k": 0.25}},
        {"values": {"floor_area_m2": 0, "floor_u_w_m2k": 0.25, "exposed_perimeter_m": 16.0}},
        {"values": {"floor_area_m2": 16.0, "floor_u_w_m2k": None, "exposed_perimeter_m": 16.0}},
        {"sources": {"floor_area_m2": "guessed", "floor_u_w_m2k": "entered", "exposed_perimeter_m": "entered"}},
        {"sources": {"floor_area_m2": [], "floor_u_w_m2k": "entered", "exposed_perimeter_m": "entered"}},
        {"sources": {"floor_area_m2": {}, "floor_u_w_m2k": "entered", "exposed_perimeter_m": "entered"}},
    ],
)
def test_a_record_ruby_would_never_write_withholds_the_model(change: dict[str, Any]) -> None:
    value = json.loads(EXTRACTION.read_text())
    records = value["sections"][FOUNDATION_SECTION_ID]["records"]
    next(row for row in records if row["type"] == "slab_on_grade").update(change)

    result = run(value)

    assert result["summary"]["publishable"] is False
    rows = [row for row in result["findings"] if row["section"] == FOUNDATION_SECTION_ID]
    assert [row["blocks_export"] for row in rows] == [True], rows


def test_conformance_refuses_an_interface_whose_value_changed_after_assembly() -> None:
    result = run(json.loads(EXTRACTION.read_text()))
    hbjson = json.loads(result["canonical_model"]["hbjson"])
    room = next(row for row in hbjson["rooms"] if row["display_name"] == "Annex")
    [identifier] = room["properties"]["ph"]["ph_foundation_ids"]
    foundation = next(row for row in hbjson["properties"]["ph"]["foundations"] if row["identifier"] == identifier)
    foundation["floor_slab_area_m2"] = 1.0
    altered = {**result["canonical_model"], "hbjson": json.dumps(hbjson)}

    with pytest.raises(ValueError, match=r"floor_area_m2 is 1\.0, not 16\.0"):
        check(altered, result, SECTIONS)
