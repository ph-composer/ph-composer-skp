"""The sections and exporters this build carries, listed by hand like the Ruby composition root.

A feature that translates adds its section here; a new exporter adds its registration. Nothing else in
the package changes. Core orchestration names no exporter: each is reached by its registered name.
"""

from __future__ import annotations

from typing import Any

from .airtightness_sections import AirtightnessSection
from .certification_sections import CertificationSection
from .constructions import ConstructionSection
from .door_sections import DoorSection, OpaqueInstallSection
from .ducting_sections import DuctingSection
from .exporters import Exporter
from .foundation_sections import FoundationSection
from .material_sources import MaterialSourcesSection
from .mechanical_sections import (
    ElectricHeaterSection,
    FanSection,
    HeatPumpSection,
    HotWaterSection,
    PhotovoltaicSection,
    PumpSection,
    VentilationSection,
)
from .mechanical_segment_sections import MechanicalSegmentSection
from .metr_exporter import METR
from .model_metadata import ModelMetadataSection
from .model_sections import FaceSection, ZoneSection
from .piping_sections import PipingSection
from .program_sections import ProgramTypeSection, RoomProgramSection, ScheduleSection, SetPointSection
from .project_sections import ProjectDetailsSection
from .sections import Section
from .shade_sections import ShadeSection
from .site_sections import SiteSection
from .space_sections import SpaceSection
from .thermal_bridge_sections import ThermalBridgeSection
from .window_sections import ApertureSection, WindowConstructionSection
from .wufi_exporter import WUFI

SECTIONS: tuple[Section[Any, Any], ...] = (
    ConstructionSection(),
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
    ModelMetadataSection(),
    ProjectDetailsSection(),
    SpaceSection(),
    ThermalBridgeSection(),
    AirtightnessSection(),
    ScheduleSection(),
    ProgramTypeSection(),
    RoomProgramSection(),
    SetPointSection(),
    MechanicalSegmentSection(),
    ShadeSection(),
    VentilationSection(),
    HotWaterSection(),
    PipingSection(),
    DuctingSection(),
    HeatPumpSection(),
    ElectricHeaterSection(),
    PumpSection(),
    FanSection(),
    PhotovoltaicSection(),
)
EXPORTERS: tuple[Exporter, ...] = (METR, WUFI)
