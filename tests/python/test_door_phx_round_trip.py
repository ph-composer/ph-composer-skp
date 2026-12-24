"""A Window Type's opaque elements through the pinned PHX to METr JSON and WUFI-Passive XML: each takes its area out
of its host, with its own U-value and the exterior door flag, and its installation psi-values are thermal bridges.
Skipped without the optional `phx` group:
`uv run --frozen --group phx pytest tests/python/test_door_phx_round_trip.py`."""

from __future__ import annotations

import json
from collections import defaultdict
from typing import Any
from xml.etree import ElementTree

import pytest

from ph_composer_translation.door_sections import DOOR_SECTION_ID, OPAQUE_INSTALL_SECTION_ID
from ph_composer_translation.metr_exporter import convert
from ph_composer_translation.window_sections import APERTURE_SECTION_ID
from ph_composer_translation.wufi_exporter import convert as convert_wufi
from test_door_sections import document, run
from test_wufi_exporter_phx_round_trip import number, wufi_areas

pytest.importorskip("PHX.to_METr_JSON.metr_builder")

#: 2 x (10 + 8) x 3 m, the four Walls together.
WALLS_M2 = 108.0
ROOF_M2 = 80.0


def exported(value: dict[str, Any]) -> tuple[dict[str, Any], dict[str, Any]]:
    result = run(value)
    assert result["summary"]["publishable"] is True, result["findings"]
    output = convert(result["canonical_model"]["hbjson"], {})
    [variant] = json.loads(output.content)["lVariant"]
    return result, variant["building"]


def opaque_areas(building: dict[str, Any]) -> dict[tuple[bool, float], float]:
    """METr's component area by exterior door flag and U-value without films. PHX may join or split components. The
    fixture's Walls, roof and floor share one Assembly."""
    areas: dict[tuple[bool, float], float] = defaultdict(float)
    for row in building["lComponent"]:
        if not row["n"].startswith("Window"):
            areas[(row["eDoorC"], round(row["Uph"], 4))] += row["areaC"]
    return dict(areas)


def test_one_door_takes_its_area_out_of_the_wall_and_a_sleeve_is_no_exterior_door() -> None:
    value = document()
    value["sections"][APERTURE_SECTION_ID]["records"] = []
    everything = value["sections"][DOOR_SECTION_ID]["records"]
    [door] = [row for row in everything if row["is_exterior_door"]]
    door["polygon_m"] = [[1, 0, 0.1], [2, 0, 0.1], [2, 0, 2.1], [1, 0, 2.1]]
    u = round(1 / (1 / 1.2 - 0.17), 4)

    for flag in (True, False):
        door["is_exterior_door"] = flag
        value["sections"][DOOR_SECTION_ID]["records"] = [door]
        _, building = exported(value)
        areas = opaque_areas(building)
        assert areas.pop((flag, u)) == pytest.approx(2.0)
        assert [flagged for flagged, _ in areas] == [False], "the Assembly's own components"
        walls = [row["areaC"] for row in building["lComponent"] if row["n"].startswith("WALL")]
        assert sorted(walls) == pytest.approx([2.0, WALLS_M2 - 2])


def test_every_element_reaches_metr_beside_the_window_and_the_envelope_keeps_its_area() -> None:
    _, building = exported(document())
    areas = opaque_areas(building)

    door, sleeve, panel = (
        (True, round(1 / (1 / 1.2 - 0.17), 4)),
        (False, round(1 / (1 / 2.839 - 0.17), 4)),
        (False, round(1 / (1 / 1.2 - 0.14), 4)),
    )
    assert areas[door] == pytest.approx(2.0, abs=1e-5)
    assert areas[sleeve] == pytest.approx(1.0), "two sleeves of 0.5 m2"
    assert areas[panel] == pytest.approx(1.0)
    [window] = [row for row in building["lComponent"] if row["n"].startswith("Window")]
    assert window["areaC"] == pytest.approx(1.0)
    assert sum(row["areaC"] for row in building["lComponent"]) == pytest.approx(WALLS_M2 + 2 * ROOF_M2, abs=1e-5)


def test_the_installs_reach_metr_beside_the_parapet_with_their_heat_loss() -> None:
    result, building = exported(document())
    rows = [row for zone in building["lZone"] for row in zone["lTbZ"]]

    loss = {row["n"]: row["lengthTbZ"] * row["psiTbZ"] for row in rows}
    installs = {
        row["display_name"]: row["heat_loss_w_k"] for row in result[OPAQUE_INSTALL_SECTION_ID]["opaque_install_runs"]
    }
    assert len(rows) == len(installs) + 1
    assert loss == pytest.approx({"Parapet 1": 0.5, **installs})


def test_the_wufi_passive_file_holds_the_same_doors_and_bridges() -> None:
    """A door is its own component there too, and its polygon is inside the Wall's, which takes its area out."""
    result = run(document())
    output = convert_wufi(result["canonical_model"]["hbjson"], {})
    [variant] = ElementTree.fromstring(output.content).iterfind("Variants/Variant")

    areas: dict[str, float] = defaultdict(float)
    for (name, _, _), area in wufi_areas(variant).items():
        areas[name] += area
    assembly = "Two wool thicknesses"
    assert areas == pytest.approx(
        {
            "WALL [Opaque element, U 1.2 W/m2K, Wall]": 2,
            "WALL [Opaque element, U 2.839 W/m2K, Wall]": 1,
            "ROOF_CEILING [Opaque element, U 1.2 W/m2K, RoofCeiling]": 1,
            "Window": 1,
            f"WALL [{assembly}]": WALLS_M2 - 4,
            f"ROOF_CEILING [{assembly}]": ROOF_M2 - 1,
            f"FLOOR [{assembly}]": ROOF_M2,
        },
        abs=1e-5,
    )
    marked = [row.findtext("Name") for row in variant.iter("Component") if row.findtext("ExteriorDoor") == "true"]
    assert marked == ["WALL [Opaque element, U 1.2 W/m2K, Wall]"], "the door, not the sleeves or the panel"

    loss = {
        row.findtext("Name"): number(row, "Length") * number(row, "PsiValue") for row in variant.iter("ThermalBridge")
    }
    installs = result[OPAQUE_INSTALL_SECTION_ID]["opaque_install_runs"]
    assert loss == pytest.approx({"Parapet 1": 0.5, **{row["display_name"]: row["heat_loss_w_k"] for row in installs}})
