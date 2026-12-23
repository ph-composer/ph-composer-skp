"""The PHX round trip of the piping section (context/CONTRACTS.md, "Translation sections and artifacts"): the
canonical HBJSON of the reference model tests/ruby/piping_export_test.rb writes, Zones A and B in one Building Segment,
each with its Space and both served by HWS-1 carrying the hot water piping case, converted by the pinned PHX of the
optional `phx` group. PHX reads a Room's piping, keys trunks and recirculation elements by identifier, and
takes the recirculation temperature and hours from the Rooms' values, so the two Rooms' one System gives its trunk,
each branch and twig, and each recirculation element once, with the multiplier, demand recirculation and the Ruby
recirculation values. The pinned PHX reads the piping of a Room with no Spaces too. Skipped without the group:
`uv run --group phx pytest tests/python/test_piping_phx_round_trip.py`."""

from __future__ import annotations

import copy
from typing import Any
from xml.etree import ElementTree

import pytest

from test_piping_sections import ZONE_B, document, records, reloaded, run
from test_site_phx_round_trip import metr_builder, xml_builder

create_project = pytest.importorskip("PHX.from_HBJSON.create_project")

SPACES = "ph_composer.spaces.export.spaces"
#: WUFI XML's two boolean texts. A missing or empty element is neither, so reading one fails.
WUFI_BOOLEANS: dict[str | None, bool] = {"true": True, "false": False}


def converted(value: dict[str, Any]) -> Any:
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    return create_project.convert_hb_model_to_PhxProject(reloaded(result))


def without_spaces(value: dict[str, Any], zones: set[str]) -> dict[str, Any]:
    section = value["sections"][SPACES]
    section["records"] = [row for row in section["records"] if row["zone_id"] not in zones]
    return value


def collection(project: Any) -> Any:
    [variant] = project.variants
    return variant.default_mech_collection


def test_two_rooms_one_system_give_the_tree_and_the_recirculation_once_with_ruby_values() -> None:
    value = document()
    [record] = records(value)
    mechanical = collection(converted(value))

    [trunk] = mechanical.dhw_distribution_trunks
    assert (trunk.identifier, trunk.multiplier, trunk.demand_recirculation) == (
        record["trunks"][0]["identifier"],
        12,
        False,
    )
    assert round(trunk.pipe_element.length_m, 3) == 9.0
    assert sorted(round(branch.pipe_element.length_m, 3) for branch in trunk.branches) == [3.0, 4.0, 4.0]
    assert [len(branch.fixtures) for branch in trunk.branches] == [2, 2, 2]
    twigs = [fixture.identifier for branch in trunk.branches for fixture in branch.fixtures]
    assert len(twigs) == len(set(twigs)) == 6, "each twig once"
    segment = trunk.pipe_element.segments[0]
    assert (segment.pipe_material.value, segment.diameter_m, segment.insulation_thickness_m) == (6, 0.01905, 0.0127)

    recirculation = mechanical.dhw_recirc_piping
    assert sorted(element.identifier for element in recirculation) == sorted(
        element["identifier"] for element in record["recirculation"]
    )
    params = mechanical._distribution_hw_recirculation_params
    assert (params.water_temp, params.daily_recirc_hours) == (
        record["recirculation_temperature_c"],
        record["recirculation_hours"],
    )
    assert mechanical._distribution_num_hw_tap_points == 8

    xml = xml_builder.generate_WUFI_XML_from_object(converted(document()))
    assert xml.count("<Name>PG-1 Trunk 1</Name>") == 1


def test_each_runs_name_reaches_metr_and_wufi_whole() -> None:
    """A run's name starts with a user's Group name, so it may hold markup or run long; neither writer cuts it."""
    group = "Unit A & <B> \u00bd " + "long " * 60 + "end"
    value = document()
    [record] = records(value)
    [trunk] = record["trunks"]
    branch = trunk["branches"][0]
    trunk["display_name"] = f"{group} Trunk 1"
    branch["display_name"] = f"{group} Branch 1"
    branch["twigs"][0]["display_name"] = f"{group} Twig 1"
    names = {f"{group} {run}" for run in ("Trunk 1", "Branch 1", "Twig 1")}

    project = converted(value)
    [system] = metr_builder.generate_metr_json_dict(project)["lVariant"][0]["HVAC"]["lSystem"]
    [metr] = system["distrib"]["lTruncW"]
    twigs = [twig["n"] for part in metr["lBranchW"] for twig in part["lTwigW"]]
    assert names <= {metr["n"], *(part["n"] for part in metr["lBranchW"]), *twigs}
    root = ElementTree.fromstring(xml_builder.generate_WUFI_XML_from_object(project))
    assert names <= {node.text for node in root.iter("Name")}


def test_tap_named_twig_and_sole_twig_branch_reach_phx_metr_and_wufi() -> None:
    value = document()
    [record] = records(value)
    [trunk] = record["trunks"]
    branch = trunk["branches"][0]
    branch["display_name"] = "PG-1 Kitchen sink"
    branch["twigs"][0]["display_name"] = "PG-1 Kitchen sink T"

    project = converted(value)
    [metr] = metr_builder.generate_metr_json_dict(project)["lVariant"][0]["HVAC"]["lSystem"][0]["distrib"]["lTruncW"]
    assert "PG-1 Kitchen sink" in {part["n"] for part in metr["lBranchW"]}
    assert "PG-1 Kitchen sink T" in {twig["n"] for part in metr["lBranchW"] for twig in part["lTwigW"]}
    root = ElementTree.fromstring(xml_builder.generate_WUFI_XML_from_object(project))
    assert {"PG-1 Kitchen sink", "PG-1 Kitchen sink T"} <= {node.text for node in root.iter("Name")}


def test_a_room_with_no_spaces_still_contributes_its_piping() -> None:
    [record] = records(document())
    for zones in ({ZONE_B}, {"zon_AAAAAAAAAAAA", ZONE_B}):
        mechanical = collection(converted(without_spaces(document(), zones)))
        assert len(mechanical.dhw_distribution_trunks) == 1
        assert len(mechanical.dhw_recirc_piping) == len(record["recirculation"])


def demand_recirculation(value: dict[str, Any]) -> dict[str, tuple[bool, list[bool]]]:
    """Each file's demand recirculation: the distribution's own value, then each trunk's."""
    project = converted(value)
    [system] = metr_builder.generate_metr_json_dict(project)["lVariant"][0]["HVAC"]["lSystem"]
    distribution = system["distrib"]
    [dhw] = ElementTree.fromstring(xml_builder.generate_WUFI_XML_from_object(project)).iter("DistributionDHW")
    return {
        "metr": (distribution["drecW"], [trunk["drecW"] for trunk in distribution["lTruncW"]]),
        "wufi": (
            WUFI_BOOLEANS[dhw.findtext("DemandRecirculation")],
            [WUFI_BOOLEANS[trunk.findtext("DemandRecirculation")] for trunk in dhw.iter("Trunc")],
        ),
    }


@pytest.mark.parametrize("trunks", [[], [False], [True], [False, True]])
def test_the_distribution_has_demand_recirculation_when_any_trunk_does(trunks: list[bool]) -> None:
    value = document()
    [record] = records(value)
    [first] = record["trunks"]
    record["trunks"] = []
    for index, on in enumerate(trunks):
        trunk = copy.deepcopy(first)
        trunk.update(identifier=f"pipe_{index}", branches=[], demand_recirculation=on)
        for segment in trunk["segments"]:
            segment["identifier"] += f"-{index}"
        record["trunks"].append(trunk)

    expected = (any(trunks), trunks)
    assert demand_recirculation(value) == {"metr": expected, "wufi": expected}
