# frozen_string_literal: true

# One feature owns the foundation interfaces of a Building Segment: Heated basement, Slab on grade and Suspended
# floor, up to three, stored as its structured extension on each Segment, the read, the export checks and the export
# to honeybee-ph Rooms, which PHX writes to METr and WUFI-Passive. It requires Zones, which owns the Segment, its
# settings dialog and Save, and Assemblies, whose constructions give the U-values; no Zones file names it
# (context/EXTENSIBILITY.md, "Building Segment settings").
#
#   codes.rb      the finding codes
#   segment.rb    the extension: the types, their values and defaults, the validator, the read and what one exports
#   preflight.rb  the warnings: Ground Faces with no interface, a value missing, an interface with no Ground Face
#   export.rb     the export section, one record per complete interface, and its part of the report
#
# The panel half is html/features/foundation_interface/section.js.
module PhComposer
  module FoundationInterface
    FEATURE_ID = "ph_composer.foundation_interface"
  end
end

require_relative "codes"
require_relative "segment"
require_relative "preflight"
require_relative "export"

module PhComposer
  module FoundationInterface
    # The namespace takes `ph_composer.foundation_interface.segment`, so the read is `.segment.get`.
    READ = "#{FEATURE_ID}.segment.get"
    SEGMENT_ID = SchemaShapes.id("bsg", "The Building Segment.").freeze
    VALUE_SCHEMAS = Segment::VALUES.values.to_h do |value|
      unit = { "area" => "m2", "length" => "m", "u_value" => "W/m2K" }.fetch(value.quantity)
      blank = if value.default.nil?
                "has none yet, which leaves the interface out of the export"
              else
                "exports #{value.default}"
              end
      [value.key, { "type" => %w[number null], "x-unit" => unit,
                    (value.above_zero ? "exclusiveMinimum" : "minimum") => 0,
                    "description" => "The #{value.label} as entered; null #{blank}." }]
    end.freeze
    INTERFACE = SchemaShapes.object({
      "type" => { "type" => "string", "enum" => Segment::TYPES.keys },
      "values" => { "type" => "object", "additionalProperties" => false, "properties" => VALUE_SCHEMAS,
                    "description" => "Exactly the type's values: #{Segment::TYPES.map do |type, definition|
                      "#{type} #{definition.keys.join(', ')}"
                    end.join('; ')}." }
    }).freeze
    VALUES = SchemaShapes.object({
      Segment::INTERFACES => SchemaShapes.described(
        SchemaShapes.list(INTERFACE).merge("maxItems" => Segment::LIMIT),
        "Up to #{Segment::LIMIT} foundation interfaces, in order."
      )
    }).freeze
    EXPORTED = SchemaShapes.object({
      "number" => { "type" => "integer", "minimum" => 1, "description" => "Its place in the list, from 1." },
      "type" => { "type" => "string", "enum" => Segment::TYPES.keys },
      "name" => { "type" => "string", "description" => "Its name in the export: the type, numbered where the type " \
                                                       "is in the list more than once." },
      "values" => { "type" => "object",
                    "description" => "Each of its type's values as it exports: entered, else the default, else null." },
      "sources" => { "type" => "object",
                     "description" => "Where each value comes from: #{Segment::ENTERED} or #{Segment::DEFAULT}, null " \
                                      "where it has none." },
      "missing" => SchemaShapes.list({ "type" => "string" },
                                     :description => "The values with none, which leave the interface out of " \
                                                     "the export.")
    }).freeze
    READ_RESULT = SchemaShapes.object({
      "id" => SEGMENT_ID,
      "values" => SchemaShapes.described(VALUES, "The stored payload when it is understood, else no interface."),
      "stored" => { "type" => "boolean", "description" => "Whether the values are a stored payload." },
      "extension_status" => { "type" => %w[string null],
                              "description" => "The stored envelope's status, as a record read reports it; null " \
                                               "when the Segment has none." },
      "interfaces" => SchemaShapes.list(EXPORTED, :description => "Each interface as it exports.")
    }).freeze

    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1,
                                             :requires => ["ph_composer.zones", "ph_composer.assemblies"])
      feature.extension(Segment::EXTENSION)
      feature.query(READ, :description => "One Building Segment's foundation interfaces, none where it has none, " \
                                          "and what each exports.",
                          :params => SchemaShapes.object({ "id" => SEGMENT_ID }), :result => READ_RESULT,
                          :refuses => %w[target.not_found record.unreadable],
                          :examples => [{ "id" => "bsg_Ab12Cd34Ef56" }]) do |request|
        read = Segment.read(request, request.params.fetch("id"))
        read.merge("interfaces" => Segment.interfaces(read.fetch("values")))
      end
      Codes.install(feature)
      Preflight.install(feature)
      InterfaceExport.install(feature)
    end
  end
end
