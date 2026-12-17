"""The Model's project details on honeybee-ph's project team (Ruby `features/project/export.rb`, context/CONTRACTS.md,
"Project details").

The section has at most one record, the Model's, with the fields the user entered; a Model with none leaves no
record and keeps honeybee-ph's empty team. PHX writes the team to METr's and WUFI-Passive's project data. The
values are people's names and contact details, so no message, finding or result field repeats one: the result
says only which fields were written.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

from .contract import JSONValue, RecordError
from .sections import MODEL, Attachment, Inputs, Section

PROJECT_SECTION_ID = "ph_composer.project.export.details"
ADDRESS = ("name", "street", "city", "post_code")
CONTACT = (*ADDRESS, "telephone", "email")
#: Each party: its member of honeybee-ph's `ProjectTeam` and the fields PHX writes for that member.
PARTIES = {
    "building": ("building", ADDRESS),
    "client": ("customer", CONTACT),
    "owner": ("owner", ADDRESS),
    "designer": ("designer", CONTACT),
}
#: Each record field, such as `client_post_code`: the team member and the member's attribute.
FIELDS = {
    f"{party}_{attribute}": (member, attribute)
    for party, (member, attributes) in PARTIES.items()
    for attribute in attributes
}


@dataclass(frozen=True)
class ProjectDetails:
    entered: Mapping[str, str]


class ProjectDetailsSection(Section[ProjectDetails, ProjectDetails]):
    id = PROJECT_SECTION_ID
    versions = frozenset({1})
    object_type = ProjectDetails
    attaches = Attachment(MODEL)

    def read(self, raw: Mapping[str, object]) -> ProjectDetails:
        entered: dict[str, str] = {}
        for name, value in raw.items():
            if name == "id":
                continue
            if name not in FIELDS:
                raise RecordError("the project details hold a field the section does not know")
            if not isinstance(value, str) or not value:
                raise RecordError(f"{name} must be text")
            entered[name] = value
        return ProjectDetails(entered)

    def translate(self, record: ProjectDetails, inputs: Inputs) -> ProjectDetails:
        return record

    def attach(self, host: Any, objects: Sequence[ProjectDetails]) -> None:
        if len(objects) != 1:
            raise RecordError("the Model has one project details record")
        team = host.properties.ph.team
        for name, value in objects[0].entered.items():
            member, attribute = FIELDS[name]
            setattr(getattr(team, member), attribute, value)

    def result_fields(self, objects: Mapping[str, ProjectDetails]) -> Mapping[str, JSONValue]:
        return {"fields_written": [name for name in FIELDS if any(name in item.entered for item in objects.values())]}

    def conformance(self, model: Any, fields: Mapping[str, JSONValue]) -> None:
        """The reloaded team holds a value in exactly the fields the result says were written."""
        team = model.properties.ph.team
        held = [name for name, (member, attribute) in FIELDS.items() if getattr(getattr(team, member), attribute)]
        if held != fields.get("fields_written", []):
            raise ValueError("the project team does not hold the fields that were written")
