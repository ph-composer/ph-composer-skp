# frozen_string_literal: true

require_relative "../../core/model_settings"

module PhComposer
  module Project
    # The Model's project details: who the building belongs to and who answers for it, as one Model settings
    # dictionary, every field null until it is entered. These are people's names and contact details,
    # so no message here repeats a value and an update answers which fields are entered, never what they hold.
    #
    # The fields are the ones that reach METr and WUFI-Passive through honeybee-ph's project team and PHX. Neither
    # carries a phone or an email for the building or its owner, and WUFI-Passive has no project name. Every field is
    # text except the year of construction, a whole number, and Owner = Client, true or not entered.
    module Details
      # A party and its fields. `label` is what the panel and the Export report call it.
      Party = Struct.new(:label, :fields, keyword_init: true)
      ADDRESS = %w[name street city post_code].freeze
      CONTACT = (ADDRESS + %w[telephone email]).freeze
      PARTIES = {
        "project" => Party.new(:label => "Project", :fields => %w[name]).freeze,
        "building" => Party.new(:label => "Building", :fields => ADDRESS + %w[year_constructed]).freeze,
        "client" => Party.new(:label => "Client", :fields => CONTACT).freeze,
        "owner" => Party.new(:label => "Owner", :fields => ADDRESS + %w[is_client]).freeze,
        "designer" => Party.new(:label => "Designer", :fields => CONTACT + %w[license_number]).freeze
      }.freeze
      FIELD_LABELS = { "name" => "name", "street" => "street", "city" => "city", "post_code" => "postal code",
                       "telephone" => "telephone", "email" => "email", "year_constructed" => "year of construction",
                       "is_client" => "is the client", "license_number" => "license number" }.freeze
      MAX_LENGTH = 200
      YEAR = "building_year_constructed"
      OWNER_IS_CLIENT = "owner_is_client"

      # Each stored field, such as "client_post_code", with what a message and the report call it.
      LABELS = PARTIES.flat_map do |party_id, party|
        party.fields.map { |field| ["#{party_id}_#{field}", "#{party.label} #{FIELD_LABELS.fetch(field)}"] }
      end.to_h.freeze
      FIELDS = LABELS.keys.freeze
      DEFAULTS = FIELDS.to_h { |field| [field, nil] }.freeze
      PROPERTIES = LABELS.to_h do |field, label|
        shape = case field
                when YEAR then { "type" => %w[integer null], "minimum" => 1000, "maximum" => 9999,
                                 "description" => "#{label}, a four-digit year; null when not entered." }
                when OWNER_IS_CLIENT then { "type" => %w[boolean null], "enum" => [true, nil],
                                            "description" => "True when the owner is the client; null otherwise." }
                else { "type" => %w[string null], "minLength" => 1, "maxLength" => MAX_LENGTH,
                       "description" => "#{label}; null when not entered." }
                end
        [field, shape]
      end.freeze
      VALUES = SchemaShapes.object(PROPERTIES).freeze

      SETTINGS = ModelSettings.new(:dictionary => "ph_composer.project_details", :defaults => DEFAULTS,
                                   :panel_scoped => true,
                                   :schema => VALUES, :label => "Project details",
                                   :step_name => "update_project_details",
                                   :affected => [{ "kind" => "project_details", "id" => FEATURE_ID,
                                                   "change" => "updated" }]) do |values|
        values.filter_map { |field, value| problem(field, value) if value.is_a?(String) }
      end

      module_function

      # Why `text` cannot be stored under `field`, or nil. The export refuses a file location anywhere in the
      # HBJSON, so one typed here would block every export; a control character would make a WUFI-Passive XML
      # file unreadable.
      def problem(field, text)
        label = LABELS.fetch(field)
        return "#{label} is blank; use null for a field that is not entered" if text.strip.empty?
        return "#{label} holds a line break or another control character" if text.match?(/[[:cntrl:]]/)

        "#{label} reads as a file location, which an export never carries" if Diagnostics.absolute_path?(text)
      end

      # The entered fields' names, in declaration order.
      def entered(values)
        FIELDS.reject { |field| values.fetch(field).nil? }
      end

      # Any of the fields; each one given is guarded by its expected value, and the rest keep what is stored.
      def propose(request, proposal, values:, expected_values:)
        before = SETTINGS.read(request.model)
        unless values.keys.sort == expected_values.keys.sort && !values.empty?
          raise CodedError.new("validation.failed", "Project details need at least one field, and expected_values " \
                                                    "must name the same fields. Nothing was written.")
        end
        unless expected_values.all? { |field, value| before.fetch(field) == value }
          raise CodedError.new("target.changed", "The project details changed since they were read. Nothing was " \
                                                 "written.")
        end

        SETTINGS.propose(request.model, proposal, :values => before.merge(values), :expected_values => before)
      rescue StandardError => error
        proposal.refuse(error)
        raise
      end
    end
  end
end
