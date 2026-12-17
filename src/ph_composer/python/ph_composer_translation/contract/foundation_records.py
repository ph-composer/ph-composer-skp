"""Detached foundation interface extraction values: one complete interface of a Building Segment, with the Room it
goes on, its type, its name and each of its type's values, in SI units (Ruby `features/foundation_interface/`)."""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass

from . import RecordError, as_number, as_text

#: Every key a foundation interface record carries. A record with any other is a contract mismatch.
KEYS = frozenset({"id", "zone_id", "building_segment", "type", "name", "values", "sources"})
COMMON = ("floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m")
#: Each type's values, as Ruby's `FoundationInterface::Segment::TYPES` lists them.
TYPES: dict[str, tuple[str, ...]] = {
    "heated_basement": (*COMMON, "depth_below_grade_m", "wall_u_w_m2k"),
    "slab_on_grade": COMMON,
    "suspended_floor": (
        *COMMON,
        "crawlspace_wall_height_m",
        "crawlspace_wall_u_w_m2k",
        "crawlspace_floor_u_w_m2k",
        "vent_opening_m2",
    ),
}
#: The values that may be 0; every other must be above 0.
MAY_BE_ZERO = frozenset({"depth_below_grade_m", "crawlspace_wall_height_m", "vent_opening_m2"})
#: Where a value comes from, as Ruby's `Segment::ENTERED`, `Segment::MODEL` and `Segment::DEFAULT` name it.
SOURCES = frozenset({"entered", "model", "default"})


@dataclass(frozen=True)
class FoundationRecord:
    #: `<Segment export identifier>_foundation_<n>`, also the honeybee-ph foundation identifier.
    id: str
    #: The Room the interface goes on: one exported Zone of its Building Segment.
    zone_id: str
    building_segment: str
    type: str
    name: str
    #: Each of the type's values, in the type's order.
    values: tuple[tuple[str, float], ...]
    #: Where each value comes from, in the same order.
    sources: tuple[tuple[str, str], ...]

    @classmethod
    def read(cls, raw: Mapping[str, object]) -> FoundationRecord:
        identifier = as_text(raw.get("id"), "foundation interface id")
        label = f"foundation interface {identifier}"
        if unknown := sorted(set(raw) - KEYS):
            raise RecordError(f"{label} has unknown fields: {', '.join(unknown)}")
        kind = raw.get("type")
        if not isinstance(kind, str) or kind not in TYPES:
            raise RecordError(f"{label} type must be one of {', '.join(TYPES)}")
        keys = TYPES[kind]
        values = _map(raw.get("values"), keys, f"{label} values")
        sources = _map(raw.get("sources"), keys, f"{label} sources")
        numbers = []
        for key in keys:
            number = as_number(values[key], f"{label} {key}")
            if number < 0 or (number == 0 and key not in MAY_BE_ZERO):
                raise RecordError(f"{label} {key} must be {'0 or more' if key in MAY_BE_ZERO else 'above 0'}")
            numbers.append((key, number))
            if not isinstance(sources[key], str) or sources[key] not in SOURCES:
                raise RecordError(f"{label} {key} source must be one of {', '.join(sorted(SOURCES))}")
        return cls(
            identifier,
            as_text(raw.get("zone_id"), f"{label} zone_id"),
            as_text(raw.get("building_segment"), f"{label} building_segment"),
            kind,
            as_text(raw.get("name"), f"{label} name"),
            tuple(numbers),
            tuple((key, str(sources[key])) for key in keys),
        )


def _map(value: object, keys: tuple[str, ...], label: str) -> Mapping[str, object]:
    """An object with exactly `keys`."""
    if not isinstance(value, dict) or sorted(value) != sorted(keys):
        raise RecordError(f"{label} must hold exactly {', '.join(keys)}")
    return value
