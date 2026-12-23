"""The PHX round trip for the synthetic overhanging mixed-use Model (Apartments cantilevered 2 m south over
Retail) owned by tests/ruby/mixed_use_export_test.rb: both Variants export with separate certification settings,
climate factors and limits, residential multifamily vs non-residential occupancy/loads, airtightness, foundation
isolation, mechanical systems, shared boundary exposures, and mutual inter-Segment shading in HBJSON, WUFI XML,
METr JSON, and the Export HTML report. Toggling Retail uncertified leaves Retail out as a Variant while it still
shades Apartments, switches the 36.0 m² separation from (1, 1) to (1, -3) and drops Apartments' q50 to match the
added envelope area while keeping n50 at 1.0.
Skipped without the optional `phx` group:
`uv run --frozen --group phx pytest tests/python/test_mixed_use_phx_round_trip.py`."""

from __future__ import annotations

import copy
import json
import os
import re
import shutil
import subprocess
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation import stack
from ph_composer_translation.airtightness_sections import AIRTIGHTNESS_SECTION_ID
from ph_composer_translation.certification_sections import CERTIFICATION_SECTION_ID, CERTIFIED
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.exporters import run_exporter
from ph_composer_translation.metr_exporter import METR
from ph_composer_translation.model_sections import ZONE_SECTION_ID
from test_certification_phx_round_trip import ELECTRICITY, USER_DEFINED, _phius
from test_certification_sections import run
from test_shade_sections import reloaded
from test_site_phx_round_trip import convert

create_project = pytest.importorskip("PHX.from_HBJSON.create_project")

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures" / "segments" / "mixed_use_extraction.json"
APT_NET_VOLUME_M3 = 102.752
APT_ENVELOPE_CERTIFIED_M2 = 144.0
APT_ENVELOPE_UNCERTIFIED_M2 = 180.0
APT_N50 = 1.0
RETAIL_Q50 = 0.6
SHARED_AREA_M2 = 36.0


def _wufi_variant_blocks(xml: str) -> dict[str, str]:
    blocks: dict[str, str] = {}
    for block in re.findall(r"<Variant index=\"\d+\">(.*?)</Variant>", xml, re.S):
        name = re.search(r"<Name>([^<]*)</Name>", block)
        assert name is not None
        blocks[name.group(1)] = block
    return blocks


def _wufi_components(block: str) -> list[dict[str, Any]]:
    rows = []
    for comp in re.findall(r"<Component index=\"\d+\">(.*?)</Component>", block, re.S):
        cname = re.search(r"<Name>([^<]*)</Name>", comp)
        inner = re.search(r"<InnerAttachment>(-?\d+)</InnerAttachment>", comp)
        outer = re.search(r"<OuterAttachment>(-?\d+)</OuterAttachment>", comp)
        ass = re.search(r"<IdentNrAssembly>(-?\d+)</IdentNrAssembly>", comp)
        assert cname and inner and outer and ass
        rows.append(
            {
                "name": cname.group(1),
                "inner": int(inner.group(1)),
                "outer": int(outer.group(1)),
                "assembly": int(ass.group(1)),
            }
        )
    return rows


def _wufi_tag_text(block: str, tag: str) -> str:
    match = re.search(rf"<{tag}(?: [^>]*)?>([^<]*)</{tag}>", block)
    assert match is not None, f"Missing <{tag}> in WUFI XML variant"
    return match.group(1)


def _phx_airtightness(result: dict[str, Any]) -> dict[str, tuple[float, float]]:
    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    model = stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))
    project = create_project.convert_hb_model_to_PhxProject(model)
    return {
        variant.name: (
            variant.phius_cert.ph_building_data.airtightness_q50,
            variant.phius_cert.ph_building_data.airtightness_n50,
        )
        for variant in project.variants
    }


def _render_report(result: dict[str, Any]) -> str:
    repo_root = Path(__file__).resolve().parents[2]
    ruby_bin = os.environ.get("RUBY")
    if not ruby_bin and (rbenv := shutil.which("rbenv")):
        res = subprocess.run([rbenv, "which", "ruby"], text=True, capture_output=True, check=False)
        if res.returncode == 0 and res.stdout.strip():
            ruby_bin = res.stdout.strip()
    ruby_bin = ruby_bin or "ruby"
    ruby_script = (
        'require "json"; require "test_helper"; '
        "PhComposer.compose unless PhComposer::Registry.installed?(PhComposer::Shading::FEATURE_ID); "
        "result = JSON.parse(STDIN.read); "
        'puts PhComposer::Export::Report.render(result, :display_units => "SI")'
    )
    proc = subprocess.run(
        [ruby_bin, "-Itests", "-e", ruby_script],
        input=json.dumps(result),
        text=True,
        capture_output=True,
        cwd=repo_root,
        check=True,
    )
    return proc.stdout


def test_mixed_use_both_certified_round_trip() -> None:
    result = run(json.loads(FIXTURE.read_text()))
    assert result["summary"]["publishable"] is True, result["findings"]
    assert result["findings"] == []
    check(result["canonical_model"], result, SECTIONS)

    model = reloaded(result)
    assert len(model.orphaned_shades) == 0

    boundaries = result[ZONE_SECTION_ID]["shared_segment_boundaries"]
    assert len(boundaries) == 1
    assert boundaries[0]["face_count"] == 2
    assert boundaries[0]["gross_area_m2"] == pytest.approx(SHARED_AREA_M2, abs=0.001)

    seg_shading = {row["name"]: row for row in result[ZONE_SECTION_ID]["segment_shading"]}
    assert sorted(seg_shading) == ["Apartments", "Retail"]
    assert seg_shading["Apartments"]["shade_component_name"] == "Apartments Shading"
    assert seg_shading["Apartments"]["face_count"] == 10
    assert seg_shading["Apartments"]["gross_area_m2"] == pytest.approx(144.0, abs=0.001)
    assert seg_shading["Retail"]["shade_component_name"] == "Retail Shading"
    assert seg_shading["Retail"]["face_count"] == 4
    assert seg_shading["Retail"]["gross_area_m2"] == pytest.approx(72.0, abs=0.001)

    xml, metr = convert(result)
    wufi = _wufi_variant_blocks(xml)
    metr_vars = {variant["n"]: variant for variant in metr["lVariant"]}
    assert set(wufi) == set(metr_vars) == {"Apartments", "Retail"}

    # Certification settings, Phius 2024 factors/limits, and WUFI 2021 fallback.
    apt_phius = _phius(metr_vars["Apartments"])
    retail_phius = _phius(metr_vars["Retail"])
    assert (
        apt_phius["bCatResnR"],
        apt_phius["certCri"],
        apt_phius["typeOccR"],
        apt_phius["nUnits"],
        apt_phius["nFloor"],
        apt_phius["bWindExp"],
    ) == (1, 9, 1, 2, 1, 2)
    assert (
        retail_phius["bCatResnR"],
        retail_phius["certCri"],
        retail_phius["typeOccR"],
        retail_phius["nUnits"],
        retail_phius["nFloor"],
        retail_phius["bWindExp"],
    ) == (2, 9, 4, 1, 1, 3)

    assert (
        int(_wufi_tag_text(wufi["Apartments"], "BuildingCategory")),
        int(_wufi_tag_text(wufi["Apartments"], "PH_CertificateCriteria")),
        int(_wufi_tag_text(wufi["Apartments"], "NumberUnits")),
    ) == (1, 7, 2)
    assert (
        int(_wufi_tag_text(wufi["Retail"], "BuildingCategory")),
        int(_wufi_tag_text(wufi["Retail"], "PH_CertificateCriteria")),
        int(_wufi_tag_text(wufi["Retail"], "NumberUnits")),
    ) == (2, 7, 1)

    apt_cli = metr_vars["Apartments"]["cliLoc"]
    retail_cli = metr_vars["Retail"]["cliLoc"]
    for cli, limits in ((apt_cli, (18.0, 12.0, 15.0, 9.0)), (retail_cli, (22.0, 14.0, 18.0, 11.0))):
        assert cli["pECO2"] == USER_DEFINED
        assert cli["pEud"][ELECTRICITY] == pytest.approx(2.014)
        assert cli["selSpCtD"] == 2
        assert (cli["aHDem"], cli["aCDem"], cli["pHLoad"], cli["pCLoad"]) == pytest.approx(limits)

    # Occupancy and loads: Apartments multifamily vs Retail non-residential program-derived.
    apt_zone = metr_vars["Apartments"]["building"]["lZone"][0]
    apt_loads = apt_zone["loadsZ"]
    assert apt_loads["nOcc"] == 5
    assert int(_wufi_tag_text(wufi["Apartments"], "OccupantQuantityUserDef")) == 5
    assert apt_loads["lProces"] == []
    apt_dev_types = {dev["tHdev"] for dev in apt_loads["lHomeDev"]}
    assert {17, 18}.issubset(apt_dev_types)
    assert apt_dev_types.isdisjoint({13, 14, 15, 16})
    type_17 = {dev["Com"]: dev["enDrU1"] for dev in apt_loads["lHomeDev"] if dev["tHdev"] == 17}
    assert type_17 == {"Exterior": pytest.approx(44.0), "Interior": pytest.approx(416.0)}
    type_18 = [dev["enDrU1"] for dev in apt_loads["lHomeDev"] if dev["tHdev"] == 18]
    assert type_18 == [pytest.approx(1136.0)]
    appliances = [dev for dev in apt_loads["lHomeDev"] if dev["tHdev"] not in (17, 18)]
    assert appliances and all(dev["quantity"] == 2 for dev in appliances)

    retail_zone = metr_vars["Retail"]["building"]["lZone"][0]
    retail_loads = retail_zone["loadsZ"]
    assert retail_loads["nOcc"] == 2
    assert int(_wufi_tag_text(wufi["Retail"], "OccupantQuantityUserDef")) == 2
    assert len(retail_loads["lPersZ"]) == 1
    assert retail_loads["lPersZ"][0]["nOcc"] == pytest.approx(7.2)
    assert retail_loads["lHomeDev"] == []
    assert len(retail_loads["lProces"]) == 1
    assert retail_loads["lProces"][0]["totEnUse"] == pytest.approx(468.0)
    assert len(retail_loads["lLight"]) == 1
    assert retail_loads["lLight"][0]["instLP"] == pytest.approx(8.0)
    assert retail_loads["lLight"][0]["lFLoadH"] == pytest.approx(2600.0)

    # Shared separation is (1, 1) in both Variants; intra-Segment party wall is dropped.
    for seg_name, comp_name in (
        ("Apartments", "FLOOR [Interior Separation 250mm]"),
        ("Retail", "ROOF_CEILING [Interior Separation 250mm (reversed)]"),
    ):
        metr_comps = metr_vars[seg_name]["building"]["lComponent"]
        shared = [c for c in metr_comps if c["n"] == comp_name]
        assert len(shared) == 1
        assert (shared[0]["idIC"], shared[0]["idEC"]) == (1, 1)
        assert shared[0]["areaC"] == pytest.approx(SHARED_AREA_M2, abs=0.001)
        assert not any("Interior Party Wall" in c["n"] for c in metr_comps)

        wufi_comps = _wufi_components(wufi[seg_name])
        w_shared = [c for c in wufi_comps if c["name"] == comp_name]
        assert w_shared == [{"name": comp_name, "inner": 1, "outer": 1, "assembly": w_shared[0]["assembly"]}]
        assert not any("Interior Party Wall" in c["name"] for c in wufi_comps)

    # Airtightness.
    expected_apt_q50 = APT_N50 * APT_NET_VOLUME_M3 / APT_ENVELOPE_CERTIFIED_M2
    assert float(apt_phius["tightEnv50"]) == pytest.approx(expected_apt_q50, abs=1e-4)
    assert float(_wufi_tag_text(wufi["Apartments"], "EnvelopeAirtightnessCoefficient")) == pytest.approx(
        expected_apt_q50, abs=1e-4
    )
    assert float(retail_phius["tightEnv50"]) == pytest.approx(RETAIL_Q50, abs=1e-4)
    assert float(_wufi_tag_text(wufi["Retail"], "EnvelopeAirtightnessCoefficient")) == pytest.approx(
        RETAIL_Q50, abs=1e-4
    )
    phx_air = _phx_airtightness(result)
    assert phx_air["Apartments"][1] == pytest.approx(APT_N50, abs=0.01)

    # Mutual inter-Segment shading.
    for seg_name, other_name, exp_area in (
        ("Apartments", "Retail Shading", 72.0),
        ("Retail", "Apartments Shading", 144.0),
    ):
        metr_shades = [c for c in metr_vars[seg_name]["building"]["lComponent"] if c["idIC"] == -1]
        assert metr_shades == [
            {
                **metr_shades[0],
                "n": other_name,
                "idIC": -1,
                "idEC": -1,
                "idAssC": -1,
                "areaC": pytest.approx(exp_area, abs=0.001),
            }
        ]
        wufi_shades = [c for c in _wufi_components(wufi[seg_name]) if c["inner"] == -1]
        assert wufi_shades == [{"name": other_name, "inner": -1, "outer": -1, "assembly": -1}]

    # Foundation isolation.
    assert apt_zone["lFoundPH"] == []
    assert len(re.findall(r"<FoundationInterface index=\"\d+\">", wufi["Apartments"])) == 0
    assert len(retail_zone["lFoundPH"]) == 1
    slab = retail_zone["lFoundPH"][0]
    assert (slab["n"], slab["typFound"], slab["idZrel"]) == ("Slab on grade", 3, -1)
    assert slab["flSArea"][0][0][0] == pytest.approx(SHARED_AREA_M2, abs=0.001)
    assert slab["flPer"][0][0][0] == pytest.approx(24.0, abs=0.001)
    assert slab["slabFlU"][0][0][0] == pytest.approx(0.1304, abs=1e-3)
    assert len(re.findall(r"<FoundationInterface index=\"\d+\">", wufi["Retail"])) == 1

    # Mechanical isolation and dehumidification.
    for seg_name, expected_devices in (
        ("Apartments", {"Apt ERV", "Apt H-1", "Heat pumps: Apartments"}),
        ("Retail", {"Retail ERV", "Retail H-1", "Heat pumps: Retail"}),
    ):
        systems = metr_vars[seg_name]["HVAC"]["lSystem"]
        assert len(systems) == 1
        assert {dev["n"] for dev in systems[0]["lDevice"]} == expected_devices
        assert systems[0]["distrib"]["dehumC"] is True
        assert systems[0]["distrib"]["dcopC"] == pytest.approx(1.2)

    # Export report renders cleanly and passes Export::Privacy.
    report = _render_report(result)
    assert "Certified" in report
    assert "<h3>Shared faces between Building Segments</h3>" in report
    assert "<td>Apartments / Retail</td><td>2</td><td>36.00</td><td>Zone 1 (code 1)</td><td>Excluded</td>" in report
    assert "<h3>Shading between Building Segments</h3>" in report
    assert "Apartments Shading" in report
    assert "Retail Shading" in report


def test_mixed_use_retail_uncertified_switches_shared_faces_and_envelope_area() -> None:
    value = copy.deepcopy(json.loads(FIXTURE.read_text()))
    for row in value["sections"][CERTIFICATION_SECTION_ID]["records"]:
        if row["name"] == "Retail":
            row[CERTIFIED] = False
    adjusted_q50 = APT_N50 * APT_NET_VOLUME_M3 / APT_ENVELOPE_UNCERTIFIED_M2
    adjusted_flow = adjusted_q50 * ((4.0 / 50.0) ** 0.65) / 3600.0
    for row in value["sections"][AIRTIGHTNESS_SECTION_ID]["records"]:
        if row["basis"] == "n50":
            row["flow_per_exterior_area"] = adjusted_flow

    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)

    xml, metr = convert(result)
    wufi = _wufi_variant_blocks(xml)
    metr_vars = {variant["n"]: variant for variant in metr["lVariant"]}

    assert list(wufi) == list(metr_vars) == ["Apartments"], "a Segment not certified has no case of its own"
    comp_name = "FLOOR [Interior Separation 250mm]"
    components = metr_vars["Apartments"]["building"]["lComponent"]
    [shared] = [c for c in components if c["n"] == comp_name]
    assert (shared["idIC"], shared["idEC"]) == (1, -3)
    assert shared["areaC"] == pytest.approx(SHARED_AREA_M2, abs=0.001)
    assert [c["n"] for c in components if c["idIC"] == -1] == ["Retail Shading"], "it still shades"

    w_components = _wufi_components(wufi["Apartments"])
    [w_shared] = [c for c in w_components if c["name"] == comp_name]
    assert (w_shared["inner"], w_shared["outer"]) == (1, -3)
    assert [c["name"] for c in w_components if c["inner"] == -1] == ["Retail Shading"]

    apt_phius = _phius(metr_vars["Apartments"])
    assert float(apt_phius["tightEnv50"]) == pytest.approx(adjusted_q50, abs=1e-4)
    assert float(_wufi_tag_text(wufi["Apartments"], "EnvelopeAirtightnessCoefficient")) == pytest.approx(
        adjusted_q50, abs=1e-4
    )
    assert _phx_airtightness(result)["Apartments"][1] == pytest.approx(APT_N50, abs=0.01)

    report = _render_report(result)
    assert (
        "<td>Apartments / Retail (not certified)</td><td>2</td><td>36.00</td>"
        "<td>Space with the same inner conditions (code -3)</td><td>Included</td>" in report
    )


@pytest.mark.parametrize("missing", ["spaces", "volumes", "floor_segments"])
def test_an_uncertified_segment_with_no_floor_area_still_converts(missing: str) -> None:
    """Why the preflight's floor area checks (`space.zone_without_spaces`, `space.empty`, `space.volume_empty`)
    block METr for certified Building Segments only: PHX makes no case of Retail, so it never reads its Spaces."""
    value = copy.deepcopy(json.loads(FIXTURE.read_text()))
    for row in value["sections"][CERTIFICATION_SECTION_ID]["records"]:
        if row["name"] == "Retail":
            row[CERTIFIED] = False
    spaces = value["sections"]["ph_composer.spaces.export.spaces"]["records"]
    [retail] = [space for space in spaces if space["name"] == "101 Retail"]
    if missing == "spaces":
        spaces.remove(retail)
    elif missing == "volumes":
        retail["volumes"] = []
    else:
        retail["volumes"][0]["floor_segments"] = []

    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    _xml, metr = convert(result)
    [variant] = metr["lVariant"]
    assert variant["n"] == "Apartments"
    assert "Retail Shading" in [component["n"] for component in variant["building"]["lComponent"]]


def test_a_model_with_no_certified_segment_is_refused_by_phx() -> None:
    """Why the preflight blocks METr with `certification.none_certified`. The HBJSON still publishes."""
    value = json.loads(FIXTURE.read_text())
    for row in value["sections"][CERTIFICATION_SECTION_ID]["records"]:
        row[CERTIFIED] = False
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    output = run_exporter(METR, result["canonical_model"]["hbjson"], {})
    assert output.failure is not None and output.failure.stage == "build_project"
