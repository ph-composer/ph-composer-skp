# frozen_string_literal: true

# One feature owns what a Zone's Program, occupancy and airtightness put in the energy model. Its first
# contribution is the Airtightness section of the Building Segment settings: a blower-door test result and a wind
# exposure stored as its structured extension on each Segment, the read other features take it from, and its
# export into each Room's Infiltration and the honeybee-ph BldgSegment. It requires Zones, which owns the Segment,
# its settings dialog and Save, Spaces, whose net volume an n50 result converts over, and Certification, which
# later Program stages read; no file of theirs names it (context/EXTENSIBILITY.md, "Building Segment settings").
#
#   airtightness.rb   the extension: its three fields, their values and defaults, and the read with defaults
#   conversion.rb     pure: a test result to the Infiltration flow PHX reads back as that result
#   export.rb         the export section: one record per exported Zone of a Segment with settings
#
# Its catalog is three record kinds, the Model's two defaults and PH-Composer's residential defaults:
#
#   schedule.rb         the Schedule kind, its PH forms and the pure 24-hour profile
#   equipment_types.rb  the fourteen honeybee-ph device types an Equipment Set's device may be
#   program.rb          the Program kind's eight loads, and the Equipment Set kind
#   default_program.rb  the frozen residential default Program, its Schedules and the default Equipment Set
#   settings.rb         the Model's default Program and Equipment Set
#   store.rb            reads over stored records and unwritten defaults; writing a default's bundle
#   operations.rb       create, edit, duplicate, delete, devices, reset and the defaults update
#   inventory.rb        the list and all reads, with what uses each record
#   declarations.rb     the actions, queries and codes
#   library_kinds.rb    the programs, schedules and equipment_sets library kinds; a Program copies with its Schedules
#
# Occupancy: Dwellings, each Zone's assignment and Single dwelling per Building Segment:
#
#   occupancy.rb               the Dwelling kind and the two extensions, on Zones and on Segments
#   occupancy_state.rb         the Zones, Segments and Dwellings an occupancy action or read starts from
#   assignments.rb             assign a Program, a Dwelling, counts and an Equipment Set, through Zones' participant
#   single_dwelling.rb         the contributor to Zones' settings Save that switches Single dwelling, and its preview
#   derive/occupancy.rb        pure: effective Program and Dwelling, counts, people, lighting, ventilation, set points
#   missing_values.rb          pure: why a Zone's people, lighting or ventilation is unknown, for the view's "?"
#   room_geometry.rb           each live Zone's Floor Face area and volume, which Program values multiply
#   occupancy_reads.rb         the programs.zones and programs.dwellings reads, with their findings
#   occupancy_declarations.rb  what occupancy registers
#
# The Program export: every Program, Schedule, Dwelling and Equipment Set an exported Zone uses, into the HBJSON:
#
#   ruleset_export.rb    pure: a Schedule's PH form as the honeybee ScheduleRuleset it writes
#   export_plan.rb       pure: the ProgramTypes, Rooms, Schedules and Segment set points, and the export's findings
#   program_export.rb    the four export sections, read from the snapshot
#   program_report.rb    the export report's set points and Dwellings
#   export_preflight.rb  the same findings read live, with a locate into the Zones / Programs view
#
# Multifamily lighting and plug loads: a residential Segment's five annual loads under Phius's multifamily rules
# (2024 Certification Guidebook, N-7), from its Dwellings, a common-area type per Space and its settings:
#
#   multifamily/common_area_types.rb  the N-7 room types' hours, lighting power and plug loads
#   multifamily/elevators.rb          the ENERGY STAR elevator energy by units and stories served
#   multifamily/settings.rb           the Segment extension: method, fixtures, garage, elevators, areas, typed results
#   multifamily/common_areas.rb       the Space extension and common_areas.assign
#   multifamily/loads.rb              pure: the five loads with their parts and what is missing
#   multifamily/workbook_list.rb      pure: the values to type into the Phius workbook
#   multifamily/reads.rb              what the reads gather: the Segment's Dwellings, Spaces and settings
#   multifamily/declarations.rb       what it registers
#   multifamily/export_loads.rb       pure: what the Program export writes and finds for a Segment on Multifamily
#
# The panel half is html/features/programs/airtightness.js, occupancy.js and zones_view.js (the Zones /
# Programs view).
module PhComposer
  module Programs
    FEATURE_ID = "ph_composer.programs"
  end
end

require_relative "conversion"
require_relative "airtightness"
require_relative "export"
require_relative "schedule"
require_relative "equipment_types"
require_relative "program"
require_relative "occupancy"
require_relative "default_program"
require_relative "settings"
require_relative "store"
require_relative "operations"
require_relative "inventory"
require_relative "declarations"
require_relative "library_kinds"
require_relative "words"
require_relative "occupancy_state"
require_relative "derive/occupancy"
require_relative "assignments"
require_relative "single_dwelling"
require_relative "segment_defaults"
require_relative "missing_values"
require_relative "room_geometry"
require_relative "occupancy_reads"
require_relative "occupancy_declarations"
require_relative "multifamily/common_area_types"
require_relative "multifamily/elevators"
require_relative "multifamily/settings"
require_relative "multifamily/loads"
require_relative "multifamily/workbook_list"
require_relative "multifamily/reads"
require_relative "multifamily/common_areas"
require_relative "multifamily/declarations"
require_relative "multifamily/export_loads"
require_relative "ruleset_export"
require_relative "export_plan"
require_relative "export_preflight"
require_relative "program_report"
require_relative "program_export"

module PhComposer
  module Programs
    # The namespace takes `ph_composer.programs.airtightness`, so the read is `.airtightness.get`.
    READ = "#{FEATURE_ID}.airtightness.get"
    SEGMENT_ID = SchemaShapes.id("bsg", "The Building Segment.").freeze
    VALUES = SchemaShapes.object({
      "basis" => { "type" => "string", "enum" => Airtightness::BASES,
                   "description" => "n50 (air changes per hour) or q50 (m³/h per m² of envelope), at 50 Pa." },
      "value" => { "type" => %w[number null],
                   "description" => "The test result in the basis's unit; null when there is none." },
      "wind_exposure" => { "type" => "string", "enum" => Airtightness::WIND_EXPOSURES }
    }).freeze
    READ_RESULT = SchemaShapes.object({
      "id" => SEGMENT_ID,
      "values" => SchemaShapes.described(VALUES, "The three settings: the stored payload when it is understood, " \
                                                 "else the defaults."),
      "stored" => { "type" => "boolean", "description" => "Whether the values are a stored payload." },
      "extension_status" => { "type" => %w[string null],
                              "description" => "The stored envelope's status, as a record read reports it; null " \
                                               "when the Segment has none." }
    }).freeze
    CODES = {
      "airtightness.no_exposed_face" => "A Building Segment with an airtightness test result has no Outdoors or " \
                                        "Ground Face, so PHX would read no infiltration.",
      "airtightness.no_net_volume" => "A Building Segment with an n50 test result has no Space net volume to " \
                                      "convert it over.",
      "programs.value_missing" => "A Program, or an Equipment Set, an exported Zone uses lacks a value its " \
                                  "honeybee ProgramType needs, or is not in the Model.",
      "programs.set_points_inverted" => "A Program's heating set point is above its cooling set point.",
      "programs.rule_without_dwelling" => "A Zone in no Dwelling uses a Program whose Phius rules work over a " \
                                          "Dwelling, so it exports as one unit with no occupants.",
      "programs.no_floor_area" => "A Dwelling on a Phius rule Program has no Floor Face area, so its rule loads " \
                                  "export at 0 per m².",
      "programs.floor_area_short" => "A Zone whose Program sets a value per floor area has no Floor Face, or has " \
                                     "Spaces with more floor than its Floor Faces, which are all the value " \
                                     "multiplies.",
      "programs.zone_volume_open" => "A Zone whose Program sets air changes has Faces that do not close " \
                                     "as one solid, so its airflow can export wrong.",
      "programs.counts_missing" => "A Dwelling whose Zones use a Phius rule has no bedrooms or occupants, so it " \
                                   "exports with none.",
      "programs.equipment_set_non_residential" => "A Zone carries an Equipment Set in a non-residential Building " \
                                                  "Segment, where PHX drops the devices.",
      "programs.text_left_out" => "A name or comment that reads as a local file path stayed in the Model."
    }.freeze

    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1,
                                             :requires => ["ph_composer.zones", "ph_composer.spaces",
                                                           "ph_composer.certification", "ph_composer.library"])
      CODES.each { |code, description| feature.code(code, :description => description) }
      feature.extension(Airtightness::EXTENSION)
      feature.query(READ, :description => "One Building Segment's airtightness settings, with the defaults where " \
                                          "it has none.",
                          :params => SchemaShapes.object({ "id" => SEGMENT_ID }), :result => READ_RESULT,
                          :refuses => %w[target.not_found record.unreadable],
                          :examples => [{ "id" => "bsg_Ab12Cd34Ef56" }]) do |request|
        Airtightness.read(request, request.params.fetch("id"))
      end
      AirtightnessExport.install(feature)
      [Schedule::KIND, Program::KIND, EquipmentSet::KIND, Dwelling::KIND].each { |kind| feature.record_kind(kind) }
      Settings.install(feature)
      Declarations.install(feature)
      LibraryKinds.install(feature)
      OccupancyDeclarations.install(feature)
      ProgramPreflight.install(feature)
      ProgramExport.install(feature)
      Multifamily::Declarations.install(feature)
    end
  end
end
