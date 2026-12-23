# frozen_string_literal: true

module PhComposer
  module Shading
    # The inter-Building-Segment shading part of the Export report's Shading section: for each certified Building
    # Segment, the other exported Segments whose exterior (Outdoors, non-AirBoundary) Faces PHX writes as opaque shading
    # components in that Segment's Variant.
    module SegmentShadingReport
      ReportHtml = PhComposer::Export::ReportHtml
      NOTE = "When a Model has two or more Building Segments, PHX writes each other Segment's exterior " \
             "(Outdoors) opaque Faces as an opaque shading component in WUFI-Passive and METr, using unpunched " \
             "face geometry (preserving true geometric holes). Shared (Surface), Ground, Adiabatic, Attached " \
             "zone, AirBoundary, and each Segment's own Faces are left out. A Segment not certified shades the " \
             "others but has no case of its own in WUFI-Passive or METr. The canonical HBJSON carries no " \
             "duplicate shading surfaces."

      module_function

      # `uncertified` holds the export identifiers of the Segments with no case: they shade the others and are not
      # listed as shaded.
      def call(segments, uncertified, display_units)
        return "" if segments.length < 2
        return "" if segments.all? { |seg| uncertified.include?(seg.fetch("export_identifier")) }

        unit = Units.label(:quantity => "area", :system => display_units)
        sorted = segments.sort_by { |seg| [seg.fetch("name"), seg.fetch("export_identifier")] }
        targets = sorted.reject { |seg| uncertified.include?(seg.fetch("export_identifier")) }
        rows = targets.flat_map { |target| rows_for(target, sorted, display_units) }
        headings = ["Building Segment", "Shaded by", "Shading component", "Exterior faces", "Area (#{unit})"]
        ReportHtml.heading(3, "Shading between Building Segments") +
          ReportHtml.table(headings, rows) +
          ReportHtml.paragraph(NOTE)
      end

      def rows_for(target, sorted, display_units)
        target_id = target.fetch("export_identifier")
        target_name = target.fetch("name")
        sources = sorted.select { |seg| seg.fetch("export_identifier") != target_id && seg.fetch("face_count") > 0 }
        return [[target_name, "None", "-", 0, "0.00"]] if sources.empty?

        sources.map do |source|
          area = Units.to_display(source.fetch("gross_area_m2"), :quantity => "area", :system => display_units)
          [target_name, source.fetch("name"), source.fetch("shade_component_name"),
           source.fetch("face_count"), format("%.2f", area)]
        end
      end

      private_class_method :rows_for
    end
  end
end
