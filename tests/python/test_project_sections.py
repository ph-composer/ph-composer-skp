"""The project details section (context/CONTRACTS.md, "Project details") on the two-Zone reference model: the fields
entered reach honeybee-ph's project team in the canonical HBJSON, and the result names the fields and no value."""

from __future__ import annotations

import json
from typing import Any

import pytest

from ph_composer_translation import stack
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.conformance import check
from ph_composer_translation.project_sections import FIELDS, OWNER_IS_CLIENT, PROJECT_SECTION_ID, YEAR
from test_site_sections import FIXTURES, document, run

#: One invented value per field: each text with a character XML escapes and one outside ASCII, a year, and true.
DETAILS: dict[str, object] = {name: f"Zzyzx {name} & Žofie" for name in FIELDS} | {YEAR: 1931, OWNER_IS_CLIENT: True}


def test_the_fields_are_the_ones_ruby_stores() -> None:
    stored = json.loads((FIXTURES / "project" / "fields.json").read_text())
    assert list(FIELDS) == stored["fields"]


def project_document(**details: object) -> dict[str, Any]:
    value = document()
    records = [{"id": "Project", **details}] if details else []
    value["sections"][PROJECT_SECTION_ID] = {"version": 1, "records": records}
    return value


def team(result: dict[str, Any]) -> dict[str, Any]:
    hbjson = json.loads(result["canonical_model"]["hbjson"])
    return hbjson["properties"]["ph"]["team"]


def test_each_field_reaches_its_team_member_and_the_result_names_no_value() -> None:
    result = run(project_document(**DETAILS))

    written = team(result)
    for name, (member, attribute) in FIELDS.items():
        assert (written if member is None else written[member])[attribute] == DETAILS[name], name
    check(result["canonical_model"], result, SECTIONS)
    assert result[PROJECT_SECTION_ID] == {"fields_written": list(FIELDS)}
    outside = {key: value for key, value in result.items() if key != "canonical_model"}
    assert "Zzyzx" not in json.dumps(outside)


def test_a_model_with_no_details_keeps_the_empty_team() -> None:
    result = run(project_document())

    untouched = stack.load("honeybee_ph.team").ProjectTeamMember().to_dict()
    blank = {key: untouched[key] for key in ("name", "street", "city", "post_code", "telephone", "email")}
    for member in ("building", "customer", "owner", "designer"):
        assert {key: team(result)[member][key] for key in blank} == blank
    assert (team(result)["project_name"], team(result)["year_constructed"], team(result)["owner_is_client"]) == (
        None,
        0,
        False,
    )
    assert result[PROJECT_SECTION_ID] == {"fields_written": []}
    check(result["canonical_model"], result, SECTIONS)


@pytest.mark.parametrize(
    "details",
    [
        {"client_name": 12},
        {"client_name": ""},
        {"Zzyzx": "Zzyzx"},
        {YEAR: "Zzyzx"},
        {YEAR: True},
        {OWNER_IS_CLIENT: "Zzyzx"},
        {OWNER_IS_CLIENT: False},
    ],
)
def test_a_field_the_section_cannot_read_is_refused_without_repeating_it(details: dict[str, object]) -> None:
    result = run(project_document(**details))

    (finding,) = [row for row in result["findings"] if row["section"] == PROJECT_SECTION_ID]
    assert finding["blocks_export"] and "Zzyzx" not in json.dumps(finding)


def test_conformance_refuses_a_model_that_lost_a_field() -> None:
    result = run(project_document(client_name="Zzyzx"))
    result[PROJECT_SECTION_ID]["fields_written"].append("owner_name")

    with pytest.raises(ValueError, match="project team") as raised:
        check(result["canonical_model"], result, SECTIONS)
    assert "Zzyzx" not in str(raised.value)
