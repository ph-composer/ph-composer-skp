"""The same extraction gives the same HBJSON, byte for byte (context/CONTRACTS.md, "The same Model gives the same
file"). Python orders a set by hash, which it seeds afresh in every process, so each extraction is translated in
fresh processes with different seeds. A comparison inside one process would miss it."""

from __future__ import annotations

import json
import os
import subprocess
import sys
from collections.abc import Iterator
from pathlib import Path
from typing import Any
from uuid import UUID

import pytest

from ph_composer_translation.stable_document import stabilize

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "tests" / "fixtures"
#: Three, since a set of two can come out in one order under two seeds.
SEEDS = ("1", "2", "3")
#: The extraction of ACCEPTANCE's reference model, and the Model with two Building Segments.
REFERENCE = "shading/extraction.json"
MIXED_USE = "segments/mixed_use_extraction.json"
#: A Zone whose Doors share constructions, with their installation thermal bridges.
OPAQUE_ELEMENTS = "windows/opaque_elements_extraction.json"
#: Extractions with no Zone, so no Model, and the example feature's, whose sections do not ship.
WITHOUT_MODEL = {"assemblies/extraction.json", "climate/extraction.json", "foundation/extraction.json"}
EXTRACTIONS = sorted(
    name
    for path in FIXTURES.rglob("*extraction.json")
    if (name := path.relative_to(FIXTURES).as_posix()) not in WITHOUT_MODEL
)

#: Reads {name: extraction} and writes {name: HBJSON}. A section the fixture predates gets no records.
TRANSLATE = """
import json, sys
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.entry import export_json
written = {}
for name, document in json.load(sys.stdin).items():
    for section in SECTIONS:
        document["sections"].setdefault(section.id, {"version": max(section.versions), "records": []})
    result = json.loads(export_json(json.dumps(document)))
    assert "canonical_model" in result, (name, result["failure"], result["findings"])
    written[name] = result["canonical_model"]["hbjson"]
json.dump(written, sys.stdout)
"""


@pytest.fixture(scope="module")
def exports() -> list[dict[str, str]]:
    """Every extraction's HBJSON from one fresh process per seed."""
    documents = json.dumps({name: json.loads((FIXTURES / name).read_text()) for name in EXTRACTIONS})
    outputs = []
    for seed in SEEDS:
        environment = {
            **os.environ,
            "PYTHONHASHSEED": seed,
            "PYTHONPATH": str(ROOT / "src" / "ph_composer" / "python"),
        }
        run = subprocess.run(
            [sys.executable, "-c", TRANSLATE], input=documents, env=environment, capture_output=True, text=True
        )
        assert run.returncode == 0, run.stderr
        outputs.append(json.loads(run.stdout))
    return outputs


def differences(first: Any, second: Any, path: str = "$") -> Iterator[str]:
    """The JSON path of each place two documents differ, in document order."""
    if isinstance(first, dict) and isinstance(second, dict) and first.keys() == second.keys():
        for key in first:
            yield from differences(first[key], second[key], f"{path}.{key}")
    elif isinstance(first, list) and isinstance(second, list) and len(first) == len(second):
        for index, pair in enumerate(zip(first, second, strict=True)):
            yield from differences(*pair, f"{path}[{index}]")
    elif first != second:
        yield path


def test_the_reference_mixed_use_and_opaque_element_extractions_are_compared() -> None:
    assert {REFERENCE, MIXED_USE, OPAQUE_ELEMENTS} <= set(EXTRACTIONS)


def test_the_opaque_element_export_holds_doors_and_their_bridges(exports: list[dict[str, str]]) -> None:
    document = json.loads(exports[0][OPAQUE_ELEMENTS])
    faces = [face for room in document["rooms"] for face in room["faces"]]
    assert sum(len(face.get("doors", [])) for face in faces) == 4
    names = [row["identifier"] for row in document["properties"]["ph"]["thermal_bridges"]]
    assert sum(name.startswith("wit_") for name in names) == 4


@pytest.mark.parametrize("name", EXTRACTIONS)
def test_fresh_processes_write_the_same_bytes(name: str, exports: list[dict[str, str]]) -> None:
    first, *others = [export[name] for export in exports]
    for seed, other in zip(SEEDS[1:], others, strict=True):
        if other != first:
            path = next(differences(json.loads(first), json.loads(other)), "the text alone")
            pytest.fail(f"{name}: hash seeds {SEEDS[0]} and {seed} differ, first at {path}")


def identifiers(value: Any) -> Iterator[str]:
    if isinstance(value, dict):
        if isinstance(value.get("identifier"), str):
            yield value["identifier"]
        for item in value.values():
            yield from identifiers(item)
    elif isinstance(value, list):
        for item in value:
            yield from identifiers(item)


def version(text: str) -> int | None:
    try:
        return UUID(text).version
    except ValueError:
        return None


def strings(value: Any) -> Iterator[str]:
    if isinstance(value, dict):
        for key, item in value.items():
            yield key
            yield from strings(item)
    elif isinstance(value, list):
        for item in value:
            yield from strings(item)
    elif isinstance(value, str):
        yield value


@pytest.mark.parametrize("name", EXTRACTIONS)
def test_no_random_identifier_is_left_anywhere_in_the_file(name: str, exports: list[dict[str, str]]) -> None:
    assert [text for text in strings(json.loads(exports[0][name])) if version(text) == 4] == []


def test_two_building_segments_share_no_identifier_inside_them(exports: list[dict[str, str]]) -> None:
    ph = json.loads(exports[0][MIXED_USE])["properties"]["ph"]
    first, second = ph["building_segments"]
    inside = [list(identifiers(item)) for item in (first, second, ph["team"])]

    assert first["identifier"] != second["identifier"]
    assert len(inside[0]) == len(inside[1]) > 20
    everything = [identifier for group in inside for identifier in group]
    assert len(set(everything)) == len(everything)


def small_document() -> dict[str, Any]:
    random = "6f112026-8104-4457-8221-b3a7033b3091"
    site = {
        "identifier": random,
        "display_name": random,
        "climate": {"identifier": random, "display_name": "Synthetic climate", "user_data": {"identifier": random}},
        "location": {"identifier": "set_by_a_section", "display_name": random},
    }
    return {
        "properties": {
            "ph": {
                "team": {"identifier": random, "display_name": random},
                "building_segments": [{"identifier": random, "display_name": "House", "site": site}],
            },
            "energy": {
                "global_construction_set": {"constructions": [], "materials": []},
                "materials": [{"identifier": "b"}, {"identifier": "a"}, {"identifier": "a", "thickness": 2}],
                "constructions": [{"identifier": "wall", "materials": ["outer", "inner", "board"]}],
                "schedules": [
                    {"identifier": "week", "day_schedules": [{"identifier": "sunday"}, {"identifier": "monday"}]}
                ],
            },
        }
    }


def test_only_identifiers_honeybee_ph_made_up_change() -> None:
    before = small_document()
    after = small_document()
    stabilize(after)
    (segment,) = after["properties"]["ph"]["building_segments"]
    (original,) = before["properties"]["ph"]["building_segments"]
    site = segment["site"]

    assert (segment["identifier"], segment["display_name"]) == (original["identifier"], "House")
    assert version(site["identifier"]) == 5 and site["display_name"] == site["identifier"]
    assert version(site["climate"]["identifier"]) == 5
    assert site["climate"]["display_name"] == "Synthetic climate"
    assert site["climate"]["user_data"] == original["site"]["climate"]["user_data"]
    assert site["location"] == original["site"]["location"]
    assert version(after["properties"]["ph"]["team"]["identifier"]) == 5


def test_collections_are_sorted_and_the_lists_inside_a_definition_are_not() -> None:
    document = small_document()
    stabilize(document)
    energy = document["properties"]["energy"]

    assert energy["materials"] == [{"identifier": "a", "thickness": 2}, {"identifier": "a"}, {"identifier": "b"}]
    assert energy["constructions"][0]["materials"] == ["outer", "inner", "board"]
    assert [day["identifier"] for day in energy["schedules"][0]["day_schedules"]] == ["sunday", "monday"]
