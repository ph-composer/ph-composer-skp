"""The PHX round trip of the hot water section (context/CONTRACTS.md, "Mechanical equipment"): the canonical HBJSON
of the reference model tests/ruby/mechanical_hot_water_export_test.rb writes, Zones A and B in one Building Segment,
each with its detailed Space and both served by HWS-1, converted by the pinned PHX of the optional `phx` group. PHX
merges the Segment's Rooms into one Variant and keys tanks and heaters by identifier, so the two Rooms' one System gives
its three tanks and its heaters once, with its 8 tap points and honeybee-ph's recirculation defaults. A monthly and an
inside heat pump added to the System show which values PHX reads for each kind, and each piping calculation method
reaches WUFI-Passive and METr. Skipped without the group:
`uv run --group phx pytest tests/python/test_hot_water_phx_round_trip.py`."""

from __future__ import annotations

import re
from typing import Any

import pytest

from test_hot_water_sections import document, records, reloaded, run
from test_site_phx_round_trip import metr_builder, xml_builder

create_project = pytest.importorskip("PHX.from_HBJSON.create_project")

MONTHLY = {
    "identifier": "hwh_FIXED0000098",
    "display_name": "H-M",
    "variant": "heat_pump_monthly",
    "percent_coverage": 0.2,
    "in_conditioned_space": False,
    "cop_1": 2.1,
    "ambient_temp_1_c": -8.333,
    "cop_2": 3.4,
    "ambient_temp_2_c": 8.333,
}
INSIDE = {
    "identifier": "hwh_FIXED0000099",
    "display_name": "H-IN",
    "variant": "heat_pump_inside",
    "percent_coverage": 0.1,
    "in_conditioned_space": True,
    "annual_energy_factor": 3.3,
}


def converted(value: dict[str, Any]) -> Any:
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    return create_project.convert_hb_model_to_PhxProject(reloaded(result))


def devices(variant: Any, *kinds: str) -> dict[str, Any]:
    found = [device for collection in variant.mech_collections for device in collection.devices]
    named = [device for device in found if type(device).__name__ in kinds]
    names = [device.display_name for device in named]
    assert len(names) == len(set(names)), f"each device once: {names}"
    return {device.display_name: device for device in named}


def metr_names(project: Any) -> list[str]:
    metr = metr_builder.generate_metr_json_dict(project)
    return [device["n"] for system in metr["lVariant"][0]["HVAC"]["lSystem"] for device in system["lDevice"]]


def test_the_two_rooms_one_system_gives_its_tanks_and_heaters_once_with_its_taps_and_recirculation() -> None:
    project = converted(document())

    [variant] = project.variants
    tanks = devices(variant, "PhxHotWaterTank")
    assert sorted(tanks) == ["T1", "T2", "T3"]
    assert [tanks[name].params.storage_capacity for name in ("T1", "T2", "T3")] == [300.0, 200.0, 80.0]
    assert [tanks[name].params.standby_losses for name in ("T1", "T2", "T3")] == [4.0, 3.0, 1.5]
    heaters = devices(variant, "PhxHeaterElectric", "PhxHeatPumpAnnual")
    assert sorted(heaters) == ["H-E", "H-HP"]
    assert heaters["H-E"].usage_profile.dhw_heating_percent == 0.3
    assert (heaters["H-HP"].usage_profile.dhw_heating_percent, heaters["H-HP"].params.total_system_perf_ratio) == (
        0.7,
        2.5,
    )
    collection = variant.default_mech_collection
    assert collection._distribution_num_hw_tap_points == 8
    recirculation = collection._distribution_hw_recirculation_params
    assert (recirculation.water_temp, recirculation.daily_recirc_hours) == (60.0, 24)

    xml = xml_builder.generate_WUFI_XML_from_object(project)
    for name in ("T1", "T2", "T3", "H-E", "H-HP"):
        assert xml.count(f"<Name>{name}</Name>") == 1, name
    names = metr_names(project)
    assert sorted(name for name in names if name in {"T1", "T2", "T3", "H-E", "H-HP"}) == [
        "H-E",
        "H-HP",
        "T1",
        "T2",
        "T3",
    ]


@pytest.mark.parametrize(("method", "metr_method"), [(None, 3), (1, 1), (2, 3), (3, 3), (4, 3)])
def test_the_piping_calculation_method_reaches_wufi_and_metr(method: int | None, metr_method: int) -> None:
    """PHX keeps its default, the floor method (4), for a System that sets none. METr offers only methods 1 and 3, so
    PHX writes it 3 for every other method."""
    value = document()
    for record in records(value):
        record["piping_calc_method"] = method
    project = converted(value)
    [variant] = project.variants
    expected = 4 if method is None else method
    assert variant.default_mech_collection._distribution_hw_recirculation_params.calc_method.value == expected
    xml = xml_builder.generate_WUFI_XML_from_object(project)
    assert f"<CalculationMethodIndividualPipes>{expected}</CalculationMethodIndividualPipes>" in xml
    metr = metr_builder.generate_metr_json_dict(project)
    assert metr["lVariant"][0]["HVAC"]["lSystem"][0]["distrib"]["cmpW"] == metr_method


@pytest.mark.parametrize(("methods", "phx_method", "metr_method"), [((1, 3), 4, 3), ((1, None), 1, 1), ((3, 3), 3, 3)])
def test_two_systems_in_one_segment_give_one_method_and_sum_their_tap_points(
    methods: tuple[int | None, int | None], phx_method: int, metr_method: int
) -> None:
    """Zone B gets its own HWS-2 with 2 tap points. PHX reads one method per Variant, ignores a System that sets
    none, and falls back to the floor method (4), which METr gets as 3, when the rest disagree."""
    value = document()
    first, second = records(value)
    second.update(system_identifier="hws_FIXED0000006", display_name="HWS-2", number_tap_points=2)
    first["piping_calc_method"], second["piping_calc_method"] = methods
    project = converted(value)
    collection = project.variants[0].default_mech_collection
    assert collection._distribution_num_hw_tap_points == 10
    assert collection._distribution_hw_recirculation_params.calc_method.value == phx_method
    xml = xml_builder.generate_WUFI_XML_from_object(project)
    assert f"<CalculationMethodIndividualPipes>{phx_method}</CalculationMethodIndividualPipes>" in xml
    metr = metr_builder.generate_metr_json_dict(project)
    assert metr["lVariant"][0]["HVAC"]["lSystem"][0]["distrib"]["cmpW"] == metr_method


def written_fixtures(value: dict[str, Any]) -> tuple[int, float]:
    """The one fixture selection and number WUFI-Passive and METr both get."""
    project = converted(value)
    xml = xml_builder.generate_WUFI_XML_from_object(project)
    distribution = metr_builder.generate_metr_json_dict(project)["lVariant"][0]["HVAC"]["lSystem"][0]["distrib"]
    selection, number = distribution["sfeW"], distribution["hwfeW"]
    assert f"<SelectionhotWaterFixtureEff>{selection}</SelectionhotWaterFixtureEff>" in xml
    assert f"<HotWaterFixtureEffectiveness>{number}</HotWaterFixtureEffectiveness>" in xml
    return selection, number


@pytest.mark.parametrize(
    ("method", "choice", "number", "expected"),
    [
        (None, None, None, (2, 0.95)),
        (3, None, None, (2, 0.95)),
        (3, "standard_flow", None, (1, 1.0)),
        (4, "standard_flow", None, (1, 1.0)),
        (3, "low_flow", None, (2, 0.95)),
        (4, "user_defined", 0.9, (3, 0.9)),
        (None, "standard_flow", None, (2, 0.95)),
        (1, "standard_flow", None, (2, 0.95)),
        (2, "standard_flow", None, (2, 0.95)),
    ],
)
def test_the_fixture_choice_reaches_wufi_and_metr_with_the_methods_that_carry_it(
    method: int | None, choice: str | None, number: float | None, expected: tuple[int, float]
) -> None:
    """With no method, or the simplified ones, PHX keeps low flow, which mechanical.hot_water_fixtures_not_exported
    says (features/mechanical/hot_water/fixtures.rb)."""
    value = document()
    for record in records(value):
        record.update(piping_calc_method=method, fixture_effectiveness=choice, fixture_effectiveness_value=number)
    assert written_fixtures(value) == expected


@pytest.mark.parametrize(
    ("second_method", "second_choice", "expected"),
    [(3, "standard_flow", (1, 1.0)), (None, None, (1, 1.0)), (3, None, (2, 0.95)), (4, "standard_flow", (2, 0.95))],
)
def test_two_systems_in_one_segment_give_their_fixtures_only_where_they_agree(
    second_method: int | None, second_choice: str | None, expected: tuple[int, float]
) -> None:
    """HWS-1 has standard flow fixtures per unit. A System with no method is ignored; any difference gives low flow."""
    value = document()
    first, second = records(value)
    first.update(piping_calc_method=3, fixture_effectiveness="standard_flow")
    second.update(system_identifier="hws_FIXED0000006", display_name="HWS-2")
    second.update(piping_calc_method=second_method, fixture_effectiveness=second_choice)
    assert written_fixtures(value) == expected


def test_a_rated_electric_heater_is_user_defined_with_the_factors_its_segments_site_has() -> None:
    """METr and WUFI-Passive hold a user-defined heater's own source energy and CO2e factors beside the site's, so Ruby
    gives it the Building Segment's grid electricity factors, here Phius 2021 CORE's. METr energy source 6 and
    performance input 1 are its user-defined ones. A heater with no rating stays electric resistance."""
    value = document()
    rated = {"variant": "user_defined", "performance_ratio": 1.05, "source_energy_factor": 1.832, "co2e_factor": 680.0}
    for record in records(value):
        electric, _annual = record["heaters"]
        record["heaters"].append({**electric, "identifier": "hwh_FIXED0000097", "display_name": "H-E2"})
        electric.update(rated, rating={"kind": "ef", "value": 0.95238, "energy_factor": 0.95238})
    project = converted(value)

    [variant] = project.variants
    assert sorted(devices(variant, "PhxHeaterUserDefined")) == ["H-E"]
    assert sorted(devices(variant, "PhxHeaterElectric")) == ["H-E2"]
    [metr] = metr_builder.generate_metr_json_dict(project)["lVariant"]
    written = {device["n"]: device for system in metr["HVAC"]["lSystem"] for device in system["lDevice"]}
    heater, site = written["H-E"], metr["cliLoc"]
    assert (heater["selES"], heater["selPdi"], heater["perfHG"]) == (6, 1, 1.05)
    assert (heater["pEF"], heater["eCO2"]) == (site["pEud"][5], site["CO2ud"][5]) == (1.832, 680.0)
    xml = xml_builder.generate_WUFI_XML_from_object(project)
    assert re.search(r"<PerformanceRatioHeatGenerator[^>]*>1.05</PerformanceRatioHeatGenerator>", xml)


def test_a_monthly_and_an_inside_heat_pump_carry_the_values_phx_reads_for_each_kind() -> None:
    value = document()
    for record in records(value):
        record["heaters"] += [dict(MONTHLY), dict(INSIDE)]
    project = converted(value)

    [variant] = project.variants
    heaters = devices(variant, "PhxHeaterElectric", "PhxHeatPumpAnnual", "PhxHeatPumpMonthly", "PhxHeatPumpHotWater")
    assert sorted(heaters) == ["H-E", "H-HP", "H-IN", "H-M"]
    monthly = heaters["H-M"].params
    assert (monthly.COP_1, monthly.ambient_temp_1, monthly.COP_2, monthly.ambient_temp_2) == (2.1, -8.333, 3.4, 8.333)
    inside = heaters["H-IN"].params
    assert (inside.annual_energy_factor, inside.annual_COP, inside.total_system_perf_ratio) == (3.3, None, None)
    annual = heaters["H-HP"].params
    assert (annual.total_system_perf_ratio, annual.annual_COP) == (2.5, None)
    assert heaters["H-IN"].usage_profile.dhw_heating_percent == 0.1
