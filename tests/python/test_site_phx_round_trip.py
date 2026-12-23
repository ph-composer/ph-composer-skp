"""The PHX round trip of the exported Site (context/CONTRACTS.md, "Translation sections and artifacts"): the
canonical HBJSON of the reference models, converted by the pinned PHX of the optional `phx` group to WUFI XML
and METr JSON, reads back the latitude, both elevations, the climate zone, the monthly rows and the four
peak-load cases, and METr names the climate on every Segment. Skipped without the group:
`uv run --group phx pytest tests/python/test_site_phx_round_trip.py`."""

from __future__ import annotations

import hashlib
import json
import re
from typing import Any
from xml.etree import ElementTree

import pytest

from ph_composer_translation import stack
from ph_composer_translation.metr_exporter import build_project
from test_site_sections import document, run, site_record

pytest.importorskip("PHX.from_HBJSON.create_project")
xml_builder = pytest.importorskip("PHX.to_WUFI_XML.xml_builder")
metr_builder = pytest.importorskip("PHX.to_METr_JSON.metr_builder")

CASES = ("heat_1", "heat_2", "cool_1", "cool_2")
WUFI_CASES = ("Heating1", "Heating2", "Cooling", "Cooling2")
#: The second Segment's name: a space, an ampersand, parentheses and a comma.
ANNEX = "Annex & Garage (North), 2"


def convert(result: dict[str, Any]) -> tuple[str, dict[str, Any]]:
    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    model = stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))
    project = build_project(model)
    return xml_builder.generate_WUFI_XML_from_object(project), metr_builder.generate_metr_json_dict(project)


def cli_loc(node: Any) -> dict[str, Any]:
    """METr's site block, wherever the project nests it."""
    if isinstance(node, dict):
        if "cliZUS" in node and "TMo" in node:
            return node
        node = list(node.values())
    if isinstance(node, list):
        for item in node:
            if found := cli_loc(item):
                return found
    return {}


def climate_names(metr: dict[str, Any]) -> list[tuple[str, str]]:
    """The climate's two names in METr, `n` and `nCli`, in each Variant."""
    return [(variant["cliLoc"]["n"], variant["cliLoc"]["nCli"]) for variant in metr["lVariant"]]


def wufi(xml: str, tag: str) -> list[str]:
    return re.findall(rf"<{tag}(?: [^>]*)?>([^<]*)</{tag}>", xml)


def wufi_items(xml: str, tag: str) -> list[float]:
    block = re.search(rf"<{tag} count=\"12\">(.*?)</{tag}>", xml, re.S)
    assert block, f"WUFI XML has no {tag}"
    return [float(value) for value in re.findall(r"<Item index=\"\d+\">([^<]*)</Item>", block.group(1))]


def test_board_18_reads_back_in_wufi_xml_and_metr_json() -> None:
    record = site_record()
    climate = record["climate"]
    value = document(annex=True)
    for zone in value["sections"]["ph_composer.zones.export.zones"]["records"]:
        if zone["building_segment"] == "Annex":
            zone["building_segment"] = ANNEX
            zone["building_segment_export_identifier"] = (
                "bseg_" + hashlib.sha256(ANNEX.encode("utf-8")).hexdigest()[:16]
            )
    xml, metr = convert(run(value))

    # The Segments keep their names, spaces and punctuation included, on each Variant and its Zone: before 1.59.4
    # PHX used the name as the merged Room's identifier, which may hold neither (PH-Tools/PHX#175).
    wufi_names = {
        variant.findtext("Name"): [zone.findtext("Name") for zone in variant.iter("Zone")]
        for variant in ElementTree.fromstring(xml).iter("Variant")
    }
    assert wufi_names == {"Main Building": ["Main Building"], ANNEX: [ANNEX]}
    metr_names = {variant["n"]: [zone["n"] for zone in variant["building"]["lZone"]] for variant in metr["lVariant"]}
    assert metr_names == wufi_names

    # Each Building Segment is its own PHX variant, and each carries the same site.
    assert wufi(xml, "Latitude") == ["40.0"] * 2 and wufi(xml, "Longitude") == ["-100.0"] * 2
    assert wufi(xml, "HeightNNBuilding") == ["500.0"] * 2
    assert wufi(xml, "HeightNNWeatherStation") == [str(climate["station_elevation_m"])] * 2
    assert wufi(xml, "ClimateZone") == [str(record["location"]["climate_zone"])] * 2
    assert xml.count("<dUTC/>") == 2, "an unset offset is written empty"
    assert wufi_items(xml, "TemperatureMonthly") == climate["monthly"]["air_c"]
    assert wufi_items(xml, "GlobalSolarRadiationMonthly") == climate["monthly"]["rad_global_kwh_m2"]
    for key, tag in zip(CASES, WUFI_CASES, strict=True):
        assert wufi(xml, f"Temperature{tag}") == [str(climate["peak_loads"][key]["air_c"])] * 2
        assert wufi(xml, f"SouthSolarRadiation{tag}") == [str(climate["peak_loads"][key]["rad_south_w_m2"])] * 2

    assert climate_names(metr) == [(climate["name"], climate["name"])] * 2, "each Segment names the station"
    site = cli_loc(metr)
    assert (site["lat"], site["long"], site["hNNB"], site["hNN"]) == (
        40.0,
        -100.0,
        500.0,
        climate["station_elevation_m"],
    )
    assert (site["cliZUS"], site["dUTCB"]) == (record["location"]["climate_zone"], "NaN")
    assert site["TMo"][:12] == climate["monthly"]["air_c"]
    assert site["TMo"][12:] == [climate["peak_loads"][key]["air_c"] for key in CASES]
    assert site["sRadMo"][12:] == [climate["peak_loads"][key]["rad_south_w_m2"] for key in CASES]
    assert site["TMo"][15] == site["TMo"][14], "Cooling 2 repeats Cooling 1"


def test_a_site_alone_reads_back_its_location_over_the_default_climate() -> None:
    record = site_record()
    record.update(climate=None, provenance=None)
    record["location"]["hours_from_utc"] = -6
    xml, metr = convert(run(document(record)))

    assert wufi(xml, "Latitude") == ["40.0"] and wufi(xml, "dUTC") == ["-6"]
    site = cli_loc(metr)
    assert (site["lat"], site["hNNB"], site["dUTCB"], site["hNN"]) == (40.0, 500.0, -6, 0.0)
    assert site["TMo"][12:] == [0.0] * 4


@pytest.mark.parametrize("case", ["site_alone", "neither_part", "site_not_built"])
def test_a_climate_with_no_name_is_not_named_after_honeybee_phs_default(case: str) -> None:
    """honeybee-ph names its default climate New York. METr gets its own text for an unnamed climate instead. The
    preflight blocks PH-Composer's METr export of a Model with no climate, so another tool converts its HBJSON."""
    record = site_record()
    if case == "site_not_built":
        record["provenance"]["source_uri"] = "anything"
    else:
        record.update(climate=None, provenance=None)
        if case == "neither_part":
            record.update(location=None)
    xml, metr = convert(run(document(record, annex=True)))

    assert climate_names(metr) == [("User defined", "Not defined")] * 2
    assert "New York" not in xml
