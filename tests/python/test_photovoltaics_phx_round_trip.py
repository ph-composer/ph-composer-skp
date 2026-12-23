"""The PHX round trip of the photovoltaic section (context/CONTRACTS.md, "Mechanical equipment"): the canonical HBJSON
of the reference model tests/ruby/mechanical_photovoltaic_export_test.rb writes, Building Segment Main with Zones A and
B, each with its Space, and Annex with Zone C and none, converted by the pinned PHX of the optional `phx` group. PHX
makes one case per Segment and reads every Room's renewable devices, with or without Spaces. Each Array reaches METr as
one Photovoltaic / RES device (`typeDev` 10) in its own Segment's case, and WUFI-Passive once by name, with its
location, on-site method and off-site kind as METr's option numbers in both (`sitePV`, `suPV` and `ouPV`;
`SelectionLocation`, `SelectionOnSiteUtilization` and `SelectionUtilization`), the one that does not apply as 1. Skipped
without the group: `uv run --group phx pytest tests/python/test_photovoltaics_phx_round_trip.py`."""

from __future__ import annotations

import json
import math
import re
from typing import Any

import pytest

from ph_composer_translation.metr_exporter import convert
from test_photovoltaic_sections import ANNEX_ROOF, document, records, run
from test_site_phx_round_trip import xml_builder

pytest.importorskip("PHX.to_METr_JSON.metr_builder")

CERTIFICATION = "ph_composer.certification.export.segments"
#: METr's photovoltaic device type and the keys each Array sets.
PHOTOVOLTAIC = 10
KEYS = ("sitePV", "suPV", "ouPV", "aSizePV", "renEnPV", "sUtilPV", "sUtilPVro")


def metr(value: dict[str, Any]) -> dict[str, Any]:
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    return dict(json.loads(convert(result["canonical_model"]["hbjson"], {}).content))


def arrays(document: dict[str, Any]) -> dict[str, dict[str, dict[str, Any]]]:
    """Each METr case's photovoltaic devices by name, with the keys an Array sets."""
    found: dict[str, dict[str, dict[str, Any]]] = {}
    for variant in document["lVariant"]:
        devices = [
            device
            for system in variant["HVAC"]["lSystem"]
            for device in system["lDevice"]
            if device["typeDev"] == PHOTOVOLTAIC
        ]
        by_name = {device["n"]: {key: device[key] for key in KEYS} for device in devices}
        assert len(by_name) == len(devices), "each Array once"
        found[variant["n"]] = by_name
    return found


def non_residential_annex(value: dict[str, Any]) -> dict[str, Any]:
    [annex] = [row for row in value["sections"][CERTIFICATION]["records"] if row["name"] == "Annex"]
    annex.update(category="non_residential", use="other")
    return value


def test_each_array_reaches_metr_once_in_its_segments_case_on_site_with_a_user_defined_factor() -> None:
    found = arrays(metr(document()))
    main, annex = found["Main"], found["Annex"]
    assert main == {
        "Carport 6 kW": {
            "sitePV": 1,
            "suPV": 1,
            "ouPV": 1,
            "aSizePV": 6.0,
            "renEnPV": 7000.0,
            "sUtilPV": 1.0,
            "sUtilPVro": 1.0,
        },
        "Roof south (8.4 kW, Sonnwerk)": {
            "sitePV": 1,
            "suPV": 1,
            "ouPV": 1,
            "aSizePV": 8.4,
            "renEnPV": 10200.0,
            "sUtilPV": 0.75,
            "sUtilPVro": 0.75,
        },
    }, "two Arrays on Room A, which has a Space"
    [(name, values)] = annex.items()
    assert (name, values["renEnPV"], values["sUtilPV"], values["sitePV"], values["suPV"]) == (
        "Annex roof",
        3000.0,
        0.5,
        1,
        1,
    ), "an Array on Room C, which has no Space"
    size = values["aSizePV"]
    assert size == "NaN" or math.isnan(size), "a blank capacity reaches METr as no array size"


def test_a_non_residential_segment_keeps_its_array() -> None:
    found = arrays(metr(non_residential_annex(document())))
    assert list(found["Annex"]) == ["Annex roof"]
    assert sorted(found["Main"]) == ["Carport 6 kW", "Roof south (8.4 kW, Sonnwerk)"]


def test_arrays_on_the_first_segment_only_leave_the_other_case_with_none() -> None:
    value = document()
    value["sections"]["ph_composer.mechanical.export.photovoltaics"]["records"] = [
        row for row in records(value) if row["id"] != ANNEX_ROOF
    ]
    found = arrays(metr(value))
    assert (sorted(found["Main"]), found["Annex"]) == (["Carport 6 kW", "Roof south (8.4 kW, Sonnwerk)"], {})


def test_wufi_passive_gets_each_array_once_with_its_size_production_and_factor() -> None:
    create_project = pytest.importorskip("PHX.from_HBJSON.create_project")
    from test_photovoltaic_sections import reloaded

    result = run(document())
    xml = xml_builder.generate_WUFI_XML_from_object(create_project.convert_hb_model_to_PhxProject(reloaded(result)))
    for name in ("Roof south (8.4 kW, Sonnwerk)", "Carport 6 kW", "Annex roof"):
        assert xml.count(f"<Name>{name}</Name>") == 1, name
    assert "<ArraySizePV>8.4</ArraySizePV>" in xml
    assert "<PhotovoltaicRenewableEnergy>10200.0</PhotovoltaicRenewableEnergy>" in xml
    assert "<OnsiteUtilization>0.75</OnsiteUtilization>" in xml


#: Each location and method as the record carries it, and the option numbers and factor METr and WUFI-Passive get:
#: location, on-site method, off-site kind, factor. A typed factor of 0.75 stays stored and exports only where it is
#: entered.
CHOICES = [
    ({"location": "on_site", "onsite_method": "entered", "offsite_kind": None}, (1, 1, 1, 0.75)),
    ({"location": "on_site", "onsite_method": "calculator", "offsite_kind": None}, (1, 2, 1, 1.0)),
    ({"location": "off_site", "onsite_method": None, "offsite_kind": "owned"}, (2, 1, 1, 1.0)),
    ({"location": "off_site", "onsite_method": None, "offsite_kind": "community"}, (2, 1, 2, 1.0)),
    ({"location": "off_site", "onsite_method": None, "offsite_kind": "virtual_ppa"}, (2, 1, 3, 1.0)),
    ({"location": "off_site", "onsite_method": None, "offsite_kind": "recs"}, (2, 1, 4, 1.0)),
]
WUFI_KEYS = ("SelectionLocation", "SelectionOnSiteUtilization", "SelectionUtilization", "OnsiteUtilization")


def chosen(choice: dict[str, Any], factor: float) -> dict[str, Any]:
    """The reference with Roof south set to `choice` and the factor the Ruby plan gives it."""
    value = document()
    [roof] = [row for row in records(value) if row["display_name"] == "Roof south (8.4 kW, Sonnwerk)"]
    roof.update(choice, utilization_factor=factor)
    return value


def wufi_device(xml: str, name: str) -> tuple[float, ...]:
    """A WUFI-Passive device's four choices and factor, read from its block."""
    block = xml[xml.index(f"<Name>{name}</Name>") :]
    block = block[: block.index("</Device>")]
    found = []
    for key in WUFI_KEYS:
        match = re.search(f"<{key}>(.*?)</{key}>", block)
        assert match, key
        found.append(float(match[1]))
    return tuple(found)


@pytest.mark.parametrize(("choice", "expected"), CHOICES)
def test_each_location_and_method_reaches_metr_and_wufi_passive(
    choice: dict[str, Any], expected: tuple[int, int, int, float]
) -> None:
    create_project = pytest.importorskip("PHX.from_HBJSON.create_project")
    from test_photovoltaic_sections import reloaded

    value = chosen(choice, expected[3])
    roof = arrays(metr(value))["Main"]["Roof south (8.4 kW, Sonnwerk)"]
    assert (roof["sitePV"], roof["suPV"], roof["ouPV"], roof["sUtilPV"]) == expected
    assert (roof["aSizePV"], roof["renEnPV"], roof["sUtilPVro"]) == (8.4, 10200.0, expected[3])
    result = run(value)
    xml = xml_builder.generate_WUFI_XML_from_object(create_project.convert_hb_model_to_PhxProject(reloaded(result)))
    assert wufi_device(xml, "Roof south (8.4 kW, Sonnwerk)") == expected
