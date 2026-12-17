"""The PHX round trip of the project details (context/CONTRACTS.md, "Project details"): every field PH-Composer
stores reaches METr's `projD` and WUFI-Passive's `ProjectData` through the pinned PHX of the optional `phx` group.
Skipped without the group: `uv run --group phx pytest tests/python/test_project_phx_round_trip.py`."""

from __future__ import annotations

from xml.etree import ElementTree

import pytest

from ph_composer_translation.project_sections import FIELDS
from test_project_sections import DETAILS, project_document, run

pytest.importorskip("PHX.from_HBJSON.create_project")

from test_site_phx_round_trip import convert

#: Each field's key in METr's `projD` and its element in WUFI-Passive's `ProjectData`, which has no project name.
TARGETS = {
    "project_name": ("pN", None),
    "building_name": ("bN", "Building_Name"),
    "building_street": ("bStr", "Building_Street"),
    "building_city": ("bLoc", "Building_Locality"),
    "building_post_code": ("bPostC", "Building_PostalCode"),
    "building_year_constructed": ("bYCon", "Year_Construction"),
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
    "owner_is_client": ("oIsC", "OwnerIsClient"),
    "designer_name": ("rN", "Responsible_Name"),
    "designer_street": ("rStr", "Responsible_Street"),
    "designer_city": ("rLoc", "Responsible_Locality"),
    "designer_post_code": ("rPostC", "Responsible_PostalCode"),
    "designer_telephone": ("rTel", "Responsible_Tel"),
    "designer_email": ("rEmail", "Responsible_Email"),
    "designer_license_number": ("rLic", "Responsible_LicenseNr"),
}
#: How METr and WUFI-Passive write the two fields that are not text.
AS_WRITTEN = {"building_year_constructed": ("1931", "1931"), "owner_is_client": (True, "true")}


def test_every_field_reaches_metr_and_wufi_passive() -> None:
    assert set(TARGETS) == set(FIELDS)

    xml, metr = convert(run(project_document(**DETAILS)))

    data = ElementTree.fromstring(xml).find("ProjectData")
    assert data is not None
    for name, (key, tag) in TARGETS.items():
        in_metr, in_wufi = AS_WRITTEN.get(name, (DETAILS[name], DETAILS[name]))
        assert metr["projD"][key] == in_metr, name
        assert tag is None or data.findtext(tag) == in_wufi, name


def test_metr_gets_the_project_name_year_owner_is_client_and_license_number() -> None:
    entered = {
        "project_name": "Example Project",
        "building_year_constructed": 1931,
        "owner_is_client": True,
        "designer_license_number": "PE-0000",
    }

    _, metr = convert(run(project_document(**entered)))

    assert {key: metr["projD"][key] for key in ("pN", "bYCon", "oIsC", "rLic")} == {
        "pN": "Example Project",
        "bYCon": "1931",
        "oIsC": True,
        "rLic": "PE-0000",
    }


def test_a_model_with_no_details_leaves_them_blank() -> None:
    """METr then shows its own project name, Project; the year and Owner = Client keep their defaults."""
    xml, metr = convert(run(project_document()))

    data = ElementTree.fromstring(xml).find("ProjectData")
    assert data is not None
    assert "pN" not in metr["projD"]
    for name, (key, tag) in TARGETS.items():
        if name in AS_WRITTEN or tag is None:
            continue
        assert metr["projD"][key] == "" and not data.findtext(tag), name
    assert (metr["projD"]["bYCon"], metr["projD"]["oIsC"]) == ("0", False)
    assert (data.findtext("Year_Construction"), data.findtext("OwnerIsClient")) == ("0", "false")
