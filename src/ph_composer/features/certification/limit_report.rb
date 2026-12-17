# frozen_string_literal: true

module PhComposer
  module Certification
    # The performance limits part of the Export report's Building Segments section: each Segment's limits as the
    # Python result reports them, which were entered, which are honeybee-ph's defaults and which METr calculates, then
    # the notes on where the entered ones come from.
    module LimitReport
      ReportHtml = PhComposer::Export::ReportHtml
      CALCULATED = "Calculated by METr"

      module_function

      def call(segments, display_units)
        sorted = segments.sort_by { |row| row.fetch("name") }
        headings = Limits::SPACE_CONDITIONING.map do |limit|
          "#{limit.label} (#{Units.label(:quantity => limit.quantity, :system => display_units)})"
        end
        rows = sorted.map { |segment| row(segment, display_units) }
        ReportHtml.heading(3, "Performance limits") +
          ReportHtml.table(["Building Segment"] + headings + ["Source energy"], rows) +
          notes(sorted).map { |text| ReportHtml.paragraph(text) }.join
      end

      def row(segment, display_units)
        by_id = segment.fetch(SegmentExport::LIMITS).to_h { |limit| [limit.fetch("limit"), limit] }
        space = Limits::SPACE_CONDITIONING.map do |limit|
          cell(by_id.fetch(limit.id), limit, display_units, segment.fetch(Limits::FROM) == Limits::CLIMATE_DATA)
        end
        source = by_id.values.find { |limit| !space_conditioning?(limit) }
        [segment.fetch("name")] + space + [source_energy(source, display_units)]
      end

      def space_conditioning?(row)
        Limits::SPACE_CONDITIONING.any? { |limit| limit.id == row.fetch("limit") }
      end

      def cell(row, limit, display_units, calculated)
        return CALCULATED if calculated

        text = Units.format(row.fetch("value"), :quantity => limit.quantity, :system => display_units,
                                                :show_unit => false)
        row.fetch("entered") ? text : "#{text} (default)"
      end

      def source_energy(row, display_units)
        return "not entered" if row.nil? || row.fetch("value").nil?

        Units.format(row.fetch("value"), :quantity => Limits.by_id(row.fetch("limit")).quantity,
                                         :system => display_units)
      end

      def notes(segments)
        sources = segments.filter_map { |segment| source_note(segment) }
        defaults = segments.select { |segment| defaulted?(segment) }.map { |segment| segment.fetch("name") }
        calculated = segments.select { |segment| segment.fetch(Limits::FROM) == Limits::CLIMATE_DATA }
                             .map { |segment| segment.fetch("name") }
        sources + [defaults_note(defaults), calculated_note(calculated)].compact <<
          "METr and WUFI-Passive have no field for the source energy limit, so it is listed here only."
      end

      def source_note(segment)
        noted = segment.fetch(SegmentExport::LIMITS).select { |row| row.fetch("note") }
        return if noted.empty?

        "Sources of the limits entered for #{segment.fetch('name')}: " +
          noted.map { |row| "#{Limits.by_id(row.fetch('limit')).label.downcase}, #{row.fetch('note')}" }.join("; ")
      end

      def defaulted?(segment)
        segment.fetch(Limits::FROM) == Limits::ENTERED &&
          segment.fetch(SegmentExport::LIMITS).any? { |row| space_conditioning?(row) && !row.fetch("entered") }
      end

      def defaults_note(names)
        return if names.empty?

        "#{names.join(', ')}: a limit marked default was not entered, so it exports honeybee-ph's default, which " \
          "is not the project's. Enter the project's limits from the Phius calculator."
      end

      def calculated_note(names)
        return if names.empty?

        "METr calculates the space conditioning limits of #{names.join(', ')} from the climate data when it opens " \
          "the file. PHX writes that climate data without heating and cooling degree days or an electricity price, " \
          "which the Phius formulas need, so check the limits METr shows against the Phius calculator."
      end
    end
  end
end
