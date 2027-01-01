"""The METr exporter and what it shares with the WUFI-Passive one (context/TECH_STACK.md, "The exporter seam"): PHX in
three named stages, each failure one `ExporterFailure` naming its stage. The stage tests run without PHX; the
conversions run the pinned PHX of the optional `phx` group and skip without it:
`uv run --group phx pytest tests/python/test_metr_exporter.py`."""

from __future__ import annotations

import json
from typing import Any, NoReturn

import pytest

from ph_composer_translation.exporters import ExporterFailure, run_exporter
from ph_composer_translation.metr_exporter import METR, STAGES, convert
from ph_composer_translation.phx_exporter import Stage
from ph_composer_translation.wufi_exporter import STAGES as WUFI_STAGES
from ph_composer_translation.wufi_exporter import WUFI


class PhxZone:
    """Named like the PHX class a failure can stop at; the exporter reads only its class name and name."""

    def __init__(self, display_name: str) -> None:
        self.display_name = display_name


class PhxComponentOpaque(PhxZone):
    """Named as PHX names the component of a Face."""


class Door(PhxZone):
    """Named as honeybee names its opaque sub-face."""


def door_in(_host: PhxComponentOpaque, _door: Door) -> NoReturn:
    raise ValueError("no area")


def failing_at(zone: PhxZone) -> NoReturn:
    raise ValueError("no floor area")


def test_the_exporter_is_named_metr_and_writes_metr_json() -> None:
    assert (METR.name, METR.format, METR.suffix) == ("metr", "METr JSON", ".metr.json")
    assert [stage.id for stage in STAGES] == ["read_hbjson", "build_project", "write_metr"]


def test_the_wufi_exporter_shares_the_stages_that_build_the_project_and_adds_its_own() -> None:
    assert (WUFI.name, WUFI.format, WUFI.suffix) == ("wufi", "WUFI-Passive XML", ".wufi.xml")
    assert WUFI_STAGES[:2] == STAGES[:2]
    assert [stage.id for stage in WUFI_STAGES[2:]] == ["write_wufi"]


def test_each_stage_passes_its_value_to_the_next_and_the_last_is_the_file() -> None:
    stages = (Stage("one", "one", lambda text: text + "1"), Stage("two", "two", lambda text: text + "2"))
    assert convert("0", {}, stages).content == b"012"


def test_a_failing_stage_names_itself_and_the_object_it_stopped_at() -> None:
    stages = (
        Stage("one", "read it", lambda text: text),
        Stage("two", "build it", lambda _text: failing_at(PhxZone("North"))),
    )
    with pytest.raises(ExporterFailure) as raised:
        convert("{}", {}, stages)

    failure = raised.value
    assert failure.stage == "two"
    assert failure.message == 'PHX could not build it at Zone "North" (ValueError).'
    assert failure.subject == {"kind": "Zone", "name": "North"}
    assert failure.detail.startswith("PHX ") and "honeybee-ph " in failure.detail.splitlines()[0]
    assert "in failing_at" in failure.detail and "ValueError: no floor area" in failure.detail


def test_a_failure_at_a_door_names_the_opaque_element_and_not_the_wall_beside_it() -> None:
    def build(_text: str) -> NoReturn:
        return door_in(PhxComponentOpaque("South wall"), Door("Entry / Door"))

    with pytest.raises(ExporterFailure) as raised:
        convert("{}", {}, (Stage("one", "build it", build),))
    assert raised.value.subject == {"kind": "Opaque element", "name": "Entry / Door"}


def test_a_failure_without_a_named_object_still_reads_whole() -> None:
    def broken(_text: str) -> NoReturn:
        raise KeyError("identifier")

    with pytest.raises(ExporterFailure) as raised:
        convert("{}", {}, (Stage("one", "read it", broken),))
    assert (raised.value.message, raised.value.subject) == ("PHX could not read it (KeyError).", None)


def test_a_defect_in_the_failure_wrapper_is_a_failure_at_stage_unknown(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    from ph_composer_translation import phx_exporter

    def crash(_stage: Stage, _error: BaseException, _label: str) -> NoReturn:
        raise RuntimeError("the wrapper broke")

    monkeypatch.setattr(phx_exporter, "failure", crash)
    output = run_exporter(METR, json.dumps({"type": "Model"}), {})
    assert output.failure is not None and output.failure.stage == "unknown"
    assert "RuntimeError: the wrapper broke" in output.failure.detail


def site_hbjson() -> str:
    from test_site_sections import document, run

    result = run(document())
    assert result["summary"]["publishable"] is True, result["findings"]
    return str(result["canonical_model"]["hbjson"])


def window_hbjson() -> dict[str, Any]:
    from test_window_sections import document, result

    output = result(document())
    assert output["summary"]["publishable"] is True, output["findings"]
    return json.loads(output["canonical_model"]["hbjson"])


def test_phx_converts_the_canonical_hbjson_to_metr_json() -> None:
    pytest.importorskip("PHX.to_METr_JSON.metr_builder")
    output = run_exporter(METR, site_hbjson(), {})

    assert output.failure is None, output.failure and output.failure.detail
    metr = json.loads(output.content.decode("utf-8"))
    assert isinstance(metr, dict) and metr


def test_a_door_on_the_floor_line_reaches_metr_with_the_window_beside_it() -> None:
    pytest.importorskip("PHX.to_METr_JSON.metr_builder")
    from test_window_sections import HOST_EDGE_CASES, on_host, result

    canonical = result(on_host(HOST_EDGE_CASES[0]))["canonical_model"]
    output = run_exporter(METR, canonical["hbjson"], {})

    assert output.failure is None, output.failure and output.failure.detail
    components = json.loads(output.content)["lVariant"][0]["building"]["lComponent"]
    areas = {row["n"]: row["areaC"] for row in components if row["n"].startswith("Synthetic opening")}
    assert areas == {
        "Synthetic opening 0": pytest.approx(2.0444, abs=1e-4),
        "Synthetic opening 1": pytest.approx(1.0, abs=1e-4),
    }


def test_a_malformed_hbjson_fails_at_read_hbjson() -> None:
    pytest.importorskip("PHX.from_HBJSON.read_HBJSON_file")
    output = run_exporter(METR, json.dumps({"type": "Model"}), {})

    assert output.failure is not None and output.content == b""
    assert output.failure.stage == "read_hbjson"
    assert output.failure.message == "PHX could not read the HBJSON (KeyError)."


def test_a_model_phx_rejects_fails_at_build_project_naming_the_window() -> None:
    pytest.importorskip("PHX.from_HBJSON.create_project")
    model = window_hbjson()
    aperture = next(a for room in model["rooms"] for face in room["faces"] for a in face.get("apertures", []))
    aperture["geometry"]["boundary"] = aperture["geometry"]["boundary"][:3]  # PHX takes rectangular windows only

    output = run_exporter(METR, json.dumps(model), {})

    assert output.failure is not None and output.failure.stage == "build_project"
    assert output.failure.subject == {"kind": "Window", "name": aperture["display_name"]}
    assert "InvalidRectangularFaceError" in output.failure.message
    assert "PHX 2." in output.failure.detail and "honeybee-ph 2." in output.failure.detail


def test_a_schema_miss_fails_at_write_metr(monkeypatch: pytest.MonkeyPatch) -> None:
    metr_schemas = pytest.importorskip("PHX.to_METr_JSON.metr_schemas")
    monkeypatch.delattr(metr_schemas, "_PhxProject")

    output = run_exporter(METR, site_hbjson(), {})

    assert output.failure is not None and output.failure.stage == "write_metr"
    assert "NoMETrSchemaFoundError" in output.failure.message


def test_an_unreadable_name_is_no_subject_and_the_stage_still_reports() -> None:
    class Room:
        @property
        def display_name(self) -> str:
            raise ValueError("unreadable")

    def broken(_room: Room) -> NoReturn:
        raise TypeError("bad room")

    with pytest.raises(ExporterFailure) as raised:
        convert("{}", {}, (Stage("one", "build it", lambda _text: broken(Room())),))
    assert (raised.value.stage, raised.value.subject) == ("one", None)
    assert raised.value.message == "PHX could not build it (TypeError)."


def test_a_runtime_without_phx_says_so_at_the_first_stage(monkeypatch: pytest.MonkeyPatch) -> None:
    from ph_composer_translation import stack

    def missing(module: str) -> NoReturn:
        raise stack.StackUnavailable(f"{module} is not installed in this runtime")

    monkeypatch.setattr(stack, "load", missing)
    for exporter, label in ((METR, "METr"), (WUFI, "WUFI-Passive")):
        output = run_exporter(exporter, json.dumps({"type": "Model"}), {})
        assert output.failure is not None and output.failure.stage == "read_hbjson"
        assert output.failure.message == f"This runtime does not carry PHX, so no {label} file was written."


def test_phx_exporter_opaque_shading_guards_oversized_integers() -> None:
    from types import SimpleNamespace

    from ph_composer_translation.phx_exporter import (
        UnsupportedOpaqueShadingError,
        _verify_model_opaque_shading,
        hbjson_opaque_shading_faces,
    )

    data = {
        "rooms": [
            {
                "faces": [
                    {"identifier": "fac_OVERFLOW", "properties": {"ph": {"opaque_shading_factor": 10**350}}},
                    {"identifier": "fac_VALID", "properties": {"ph": {"opaque_shading_factor": 0.4}}},
                ]
            }
        ]
    }
    assert hbjson_opaque_shading_faces(data) == {"fac_VALID": 0.4}

    face = SimpleNamespace(
        identifier="fac_VALID",
        properties=SimpleNamespace(ph=SimpleNamespace(opaque_shading_factor=10**350)),
    )
    model = SimpleNamespace(rooms=[SimpleNamespace(faces=[face])])
    with pytest.raises(UnsupportedOpaqueShadingError, match="fac_VALID"):
        _verify_model_opaque_shading(model, {"fac_VALID": 0.4})
