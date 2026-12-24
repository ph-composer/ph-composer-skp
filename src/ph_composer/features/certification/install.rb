# frozen_string_literal: true

# One feature owns Phius certification: the Phius certification section of the Building Segment settings, stored
# as its structured extension on each Segment, the read other features take it from, and its export to the
# honeybee-ph BldgSegment. It requires Zones, which owns the Segment, its settings dialog and Save; no Zones file
# names it (context/EXTENSIBILITY.md, "Building Segment settings").
#
#   program.rb          the certification programs and the facts of each
#   energy_factors.rb   the source energy and CO2e factors: the program's, or the entered number in its place
#   limits.rb           the performance limits: entered, or left to METr to calculate from climate data
#   segment.rb          the extension: its fields, their values and defaults, and the read with defaults applied
#   export.rb           the export section, one record per exported Building Segment, and its part of the report
#   factor_report.rb    the factors in that part of the report, and where they come from
#   limit_report.rb     the limits in that part of the report, and where they come from
#   shared_faces_report.rb the shared boundary areas by Segment pair in that part of the report
#   preflight.rb        the warnings for the number of floors, the factors, the limits and the WUFI-Passive program
#
# The panel half is html/features/certification/section.js.
module PhComposer
  module Certification
    FEATURE_ID = "ph_composer.certification"
    FLOORS_NOT_SET = "certification.floors_not_set"
    FACTOR_MISMATCH = "certification.energy_factor_mismatch"
    FACTOR_NOT_PUBLISHED = "certification.energy_factor_not_published"
    LIMITS_NOT_ENTERED = "certification.limits_not_entered"
    NONE_CERTIFIED = "certification.none_certified"
    LIMITS_CALCULATED = "certification.limits_calculated"
    PROGRAM_NOT_IN_WUFI = "certification.program_not_in_wufi"
  end
end

require_relative "program"
require_relative "energy_factors"
require_relative "limits"
require_relative "segment"
require_relative "preflight"
require_relative "factor_report"
require_relative "limit_report"
require_relative "shared_faces_report"
require_relative "export"

module PhComposer
  module Certification
    # The namespace takes `ph_composer.certification.segment`, so the read is `.segment.get`.
    READ = "#{FEATURE_ID}.segment.get"
    SEGMENT_ID = SchemaShapes.id("bsg", "The Building Segment.").freeze
    # Each limit in SI and each note. The source energy limit has one field per basis: per person, residential, and
    # per floor area, non-residential.
    SOURCE_ENERGY_BASIS = { "residential" => " per person, for a residential Segment",
                            "non_residential" => " per floor area, for a non-residential Segment" }.freeze
    LIMIT_FIELDS = Limits::ALL.to_h do |limit|
      basis = SOURCE_ENERGY_BASIS[Limits::SOURCE_ENERGY.key(limit)]
      [limit.field, { "type" => %w[number null], "minimum" => 0,
                      "x-unit" => Units.label(:quantity => limit.quantity, :system => "SI"),
                      "description" => "The #{limit.label.downcase} limit#{basis} from the project's Phius " \
                                       "calculator; null while none is entered." }]
    end.merge(Limits::NOTE_FIELDS.to_h do |field|
      [field, { "type" => %w[string null],
                "description" => "Where the entered #{field.delete_suffix('_note').tr('_', ' ')} limit comes " \
                                 "from, as free text; null when there is no note." }]
    end).freeze
    CERTIFIED_FIELD = {
      Segment::CERTIFIED => {
        "type" => "boolean",
        "description" => "Whether this Building Segment is in Passive House certification scope. " \
                         "Defaults to true when omitted. Faces shared between two certified Segments export " \
                         "as Zone 1 (excluded from envelope area); Faces shared with a non-certified Segment " \
                         "export as Space with the same inner conditions (code -3, included in envelope area). A " \
                         "non-certified Segment has no METr or WUFI-Passive case of its own; it still shades and " \
                         "borders the certified ones. At least one exported Segment must be certified."
      }
    }.freeze
    VALUES = SchemaShapes.object(CERTIFIED_FIELD.merge(Segment::CHOICES.to_h do |field, values|
      [field, { "type" => "string", "enum" => values }]
    end).merge(
      Segment::FLOORS => { "type" => %w[integer null], "minimum" => 1,
                           "description" => "The number of total full-height floors, a basement included; null while " \
                                            "none is entered, which exports as #{Segment::DEFAULT_FLOORS}." }
    ).merge(EnergyFactors::ENTERED.to_h do |field, (fuel, kind)|
      co2e = kind == EnergyFactors::CO2E
      [field, { "type" => %w[number null], "x-unit" => co2e ? "g/kWh" : "kWh/kWh",
                (co2e ? "minimum" : "exclusiveMinimum") => 0,
                "description" => "The #{EnergyFactors::KINDS.fetch(kind)} of #{EnergyFactors::FUELS.fetch(fuel)} " \
                                 "entered in place of the certification program's; null while the program's applies." }]
    end).merge(
      EnergyFactors::NOTE => { "type" => %w[string null],
                               "description" => "Where the entered factors come from, as free text; null when there " \
                                                "is no note." },
      Limits::FROM => { "type" => "string", "enum" => Limits::FROM_CHOICES,
                        "description" => "Where the space conditioning limits come from: `entered`, the limits " \
                                         "below, or `climate_data`, which exports none and has METr calculate them " \
                                         "from the climate data. Left out, it reads `entered`." }
    ).merge(LIMIT_FIELDS)).freeze
    EXPORTED_FACTORS = {
      "type" => "array", "description" => "The factors the Segment exports, one row per fuel: the certification " \
                                          "program's for a site in the United States, or the number entered.",
      "items" => SchemaShapes.object({ "fuel" => { "type" => "string", "enum" => EnergyFactors::FUELS.keys } }.merge(
        EnergyFactors::KINDS.keys.to_h { |kind| [kind, { "type" => "number" }] },
        EnergyFactors::KINDS.keys.to_h { |kind| ["#{kind}_entered", { "type" => "boolean" }] }
      ))
    }.freeze
    EXPORTED_LIMITS = {
      "type" => "array", "description" => "The limits the Segment exports: the four space conditioning limits, then " \
                                          "the source energy limit of its category. Under `climate_data` the four " \
                                          "carry no value. One not entered carries honeybee-ph's default, and a " \
                                          "source energy limit not entered carries null.",
      "items" => SchemaShapes.object({
        "limit" => { "type" => "string", "enum" => Limits::ALL.map(&:id) },
        "value" => { "type" => %w[number null] }, "entered" => { "type" => "boolean" },
        "note" => { "type" => %w[string null] }
      })
    }.freeze
    READ_RESULT = SchemaShapes.object({
      "id" => SEGMENT_ID,
      "values" => SchemaShapes.described(VALUES, "The settings: the stored payload when it is understood, " \
                                                 "else the defaults."),
      "stored" => { "type" => "boolean", "description" => "Whether the values are a stored payload." },
      "extension_status" => { "type" => %w[string null],
                              "description" => "The stored envelope's status, as a record read reports it; null " \
                                               "when the Segment has none." },
      "energy_factors" => EXPORTED_FACTORS, "limits" => EXPORTED_LIMITS
    }).freeze

    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1, :requires => ["ph_composer.zones"])
      feature.extension(Segment::EXTENSION)
      feature.query(READ, :description => "One Building Segment's Phius certification settings, with the defaults " \
                                          "where it has none, and the source energy and CO2e factors and the " \
                                          "performance limits it exports.",
                          :params => SchemaShapes.object({ "id" => SEGMENT_ID }), :result => READ_RESULT,
                          :refuses => %w[target.not_found record.unreadable],
                          :examples => [{ "id" => "bsg_Ab12Cd34Ef56" }]) do |request|
        read = Segment.read(request, request.params.fetch("id"))
        read.merge("energy_factors" => EnergyFactors.rows(read.fetch("values")),
                   "limits" => Limits.rows(read.fetch("values")))
      end
      Preflight.install(feature)
      SegmentExport.install(feature)
    end
  end
end
