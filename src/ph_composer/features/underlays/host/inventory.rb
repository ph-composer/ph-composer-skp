# frozen_string_literal: true

module PhComposer
  module Underlays
    # The reads over underlays: each marked Group at the root with its record, and one drawing's Edges. `list` reads
    # no Group's contents; `edges` reads the one drawing it names.
    module Inventory
      EDGES_QUERY = "#{FEATURE_ID}.edges.list"

      module_function

      def list(session)
        model = session.model
        { "underlays" => Drawing.all(model).map { |found| row(session, model, found) } }
      end

      def row(session, model, found)
        group = found.group
        record = found.record
        tag = Drawing.own_tag(model, found)
        layer = group.layer
        { "id" => record&.fetch("id"), "entity_path" => found.path, "readable" => !record.nil?,
          "name" => group.name.to_s, "kind" => record&.fetch("kind"), "file_name" => record&.fetch("file_name"),
          "source_sha256" => record&.fetch("source_sha256"),
          "placed" => !record&.fetch("fit").nil?, "fit" => record&.fetch("fit"),
          "placement" => record && Reads.placement(record),
          "tag_name" => tag&.name, "shown" => !group.hidden? && (layer.nil? || layer.visible?),
          "locked" => group.locked?, "drawing_state" => GridRun.drawing_state(session, group) }
      end

      # The drawing's Edges in its own coordinates, metres, optionally only those with an end inside `box_m`, one
      # bounded page (Pages.bounded) in occurrence order. The cursor is bound to the filter and the revision, and
      # only the page's Edges are converted when there is no box.
      def edges(request)
        found = Drawing.find!(request.model, request.params.fetch("id"))
        box = request.params["box_m"]
        rows = Drawing.edge_occurrences(found.group).sort_by(&:key)
        rows = rows.select { |row| Drawing.edge_m(row).any? { |point| inside?(point, box) } } if box
        convert = ->(sliced) { sliced.map { |row| Drawing.edge_m(row) } }
        page, next_cursor = Pages.bounded(request, EDGES_QUERY, rows, :key => :key.to_proc, :prepare => convert)
        { "id" => found.record.fetch("id"), "edges_m" => page, "total" => rows.length, "next_cursor" => next_cursor }
      end

      def inside?(point, box)
        low, high = box
        point[0].between?(low[0], high[0]) && point[1].between?(low[1], high[1])
      end
    end
  end
end
