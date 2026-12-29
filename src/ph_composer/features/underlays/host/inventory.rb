# frozen_string_literal: true

module PhComposer
  module Underlays
    # The reads over underlays: each marked Group at the root with its record, and one drawing's Edges. `list` and
    # `all` read no Group's contents; `edges` reads the one drawing it names.
    module Inventory
      LIST_QUERY = "#{FEATURE_ID}.list"
      EDGES_QUERY = "#{FEATURE_ID}.edges.list"

      module_function

      # One bounded page (Pages.bounded) in the order `all` answers. The key is the Group's root path: an unreadable
      # mark has no id, and a copied Group repeats one.
      def list(request)
        drawings = Drawing.all(request.model)
        prepare = ->(sliced) { sliced.map { |found| row(request.session, found) } }
        page, next_cursor = Pages.bounded(request, LIST_QUERY, drawings, :key => :path.to_proc, :prepare => prepare)
        { "underlays" => page, "total" => drawings.length, "next_cursor" => next_cursor }
      end

      # Every row at once, for the panel.
      def all(session)
        { "underlays" => Drawing.all(session.model).map { |found| row(session, found) } }
      end

      def row(session, found)
        group = found.group
        record = found.record
        tag = Drawing.own_tag(session.model, found)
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
        box = request.params["box_m"] && Drawing::Box.between(request.params["box_m"])
        rows = Drawing.edge_occurrences(found.group).sort_by(&:key)
        rows = rows.select { |row| box.takes?(*Drawing.edge_m(row)) } if box
        convert = ->(sliced) { sliced.map { |row| Drawing.edge_m(row) } }
        page, next_cursor = Pages.bounded(request, EDGES_QUERY, rows, :key => :key.to_proc, :prepare => convert)
        { "id" => found.record.fetch("id"), "edges_m" => page, "total" => rows.length, "next_cursor" => next_cursor }
      end
    end
  end
end
