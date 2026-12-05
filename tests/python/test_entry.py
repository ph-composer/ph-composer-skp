"""The runtime page's call: JSON text in, a result document out, never an exception for bad input."""

from __future__ import annotations

import base64
import json
from collections.abc import Callable, Mapping
from typing import NoReturn

import pytest

from ph_composer_translation.composition import EXPORTERS, SECTIONS
from ph_composer_translation.contract import JSONValue
from ph_composer_translation.entry import translate_json
from ph_composer_translation.exporters import Exporter, ExporterFailure, ExporterOutput
from synthetic_sections import SectionA, SectionB, SectionC, document


def test_text_that_is_not_json_is_a_contract_failure() -> None:
    result = json.loads(translate_json("{"))
    assert result["state"] == "failed"
    assert result["failure"]["stage"] == "reading" and result["failure"]["code"] == "payload.contract"


def test_a_document_translates_with_the_given_sections() -> None:
    result = json.loads(translate_json(json.dumps(document()), (SectionA(), SectionB(), SectionC())))
    assert result["state"] == "complete" and result["summary"]["objects"] == 5


def test_the_product_build_lists_every_feature_section_and_the_model_section_and_the_metr_exporter() -> None:
    assert [section.id for section in SECTIONS] == [
        "ph_composer.assemblies.export.constructions",
        "ph_composer.assemblies.export.material_sources",
        "ph_composer.zones.faces.export.faces",
        "ph_composer.windows.export.window_constructions",
        "ph_composer.windows.export.apertures",
        "ph_composer.zones.export.zones",
        "ph_composer.climate.export.site",
        "ph_composer.certification.export.segments",
        "ph_composer.model.export.model",
        "ph_composer.spaces.export.spaces",
        "ph_composer.thermal_bridges.export.thermal_bridges",
        "ph_composer.programs.export.airtightness",
        "ph_composer.programs.export.schedules",
        "ph_composer.programs.export.program_types",
        "ph_composer.programs.export.rooms",
        "ph_composer.programs.export.set_points",
        "ph_composer.mechanical.export.segments",
        "ph_composer.shading.export.shades",
        "ph_composer.mechanical.export.ventilation",
        "ph_composer.mechanical.export.hot_water",
        "ph_composer.piping.export.piping",
        "ph_composer.ducting.export.ducting",
        "ph_composer.mechanical.export.heat_pumps",
        "ph_composer.mechanical.export.electric_heaters",
        "ph_composer.mechanical.export.pumps",
        "ph_composer.mechanical.export.fans",
    ]
    assert [exporter.name for exporter in EXPORTERS] == ["metr"]
    empty = {"schema_version": 1, "run_id": "run-0", "sections": {}}
    result = json.loads(translate_json(json.dumps(empty)))
    assert result["state"] == "failed" and result["failure"]["code"] == "payload.contract"


def test_a_conformance_failure_raises_its_own_class_for_the_runtime_page(monkeypatch: pytest.MonkeyPatch) -> None:
    from ph_composer_translation import conformance, entry

    publishable = {"summary": {"publishable": True}, "canonical_model": {"hbjson": "{}"}}
    monkeypatch.setattr(entry, "translate_json", lambda text, sections: json.dumps(publishable))

    def refuse(*_args: object) -> None:
        raise ValueError("canonical identifiers repeat")

    monkeypatch.setattr(conformance, "check", refuse)
    with pytest.raises(conformance.ConformanceError):
        entry.export_json("{}")


def test_a_failure_is_reported_by_stage_class_and_package_frames_never_its_message(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    from ph_composer_translation import conformance, entry

    publishable = {"summary": {"publishable": True}, "canonical_model": {"hbjson": "{}"}}
    monkeypatch.setattr(entry, "translate_json", lambda text, sections: json.dumps(publishable))
    secret = 'Zone North File "/tmp/ph_composer_translation/client_secret.py", line 2, in private_model'

    def refuse(*_args: object) -> None:
        raise ValueError(secret + "\nsecond line")

    monkeypatch.setattr(conformance, "check", refuse)
    report = json.loads(entry.export_report_json("{}"))

    failure = report["failure"]
    assert (failure["stage"], failure["error_class"]) == ("conformance", "ConformanceError")
    assert failure["frames"][0]["file"] == "ph_composer_translation/entry.py"
    assert all(frame["file"].startswith("ph_composer_translation/") for frame in failure["frames"])
    assert "Zone North" not in json.dumps(report) and "client_secret" not in json.dumps(report)


PUBLISHABLE = {"summary": {"publishable": True}, "canonical_model": {"hbjson": '{"type": "Model"}'}}


def synthetic(run: Callable[[str, Mapping[str, JSONValue]], ExporterOutput]) -> Exporter:
    return Exporter("synthetic", "Synthetic text", ".syn.txt", run)


def test_a_requested_exporter_runs_on_the_canonical_hbjson_beside_the_result(monkeypatch: pytest.MonkeyPatch) -> None:
    from ph_composer_translation import entry

    monkeypatch.setattr(entry, "export_json", lambda text, sections: json.dumps(PUBLISHABLE))
    seen: list[str] = []

    def run(hbjson: str, _options: Mapping[str, JSONValue]) -> ExporterOutput:
        seen.append(hbjson)
        return ExporterOutput("ü".encode(), ("one finding",))

    reply = json.loads(entry.export_report_json("{}", "synthetic", exporters=(synthetic(run),)))

    assert reply["result"] == PUBLISHABLE and seen == ['{"type": "Model"}']
    assert reply["exporter"] == {
        "name": "synthetic",
        "format": "Synthetic text",
        "suffix": ".syn.txt",
        "state": "complete",
        "content_base64": base64.b64encode("ü".encode()).decode(),
        "findings": ["one finding"],
    }
    assert "exporter" not in json.loads(entry.export_report_json("{}", exporters=(synthetic(run),)))


def test_a_failing_or_unknown_exporter_leaves_the_result_whole(monkeypatch: pytest.MonkeyPatch) -> None:
    from ph_composer_translation import entry

    monkeypatch.setattr(entry, "export_json", lambda text, sections: json.dumps(PUBLISHABLE))

    def crash(_hbjson: str, _options: Mapping[str, JSONValue]) -> ExporterOutput:
        raise RuntimeError("not ready")

    reply = json.loads(entry.export_report_json("{}", "synthetic", exporters=(synthetic(crash),)))
    assert reply["result"] == PUBLISHABLE
    assert reply["exporter"]["state"] == "failed" and reply["exporter"]["failure"]["stage"] == "unknown"
    assert "RuntimeError: not ready" in reply["exporter"]["failure"]["detail"]

    missing = json.loads(entry.export_report_json("{}", "nothing", exporters=(synthetic(crash),)))
    assert missing["result"] == PUBLISHABLE
    assert missing["exporter"]["failure"]["message"] == "No exporter is named nothing."


def test_an_exporter_never_runs_on_a_result_that_cannot_publish(monkeypatch: pytest.MonkeyPatch) -> None:
    from ph_composer_translation import entry

    refused = {"summary": {"publishable": False}, "canonical_model": None}
    monkeypatch.setattr(entry, "export_json", lambda text, sections: json.dumps(refused))

    def never(_hbjson: str, _options: Mapping[str, JSONValue]) -> ExporterOutput:
        raise AssertionError("ran")

    assert json.loads(entry.export_report_json("{}", "synthetic", exporters=(synthetic(never),))) == {"result": refused}


def test_an_exporter_answer_that_cannot_serialize_or_a_broken_registry_leaves_the_result_whole(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    from ph_composer_translation import entry

    monkeypatch.setattr(entry, "export_json", lambda text, sections: json.dumps(PUBLISHABLE))

    def odd(_hbjson: str, _options: Mapping[str, JSONValue]) -> ExporterOutput:
        return ExporterOutput(b"{}", (object(),))  # ty: ignore[invalid-argument-type]

    reply = json.loads(entry.export_report_json("{}", "synthetic", exporters=(synthetic(odd),)))
    assert reply["result"] == PUBLISHABLE and reply["exporter"]["failure"]["stage"] == "unknown"

    twice = (synthetic(odd), synthetic(odd))
    reply = json.loads(entry.export_report_json("{}", "synthetic", exporters=twice))
    assert reply["result"] == PUBLISHABLE
    assert reply["exporter"]["failure"]["message"] == "The exporter registry could not be read."


def test_a_non_finite_number_in_an_exporter_answer_is_its_failure_and_the_reply_stays_strict_json(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    from ph_composer_translation import entry

    monkeypatch.setattr(entry, "export_json", lambda text, sections: json.dumps(PUBLISHABLE))

    def nan(_hbjson: str, _options: Mapping[str, JSONValue]) -> ExporterOutput:
        raise ExporterFailure("write", "Could not write.", {"kind": "Zone", "name": float("nan")})

    def strict(token: str) -> NoReturn:
        raise ValueError(token)

    text = entry.export_report_json("{}", "synthetic", exporters=(synthetic(nan),))
    reply = json.loads(text, parse_constant=strict)
    assert reply["result"] == PUBLISHABLE and reply["exporter"]["failure"]["stage"] == "unknown"
