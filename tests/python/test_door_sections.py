"""A Window Type's opaque elements: each is an opaque honeybee Door in its host Face with its own U-value and
exterior door flag, and its installation psi-values are thermal bridges on the Zone's Room. The fixture is a 10 m by
8 m by 3 m Zone with a door on the floor line beside a window, two equal sleeves, a roof panel and one Parapet run."""

from __future__ import annotations

import copy
import json
from collections.abc import Callable
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation import stack
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.contract import RecordError
from ph_composer_translation.contract.door_records import DoorRecord, OpaqueInstallRecord
from ph_composer_translation.coordinator import translate
from ph_composer_translation.door_sections import DOOR_SECTION_ID, OPAQUE_INSTALL_SECTION_ID
from ph_composer_translation.entry import export_json
from ph_composer_translation.thermal_bridge_sections import THERMAL_BRIDGE_SECTION_ID
from ph_composer_translation.window_sections import APERTURE_SECTION_ID
from test_thermal_bridge_sections import document as thermal_bridge_document

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures" / "windows" / "opaque_elements_extraction.json"
DOOR, SLEEVES, PANEL = "wdr_Door00000001", ("wdr_Sleeve000001", "wdr_Sleeve000002"), "wdr_Panel0000001"
WINDOW = "wap_Window000001"
SOUTH = "fac_South0000001"
#: The result fields the Ruby contributors declare, written by tests/ruby/window_export_test.rb.
RESULT_FIELDS = FIXTURE.with_name("opaque_result_fields.json")


def document(fixture: Path = FIXTURE) -> dict[str, Any]:
    value: dict[str, Any] = json.loads(fixture.read_text())
    for section in SECTIONS:
        value["sections"].setdefault(section.id, {"version": max(section.versions), "records": []})
    return value


def records(value: dict[str, Any], section: str = DOOR_SECTION_ID) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = value["sections"][section]["records"]
    return rows


def run(value: dict[str, Any]) -> dict[str, Any]:
    """The packaged entry point, which reloads the exact bytes and runs every section's conformance."""
    result: dict[str, Any] = json.loads(export_json(json.dumps(value)))
    return result


def model(result: dict[str, Any]) -> Any:
    return stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))


def doors(result: dict[str, Any]) -> dict[str, Any]:
    return {door.identifier: door for face in model(result).rooms[0].faces for door in face.doors}


def refusals(result: dict[str, Any]) -> list[str]:
    """The records that block the export, none of which a diagnostic canonical model holds."""
    assert result["summary"]["publishable"] is False
    refused = [row["object_id"] for row in result["findings"] if row["blocks_export"]]
    assert "canonical_model" not in result or not set(refused) & (set(doors(result)) | set(bridges(result)))
    return refused


def test_each_element_is_an_opaque_door_in_its_host_face() -> None:
    result = run(document())

    assert result["summary"]["publishable"] is True, result["findings"]
    hosts = {face.identifier: sorted(door.identifier for door in face.doors) for face in model(result).rooms[0].faces}
    assert {face: held for face, held in hosts.items() if held} == {
        SOUTH: [DOOR],
        "fac_East00000001": list(SLEEVES),
        "fac_Roof00000001": [PANEL],
    }
    found = doors(result)
    assert not any(door.is_glass for door in found.values())
    assert {identifier: door.properties.ph.is_exterior_door for identifier, door in found.items()} == {
        DOOR: True,
        PANEL: False,
        **dict.fromkeys(SLEEVES, False),
    }
    assert found[DOOR].display_name == "Front door"
    assert found[DOOR].user_data == {"firm": {"tag": "north"}} and found[PANEL].user_data is None


def test_the_material_holds_the_u_value_less_the_host_faces_films() -> None:
    found = doors(run(document()))
    layers = {identifier: door.properties.energy.construction.materials for identifier, door in found.items()}

    assert all(len(materials) == 1 for materials in layers.values())
    assert layers[DOOR][0].r_value == pytest.approx(1 / 1.2 - 0.17)
    assert layers[PANEL][0].r_value == pytest.approx(1 / 1.2 - 0.14), "a RoofCeiling loses less to its films"
    assert layers[SLEEVES[0]][0].r_value == pytest.approx(1 / 2.839 - 0.17)
    assert {materials[0].solar_absorptance for materials in layers.values()} == {0.4}


def test_equal_elements_share_one_construction_and_a_host_type_does_not() -> None:
    result = run(document())
    used = {identifier: door.properties.energy.construction.identifier for identifier, door in doors(result).items()}

    assert used[SLEEVES[0]] == used[SLEEVES[1]]
    assert len({used[DOOR], used[PANEL], used[SLEEVES[0]]}) == 3, "the door and the roof panel are both U 1.2"
    energy = json.loads(result["canonical_model"]["hbjson"])["properties"]["energy"]
    written = [row["identifier"] for row in energy["constructions"] if row["identifier"].startswith("dcon_")]
    assert sorted(written) == sorted(set(used.values()))


def test_a_door_on_the_floor_line_is_drawn_in_as_a_window_is() -> None:
    geometry = doors(run(document()))[DOOR].geometry

    assert geometry.min.z == pytest.approx(1.01e-6, abs=1e-9), "clearly inside its Wall, which starts at 0"
    assert geometry.area == pytest.approx(2.0, abs=1e-5)


def test_the_result_lists_each_element_and_the_wall_area_leaves_it_out() -> None:
    result = run(document())

    rows = {row["identifier"]: row for row in result[DOOR_SECTION_ID]["opaque_elements"]}
    assert list(rows) == sorted([DOOR, PANEL, *SLEEVES])
    assert rows[SLEEVES[0]] == {
        "identifier": SLEEVES[0],
        "unit_id": "wun_Sleeve000001",
        "type_id": "wty_Sleeve000001",
        "type_name": "Packaged unit",
        "zone_id": "zon_Opaque000001",
        "face_id": "fac_East00000001",
        "is_exterior_door": False,
        "u_w_m2k": 2.839,
        "area_m2": 0.5,
    }
    [face] = result[APERTURE_SECTION_ID]["window_face_areas"]
    assert (face["face_id"], face["gross_area_m2"], face["glazed_area_m2"]) == (SOUTH, 30, 1)
    assert face["net_area_m2"] == pytest.approx(27, abs=1e-5), "30 less the window's 1 and the door's 2"
    # The Faces that hold a Door, those with no window included.
    faces = {row["face_id"]: row for row in result[DOOR_SECTION_ID]["opaque_face_areas"]}
    assert list(faces) == ["fac_East00000001", "fac_Roof00000001", SOUTH]
    assert faces[SOUTH]["net_area_m2"] == face["net_area_m2"]
    assert faces["fac_East00000001"] == {
        "face_id": "fac_East00000001",
        "zone_id": "zon_Opaque000001",
        "gross_area_m2": 24,
        "glazed_area_m2": 0,
        "opaque_element_area_m2": 1,
        "net_area_m2": 23,
    }


def test_the_results_rows_are_the_fields_the_contributors_declare() -> None:
    """The privacy check refuses an export with any other field."""
    result = run(document())
    for section, declared in json.loads(RESULT_FIELDS.read_text()).items():
        assert set(result[section]) == set(declared)
        for name, columns in declared.items():
            assert result[section][name] and all(sorted(row) == columns for row in result[section][name])


def move_onto_the_window(rows: list[dict[str, Any]]) -> None:
    rows[0]["polygon_m"] = [[4.5, 0, 0], [5.5, 0, 0], [5.5, 0, 2], [4.5, 0, 2]]


def hang_over_the_edge(rows: list[dict[str, Any]]) -> None:
    rows[0]["polygon_m"] = [[-0.5, 0, 0], [0.5, 0, 0], [0.5, 0, 2], [-0.5, 0, 2]]


def leave_the_plane(rows: list[dict[str, Any]]) -> None:
    for point in rows[0]["polygon_m"]:
        point[1] = 0.1


@pytest.mark.parametrize("change", [move_onto_the_window, hang_over_the_edge, leave_the_plane])
def test_a_door_its_face_cannot_take_costs_that_faces_doors_and_no_window(
    change: Callable[[list[dict[str, Any]]], None],
) -> None:
    value = document()
    change(records(value))

    result = run(value)

    assert refusals(result) == [DOOR]
    [usage] = result[APERTURE_SECTION_ID]["window_usage"]
    assert usage["aperture_count"] == 1
    # A Face still reports the Window's area only while the Window belongs to it.
    [face] = result[APERTURE_SECTION_ID]["window_face_areas"]
    assert (face["glazed_area_m2"], face["net_area_m2"]) == (1, 29)
    assert DOOR not in {row["identifier"] for row in result[DOOR_SECTION_ID]["opaque_elements"]}


def test_two_doors_that_overlap_are_both_refused() -> None:
    value = document()
    east = [row for row in records(value) if row["id"] in SLEEVES]
    east[1]["polygon_m"] = [[10, 1.5, 0.5], [10, 2.5, 0.5], [10, 2.5, 1], [10, 1.5, 1]]

    assert refusals(run(value)) == list(SLEEVES)


@pytest.mark.parametrize("door_z, window_z", [((0, 2), (1, 2)), ((0.1, 2.1), (2, 3))], ids=["door", "window"])
def test_an_overlap_that_drawing_either_opening_in_would_hide_is_refused(
    door_z: tuple[float, float], window_z: tuple[float, float]
) -> None:
    """The window is drawn 1.5e-6 m into the door, past the tolerance. The one on its Wall's bottom or top edge moves
    1.01e-6 m away."""
    value = document()
    [window] = records(value, APERTURE_SECTION_ID)
    for row, (left, right), (low, high) in (
        (records(value)[0], (1, 2), door_z),
        (window, (2 - 1.5e-6, 3), window_z),
    ):
        row["polygon_m"] = [[left, 0, low], [right, 0, low], [right, 0, high], [left, 0, high]]

    assert refusals(run(value)) == [DOOR]


@pytest.mark.parametrize("boundary", ["Ground", "Adiabatic"])
def test_a_door_needs_an_outdoors_host(boundary: str) -> None:
    value = document()
    host = next(row for row in records(value, "ph_composer.zones.faces.export.faces") if "East" in row["id"])
    host["boundary_condition"] = boundary

    result = run(value)

    assert set(refusals(result)) >= set(SLEEVES)
    assert any("must be an emitted Outdoors Wall or RoofCeiling" in row["message"] for row in result["findings"])


@pytest.mark.parametrize("u_w_m2k", [None, 0, -1, 5.51, True, "1.2", float("inf")])
def test_a_u_value_with_no_construction_is_refused_not_clamped(u_w_m2k: object) -> None:
    with pytest.raises(RecordError, match="u_w_m2k"):
        DoorRecord.read({**records(document())[0], "u_w_m2k": u_w_m2k})


def test_the_highest_u_value_still_leaves_a_material_and_one_above_blocks_the_export() -> None:
    value = document()
    records(value)[0]["u_w_m2k"] = 5.5
    result = run(value)
    [layer] = doors(result)[DOOR].properties.energy.construction.materials
    assert layer.r_value == pytest.approx(1 / 5.5 - 0.17) and layer.r_value > 0

    for impossible in (5.88, 1e-310):
        records(value)[0]["u_w_m2k"] = impossible
        assert refusals(run(value)) == [DOOR]


def test_the_exterior_door_flag_is_never_assumed() -> None:
    row = records(document())[1]
    del row["is_exterior_door"]
    with pytest.raises(RecordError, match="is_exterior_door"):
        DoorRecord.read(row)


def test_a_user_key_named_like_ph_composer_costs_the_door() -> None:
    value = document()
    records(value)[0]["user_data"] = {"ph_composer": {"x": 1}}
    assert refusals(run(value)) == [DOOR]


@pytest.mark.parametrize(
    "tamper, message",
    [
        (lambda row: row.update(is_exterior_door=False), "exterior door flag"),
        (lambda row: row.update(u_w_m2k=1.3), "U-value"),
        (lambda row: row.update(area_m2=1.0), "the run reported"),
        (lambda row: row.update(face_id="fac_East00000001"), "is in Face"),
        (lambda row: row.update(identifier="wdr_Missing00001"), "holds 0 Doors"),
    ],
)
def test_conformance_refuses_a_model_that_is_not_what_the_run_reported(
    tamper: Callable[[dict[str, Any]], None], message: str
) -> None:
    result = run(document())
    changed = copy.deepcopy(result)
    tamper(changed[DOOR_SECTION_ID]["opaque_elements"][0])

    check(result["canonical_model"], result, SECTIONS)
    with pytest.raises(ValueError, match=message):
        check(result["canonical_model"], changed, SECTIONS)


def bridges(result: dict[str, Any]) -> dict[str, Any]:
    return {item.identifier: item for item in model(result).rooms[0].properties.ph.thermal_bridges.values()}


def test_equal_sides_are_one_thermal_bridge_beside_the_thermal_bridges_sections() -> None:
    result = run(document())
    held = bridges(result)

    assert {name: (b.length, b.psi_value, b.quantity, b.group_type.value.upper()) for name, b in held.items()} == {
        "tb_0000000000000001": (10, 0.05, 1, "15-AMBIENT"),
        "wit_Door00000001": (1, 0.04, 2, "15-AMBIENT"),
        "wit_Door00000002": (2, 0.04, 2, "15-AMBIENT"),
        "wit_Sleeve000001": (1, 0.04, 4, "15-AMBIENT"),
        "wit_Sleeve000002": (0.5, 0.04, 4, "15-AMBIENT"),
    }
    door = held["wit_Door00000001"]
    assert type(door.geometry).__name__ == "LineSegment3D"
    assert door.user_data == {"ph_composer": {"psi_install_type_id": "psi_Standard0001"}}
    assert [row["identifier"] for row in result[THERMAL_BRIDGE_SECTION_ID]["thermal_bridge_runs"]] == [
        "tb_0000000000000001"
    ]
    runs = result[OPAQUE_INSTALL_SECTION_ID]["opaque_install_runs"]
    assert [row["identifier"] for row in runs] == sorted(set(held) - {"tb_0000000000000001"})
    assert sum(row["heat_loss_w_k"] for row in runs) == pytest.approx(0.04 * (2 * 1 + 2 * 2 + 4 * 1 + 4 * 0.5))


@pytest.mark.parametrize(
    "section, rows",
    [(OPAQUE_INSTALL_SECTION_ID, "opaque_install_runs"), (THERMAL_BRIDGE_SECTION_ID, "thermal_bridge_runs")],
)
def test_each_bridge_section_answers_for_its_own_bridges(section: str, rows: str) -> None:
    result = run(document())
    dropped = result[section][rows].pop()

    with pytest.raises(ValueError, match=f"did not report: {dropped['identifier']} on"):
        check(result["canonical_model"], result, SECTIONS)


def test_an_install_whose_identifier_a_run_holds_is_refused_and_withholds_the_model() -> None:
    """Installation losses are required: an export without one would understate the building's heat loss."""
    value = document()
    records(value, OPAQUE_INSTALL_SECTION_ID)[0]["id"] = "tb_0000000000000001"

    installs = records(value, OPAQUE_INSTALL_SECTION_ID)
    result = run(value)
    assert refusals(result) == sorted(row["id"] for row in installs)
    assert result[OPAQUE_INSTALL_SECTION_ID]["opaque_install_runs"] == [], "no loss is reported that the model lacks"


def two_zone_installs() -> dict[str, Any]:
    """The two-Zone thermal bridge fixture with one install in each Zone."""
    value = thermal_bridge_document()
    install = records(document(), OPAQUE_INSTALL_SECTION_ID)[0]
    records(value, OPAQUE_INSTALL_SECTION_ID).extend(
        {**install, "id": f"wit_{zone}", "zone_id": f"zon_{zone}"} for zone in ("AAAAAAAAAAAA", "BBBBBBBBBBBB")
    )
    return value


def install_findings(result: dict[str, Any]) -> list[tuple[str, str, bool]]:
    rows = [row for row in result["findings"] if row["section"] == OPAQUE_INSTALL_SECTION_ID]
    return [(row["code"], row["object_id"], row["blocks_export"]) for row in rows]


def test_an_install_of_a_zone_that_did_not_translate_costs_that_install_and_blocks_the_export() -> None:
    value = two_zone_installs()
    records(value, OPAQUE_INSTALL_SECTION_ID)[1]["zone_id"] = "zon_Missing00001"

    result = run(value)

    assert result["summary"]["publishable"] is False
    assert install_findings(result) == [("dependency.unavailable", "wit_BBBBBBBBBBBB", True)]
    runs = result[OPAQUE_INSTALL_SECTION_ID]["opaque_install_runs"]
    assert [row["identifier"] for row in runs] == ["wit_AAAAAAAAAAAA"]
    held = {item.identifier for room in model(result).rooms for item in room.properties.ph.thermal_bridges.values()}
    assert "wit_AAAAAAAAAAAA" in held and "wit_BBBBBBBBBBBB" not in held, "the diagnostic model"


def test_installs_of_a_zone_whose_room_was_refused_are_all_refused_and_no_model_is_written() -> None:
    value = two_zone_installs()
    # One Building Segment under two export identifiers: both Zones translate, and the Model refuses their Rooms.
    records(value, "ph_composer.zones.export.zones")[1]["building_segment_export_identifier"] = "bseg_Another000001"

    result = run(value)

    assert result["summary"]["publishable"] is False and "canonical_model" not in result
    assert install_findings(result) == [
        ("object.unavailable", "wit_AAAAAAAAAAAA", True),
        ("object.unavailable", "wit_BBBBBBBBBBBB", True),
    ]
    assert any("has no emitted Room" in row["message"] for row in result["findings"])
    assert result[OPAQUE_INSTALL_SECTION_ID]["opaque_install_runs"] == []


@pytest.mark.parametrize("change", [{}, {"psi_w_mk": 0.1}], ids=["equal", "different"])
def test_two_installs_whose_identifiers_read_the_same_are_refused_not_merged(change: dict[str, Any]) -> None:
    value = document()
    installs = records(value, OPAQUE_INSTALL_SECTION_ID)
    installs.append({**installs[0], "id": installs[0]["id"] + " ", **change})

    assert set(refusals(run(value))) == {row["id"] for row in installs}


@pytest.mark.parametrize("marks", [{}, {"ph_composer": {"psi_install_type_id": "psi_Another00001"}}])
def test_conformance_refuses_a_bridge_without_its_reported_psi_install_type(marks: dict[str, Any]) -> None:
    result = run(document())
    hbjson = json.loads(result["canonical_model"]["hbjson"])
    [bridge] = [row for row in hbjson["properties"]["ph"]["thermal_bridges"] if row["identifier"] == "wit_Door00000001"]
    assert bridge["user_data"] == {"ph_composer": {"psi_install_type_id": "psi_Standard0001"}}
    bridge["user_data"] = marks

    with pytest.raises(ValueError, match="psi_install_type_id"):
        check({**result["canonical_model"], "hbjson": json.dumps(hbjson)}, result, SECTIONS)


def test_an_install_whose_identifier_another_rooms_run_holds_is_refused() -> None:
    value = thermal_bridge_document()
    run_on_b = next(row for row in records(value, THERMAL_BRIDGE_SECTION_ID) if row["zone_id"] == "zon_BBBBBBBBBBBB")
    install = records(document(), OPAQUE_INSTALL_SECTION_ID)[0]
    records(value, OPAQUE_INSTALL_SECTION_ID).append({**install, "id": run_on_b["id"], "zone_id": "zon_AAAAAAAAAAAA"})

    result = run(value)

    assert refusals(result) == [run_on_b["id"]] and "canonical_model" not in result


def test_equal_installs_of_two_rooms_under_one_identifier_are_refused_not_shared() -> None:
    """honeybee-ph would write the one bridge for both Rooms, and PHX would count it once."""
    value = thermal_bridge_document()
    install = records(document(), OPAQUE_INSTALL_SECTION_ID)[0]
    zones = ("zon_AAAAAAAAAAAA", "zon_BBBBBBBBBBBB")
    installs = [{**install, "id": install["id"] + " " * place, "zone_id": zone} for place, zone in enumerate(zones)]
    records(value, OPAQUE_INSTALL_SECTION_ID).extend(installs)

    assert set(refusals(run(value))) == {row["id"] for row in installs}

    installs[1]["id"] = "wit_Another000001"
    assert run(value)["summary"]["publishable"] is True


@pytest.mark.parametrize(
    "change",
    [
        {"points_m": [[0, 0, 0]]},
        {"points_m": [[1, 0, 0], [1, 0, 0]]},
        {"points_m": [[1, 0, 0], [2, 0, 0], [3, 0, 0]]},
        {"quantity": 0},
        {"quantity": 0.5},
        {"psi_w_mk": None},
        {"install_id": ""},
    ],
)
def test_an_install_that_cannot_be_read_is_refused(change: dict[str, Any]) -> None:
    row = {**records(document(), OPAQUE_INSTALL_SECTION_ID)[0], **change}
    with pytest.raises(RecordError):
        OpaqueInstallRecord.read(row)


def test_a_negative_psi_is_kept_as_on_a_window() -> None:
    value = document()
    records(value, OPAQUE_INSTALL_SECTION_ID)[0]["psi_w_mk"] = -0.02
    assert bridges(run(value))["wit_Door00000001"].psi_value == -0.02


def test_with_no_rows_the_model_is_the_one_without_the_sections() -> None:
    empty = document()
    for section in (DOOR_SECTION_ID, OPAQUE_INSTALL_SECTION_ID):
        empty["sections"][section]["records"] = []
    without = copy.deepcopy(empty)
    for section in (DOOR_SECTION_ID, OPAQUE_INSTALL_SECTION_ID):
        del without["sections"][section]
    before = tuple(item for item in SECTIONS if item.id not in (DOOR_SECTION_ID, OPAQUE_INSTALL_SECTION_ID))

    with_sections = run(empty)
    assert with_sections["canonical_model"] == translate(without, before).to_document()["canonical_model"]
    assert with_sections[DOOR_SECTION_ID] == {"opaque_elements": [], "opaque_face_areas": []}
    assert with_sections[OPAQUE_INSTALL_SECTION_ID] == {"opaque_install_runs": []}
