"""PHX and METr round-trip verification for per-face `opaque_shading_factor` (ph-composer-skp#1103):
- Two adjacent coplanar exterior wall Faces sharing one Assembly, with a Window in one wall: setting one to 0.0 and
  leaving the other unset keeps them as distinct METr opaque components with `shadeC == 0.0` and `1.0`, verified by
  mapping component polygon coordinates back to source Face identifiers.
- Fractional (0.4) and explicit 1.0 behave as intended (explicit 1.0 merges with unset; 0.4 stays distinct).
- A RoofCeiling Face under a separate orphaned Shade exports its own `shadeC` while keeping the Shade component.
- Areas, U-values, and Window shading stay intact.
- Unsupported honeybee-ph or PHX runtimes refuse with affected Face identifiers and recovery guidance instead of
  silently dropping numeric zero.
Skipped without the optional `phx` group:
`uv run --frozen --group phx pytest tests/python/test_opaque_shading_phx_round_trip.py`."""

from __future__ import annotations

import json
import math
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.exporters import run_exporter
from ph_composer_translation.metr_exporter import METR
from ph_composer_translation.model_sections import FACE_SECTION_ID
from ph_composer_translation.shade_sections import SHADE_SECTION_ID
from test_certification_sections import run
from test_shade_sections import document as shade_document
from test_site_phx_round_trip import convert

pytest.importorskip("PHX.to_METr_JSON.metr_builder")

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures"
WINDOW_FIXTURE = FIXTURES / "windows" / "opaque_elements_extraction.json"
TWO_ZONES_FIXTURE = FIXTURES / "phase_one" / "two_zones_extraction.json"


def _coplanar_south_walls_document(
    left_factor: float | None,
    right_factor: float | None,
    *,
    roof_factor: float | None = None,
    include_roof_shade: bool = False,
) -> tuple[dict[str, Any], dict[str, str]]:
    """Build a synthetic extraction with two adjacent coplanar south exterior walls (sharing one Assembly)
    in two zones of one Building Segment, plus a RoofCeiling and optional overlying Shade."""
    doc: dict[str, Any] = shade_document(TWO_ZONES_FIXTURE)
    faces_section = doc["sections"][FACE_SECTION_ID]
    faces_section["version"] = 3
    records = faces_section["records"]

    # Find the two south exterior walls (y == 0 plane, Outdoors, Wall), one in each zone, sharing an assembly.
    south_walls = sorted(
        [
            row
            for row in records
            if row["face_type"] == "Wall"
            and row["boundary_condition"] == "Outdoors"
            and all(math.isclose(pt[1], 0.0, abs_tol=1e-6) for pt in row["geometry"]["loops_m"][0])
        ],
        key=lambda row: min(pt[0] for pt in row["geometry"]["loops_m"][0]),
    )
    assert len(south_walls) == 2, f"expected 2 coplanar south walls, got {len(south_walls)}"
    left_wall, right_wall = south_walls
    assert left_wall["assembly_id"] == right_wall["assembly_id"]

    if left_factor is not None:
        left_wall["opaque_shading_factor"] = left_factor
    if right_factor is not None:
        right_wall["opaque_shading_factor"] = right_factor

    roofs = sorted(
        [row for row in records if row["face_type"] == "RoofCeiling" and row["boundary_condition"] == "Outdoors"],
        key=lambda row: row["id"],
    )
    assert roofs
    roof = roofs[0]
    if roof_factor is not None:
        roof["opaque_shading_factor"] = roof_factor

    if include_roof_shade:
        roof_loop = roof["geometry"]["loops_m"][0]
        shade_loop = [[pt[0], pt[1], pt[2] + 1.5] for pt in roof_loop]
        doc["sections"][SHADE_SECTION_ID]["records"].append(
            {
                "id": "shd_ROOFSHADE001",
                "display_name": "Overlying Pitched Roof Shade",
                "boundary": shade_loop,
                "holes": [],
            }
        )

    ids = {"left": left_wall["id"], "right": right_wall["id"], "roof": roof["id"]}
    return doc, ids


def _centroid(points: list[tuple[float, float, float]]) -> tuple[float, float, float]:
    n = len(points)
    return (sum(p[0] for p in points) / n, sum(p[1] for p in points) / n, sum(p[2] for p in points) / n)


def _metr_polygons_by_id(metr: dict[str, Any]) -> dict[int, list[tuple[float, float, float]]]:
    geom = metr["lVariant"][0]["geom"]
    verts = {int(v[0]): (float(v[1]), float(v[2]), float(v[3])) for v in geom["lIDXYZ"]}
    return {int(p["id"]): [verts[int(vid)] for vid in p["idVert"]] for p in geom["lPoly"]}


def _map_faces_to_metr_components(hbjson: dict[str, Any], metr: dict[str, Any]) -> dict[str, dict[str, Any]]:
    """Map each HBJSON Face identifier to the METr opaque component owning its polygon by centroid proximity."""
    hb_centroids: dict[str, tuple[float, float, float]] = {}
    for room in hbjson["rooms"]:
        for face in room["faces"]:
            pts = [(float(pt[0]), float(pt[1]), float(pt[2])) for pt in face["geometry"]["boundary"]]
            hb_centroids[face["identifier"]] = _centroid(pts)

    polys = _metr_polygons_by_id(metr)
    components = metr["lVariant"][0]["building"]["lComponent"]
    opaque_components = [c for c in components if c.get("idIC", -1) != -1 and c.get("idAssC", -1) != -1]

    poly_to_comp: list[tuple[tuple[float, float, float], dict[str, Any]]] = []
    for comp in opaque_components:
        for pid in comp.get("idPolyC", []):
            poly_to_comp.append((_centroid(polys[int(pid)]), comp))

    mapped: dict[str, dict[str, Any]] = {}
    for face_id, target in hb_centroids.items():
        matches = [
            comp
            for center, comp in poly_to_comp
            if all(math.isclose(a, b, abs_tol=1e-3) for a, b in zip(center, target, strict=True))
        ]
        if matches:
            assert len(matches) == 1, f"Face {face_id} matched multiple METr components"
            mapped[face_id] = matches[0]
    return mapped


def test_coplanar_walls_with_zero_and_unset_stay_distinct_in_metr_with_correct_shadec() -> None:
    doc, ids = _coplanar_south_walls_document(0.0, None, roof_factor=0.4, include_roof_shade=True)
    result = run(doc)
    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)

    hbjson = json.loads(result["canonical_model"]["hbjson"])
    faces_by_id = {face["identifier"]: face for room in hbjson["rooms"] for face in room["faces"]}
    assert faces_by_id[ids["left"]]["properties"]["ph"]["opaque_shading_factor"] == 0.0
    assert "opaque_shading_factor" not in faces_by_id[ids["right"]].get("properties", {}).get("ph", {})
    assert faces_by_id[ids["roof"]]["properties"]["ph"]["opaque_shading_factor"] == 0.4

    _xml, metr = convert(result)
    mapped = _map_faces_to_metr_components(hbjson, metr)

    left_comp = mapped[ids["left"]]
    right_comp = mapped[ids["right"]]
    roof_comp = mapped[ids["roof"]]

    # Equal Assemblies with different factors stay distinct components in METr.
    assert left_comp["id"] != right_comp["id"]
    assert left_comp["idAssC"] == right_comp["idAssC"]
    assert left_comp["shadeC"] == 0.0
    assert right_comp["shadeC"] == 1.0
    assert roof_comp["shadeC"] == pytest.approx(0.4)

    # Shade component above the roof still exports cleanly.
    shades = [c for c in metr["lVariant"][0]["building"]["lComponent"] if c["idIC"] == -1]
    assert any(c["n"] == "Overlying Pitched Roof Shade" for c in shades)


def test_explicit_one_merges_with_unset_and_preserves_fractional_on_adjacent_wall() -> None:
    doc_one, ids_one = _coplanar_south_walls_document(1.0, None)
    result_one = run(doc_one)
    assert result_one["summary"]["publishable"] is True, result_one["findings"]
    check(result_one["canonical_model"], result_one, SECTIONS)
    hb_one = json.loads(result_one["canonical_model"]["hbjson"])
    _xml_one, metr_one = convert(result_one)
    mapped_one = _map_faces_to_metr_components(hb_one, metr_one)
    assert mapped_one[ids_one["left"]]["shadeC"] == 1.0
    assert mapped_one[ids_one["right"]]["shadeC"] == 1.0
    # Unset and explicit 1.0 both have effective factor 1.0 and merge into one component as PHX defines.
    assert mapped_one[ids_one["left"]]["id"] == mapped_one[ids_one["right"]]["id"]

    doc_frac, ids_frac = _coplanar_south_walls_document(0.4, 1.0)
    result_frac = run(doc_frac)
    assert result_frac["summary"]["publishable"] is True, result_frac["findings"]
    hb_frac = json.loads(result_frac["canonical_model"]["hbjson"])
    _xml_frac, metr_frac = convert(result_frac)
    mapped_frac = _map_faces_to_metr_components(hb_frac, metr_frac)
    assert mapped_frac[ids_frac["left"]]["id"] != mapped_frac[ids_frac["right"]]["id"]
    assert mapped_frac[ids_frac["left"]]["shadeC"] == pytest.approx(0.4)
    assert mapped_frac[ids_frac["right"]]["shadeC"] == 1.0


def test_host_wall_zero_shading_does_not_alter_hosted_window_shading_or_opaque_area() -> None:
    from test_window_sections import document as window_document
    from test_window_sections import result as window_result

    base_doc = window_document()
    base_res = window_result(base_doc)
    assert base_res["summary"]["publishable"] is True, base_res["findings"]
    base_out = run_exporter(METR, base_res["canonical_model"]["hbjson"], {})
    assert base_out.failure is None
    base_metr = json.loads(base_out.content)

    shaded_doc = json.loads(json.dumps(base_doc))
    faces_section = shaded_doc["sections"][FACE_SECTION_ID]
    faces_section["version"] = 3
    aperture_host_id = shaded_doc["sections"]["ph_composer.windows.export.apertures"]["records"][0]["host_face_id"]
    host_record = next(row for row in faces_section["records"] if row["id"] == aperture_host_id)
    host_record["opaque_shading_factor"] = 0.0

    shaded_res = window_result(shaded_doc)
    assert shaded_res["summary"]["publishable"] is True, shaded_res["findings"]
    check(shaded_res["canonical_model"], shaded_res, SECTIONS)
    shaded_out = run_exporter(METR, shaded_res["canonical_model"]["hbjson"], {})
    assert shaded_out.failure is None
    shaded_metr = json.loads(shaded_out.content)

    hb_shaded = json.loads(shaded_res["canonical_model"]["hbjson"])
    mapped_base = _map_faces_to_metr_components(json.loads(base_res["canonical_model"]["hbjson"]), base_metr)
    mapped_shaded = _map_faces_to_metr_components(hb_shaded, shaded_metr)

    assert mapped_shaded[aperture_host_id]["shadeC"] == 0.0
    assert mapped_shaded[aperture_host_id]["areaC"] == pytest.approx(mapped_base[aperture_host_id]["areaC"])
    assert mapped_shaded[aperture_host_id]["idAssC"] == mapped_base[aperture_host_id]["idAssC"]

    # Window components keep identical shadeC/shadeSumC and areas.
    base_windows = [c for c in base_metr["lVariant"][0]["building"]["lComponent"] if c.get("idWtC", -1) != -1]
    shaded_windows = [c for c in shaded_metr["lVariant"][0]["building"]["lComponent"] if c.get("idWtC", -1) != -1]
    assert len(base_windows) == len(shaded_windows) and len(base_windows) >= 1
    for bw, sw in zip(base_windows, shaded_windows, strict=True):
        assert sw["areaC"] == pytest.approx(bw["areaC"])
        assert sw.get("shadeC") == bw.get("shadeC")
        assert sw.get("shadeSumC") == bw.get("shadeSumC")


def test_phx_exporter_refuses_when_phx_lacks_opaque_shading_support(monkeypatch: pytest.MonkeyPatch) -> None:
    doc, ids = _coplanar_south_walls_document(0.0, None)
    result = run(doc)
    hbjson = result["canonical_model"]["hbjson"]

    create_building = pytest.importorskip("PHX.from_HBJSON.create_building")
    monkeypatch.delattr(create_building, "get_opaque_shading_factor")

    output = run_exporter(METR, hbjson, {})
    assert output.failure is not None and output.content == b""
    assert output.failure.stage == "build_project"
    assert ids["left"] in output.failure.message
    assert "PHX 2.1.116" in output.failure.message
    assert output.failure.subject == {"kind": "Face", "name": ids["left"]}


def test_phx_exporter_refuses_when_honeybee_ph_drops_opaque_shading_on_read(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    doc, ids = _coplanar_south_walls_document(0.0, None)
    result = run(doc)
    hbjson = result["canonical_model"]["hbjson"]

    reader = pytest.importorskip("PHX.from_HBJSON.read_HBJSON_file")
    original = reader.convert_hbjson_dict_to_hb_model

    def dropping_reader(data: dict[str, Any]) -> Any:
        model = original(data)
        for room in model.rooms:
            for face in room.faces:
                if face.identifier == ids["left"]:
                    face.properties.ph.opaque_shading_factor = None
        return model

    monkeypatch.setattr(reader, "convert_hbjson_dict_to_hb_model", dropping_reader)
    output = run_exporter(METR, hbjson, {})
    assert output.failure is not None and output.content == b""
    assert output.failure.stage == "read_hbjson"
    assert ids["left"] in output.failure.message
    assert "honeybee-ph 2.0.24" in output.failure.message
    assert output.failure.subject == {"kind": "Face", "name": ids["left"]}
