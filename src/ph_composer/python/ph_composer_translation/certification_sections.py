"""Each exported Building Segment's Phius certification settings on its honeybee-ph `BldgSegment` (Ruby
`features/certification/export.rb`; context/EXTENSIBILITY.md, "Building Segment settings").

One record per exported Building Segment, named by its `bseg_` export identifier, which is the identifier of the
one `BldgSegment` its Rooms share. Ruby has applied the defaults; this maps each choice to honeybee-ph's
`PhiusCertification` enum and sets it on that shared object, attached at `SEGMENT`, so the `Site` the Site
section set is kept. The number of floors sets `num_floor_levels`, 1 where none was entered. The source energy and CO2e
factors are on the `BldgSegment` too, not on the `Site`, so each Segment's Variant gets its own: Ruby has worked out
each number, and PHX keeps its own default for every fuel no record names. The performance limits set where the four
space conditioning limits come from, `localization_selection_type` (2 entered, 1 METr's "Calculate from climate data"),
and, when entered, the four `PHIUS2021_*` values in kWh/m2 a year and W/m2, which PHX writes to METr unconverted. The
source energy limit has no honeybee-ph field and reaches the result alone. Conformance reads the values back from the
reloaded model.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

from . import stack
from .contract import JSONValue, RecordError, as_number, as_text, whole
from .sections import SEGMENT, Attachment, Inputs, Section

CERTIFICATION_SECTION_ID = "ph_composer.certification.export.segments"
#: Each record field, the `PhiusCertification` attribute it sets, and honeybee-ph's value for each of its values
#: (honeybee_ph/phius.py). Ruby's `Certification::Segment::CHOICES` lists the same values, and
#: its `Program::ALL` the same honeybee-ph program values.
FIELDS: dict[str, tuple[str, dict[str, str]]] = {
    "category": (
        "building_category_type",
        {"residential": "1-RESIDENTIAL BUILDING", "non_residential": "2-NON-RESIDENTIAL BUILDING"},
    ),
    "program": (
        "certification_program",
        {
            "phius_2024_core": "9-PHIUS 2024 CORE",
            "phius_2024_zero": "10-PHIUS 2024 ZERO",
            "phius_2021_core": "7-PHIUS 2021 CORE",
            "phius_2021_zero": "8-PHIUS 2021 ZERO",
            "phius_2018_core": "5-PHIUS 2018 CORE",
            "phius_2018_zero": "6-PHIUS 2018 ZERO",
            "phius_2018": "3-PHIUS 2018",
            "phius_2015": "2-PHIUS 2015",
        },
    ),
    "use": (
        "building_use_type",
        {
            "residential": "1-RESIDENTIAL",
            "office_administrative": "4-OFFICE/ADMINISTRATIVE BUILDING",
            "school": "5-SCHOOL",
            "other": "6-OTHER",
            "undefined_unfinished": "7-UNDEFINED/UNFINISHED",
        },
    ),
    "status": (
        "building_status",
        {"in_planning": "1-IN_PLANNING", "under_construction": "2-UNDER_CONSTRUCTION", "complete": "3-COMPLETE"},
    ),
    "type": (
        "building_type",
        {"new_construction": "1-NEW_CONSTRUCTION", "retrofit": "2-RETROFIT", "mixed": "3-MIXED"},
    ),
}
#: The record field that sets `BldgSegment.is_certified`.
CERTIFIED = "certified"
#: The record field that sets `num_floor_levels`, and what a Segment with none entered exports. Ruby's
#: `Certification::Segment` names the same two.
FLOORS = "number_of_floors"
DEFAULT_FLOORS = 1
#: The record field that holds one row of factors per fuel, and the note on where the entered ones come from.
FACTORS = "energy_factors"
FACTOR_NOTE = "energy_factor_source"
#: Each fuel's name in PHX's factor tables (PHX/model/phx_site.py). PHX ignores a name it does not have.
FUELS: dict[str, str] = {"electricity": "ELECTRICITY_MIX", "natural_gas": "NATURAL_GAS", "lpg": "LPG"}
#: Each factor of a row, the `BldgSegment` collection it goes in, and the unit PHX writes with it.
FACTOR_KINDS: dict[str, tuple[str, str]] = {
    "source_energy": ("source_energy_factors", "kWh/kWh"),
    "co2e_g_kwh": ("co2e_factors", "g/kWh"),
}
#: The record fields for the limits. Ruby's `Certification::Limits` names the same choices and limits.
LIMITS_FROM = "limits_from"
LIMITS = "limits"
#: Each choice's `localization_selection_type`: 2 is METr's and WUFI-Passive's user defined, 1 METr's "Calculate from
#: climate data".
SELECTION: dict[str, int] = {"entered": 2, "climate_data": 1}
#: Each space conditioning limit and the `PhiusCertification` attribute it sets.
SPACE_CONDITIONING: dict[str, str] = {
    "heating_demand": "PHIUS2021_heating_demand",
    "cooling_demand": "PHIUS2021_cooling_demand",
    "heating_load": "PHIUS2021_heating_load",
    "cooling_load": "PHIUS2021_cooling_load",
}
#: The source energy limit by its basis, one per record.
SOURCE_ENERGY = ("source_energy_per_person", "source_energy_per_floor_area")


@dataclass(frozen=True)
class FuelFactors:
    fuel: str
    #: Each factor and whether it was entered, by its name in `FACTOR_KINDS`.
    values: tuple[tuple[str, float, bool], ...]


@dataclass(frozen=True)
class LimitRow:
    limit: str
    #: None where METr calculates it, or a source energy limit not entered.
    value: float | None
    entered: bool
    note: str | None


@dataclass(frozen=True)
class CertificationRecord:
    identifier: str
    export_identifier: str
    name: str
    certified: bool
    #: Each choice's honeybee-ph value, by record field.
    values: tuple[tuple[str, str], ...]
    #: As entered, or None.
    floors: int | None
    factors: tuple[FuelFactors, ...]
    factor_note: str | None
    limits_from: str
    limits: tuple[LimitRow, ...]


def _value(enum: Any) -> str:
    """The value of honeybee-ph's enum as its `to_dict` stores it."""
    return str(enum.value)


def _factor_row(row: FuelFactors) -> JSONValue:
    """One fuel's factors as the result reports them."""
    fields: dict[str, JSONValue] = {"fuel": row.fuel}
    for kind, value, entered in row.values:
        fields[kind] = value
        fields[f"{kind}_entered"] = entered
    return fields


def _check_factors(segment: Any, rows: JSONValue) -> None:
    """Every reported factor is on the reloaded Building Segment."""
    for row in rows if isinstance(rows, list) else []:
        if not isinstance(row, dict):
            raise ValueError("a factor row is not an object")
        for kind, (collection, _unit) in FACTOR_KINDS.items():
            actual = getattr(segment, collection).get_factor(FUELS[str(row.get("fuel"))]).value
            if actual != row.get(kind):
                raise ValueError(
                    f"Building Segment {segment.identifier} {row.get('fuel')} {kind} is {actual}, "
                    f"not {row.get(kind)} as set"
                )


def _check_limits(segment: Any, row: Mapping[str, JSONValue]) -> None:
    """The reloaded Building Segment says where its limits come from and carries every space conditioning limit
    set."""
    certification = segment.phius_certification
    selection = SELECTION.get(str(row.get(LIMITS_FROM)))
    if certification.localization_selection_type != selection:
        raise ValueError(
            f"Building Segment {segment.identifier} localization_selection_type is "
            f"{certification.localization_selection_type}, not {selection} as set"
        )
    limits = row.get(LIMITS)
    for limit in limits if isinstance(limits, list) else []:
        if not isinstance(limit, dict):
            raise ValueError("a limit row is not an object")
        attribute = SPACE_CONDITIONING.get(str(limit.get("limit")))
        if attribute is None or limit.get("value") is None:
            continue
        if getattr(certification, attribute) != limit.get("value"):
            raise ValueError(
                f"Building Segment {segment.identifier} {attribute} is {getattr(certification, attribute)}, "
                f"not {limit.get('value')} as set"
            )


def _exported_floors(record: CertificationRecord) -> int:
    """The number of floors the Segment exports with."""
    return DEFAULT_FLOORS if record.floors is None else record.floors


def _factors(raw: object, label: str) -> tuple[FuelFactors, ...]:
    """One row for each fuel of `FUELS`, in any order."""
    rows = []
    for row in raw if isinstance(raw, list) else []:
        fuel = row.get("fuel") if isinstance(row, dict) else None
        if not isinstance(fuel, str) or fuel not in FUELS:
            raise RecordError(f"{label} fuel must be one of {', '.join(FUELS)}")
        values = []
        for kind in FACTOR_KINDS:
            entered = row.get(f"{kind}_entered")
            if not isinstance(entered, bool):
                raise RecordError(f"{label} {fuel} {kind}_entered must be true or false")
            value = as_number(row.get(kind), f"{label} {fuel} {kind}")
            if value < 0 or (value == 0 and kind == "source_energy"):
                raise RecordError(
                    f"{label} {fuel} {kind} must be {'greater than 0' if kind == 'source_energy' else '0 or more'}"
                )
            values.append((kind, value, entered))
        rows.append(FuelFactors(fuel, tuple(values)))
    if sorted(row.fuel for row in rows) != sorted(FUELS):
        raise RecordError(f"{label} must hold one row for each of {', '.join(FUELS)}")
    return tuple(rows)


def _limits(raw: object, limits_from: str, label: str) -> tuple[LimitRow, ...]:
    """The four space conditioning limits, each with a value unless METr calculates them, and one source energy
    limit, in any order."""
    rows = []
    for row in raw if isinstance(raw, list) else []:
        limit = row.get("limit") if isinstance(row, dict) else None
        if not isinstance(limit, str) or limit not in (*SPACE_CONDITIONING, *SOURCE_ENERGY):
            raise RecordError(f"{label} limit must be one of {', '.join((*SPACE_CONDITIONING, *SOURCE_ENERGY))}")
        entered = row.get("entered")
        note = row.get("note")
        if not isinstance(entered, bool) or (note is not None and not isinstance(note, str)):
            raise RecordError(f"{label} {limit} entered must be true or false, and its note text or null")
        calculated = limit in SPACE_CONDITIONING and limits_from == "climate_data"
        value = row.get("value")
        if calculated or (value is None and limit in SOURCE_ENERGY):
            if value is not None or entered:
                raise RecordError(f"{label} {limit} must have no value")
            rows.append(LimitRow(limit, None, False, note))
            continue
        number = as_number(value, f"{label} {limit}")
        if number < 0:
            raise RecordError(f"{label} {limit} must be 0 or more")
        rows.append(LimitRow(limit, number, entered, note))
    space = sorted(row.limit for row in rows if row.limit in SPACE_CONDITIONING)
    if space != sorted(SPACE_CONDITIONING) or sum(row.limit in SOURCE_ENERGY for row in rows) != 1:
        raise RecordError(f"{label} must hold the four space conditioning limits and one source energy limit")
    return tuple(rows)


class CertificationSection(Section[CertificationRecord, CertificationRecord]):
    id = CERTIFICATION_SECTION_ID
    versions = frozenset({5})
    object_type = CertificationRecord
    attaches = Attachment(SEGMENT, lambda item: item.export_identifier)

    def read(self, raw: Mapping[str, object]) -> CertificationRecord:
        identifier = as_text(raw.get("id"), "certification id")
        export_identifier = as_text(raw.get("export_identifier"), f"certification {identifier} export_identifier")
        certified = raw.get(CERTIFIED)
        if not isinstance(certified, bool):
            raise RecordError(f"certification {identifier} {CERTIFIED} must be true or false")
        values = []
        for field, (_attribute, choices) in FIELDS.items():
            value = raw.get(field)
            if not isinstance(value, str) or value not in choices:
                raise RecordError(f"certification {identifier} {field} must be one of {', '.join(choices)}")
            values.append((field, choices[value]))
        if FLOORS not in raw:
            raise RecordError(f"certification {identifier} {FLOORS} is missing")
        entered = raw[FLOORS]
        floors = None if entered is None else whole(entered, f"certification {identifier} {FLOORS}", minimum=1)
        name = as_text(raw.get("name"), f"certification {identifier} name")
        factors = _factors(raw.get(FACTORS), f"certification {identifier} {FACTORS}")
        note = raw.get(FACTOR_NOTE)
        if note is not None and not isinstance(note, str):
            raise RecordError(f"certification {identifier} {FACTOR_NOTE} must be text or null")
        limits_from = raw.get(LIMITS_FROM)
        if not isinstance(limits_from, str) or limits_from not in SELECTION:
            raise RecordError(f"certification {identifier} {LIMITS_FROM} must be one of {', '.join(SELECTION)}")
        limits = _limits(raw.get(LIMITS), limits_from, f"certification {identifier} {LIMITS}")
        return CertificationRecord(
            identifier, export_identifier, name, certified, tuple(values), floors, factors, note, limits_from, limits
        )

    def translate(self, record: CertificationRecord, inputs: Inputs) -> CertificationRecord:
        return record

    def attach(self, host: Any, objects: Sequence[CertificationRecord]) -> None:
        """Sets the choices on the `PhiusCertification` of the one `BldgSegment` the Segment's Rooms share, its number
        of floors and its factors."""
        if len(objects) != 1:
            raise RecordError(f"Building Segment {host.identifier} has more than one certification record")
        record = objects[0]
        host.is_certified = record.certified
        certification = host.phius_certification
        for field, value in record.values:
            setattr(certification, FIELDS[field][0], value)
        host.num_floor_levels = _exported_floors(record)
        certification.localization_selection_type = SELECTION[record.limits_from]
        for limit in record.limits:
            if limit.limit in SPACE_CONDITIONING and limit.value is not None:
                setattr(certification, SPACE_CONDITIONING[limit.limit], limit.value)
        library = stack.load("honeybee_ph_standards.sourcefactors.factors")
        for row in record.factors:
            for kind, value, _entered in row.values:
                collection, unit = FACTOR_KINDS[kind]
                factor = library.Factor(FUELS[row.fuel], value)
                # Factor's constructor would write the unit in capitals, and PHX copies it to the WUFI XML.
                factor.unit = unit
                getattr(host, collection).add_factor(factor)

    def result_fields(self, objects: Mapping[str, CertificationRecord]) -> Mapping[str, JSONValue]:
        rows: list[JSONValue] = [
            {
                "export_identifier": item.export_identifier,
                "name": item.name,
                CERTIFIED: item.certified,
                **dict(item.values),
                FLOORS: _exported_floors(item),
                f"{FLOORS}_entered": item.floors is not None,
                FACTORS: [_factor_row(row) for row in item.factors],
                FACTOR_NOTE: item.factor_note,
                LIMITS_FROM: item.limits_from,
                LIMITS: [
                    {"limit": row.limit, "value": row.value, "entered": row.entered, "note": row.note}
                    for row in item.limits
                ],
            }
            for _identifier, item in sorted(objects.items())
        ]
        return {"building_segments": rows}

    def conformance(self, model: Any, fields: Mapping[str, JSONValue]) -> None:
        """Every reported Building Segment is in the reloaded model and carries the values set."""
        segments = {
            segment.identifier: segment for segment in (room.properties.ph.ph_bldg_segment for room in model.rooms)
        }
        rows = fields.get("building_segments")
        for row in rows if isinstance(rows, list) else []:
            if not isinstance(row, dict):
                raise ValueError("a certification row is not an object")
            segment = segments.get(str(row.get("export_identifier")))
            if segment is None:
                raise ValueError(f"Building Segment {row.get('export_identifier')} is not in the model")
            if getattr(segment, "is_certified", None) != row.get(CERTIFIED):
                raise ValueError(
                    f"Building Segment {segment.identifier} {CERTIFIED} is "
                    f"{getattr(segment, 'is_certified', None)}, not {row.get(CERTIFIED)} as set"
                )
            for field, (attribute, _choices) in FIELDS.items():
                actual = _value(getattr(segment.phius_certification, attribute))
                if actual != row.get(field):
                    raise ValueError(
                        f"Building Segment {segment.identifier} {field} is {actual}, not {row.get(field)} as set"
                    )
            if segment.num_floor_levels != row.get(FLOORS):
                raise ValueError(
                    f"Building Segment {segment.identifier} {FLOORS} is {segment.num_floor_levels}, "
                    f"not {row.get(FLOORS)} as set"
                )
            _check_factors(segment, row.get(FACTORS))
            _check_limits(segment, row)
