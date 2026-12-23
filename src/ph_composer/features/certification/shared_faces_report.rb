# frozen_string_literal: true

module PhComposer
  module Certification
    # The shared boundary area part of the Export report's Building Segments section: each pair of touching
    # Building Segments, its shared Face count and area in the user's units, the outer exposure exported in each
    # certified Segment's Variant, and whether the shared area counts in envelope area.
    module SharedFacesReport
      ReportHtml = PhComposer::Export::ReportHtml
      ZONE_EXPOSURE = "Zone 1 (code 1)"
      NEIGHBOUR_EXPOSURE = "Space with the same inner conditions (code -3)"
      NO_CASE = "None (neither has a case)"
      NOTE = "Each shared area is listed once per Building Segment pair. When both Segments are certified, both " \
             "Variants export Zone 1 (code 1), excluding the shared area from envelope area and airtightness. " \
             "When one is not certified, it has no Variant, and the other's exports Space with the same inner " \
             "conditions (code -3), keeping the area in envelope area and airtightness. When neither is certified, " \
             "neither has a Variant to export it in. Use these areas when entering envelope area in the Phius " \
             "criteria calculator."

      # The outer exposure and the envelope area cell, by how many of the pair are certified.
      EXPORTED = { 2 => [ZONE_EXPOSURE, "Excluded"], 1 => [NEIGHBOUR_EXPOSURE, "Included"],
                   0 => [NO_CASE, "Not in a case"] }.freeze

      module_function

      def call(segments, shared, display_units)
        return "" if shared.empty?

        by_id = segments.to_h { |segment| [segment.fetch("export_identifier"), segment] }
        area_unit = Units.label(:quantity => "area", :system => display_units)
        rows = shared.map { |entry| row(entry, by_id, display_units) }.sort_by(&:first)
        headings = ["Building Segments", "Face pairs", "Shared area (#{area_unit})", "Exported outer exposure",
                    "Envelope area"]
        ReportHtml.heading(3, "Shared faces between Building Segments") +
          ReportHtml.table(headings, rows) +
          ReportHtml.paragraph(NOTE)
      end

      def row(entry, by_id, display_units)
        seg_a = by_id[entry.fetch("segment_a_export_identifier")]
        seg_b = by_id[entry.fetch("segment_b_export_identifier")]
        label_a = segment_label(seg_a, entry.fetch("segment_a_export_identifier"))
        label_b = segment_label(seg_b, entry.fetch("segment_b_export_identifier"))
        pair_label = [label_a, label_b].sort.join(" / ")
        certified = [seg_a, seg_b].count { |segment| segment&.fetch(Segment::CERTIFIED) }
        area = Units.to_display(entry.fetch("gross_area_m2"), :quantity => "area", :system => display_units)
        [pair_label, entry.fetch("face_count"), format("%.2f", area), *EXPORTED.fetch(certified)]
      end

      def segment_label(segment, fallback_id)
        return fallback_id unless segment

        name = segment.fetch("name")
        segment.fetch(Segment::CERTIFIED) ? name : "#{name} (not certified)"
      end

      private_class_method :row, :segment_label
    end
  end
end
