"""The PHX round trip of each Building Segment's Phius certification settings (context/EXTENSIBILITY.md, "Building
Segment settings"): the canonical HBJSON of the two-Segment extraction tests/ruby/segment_certification_test.rb writes,
House residential and ADU non-residential with no default value on either, converted by the pinned PHX of the
optional `phx` group. WUFI XML and METr JSON each carry two Variants, and each reads back its Segment's category,
program, use, status, type, number of floors and source energy and CO2 factors. WUFI-Passive has no Phius 2024
program, so its file gets the 2021 one, with the 2024 factor. House leaves its performance limits to METr, which gets
"Calculate from climate data" and PHX's placeholder limits, and the ADU's four entered limits reach METr's climate data
as typed, under "User defined".
Skipped without the group: `uv run --group phx pytest tests/python/test_certification_phx_round_trip.py`."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation.certification_sections import CERTIFICATION_SECTION_ID
from test_certification_sections import CHOICES, run
from test_site_phx_round_trip import convert

create_project = pytest.importorskip("PHX.from_HBJSON.create_project")

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures" / "segments" / "certification_extraction.json"
#: What each Variant reads back, by its Segment's name: honeybee-ph's enum number for category, program, use,
#: status and type, which PHX writes as WUFI's and METr's codes, then the number of floors.
EXPECTED = {"House": (1, 6, 6, 3, 3, 4), "ADU": (2, 8, 5, 2, 2, 2)}
WUFI_TAGS = (
    "BuildingCategory",
    "PH_CertificateCriteria",
    "OccupancyTypeResidential",
    "BuildingStatus",
    "BuildingType",
    "CountStories",
)


def wufi_variants(xml: str) -> dict[str, tuple[int, ...]]:
    """Each WUFI XML Variant's name and its six values."""
    rows = {}
    for block in re.findall(r"<Variant index=\"\d+\">(.*?)</Variant>", xml, re.S):
        name = re.search(r"<Name>([^<]*)</Name>", block)
        assert name is not None
        rows[name.group(1)] = tuple(int(re.findall(rf"<{tag}>([^<]*)</{tag}>", block)[0]) for tag in WUFI_TAGS)
    return rows


def metr_variants(metr: dict[str, Any]) -> dict[str, tuple[int, ...]]:
    """Each METr Variant's name and its six values."""
    rows = {}
    for variant in metr["lVariant"]:
        found = _phius(variant)
        assert found, variant.get("n")
        rows[variant["n"]] = (
            found["bCatResnR"],
            found["certCri"],
            found["typeOccR"],
            found["bStatus"],
            found["tBState"],
            found["nFloor"],
        )
    return rows


#: PHX's order of the fuels in both files: grid electricity, natural gas and LPG are these of the sixteen.
ELECTRICITY, GAS, LPG = 5, 1, 2
USER_DEFINED = 6


def metr_factors(metr: dict[str, Any]) -> dict[str, tuple[list[float], list[float]]]:
    """Each METr Variant's source energy and CO2 factors, which METr uses only where its selection is user-defined."""
    sites = {variant["n"]: variant["cliLoc"] for variant in metr["lVariant"]}
    assert {site["pECO2"] for site in sites.values()} == {USER_DEFINED}
    return {name: (site["pEud"], site["CO2ud"]) for name, site in sites.items()}


def wufi_factors(xml: str) -> dict[str, tuple[list[float], list[float]]]:
    """Each WUFI XML Variant's source energy and CO2 factors, with the unit each is written in."""
    rows = {}
    for block in re.findall(r"<Variant index=\"\d+\">(.*?)</Variant>", xml, re.S):
        name = re.search(r"<Name>([^<]*)</Name>", block)
        assert name is not None
        assert re.findall(r"<SelectionPECO2Factor[^>]*>([^<]*)<", block) == [str(USER_DEFINED)]
        pe = re.findall(r"<PEF\d+ unit=\"([^\"]*)\">([^<]*)</PEF\d+>", block)
        co2 = re.findall(r"<CO2F\d+ unit=\"([^\"]*)\">([^<]*)</CO2F\d+>", block)
        assert ({unit for unit, _ in pe}, {unit for unit, _ in co2}) == ({"kWh/kWh"}, {"g/kWh"})
        rows[name.group(1)] = ([float(value) for _, value in pe], [float(value) for _, value in co2])
    return rows


def _phius(node: Any) -> dict[str, Any]:
    """The block that holds the category, wherever PHX nests it."""
    if isinstance(node, dict):
        if "bCatResnR" in node:
            return node
        node = list(node.values())
    if isinstance(node, list):
        for item in node:
            if found := _phius(item):
                return found
    return {}


def test_each_variant_reads_back_its_segments_six_values_in_wufi_xml_and_metr_json() -> None:
    result = run(json.loads(FIXTURE.read_text()))
    assert result["summary"]["publishable"] is True, result["findings"]

    xml, metr = convert(result)

    assert wufi_variants(xml) == EXPECTED
    assert metr_variants(metr) == EXPECTED


def test_phius_2024_reaches_metr_as_itself_and_wufi_xml_as_2021_with_a_warning(
    caplog: pytest.LogCaptureFixture,
) -> None:
    value = json.loads(FIXTURE.read_text())
    programs = {"House": "phius_2024_core", "ADU": "phius_2024_zero"}
    for record in value["sections"][CERTIFICATION_SECTION_ID]["records"]:
        record["program"] = programs[record["name"]]
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]

    xml, metr = convert(result)

    assert {name: row[1] for name, row in metr_variants(metr).items()} == {"House": 9, "ADU": 10}
    facts = json.loads(CHOICES.read_text())["programs"]
    instead = {name: facts[facts[program]["wufi_passive"]]["honeybee_ph"] for name, program in programs.items()}
    assert {name: row[1] for name, row in wufi_variants(xml).items()} == {
        name: int(program.split("-")[0]) for name, program in instead.items()
    }
    assert "PHIUS_2024_CORE" in caplog.text and "PHIUS_2024_ZERO" in caplog.text


def test_each_variant_gets_its_own_segments_factors_in_both_files() -> None:
    """House follows its program, Phius 2018, and the ADU has two factors entered: no Variant reads the other's, and
    the fuels PH-Composer does not write keep PHX's defaults."""
    xml, metr = convert(run(json.loads(FIXTURE.read_text())))

    assert wufi_factors(xml) == metr_factors(metr)
    found = {
        name: [(pe[fuel], co2[fuel]) for fuel in (ELECTRICITY, GAS, LPG)]
        for name, (pe, co2) in metr_factors(metr).items()
    }
    assert found == {
        "House": [(2.8, 680.0), (1.1, 250.0), (1.1, 270.0)],
        "ADU": [(1.9, 680.0), (1.1, 250.0), (1.1, 260.5)],
    }
    defaults = pytest.importorskip("PHX.model.phx_site").PhxSiteEnergyFactors()
    others = [number for number in range(16) if number not in (ELECTRICITY, GAS, LPG)]
    expected = [
        [list(table.values())[number].value for number in others]
        for table in (defaults.pe_factors, defaults.co2_factors)
    ]
    for pe, co2 in metr_factors(metr).values():
        assert [[table[number] for number in others] for table in (pe, co2)] == expected


#: METr's space conditioning limits, in its climate data (`cliLoc`) in kWh/m2 a year and W/m2, and where they come
#: from: `selSpCtD` 1 is "Calculate from climate data" and 2 "User defined".
METR_LIMITS = ("selSpCtD", "aHDem", "aCDem", "pHLoad", "pCLoad")
WUFI_LIMITS = (
    "PH_SelectionTargetData",
    "AnnualHeatingDemand",
    "AnnualCoolingDemand",
    "PeakHeatingLoad",
    "PeakCoolingLoad",
)


def test_each_variant_gets_its_segments_limits_or_metrs_calculation_in_both_files() -> None:
    """The ADU's four distinct limits, so a swapped key shows, and House's choice to have METr calculate them, which
    still writes PHX's placeholders beside it. The climate data METr would calculate from has no degree days or
    electricity price (PH-Tools/PHX#245)."""
    xml, metr = convert(run(json.loads(FIXTURE.read_text())))

    sites = {variant["n"]: variant["cliLoc"] for variant in metr["lVariant"]}
    assert {name: tuple(site[key] for key in METR_LIMITS) for name, site in sites.items()} == {
        "House": (1, 15.0, 15.0, 10.0, 10.0),
        "ADU": (2, 20.8, 12.3, 17.0, 9.1),
    }
    for site in sites.values():
        assert [site[key] for key in ("hDegDays65", "cDegDays50", "elPrice")] == ["NaN"] * 3
    wufi = {}
    for block in re.findall(r"<Variant index=\"\d+\">(.*?)</Variant>", xml, re.S):
        name = re.search(r"<Name>([^<]*)</Name>", block)
        assert name is not None
        wufi[name.group(1)] = tuple(float(re.findall(rf"<{tag}>([^<]*)</{tag}>", block)[0]) for tag in WUFI_LIMITS)
    assert wufi == {"House": (1, 15.0, 15.0, 10.0, 10.0), "ADU": (2, 20.8, 12.3, 17.0, 9.1)}


def test_two_segments_on_different_programs_get_each_programs_factor() -> None:
    """Grid electricity as Ruby works it out for Phius 2024 and Phius 2021 (tests/ruby/segment_certification_test.rb).
    The WUFI XML names a 2021 program for both and still carries the 2024 factor."""
    value = json.loads(FIXTURE.read_text())
    published = json.loads(CHOICES.read_text())["programs"]
    programs = {"House": "phius_2024_core", "ADU": "phius_2021_core"}
    for record in value["sections"][CERTIFICATION_SECTION_ID]["records"]:
        record["program"] = programs[record["name"]]
        row = next(row for row in record["energy_factors"] if row["fuel"] == "electricity")
        row["source_energy"] = published[record["program"]]["grid_electricity"]["United States"]

    xml, metr = convert(run(value))

    for factors in (wufi_factors(xml), metr_factors(metr)):
        assert {name: pe[ELECTRICITY] for name, (pe, _co2) in factors.items()} == {"House": 2.014, "ADU": 1.832}
    assert {name: row[1] for name, row in metr_variants(metr).items()} == {"House": 9, "ADU": 7}
    assert {name: row[1] for name, row in wufi_variants(xml).items()} == {"House": 7, "ADU": 7}
