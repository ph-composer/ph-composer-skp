"""Exporters consume the canonical HBJSON and explicit options, and nothing else."""

from __future__ import annotations

import json
from collections.abc import Mapping

import pytest

from ph_composer_translation.contract import JSONValue
from ph_composer_translation.exporters import Exporter, ExporterFailure, ExporterOutput, by_name, run_exporter

HBJSON = json.dumps({"type": "Model", "identifier": "synthetic", "units": "Meters", "rooms": []})


class Recorder:
    """A test-only exporter that keeps what it was given."""

    def __init__(self) -> None:
        self.calls: list[tuple[object, ...]] = []

    def __call__(self, hbjson: str, options: Mapping[str, JSONValue]) -> ExporterOutput:
        self.calls.append((hbjson, options))
        assert isinstance(options, dict)
        options["precision"] = 99  # Must not leak back to the caller.
        return ExporterOutput(b"synthetic output", ("one finding",))


def exporter(run: Recorder) -> Exporter:
    return Exporter("synthetic", "Synthetic text", ".syn.txt", run, frozenset({"precision"}))


def test_an_exporter_receives_the_hbjson_and_a_copy_of_the_options_alone() -> None:
    recorder = Recorder()
    options: dict[str, JSONValue] = {"precision": 3}

    output = run_exporter(exporter(recorder), HBJSON, options)

    assert recorder.calls == [(HBJSON, {"precision": 99})]
    assert options == {"precision": 3}
    assert output == ExporterOutput(b"synthetic output", ("one finding",))


def test_an_option_the_exporter_does_not_accept_is_refused_before_it_runs() -> None:
    recorder = Recorder()
    with pytest.raises(ValueError, match="does not accept options: path"):
        run_exporter(exporter(recorder), HBJSON, {"path": "/tmp/x"})
    assert recorder.calls == []


def test_the_input_must_be_json() -> None:
    with pytest.raises(ValueError):
        run_exporter(exporter(Recorder()), "not json", {})


def test_a_wrong_return_is_the_exporters_failure() -> None:
    wrong = Exporter("wrong", "Wrong", ".txt", lambda hbjson, options: b"bytes")  # ty: ignore[invalid-argument-type]
    output = run_exporter(wrong, HBJSON, {})
    assert output.failure is not None and output.content == b""
    assert (output.failure.stage, output.failure.message) == ("unknown", "wrong returned bytes, not ExporterOutput.")


def test_an_exporter_failure_is_returned_as_it_was_raised() -> None:
    raised = ExporterFailure("write", "Could not write.", {"kind": "Zone", "name": "North"}, "detail")

    def fail(_hbjson: str, _options: Mapping[str, JSONValue]) -> ExporterOutput:
        raise raised

    output = run_exporter(Exporter("failing", "Failing", ".txt", fail), HBJSON, {})
    assert output.failure is raised
    assert output.failure.to_document() == {
        "stage": "write",
        "message": "Could not write.",
        "subject": {"kind": "Zone", "name": "North"},
        "detail": "detail",
    }


def test_an_unexpected_exception_is_a_failure_at_stage_unknown_with_its_traceback() -> None:
    def crash(_hbjson: str, _options: Mapping[str, JSONValue]) -> ExporterOutput:
        raise KeyError("missing")

    output = run_exporter(Exporter("crashing", "Crashing text", ".txt", crash), HBJSON, {})
    assert output.failure is not None
    assert (output.failure.stage, output.failure.message) == (
        "unknown",
        "The Crashing text export failed unexpectedly.",
    )
    assert output.failure.subject is None
    assert "in crash" in output.failure.detail and "KeyError: 'missing'" in output.failure.detail


def test_exporter_names_are_unique() -> None:
    first = exporter(Recorder())
    assert by_name([first]) == {"synthetic": first}
    with pytest.raises(ValueError, match="two exporters are named synthetic"):
        by_name([first, exporter(Recorder())])
