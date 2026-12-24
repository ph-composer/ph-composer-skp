"""Each service section indexes its Room systems once, even when several records name unserved equipment."""

from __future__ import annotations

import copy
import json
from pathlib import Path
from typing import Any

import pytest

from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.coordinator import translate
from ph_composer_translation.ducting_sections import DUCTING_SECTION_ID, VENTILATION, TranslatedDucting
from ph_composer_translation.piping_sections import HOT_WATER, PIPING_SECTION_ID, TranslatedPiping
from ph_composer_translation.sections import Inputs, Requirement


@pytest.mark.parametrize(
    ("fixture", "section", "field", "requirement"),
    [
        ("ducting", DUCTING_SECTION_ID, "ventilator_id", VENTILATION),
        ("piping", PIPING_SECTION_ID, "system_id", HOT_WATER),
    ],
)
def test_one_system_scan_per_export(
    fixture: str, section: str, field: str, requirement: Requirement[Any], monkeypatch: pytest.MonkeyPatch
) -> None:
    document = json.loads((Path(__file__).parents[1] / "fixtures" / fixture / "extraction.json").read_text())
    records = document["sections"][section]["records"]
    unserved = copy.deepcopy(records[0])
    unserved["id"] = unserved[field] = unserved[field][:-1] + "9"
    records.append(unserved)
    scans = 0
    original = Inputs.all

    def counted(inputs: Inputs, requested: Requirement[Any]) -> tuple[Any, ...]:
        nonlocal scans
        if requested == requirement:
            scans += 1
        return original(inputs, requested)

    monkeypatch.setattr(Inputs, "all", counted)
    for expected in (1, 2):
        objects = translate(document, SECTIONS).results[section].objects
        assert set(objects) == {record["id"] for record in records}
        unused = objects[unserved["id"]]
        assert isinstance(unused, TranslatedDucting | TranslatedPiping)
        assert unused.systems == ()
        assert scans == expected
