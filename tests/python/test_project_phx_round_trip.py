"""The PHX round trip of the project details (context/CONTRACTS.md, "Project details"): every field PH-Composer
stores reaches METr's `projD` and WUFI-Passive's `ProjectData` through the pinned PHX of the optional `phx` group.
Skipped without the group: `uv run --group phx pytest tests/python/test_project_phx_round_trip.py`."""

from __future__ import annotations

import json
from xml.etree import ElementTree

import pytest

from ph_composer_translation.project_sections import FIELDS
from test_project_sections import DETAILS, project_document, run

pytest.importorskip("PHX.from_HBJSON.create_project")

from test_site_phx_round_trip import convert

#: Each field's key in METr's `projD` and its element in WUFI-Passive's `ProjectData`.
TARGETS = {
    "building_name": ("bN", "Building_Name"),
    "building_street": ("bStr", "Building_Street"),
    "building_city": ("bLoc", "Building_Locality"),
    "building_post_code": ("bPostC", "Building_PostalCode"),
    "client_name": ("cN", "Customer_Name"),
    "client_street": ("cStr", "Customer_Street"),
    "client_city": ("cLoc", "Customer_Locality"),
    "client_post_code": ("cPostC", "Customer_PostalCode"),
    "client_telephone": ("cTel", "Customer_Tel"),
    "client_email": ("cEmail", "Customer_Email"),
    "owner_name": ("oN", "Owner_Name"),
    "owner_street": ("oStreet", "Owner_Street"),
    "owner_city": ("oLoc", "Owner_Locality"),
    "owner_post_code": ("oPostC", "Owner_PostalCode"),
    "designer_name": ("rN", "Responsible_Name"),
    "designer_street": ("rStr", "Responsible_Street"),
    "designer_city": ("rLoc", "Responsible_Locality"),
    "designer_post_code": ("rPostC", "Responsible_PostalCode"),
    "designer_telephone": ("rTel", "Responsible_Tel"),
    "designer_email": ("rEmail", "Responsible_Email"),
}


def test_every_field_reaches_metr_and_wufi_passive() -> None:
    assert set(TARGETS) == set(FIELDS)

    xml, metr = convert(run(project_document(**DETAILS)))

    data = ElementTree.fromstring(xml).find("ProjectData")
    assert data is not None
    for name, (key, tag) in TARGETS.items():
        assert metr["projD"][key] == DETAILS[name], name
        assert data.findtext(tag) == DETAILS[name], name


def test_a_model_with_no_details_leaves_them_blank() -> None:
    xml, metr = convert(run(project_document()))

    data = ElementTree.fromstring(xml).find("ProjectData")
    assert data is not None
    for key, tag in TARGETS.values():
        assert metr["projD"][key] == "" and not data.findtext(tag)


def test_what_phx_does_not_carry_is_why_there_is_no_field_for_it() -> None:
    """The project name, the designer's license number, the year of construction and "Owner = Client". When one of
    these fails, PHX or honeybee-ph has started to carry it and PH-Composer can offer the field."""
    result = run(project_document(designer_name="Zzyzx"))
    hbjson = json.loads(result["canonical_model"]["hbjson"])
    team = hbjson["properties"]["ph"]["team"]
    assert not {"year_constructed", "owner_is_client"} & set(team), "honeybee-ph does not write them"
    hbjson["display_name"] = "Zzyzx project"
    team["designer"]["license_number"] = "Zzyzx license"

    xml, metr = convert({"canonical_model": {"hbjson": json.dumps(hbjson)}})

    assert metr["projD"]["rN"] == "Zzyzx"
    # `pN` is the project name in a file METr saves.
    assert (metr["projD"]["rLic"], "pN" in metr["projD"]) == ("", False)
    for text in ("Zzyzx license", "Zzyzx project"):
        assert text not in xml and text not in json.dumps(metr)
