# frozen_string_literal: true

# One feature owns Phius certification: the Phius certification section of the Building Segment settings, stored
# as its structured extension on each Segment, the read other features take it from, and its export to the
# honeybee-ph BldgSegment. It requires Zones, which owns the Segment, its settings dialog and Save; no Zones file
# names it (context/EXTENSIBILITY.md, "Building Segment settings").
#
#   program.rb          the certification programs and the facts of each
#   energy_factors.rb   the source energy and CO2e factors: the program's, or the entered number in its place
#   segment.rb          the extension: its fields, their values and defaults, and the read with defaults applied
#   export.rb           the export section, one record per exported Building Segment, and its part of the report
#   factor_report.rb    the factors in that part of the report, and where they come from
#   preflight.rb        the warnings for the number of floors and the factors
#
# The panel half is html/features/certification/section.js.
module PhComposer
  module Certification
    FEATURE_ID = "ph_composer.certification"
    FLOORS_NOT_SET = "certification.floors_not_set"
    FACTOR_MISMATCH = "certification.energy_factor_mismatch"
    FACTOR_NOT_PUBLISHED = "certification.energy_factor_not_published"
  end
end

require_relative "program"
require_relative "energy_factors"
require_relative "segment"
require_relative "preflight"
require_relative "factor_report"
require_relative "export"

module PhComposer
  module Certification
    # The namespace takes `ph_composer.certification.segment`, so the read is `.segment.get`.
    READ = "#{FEATURE_ID}.segment.get"
    SEGMENT_ID = SchemaShapes.id("bsg", "The Building Segment.").freeze
    VALUES = SchemaShapes.object(Segment::CHOICES.to_h do |field, values|
      [field, { "type" => "string", "enum" => values }]
    end.merge(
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
                                                "is no note." }
    )).freeze
    EXPORTED_FACTORS = {
      "type" => "array", "description" => "The factors the Segment exports, one row per fuel: the certification " \
                                          "program's for a site in the United States, or the number entered.",
      "items" => SchemaShapes.object({ "fuel" => { "type" => "string", "enum" => EnergyFactors::FUELS.keys } }.merge(
        EnergyFactors::KINDS.keys.to_h { |kind| [kind, { "type" => "number" }] },
        EnergyFactors::KINDS.keys.to_h { |kind| ["#{kind}_entered", { "type" => "boolean" }] }
      ))
    }.freeze
    READ_RESULT = SchemaShapes.object({
      "id" => SEGMENT_ID,
      "values" => SchemaShapes.described(VALUES, "The settings: the stored payload when it is understood, " \
                                                 "else the defaults."),
      "stored" => { "type" => "boolean", "description" => "Whether the values are a stored payload." },
      "extension_status" => { "type" => %w[string null],
                              "description" => "The stored envelope's status, as a record read reports it; null " \
                                               "when the Segment has none." },
      "energy_factors" => EXPORTED_FACTORS
    }).freeze

    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1, :requires => ["ph_composer.zones"])
      feature.extension(Segment::EXTENSION)
      feature.query(READ, :description => "One Building Segment's Phius certification settings, with the defaults " \
                                          "where it has none, and the source energy and CO2e factors it exports.",
                          :params => SchemaShapes.object({ "id" => SEGMENT_ID }), :result => READ_RESULT,
                          :refuses => %w[target.not_found record.unreadable],
                          :examples => [{ "id" => "bsg_Ab12Cd34Ef56" }]) do |request|
        read = Segment.read(request, request.params.fetch("id"))
        read.merge("energy_factors" => EnergyFactors.rows(read.fetch("values")))
      end
      Preflight.install(feature)
      SegmentExport.install(feature)
    end
  end
end
