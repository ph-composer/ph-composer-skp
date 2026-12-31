# frozen_string_literal: true

module PhComposer
  module Certification
    # The Phius performance limits of one Building Segment: annual heating and cooling demand, peak heating and
    # cooling load, and source energy, each typed from the project's Phius calculator with a note on where it comes
    # from. They are fields of the certification payload (Segment) and may be left out, which reads null, so settings
    # stored before they existed stay understood. Pure: no SketchUp constant.
    #
    # `limits_from` says where the four space conditioning limits come from. `entered` exports them with METr's
    # "User defined" (`cliLoc.selSpCtD` 2), each one left blank as honeybee-ph's default (honeybee_ph/phius.py,
    # PhiusCertification), which is not the project's. `climate_data` exports none and asks METr to calculate them
    # from the climate data (`selSpCtD` 1). PH-Composer holds no Phius location table: the calculator's is not
    # published for reuse, so it works out no limit itself.
    #
    # The source energy limit is per person for a residential Segment and per floor area for a non-residential one
    # (Phius Certification Guidebook v25.1.0, section 0.5.4), so each has its own field and a change of category
    # never reinterprets a number. Neither METr nor WUFI-Passive has a field for it, so it reaches the export report
    # alone.
    module Limits
      FROM = "limits_from"
      ENTERED = "entered"
      CLIMATE_DATA = "climate_data"
      FROM_CHOICES = [ENTERED, CLIMATE_DATA].freeze
      # Selection 2 is METr's and WUFI-Passive's "User defined", 1 METr's "Calculate from climate data".
      SELECTION = { ENTERED => 2, CLIMATE_DATA => 1 }.freeze
      CLIMATE_WARNING = "The METr file lacks heating degree days (base 65°F), cooling degree days (base 50°F) " \
                        "and the marginal state electricity price. In METr, Check data will stop until you supply " \
                        "these values. After import, select the approved station for this project and verify " \
                        "all three values. For Phius 2024 custom climate data, go to PH Case > Target Data, choose " \
                        "User defined and enter the verified limits from the project-specific Phius calculator."

      # `field` holds the value in SI, `note` the text on where it comes from, `quantity` the unit quantity the panel
      # and report show it in (core/units.rb), and `default` what it exports when none is entered: honeybee-ph's.
      Limit = Struct.new(:id, :label, :field, :note, :quantity, :default, keyword_init: true)
      SPACE_CONDITIONING = [
        Limit.new(:id => "heating_demand", :label => "Annual heating demand", :field => "heating_demand_kwh_m2",
                  :note => "heating_demand_note", :quantity => "energy_per_area", :default => 15.0),
        Limit.new(:id => "cooling_demand", :label => "Annual cooling demand", :field => "cooling_demand_kwh_m2",
                  :note => "cooling_demand_note", :quantity => "energy_per_area", :default => 15.0),
        Limit.new(:id => "heating_load", :label => "Peak heating load", :field => "heating_load_w_m2",
                  :note => "heating_load_note", :quantity => "load_per_area", :default => 10.0),
        Limit.new(:id => "cooling_load", :label => "Peak cooling load", :field => "cooling_load_w_m2",
                  :note => "cooling_load_note", :quantity => "load_per_area", :default => 10.0)
      ].each(&:freeze).freeze
      # By building category, each with its own note, so a note never follows a number into the other category.
      SOURCE_ENERGY = {
        "residential" => Limit.new(:id => "source_energy_per_person", :label => "Source energy",
                                   :field => "source_energy_kwh_person", :note => "source_energy_per_person_note",
                                   :quantity => "energy_per_person", :default => nil),
        "non_residential" => Limit.new(:id => "source_energy_per_floor_area", :label => "Source energy",
                                       :field => "source_energy_kwh_m2", :note => "source_energy_per_floor_area_note",
                                       :quantity => "energy_per_area", :default => nil)
      }.each_value(&:freeze).freeze
      ALL = (SPACE_CONDITIONING + SOURCE_ENERGY.values).freeze
      VALUE_FIELDS = ALL.map(&:field).freeze
      NOTE_FIELDS = ALL.map(&:note).freeze
      FIELDS = ([FROM] + VALUE_FIELDS + NOTE_FIELDS).freeze
      DEFAULTS = { FROM => ENTERED }.merge((VALUE_FIELDS + NOTE_FIELDS).to_h { |field| [field, nil] }).freeze
      NOTE_LEFT_OUT = "The note names a file location, so it stays in the Model."

      module_function

      # Every reason the payload's limit fields are not valid. Each may be left out, which reads null.
      def problems(payload)
        from = payload.fetch(FROM, ENTERED)
        found = FROM_CHOICES.include?(from) ? [] : ["#{FROM} must be one of #{FROM_CHOICES.join(', ')}"]
        found += VALUE_FIELDS.filter_map do |field|
          value = payload[field]
          "#{field} must be a number of 0 or more, or null" unless value.nil? || (number?(value) && value >= 0)
        end
        found + NOTE_FIELDS.filter_map do |field|
          "#{field} must be text, or null" unless payload[field].nil? || payload[field].is_a?(String)
        end
      end

      def number?(value)
        value.is_a?(Numeric) && value.real? && value.to_f.finite?
      end

      # The limits one Segment exports, from its `values` (Segment.values): one row per space conditioning limit,
      # then its category's source energy limit. Each row is `{limit, value, entered, note}`. Under `climate_data`
      # the space conditioning rows carry no value, entered or not: METr works them out.
      def rows(values)
        calculated = values.fetch(FROM) == CLIMATE_DATA
        space = SPACE_CONDITIONING.map do |limit|
          calculated ? row(limit, nil, false, nil) : entered_row(limit, values)
        end
        space << entered_row(SOURCE_ENERGY.fetch(values.fetch("category")), values)
      end

      def entered_row(limit, values)
        entered = values.fetch(limit.field)
        row(limit, entered.nil? ? limit.default : entered.to_f, !entered.nil?, exported_note(values.fetch(limit.note)))
      end

      def row(limit, value, entered, note)
        { "limit" => limit.id, "value" => value, "entered" => entered, "note" => entered ? note : nil }
      end

      # A note as the export result may carry it: the export's artifact guard refuses any local path.
      def exported_note(note)
        Diagnostics.absolute_path?(note.to_s.strip) ? NOTE_LEFT_OUT : note
      end

      # The space conditioning limits a Segment that enters them has left blank, so they export honeybee-ph's
      # defaults.
      def not_entered(values)
        return [] if values.fetch(FROM) == CLIMATE_DATA

        SPACE_CONDITIONING.select { |limit| values.fetch(limit.field).nil? }
      end

      def by_id(id)
        ALL.find { |limit| limit.id == id } || raise(KeyError, "no performance limit #{id}")
      end
    end
  end
end
