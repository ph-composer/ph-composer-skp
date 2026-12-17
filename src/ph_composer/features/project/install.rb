# frozen_string_literal: true

# One feature owns the Model's project details: the project's name, the building's name, address and year of
# construction, and the client, owner and designer with their contact details. They are Model settings and leave
# with every export, on honeybee-ph's project team.
#
#   details.rb   the fields, their rules, the read and the guarded update
#   export.rb    the export section, its preflight and its part of the report
#
# The panel half is html/features/project/details.js, a card on the Climate tab beside Site location.
module PhComposer
  module Project
    FEATURE_ID = "ph_composer.project"
  end
end

require_relative "details"
require_relative "export"

module PhComposer
  module Project
    DETAILS = "#{FEATURE_ID}.details"
    PARTIAL = SchemaShapes.object(Details::PROPERTIES, :optional => Details::FIELDS).freeze
    UPDATE_RESULT = SchemaShapes.object({
      "entered" => { "type" => "array", "items" => { "type" => "string", "enum" => Details::FIELDS },
                     "description" => "The fields that now hold a value, by name only." }
    }).freeze

    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1)
      feature.query("#{DETAILS}.get",
                    :description => "The Model's project details: the project's name, the building's name, " \
                                    "address and year of construction, the client's, owner's and designer's names " \
                                    "and contact details, whether the owner is the client and the designer's " \
                                    "license number, each null until entered. These are personal details; read " \
                                    "them only when the user's request needs them.",
                    :refuses => %w[record.unreadable], :params => SchemaShapes.object({}),
                    :result => Details::VALUES, :examples => [{}]) { |request| Details::SETTINGS.read(request.model) }
      feature.snapshot_section(DETAILS, :query => "#{DETAILS}.get", :dependencies => [:model])
      feature.action("#{DETAILS}.update",
                     :description => "Set any of the project details in one Undo step; null clears one. Each field " \
                                     "given is guarded by its value in expected_values, which names the same " \
                                     "fields; fields not given keep what is stored. Answers which fields are " \
                                     "entered, not what they hold.",
                     :refuses => %w[record.unreadable target.changed validation.failed],
                     :params => SchemaShapes.object({
                       "values" => SchemaShapes.described(PARTIAL, "The fields to set."),
                       "expected_values" => SchemaShapes.described(PARTIAL, "The same fields as last read; a change " \
                                                                            "refuses.")
                     }),
                     :result => UPDATE_RESULT, :undo_name => "Change Project Details",
                     :side_effects => "Stores the details in this SKP. Every HBJSON and METr export carries them.",
                     :examples => [{ "values" => { "building_name" => "Example House", "client_name" => "A. Client" },
                                     "expected_values" => { "building_name" => nil,
                                                            "client_name" => nil } }]) do |request, proposal|
        after = Details.propose(request, proposal, :values => request.params.fetch("values"),
                                                   :expected_values => request.params.fetch("expected_values"))
        { "entered" => Details.entered(after) }
      end
      DetailsExport.install(feature)
    end
  end
end
