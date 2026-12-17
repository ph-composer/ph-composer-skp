"""The Model's project details on honeybee-ph's project team (Ruby `features/project/export.rb`, context/CONTRACTS.md,
"Project details").

The section has at most one record, the Model's, with the fields the user entered; a Model with none leaves no
record and keeps honeybee-ph's empty team. PHX writes the team to METr's and WUFI-Passive's project data. The
values are people's names and contact details, so no message, finding or result field repeats one: the result
says only which fields were written. Every field is text except the year of construction, a whole number, and
Owner = Client, which is true or not entered.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any, TypeGuard

from .contract import JSONValue, RecordError
from .sections import MODEL, Attachment, Inputs, Section

PROJECT_SECTION_ID = "ph_composer.project.export.details"
ADDRESS = ("name", "street", "city", "post_code")
CONTACT = (*ADDRESS, "telephone", "email")
#: Each party: its member of honeybee-ph's `ProjectTeam` (None for the team itself) and the fields PHX writes.
PARTIES = {
    "project": (None, ("name",)),
    "building": ("building", (*ADDRESS, "year_constructed")),
    "client": ("customer", CONTACT),
    "owner": ("owner", (*ADDRESS, "is_client")),
    "designer": ("designer", (*CONTACT, "license_number")),
}
#: The fields honeybee-ph keeps on the `ProjectTeam` itself, not on a member: each one's team attribute.
ON_TEAM = {
    "project_name": "project_name",
    "building_year_constructed": "year_constructed",
    "owner_is_client": "owner_is_client",
}
#: Each record field, such as `client_post_code`: the team member, or None for the team, and the attribute.
FIELDS = {
    f"{party}_{field}": (None, ON_TEAM[f"{party}_{field}"]) if f"{party}_{field}" in ON_TEAM else (member, field)
    for party, (member, fields) in PARTIES.items()
    for field in fields
}
Value = str | int | bool
YEAR = "building_year_constructed"
OWNER_IS_CLIENT = "owner_is_client"
#: What a field other than text must hold; the Ruby schema (`features/project/details.rb`) sets the same limits.
_RULES = {YEAR: "must be a four-digit year", OWNER_IS_CLIENT: "must be true"}


def _valid(value: object, name: str) -> TypeGuard[Value]:
    if name == YEAR:
        return isinstance(value, int) and not isinstance(value, bool) and 1000 <= value <= 9999
    if name == OWNER_IS_CLIENT:
        return value is True
    return isinstance(value, str) and bool(value)


def _target(team: Any, name: str) -> tuple[Any, str]:
    """The object that holds field `name`, the team or one of its members, and the attribute."""
    member, attribute = FIELDS[name]
    return (team if member is None else getattr(team, member)), attribute


@dataclass(frozen=True)
class ProjectDetails:
    entered: Mapping[str, Value]


class ProjectDetailsSection(Section[ProjectDetails, ProjectDetails]):
    id = PROJECT_SECTION_ID
    versions = frozenset({1})
    object_type = ProjectDetails
    attaches = Attachment(MODEL)

    def read(self, raw: Mapping[str, object]) -> ProjectDetails:
        entered: dict[str, Value] = {}
        for name, value in raw.items():
            if name == "id":
                continue
            if name not in FIELDS:
                raise RecordError("the project details hold a field the section does not know")
            if not _valid(value, name):
                raise RecordError(f"{name} {_RULES.get(name, 'must be text')}")
            entered[name] = value
        return ProjectDetails(entered)

    def translate(self, record: ProjectDetails, inputs: Inputs) -> ProjectDetails:
        return record

    def attach(self, host: Any, objects: Sequence[ProjectDetails]) -> None:
        if len(objects) != 1:
            raise RecordError("the Model has one project details record")
        team = host.properties.ph.team
        for name, value in objects[0].entered.items():
            target, attribute = _target(team, name)
            setattr(target, attribute, value)

    def result_fields(self, objects: Mapping[str, ProjectDetails]) -> Mapping[str, JSONValue]:
        return {"fields_written": [name for name in FIELDS if any(name in item.entered for item in objects.values())]}

    def conformance(self, model: Any, fields: Mapping[str, JSONValue]) -> None:
        """The reloaded team holds a value in exactly the fields the result says were written."""
        team = model.properties.ph.team
        held = [name for name in FIELDS if getattr(*_target(team, name))]
        if held != fields.get("fields_written", []):
            raise ValueError("the project team does not hold the fields that were written")
