"""The PHX round trip of each Building Segment's airtightness (context/CONTRACTS.md, "Building Segment settings"):
the canonical HBJSON of the two-Segment extraction tests/ruby/segment_airtightness_test.rb writes, House with n50 2.0
and ADU with q50 0.6, converted by the pinned PHX of the optional `phx` group.

WUFI XML and METr JSON carry q50 alone (`EnvelopeAirtightnessCoefficient`, `tightEnv50`; METr's `n50` is NaN), so
each file's q50 is read back, and the n50 PHX reports is its own Variant's: q50 times the merged Room's gross
envelope area over its net volume. House's envelope tells PHX's area rules apart (an interior Surface pair it
drops; a Surface pair to the ADU, an Adiabatic wall and Ground floors it keeps), so a Ruby area that differed
from PHX's would move n50.
Skipped without the group:
`uv run --group phx pytest tests/python/test_airtightness_phx_round_trip.py`."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation import stack
from ph_composer_translation.airtightness_sections import AIRTIGHTNESS_SECTION_ID
from ph_composer_translation.certification_sections import CERTIFICATION_SECTION_ID, CERTIFIED
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from test_certification_phx_round_trip import _phius
from test_certification_sections import run
from test_site_phx_round_trip import convert

create_project = pytest.importorskip("PHX.from_HBJSON.create_project")

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures" / "segments" / "airtightness_extraction.json"
N50 = 2.0
ADU_Q50 = 0.6
#: House's envelope as tests/ruby/segment_airtightness_test.rb counts it: 134 m² when both House and ADU are certified
#: (24 m² shared boundary excluded), 158 m² when ADU is not certified (kept).
HOUSE_Q50 = N50 * 95.0 / 134.0
HOUSE_Q50_UNCERTIFIED_NEIGHBOUR = N50 * 95.0 / 158.0
#: Each Variant's wind exposure, honeybee-ph's number, which PHX writes as WUFI's and METr's code.
WIND = {"House": 5, "ADU": 3}


def wufi_variants(xml: str) -> dict[str, tuple[float, int]]:
    """Each WUFI XML Variant's name, q50 and wind exposure."""
    rows = {}
    for block in re.findall(r"<Variant index=\"\d+\">(.*?)</Variant>", xml, re.S):
        name = re.search(r"<Name>([^<]*)</Name>", block)
        q50 = re.search(r"<EnvelopeAirtightnessCoefficient>([^<]*)</EnvelopeAirtightnessCoefficient>", block)
        wind = re.search(r"<BuildingWindExposure>([^<]*)</BuildingWindExposure>", block)
        assert name and q50 and wind
        rows[name.group(1)] = (float(q50.group(1)), int(wind.group(1)))
    return rows


def wufi_shared_exposures(xml: str) -> dict[str, list[tuple[int, int]]]:
    """Each WUFI XML Variant's sorted (InnerAttachment, OuterAttachment) pairs with OuterAttachment in {1, -3}
    (shared cross-Segment walls plus Adiabatic north walls)."""
    rows: dict[str, list[tuple[int, int]]] = {}
    for block in re.findall(r"<Variant index=\"\d+\">(.*?)</Variant>", xml, re.S):
        name = re.search(r"<Name>([^<]*)</Name>", block)
        assert name is not None
        pairs = []
        for comp in re.findall(r"<Component index=\"\d+\">(.*?)</Component>", block, re.S):
            if "WALL" not in comp and "wall" not in comp:
                continue
            inner = re.search(r"<InnerAttachment>(-?\d+)</InnerAttachment>", comp)
            outer = re.search(r"<OuterAttachment>(-?\d+)</OuterAttachment>", comp)
            if inner and outer and int(outer.group(1)) in (1, -3):
                pairs.append((int(inner.group(1)), int(outer.group(1))))
        rows[name.group(1)] = sorted(pairs)
    return rows


def metr_variants(metr: dict[str, Any]) -> dict[str, float]:
    """Each METr Variant's name and q50."""
    return {variant["n"]: float(_phius(variant)["tightEnv50"]) for variant in metr["lVariant"]}


def metr_shared_components(metr: dict[str, Any]) -> dict[str, tuple[int, list[tuple[int, int]]]]:
    """Each METr Variant's first zone id and sorted (idIC, idEC) pairs for components with idEC in {1, -3}
    (shared cross-Segment walls plus Adiabatic north walls)."""
    rows: dict[str, tuple[int, list[tuple[int, int]]]] = {}
    for variant in metr["lVariant"]:
        building = variant["building"]
        zone_id = building["lZone"][0]["id"]
        pairs = sorted((comp["idIC"], comp["idEC"]) for comp in building["lComponent"] if comp.get("idEC") in (1, -3))
        rows[variant["n"]] = (zone_id, pairs)
    return rows


def phx_variants(result: dict[str, Any]) -> dict[str, tuple[float, float]]:
    """Each PHX Variant's q50 and n50, as the converter computed them."""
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


def test_an_n50_and_a_q50_segment_each_read_back_from_wufi_xml_and_metr_json_within_0_01() -> None:
    result = run(json.loads(FIXTURE.read_text()))
    assert result["summary"]["publishable"] is True, result["findings"]

    xml, metr = convert(result)
    wufi = wufi_variants(xml)
    metr_q50 = metr_variants(metr)
    phx = phx_variants(result)

    assert set(wufi) == set(metr_q50) == set(phx) == {"House", "ADU"}
    assert wufi["ADU"][0] == pytest.approx(ADU_Q50, abs=0.01)
    assert metr_q50["ADU"] == pytest.approx(ADU_Q50, abs=0.01)
    assert wufi["House"][0] == pytest.approx(HOUSE_Q50, abs=0.01)
    assert metr_q50["House"] == pytest.approx(HOUSE_Q50, abs=0.01)
    assert phx["House"][1] == pytest.approx(N50, abs=0.01), "PHX's n50 is the entered one"
    assert phx["House"][0] == pytest.approx(wufi["House"][0], abs=1e-9), "the file's q50 is PHX's"
    assert {name: row[1] for name, row in wufi.items()} == WIND
    # Each Variant has one (1, 1) shared wall (24 m² cross-Segment) and one (1, -3) Adiabatic north wall.
    metr_shared = metr_shared_components(metr)
    assert metr_shared == {"House": (1, [(1, -3), (1, 1)]), "ADU": (1, [(1, -3), (1, 1)])}
    assert wufi_shared_exposures(xml) == {"House": [(1, -3), (1, 1)], "ADU": [(1, -3), (1, 1)]}
    boundaries = result["ph_composer.zones.export.zones"]["shared_segment_boundaries"]
    assert len(boundaries) == 1
    assert boundaries[0]["face_count"] == 2
    assert boundaries[0]["gross_area_m2"] == pytest.approx(24.0, abs=0.001)


def test_an_uncertified_neighbour_exports_code_minus_3_in_both_variants_and_keeps_area() -> None:
    value = json.loads(FIXTURE.read_text())
    for row in value["sections"][CERTIFICATION_SECTION_ID]["records"]:
        if row["name"] == "ADU":
            row[CERTIFIED] = False
    adjusted_flow = HOUSE_Q50_UNCERTIFIED_NEIGHBOUR * ((4.0 / 50.0) ** 0.65) / 3600.0
    for row in value["sections"][AIRTIGHTNESS_SECTION_ID]["records"]:
        if row["basis"] == "n50":
            row["flow_per_exterior_area"] = adjusted_flow
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]

    xml, metr = convert(result)
    wufi = wufi_variants(xml)
    metr_q50 = metr_variants(metr)
    phx = phx_variants(result)

    assert wufi["House"][0] == pytest.approx(HOUSE_Q50_UNCERTIFIED_NEIGHBOUR, abs=0.01)
    assert metr_q50["House"] == pytest.approx(HOUSE_Q50_UNCERTIFIED_NEIGHBOUR, abs=0.01)
    assert phx["House"][1] == pytest.approx(N50, abs=0.01)
    # With ADU uncertified, every shared wall and Adiabatic north wall emits (1, -3) in both Variants.
    # PHX groups ADU's uncertified shared wall with its Adiabatic north wall (same construction and exposure).
    metr_shared = metr_shared_components(metr)
    assert metr_shared == {"House": (1, [(1, -3), (1, -3)]), "ADU": (1, [(1, -3)])}
    assert wufi_shared_exposures(xml) == {"House": [(1, -3), (1, -3)], "ADU": [(1, -3)]}


@pytest.mark.parametrize(
    ("mutator", "message"),
    [
        (lambda rows: rows[0].update(face_count=3), "reported \\(3,"),
        (lambda rows: rows[0].update(gross_area_m2=25.0), "reported \\(2, 25.0\\)"),
        (lambda rows: rows.clear(), "do not match reloaded model"),
        (lambda rows: rows.append(dict(rows[0])), "duplicate shared_segment_boundaries pair"),
    ],
)
def test_conformance_rejects_tampered_shared_segment_boundaries(mutator: Any, message: str) -> None:
    result = run(json.loads(FIXTURE.read_text()))
    tampered = json.loads(json.dumps(result))
    mutator(tampered["ph_composer.zones.export.zones"]["shared_segment_boundaries"])
    with pytest.raises(ValueError, match=message):
        check(tampered["canonical_model"], tampered, SECTIONS)
