# frozen_string_literal: true

module PhComposer
  module Certification
    # `ph_composer.certification.export_preflight`, over each exported Building Segment. One row blocks the METr
    # and WUFI-Passive files; no row blocks the HBJSON.
    #
    # - No exported Building Segment included in certification. PHX writes a case for each one that is, and refuses a
    #   model with none.
    # - No number of floors, with its exported Zones on more than one Level, since it exports as 1. A Level is not
    #   always a full-height floor, so a number that differs from the Levels is the user's and gets no warning.
    # - An entered source energy or CO2e factor that is not its certification program's.
    # - No grid electricity factor entered, under a program PH-Composer knows no published one for.
    # - A space conditioning limit not entered, which exports honeybee-ph's default, or the limits left to METr to
    #   calculate from climate data that PHX writes without what the Phius formulas need.
    # - For the WUFI-Passive file alone, a certification program WUFI-Passive does not have, so PHX writes another.
    module Preflight
      NAME = "#{FEATURE_ID}.export_preflight"
      NONE_CERTIFIED_MESSAGE = "No Building Segment is included in Passive House certification, so there is nothing " \
                               "to write to METr or WUFI-Passive. Check Included in Passive House certification in " \
                               "the settings of at least one Building Segment."

      module_function

      def install(feature)
        feature.code(NONE_CERTIFIED, :description => "No exported Building Segment is included in certification. PHX " \
                                                     "writes one case per certified Building Segment and refuses a " \
                                                     "model with none, so this blocks the METr and " \
                                                     "WUFI-Passive files.")
        feature.code(FLOORS_NOT_SET, :description => "A Building Segment has no number of floors and its Zones are " \
                                                     "on more than one Level, so it exports as one floor.")
        feature.code(FACTOR_MISMATCH, :description => "A Building Segment has an entered source energy or CO2e " \
                                                      "factor that is not its certification program's. It exports " \
                                                      "as entered.")
        feature.code(FACTOR_NOT_PUBLISHED, :description => "A Building Segment has no grid electricity source " \
                                                           "energy factor entered, and PH-Composer knows no " \
                                                           "published one for its certification program, so it " \
                                                           "exports 1.8.")
        feature.code(LIMITS_NOT_ENTERED, :description => "A Building Segment that enters its performance limits has " \
                                                         "left a space conditioning limit blank, so it exports " \
                                                         "honeybee-ph's default, which is not the project's.")
        feature.code(LIMITS_CALCULATED, :description => "A Building Segment leaves its space conditioning limits to " \
                                                        "METr to calculate from climate data, which PHX writes " \
                                                        "without heating and cooling degree days or an electricity " \
                                                        "price. Check the limits METr shows against the Phius " \
                                                        "calculator.")
        feature.code(PROGRAM_NOT_IN_WUFI, :description => "A Building Segment is on a Phius 2024 program, which " \
                                                          "WUFI-Passive does not have, so PHX writes the 2021 " \
                                                          "program of the same level to the WUFI-Passive file. A " \
                                                          "warning about that file only.")
        feature.query(NAME, :description => "Phius certification export checks: no Building Segment included in " \
                                            "certification, which blocks the METr and WUFI-Passive files, a Building " \
                                            "Segment with no number of floors whose Zones are on more than one " \
                                            "Level, source energy and CO2e factors that are not the certification " \
                                            "program's, performance limits not entered or left to METr, and, for " \
                                            "the WUFI-Passive file alone, a program WUFI-Passive does not have. " \
                                            "Never blocks the HBJSON.",
                            :refuses => Zones::Refuses::READ, :params => SchemaShapes.object({}),
                            :result => Export::PREFLIGHT_RESULT, :examples => [{}]) { |request| call(request) }
      end

      def call(request)
        records = Zones::Index.for(request).zones.map(&:record)
        by_segment = records.select { |record| Zones::Schema.exported?(record) }
                            .group_by { |record| record.fetch("building_segment_id") }
        rows = by_segment.sort.flat_map { |id, zones| segment_rows(request, id, zones) }
        { "findings" => none_certified_rows(request, by_segment.keys) + rows, "repairs" => [] }
      end

      # The row for a Model whose exported Segments are all left out of certification. A Segment whose settings cannot
      # be read gives no row here, since the Zones check blocks the export on it.
      def none_certified_rows(request, ids)
        return [] if ids.empty? || ids.any? { |id| Segment.certified?(request, id) }

        [{ "code" => NONE_CERTIFIED, "section" => SegmentExport::SECTION, "object_id" => nil,
           "message" => NONE_CERTIFIED_MESSAGE, "blocks_export" => false, "blocks" => Export::Exporters::THROUGH_PHX }]
      end

      # One Segment's rows. A Segment whose record or settings cannot be read gives none: the Zones check blocks
      # the export on it. A Segment marked not certified gets no certification preflight warnings.
      def segment_rows(request, id, zones)
        values = Segment.readable(request, id)&.fetch("values")
        return [] unless values&.fetch(Segment::CERTIFIED)

        name = request.engine.find(Segment::SEGMENT_KIND, id).fetch("name")
        rows = [
          [FLOORS_NOT_SET, floors_message(name, values, Zones::Options.level_count(zones))],
          [FACTOR_MISMATCH, mismatch_message(name, values)],
          [FACTOR_NOT_PUBLISHED, not_published_message(name, values)],
          [LIMITS_NOT_ENTERED, limits_message(name, values)],
          [LIMITS_CALCULATED, calculated_message(name, values)]
        ].filter_map { |code, message| message && segment_row(code, id, message) }
        substituted = wufi_program_message(name, values)
        return rows unless substituted

        rows << segment_row(PROGRAM_NOT_IN_WUFI, id, substituted).merge("exporters" => [Export::Exporters::WUFI])
      end

      def segment_row(code, id, message)
        { "code" => code, "section" => SegmentExport::SECTION, "object_id" => id, "message" => message,
          "blocks_export" => false }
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
          "#{Program::ALL.fetch(values.fetch('program')).label}, so Building Segment #{name} exports " \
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

      # PHX writes the program `Program` names as `wufi_passive` in place of one WUFI-Passive does not have.
      def wufi_program_message(name, values)
        program = Program::ALL.fetch(values.fetch("program"))
        return unless program.wufi_passive

        written = Program::ALL.fetch(program.wufi_passive)
        "Building Segment #{name} is on #{program.label}, which WUFI-Passive does not have. The WUFI-Passive file " \
          "says #{written.label}, so WUFI-Passive checks source energy against the Phius #{written.edition} target, " \
          "not the Phius #{program.edition} one."
      end
    end
  end
end
