# frozen_string_literal: true

module PhComposer
  module Certification
    # The factors part of the Export report's Building Segments section: each Segment's source energy and CO2e factor
    # for each fuel as the Python result reports them, then where they come from: what each program's numbers are and
    # where Phius publishes them, and each Segment's own note on the numbers entered.
    module FactorReport
      ReportHtml = PhComposer::Export::ReportHtml
      QUANTITY = "co2e_factor"

      module_function

      def call(segments, display_units)
        sorted = segments.sort_by { |row| row.fetch("name") }
        rows = sorted.flat_map do |segment|
          segment.fetch(SegmentExport::FACTORS).map { |factor| row(segment, factor, display_units) }
        end
        headings = ["Building Segment", "Fuel", "Source energy factor",
                    "CO2e factor (#{Units.label(:quantity => QUANTITY, :system => display_units)})"]
        ReportHtml.heading(3, "Source energy and CO2e factors") + ReportHtml.table(headings, rows) +
          (program_notes(sorted) + entered_notes(sorted)).map { |text| ReportHtml.paragraph(text) }.join
      end

      def row(segment, factor, display_units)
        co2e = Units.format(factor.fetch(EnergyFactors::CO2E), :quantity => QUANTITY, :system => display_units,
                                                               :show_unit => false)
        fuel = EnergyFactors::FUELS.fetch(factor.fetch("fuel"))
        [segment.fetch("name"), fuel[0].upcase + fuel[1..],
         marked(factor, EnergyFactors::SOURCE_ENERGY, Units.format_number(factor.fetch("source_energy"), 4)),
         marked(factor, EnergyFactors::CO2E, co2e)]
      end

      def marked(factor, kind, text)
        factor.fetch("#{kind}_entered") ? "#{text} (entered)" : text
      end

      # One line per program in use, then the line for the numbers every program shares.
      def program_notes(segments)
        programs = segments.map { |row| Program.exported(row.fetch("program")) }.uniq.sort_by(&:label)
        programs.map { |program| program_note(program) } <<
          "Factors not entered for the other fuels, and for CO2e, are the same for every program. " \
          "Source: #{EnergyFactors::COMMON_SOURCE}."
      end

      def program_note(program)
        unless program.factor_source
          return "PH-Composer knows no published grid electricity factor for #{program.label}. Where none is " \
                 "entered, it exports #{EnergyFactors::NOT_PUBLISHED}, the default of PHX."
        end
        "#{program.label} grid electricity, where none is entered: " \
          "#{program.grid_electricity.fetch(EnergyFactors::COUNTRY)}, for a site in the #{EnergyFactors::COUNTRY}. " \
          "Source: #{program.factor_source}."
      end

      def entered_notes(segments)
        kinds = EnergyFactors::KINDS.keys
        entered = segments.select do |segment|
          segment.fetch(SegmentExport::FACTORS).any? { |row| kinds.any? { |kind| row.fetch("#{kind}_entered") } }
        end
        entered.map do |segment|
          "Source of the factors entered for #{segment.fetch('name')}: " \
            "#{segment.fetch(EnergyFactors::NOTE) || 'not given'}"
        end
      end
    end
  end
end
