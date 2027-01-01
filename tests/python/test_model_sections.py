from __future__ import annotations

import copy
import json
from pathlib import Path
from types import SimpleNamespace
from typing import Any, cast

import pytest

from ph_composer_translation import stack
from ph_composer_translation.airtightness_sections import AirtightnessSection
from ph_composer_translation.certification_sections import CertificationSection
from ph_composer_translation.composition import SECTIONS
from ph_composer_translation.constructions import ConstructionSection, TranslatedConstruction
from ph_composer_translation.contract import RecordError
from ph_composer_translation.coordinator import translate
from ph_composer_translation.door_sections import DoorSection, OpaqueInstallSection
from ph_composer_translation.ducting_sections import DuctingSection
from ph_composer_translation.foundation_sections import FoundationSection
from ph_composer_translation.material_sources import MaterialSourcesSection
from ph_composer_translation.mechanical_sections import (
    ElectricHeaterSection,
    FanSection,
    HeatPumpSection,
    HotWaterSection,
    PhotovoltaicSection,
    PumpSection,
    VentilationSection,
)
from ph_composer_translation.mechanical_segment_sections import MechanicalSegmentSection
from ph_composer_translation.model_metadata import ModelMetadataSection
from ph_composer_translation.model_sections import FaceSection, ZoneSection
from ph_composer_translation.piping_sections import PipingSection
from ph_composer_translation.project_sections import ProjectDetailsSection
from ph_composer_translation.sections import Inputs
from ph_composer_translation.shade_sections import ShadeSection
from ph_composer_translation.site_sections import SiteSection
from ph_composer_translation.space_sections import SpaceSection
from ph_composer_translation.thermal_bridge_sections import ThermalBridgeSection
from ph_composer_translation.window_sections import ApertureSection, WindowConstructionSection
from program_free import program_sections, without_programs, without_segments, without_windows

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / "tests" / "fixtures" / "phase_one" / "two_zones_extraction.json"


def load_fixture() -> dict[str, Any]:
    return without_segments(load_full_fixture())


def load_full_fixture() -> dict[str, Any]:
    value = json.loads(FIXTURE.read_text())
    return without_programs(without_windows(value))


def test_normal_composition_uses_only_authored_constructions() -> None:
    result = translate(load_full_fixture(), SECTIONS).to_document()
    assert result["state"] == "complete"
    assert result["summary"] == {"objects": 18, "unavailable": 0, "findings": 0, "publishable": True}
    assert "canonical_model" in result


class FakeFace:
    def __init__(self, identifier: str, geometry: object, face_type: object, boundary: object) -> None:
        self.identifier = identifier
        self.geometry = geometry
        self.apertures: list[Any] = []
        self.type = face_type
        self.boundary_condition = boundary
        self.parent: FakeRoom | None = None
        self.properties = SimpleNamespace(energy=SimpleNamespace(construction=None))

    def set_adjacency(self, other: FakeFace) -> None:
        self.boundary_condition = SimpleNamespace(name="Surface", target=other.identifier)
        other.boundary_condition = SimpleNamespace(name="Surface", target=self.identifier)


class FakeSegment:
    """A `BldgSegment` as the Zones and Site sections use one: copied, changed, then shared read-only."""

    def __init__(self) -> None:
        self.identifier = ""
        self.display_name = ""
        self.site = SimpleNamespace(climate=SimpleNamespace(provenance=None, display_name=""))

    def duplicate(self) -> FakeSegment:
        return copy.deepcopy(self)

    def as_read_only(self) -> FakeSegment:
        return self


class FakeRoom:
    def __init__(self, identifier: str, faces: list[FakeFace]) -> None:
        self.identifier = identifier
        self.faces = faces
        for face in faces:
            face.parent = self
        self.display_name = identifier
        self.user_data: dict[str, object] = {}
        self.properties = SimpleNamespace(ph=SimpleNamespace(ph_bldg_segment=FakeSegment()))


class FakeModel:
    def __init__(self, identifier: str, units: str) -> None:
        self.identifier = identifier
        self.rooms: list[FakeRoom] = []
        self.units = units

    def add_rooms(self, rooms: list[FakeRoom]) -> None:
        self.rooms.extend(rooms)

    def to_dict(self) -> dict[str, object]:
        return {
            "identifier": self.identifier,
            "properties": {
                "energy": {"global_construction_set": {}},
                "ph": {"building_segments": [], "team": {}},
            },
            "rooms": [room.identifier for room in self.rooms],
            "units": self.units,
        }


class FakeConstructionSection(ConstructionSection):
    def translate(self, record: Any, inputs: Inputs) -> TranslatedConstruction:
        return TranslatedConstruction(
            record, {"assembly_id": record.id}, (), (), {"assembly_id": record.id, "reversed": True}
        )

    def result_fields(self, objects: Any) -> dict[str, Any]:
        return {}


def fake_stack(name: str) -> object:
    outdoors = SimpleNamespace(name="Outdoors")
    boundaries = SimpleNamespace(outdoors=outdoors, ground=SimpleNamespace(name="Ground"), adiabatic=object())
    modules = {
        "honeybee.face": SimpleNamespace(Face=FakeFace),
        "honeybee.room": SimpleNamespace(Room=FakeRoom),
        "honeybee.facetype": SimpleNamespace(
            face_types=SimpleNamespace(wall=object(), roof_ceiling=object(), floor=object(), air_boundary=object())
        ),
        "honeybee.boundarycondition": SimpleNamespace(boundary_conditions=boundaries),
        "ladybug_geometry.geometry3d.face": SimpleNamespace(Face3D=lambda boundary, holes=None: (boundary, holes)),
        "ladybug_geometry.geometry3d.pointvector": SimpleNamespace(Point3D=lambda *point: point),
        "honeybee.model": SimpleNamespace(Model=FakeModel),
        "honeybee_energy._extend_honeybee": SimpleNamespace(),
        "honeybee_ph": SimpleNamespace(),
    }
    return modules[name]


def test_model_sections_build_rooms_then_resolve_surface_pairs(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    result = translate(
        load_fixture(),
        (
            FakeConstructionSection(),
            MaterialSourcesSection(),
            FaceSection(),
            WindowConstructionSection(),
            ApertureSection(),
            DoorSection(),
            OpaqueInstallSection(),
            ZoneSection(),
            SiteSection(),
            CertificationSection(),
            FoundationSection(),
            PhotovoltaicSection(),
            ModelMetadataSection(),
            ProjectDetailsSection(),
            SpaceSection(),
            ThermalBridgeSection(),
            AirtightnessSection(),
            *program_sections(),
            ShadeSection(),
            VentilationSection(),
            HotWaterSection(),
            HeatPumpSection(),
            ElectricHeaterSection(),
            PumpSection(),
            FanSection(),
            PipingSection(),
            DuctingSection(),
            MechanicalSegmentSection(),
        ),
    ).to_document()

    assert result["state"] == "complete"
    canonical = result["canonical_model"]
    assert canonical == {
        "hbjson": '{"identifier":"ph_composer_model","properties":{"energy":{"global_construction_set":{}},'
        '"ph":{"building_segments":[],"team":{}}},"rooms":["zon_AAAAAAAAAAAA","zon_BBBBBBBBBBBB"],"units":"Meters"}',
        "rooms": 2,
        "faces": 12,
        "surface_pairs": 1,
    }


def test_invalid_face_vocabulary_becomes_a_record_error(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    document = load_fixture()
    document["sections"]["ph_composer.zones.faces.export.faces"]["records"][0]["face_type"] = "Ceiling"
    result = translate(
        document,
        (
            FakeConstructionSection(),
            MaterialSourcesSection(),
            FaceSection(),
            WindowConstructionSection(),
            ApertureSection(),
            DoorSection(),
            OpaqueInstallSection(),
            ZoneSection(),
            SiteSection(),
            CertificationSection(),
            FoundationSection(),
            PhotovoltaicSection(),
            ModelMetadataSection(),
            ProjectDetailsSection(),
            SpaceSection(),
            ThermalBridgeSection(),
            AirtightnessSection(),
            *program_sections(),
            ShadeSection(),
            VentilationSection(),
            HotWaterSection(),
            HeatPumpSection(),
            ElectricHeaterSection(),
            PumpSection(),
            FanSection(),
            PipingSection(),
            DuctingSection(),
            MechanicalSegmentSection(),
        ),
    ).to_document()

    assert result["state"] == "complete_with_findings"
    summary = result["summary"]
    findings = result["findings"]
    assert isinstance(summary, dict) and summary["unavailable"] == 1
    assert isinstance(findings, list)
    messages = [finding.get("message") for finding in findings if isinstance(finding, dict)]
    assert any("could not be built" in message for message in messages if isinstance(message, str))


@pytest.mark.parametrize("failure", ["missing", "nonreciprocal"])
def test_surface_requires_an_available_reciprocal_counterpart(monkeypatch: pytest.MonkeyPatch, failure: str) -> None:
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    document = load_fixture()
    faces = document["sections"]["ph_composer.zones.faces.export.faces"]["records"]
    surfaces = [face for face in faces if face["boundary_condition"] == "Surface"]
    if failure == "missing":
        faces.remove(surfaces[1])
    else:
        surfaces[1]["adjacency"]["counterpart"]["entity_id"] = surfaces[1]["id"]

    result = translate(
        document,
        (
            FakeConstructionSection(),
            MaterialSourcesSection(),
            FaceSection(),
            WindowConstructionSection(),
            ApertureSection(),
            DoorSection(),
            OpaqueInstallSection(),
            ZoneSection(),
            SiteSection(),
            CertificationSection(),
            FoundationSection(),
            PhotovoltaicSection(),
            ModelMetadataSection(),
            ProjectDetailsSection(),
            SpaceSection(),
            ThermalBridgeSection(),
            AirtightnessSection(),
            *program_sections(),
            ShadeSection(),
            VentilationSection(),
            HotWaterSection(),
            HeatPumpSection(),
            ElectricHeaterSection(),
            PumpSection(),
            FanSection(),
            PipingSection(),
            DuctingSection(),
            MechanicalSegmentSection(),
        ),
    ).to_document()

    assert result["state"] == "complete_with_findings"
    summary = result["summary"]
    assert isinstance(summary, dict) and summary["publishable"] is False
    assert "canonical_model" not in result


def test_face_reader_rejects_malformed_nested_geometry() -> None:
    section = FaceSection()
    base = {
        "id": "fac_A00000000001",
        "zone_id": "zon_AAAAAAAAAAAA",
        "face_type": "Wall",
        "boundary_condition": "Outdoors",
        "assembly_id": None,
        "adjacency": None,
    }
    malformed_geometry: tuple[object, ...] = (
        None,
        {"loops_m": []},
        {"loops_m": [[0, 1]]},
        {"loops_m": [[[0, 0]]]},
    )
    for geometry in malformed_geometry:
        with pytest.raises(RecordError):
            section.read({**base, "geometry": geometry})


def omit(face: dict[str, object], code: str = "adjacency.stale") -> None:
    geometry = face["geometry"]
    assert isinstance(geometry, dict)
    face["omission"] = {
        "code": code,
        "reason": "Stored Surface geometry is stale",
        "area_m2": geometry["area_m2"],
        "zone_id": face["zone_id"],
    }


def test_explicit_and_reciprocal_omissions_preserve_inputs_and_publish_remaining_model(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    document = load_fixture()
    raw_faces = document["sections"]["ph_composer.zones.faces.export.faces"]["records"]
    surfaces = [face for face in raw_faces if face["boundary_condition"] == "Surface"]
    omit(surfaces[0])
    before = json.dumps(document, sort_keys=True)

    translation = translate(
        document,
        (
            FakeConstructionSection(),
            MaterialSourcesSection(),
            FaceSection(),
            WindowConstructionSection(),
            ApertureSection(),
            DoorSection(),
            OpaqueInstallSection(),
            ZoneSection(),
            SiteSection(),
            CertificationSection(),
            FoundationSection(),
            PhotovoltaicSection(),
            ModelMetadataSection(),
            ProjectDetailsSection(),
            SpaceSection(),
            ThermalBridgeSection(),
            AirtightnessSection(),
            *program_sections(),
            ShadeSection(),
            VentilationSection(),
            HotWaterSection(),
            HeatPumpSection(),
            ElectricHeaterSection(),
            PumpSection(),
            FanSection(),
            PipingSection(),
            DuctingSection(),
            MechanicalSegmentSection(),
        ),
    )
    result = cast(dict[str, Any], translation.to_document())

    assert result["state"] == "complete_with_findings"
    assert result["summary"] == {"objects": 16, "unavailable": 0, "findings": 2, "publishable": True}
    assert result["canonical_model"]["faces"] == 10
    assert result["canonical_model"]["surface_pairs"] == 0
    assert len(result["ph_composer.zones.faces.export.faces"]["surface_omissions"]) == 2
    assert {row["face_id"] for row in result["ph_composer.zones.faces.export.faces"]["surface_omissions"]} == {
        face["id"] for face in surfaces
    }
    assert {row["code"] for row in result["ph_composer.zones.faces.export.faces"]["surface_omissions"]} == {
        "adjacency.stale",
        "adjacency.counterpart_omitted",
    }
    assert all(not finding["blocks_export"] for finding in result["findings"])
    for row in result["ph_composer.zones.faces.export.faces"]["surface_omissions"]:
        assert row["zone_id"] in {face["zone_id"] for face in surfaces}
        assert row["area_m2"] == pytest.approx(12.0)
        assert row["reason"]
    assert len(translation.objects(FaceSection.id)) == 12
    assert json.dumps(document, sort_keys=True) == before


def test_retired_face_with_no_boundary_is_a_nonblocking_reported_omission(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    document = load_fixture()
    face = document["sections"]["ph_composer.zones.faces.export.faces"]["records"][0]
    omit(face, "face.boundary_unclassified")
    face.pop("boundary_condition")

    result = cast(
        dict[str, Any],
        translate(
            document,
            (
                FakeConstructionSection(),
                MaterialSourcesSection(),
                FaceSection(),
                WindowConstructionSection(),
                ApertureSection(),
                DoorSection(),
                OpaqueInstallSection(),
                ZoneSection(),
                SiteSection(),
                CertificationSection(),
                FoundationSection(),
                PhotovoltaicSection(),
                ModelMetadataSection(),
                ProjectDetailsSection(),
                SpaceSection(),
                ThermalBridgeSection(),
                AirtightnessSection(),
                *program_sections(),
                ShadeSection(),
                VentilationSection(),
                HotWaterSection(),
                HeatPumpSection(),
                ElectricHeaterSection(),
                PumpSection(),
                FanSection(),
                PipingSection(),
                DuctingSection(),
                MechanicalSegmentSection(),
            ),
        ).to_document(),
    )

    assert result["summary"]["publishable"] is True
    assert result["canonical_model"]["faces"] == 11
    assert result["canonical_model"]["surface_pairs"] == 1
    assert len(result["ph_composer.zones.faces.export.faces"]["surface_omissions"]) == 1
    assert result["ph_composer.zones.faces.export.faces"]["surface_omissions"][0]["face_id"] == face["id"]
    assert result["findings"][0]["object_id"] == face["id"]
    assert face["zone_id"] in result["findings"][0]["message"]


def test_omissions_do_not_hide_an_unavailable_assigned_construction() -> None:
    document = load_fixture()
    omit(document["sections"]["ph_composer.zones.faces.export.faces"]["records"][0])
    document["sections"][ConstructionSection.id]["records"] = []

    result = cast(dict[str, Any], translate(document, SECTIONS).to_document())

    assert result["summary"]["publishable"] is False
    assert "canonical_model" not in result
    assert len(result["ph_composer.zones.faces.export.faces"]["surface_omissions"]) == 1
    assert sum(finding["blocks_export"] for finding in result["findings"]) == 2


@pytest.mark.parametrize(
    "change",
    [{"area_m2": -1}, {"area_m2": True}, {"zone_id": "wrong"}, {"code": ""}, {"reason": None}],
)
def test_malformed_omission_metadata_remains_a_blocker(
    change: dict[str, object], monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    document = load_fixture()
    face = document["sections"]["ph_composer.zones.faces.export.faces"]["records"][0]
    omit(face)
    face["omission"].update(change)

    result = cast(
        dict[str, Any],
        translate(
            document,
            (
                FakeConstructionSection(),
                MaterialSourcesSection(),
                FaceSection(),
                WindowConstructionSection(),
                ApertureSection(),
                DoorSection(),
                OpaqueInstallSection(),
                ZoneSection(),
                SiteSection(),
                CertificationSection(),
                FoundationSection(),
                PhotovoltaicSection(),
                ModelMetadataSection(),
                ProjectDetailsSection(),
                SpaceSection(),
                ThermalBridgeSection(),
                AirtightnessSection(),
                *program_sections(),
                ShadeSection(),
                VentilationSection(),
                HotWaterSection(),
                HeatPumpSection(),
                ElectricHeaterSection(),
                PumpSection(),
                FanSection(),
                PipingSection(),
                DuctingSection(),
                MechanicalSegmentSection(),
            ),
        ).to_document(),
    )

    assert result["summary"]["publishable"] is False
    assert any(finding["blocks_export"] for finding in result["findings"])


def test_missing_boundary_without_explicit_omission_remains_a_blocker(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    document = load_fixture()
    document["sections"]["ph_composer.zones.faces.export.faces"]["records"][0].pop("boundary_condition")

    result = cast(
        dict[str, Any],
        translate(
            document,
            (
                FakeConstructionSection(),
                MaterialSourcesSection(),
                FaceSection(),
                WindowConstructionSection(),
                ApertureSection(),
                DoorSection(),
                OpaqueInstallSection(),
                ZoneSection(),
                SiteSection(),
                CertificationSection(),
                FoundationSection(),
                PhotovoltaicSection(),
                ModelMetadataSection(),
                ProjectDetailsSection(),
                SpaceSection(),
                ThermalBridgeSection(),
                AirtightnessSection(),
                *program_sections(),
                ShadeSection(),
                VentilationSection(),
                HotWaterSection(),
                HeatPumpSection(),
                ElectricHeaterSection(),
                PumpSection(),
                FanSection(),
                PipingSection(),
                DuctingSection(),
                MechanicalSegmentSection(),
            ),
        ).to_document(),
    )

    assert result["summary"]["publishable"] is False
    assert any("boundary_condition" in finding["message"] for finding in result["findings"])


def test_omitted_face_invalid_classification_still_blocks(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    document = load_fixture()
    face = document["sections"]["ph_composer.zones.faces.export.faces"]["records"][0]
    omit(face)
    face["face_type"] = "Ceiling"

    result = cast(
        dict[str, Any],
        translate(
            document,
            (
                FakeConstructionSection(),
                MaterialSourcesSection(),
                FaceSection(),
                WindowConstructionSection(),
                ApertureSection(),
                DoorSection(),
                OpaqueInstallSection(),
                ZoneSection(),
                SiteSection(),
                CertificationSection(),
                FoundationSection(),
                PhotovoltaicSection(),
                ModelMetadataSection(),
                ProjectDetailsSection(),
                SpaceSection(),
                ThermalBridgeSection(),
                AirtightnessSection(),
                *program_sections(),
                ShadeSection(),
                VentilationSection(),
                HotWaterSection(),
                HeatPumpSection(),
                ElectricHeaterSection(),
                PumpSection(),
                FanSection(),
                PipingSection(),
                DuctingSection(),
                MechanicalSegmentSection(),
            ),
        ).to_document(),
    )

    assert result["summary"]["publishable"] is False
    assert any("independently" in finding["message"] for finding in result["findings"])


def test_real_hbjson_reloads_with_omitted_surface_pair_and_counts_what_it_holds() -> None:
    from ph_composer_translation.conformance import check

    document = load_fixture()
    faces = document["sections"]["ph_composer.zones.faces.export.faces"]["records"]
    surface = next(face for face in faces if face["boundary_condition"] == "Surface")
    omit(surface)
    result = cast(dict[str, Any], translate(document, SECTIONS).to_document())

    assert result["summary"]["publishable"] is True
    canonical = result["canonical_model"]
    assert canonical["faces"] == 10
    assert len(result["ph_composer.zones.faces.export.faces"]["surface_omissions"]) == 2
    check(canonical)
    hbjson = json.loads(canonical["hbjson"])
    actual_ids = {face["identifier"] for room in hbjson["rooms"] for face in room["faces"]}
    assert actual_ids.isdisjoint(
        row["face_id"] for row in result["ph_composer.zones.faces.export.faces"]["surface_omissions"]
    )
    assert all(face["boundary_condition"]["type"] != "Surface" for room in hbjson["rooms"] for face in room["faces"])
    with pytest.raises(ValueError, match="Surface accounting"):
        check({**canonical, "surface_pairs": 1})


def test_the_model_map_reloads_on_the_honeybee_model_and_the_reserved_key_withholds_it() -> None:
    from ph_composer_translation.model_metadata import MODEL_METADATA_SECTION_ID

    document = load_fixture()
    assert document["sections"][MODEL_METADATA_SECTION_ID] == {"version": 1, "records": []}
    plain = cast(dict[str, Any], translate(document, SECTIONS).to_document())
    assert json.loads(plain["canonical_model"]["hbjson"]).get("user_data") is None
    record = {"id": "Model", "user_data": {"firm": {"project": "2611"}}}
    document["sections"][MODEL_METADATA_SECTION_ID]["records"] = [record]
    result = cast(dict[str, Any], translate(document, SECTIONS).to_document())
    assert result["summary"]["publishable"] is True
    model = stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))
    assert model.user_data == {"firm": {"project": "2611"}}
    record["user_data"] = {"ph_composer": {"x": 1}}
    refused = cast(dict[str, Any], translate(document, SECTIONS).to_document())
    assert refused["summary"]["publishable"] is False
    assert [finding["object_id"] for finding in refused["findings"]] == ["Model"]


def test_a_failed_zone_costs_its_surface_partner_a_named_finding_and_withholds_the_model() -> None:
    document = load_fixture()
    faces = document["sections"]["ph_composer.zones.faces.export.faces"]["records"]
    failed = next(face for face in faces if face["boundary_condition"] == "Surface")["zone_id"]
    next(face for face in faces if face["zone_id"] == failed and face["boundary_condition"] != "Surface")[
        "assembly_id"
    ] = "asm_Absent000001"

    result = cast(dict[str, Any], translate(document, SECTIONS).to_document())

    blocking = sorted((row["code"], row["object_id"]) for row in result["findings"] if row["blocks_export"])
    partner = ({"zon_AAAAAAAAAAAA", "zon_BBBBBBBBBBBB"} - {failed}).pop()
    assert blocking == sorted([("dependency.unavailable", failed), ("object.unavailable", partner)])
    assert "canonical_model" not in result


def test_a_zone_whose_faces_are_all_omitted_is_refused_and_the_rest_reloads() -> None:
    from ph_composer_translation.conformance import check

    document = load_fixture()
    faces = document["sections"]["ph_composer.zones.faces.export.faces"]["records"]
    empty = faces[0]["zone_id"]
    for face in faces:
        if face["zone_id"] == empty:
            omit(face, "face.boundary_unassigned")
    translation = translate(document, SECTIONS)
    result = cast(dict[str, Any], translation.to_document())

    refused = [row for row in result["findings"] if row["object_id"] == empty]
    assert [(row["code"], row["blocks_export"]) for row in refused] == [("object.unavailable", True)]
    assert "no Faces left" in refused[0]["message"]
    assert empty not in translation.objects(ZoneSection.id)
    assert result["summary"]["publishable"] is False
    canonical = result["canonical_model"]
    check(canonical)
    hbjson = json.loads(canonical["hbjson"])
    assert [room["identifier"] for room in hbjson["rooms"]] == list(translation.objects(ZoneSection.id))
    assert all(room["faces"] for room in hbjson["rooms"])


def surface_pair(document: dict[str, Any]) -> list[dict[str, Any]]:
    faces = document["sections"]["ph_composer.zones.faces.export.faces"]["records"]
    return sorted((face for face in faces if face["boundary_condition"] == "Surface"), key=lambda face: face["id"])


def reload_model(result: dict[str, Any]) -> Any:
    from ph_composer_translation import stack

    stack.load("honeybee_energy._extend_honeybee")
    stack.load("honeybee_ph")
    return stack.load("honeybee.model").Model.from_dict(json.loads(result["canonical_model"]["hbjson"]))


@pytest.mark.parametrize("assigned", [False, True])
def test_an_interior_surface_pair_exports_a_model_honeybee_accepts(assigned: bool) -> None:
    """Within one Building-Segment the pair needs no Assembly; an assigned pair carries one Assembly,
    reversed on the counterpart, so honeybee's check_all (reversed interior layers among them) passes."""
    document = load_fixture()
    first, second = surface_pair(document)
    assert second["assembly_reversed"] is True and first["assembly_id"] == second["assembly_id"]
    if not assigned:
        first["assembly_id"] = second["assembly_id"] = None
        del second["assembly_reversed"]
    result = cast(dict[str, Any], translate(document, SECTIONS).to_document())

    assert result["summary"]["publishable"] is True, result["findings"]
    model = reload_model(result)
    assert model.check_all(raise_exception=False) == ""
    faces = {face.identifier: face for face in model.faces}
    host, counterpart = faces[first["id"]].properties.energy, faces[second["id"]].properties.energy
    if assigned:
        assert counterpart.construction.materials == tuple(reversed(host.construction.materials))
        assert counterpart.construction.identifier == f"{host.construction.identifier}_reversed"
    else:
        assert not host.is_construction_set_on_object and not counterpart.is_construction_set_on_object


@pytest.mark.parametrize("change", ["unreversed", "one_side"])
def test_a_surface_pair_honeybee_would_reject_is_refused_rather_than_written(change: str) -> None:
    document = load_fixture()
    first, second = surface_pair(document)
    if change == "unreversed":
        del second["assembly_reversed"]
    else:
        first["assembly_id"] = None
    result = cast(dict[str, Any], translate(document, SECTIONS).to_document())

    assert result["summary"]["publishable"] is False
    assert any("reversed" in finding["message"] for finding in result["findings"])


def test_an_unassigned_surface_pair_across_building_segments_is_refused() -> None:
    document = load_fixture()
    first, second = surface_pair(document)
    first["assembly_id"] = second["assembly_id"] = None
    del second["assembly_reversed"]
    zones = document["sections"]["ph_composer.zones.export.zones"]["records"]
    zone = next(zone for zone in zones if zone["id"] == second["zone_id"])
    zone["building_segment_id"] = "bsg_BBBBBBBBBBBB"
    zone["building_segment_export_identifier"] = "bseg_annex"
    result = cast(dict[str, Any], translate(document, SECTIONS).to_document())

    assert result["summary"]["publishable"] is False
    assert any("Building-Segment" in finding["message"] for finding in result["findings"])


SEGMENTS = Path(__file__).resolve().parents[1] / "fixtures" / "segments" / "extraction.json"


def test_an_attached_zone_face_becomes_ph_additional_zone_and_refuses_without_its_values() -> None:
    """The Attached zone an AttachedZone Face carries reaches honeybee-ph's `PhAdditionalZone` with its id, name
    and factor; a Face missing those values, or carrying them under another boundary, is refused."""
    value: dict[str, Any] = json.loads(SEGMENTS.read_text())
    faces = value["sections"]["ph_composer.zones.faces.export.faces"]["records"]
    face = next(row for row in faces if row["boundary_condition"] == "AttachedZone")
    section = FaceSection()

    spec = section.read(face)
    assert spec.attached_zone is not None
    assert (spec.attached_zone.name, spec.attached_zone.temperature_reduction_factor) == ("ADU", 0.95)
    with pytest.raises(RecordError, match="attached_zone must be an object"):
        section.read({key: item for key, item in face.items() if key != "attached_zone"})
    outdoors = next(row for row in faces if row["boundary_condition"] == "Outdoors")
    with pytest.raises(RecordError, match="without the AttachedZone boundary"):
        section.read({**outdoors, "attached_zone": face["attached_zone"]})
    with pytest.raises(RecordError, match="between 0 and 1"):
        section.read({**face, "attached_zone": {**face["attached_zone"], "temperature_reduction_factor": 1.5}})


def test_face_section_accepts_v2_and_v3_and_validates_opaque_shading_factor() -> None:
    document = load_full_fixture()
    faces_section = document["sections"]["ph_composer.zones.faces.export.faces"]
    assert faces_section["version"] == 3
    v2_doc = copy.deepcopy(document)
    v2_doc["sections"]["ph_composer.zones.faces.export.faces"]["version"] = 2
    assert translate(v2_doc, SECTIONS).publishable is True
    outdoors_wall = next(
        row
        for row in faces_section["records"]
        if row["boundary_condition"] == "Outdoors" and row["face_type"] == "Wall"
    )
    section = FaceSection()

    assert section.read(outdoors_wall).opaque_shading_factor is None
    for value, expected in ((0, 0.0), (0.0, 0.0), (0.4, 0.4), (1, 1.0), (1.0, 1.0)):
        spec = section.read({**outdoors_wall, "opaque_shading_factor": value})
        assert spec.opaque_shading_factor == expected

    for bad in (-0.01, 1.01, True, False, "0.4", float("nan"), float("inf")):
        with pytest.raises(RecordError, match="opaque_shading_factor"):
            section.read({**outdoors_wall, "opaque_shading_factor": bad})

    for face_type, boundary in (
        ("Wall", "Ground"),
        ("Wall", "Adiabatic"),
        ("Wall", "Surface"),
        ("AirBoundary", "Outdoors"),
    ):
        candidate = {**outdoors_wall, "face_type": face_type, "boundary_condition": boundary}
        with pytest.raises(RecordError, match="Outdoors opaque Faces"):
            section.read({**candidate, "opaque_shading_factor": 0.4})

    # RoofCeiling and Floor facing Outdoors are eligible.
    for face_type in ("RoofCeiling", "Floor"):
        spec = section.read({**outdoors_wall, "face_type": face_type, "opaque_shading_factor": 0.0})
        assert spec.opaque_shading_factor == 0.0


def test_opaque_shading_factor_round_trips_through_hbjson_and_conformance() -> None:
    from ph_composer_translation.conformance import check

    document = load_full_fixture()
    faces_section = document["sections"]["ph_composer.zones.faces.export.faces"]
    faces_section["version"] = 3
    outdoors_walls = [
        row
        for row in faces_section["records"]
        if row["boundary_condition"] == "Outdoors" and row["face_type"] == "Wall"
    ]
    roof = next(
        row
        for row in faces_section["records"]
        if row["boundary_condition"] == "Outdoors" and row["face_type"] == "RoofCeiling"
    )
    zero_id = outdoors_walls[0]["id"]
    frac_id = outdoors_walls[1]["id"]
    one_id = outdoors_walls[2]["id"]
    unset_id = outdoors_walls[3]["id"]
    roof_id = roof["id"]

    outdoors_walls[0]["opaque_shading_factor"] = 0.0
    outdoors_walls[1]["opaque_shading_factor"] = 0.4
    outdoors_walls[2]["opaque_shading_factor"] = 1.0
    roof["opaque_shading_factor"] = 0.0

    result = cast(dict[str, Any], translate(document, SECTIONS).to_document())
    assert result["summary"]["publishable"] is True, result["findings"]
    check(result["canonical_model"], result, SECTIONS)

    hbjson = json.loads(result["canonical_model"]["hbjson"])
    raw_by_id = {face["identifier"]: face for room in hbjson["rooms"] for face in room["faces"]}
    assert raw_by_id[zero_id]["properties"]["ph"]["opaque_shading_factor"] == 0.0
    assert raw_by_id[frac_id]["properties"]["ph"]["opaque_shading_factor"] == 0.4
    assert raw_by_id[one_id]["properties"]["ph"]["opaque_shading_factor"] == 1.0
    assert raw_by_id[roof_id]["properties"]["ph"]["opaque_shading_factor"] == 0.0
    assert "opaque_shading_factor" not in raw_by_id[unset_id].get("properties", {}).get("ph", {})

    reloaded = reload_model(result)
    by_id = {face.identifier: face for face in reloaded.faces}
    assert by_id[zero_id].properties.ph.opaque_shading_factor == 0.0
    assert by_id[frac_id].properties.ph.opaque_shading_factor == 0.4
    assert by_id[one_id].properties.ph.opaque_shading_factor == 1.0
    assert by_id[roof_id].properties.ph.opaque_shading_factor == 0.0
    assert by_id[unset_id].properties.ph.opaque_shading_factor is None

    # Conformance catches a dropped zero or altered factor.
    tampered = json.loads(json.dumps(result))
    tampered["ph_composer.zones.faces.export.faces"]["opaque_shading_factors"] = [
        row
        for row in tampered["ph_composer.zones.faces.export.faces"]["opaque_shading_factors"]
        if row["face_id"] != zero_id
    ]
    with pytest.raises(ValueError, match="do not match reloaded model"):
        check(tampered["canonical_model"], tampered, SECTIONS)

    # Conformance rejects an oversized integer factor as ValueError rather than OverflowError.
    overflowed = json.loads(json.dumps(result))
    for row in overflowed["ph_composer.zones.faces.export.faces"]["opaque_shading_factors"]:
        if row["face_id"] == zero_id:
            row["opaque_shading_factor"] = 10**350
    with pytest.raises(ValueError, match="factor must be a finite number"):
        check(overflowed["canonical_model"], overflowed, SECTIONS)


def test_oversized_json_integer_emits_blocking_finding_instead_of_overflow_error() -> None:
    """Raw extraction JSON carrying an oversized integer (too large for IEEE 754 float) must report
    a blocking object.unavailable finding naming the record and field, never a runtime OverflowError."""
    from ph_composer_translation.entry import export_report_json

    document = load_full_fixture()
    faces_section = document["sections"]["ph_composer.zones.faces.export.faces"]
    faces_section["version"] = 3
    target = next(
        row
        for row in faces_section["records"]
        if row["boundary_condition"] == "Outdoors" and row["face_type"] == "Wall"
    )
    target_id = target["id"]
    target["opaque_shading_factor"] = 10**350

    report = json.loads(export_report_json(json.dumps(document), SECTIONS))
    assert "failure" not in report, report
    result = report["result"]
    assert result["summary"]["publishable"] is False
    matching = [
        finding
        for finding in result["findings"]
        if finding["code"] == "object.unavailable"
        and finding["section"] == "ph_composer.zones.faces.export.faces"
        and finding["object_id"] == target_id
        and finding["blocks_export"] is True
    ]
    assert len(matching) == 1, result["findings"]
    assert target_id in matching[0]["message"]
    assert "opaque_shading_factor" in matching[0]["message"]
    assert "must be a finite number" in matching[0]["message"]


def test_unsupported_honeybee_ph_runtime_refuses_opaque_shading_factor_naming_all_faces(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """An older honeybee-ph lacking FacePhProperties.opaque_shading_factor must refuse naming every affected Face."""
    monkeypatch.setattr("ph_composer_translation.model_sections.stack.load", fake_stack)
    document = load_fixture()
    faces_section = document["sections"]["ph_composer.zones.faces.export.faces"]
    faces_section["version"] = 3
    first_zone = faces_section["records"][0]["zone_id"]
    targets = [
        row
        for row in faces_section["records"]
        if row["zone_id"] == first_zone
        and row["boundary_condition"] == "Outdoors"
        and row["face_type"] in {"Wall", "RoofCeiling"}
    ][:2]
    assert len(targets) == 2
    targets[0]["opaque_shading_factor"] = 0.0
    targets[1]["opaque_shading_factor"] = 0.4

    result = cast(
        dict[str, Any],
        translate(
            document,
            (
                FakeConstructionSection(),
                FaceSection(),
                ZoneSection(),
                MaterialSourcesSection(),
                ModelMetadataSection(),
                SiteSection(),
                ProjectDetailsSection(),
                CertificationSection(),
                FoundationSection(),
                AirtightnessSection(),
                MechanicalSegmentSection(),
                SpaceSection(),
                ThermalBridgeSection(),
                ShadeSection(),
                WindowConstructionSection(),
                ApertureSection(),
                DoorSection(),
                OpaqueInstallSection(),
                VentilationSection(),
                HotWaterSection(),
                HeatPumpSection(),
                ElectricHeaterSection(),
                PumpSection(),
                FanSection(),
                PhotovoltaicSection(),
                PipingSection(),
                DuctingSection(),
                *program_sections(),
            ),
        ).to_document(),
    )
    assert result["summary"]["publishable"] is False
    blocking = [f for f in result["findings"] if f["blocks_export"]]
    assert any(
        targets[0]["id"] in f["message"] and targets[1]["id"] in f["message"] and "honeybee-ph 2.0.24" in f["message"]
        for f in blocking
    )
