"""The WUFI-Passive exporter on the pinned PHX (context/TECH_STACK.md, "The exporter seam"): the XML of five
reference extractions describes the same building as the METr file of the same HBJSON, a large cooling system is
split as WUFI-Passive needs it, and each stage reports its own failure. Skipped without the optional `phx` group:
`uv run --group phx pytest tests/python/test_wufi_exporter_phx_round_trip.py`."""

from __future__ import annotations

import json
import math
import re
from collections import defaultdict
from collections.abc import Callable
from pathlib import Path
from typing import Any
from xml.etree import ElementTree

import pytest

import test_ducting_sections as ducting
import test_fan_sections as fans
import test_foundation_sections as foundations
import test_heat_pump_sections as heat_pumps
import test_hot_water_sections as hot_water
import test_piping_sections as piping
import test_thermal_bridge_sections as thermal_bridges
from ph_composer_translation.certification_sections import CERTIFICATION_SECTION_ID, CERTIFIED
from ph_composer_translation.exporters import Exporter, ExporterOutput, run_exporter
from ph_composer_translation.metr_exporter import METR
from ph_composer_translation.wufi_exporter import WUFI
from test_certification_sections import run
from test_multifamily_phx_round_trip import with_five
from test_program_sections import extraction
from test_site_sections import document, site_record
from test_site_sections import run as run_site

pytest.importorskip("PHX.to_WUFI_XML.xml_builder")

MIXED_USE = Path(__file__).resolve().parents[1] / "fixtures" / "segments" / "mixed_use_extraction.json"
SPACES_SECTION_ID = "ph_composer.spaces.export.spaces"
MONTHLY = ("TemperatureMonthly", "GlobalSolarRadiationMonthly")
PEAK_LOADS = ("Heating1", "Heating2", "Cooling", "Cooling2")


def mixed_use() -> dict[str, Any]:
    return json.loads(MIXED_USE.read_text())


def hbjson(result: dict[str, Any]) -> str:
    assert result["summary"]["publishable"] is True, result["findings"]
    return str(result["canonical_model"]["hbjson"])


def content(output: ExporterOutput) -> bytes:
    assert output.failure is None, output.failure and output.failure.detail
    return output.content


#: Each reference model as the canonical HBJSON its own section's tests translate.
MODELS: dict[str, Callable[[], dict[str, Any]]] = {
    "mixed_use": lambda: run(mixed_use()),
    "multifamily": lambda: run(with_five(extraction(), "Apartments")),
    "mechanical": lambda: hot_water.run(hot_water.document()),
    "piping": lambda: piping.run(piping.document()),
    "foundation": lambda: foundations.run(json.loads(foundations.EXTRACTION.read_text())),
}


def number(node: ElementTree.Element, tag: str) -> float:
    return float(node.findtext(tag) or "nan")


def wufi_areas(variant: ElementTree.Element) -> dict[tuple[str, int, int], float]:
    """Net area in m2 by component name, inner and outer attachment, from the polygons the file draws."""
    points = {
        vertex.findtext("IdentNr"): tuple(number(vertex, axis) for axis in "XYZ")
        for vertex in variant.iterfind("Graphics_3D/Vertices/Vertix")
    }
    polygons = {row.findtext("IdentNr"): row for row in variant.iterfind("Graphics_3D/Polygons/Polygon")}

    def gross(row: ElementTree.Element) -> float:
        loop = [points[node.text] for node in row.iterfind("IdentNrPoints/IdentNr")]
        total = [0.0, 0.0, 0.0]
        for (x1, y1, z1), (x2, y2, z2) in zip(loop, loop[1:] + loop[:1], strict=True):
            total[0] += y1 * z2 - z1 * y2
            total[1] += z1 * x2 - x1 * z2
            total[2] += x1 * y2 - y1 * x2
        return math.hypot(*total) / 2

    areas: dict[tuple[str, int, int], float] = defaultdict(float)
    for component in variant.iterfind("Building/Components/Component"):
        key = (
            component.findtext("Name") or "",
            int(number(component, "InnerAttachment")),
            int(number(component, "OuterAttachment")),
        )
        for node in component.iterfind("IdentNrPolygons/IdentNr"):
            row = polygons[node.text]
            holes = sum(gross(polygons[hole.text]) for hole in row.iterfind("IdentNrPolygonsInside/IdentNr"))
            areas[key] += gross(row) - holes
    return areas


def wufi_building(xml: bytes) -> dict[str, Any]:
    """What both files say of the building, by Building Segment, read from the WUFI-Passive XML."""
    return {
        variant.findtext("Name") or "": {
            "areas": wufi_areas(variant),
            "zones": {
                zone.findtext("Name"): (number(zone, "FloorArea"), number(zone, "NetVolume"))
                for zone in variant.iterfind("Building/Zones/Zone")
            },
            "devices": sorted(
                node.findtext("Name") or "" for node in variant.iterfind("HVAC/Systems/System/Devices/Device")
            ),
            "home_devices": sorted(
                int(number(row, "Type")) for row in variant.iterfind("Building/Zones/Zone/HomeDevice/Device")
            ),
            "foundations": len(variant.findall(".//FoundationInterface")),
        }
        for variant in ElementTree.fromstring(xml).iterfind("Variants/Variant")
    }


def selected(field: dict[str, Any]) -> float:
    """METr holds a zone's area or volume once per way of finding it, and `iV` is the one in use."""
    return float(field["val"][field["iV"]])


def metr_building(text: bytes) -> dict[str, Any]:
    """The same, read from the METr file."""
    found: dict[str, Any] = {}
    for variant in json.loads(text)["lVariant"]:
        areas: dict[tuple[str, int, int], float] = defaultdict(float)
        for row in variant["building"]["lComponent"]:
            areas[(row["n"], row["idIC"], row["idEC"])] += row["areaC"]
        zones = variant["building"]["lZone"]
        found[variant["n"]] = {
            "areas": areas,
            "zones": {zone["n"]: (selected(zone["flAreaZ"]), selected(zone["netVolZ"])) for zone in zones},
            "devices": sorted(row["n"] for system in variant["HVAC"]["lSystem"] for row in system["lDevice"]),
            "home_devices": sorted(row["tHdev"] for zone in zones for row in zone["loadsZ"]["lHomeDev"]),
            "foundations": sum(len(zone["lFoundPH"]) for zone in zones),
        }
    return found


@pytest.mark.parametrize("model", MODELS)
def test_the_xml_describes_the_building_the_metr_file_does(model: str) -> None:
    canonical = hbjson(MODELS[model]())
    wufi = wufi_building(content(run_exporter(WUFI, canonical, {})))
    metr = metr_building(content(run_exporter(METR, canonical, {})))

    assert list(wufi) == list(metr)
    for name, segment in metr.items():
        found = wufi[name]
        assert found["areas"] == pytest.approx(segment["areas"], abs=1e-4)
        assert found["zones"].keys() == segment["zones"].keys()
        for zone, measures in segment["zones"].items():
            assert found["zones"][zone] == pytest.approx(measures, abs=1e-4)
        for key in ("devices", "home_devices", "foundations"):
            assert found[key] == segment[key], key


def test_both_exporters_on_one_model_in_one_session_change_neither_file() -> None:
    canonical = hbjson(run(mixed_use()))

    def undated(exporter: Exporter) -> str:
        """The file without the date and minute of the run, the one difference between two of an unchanged Model."""
        text = content(run_exporter(exporter, canonical, {})).decode("utf-8")
        if exporter is METR:
            metr = json.loads(text)
            assert metr["projD"].pop("date")
            return json.dumps(metr)
        stripped, dates = re.subn(r"<Date_Project>.*?</Date_Project>", "", text, flags=re.S)
        assert dates == 1
        return stripped

    first = [undated(exporter) for exporter in (WUFI, METR)]
    again = [undated(exporter) for exporter in (METR, WUFI)]
    assert first == again[::-1]


def test_the_file_declares_no_other_encoding_than_the_utf_8_it_is_written_in() -> None:
    value = json.loads(MIXED_USE.read_text().replace("Retail ERV", "Lüftung & Café"))
    xml = content(run_exporter(WUFI, hbjson(run(value)), {}))
    assert xml.startswith(b'<?xml version="1.0" ?>\n<WUFIplusProject>')
    assert "Lüftung & Café" in wufi_building(xml)["Retail"]["devices"]


def test_cooling_of_200_kw_or_more_is_split_over_systems_wufi_passive_takes() -> None:
    value = heat_pumps.document()
    for record in heat_pumps.records(value):
        record["cooling"]["capacity_kw"] = 450.0
    xml = content(run_exporter(WUFI, hbjson(heat_pumps.run(value)), {}))
    powers = [
        round(number(node, "MaxRecirculationAirCoolingPower"), 6)
        for node in ElementTree.fromstring(xml).iter("DistributionCooling")
    ]
    assert powers == [150.0] * 3


def test_a_malformed_hbjson_fails_at_read_hbjson() -> None:
    output = run_exporter(WUFI, json.dumps({"type": "Model"}), {})
    assert output.failure is not None and output.content == b""
    assert (output.failure.stage, output.failure.message) == (
        "read_hbjson",
        "PHX could not read the HBJSON (KeyError).",
    )


def test_a_writer_that_raises_fails_at_write_wufi(monkeypatch: pytest.MonkeyPatch) -> None:
    schemas = pytest.importorskip("PHX.to_WUFI_XML.xml_schemas")
    monkeypatch.delattr(schemas, "_PhxProject")
    output = run_exporter(WUFI, hbjson(run(mixed_use())), {})
    assert output.failure is not None and output.failure.stage == "write_wufi"
    assert output.failure.message.startswith("PHX could not write the WUFI-Passive XML (")


def test_a_control_character_in_a_name_is_stripped_by_phx_and_guard_still_catches_raw_xml(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    value = json.loads(MIXED_USE.read_text().replace("Retail ERV", "Retail E\\u0001RV"))
    hb = hbjson(run(value))
    output = run_exporter(WUFI, hb, {})
    assert output.failure is None
    xml_text = output.content.decode("utf-8")
    assert "\x01" not in xml_text
    assert "<Name>Retail ERV</Name>" in xml_text
    ElementTree.fromstring(xml_text)

    xml_builder = pytest.importorskip("PHX.to_WUFI_XML.xml_builder")
    monkeypatch.setattr(
        xml_builder,
        "generate_WUFI_XML_from_object",
        lambda _project: "<WUFIplusProject>\n<Name>Retail E\x01RV</Name>\n</WUFIplusProject>",
    )
    guarded = run_exporter(WUFI, hb, {})
    assert guarded.failure is not None and guarded.content == b""
    assert (guarded.failure.stage, guarded.failure.message) == (
        "write_wufi",
        "PHX could not write the WUFI-Passive XML (ControlCharacterInName).",
    )
    assert "U+0001 in '<Name>Retail E\\x01RV</Name>'" in guarded.failure.detail


# What the preflight's findings about the WUFI-Passive file rest on (context/CONTRACTS.md, "Translation sections and
# artifacts"): a PHX that changes one fails here first.


def test_a_model_with_no_certified_segment_fails_at_build_project() -> None:
    value = mixed_use()
    for record in value["sections"][CERTIFICATION_SECTION_ID]["records"]:
        record[CERTIFIED] = False
    output = run_exporter(WUFI, hbjson(run(value)), {})
    assert output.failure is not None and output.failure.stage == "build_project"


@pytest.mark.parametrize("missing", ["volumes", "floor_segments"])
def test_a_space_with_no_floor_area_fails_at_build_project(missing: str) -> None:
    value = mixed_use()
    space = value["sections"][SPACES_SECTION_ID]["records"][0]
    (space if missing == "volumes" else space["volumes"][0])[missing] = []
    output = run_exporter(WUFI, hbjson(run(value)), {})
    assert output.failure is not None and output.failure.stage == "build_project"
    assert "ZeroDivisionError" in output.failure.message


def test_a_zone_with_no_spaces_is_written_with_no_floor_area_or_volume() -> None:
    value = mixed_use()
    section = value["sections"][SPACES_SECTION_ID]
    section["records"] = [space for space in section["records"] if space["name"] != "101 Retail"]
    segments = wufi_building(content(run_exporter(WUFI, hbjson(run(value)), {})))
    assert segments["Retail"]["zones"] == {"Retail": (0.0, 0.0)}


def test_a_model_with_no_climate_is_written_with_every_month_and_peak_load_at_zero() -> None:
    record = site_record()
    record.update(climate=None, provenance=None)
    xml = ElementTree.fromstring(content(run_exporter(WUFI, hbjson(run_site(document(record))), {})))
    [site] = xml.iter("PH_ClimateLocation")
    monthly = [float(item.text or "nan") for name in MONTHLY for item in site.iterfind(f"{name}/Item")]
    assert monthly == [0.0] * 12 * len(MONTHLY)
    assert [number(site, f"Temperature{case}") for case in PEAK_LOADS] == [0.0] * 4


def test_kitchen_hoods_are_one_exhaust_device_at_one_fans_flow_with_no_quantity() -> None:
    document = ElementTree.fromstring(content(run_exporter(WUFI, hbjson(fans.run(fans.document())), {})))
    [hood] = [row for row in document.iter("ExhaustVent") if row.findtext("Name") == "F-1"]
    assert round(number(hood, "ExhaustVolumeFlowRate"), 6) == 250.0, "one Fan's flow, not two"
    assert hood.find("Quantity") is None
    [power] = [row for row in document.iter("SupportiveDevice") if row.findtext("Name") == "F-1"]
    assert power.findtext("Quantity") == "2", "Power keeps the quantity"


def test_a_user_defined_fan_a_duct_run_and_a_thermal_bridge_of_quantity_2_lose_nothing() -> None:
    value = fans.document()
    for record in fans.records(value):
        if record["item_id"] == fans.F_3:
            record["quantity"] = 2
    document = ElementTree.fromstring(content(run_exporter(WUFI, hbjson(fans.run(value)), {})))
    [fan] = [row for row in document.iter("ExhaustVent") if row.findtext("Name") == "F-3"]
    assert round(number(fan, "ExhaustVolumeFlowRate"), 6) == 80.0, "40 m3/h each"

    ducts = ElementTree.fromstring(content(run_exporter(WUFI, hbjson(ducting.run(ducting.document(ducting.BASE))), {})))
    assert [
        (row.findtext("Name"), round(number(row, "DuctLength"), 6), number(row, "Quantity"))
        for row in ducts.iter("Duct")
        if number(row, "DuctType") == 2 and number(row, "DuctShape") == 2
    ] == [("Exhaust air 1", 1.5, 1), ("Exhaust air 1 (2 of 2)", 1.5, 1)]

    bridges = ElementTree.fromstring(
        content(run_exporter(WUFI, hbjson(thermal_bridges.run(thermal_bridges.document())), {}))
    )
    [balcony] = [row for row in bridges.iter("ThermalBridge") if row.findtext("Name") == "Balcony 1"]
    assert number(balcony, "Length") == 8.0, "4 m at quantity 2"
