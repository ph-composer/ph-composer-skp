# frozen_string_literal: true

module PhComposer
  module Certification
    # `ph_composer.certification.export_preflight`, over each exported Building Segment; none of its rows blocks.
    #
    # - No number of floors, with its exported Zones on more than one Level, since it exports as 1. A Level is not
    #   always a full-height floor, so a number that differs from the Levels is the user's and gets no warning.
    # - An entered source energy or CO2e factor that is not its certification program's.
    # - No grid electricity factor entered, under a program PH-Composer knows no published one for.
    # - A space conditioning limit not entered, which exports honeybee-ph's default, or the limits left to METr to
    #   calculate from climate data that PHX writes without what the Phius formulas need.
    module Preflight
      NAME = "#{FEATURE_ID}.export_preflight"

      module_function

      def install(feature)
        feature.code(FLOORS_NOT_SET, :description => "A Building Segment has no number of floors and its Zones are " \
                                                     "on more than one Level, so it exports as one floor.")
        feature.code(FACTOR_MISMATCH, :description => "A Building Segment has an entered source energy or CO2e " \
                                                      "factor that is not its certification program's. It exports " \
                                                      "as entered.")
        feature.code(FACTOR_NOT_PUBLISHED, :description => "A Building Segment has no grid electricity source " \
                                                           "energy factor entered, and PH-Composer knows no " \
                                                           "published one for its certification program, so it " \
                                                           "exports PHX's default.")
        feature.code(LIMITS_NOT_ENTERED, :description => "A Building Segment that enters its performance limits has " \
                                                         "left a space conditioning limit blank, so it exports " \
                                                         "honeybee-ph's default, which is not the project's.")
        feature.code(LIMITS_CALCULATED, :description => "A Building Segment leaves its space conditioning limits to " \
                                                        "METr to calculate from climate data, which PHX writes " \
                                                        "without heating and cooling degree days or an electricity " \
                                                        "price. Check the limits METr shows against the Phius " \
                                                        "calculator.")
        feature.query(NAME, :description => "Phius certification export checks: a Building Segment with no number " \
                                            "of floors whose Zones are on more than one Level, source energy " \
                                            "and CO2e factors that are not the certification program's, and " \
                                            "performance limits not entered or left to METr. Never blocks.",
                            :refuses => [], :params => SchemaShapes.object({}),
                            :result => Export::PREFLIGHT_RESULT, :examples => [{}]) { |request| call(request) }
      end

      def call(request)
        records = Zones::Occurrences.zones(request.scope).map(&:record)
        by_segment = records.select { |record| Zones::Schema.exported?(record) }
                            .group_by { |record| record.fetch("building_segment_id") }
        { "findings" => by_segment.sort.flat_map { |id, zones| segment_rows(request, id, zones) }, "repairs" => [] }
      end

      # One Segment's rows. A Segment whose record or settings cannot be read gives none: the Zones check blocks
      # the export on it. A Segment marked not certified gets no certification preflight warnings.
      def segment_rows(request, id, zones)
        read = Segment.read(request, id)
        return [] unless [nil, "understood"].include?(read.fetch("extension_status"))

        values = read.fetch("values")
        return [] unless values.fetch(Segment::CERTIFIED)

        name = request.engine.find(Segment::SEGMENT_KIND, id).fetch("name")
        [[FLOORS_NOT_SET, floors_message(name, values, Zones::Options.level_count(zones))],
         [FACTOR_MISMATCH, mismatch_message(name, values)],
         [FACTOR_NOT_PUBLISHED, not_published_message(name, values)],
         [LIMITS_NOT_ENTERED, limits_message(name, values)],
         [LIMITS_CALCULATED, calculated_message(name, values)]].filter_map do |code, message|
          next unless message

          { "code" => code, "section" => SegmentExport::SECTION, "object_id" => id, "message" => message,
            "blocks_export" => false }
        end
      rescue CodedError => error
        raise unless %w[target.not_found record.unreadable].include?(error.code)

        []
      end

      # Each message is nil where there is nothing to warn about.
      def floors_message(name, values, levels)
        return if levels < 2 || values.fetch(Segment::FLOORS)

        "Building Segment #{name} has no number of floors, so it exports as #{Segment::DEFAULT_FLOORS}, and its " \
          "Zones are on #{levels} Levels. Enter its full-height floors, basements included, under Phius " \
          "certification in its settings."
      end

      def mismatch_message(name, values)
        program = values.fetch("program")
        label = Program::ALL.fetch(program).label
        found = EnergyFactors.mismatches(values).map do |fuel, kind, value|
          "#{EnergyFactors::FUELS.fetch(fuel)} #{EnergyFactors::KINDS.fetch(kind)} " \
            "#{Units.format_number(value, 4)}#{' g/kWh' if kind == EnergyFactors::CO2E} " \
            "(#{label}: #{EnergyFactors.published_words(program, fuel, kind)})"
        end
        return if found.empty?

        "Building Segment #{name} exports entered factors that are not its certification program's: " \
          "#{found.join('; ')}. Clear them under Phius certification in its settings to use the program's."
      end

      def not_published_message(name, values)
        return unless EnergyFactors.not_published?(values)

        "PH-Composer knows no published grid electricity source energy factor for " \
          "#{Program::ALL.fetch(values.fetch('program')).label}, so Building Segment #{name} exports PHX's default, " \
          "#{EnergyFactors::NOT_PUBLISHED}. Enter the project's factor and its source under Phius certification in " \
          "its settings."
      end

      def limits_message(name, values)
        blank = Limits.not_entered(values)
        return if blank.empty?

        defaults = blank.map do |limit|
          "#{limit.label.downcase} #{Units.format(limit.default, :quantity => limit.quantity, :system => 'SI')}"
        end
        "Building Segment #{name} has no #{blank.map { |limit| limit.label.downcase }.join(', ')} limit entered, so " \
          "it exports honeybee-ph's default (#{defaults.join('; ')}), which is not the project's. Enter the " \
          "project's limits from the Phius calculator under Phius certification in its settings."
      end

      def calculated_message(name, values)
        return unless values.fetch(Limits::FROM) == Limits::CLIMATE_DATA

        "Building Segment #{name} leaves its space conditioning limits to METr to calculate from climate data. PHX " \
          "writes that climate data without heating and cooling degree days or an electricity price, which the " \
          "Phius formulas need, so check the limits METr shows against the Phius calculator."
      end
    end
  end
end
