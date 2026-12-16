# frozen_string_literal: true

# One feature owns Phius certification: the Phius certification section of the Building Segment settings, stored
# as its structured extension on each Segment, the read other features take it from, and its export to the
# honeybee-ph BldgSegment. It requires Zones, which owns the Segment, its settings dialog and Save; no Zones file
# names it (context/EXTENSIBILITY.md, "Building Segment settings").
#
#   program.rb     the certification programs and the facts of each
#   segment.rb     the extension: its six fields, their values and defaults, and the read with defaults applied
#   export.rb      the export section, one record per exported Building Segment, and its part of the report
#   preflight.rb   the warning for a Segment on several Levels with no number of floors
#
# The panel half is html/features/certification/section.js.
module PhComposer
  module Certification
    FEATURE_ID = "ph_composer.certification"
    FLOORS_NOT_SET = "certification.floors_not_set"
  end
end

require_relative "program"
require_relative "segment"
require_relative "preflight"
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
    )).freeze
    READ_RESULT = SchemaShapes.object({
      "id" => SEGMENT_ID,
      "values" => SchemaShapes.described(VALUES, "The six settings: the stored payload when it is understood, " \
                                                 "else the defaults."),
      "stored" => { "type" => "boolean", "description" => "Whether the values are a stored payload." },
      "extension_status" => { "type" => %w[string null],
                              "description" => "The stored envelope's status, as a record read reports it; null " \
                                               "when the Segment has none." }
    }).freeze

    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1, :requires => ["ph_composer.zones"])
      feature.extension(Segment::EXTENSION)
      feature.query(READ, :description => "One Building Segment's Phius certification settings, with the defaults " \
                                          "where it has none.",
                          :params => SchemaShapes.object({ "id" => SEGMENT_ID }), :result => READ_RESULT,
                          :refuses => %w[target.not_found record.unreadable],
                          :examples => [{ "id" => "bsg_Ab12Cd34Ef56" }]) do |request|
        Segment.read(request, request.params.fetch("id"))
      end
      Preflight.install(feature)
      SegmentExport.install(feature)
    end
  end
end
