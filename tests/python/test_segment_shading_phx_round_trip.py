"""The PHX round trip and conformance checks for inter-Building-Segment shading:
the two-Segment extraction tests/ruby/segment_airtightness_test.rb writes (House and ADU, touching along one shared
wall, with Ground floors, Adiabatic north walls, and Outdoors walls/roofs) converts through the pinned PHX of
the optional `phx` group with zero duplicate orphaned_shades in HBJSON, mutual `<OtherSegment> Shading`
components in WUFI XML and METr JSON, and strict `segment_shading` conformance checks. A single-Segment
extraction emits `segment_shading == []` and zero inter-Segment shading components.
Skipped without the group:
`uv run --frozen --group phx pytest tests/python/test_segment_shading_phx_round_trip.py`."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.model_sections import ZONE_SECTION_ID
from test_certification_sections import run
from test_shade_sections import document as shade_document
from test_shade_sections import reloaded
from test_site_phx_round_trip import convert

pytest.importorskip("PHX.from_HBJSON.create_project")

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures"
TWO_SEGMENT_FIXTURE = FIXTURES / "segments" / "airtightness_extraction.json"
SINGLE_SEGMENT_FIXTURE = FIXTURES / "phase_one" / "two_zones_extraction.json"


def _wufi_shades(xml: str) -> dict[str, list[dict[str, Any]]]:
    rows: dict[str, list[dict[str, Any]]] = {}
    for block in re.findall(r"<Variant index=\"\d+\">(.*?)</Variant>", xml, re.S):
        name = re.search(r"<Name>([^<]*)</Name>", block)
        assert name is not None
        shades = []
        for comp in re.findall(r"<Component index=\"\d+\">(.*?)</Component>", block, re.S):
            inner = re.search(r"<InnerAttachment>(-?\d+)</InnerAttachment>", comp)
            if inner and int(inner.group(1)) == -1:
                cname = re.search(r"<Name>([^<]*)</Name>", comp)
                outer = re.search(r"<OuterAttachment>(-?\d+)</OuterAttachment>", comp)
                ass = re.search(r"<IdentNrAssembly>(-?\d+)</IdentNrAssembly>", comp)
                assert cname and outer and ass
                shades.append(
                    {
                        "name": cname.group(1),
                        "inner": int(inner.group(1)),
                        "outer": int(outer.group(1)),
                        "assembly": int(ass.group(1)),
                    }
                )
        rows[name.group(1)] = shades
    return rows


def _metr_shades(metr: dict[str, Any]) -> dict[str, list[dict[str, Any]]]:
    return {
        variant["n"]: [
            {
                "name": comp["n"],
                "inner": comp["idIC"],
                "outer": comp["idEC"],
                "assembly": comp["idAssC"],
                "area": comp["areaC"],
            }
            for comp in variant["building"]["lComponent"]
            if comp["idIC"] == -1
        ]
        for variant in metr["lVariant"]
    }


def test_two_segment_export_adds_mutual_inter_segment_shading_without_orphaned_shades() -> None:
    result = run(json.loads(TWO_SEGMENT_FIXTURE.read_text()))
    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)

    model = reloaded(result)
    assert len(model.orphaned_shades) == 0

    seg_rows = result[ZONE_SECTION_ID]["segment_shading"]
    by_name = {row["name"]: row for row in seg_rows}
    assert sorted(by_name) == ["ADU", "House"]
    expected = {
        row["name"]: (
            sum(1 for f in rm_faces if f.boundary_condition.name == "Outdoors" and str(f.type) != "AirBoundary"),
            sum(f.area for f in rm_faces if f.boundary_condition.name == "Outdoors" and str(f.type) != "AirBoundary"),
        )
        for row in seg_rows
        for rm_faces in [
            [
                f
                for r in model.rooms
                if r.properties.ph.ph_bldg_segment.identifier == row["export_identifier"]
                for f in r.faces
            ]
        ]
    }
    for seg_name, row in by_name.items():
        exp_count, exp_area = expected[seg_name]
        assert row["shade_component_name"] == f"{seg_name} Shading"
        assert row["face_count"] == exp_count
        assert row["face_count"] > 0
        assert row["gross_area_m2"] == pytest.approx(exp_area, abs=0.001)

    xml, metr = convert(result)
    assert _wufi_shades(xml) == {
        "House": [{"name": "ADU Shading", "inner": -1, "outer": -1, "assembly": -1}],
        "ADU": [{"name": "House Shading", "inner": -1, "outer": -1, "assembly": -1}],
    }
    assert _metr_shades(metr) == {
        "House": [
            {
                "name": "ADU Shading",
                "inner": -1,
                "outer": -1,
                "assembly": -1,
                "area": pytest.approx(expected["ADU"][1], abs=0.001),
            }
        ],
        "ADU": [
            {
                "name": "House Shading",
                "inner": -1,
                "outer": -1,
                "assembly": -1,
                "area": pytest.approx(expected["House"][1], abs=0.001),
            }
        ],
    }

    # Verify Ruby Export::Report.render passes Export::Privacy and renders Shading between Building Segments.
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
        'html = PhComposer::Export::Report.render(result, :display_units => "SI"); '
        "puts html"
    )
    proc = subprocess.run(
        [ruby_bin, "-Itests", "-e", ruby_script],
        input=json.dumps(result),
        text=True,
        capture_output=True,
        cwd=repo_root,
        check=True,
    )
    assert "<h3>Shading between Building Segments</h3>" in proc.stdout
    assert "<td>House</td><td>ADU</td><td>ADU Shading</td>" in proc.stdout
    assert "<td>ADU</td><td>House</td><td>House Shading</td>" in proc.stdout


def test_single_segment_export_leaves_segment_shading_empty() -> None:
    result = run(shade_document(SINGLE_SEGMENT_FIXTURE))
    assert result["summary"]["publishable"] is True
    assert result[ZONE_SECTION_ID]["segment_shading"] == []
    check(result["canonical_model"], result, SECTIONS)

    xml, metr = convert(result)
    assert _wufi_shades(xml) == {next(iter(_wufi_shades(xml))): []}
    assert all(shades == [] for shades in _metr_shades(metr).values())


@pytest.mark.parametrize(
    ("mutator", "message"),
    [
        (lambda rows: rows[0].update(face_count=rows[0]["face_count"] + 1), "reported \\("),
        (lambda rows: rows[0].update(gross_area_m2=rows[0]["gross_area_m2"] + 1.0), "reported \\("),
        (lambda rows: rows[0].update(shade_component_name="Wrong"), "shade_component_name reported"),
        (lambda rows: rows[0].update(name="Wrong"), "name reported"),
        (lambda rows: rows.pop(), "do not match reloaded model"),
        (lambda rows: rows.append(dict(rows[0])), "duplicate segment_shading export_identifier"),
        (lambda rows: rows[0].update(face_count=True), "face_count must be an integer"),
    ],
)
def test_conformance_rejects_tampered_segment_shading(mutator: Any, message: str) -> None:
    result = run(json.loads(TWO_SEGMENT_FIXTURE.read_text()))
    tampered = json.loads(json.dumps(result))
    mutator(tampered[ZONE_SECTION_ID]["segment_shading"])
    with pytest.raises(ValueError, match=message):
        check(tampered["canonical_model"], tampered, SECTIONS)


def test_conformance_rejects_non_empty_segment_shading_on_single_segment_model() -> None:
    result = run(shade_document(SINGLE_SEGMENT_FIXTURE))
    tampered = json.loads(json.dumps(result))
    tampered[ZONE_SECTION_ID]["segment_shading"] = [
        {
            "export_identifier": "bseg_1",
            "name": "Only",
            "shade_component_name": "Only Shading",
            "face_count": 5,
            "gross_area_m2": 80.0,
        }
    ]
    with pytest.raises(ValueError, match="do not match reloaded model"):
        check(tampered["canonical_model"], tampered, SECTIONS)
