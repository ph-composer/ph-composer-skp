"""The readers every record is built through: a wrong type is named at the edge."""

from __future__ import annotations

import ast
import math
from pathlib import Path

import pytest

from ph_composer_translation.contract import RecordError, as_number, as_text, bounded, finite_float

OVERSIZED_INTS = [
    pytest.param(10**350, id="overflow_pos"),
    pytest.param(-(10**350), id="overflow_neg"),
]


@pytest.mark.parametrize("value", [True, None, "1.5", math.nan, math.inf, -math.inf, *OVERSIZED_INTS, [1]])
def test_only_a_finite_json_number_is_a_number(value: object) -> None:
    assert finite_float(value) is None
    with pytest.raises(RecordError, match="length must be a finite number"):
        as_number(value, "length")


@pytest.mark.parametrize("value", OVERSIZED_INTS)
def test_bounded_refuses_oversized_integers_with_record_error(value: object) -> None:
    with pytest.raises(RecordError, match="factor must be a finite number"):
        bounded(value, "factor", 0.0, 1.0)


def test_integers_and_floats_read_as_floats() -> None:
    assert as_number(2, "n") == 2.0 and isinstance(as_number(2, "n"), float)


@pytest.mark.parametrize("value", ["", "   ", None, 3])
def test_blank_or_missing_text_is_refused(value: object) -> None:
    with pytest.raises(RecordError, match="label must be non-empty text"):
        as_text(value, "label")


def test_text_is_trimmed() -> None:
    assert as_text("  Sill ", "label") == "Sill"


def uses_future_annotations(text: str) -> bool:
    return any(
        isinstance(node, ast.ImportFrom)
        and node.module == "__future__"
        and any(a.name == "annotations" for a in node.names)
        for node in ast.parse(text).body
    )


def test_shipping_translation_files_postpone_annotations() -> None:
    root = Path(__file__).resolve().parents[2] / "src/ph_composer/python"
    assert not uses_future_annotations("# from __future__ import annotations")
    for path in root.rglob("*.py"):
        assert uses_future_annotations(path.read_text()), f"{path.name}: add from __future__ import annotations"
